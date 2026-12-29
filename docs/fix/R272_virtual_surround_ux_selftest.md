# R272 虚拟环绕覆盖检查、听感预设与自检完善（beta115 回执后续）

## 1. 当前问题（系统化定位结论）

基于 beta115 回执（`docs/fix/BETA115_WB_BUILD_RECEIPT.md`，无失败项）与 R269–R271 复核，当前没有会导致刷入失败或插件无法加载的确定性故障；剩下的是「开启后可能无效却无提示」「听感参数不够直观」「真机自检无虚拟环绕证据」三类体验/可诊断问题：

| # | 问题 | 根因 | 影响 |
|---|---|---|---|
| 1 | 菜单/CLI 开启虚拟环绕后可能完全无效 | 覆盖模板只包装 `pcm.hdmi` / `pcm.surround71`，且插件只处理 2 声道；若 Kodi `audiooutput.audiodevice` 为 `ALSA:default` 等或 `audiooutput.channels` 非 2.0（Kodi 枚举 `1`=2.0、`2`=2.1 等），开启操作仍返回成功、界面无告警 | 用户以为已开启，实际仍走 stock 或 3+ 声道直通，表现为“没效果” |
| 2 | 真机自检无虚拟环绕证据 | `dune-selftest` v6.9 的 20 节检查未覆盖虚拟环绕插件/模板/默认隔离/运行态/Kodi 输出设备；日志包也未采集 `vsurround.conf`/状态输出 | 真机回传日志无法自动判断虚拟环绕安装与状态，只能手工 SSH |
| 3 | 听感参数只有一组保守默认值且缺少试听指引 | 仅能通过 `set width=...` 逐项调参；中置对白按设计保留，纯单声道节目听不出变化，容易被误判为无效 | 用户试听方式不对或用单声道内容测试时误判；想增强/减弱没有快捷档位 |
| 4 | 多声道场景缺少明确提示 | 插件对 1 声道和 3..8 声道逐字节直通（保透传/不降声道），但状态未显示 Kodi 声道设置，用户不知道 5.1/7.1 PCM 不会处理 | 用户设置为多声道后开启仍无效果且不知原因 |

补充：beta115 回执确认真机验收未执行（回归矩阵第 39/40 条待回填），beta115 默认 stock 设计安全；R271（单声道直通、脚本边界修复）尚未进 beta115，需与 R272 一起由 WB 构建 beta116 验证。

## 2. 架构决策记录（ADR）

- **决策点**：如何避免“开启成功但实际不生效”，同时不引入破坏默认音频链路的风险？
- **候选方案**：
  - A（选择）：保留显式菜单开关，开启前读取 `guisettings.xml` 校验 Kodi 输出设备（`ALSA:hdmi:*` / `ALSA:surround71:*`）与声道（`audiooutput.channels` 缺省或 `1`=2.0）；不满足时**拒绝开启**并给出中文原因与修复指引；`status` 同步打印 `covered=yes/no`、声道标签与 `vsurround-hint`。同时增加 light/standard/strong 预设（CLI + Kodi 音频菜单）并把检查加入 selftest v6.10。
  - B（备选，不选）：自动改写 Kodi `guisettings.xml` 强制切换设备/声道为 hdmi/surround71 2.0。理由：改写用户 Kodi 设置影响面大，可能与音频热插拔/自愈策略冲突，且需 Kodi 重载；违反“默认不改 stock 音频链路”的安全约束。
  - C（备选，不选）：包装 `pcm.!default` / `pcm.!iec958` 以覆盖更多设备。理由：会扩大到透传/系统默认设备，破坏“不改透传、不破坏默认链路”的既定边界；多声道降混处理另需大改 DSP 与回归，收益不确定。
- **选择理由**：A 只增加只读检查与提示，失败时不复制覆盖文件，最坏情况下系统保持 stock；不新增依赖、不改内核/Kodi/ALSA 库/覆盖模板。
- **接受的代价**：自定义设备/非 2.0 声道用户需先把 Kodi 音频设置改回 hdmi/surround71 + 2.0（或恢复音频自愈）才能开启；`gs_value` 样式解析依赖 `guisettings.xml` 存在（缺失时按 `unknown` 允许开启并提示稍后 `status` 确认）。
- **撤销条件**：若真机确认 Kodi 实际输出 2.0 而 `guisettings.xml` 持久化为 2.1/缺失导致误拒绝，则改为“警告但允许开启”，并把判定依据改为运行时 sink 实际声道。

## 3. 实现内容

### 3.1 覆盖/声道检查与多声道提示（`vsurround-ctl.sh`）

- 新增 `kodi_audio_state()` / `check_can_enable()`：解析 `/storage/.kodi/userdata/guisettings.xml`（可用 `VSURROUND_KODI_GUI` 覆盖路径）中：
  - `audiooutput.audiodevice`：仅 `ALSA:hdmi:*` / `ALSA:surround71:*` 视为覆盖；
  - `audiooutput.channels`：缺省（Kodi 默认 2.0）或 `1`（Kodi 枚举 2.0）视为 2.0；其它值标记 `not-2.0(<code>)`。
- `on` / `set enable=1` 在复制覆盖文件**之前**检查：`covered=no` 时拒绝并打印中文原因（设备不在覆盖范围 / 声道非 2.0，3..8 声道会直通）及英文摘要，退出码 1、不创建覆盖文件；`unknown`（无 guisettings）时只警告并允许开启。
- `status` 输出：`vsurround-kodi: device=<...> covered=<yes|no|unknown> channels=<2.0|not-2.0(code)> (<gui>)`，并附 `vsurround-hint:` 原因提示；新增 `vsurround-preset:` 行显示当前预设与参数。

### 3.2 听感预设与试听说明

- `vsurround-ctl.sh preset [light|standard|strong] [--restart]`（无参数查询当前预设与参数；`custom` 检测）：
  - `light`：`width=1.20 ambience=0.15 bass_mono_hz=180 decor_delay_ms=0.25 gain=0.98`
  - `standard`：`width=1.45 ambience=0.30 bass_mono_hz=180 decor_delay_ms=0.35 gain=0.95`（默认）
  - `strong`：`width=1.75 ambience=0.45 bass_mono_hz=180 decor_delay_ms=0.45 gain=0.92`
- Kodi 菜单 `DuneHD 增强功能 → 音频` 增加「虚拟环绕预设」入口（字符串 30524–30529，中英）：显示当前项勾选；开启状态切换预设带 `--restart` 自动重启 Kodi 生效，关闭状态只保存预设并提示开启后生效。离线桩测试 `tools/dune-control-r272/test_vsurround_menu.py` 实际驱动 `_pick_vsurround_preset()` 时发现并修复一处真实崩溃：关闭状态下选择预设时 30529 字符串无 `%s` 占位符，却仍执行 `% L(state_id)` 导致 `TypeError`；现按开启/关闭分别拼装提示消息，四种分支（开启/关闭/当前/失败）回归通过。
- `vsurround.conf.sample` 与文档补充试听说明：用立体声音乐/带立体声效果的影片对比，**中置对白按设计保留**，纯单声道电视节目变化很小；1 声道和 3..8 声道 PCM 逐字节直通，需 Kodi 输出 2.0。

### 3.3 自检 v6.10（20t 节）与日志采集

`packages/addons/script/dune-features/scripts/dune-selftest.sh` 升级 `SELFTEST_VER="6.10"`，在 20s 后新增 20t（只读）：

1. 插件 `.so` 存在且含 `Virtual Surround (TV stereo)` 标识；
2. 覆盖模板含 2 处 `type vsurround`、不含 `pcm.!iec958`；
3. `/usr/config` 无 `vsurround-asound.conf` 自动启用模板，且 `vsurround.conf.sample` 默认 `enable=0`；
4. `/usr/share/alsa/alsa.conf` 含 `/storage/.config/vsurround-asound.conf` 可选加载，`AML-AUGESOUND.conf` 保持 stock（0 处 `vsurround`）；
5. 运行态：override absent → PASS 默认 stock；override present 且 enable=1 → PASS 已开启；override present 但 enable 非 1 → WARN 将直通；
6. Kodi 输出：读取 `guisettings.xml` 的 `audiooutput.audiodevice` / `audiooutput.channels`，覆盖范围内 PASS；已开启但设备/声道不匹配 WARN 并提示；未开启时仅 INFO；
7. 日志包补采 `/storage/.config/vsurround.conf`、`/storage/.config/vsurround-asound.conf`（可选，缺失不计 MISS）与 `vsurround-status.txt`（`vsurround-ctl.sh status` 现场输出）。

## 4. 验证证据（主机）

- 先写回归测试并确认 Red：`sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` 在实现前于 `FAIL: on should refuse uncovered Kodi device ALSA:default` 失败；菜单桩测试在修复前复现 `TypeError: not all arguments converted during string formatting`（30529 分支）。
- 实现后同一测试全 PASS：覆盖拒绝（`ALSA:default` 设备、`channels=2` 非 2.0）、`hdmi/surround71 + channels=1` 允许、状态诊断行、预设查询/切换/未知拒绝/`custom` 检测、`preset strong --restart` 调度、原有插件加载/三格式 ALSA file 效果/配置覆盖与控制脚本用例。
- `selftest 20t` mock 实测：正向全 7 项 PASS 且 `FAIL=0`；负向（`/usr/config/vsurround-asound.conf` + `ALSA:default`/`channels=2` + override active）出现 `[FAIL] 虚拟环绕刷入安全` 与 `[WARN] 虚拟环绕 Kodi 输出`。
- `scripts/smoke-test-dune`、`bash scripts/lint.sh -v` 结果见交付记录（源代码树无镜像产物时镜像级判据计 SKIP）。

## 5. 真机仍待验证（移交 WB / 真机）

1. beta116（R271+R272）需 WB 构建；beta115 未含 R271/R272。
2. 真机刷入后先跑 `sh /usr/lib/coreelec/dune-selftest.sh --no-bundle` 确认 v6.10 的 20t 全 PASS/符合预期、`FAIL=0`；查看 `vsurround-ctl.sh status` 的 `vsurround-kodi` 行是否 `covered=yes`、`channels=2.0`。
3. 菜单开启应先在 Kodi 音频输出为 hdmi/surround71 且声道 2.0 时进行（若 `covered=no` 会被拒绝并提示，按提示修正后重试）；开启约 1s 自动重启，播放立体声音乐 A/B 试听 light/standard/strong，确认效果与关闭恢复；再测单声道/多声道直通、AC3/DTS 透传、10 分钟稳定性与重启 3 次。
4. 若真机 Kodi 持久化声道为 `2`（2.1）但实际 sink 仅输出 2.0，导致被误拒绝，回传 `guisettings.xml` 的 `audiooutput.audiodevice`/`audiooutput.channels`、`kodi.log`、`vsurround-ctl.sh status` 输出，按 ADR 撤销条件改为警告放行或读运行时 sink 声道。
