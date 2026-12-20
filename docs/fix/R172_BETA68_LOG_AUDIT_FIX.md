# R172 beta68 真机日志分类复查与修复报告（Kodi Emby 窗口冲突 + selftest 降噪）

日期：2026-12-20  
输入日志：`dune-logs-v5.0-20261220_195830.tar.gz`（beta68 真机；`dune-control 1.0.7`，不含 R171；`dune-selftest v5.0`；汇总 `PASS=111 WARN=2 FAIL=1`）  
范围：CoreELEC `coreelec-21-cpm` 的 Kodi 补丁、`dune-features` 真机自检脚本、回归门禁  
状态：**源码与门禁已通过，待提交推送；需 WB 拉取重编 Kodi 后出下一版镜像（R171 + R172 一并进入）。**

## 一、结论

本轮日志里有 **1 个真实固件日志错误**、**2 个 selftest 误报**，其余均为环境条件或既有良性噪声：

| 级别 | 日志项 | 判定 | 处理 |
|---|---|---|---|
| **真实错误** | `kodi.log` 19:58:31.508 `No id specified or id already in use for custom window in customEmby.xml` | Kodi 启动扫描皮肤 `custom*.xml` 时，把 `customEmby.xml` 当作自定义窗口再注册；`CGUIDialogEmby` 已用 `WINDOW_DIALOG_EMBY=11118` 注册同一窗口，导致每次启动报 ERROR。功能仍能打开（C++ 对话框按文件名加载），但属于真实冲突错误。 | **已修**：Kodi `ApplicationSkinHandling.cpp` 对“ID 已被 C++ 窗口占用且其 `xmlfile` 与当前皮肤 XML 同名”的 custom 文件静默跳过（LOGDEBUG），不再报 ERROR；保留 `customEmby.xml` 与皮肤 `rc142`，不破坏 kdk 自定义窗口 ID 契约。 |
| **误报（时序）** | selftest `[WARN] 8080 JSON-RPC` | selftest 19:58:30 启动探测，Kodi `CWebserver[8080]` 到 19:58:32.208 才 `Started`，启动期抢跑。 | **已修**：selftest 5.1 对 8080 做 8 秒有界重试（每秒一次），仍失败才 WARN，并标注“已重试 8s”。 |
| **误报（无 EDID 口径）** | selftest `[FAIL] Kodi 分辨率探测`（`ProbeResolutions failed`），以及后续会连带把 `Loaded 0 TTF` 判 FAIL | 日志显示 `hdmitx: system: plugout`，`disp_cap` 为空（TV 未开/HDMI 无 EDID）；`aml-wait-for-dispcap.sh` 90 秒超时兜底启动 Kodi（R164 设计），EDID 恢复后 watcher 自动重启 Kodi。固件行为符合设计，selftest 口径未区分“无 EDID 兜底”与“有 EDID 仍失败”。 | **已修**：selftest 5.1 读取 `disp_cap` 状态；为空时 `Kodi 字体加载`、`Kodi 分辨率探测` 降为 WARN 并提示 R164 自动重启；有 EDID 时仍保持 FAIL。 |
| 环境提示 | selftest `[WARN] HDMI EDID(disp_cap)` 为空 | TV 未开或无 EDID，属环境条件。 | 保留 WARN；开 TV 重测确认可恢复字体/分辨率。 |
| 良性（无需修） | `JSONRPC: Could not parse type "Setting.Details.SettingList"` 随后 `JSONRPC v13.10.0: Successfully initialized` | Kodi JSON-RPC 类型懒注册顺序，随即成功初始化。 | 不改。 |
| 良性（既有白名单） | WiFi `country 00: DFS-UNSET`；`hciattach Failed to reset chip` 等 | Beta24 已知 Broadcom 的 `regdb` 假阳性；蓝牙启动噪声已由 selftest 归类忽略；WiFi 首载失败已由 step0 硬件复位自愈。 | 不改。 |
| 版本说明 | 日志为 beta68（`dune-control 1.0.7`） | 尚未包含 R171 Vivid+ SDR 增强，属于待 WB 重编镜像项，不是本日志故障。 | 随下一镜像一并打包验证。 |

## 二、修复内容

### 2.1 Kodi 补丁：跳过同名 C++ 窗口的 custom 重复注册

文件：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`（追加 `xbmc/application/ApplicationSkinHandling.cpp` hunk，14 行）

- 保留 Emby 对话框构造函数 `CGUIDialogSettingsManualBase(WINDOW_DIALOG_EMBY, "customEmby.xml")` 与皮肤 `1080p/customEmby.xml` 不变，窗口 ID 仍为 `1118 → 11118`。
- 在皮肤 `custom*.xml` 扫描中，当 `GetWindow(windowId)` 已存在 C++ 窗口，且其 `xmlfile` 文件名（忽略大小写）等于当前 `skinFile` 时，记录 `Skipping custom window ... already provided by C++ window ...`（LOGDEBUG）并 `continue`，不再打印 `No id specified or id already in use for custom window` ERROR。
- 为什么不用改名方案：改名 `DialogEmby.xml` 虽可绕过 Kodi 扫描，但 kdk 3.4.0 只从 `custom*.xml` 收集自定义窗口 ID，会报 `ids.undefined-window` ERROR 且无法用 `kdk-ignore` 静音（kdk-ignore 仅静音 WARNING）。因此回退改名，改为 Kodi 侧精确跳过重复注册，同时满足 kdk 与日志清零。
- 皮肤版本保持 `2.0.0~rc142`，未改皮肤 XML、控件契约和 `skin_button_contract.py` 断言。

### 2.2 selftest v5.0 → v5.1

文件：`packages/addons/script/dune-features/scripts/dune-selftest.sh`

- `SELFTEST_VER=5.1`。
- 新增 `_rpc_ping()` 与 `_rpc_try` 有界重试循环（最多 8 次、每秒 1 次），解决启动期 8080 尚未监听误报。
- 新增 `_EDID20H`（`ok` / `empty` / `unknown`）：`disp_cap` 为空时把 `Loaded 0 TTF`、`ProbeResolutions failed` 降级为 WARN 并提示 R164 自动重启；`disp_cap` 非空仍判 FAIL。
- 新增 `Emby 对话框皮肤` 检查：`kodi.log` 出现 `No id specified or id already in use for custom window in customEmby.xml` 判 FAIL，否则 PASS，用于真机回归门禁。
- 8080 WARN 文案补充“已重试 8s”。

### 2.3 回归门禁同步

- `scripts/smoke-test-dune`：R172 门禁改为验证「保留 `customEmby.xml` + Kodi 补丁包含同名 C++ 窗口跳过逻辑 + selftest 5.1 8080 重试/EDID 分类/Emby 冲突 FAIL」；R168/R172 控件契约与 `rc142` 断言同步。
- `scripts/skin_button_contract.py`：Emby 对话框文件名断言保持 `customEmby.xml`。
- `packages/mediacenter/kodi-theme-bluray/files/1080p/customEmby.xml`：头部注释补充 R172 说明；其余 XML 不动。
- `packages/mediacenter/kodi-theme-bluray/files/changelog.txt`：未发布的 `rc143` 条目已撤回，皮肤保持 `rc142`。

## 三、验证结果（2026-12-20，本地）

| 项目 | 结果 |
|---|---|
| `git apply --check`（新增 `ApplicationSkinHandling.cpp` hunk） | PASS |
| `git apply --stat`（整份 Emby 补丁语法解析） | PASS，命中 27 个文件（含 `ApplicationSkinHandling.cpp` +14） |
| `sh -n dune-selftest.sh` / `sh -n smoke-test-dune` | PASS |
| selftest 5.1 mock | 空 `disp_cap` + 0 TTF + `ProbeResolutions` + customEmby 报错：字体/分辨率 WARN，Emby 对话框皮肤 FAIL；空 `disp_cap` 无报错：两项 WARN；有 `disp_cap`：两项恢复 FAIL。 |
| `./scripts/smoke-test-dune` | **PASS=288 FAIL=0 SKIP=112**（SKIP 为无本地镜像 / `kodi.bin`） |
| `./scripts/verify-kdk` | **errors=0 warnings=0 muted=6**，PASS |
| `python3 scripts/skin_button_contract.py` | **PASS（78 checks）** |
| `bash scripts/lint.sh -v` | **FAIL=0 SKIP=1**（仅缺 aarch64 交叉工具链 ASan SKIP） |

说明：`git diff --check` 对 `.patch` 文件中统一的空上下文行会报 trailing whitespace（patch 格式固有）；除 patch 上下文空白外无其他空白问题。

## 四、WB 编译交接

1. 拉取 `coreelec-21-cpm` 最新提交（包含 R171 与 R172）。
2. **必须重编 Kodi**：R172 修改了 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`（新增 `ApplicationSkinHandling.cpp` hunk），需从干净 Kodi 源码应用补丁后编译，确认 `kodi.bin` 构建日志中补丁应用无冲突。
3. 重新打包 `dune-features`（`dune-selftest.sh` 5.1），确保镜像内 `/usr/share/kodi/addons/script.dune-features/scripts/dune-selftest.sh` 含 `SELFTEST_VER=5.1`、`_rpc_try`、`Emby 对话框皮肤`。
4. 皮肤 `skin.bluray` 版本保持 `2.0.0~rc142`（若构建缓存有旧包，按新补丁/新脚本清对应包产物重编；不必因本改动升皮肤版本）。
5. 真机验收：
   - `kodi.log` 中不再出现 `No id specified or id already in use for custom window in customEmby.xml`；
   - 设置 → Emby 仍可打开登录/同步/扫描对话框（窗口 11118），进度条正常；
   - 运行 selftest，版本显示 v5.1；冷启动时 8080 不再因启动时序误报 WARN；
   - 无 EDID（TV 未开）时字体/分辨率显示 WARN，开 TV 待 R164 watcher 重启 Kodi 后两项恢复 PASS；
   - beta68 日志里的 R171 Vivid+ 入口也随本镜像一并验证（1.0.8）。