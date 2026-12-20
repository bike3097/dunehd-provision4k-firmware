# R168 原生 Emby 独立设置菜单与同步/扫描进度

日期：2026-12-20
范围：在设置主菜单下新增原生 Emby 独立入口（不引入 Python addon），把服务器登录、同步、服务器扫描、退出登录集中到 `CGUIDialogEmby`，并为本地媒体库同步与 Emby 服务器扫描增加实时进度文字与进度条。

## 功能与交互

- 设置主菜单（皮肤 `skin.bluray`，`1080p/Settings.xml`）左侧新增第 6 个分类「Emby」（按钮 25，`$LOCALIZE[31854]`），右侧列表 55 项「Emby 登录、同步与扫描」（`$LOCALIZE[31855]`），点击执行 `ActivateWindow(1118)`。
- 原 5 个分类的上下循环、左右联动、底部返回焦点链扩展到 6 个分类；`onload` 根据 `settings.cat=emby` 恢复焦点 25；列表 55 与按钮 25 的左右联动复用原有窗口属性互斥机制，不改原 50-54 列表行为。
- 新增皮肤自定义对话框 `1080p/customEmby.xml`（根 `<window id="1118" type="dialog">`，运行时经 `WINDOW_HOME=10000` 翻译为 `WINDOW_DIALOG_EMBY=11118`）；C++ `CGUIDialogEmby` 继承 `CGUIDialogSettingsManualBase`，构造函数传 `"customEmby.xml"`，在 `CGUIWindowManager::CreateWindows()` 中注册。
- 对话框内容：
  - 3 个输入项：服务器地址 `emby.server`、用户名 `emby.username`、密码 `emby.password`（edit 控件）。
  - 4 个动作按钮：登录并同步 `emby.login`、立即同步 `emby.sync`、扫描 Emby 服务器媒体库 `emby.serverscan`、退出登录 `emby.logout`。
  - 底部进度区：`label id=100` 与 `control type="progress" id=101`，不绑定 `<info>`，由 C++ 每帧 `SetLabel`/`SetPercentage` 直接更新。
  - 底部「关闭」按钮：`grouplist 9000` + button 28；29/30 为隐藏保留按钮，无 `onclick`。
- 运行语义：
  - 登录保存服务器/用户名到全局 settings，密码只传给后台任务、不写入 `guisettings.xml`，登录后清空输入框并触发后台 `LoginAndSync`。
  - 缺失服务器地址或用户名时用 `CGUIDialogKaiToast::QueueNotification` 提示 `#39647`。
  - `FrameMove()` 轮询 `CEmbyService::GetActivityStatus()`，显示「同步 / 扫描进度：消息」或「同步 / 扫描进度  N%  ·  消息」；对话框 `KEEP_IN_MEMORY`，关闭重开仍能看到最近状态。
- Kodi 核心设置 `system/settings/settings.xml` 新增 `<section id="emby" label="39610">` / `<category id="emby">`，将原 7 个 `emby.*` 设置整组迁入；`MediaSettings` 的原动作回调保留不破坏兼容。
- 皮肤版本升至 `2.0.0~rc140`，`addon.xml <news>`、`files/changelog.txt`、`package.mk` 同步；`smoke-test-dune` 的 rc 版本断言同步改为 `rc140`。

## 进度数据链路

1. 本地同步进度：`CEmbyLibrary::Sync` 的 progress 回调签名升级为 `std::function<void(const std::string&, int)>`，按阶段上报（约 4/15/25/43/45-60/60-70/70-95/96/98），成功 100，失败/取消有状态。
2. 服务器扫描查询：`CEmbyClient::GetLibraryScanStatus(bool& found, bool& running, int& percent, std::string& taskName, std::string& error) const` 读取 Emby `GET ScheduledTasks`：
   - 兼容根数组与 `{"Items":[]}` 两种响应形状；
   - 优先匹配 `Key=RefreshLibrary`，回退名称包含 scan/refresh/扫描/刷新；
   - `State=Running/Cancelling` 或 `IsRunning=true` 判定运行中；
   - `CurrentProgressPercentage` 截断取整并 clamp 到 0..100；
   - 无匹配任务返回 true + `found=false`；HTTP/JSON/格式错误返回 false。
3. 服务层活动状态：`CEmbyService` 新增 `EmbyActivityStatus{Kind{NONE,LOGIN,SYNC,SERVER_SCAN}, State{IDLE,RUNNING,SUCCEEDED,FAILED}, progress, message}`、`GetActivityStatus()`、`SetActivity()`。
   - 发送 `/Library/Refresh` 后启动独立 watcher 线程，每 2 秒轮询 `ScheduledTasks`（客户端超时 6 秒），运行态进度 clamp 5..99；
   - `sawRunning` 或 12 秒后 idle 视为完成；
   - 20 秒未找到任务、连续 10 次请求错误、30 分钟超时标记失败；
   - 用 generation/CV 取消并 join 旧 watcher，避免多次点击产生并发 watcher。
4. 登录状态也通过同一活动状态通道展示，`GUIDialogEmby::FrameMove()` 每帧格式化并刷新 label 100 / progress 101。

## 文案

- Kodi 核心英文与中文（补丁内 `addons/resource.language.en_gb/resources/strings.po` 与 `kodi-language-zh_cn/scripts/zhcn-extra.json`）新增 `#39638`..`#39651`：标题、进度区、空闲、登录中、等待服务器开始扫描、服务器媒体库扫描中、等待服务器扫描进度、扫描完成、无法查询扫描任务进度、缺少服务器地址/用户名、后台仍在运行、关闭、同步已取消、正在发送扫描请求。
- 皮肤本地文案（`en_gb`/`zh_cn` `strings.po`）新增 `#31854`「Emby」、`#31855`「Emby 登录、同步与扫描」；避免依赖 Kodi 核心新文案未加载时的回退。

## 关键设计决策与自检修正

- 初始方案使用 `WINDOW_DIALOG_EMBY 12018` + `DialogEmby.xml` + `ActivateWindow(Emby)`，kdk 校验报标签 39610/39638 未定义、窗口名 `Emby` 未识别；改为纯数字窗口后 kdk 仍报 `ids.undefined-window` 不认识 C++ 自定义窗口 12018。
- 最终改为 Kodi 皮肤自定义窗口规范：`WINDOW_DIALOG_EMBY 11118` + `1080p/customEmby.xml` + `<window id="1118" type="dialog">`，皮肤调用 `ActivateWindow(1118)`；`WindowTranslator.cpp` 保留 `{"emby", WINDOW_DIALOG_EMBY}` 别名。kdk 校验通过（`errors=0 warnings=0 muted=531`）。
- 静态检查 Kodi 导航源码确认焦点链：`CGUIControlGroupList::AddControl` 会把 grouplist 的 `onup/ondown/onleft/onright` 复制给克隆的 settings 控件；`grouplist 5` 的 `ondown=9000` 使列表末项向下进入关闭按钮组，`grouplist 9000` 的 `onup=5` 回到列表；7 行设置项总高 528 < grouplist 高度 532，无遮挡。
- 对话框皮肤 `customEmby.xml` 与 Settings 菜单保持零 include 内联遮罩，规避换皮回退依赖。
- 补齐过程中修正：`smoke-test-dune` R168 块中 `l55` 定义顺序导致的引用错误；`mock_emby.py` black 格式；`EmbyService` clang-tidy 两处提示（`WatchServerScan` 改为 `const EmbySession&` 传参、`std::chrono::minutes(30).count()` 替代 `30 * 60`）。
- 补丁空行尾随空格清理后已重新执行 `git apply --check`，26 个文件补丁对基线干净应用。

## 检查与门禁结果

| 检查项 | 命令/配置 | 结果 |
|---|---|---|
| 补丁完整性 | `git apply --check` 于干净基线 `/home/user/audit-kodi/emby-r168-base` | PATCH_OK，26 文件 |
| 宿主 g++ 语法告警 | 5 个 Emby cpp，`-std=c++17 -Wall -Wextra -fsyntax-only` | 5/5 rc=0，Emby 源码 0 warning |
| aarch64 交叉语法 | 交叉 g++ `--sysroot=/home/user/.local/crossroot -fsyntax-only` | 5/5 rc=0 |
| clang-tidy | 5 个 Emby cpp，`clang-analyzer/bugprone/cert/performance/concurrency/portability` | 0 error；10 条 warning 全部为 `bugprone-easily-swappable-parameters` 参数形状提示（EmbyClient 6、EmbyFile 1、EmbyLibrary 0、EmbyService 2、GUIDialogEmby 0），无功能/内存/并发告警 |
| Emby 客户端单测 | `tools/emby-r146/run_tests.sh`（真实 `EmbyClient.cpp` + mock Emby） | `PASS=70 FAIL=0`（新增 16 条 ScheduledTasks 场景） |
| 宿主 ASan+UBSan 单测 | g++ sanitizer + 同一 mock | `PASS=70 FAIL=0`，无 sanitizer 报错 |
| aarch64 ASan+UBSan（qemu） | 交叉 g++ sanitizer + qemu | `PASS=70 FAIL=0`，无 sanitizer 报错 |
| 全量 lint | `scripts/lint.sh -v` | `FAIL=0 SKIP=0`：Python 29 个（py_compile/pyflakes/flake8/pylint/black/mypy）通过；Shell bash/dash/shellcheck 通过；C cppcheck/clang-tidy/ASan 8 组/ aarch64 ASan 8 组通过；kdk `errors=0 warnings=0 muted=531` |
| 全量冒烟 | `scripts/smoke-test-dune` | `PASS=283 FAIL=0 SKIP=112`（112 条为无构建镜像的镜像级判据 SKIP，不计 PASS） |

说明：`scripts/lint.sh` 的 C 段覆盖 `scripts/lint-scope.txt` 的 C 工具源码；Emby C++ 另行用上表 g++/交叉 g++/clang-tidy/单测覆盖。

## 变更文件（beta23-src，分支 coreelec-21-cpm）

- `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`（含 `GUIDialogEmby.{h,cpp}`、`EmbyClient.{h,cpp}`、`EmbyLibrary.{h,cpp}`、`EmbyService.{h,cpp}`、`EmbyTypes.h`、`WindowIDs.h`、`WindowTranslator.cpp`、`GUIWindowManager.cpp`、`filesystem/CMakeLists.txt`、`FileFactory.cpp`、`system/settings/settings.xml`、核心 `strings.po` 等 26 文件）
- `packages/mediacenter/kodi-theme-bluray/files/1080p/customEmby.xml`（新增）
- `packages/mediacenter/kodi-theme-bluray/files/1080p/Settings.xml`
- `packages/mediacenter/kodi-theme-bluray/files/addon.xml`、`package.mk`、`files/changelog.txt`
- `packages/mediacenter/kodi-theme-bluray/files/language/resource.language.en_gb/strings.po`、`.../zh_cn/strings.po`
- `projects/Amlogic-ce/packages/mediacenter/kodi-language-zh_cn/scripts/zhcn-extra.json`
- `scripts/skin_button_contract.py`、`scripts/smoke-test-dune`
- `tools/emby-r146/client_test.cpp`、`tools/emby-r146/mock_emby.py`
- `docs/audit-R168-emby-menu-progress-20261220.md`（本报告）

## 遗留与真机验收项

- 本环境无固件构建镜像，`kodi.bin` 与皮肤未做真实编译/刷机验证；以下需在下一轮构建真机包后人工确认：
  1. 设置页左侧出现第 6 项「Emby」，遥控上下循环、右键进入列表 55、确认打开 `customEmby.xml` 对话框；
  2. 遥控焦点在设置列表、滚动条、关闭按钮之间移动正常；返回键能关闭对话框；
  3. 填写 Emby 服务器地址/用户名/密码，点击「登录并同步」能登录并看到进度文字/进度条更新；重启后密码不回显；
  4. 触发「扫描 Emby 服务器媒体库」后进度区显示服务器返回百分比；扫描完成后显示完成；多次点击不会并发多个扫描 watcher；
  5. 扫描/同步失败路径显示对应中文文案；缺失地址/用户名弹出 toast 提示。
- `EmbyFile/EmbyLibrary/EmbyService/GUIDialogEmby` 的完整运行时路径依赖 Kodi 主程序，本轮以语法编译、clang-tidy 与 `EmbyClient` 宿主单测覆盖；运行时集成需真机复核。
- clang-tidy 剩余 10 条 `bugprone-easily-swappable-parameters` 为接口参数形状提示（含新增 `GetLibraryScanStatus` 的多个同类型出参），改签名会牵动调用方与测试，保持现状记录为可接受静态提示。