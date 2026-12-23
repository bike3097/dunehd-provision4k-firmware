# WB 交接：R218 beta79 构建与真机验收（日志噪声治理）

## 需要 WB 构建机执行

1. 基于 `coreelec-21-cpm` 最新提交（R218）执行 CoreELEC 增量/clean 构建，产出 beta79 镜像（`DUNE_RELEASE_TAG="1.0.1R1beta79"`）。
2. 确认以下内容进入镜像：
   - Kodi 补丁 111 `kodi-111-r218-log-noise.patch` 已应用（`LogindUPowerSyscall.cpp` 含 `CDBusError upowerError` / `SendSystem(upowerError)`，`JSONServiceDescription.cpp` 含 `Deferring type` / `LOGDEBUG` 前向引用路径）；kodi.bin 需重新编译（本次修改 C++ 源码，不是纯脚本变更）。
   - evrepeat 包补丁 `packages/sysutils/evrepeat/patches/evrepeat-0001-ignore-unsupported-repeat-ioctl.patch` 已应用并重新安装 `/usr/bin/evrepeat`（二进制需重新构建）。
   - `audio-hotplug.py` 更新进入镜像（无逐项 `rpc_skip` 输出）。
   - `/usr/lib/kodi/kodi-config` 中 `filteredmovies-stale-cleanup` 调用仍保留（R217 回归）。
3. 回传构建日志、镜像校验和与 beta79 版本号证据；本机无完整 CoreELEC 交叉构建树。

## 真机验收（Dune HD Pro Vision 4K，beta79）

| 项 | 操作 | 预期 |
|---|---|---|
| Kodi UPower 噪声 | 开机后检查 `kodi.log` | 无 `error <general>: DBus error: ... org.freedesktop.UPower`；仍可看到 INFO `UPower not found, battery information will not be available` 与 `Selected Logind/UPower as PowerSyscall` |
| Kodi JSONRPC 噪声 | 开机后检查 `kodi.log` | 无 `warning <general>: JSONRPC: Could not parse type "Setting.Details.SettingList"`；无 `Adding ... incomplete definitions` / `Resolving ...` 的 INFO 噪声（开启 debug 日志时才应看到 DEBUG Deferring 行） |
| audio-hotplug 噪声 | 开机/HDMI 热插拔后检查 `/storage/.kodi/temp/audio-passthrough-policy.log` | `applied ok=... skip=3 fail=0` 汇总行仍在；无 `rpc_skip audiooutput.*` 行；若真失败仍应有 `rpc_fail` |
| evrepeat udev 失败 | 开机后执行 `journalctl -b \| grep -E "evrepeat.*failed"` | 0 条命中 |
| 开机/关机回归 | 开关机一次，检查 `kodi.old.log` | 仍无 filteredmovies 并存 warning；仍无 settings 5s 强杀/SystemExit traceback（R217 回归）；如出现需回传完整日志 |
| 播放链路回归 | 播放 Emby MKV + Emby ISO，检查 `kodi.log` | 无 `unsupported protocol(emby)`、`unsupported protocol(chapter)`、`Control 100 ... focus` warning；观察 `decoder timeout` 是否仍出现，如出现请记录片源/时间点/是否音轨切换 |
| 自检与日志包 | 运行 `dune-selftest` v5.3 并回传日志包 | 核心项无 FAIL；日志包包含更新后的 `kodi.log`、`kodi.old.log`、`journalctl.txt`、`audio-passthrough-policy.log` |

## 已知限制与说明

- R218 只处理可在固件/脚本侧消除的固定噪声；`dmesg/journal` 中 Amlogic 内核固定 probe 输出、systemd bpf-firewall/credstore、NFS sysctl 等平台上游噪声未改动，继续由 selftest v5.3 归类为已知无害噪声并保留未知 error 告警。
- `dune-control.log` 的 `[ess] --has usb_vfd rc=1 ok=False` 是预期负向能力探测，仅 INFO 一行，本轮未为此单独升级 dune-control（仍 1.0.15）。
- `decoder timeout` 与 `OutputPicture timeout` 属播放链路问题，不属于日志噪声；R215 修复后需用 beta79 真机日志确认是否消失。
- DuneRemote v1.3.11 建议一并安装复测 v1.3.9 遗留的 WebSocket 降级日志与 TinyPPI 连接。

## WB 构建回填（2026-12-23，beta80 合入，暂不发布）

- 9 个 Kodi 补丁（101.50→111）零 fuzz，34/34 真实交叉 flags 编译检查通过；kodi.bin 含 `Deferring type`、R215 `skipping Emby/FastVFS active-area scan`；evrepeat 包补丁已重装。
- `dune-selftest.sh` v5.3 SHA `5ab8988946b790381fc33186d59d119371d06d29af09e41baf3b746684902588`（源码与安装树一致）。
- 门禁：`ci-local.sh` 11/11 PASS，`smoke-test-dune` PASS=443 FAIL=0 SKIP=29，`lint.sh -v` FAIL=0 SKIP=0，`asan-aarch64.sh` PASS 8 组参数。未发布、未推送；真机验收待用户执行。完整事实见 `docs/fix/BETA80_WB_BUILD_RECEIPT.md`。
