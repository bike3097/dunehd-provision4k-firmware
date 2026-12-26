# R256 WB 交接单：CoreELEC 底层内存/IO/网络优化（beta103）

- 固件版本：`1.0.1R1beta103`（源码修复，未 WB 构建）
- 皮肤版本：`2.0.0~rc175`（未改）
- 分支：`coreelec-21-cpm`；仓库 `github-dune:bike3097/dunehd-provision4k-firmware.git`
- 本轮无内核补丁/Kodi 补丁/皮肤/插件变更；仅 CoreELEC 系统层 zram、sysctl、udev 与 options/版本/文档/门禁。

## 1. 需要 WB 构建并确认的内容

1. 干净拉取 `coreelec-21-cpm` 至 R256 提交。
2. 按既有流水线构建 `1.0.1R1beta103` 镜像；构建日志确认 `zram` package 被纳入（`ADDITIONAL_PACKAGES`），镜像内存在：
   - `/usr/lib/libreelec/zram-swap`（0755）
   - `/etc/zram.conf`（期望 `ZRAM_SIZE_MB="1024"`、`ZRAM_ENABLED="yes"`、`ZRAM_SWAPPINESS="100"`、`ZRAM_PAGE_CLUSTER="0"`）
   - `/usr/lib/systemd/system/zram-swap.service` 且已 enable（`wants`/`multi-user.target.wants` 或 basic.target.wants 链接存在）
   - `/usr/lib/sysctl.d/vm.conf`、`/usr/lib/sysctl.d/network.conf`（含新增 4 行）、`/usr/lib/udev/rules.d/40-r256-io-tuning.rules`
   - `/etc/os-release` 与 `/etc/release-notes` 为 `1.0.1R1beta103`，皮肤仍 `2.0.0~rc175`。
3. 真机从 beta102 覆盖升级/刷入后，运行 `dune-selftest v6.4` 与 `scripts/smoke-test-dune`。

## 2. 真机验收命令与期望

```sh
uname -r                                  # 4.9.269
lsmod | grep -E 'zram|zsmalloc'           # zram 已加载
cat /proc/swaps                           # /dev/zram0，Priority=100，大小约 1024M
cat /sys/block/zram0/comp_algorithm       # 含 [lz4]
cat /sys/block/zram0/disksize             # 1073741824
cat /proc/sys/vm/swappiness               # 100
cat /proc/sys/vm/page-cluster             # 0
cat /proc/sys/vm/dirty_background_bytes   # 16777216
cat /proc/sys/vm/dirty_bytes              # 67108864
cat /proc/sys/vm/dirty_expire_centisecs   # 1500
cat /sys/block/mmcblk0/queue/scheduler    # [deadline]（loop/zram 保持 [noop]）
cat /sys/block/mmcblk0/queue/read_ahead_kb # 512
cat /sys/block/mmcblk0/queue/nr_requests   # 128
sysctl net.core.rmem_max net.core.wmem_max net.ipv4.tcp_rmem net.ipv4.tcp_wmem \
       net.ipv4.tcp_congestion_control net.core.default_qdisc
# rmem_max/wmem_max=16777216；tcp_rmem=4096 131072 16777216；tcp_wmem=4096 16384 16777216；
# tcp_congestion_control=bbr；default_qdisc=fq
systemctl is-active zram-swap.service     # active
systemctl --failed --no-legend            # 空
```

### 场景回归

1. **高码率播放**：4K DV/HEVC 或蓝光 ISO 播放 10 分钟，确认无新增 `decoder timeout`、卡顿、CPU 异常（zram 空闲时不应有压缩活动）；`/proc/swaps` 有 zram。
2. **内存压力**：连续打开 Emby 海报墙/扫描同步/播放切换，观察 `MemAvailable` 与 `swappiness` 下 zram `mem_used_total`（`/sys/block/zram0/mm_stat` 第一列）增长后不 OOM、不崩溃；压力结束无持续 swap-in 抖动。
3. **存储 I/O**：边播放本地 ISO/大 MKV 边触发缩略图/数据库写入，确认菜单/播放无偶发长卡顿；`iostat`/`/proc/diskstats` 无异常错误；`dmesg` 无 MMC 错误。
4. **网络**：WiFi 看连续剧/4K 串流 15 分钟，确认与 beta102 一致或更稳，无断流/重连异常；SSH 交互正常。
5. **关机/重启**：执行 `systemctl restart zram-swap` 与正常关机/重启；重启后 `/proc/swaps` 重新出现 zram、`swappiness=100`；手动 `systemctl stop zram-swap` 后 `swappiness` 恢复 `10`、`page-cluster` 恢复内核默认（3）。
6. **关闭开关**：创建 `/storage/.config/zram.conf` 写 `ZRAM_ENABLED="no"` 后重启，`/proc/swaps` 无 zram、`swappiness=10`；删除配置后重启恢复。

## 3. 回滚

- 临时关闭：`/storage/.config/zram.conf` 设 `ZRAM_ENABLED="no"` 后重启。
- 代码回滚见 `docs/fix/R256_coreelec_lowlevel.md` 第 4 节；无需回退内核/Kodi/皮肤。
- 若真机出现无法定位的存储异常，可先删除 `/usr/lib/udev/rules.d/40-r256-io-tuning.rules` 并 `echo noop > /sys/block/mmcblk0/queue/scheduler` 隔离变量。
- 若出现 CPU 占用异常，先将 zram 关闭再复测，回传 `dmesg`、`journalctl -b`、`/proc/swaps`、`/proc/meminfo`、`/proc/vmstat` 与播放时 `top`/CPU 摘要。
