# R256 CoreELEC 底层优化：zram 内存交换、脏页回写、块设备 I/O 与流媒体网络缓冲

- 固件版本：`1.0.1R1beta103`（源码修复，未 WB 构建）
- 皮肤版本：`2.0.0~rc175`（本轮未改皮肤）
- 改动范围：CoreELEC 系统层配置/服务（zram、sysctl.d、udev.d），不改 Kodi C++、不改内核补丁、不改皮肤/插件。

## 1. 现状审计（证据）

来自 beta96 真机日志快照（硬件/内核基线不变）：

- 内核 4.9.269，4 核 Cortex-A53，eMMC `mmcblk0: emmc:0001 Y2P064 58.2 GiB`。
- 启动日志：`Memory: 3155640K/3948544K available (13310K kernel code, 2424K rwdata, 5656K rodata, 5952K init, 1434K bss, 108872K reserved, 684032K cma-reserved)`——标称 4GB，扣除 684MiB CMA 后内核可用约 3.0GiB。
- `lsmod` 无 `zram`/`zsmalloc`/`lz4`，`/proc/swaps` 无线程；`packages/sysutils/zram` 虽有脚本/配置/service，但 `projects/Amlogic-ce/devices/Amlogic-ng/options` 的 `ADDITIONAL_PACKAGES` 从未包含 `zram`，即该包从未进入镜像。
- 内核 `CONFIG_ZRAM=m`、`CONFIG_ZSMALLOC=y`、`CONFIG_CRYPTO_LZ4=m`、`CONFIG_LZ4_COMPRESS=m` 已具备，只是没有用户态服务加载/配置。
- 内核命令行无 `noswap`，不会阻止 zram 启动。
- 内核默认 I/O 调度器为 `noop`（`io scheduler noop registered (default)`），`deadline`/`cfq` 已编译；eMMC 整盘默认 128KiB read-ahead、128 nr_requests。
- 现有内存相关 sysctl：`vm.min_free_kbytes=32768`（busybox/memory.conf）、`vm.swappiness=10`（util-linux/swappiness.conf）；R254 已把 TCP 默认拥塞控制切到 BBR + fq，并设置 `tcp_no_metrics_save=1`、`tcp_slow_start_after_idle=0`。

## 2. 改动

### 2.1 zram 纳入镜像并默认启用

1. `projects/Amlogic-ce/devices/Amlogic-ng/options`
   - `ADDITIONAL_PACKAGES` 末尾追加 `zram`。
2. `packages/sysutils/zram/package.mk`
   - 增加构建默认：`ZRAM_SIZE_MB="${ZRAM_SIZE_MB:-1024}"`、`ZRAM_ENABLED_DEFAULT="${ZRAM_ENABLED_DEFAULT:-yes}"`（package.mk 为 shell 语法，使用参数展开而非 make `?=`）。
   - 生成 `/etc/zram.conf`：`ZRAM_SIZE_MB="1024"`、`ZRAM_ENABLED="yes"`。
3. `packages/sysutils/zram/config/zram.conf` / `zram.conf.sample`
   - 默认写入 `ZRAM_SWAPPINESS="100"`、`ZRAM_PAGE_CLUSTER="0"`；sample 补充两项说明，方便 `/storage/.config/zram.conf` 覆盖。
4. `packages/sysutils/zram/scripts/zram-swap`
   - 启动时保存并设置 `vm.page-cluster=0`（zram 无寻道成本，禁止 swap-in 预读造成的额外解压延迟）；
   - 启动时保存并设置 `vm.swappiness=100`（zram 无闪存磨损，冷匿名页换入压缩内存，优先保住 Kodi 文件缓存并避免 OOM/闪存 swap）；
   - `stop` 时恢复原 `page-cluster` 与 `swappiness` 并清理 `/run/zram-swap.*` 保存文件；
   - 保持原有 `lz4` 优先、失败回退内核默认 lzo；`swapon -p 100` 设置高优先级。
5. `packages/sysutils/zram/system.d/zram-swap.service`
   - 增加 `After=systemd-sysctl.service`，保证 zram 的 `swappiness=100` 在 systemd-sysctl 应用 `swappiness=10` 之后写入；
   - 增加 `TimeoutStopSec=15`，避免关机 swapoff 异常拖死。
6. 关闭方式（用户可逆）：复制 `/usr/config/zram.conf.sample` 为 `/storage/.config/zram.conf`，设 `ZRAM_ENABLED="no"` 后重启；不启用时 `swappiness` 保持系统默认 10。

### 2.2 脏页写回上限（`projects/Amlogic-ce/packages/linux/sysctl.d/vm.conf`）

```ini
vm.dirty_background_bytes=16777216
vm.dirty_bytes=67108864
vm.dirty_expire_centisecs=1500
```

4GB 内存默认比例阈值 10%/20% 对应约 400MB/800MB 脏数据，缩略图/数据库/日志积累时会在 SD/eMMC 上集中回写、造成 UI/播放读延迟抖动。改为 16MB/64MB/15s 字节阈值，后台写回更平滑，也缩短突然断电时的脏数据窗口；对新写入量小的播放场景无额外写放大（内核仅在达到阈值/老化时写回）。

### 2.3 块设备 I/O 调度（`projects/Amlogic-ce/packages/linux/udev.d/40-r256-io-tuning.rules`）

```udev
ACTION!="add|change", GOTO="r256_io_end"
SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", KERNEL=="mmcblk[0-9]|mmcblk1[0-9]", ATTR{queue/scheduler}="deadline", ATTR{queue/read_ahead_kb}="512", ATTR{queue/nr_requests}="128"
SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", KERNEL=="sd[a-z]", ATTR{queue/scheduler}="deadline", ATTR{queue/read_ahead_kb}="512", ATTR{queue/nr_requests}="128"
LABEL="r256_io_end"
```

- 仅匹配整盘（`ENV{DEVTYPE}=="disk"`，不含 `mmcblk0p1` 等分区；`mmcblk[0-9]|mmcblk1[0-9]` 精确匹配一位/两位盘号，`sd[a-z]` 精确匹配 USB 盘）。
- `deadline` 在 SQLite/缩略图写入与媒体读并存时提供读延迟边界，避免 `noop` 下大写入饿死读请求；`512KiB read-ahead`（`read_ahead_kb=512`）服务本地 ISO/MKV 顺序读；`nr_requests=128` 与默认一致显式锁定。
- loop/zram 不匹配，保持内核默认 `noop`；如需回退：`echo noop > /sys/block/mmcblk0/queue/scheduler` 或移除该 udev 规则。

### 2.4 TCP 流媒体缓冲（`projects/Amlogic-ce/packages/linux/sysctl.d/network.conf`）

保留 R254 的 BBR/fq 与既有参数，追加：

```ini
net.core.rmem_max=16777216
net.core.wmem_max=16777216
net.ipv4.tcp_rmem=4096 131072 16777216
net.ipv4.tcp_wmem=4096 16384 16777216
```

仅为自动调优设置 16MiB 上限（按需分配，不预占内存），用于 4K/高码率 HTTP(S)/Emby 串流在抖动链路上的吞吐稳定；`tcp_no_metrics_save=1`、`tcp_slow_start_after_idle=0`、BBR 与 fq 均保持不变。

## 3. 验证

- `bash -n packages/sysutils/zram/package.mk`、`sh -n packages/sysutils/zram/scripts/zram-swap`：通过。
- zram 脚本 mock 验证（临时 sysfs/proc、stub `modprobe/mkswap/swapon/swapoff/rmmod`）：
  - `start`：`disksize=1024M`、`comp_algorithm=lz4`、`page-cluster=0`、`swappiness=100`，保存原值 `page-cluster=7`/`swappiness=60`；
  - `stop`：恢复 `page-cluster=7`/`swappiness=60`，清理 `/run/zram-swap.*` 保存文件。
- 配置模板替换测试：`@ZRAM_SIZE_MB@`→`1024`、`@ZRAM_ENABLED_DEFAULT@`→`yes`，生成配置含 `ZRAM_SWAPPINESS="100"`、`ZRAM_PAGE_CLUSTER="0"`。
- 门禁：`bash scripts/lint.sh`（含新增/修改 shell）、`python3 -B scripts/verify-skin-clean.py`、`ant -f packages/mediacenter/kodi-theme-bluray/verify/build.xml validate audit kdk`、`bash scripts/smoke-test-dune`（含 R256 门禁块，两轮）；结果见 `docs/fix/R256_checks_push_log.md`。
- 未改内核配置/补丁、Kodi C++ 与皮肤 XML；Kodi 补丁仍 30 个、内核设备补丁仍 9 个；无镜像级构建（WB 负责）。

## 4. 风险与回滚

- zram 以压缩内存换取 OOM 余量，极限内存压力下会消耗 CPU 做 lz4 压缩/解压；本机 4GB/3.0GiB 可用，默认 1GiB zram 上限通常实际占用约 1/3；若真机发现异常 CPU 占用或延迟，可把 `/storage/.config/zram.conf` 的 `ZRAM_SIZE_MB` 降至 512 或 `ZRAM_ENABLED="no"` 关闭（重启后 `swappiness` 自动回到 10）。
- udev 仅改整盘队列参数；异常时 `echo noop > /sys/block/mmcblk0/queue/scheduler` 并删除规则即可恢复。
- `vm.dirty_*_bytes` 调小只会更早触发后台写回，不影响文件系统数据一致性语义；如遇写入放大可删除 `vm.conf` 恢复内核按比例默认。
- 网络缓冲上限提高仅在连接实际需要时分配；内存紧张时内核自动调优会回落，不会固定占用。
- 回滚步骤：从 `options` 的 `ADDITIONAL_PACKAGES` 移除 `zram`；删除 `projects/Amlogic-ce/packages/linux/sysctl.d/vm.conf`、`udev.d/40-r256-io-tuning.rules`；还原 `network.conf` 新增 4 行；还原 `packages/sysutils/zram/{package.mk,scripts/zram-swap,config/zram.conf,config/zram.conf.sample,system.d/zram-swap.service}`；版本/文档/门禁回到 beta102/R255。
