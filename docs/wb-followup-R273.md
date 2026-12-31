# R273 beta116 仍启动循环（回退 Android）WB 构建交接

- 目标版本：建议 `1.0.1R1beta117`（beta116 已发布；本轮为启动故障应急修复 + 取证补强，不改内核/DTB/dhdpci.ko/Kodi/ALSA 用户态/虚拟环绕）
- 分支：`coreelec-21-cpm`；源码改动见本次 R273 提交（`smp-affinity.sh`、`boot-trace.sh`、`scripts/smoke-test-dune`、文档）
- 真机依据：新 `boot-trace.zip` 显示 beta116 三次启动均约 8.5~12s 后中断并回退 Android；HDMI EDID 有效（`hdmichecksum=0x85f30000`）；`early_pstore=none` 是因为 CoreELEC 未挂载 pstore 的取证缺陷，不能据此排除 panic；beta105（R261 修复 smp-affinity 前）可正常进桌面，beta107 起连续失败。

## 改动范围

1. `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/coreelec/smp-affinity.sh`
   - 新增默认关闭闸门：`SMP_AFFINITY_ENABLE=no`（默认）直接 `exit 0`，不再写任何 `smp_affinity`，恢复 beta105 实际 no-op 行为；
   - 启用方式：`echo 'SMP_AFFINITY_ENABLE=yes' > /storage/.config/smp-affinity.conf`（保留供后续 A/B）。
2. `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/boot-trace.sh`
   - 复制前 `mount -t pstore pstore /sys/fs/pstore`，修复 `early_pstore=none` 假阴性；保留 `/proc/last_kmsg`；
   - 早抓上一轮 `kodi.log`/`kodi_crash.log`/`wifi-selfheal.log` 到 `prev-*-<n>.log`；
   - 启动前 60 秒把 dmesg 新增行写入 `live-<n>.log` 并单文件 fsync；
   - M1 + 首次快照移到全局 `sync` 之前；前 30 秒采样间隔 1s（之后 3s），仍 180s 有界收尾。
3. `scripts/smoke-test-dune`
   - 新增 R273 门禁：smp-affinity 默认关闭闸门在 assign_irq 之前、boot-trace pstore 挂载/prev/live/fsync/1s 采样/M1 顺序断言。
4. 未改：内核 4.9.269、Image.lzo、DTB、`dhdpci.ko`、Kodi、alsa-lib/alsa-utils、vsurround 插件与菜单、dune-selftest 版本（仍 v6.10）。

## 需要重编/重打包

- 重编 `dune-features`（如镜像打包包含该包）或直接同步 `boot-trace.sh` / `smp-affinity.sh` 到镜像；按现有发布流程升版 `1.0.1R1beta117`、生成新的 tar 与 `Generic.img.gz`、更新站点与回执。

## 构建产物必检项（beta117 回执请逐项记录）

1. `/etc/os-release` `VERSION="1.0.1R1beta117"`、`/etc/release-notes` 首行为 beta117；`dune-selftest.sh` 仍 `SELFTEST_VER="6.10"`（若 WB 流程需要可同步记录 SHA256）。
2. 镜像内 `/usr/lib/coreelec/smp-affinity.sh` 含 `R273`、`SMP_AFFINITY_ENABLE:-no`、`if [ "${SMP_AFFINITY_ENABLE:-no}" != "yes" ]; then exit 0`，且该闸门位于第一条 `assign_irq 'dhdpcie:*' 1` 之前；记录 SHA256。
3. 镜像内 `/usr/lib/libreelec/boot-trace.sh` 含 `mount -t pstore pstore /sys/fs/pstore`、`pstore_fs=`、`prev-kodi-`、`live-`、`fsync(fd)`、`sleep 1`、`MILESTONE M1 trace_start`；记录 SHA256。
4. `Image.lzo`、`dtb.img`、`dhdpci.ko`、`kodi.bin`、`libasound.so.2.0.0` 与 beta116 完全一致（记录 SHA256）。
5. 源码树门禁：`scripts/smoke-test-dune`（含 R273 新断言）、`scripts/lint.sh -v`、`compile_check` 全绿；回执写明 PASS/FAIL/SKIP 数值。

## 真机验收清单（beta117，刷入后逐项回填）

1. 刷入后首次启动能进 CoreELEC 主界面（不再约 10s 回退 Android）；连续冷启动/重启 3 次均可进桌面；`/flash/boot-trace/boot-<n>.log` 出现 M1/M2/M3 与 `DESKTOP REACHED`。
2. 默认未启用 smp-affinity：`/storage/.config/smp-affinity.conf` 不存在；`systemctl status smp-affinity.service` 为 active (exited) 但无亲和性改写（可用 SSH 读 `/proc/irq/*/smp_affinity` 对照：dhdpcie IRQ 不再是脚本指定的 CPU1 独占）。WiFi 可连、可播放。
3. 若仍然循环：回传整份 `/flash/boot-trace/`（必须包含新出现的 `live-*.log`、`prev-kodi-*.log`、`pstore-*` 与 `early_pstore=` 行）；同时说明是否拔掉 HDMI 或关电视后冷启动能进桌面。
4. 若恢复进桌面：补充确认 WiFi 可用、Kodi 音频/播放正常；保留 `/storage/.config/smp-affinity.conf` 不创建，后续再决定是否做 `SMP_AFFINITY_ENABLE=yes` 的受控 A/B。

## 回滚/边界

- 回滚 smp-affinity：删除 `/storage/.config/smp-affinity.conf` 即保持默认关闭；本轮改动没有删除原 IRQ 映射代码，仅默认不执行。
- 本轮根因假设（R261 smp-affinity 第一次真正写 IRQ 亲和性触发异常）尚需 beta117 真机验证；取证补强用于在仍未恢复时直接拿到 panic/last dmesg，不再重复盲猜。
