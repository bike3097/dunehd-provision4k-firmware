# R274：beta117 仍启动循环——DHD 101 源码模块固件下载阶段触发硬复位，恢复 103 可启动模块

## 1. 用户反馈与新 boot-trace 证据

用户刷入 `1.0.1R1beta117` 后仍反馈“依旧自动重启，无法进入桌面”，回传最新 `/flash/boot-trace/`：

- `boot-count=2`，两次均在约 10~13s 中断并回退 Android；
- boot header：内核 `4.9.269 #1 SMP PREEMPT Sat Dec 26 23:32:59 CST 2026`，DTB `Tencent Aurora Box 4pro (CoreELEC NG)`，`hdmichecksum=0x85f30000`（HDMI EDID 有效）；`reset_hard=no`、`reset_soft=no`、`kodi_FAILED=no`，`kodi_alive=0`；
- 两次均已执行 `early_pstore=pstore_fs=mounted; /sys/fs/pstore empty; /var/lib/systemd/pstore empty`：R273 已修复 pstore 挂载，但 ramoops 仍未留下 panic 记录（或为不受 ramoops 捕获的硬复位/挂起），因此不能依赖 pstore 定因；
- 没有 `prev-kodi-*.log`：两次复位前 Kodi 尚未启动并写出日志；
- 实时尾部 `live-*.log` 与 `boot-*.log` 对齐后，中断点非常明确：

| 启动 | M1 | alive 最后一条 | live 最后 dmesg |
|---|---|---|---|
| boot-1 | 9.27s | 10.51s | 10.478s 加载 **DHD 101** `_dhd_module_init: in Dongle Host Driver, version 101.10.591.33.20 (20230725-3)(gdbe2bd9)`；11.312s 打开固件；11.538s `dhdpcie_download_code_file Using SINGLE image (size 980757)` 后无日志（live 最后写入 11.57s） |
| boot-2 | 11.55s | 12.44s | 11.585s 加载同一 DHD 101；12.178s `config.txt (498 bytes) open success` 后无日志（live 最后写入 12.33s） |

两次 wipe/重启窗口都落在 **DHD 101 模块开始下载固件之后**，且 boot-2 在 12.178s 之后仍有 12.33/12.44 的存活记录，随后 1 秒级轮询再无输出，符合“驱动路径在 ~12.5–13.3s 触发内核 panic/致命异常，随后 hard reset”的特征（若仅进程卡死，userspace 采样仍应继续；若 watchdog 慢杀也应有后续 alive 行）。

## 2. 根因判断

- R273 已默认关闭 `smp-affinity.sh` 的 IRQ 亲和改写（`SMP_AFFINITY_ENABLE=no` 直接 exit 0）；beta117 仍失败，**smp-affinity 不是当前原因的充分解释**，可排除其为主因。
- R265 只为 101 源码构建过滤了 `-DDHD_FW_COREDUMP`，消除了 `DUMP_MEMFILE_BUGON`/`BUG_ON(1)` 字符串；但 beta110~117 沿用的 `101.10.591.33.20` 模块从未在真机确认能进入桌面，且本次实时日志首次把失败点钉在 `dhdpcie_download_code_file()` 的固件下载阶段。
- 同一内核（`Dec 26 23:32:59` 构建）下，**103.20.56.42 预编译模块**在 `beta109-hotfix2` 中已实测：M1=10.34s、M2=16.58s、M3=29.91s 进桌面，Kodi 运行，WiFi 固件下载成功并注册 `wlan0`；`beta105` 同样使用该模块正常进桌面。
- 101 源码模块与 103 预编译模块的加载/固件下载日志行为存在关键差异，且 101 在本机固件下载路径触发复位；在无法本地串口/无 aarch64 真机调试的条件下，**先恢复已验证可启动的 103 模块是唯一有真机成功证据的修复路径**。

## 3. R274 代码改动

1. **恢复 103.20.56.42 预编译 `dhdpci.ko` 到 kernel-overlays**
   - 路径：`projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko`
   - 来源：提交 `f9b5a252ff`（R86/beta23 引入）中的原文件；
   - 大小 3,009,968 B，SHA256 `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`，版本串 `103.20.56.42(20260506-3)(ab62e2f)`，vermagic `4.9.269 SMP preempt mod_unload modversions aarch64`。
   - `kernel-overlays-setup` 会将该文件放入运行时模块路径，`ap6xxx-aml` 启动加载的即是 103 模块（beta105/hotfix2 已按同一机制工作）。
2. **`ap6xxx-aml/package.mk`（Amlogic-ng）安装阶段剔除 101 构建的 `dhdpci.ko`**
   - `makeinstall_target()` 在 `find ... *.ko | cp` 后新增：
     ```sh
     if [ "$DEVICE" = "Amlogic-ng" ]; then
       rm -f ${INSTALL}/$(get_full_module_dir)/${PKG_NAME}/dhdpci.ko
     fi
     ```
   - 避免 WB 全量构建/重编 `ap6xxx-aml` 时把 101 源码 `dhdpci.ko` 再次装入镜像或覆盖设备文件系统中的 103 模块；Amlogic-ne 使用自己的 `package.mk`，不受影响。
3. **`dune-selftest.sh` 升至 v6.11**
   - 运行态识别 DHD 版本（解析 dmesg `Dongle Host Driver, version <ver>`）；仅当版本为 `103.20.56.42*` 时：
     - 允许该模块已知的版本符号告警（`disagrees about version of symbol` 1..400 行、`KERNEL_VERSION = 4.9.255` 等）并输出 `info`（不伪装成 PASS）；
     - 仅当 `__local_bh_enable_ip` 的 `WARNING: CPU:` 恰好 1 次时，从崩溃扫描输入中剥离该 WARNING 块（最多 80 行，遇到 `---[ end trace` 结束），其余任何 `WARNING: CPU:` / `Call trace:` / `Oops` / `panic` / `BUG:` 仍全量判 FAIL；
     - 若告警超出已知基线（mismatch=0/超过 400、warning>1 或 DHD 相关行异常增多），仍判 FAIL。
   - 20s 节把原来的“103 overlay 必须不存在”改为“overlay 必须为 `103.20.56.42` 已知可启动模块”，遇到 101 或未知版本判 FAIL；
   - 无 `modinfo` 的 mock 环境用 103 模块 SHA256 兜底识别版本。
4. **`scripts/smoke-test-dune`**
   - R261 门禁改为断言 103 overlay 存在且 SHA256 为 `d18b81e6…`，并断言 `package.mk` 的 Amlogic-ng 剔除逻辑存在；
   - 所有 selftest 版本断言同步至 `6.11`；
   - 新增 R274 门禁：正例（103 已知告警块 + 版本符号告警）必须 `FAIL=0` 且输出 `R274 DHD 启动优先回退` PASS；负例（额外真实 WARNING / 101 残留）必须分别触发 `内核崩溃信号` FAIL 与 `R261 DHD 驱动匹配` FAIL；并校验本文档与交接单存在。
5. **未改**：内核 4.9.269、Image.lzo、DTB、Kodi、libasound 1.2.11、虚拟环绕插件/菜单、`smp-affinity.sh`（保持默认关闭）、`boot-trace.sh`；`DUNE_RELEASE_TAG` 仍为 `1.0.1R1beta117`，由 WB 构建时升版并在回执中记录。

## 4. 已知取舍（必须如实记录）

- 103 模块在 4.9.269 上会打印约 133~272 行 `dhdpci: disagrees about version of symbol ...`，并在 ISR 首次触发 1 次 `WARNING: CPU ... at __local_bh_enable_ip`（`osl_spin_unlock → dhd_os_wake_lock → dhd_sched_dpc → dhdpcie_bus_isr`），随后 `Disabling lock debugging due to kernel taint`；在 `beta105`、`beta109-hotfix2` 真机均**未导致 panic 或重启**，Kodi、WiFi 正常。
- 本轮优先级是“恢复进桌面”；因此接受这两项已知非致命告警，selftest 仅对 103 版本做有界归类，绝不掩盖其它崩溃信号。后续若要恢复 0 告警，需要单独修复 101 源码模块固件下载路径后再做真机 A/B，不应在启动故障未闭环前继续切回 101。

## 5. 本地验证

见 `docs/fix/R274_checks_push_log.md`（包含 `sh -n`、selftest 正负 mock、`scripts/smoke-test-dune`、`scripts/lint.sh -v` 结果）。真机验收待 WB 构建 beta118 后回填。

## 6. 真机验收（beta118）

1. 刷入后连续冷启动 3 次：均进入 CoreELEC 桌面（不再约 10~13s 回退 Android）；`/flash/boot-trace/boot-<n>.log` 出现 M1/M2/M3 与 `DESKTOP REACHED`。
2. `lsmod | grep dhdpci` 驻留；`dmesg | grep 'Dongle Host Driver, version' | tail -1` 为 `103.20.56.42`；WiFi 列表可见并可连接，或 `wifi-selfheal.log` 记录 `wlan0` 健康。
3. 运行 `sh /usr/lib/coreelec/dune-selftest.sh`，确认 `FAIL=0`，且输出 `R274 DHD 启动优先回退` PASS、`R261 DHD 驱动匹配` 为 info 说明（103 已知告警，不计 FAIL）。
4. 若仍失败：回传整份 `/flash/boot-trace/`（含 `live-*.log`、`boot-*.log`、`dmesg-*.log`、`pstore-*`），并记录是否已改用旧版恢复包；同时保留 `dmesg | grep -iE 'dhdpci|dhd|WARNING|Call trace|panic'` 输出。
