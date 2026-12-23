# R218 日志噪声治理报告（beta79）

日期：2026-12-23
范围：固件 R218（目标版本 `1.0.1R1beta79`），Kodi 补丁 111 + audio-hotplug + evrepeat
输入：`dune-logs-v5.3-20261222_215513.tar.gz`（kodi.log / kodi.old.log / journalctl / dmesg / audio-passthrough-policy.log / dune-control.log / dune-remote.log）、`dune-control.log`、`dune-remote.log`

## 1. 审计结论（仅处理可消除的固定噪声）

| 证据 | 根因 | R218 处理 |
|---|---|---|
| `kodi.log:113` / `kodi.old.log:113`：`error <general>: DBus error: org.freedesktop.DBus.Error.ServiceUnknown - The name org.freedesktop.UPower was not provided by any .service files` | `LogindUPowerSyscall` 构造函数用 `CDBusMessage::SendSystem()`；该重载在 UPower 不存在时把 DBus 错误按 `LOGERROR` 打出。设备为固定供电电视盒，无 UPower 属正常配置。 | Kodi 补丁 111：改用 `SendSystem(CDBusError&)` 重载，失败时详细错误降为 `LOGDEBUG`，保留 INFO 一行 `UPower not found, battery information will not be available`；不再出现 error。 |
| `kodi.log:235` / `kodi.old.log:235`：`warning <general>: JSONRPC: Could not parse type "Setting.Details.SettingList"`，随后 2 行 INFO `Adding ... incomplete definitions` / `Resolving ...` | JSON-RPC 描述加载顺序中，`Setting.Details.SettingList` 先于被引用的 `Setting.Details.Setting` 注册，属于 Kodi 预期前向引用；`AddType` 在检查 `missingReference.empty()` 之前无条件打 WARNING。 | Kodi 补丁 111：仅在 `missingReference.empty()`（真正解析失败）时保留 WARNING/ERROR；前向引用等待/登记/解析日志降为 `LOGDEBUG`。`AddMethod` 同类路径同步处理。 |
| `audio-passthrough-policy.log`：每次 HDMI 热插拔固定输出 3 行 `rpc_skip audiooutput.eac3/dtshd/truehdpassthrough: -32602 hidden/unsupported setting` | PCM-only sink 下 Kodi 隐藏 EAC3/DTS-HD/TrueHD 透传设置，`-32602` 已按 skip 中性处理且计入 `skip=3`，但脚本仍逐项写 INFO，每次热插拔固定 3 行噪声。 | `audio-hotplug.py` 去掉逐项 `rpc_skip` 行，保留汇总行 `skip=N` 与真实失败 `rpc_fail` 明细；自检继续覆盖 -32602 归类与基线更新条件。 |
| `journalctl.txt`：`event0`..`event5` 共 5 条 `Process '/usr/bin/evrepeat -d 500 /dev/input/eventN' failed with exit code 1` | 70-input-repeat.rules 对所有 `event*` 输入节点调用 `evrepeat`；电源键/HDMI-CEC/传感器等节点不支持 `EVIOCGREP`（返回 `ENOTTY`/`EINVAL`），工具按错误 `exit 1`，udev 记为 RUN 失败。 | evrepeat 补丁 0001：`EVIOCGREP`/`EVIOCSREP` 返回 `EINVAL`/`ENOTTY` 时静默 `exit 0`；打开失败与其它 ioctl 错误仍 `exit 1`。 |
| `kodi.log` 的 `Create - unsupported protocol(emby)`、`chapter://`、`Control 100 ... focus`、filteredmovies 并存 warning、settings 关机强杀 | 已在 R215/R217 分别修复，beta75 为旧镜像；本轮复核源码补丁/清理脚本/R217 补丁均在位，无需重复修改。 | 保留既有修复；R218 smoke 回归断言继续检查。 |
| `dune-control.log` 的 `[ess] --has usb_vfd rc=1 ok=False` | 预期负向能力探测（本机无 USB VFD），插件按命令返回码统一记 `ok=False`；仅一行 INFO，无功能影响，本轮不为此单独升级 dune-control 版本。 | 记录为预期语义；后续如统一治理插件日志再随 dune-control 版本调整。 |
| `journalctl` / `dmesg` 的 Amlogic 内核固定 probe 输出、systemd bpf-firewall/credstore、NFS sysctl 等 | 平台/上游启动噪声，dune-selftest v5.3 已归类为已知无害噪声；修改内核或 systemd 主配置风险高于收益。 | 不在 R218 修改；仍由自检归类计数，未知 error/崩溃信号继续暴露。 |
| `kodi.log` 的 `OutputPicture timeout`、`CAMLCodec::GetPicture decoder timeout` | 属于播放链路真实问题（R215 已修双层缓存/黑边扫描），需 beta79 真机复测判断是否仍出现。 | 不在日志噪声范围；按 `docs/wb-followup-R218.md` 真机复测。 |

## 2. R218 修改内容

### 2.1 Kodi 补丁 111：`kodi-111-r218-log-noise.patch`

文件：
- `xbmc/platform/linux/powermanagement/LogindUPowerSyscall.cpp`
  - 用 `CDBusError upowerError;` 配 `message.SendSystem(upowerError)`，不再触发 `Send(DBusBusType)` 的 `error.Log()` error 输出。
  - 无 UPower 时保留 INFO 提示；若 error 已置位，用 DEBUG 记录 `Upower probe: <name> - <message>`。
- `xbmc/interfaces/json-rpc/JSONServiceDescription.cpp`
  - `AddType`：`globalType->Parse` 失败先判断 `missingReference`：空则 `LOGWARNING Could not parse type`（真实错误），非空则 `LOGDEBUG Deferring type ... until type ... is defined`，仍登记 `m_incompleteDefinitions`。
  - `AddMethod`：同理，空引用保留 `LOGERROR`，前向引用为 DEBUG。
  - 登记/解析未完成定义的日志均由 INFO 降为 DEBUG。
  - 不改 JSON-RPC 行为、类型注册顺序或输出协议。

补丁已加入 `tools/emby-r146/compile_check_all.sh` 的零 fuzz 应用顺序（第 9 个，位于补丁 110 之后）。

### 2.2 audio-hotplug 降噪

文件：`packages/addons/script/dune-features/scripts/audio-hotplug.py`

- 删除逐项 `rpc_skip ... -32602 hidden/unsupported setting` 输出；`apply_policy` 仍将 -32602 计为 skip，汇总行保留 `skip=N`，基线更新条件仍为 `ok > 0 and fail == 0`。
- 真实失败仍输出最多 3 行 `rpc_fail`。

### 2.3 evrepeat 补丁

文件：`packages/sysutils/evrepeat/patches/evrepeat-0001-ignore-unsupported-repeat-ioctl.patch`

- `EVIOCGREP` 返回 `EINVAL`/`ENOTTY`：关闭 fd 后 `exit 0`（设备不支持按键重复，无需设置）。
- `EVIOCSREP` 返回 `EINVAL`/`ENOTTY`：同样静默 `exit 0`。
- `open` 失败、参数错误、其它 errno 仍保持 `exit 1`。

### 2.4 发布版本与门禁

- `projects/Amlogic-ce/devices/Amlogic-ng/options`：`DUNE_RELEASE_TAG="1.0.1R1beta79"`。
- 新增 `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta79`。
- `tools/emby-r146/compile_check_all.sh`：补丁数 8→9，加入 `P_R218` 应用与 `--patch "$P_R218"`。
- `scripts/smoke-test-dune`：R215/R216/R217 的当前版本断言更新为 beta79；新增 R218 断言（Kodi 补丁关键字与顺序、audio-hotplug 无逐项 rpc_skip、evrepeat 补丁、发布版本/文档）。
- 文档：本报告与 `docs/wb-followup-R218.md`。

## 3. 本机验证（2026-12-23）

- Kodi 补丁 111 在干净基线源码 `r183-work/xbmc-e0614...` 上 `patch -p1 --fuzz=0 --batch --dry-run` 两个文件全部通过；正式应用后源码包含 `CDBusError upowerError`、`SendSystem(upowerError)`、`Deferring type/method` 且不再含无条件 `Could not parse type "Setting.Details.SettingList"` 的 WARNING 路径。
- evrepeat 补丁对上游 0.0.1 源码零 fuzz 应用，`gcc -Wall -Wextra -O2` 编译成功；行为对比：原版 `evrepeat -d 500 /dev/null` 输出 `evdev ioctl: Inappropriate ioctl for device` 且 rc=1；补丁版同命令 rc=0 无输出；缺失设备 rc=1；无参数 rc=1。
- `python3 -m py_compile` audio-hotplug.py 通过；`python3 audio-hotplug.py --self-test` 通过。
- `scripts/smoke-test-dune`、`scripts/lint.sh -v`、`scripts/verify-kdk --strict` 结果见提交记录与交付回复。
- 本机无完整 CoreELEC 交叉构建树，未编译 `kodi.bin` 与 evrepeat 目标二进制；由 WB 按 `docs/wb-followup-R218.md` 构建 beta79 并回传构建日志。

## 4. 提交记录

- 见 `git log --oneline -3`（R218 提交：`fix(r218): quiet residual Kodi/audio-hotplug/evrepeat log noise (beta79)`）。
