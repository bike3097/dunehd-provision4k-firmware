# R232：beta82 日志剩余 debug 噪声收口（beta87）

## 现象与日志证据

- 重启前、重启后日志逐行复核确认：error/warning 已由 R228–R231 源码覆盖（重启后 `kodi.log` 913 行，0 error / 0 warning），但 debug 仍有 3 类可在源码侧消除的固定启动日志：
  1. `CLibInputKeyboard::GetRepeat - could not get key repeat for event0/1/2/3/5 (Function not implemented)`：除首次冷启动外，每次 Kodi 启动固定 5 行；对应 `gpio_keypad`/`cec_input`/`vad_keypad`/`input_btrcu` 不支持 `EVIOCGREP`，`ioctl` 返回 `ENOSYS`。R228 只修了 `/usr/bin/evrepeat` 与 udev 过滤，未处理 Kodi libinput 自身探测。
  2. `CMediaSourceSettings: <programs>/<files>/<games> tag is missing or sources.xml is malformed`：21:23 会话出现 3 行（每次启动每节 1 行）；默认 `sources.xml` 只有 `<video>/<music>/<pictures>`，不含 `programs/files/games` 空节，下一会话 Kodi 回写后消失，但全新刷机/首启会复现。
  3. `JSONRPC: Value does not match any of the enum values in type` 与 `JSONRPC: Array element at index 7 does not match in type properties`：beta82 重启前各 440 行（共 880 行），与 464 条 `[script.dune-control/memory] rpc Player.GetItem failed: Invalid params.` warning 同源，R228 去掉非法 `movieid` 后已修；此前 selftest v5.8 只断言 `Player.GetItem failed`，未直接断言这两条 JSONRPC debug，存在回归漏检风险。

## 源码修复

### 1. Kodi 补丁 118：`kodi-118-r232-libinput-repeat-noise.patch`

- 修改 `xbmc/platform/linux/input/LibInputKeyboard.cpp` 的 `GetRepeat()`：
  - `ioctl(fd, EVIOCGREP, &kbdrep)` 失败时，若 `errno` 为 `ENOSYS`/`ENOTTY`/`EINVAL`（设备不支持重复键 ioctl，属预期能力结果），保留默认 500/33ms 参数并静默跳过；
  - 其他 ioctl 错误仍输出 `CLibInputKeyboard::GetRepeat - could not get key repeat ...` debug；`open()` 失败仍为 error，不改变按键映射、重复延迟/速率和后续 delay/repeat debug 日志。
- 内置 Kodi 补丁总数变为 19 个（101.50–118 + dovi-cmv40）。

### 2. 默认媒体源空标签：`packages/mediacenter/kodi/config/sources.xml`

- 在 `<pictures>` 后增加三个空节：
  - `<programs><default pathversion="1"></default></programs>`
  - `<files><default pathversion="1"></default></files>`
  - `<games><default pathversion="1"></default></games>`
- 仅声明空标签，不添加任何默认源；项目级无覆盖 `sources.xml`，`package.mk` 通过 `xml_merge.py` 安装到 `/usr/share/kodi/config/sources.xml`。

### 3. 自检 v5.9 / 门禁 / 文档

- `dune-features 1.0.6 → 1.0.7`；`dune-selftest.sh v5.8 → v5.9`，新增 20l：
  - `20l` 检查本次 `kodi.log` 无 `JSONRPC: Value does not match any of the enum values` / `JSONRPC: Array element at index ... does not match in type properties`；
  - 本次 `kodi.log` 无 `ENOSYS`/`ENOTTY`/`EINVAL` 的 `CLibInputKeyboard::GetRepeat - could not get key repeat` debug；
  - 安装树默认 `sources.xml` 含 `programs`/`files`/`games` 三节；
  - `userdata/sources.xml` 若存在且缺标签只记 `info`（旧 profile 兼容，不判 FAIL）。
- `tools/emby-r146/compile_check_all.sh` 扩到 19 个补丁，顺序 `P_R231 < P_R232 < P_CMV40`。
- `scripts/smoke-test-dune` 增加 R232 正/负 mock（JSONRPC enum/Array、libinput 重复键、默认源空标签、旧 userdata 提示）与源码/文档门禁。
- 修正 `docs/fix/R230_beta82_screenshot_shutdown_fix.md` 中 `Player.GetItem failed` 计数：`480 次 → 464 次`（按 beta82 重启前日志逐行统计实测 464）。
- 版本推进：`DUNE_RELEASE_TAG="1.0.1R1beta87"`，release notes `release-notes-1.0.1R1beta87`（cumulative 保留 beta86 及更早历史口径）；皮肤保持 `2.0.0~rc169`，`dune-control 1.0.15`。

## 影响范围与边界

- 补丁 118 只抑制“设备不支持 `EVIOCGREP`”这一种预期失败下的 debug，不吞其他 ioctl 错误；不改变输入设备行为。
- `sources.xml` 仅补齐空节，不改变现有 `Videos/Music/Pictures` 默认源；旧 profile 首次由 Kodi 回写后即包含空节。
- 仍保留的启动 debug 属平台/环境探测而非业务缺陷：`JSONRPC Server: Failed to bind IPv4 serversocket`（IPv6 双栈已正常绑定，不影响 RPC）、`[xkb] ... unsupported; Ignored`、DBus UPower/ConsoleKit/UDisks、ALSA surround40/51/ELD、CBluray AACS/JAVA_HOME 等；不修改平台探测逻辑。
- R231（点击回退/观看标签/图标）与 R230（截屏/关机）尚未进入任何已构建镜像；beta87 需与 R232 一并由 WB 构建并真机验证。

## 验证记录（2026-12-24，本地源码门禁）

- **19 补丁零 fuzz 应用**：在干净 Kodi `e0614d7a6713369bbcfe42152223f1cdaec3dbf1` 基线上按 101.50→…→117→118→dovi-cmv40 顺序执行 `patch -p1 --fuzz=0 --batch`，19/19 应用成功，`.rej/.orig` 为 0。
- **自检正/负 mock**：`dune-selftest.sh v5.9` 正/负向验证 20l：干净日志+完整默认源全 PASS；注入 JSONRPC enum/Array、libinput ENOSYS、缺三空标签的默认源、缺标签的旧 userdata，对应项 FAIL / info，能正确识别；`sh -n` 通过。
- **全量本地门禁**：`smoke-test-dune` `PASS=338 FAIL=0 SKIP=113`；`lint.sh -v` `FAIL=0 SKIP=1`（缺 aarch64 交叉工具链）；`verify-kdk --strict` errors=0 warnings=0；`verify-skin-clean.py` PASS（media 150 全部被引用）；`skin_audit.py` 全项 PASS；`skin_button_contract.py` PASS（78 项）；`ci-local.sh` `FAIL=0 SKIP=7`（缺构建产物/交叉工具链）；`audit-extra-scope.sh` 因本机缺 `python3 -m ruff` 模块与 `dtc` PATH 记 FAIL=2 SKIP=3，使用 `/home/user/.local/bin/ruff`（FE9 全 PASS）与 `/home/user/.build/dtc`（R219 六处 DTB 反编译核验 OK）手动等价复测 PASS。
- **compile_check_all.sh**：仓库本机无 `sources/kodi` 基线 tar 与含 `compile_commands.json` 的构建目录，脚本按设计 SKIP exit 3；已在权威基线 tar 上手动完成 19 补丁零 fuzz 应用（19/19、0 reject），真实 Kodi 交叉编译与 `LibInputKeyboard.cpp` 编译检查待 WB。
- **尚未在 WB 构建镜像，也未真机复测**；beta86/R231 与 beta85/R230 同样尚未构建，统一在 beta87 验收。

## 真机复测要点

1. 全新刷机启动后 `kodi.log` 中 `grep -c 'could not get key repeat' /storage/.kodi/temp/kodi.log` 为 0；无 `Function not implemented` key repeat 行。
2. `kodi.log` 无 `tag is missing or sources.xml is malformed`；检查 `/usr/share/kodi/config/sources.xml` 含 `programs/files/games` 三节。
3. `kodi.log` 无 `JSONRPC: Value does not match any of the enum values` / `Array element at index`，且仍无 `Player.GetItem failed` warning。
4. 运行 `sh /usr/lib/coreelec/dune-selftest.sh --no-bundle`，期望 `FAIL=0`，20l 的 `R232 JSONRPC枚举日志 / R232 libinput重复键日志 / R232 默认媒体源标签` 均 PASS（有 userdata/sources.xml 时 `R232 用户媒体源标签` 也 PASS）。
5. 同步验收 R231 点击/图标/观看标签与 R230 截屏/关机；回传 `dune-logs-v5.9-*.tar.gz` 与截屏。
