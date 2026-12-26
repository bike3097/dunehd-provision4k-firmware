# R254 / beta101 WB 构建与真机验收交接单

## 一、本轮范围与基线

- 基线：`1.0.1R1beta100`（R253 已推送，未 WB 构建，Kodi 30 补丁）。
- 本轮：`1.0.1R1beta101`，只改 Amlogic 4.9.269 内核补丁、内核配置、内核 sysctl 默认参数、README/门禁/文档；不改 Kodi C++、皮肤、插件、dune-selftest。
- 新增内核资源：
  1. `projects/Amlogic-ce/devices/Amlogic-ng/patches/linux/linux-12-r254-stable-security-backports.patch`
     - 304 个 Linux 4.9 LTS 稳定提交（安全与稳定性修复，4.9.269→4.9.337 精选回填），228 个文件，+2534/-1102 行；提交清单 `docs/fix/R254_upstream_backports.tsv`（297 clean + 7 适配）。
  2. `projects/Amlogic-ce/devices/Amlogic-ng/patches/linux/linux-13-r254-irq-debug-static-key.patch`
     - `debug_lockup` 的 `irq_check_en` 改 static key，默认关闭时 `arch_local_irq_save/enable/restore` 不再调用 `irq_trace_start/stop`；4 个文件，+34/-6 行。
- 配置改动：
  - `projects/Amlogic-ce/devices/Amlogic-ng/linux/linux.aarch64.conf`：`CONFIG_BPF_UNPRIV_DEFAULT_OFF=y`、`CONFIG_SLAB_FREELIST_RANDOM=y`、`CONFIG_STRICT_DEVMEM=y`、`# CONFIG_IO_STRICT_DEVMEM is not set`、`# CONFIG_DEVKMEM is not set`、`# CONFIG_SCHEDSTATS is not set`、`CONFIG_DEBUG_ATOMIC_SLEEP=y`（WB beta103 修正：R254 原禁用该项导致内核不导出 `__might_sleep`，`ap6xxx-aml/dhdpci.ko` 加载失败，故回退为 `=y`）、`CONFIG_DEFAULT_BBR=y`、`# CONFIG_DEFAULT_CUBIC is not set`、`CONFIG_DEFAULT_TCP_CONG="bbr"`。
  - `projects/Amlogic-ce/packages/linux/sysctl.d/qdisc.conf`：`net.core.default_qdisc = fq`。
  - `projects/Amlogic-ce/packages/linux/sysctl.d/network.conf`：`net.ipv4.tcp_congestion_control=bbr`、`net.ipv4.tcp_slow_start_after_idle=0`，保留 `tcp_no_metrics_save=1`。
- 版本/门禁：`options` 升 `1.0.1R1beta101`；`release-notes-1.0.1R1beta101`；README；`scripts/smoke-test-dune` 版本断言更新并新增 R254 门禁块；文档三件套 `R254_kernel_optimization.md`、`R254_checks_push_log.md`、本交接单 + `R254_upstream_backports.tsv`；设备内核补丁 7→9 个（Kodi 补丁仍 30 个）。

## 二、WB 构建步骤

1. 拉取并确认基线：
   ```sh
   git fetch origin coreelec-21-cpm
   git reset --hard origin/coreelec-21-cpm
   git log -3 --oneline
   ```
   确认 HEAD 为本轮 R254 提交（`R254: ... beta101`）；工作树干净。
2. 核对资源与配置：
   - `projects/Amlogic-ce/devices/Amlogic-ng/options` 中 `DUNE_RELEASE_TAG="1.0.1R1beta101"`；
   - `projects/Amlogic-ce/devices/Amlogic-ng/patches/linux/` 共 9 个 `.patch`，包含 `linux-12-r254-stable-security-backports.patch`、`linux-13-r254-irq-debug-static-key.patch`；
   - `grep -E 'BPF_UNPRIV_DEFAULT_OFF|SLAB_FREELIST_RANDOM|STRICT_DEVMEM|DEVKMEM|SCHEDSTATS|DEBUG_ATOMIC_SLEEP|DEFAULT_BBR|DEFAULT_TCP_CONG' projects/Amlogic-ce/devices/Amlogic-ng/linux/linux.aarch64.conf` 与上文一致；
   - `projects/Amlogic-ce/packages/linux/sysctl.d/` 内容与上文一致。
3. 干净解包构建 beta101（不要复用旧 `linux` 构建目录的 `.config`/对象）：
   ```sh
   make clean
   PROJECT=Amlogic-ce DEVICE=Amlogic-ng make image
   ```
   - 构建日志确认 `linux-12`/`linux-13` 零 fuzz 应用、无 `.rej`/`.orig`；
   - 确认 `oldconfig` 后 `build/.../linux/.config` 中上述 10 个配置项仍生效（尤其 `CONFIG_BPF_UNPRIV_DEFAULT_OFF=y`、`CONFIG_DEFAULT_TCP_CONG="bbr"`、`CONFIG_STRICT_DEVMEM=y`）；
   - 确认内核 `Image` 与 `modules_install` 均通过；重点查看 Bluetooth/DVB/ALSA/USB/CIFS/ext4/UDF 相关模块是否全部编译成功；
   - 记录镜像文件名、大小、SHA256 与构建工具链版本。
4. 门禁两轮（WB 侧按既有流程）：
   - `scripts/lint.sh`、`scripts/smoke-test-dune`、`tools/emby-r146/compile_check_all.sh`、皮肤/DTB/音量曲线等门禁按历任流程执行，确认 R254 新门禁块通过；
   - 本轮本地沙箱交叉编译与门禁记录见 `docs/fix/R254_checks_push_log.md`。

## 三、真机验收（刷 beta101 后）

1. **启动与内核健康**
   - 连续冷启动 3 次到主界面，无 panic、无卡 logo；`dmesg | grep -Ei 'BUG:|WARNING:|Oops|Call Trace|kcmp|KASAN|slab|refcount'` 无新增异常；
   - `dmesg | grep -Ei 'soft lockup|RCU stall|IRQRatio___ERR|SIRQLong___ERR'`：正常播放/待机基线不因本轮新增告警；若做 WiFi 压测，与 R251 相同口径观察 `__do_softirq` 是否仍锁死。
2. **配置生效核对**
   - `cat /proc/sys/kernel/unprivileged_bpf_disabled` → `2`；root 执行 `sysctl -w kernel.unprivileged_bpf_disabled=0` 应成功，再恢复 `2` 或保留现场；
   - `sysctl net.ipv4.tcp_congestion_control net.core.default_qdisc` → `bbr` / `fq`；`tc qdisc show dev wlan0` 默认 qdisc 为 `fq`（若 `wlan0` 名称以实际为准）；`sysctl net.ipv4.tcp_slow_start_after_idle` → `0`；
   - `ls -l /dev/kmem` 不存在；`grep -E 'STRICT_DEVMEM|BPF_UNPRIV|SLAB_FREELIST|SCHEDSTATS|DEBUG_ATOMIC' /proc/config.gz | gunzip`（如开启 IKCONFIG）对应配置为预期；`zcat /proc/config.gz` 不可用时看 `/usr/lib/modules/$(uname -r)/...` 或构建 `.config`。
3. **功能回归**
   - Wi-Fi 5GHz 连播连续剧/4K DV 影片各 ≥30 分钟：SSH 保持连接，播放无异常卡顿/解码 reset 洪泛，`kodi.log` 不出现新增 FastVFS 报错；对比 beta96/beta100 的 WiFi soft lockup 现象；
   - 本地 ISO/MKV、SMB/CIFS 共享、UDF 挂载（蓝光/ISO）、ext4 读写、蓝牙遥控器配对重连各走一次备份场景；
   - 播放 4K DV、截屏、FastVFS 进度/片尾、海報墙返回、Emby 同步回归按 R251–R253 交接单执行，确认内核变更未引入显示/解码/网络侧回归；
   - 重点检查原厂 DV/AI PQ 配置链路（`dovi5-apply`/AI PQ 设置）：若出现配置失败，确认是否与 `CONFIG_STRICT_DEVMEM=y` 限制 `/dev/mem` 访问 RAM 有关，记录 `dmesg` 与失败点。
4. **性能对比（可选但建议）**
   - 记录启动时间、待机 CPU 占用、`/proc/interrupts` 增量、Wi-Fi 大文件连续播放 5 分钟的平均码率/卡顿次数，与 beta100 对比（同片源/同网络）；
   - 如需验证 `debug_lockup` 开关：`echo 1 > /sys/kernel/debug/lockup/irq_check_en` 后应仍能触发原 `IRQ____ERR` 跟踪；恢复 `echo 0` 后无跟踪开销。

## 四、问题处理与回滚

- 若仅网络策略异常：先执行 `sysctl -w net.ipv4.tcp_congestion_control=cubic; sysctl -w net.core.default_qdisc=fq_codel` 做 A/B 定位，再决定是否回退两份 sysctl 配置；
- 若出现启动/驱动异常，优先用 `dmesg` 定位到具体回填子系统，临时移除 `linux-12-r254-stable-security-backports.patch` 或 `linux-13-r254-irq-debug-static-key.patch` 重编定位；完整回滚步骤见 `docs/fix/R254_kernel_optimization.md` 第 5 节；
- 如需保留现场：导出完整 `dmesg`、`/proc/config.gz`（或构建 `.config`）、`sysctl -a`、`tc qdisc show`、`kodi.log` 与播放起止时间。

## 五、已知边界

- 4.9.337 是 Linux 4.9 LTS 最终版本；本轮未回填 4.9.337 之后 EOL 后主线新 CVE，也未包含需大改 arm64 entry/errata 的 Spectre-BHB 系列（见 R254 报告剩余风险）；
- 本机验证为沙箱 gcc 11.4 aarch64 交叉编译（产物仅用于语法/链接与配置验证，不直接发布）；正式镜像必须由 WB 使用生产工具链重建并完成真机验收。