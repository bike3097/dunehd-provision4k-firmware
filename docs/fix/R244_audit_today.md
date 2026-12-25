# R244：2026-12-25 当日修改源码全量审计与 WB 交接

日期：2026-12-25
基线：`99bb8cccab`（R243，beta93 源码未 WB 构建）；本轮继续并入待构建 beta93，不新开 beta94
版本：固件 `1.0.1R1beta93`、`skin.bluray 2.0.0~rc171`、`script.dune-control 1.0.16`、`dune-features 1.0.11`、`dune-selftest v6.3`、`plugin.video.filteredmovies 1.6.7 + 0009`、Kodi 内置补丁 24 个（修订补丁 102，不新增编号）

## 一、审计范围

审计 2026-12-25 当天五次提交的全部源码差异（`ce85a7a134..99bb8cccab`，59 个文件）：

| 轮次 | 内容 | 源码面 |
|---|---|---|
| R239 | AI PQ/VXP 重启恢复 + 详情页搜索进入 FilteredMovies | `aipq-engine.sh`、`vxp-engine.sh`、`picture-preset-restore.service`、`dune-features/package.mk`、`DialogVideoInfo.xml`、selftest/audit |
| R240 | SQLite 字段/注入审计修复 | FilteredMovies `0009` 补丁、`emby_writeback.py`、补丁 102 孤儿清理、`kodi-fs-maintain.sh`、测试 |
| R241 | 皮肤 UI 布局（时间码/全屏信息/音乐 OSD） | `VideoOSD.xml`、`DialogFullScreenInfo.xml`、`MusicOSD.xml` |
| R242 | Emby 总开关 + 剧库插件共存兼容 | 补丁 102/119、`dune-control/default.py`、`emby_writeback.py`、systemd、皮肤 Home/Settings/SkinSettings/Variables/Includes/MyVideoNav、双语文案 |
| R243 | Kodi 音量曲线修复 | 补丁 123（`AEUtil.h`）、`compile_check_all.sh`、测试 |

审计方法：逐文件读完整 diff 与上下文；对照 Kodi 21.3 源码核对 `OnItemInfo`/`CFileItem::IsPlugin`/`CEmbyWebSocket`/`Settings` 回调/`videoversion`/`audiooutput`；SQL 用 SQLite 内存库实测；皮肤用 XML 解析 + 槽位真值表；C++ 用真实头文件 g++ 语法编译；补丁在干净 `emby-r168-base` 零 fuzz 应用；FilteredMovies 用 `verify-addon-filteredmovies --tarball` 走完整 0001→0009 补丁栈与全部单测。

## 二、审计发现与修复

| 级别 | 发现 | 处理 |
|---|---|---|
| P2 | **R242 `CEmbyWebSocket::Connect` 阻塞不可取消**：`SetEnabled(false)` 不 join 事件线程，但快速重新开启时 `StartEventListener` 在 GUI 设置回调线程 join 旧线程；若旧线程正卡在 `curl_easy_perform` 的 8s `CONNECTTIMEOUT`，GUI 最多冻结 8s | 补丁 102 `EmbyClient.cpp` 新增 `EmbyCancelTransfer` curl 进度回调（`CURLOPT_NOPROGRESS=0` + `CURLOPT_XFERINFOFUNCTION` + `CURLOPT_XFERINFODATA=&cancelled`），取消/重开/退出时立即中止连接；`EmbyClient.cpp`/`EmbyService.cpp`/`MediaSettings.cpp` g++ `-fsyntax-only` 全 rc=0；补丁零 fuzz 应用通过 |
| P3 | R242 回归脚本 `tools/dune-control-r242/test_emby_switch.py` 未按 lint 100 列格式、pylint 有 unused-argument/unnecessary-lambda/protected-access 告警，且未登记 lint-scope | 格式化并消除全部 pylint 告警；与新增 `tools/dune-r244/test_audit_today.py` 一并登记 `scripts/lint-scope.txt`（Python 门禁 49→51 文件） |
| P3 | `picture-preset-restore.service` 末尾缺少换行 | 补末尾换行；无功能变化 |

其余检查未发现需要修改代码的问题：

- **Emby 开关链路**：`Settings.cpp` 已把 `SETTING_EMBY_ENABLED` 注册到 `CMediaSettings` 回调集合；`MediaSettings.cpp` 回调读取 `CSettingBool` 并调用 `SetEnabled`；`SetEnabled` 先写/删 `special://profile/emby_disabled` 再判断 `m_running`，禁用时不在 GUI 线程 join 事件/扫描线程；关闭停后台任务并 queue `PURGE` 清 `emby://` 条目且保留 `emby_session.json`，重开按保存 session 压入 `forceFull=true` SYNC；`dune-emby-writeback.service` 用 `ConditionPathExists=!/storage/.kodi/userdata/emby_disabled` 门控，`emby_writeback.py` 以 marker 兜底且 `status=disabled` 不改状态文件。
- **补丁 119 插件回退**：`IsVideoNavigationItem` 对 `HasAddonInfo` 先返回 false（插件管理条目仍开 addon 信息页），随后 `IsPlugin()` 返回 true（`plugin://` 视频插件目录/播放条目回退 `OnSelect`，不再误入 Kodi 原生详情页）；Kodi `CPluginDirectory` 不设置 `m_addonInfo`，因此剧库条目 HasAddonInfo=false 命中 IsPlugin 分支。
- **皮肤 R242 槽位**：`Home.xml` 70 个 `HomeNavButton`（7 槽 × 10 项），槽位真值表 7×10 每种配置恰好 1 个按钮可见；`none` 全部隐藏；影片/剧集 cond2/cond3 在剧库启用/Emby 开启四种组合中恰好一个为真（仅剧库启用且 Emby 关闭时走 `plugin://plugin.video.juku/?action=category&typeId=1|2&page=1`，其余走 `videodb://`）；7 个剧库按钮 id 1164–1170 均有对应 `HomeFocusTile` 焦点底座；`SkinSettings` 每槽兜底循环 收藏→剧库→留空→默认，未知值排除列表含 `juku`；`Variables.xml` 7 槽 `navSlotNameN` 含 juku 分支与 `EmbyEnabledLabelVar`。
- **R240 孤儿清理 SQL**：以 SQLite 内存 schema（`path/files/movie/episode/musicvideo/tvshowlinkpath/videoversion`）实测：movie 主版本 + `videoversion` 多版本文件保留，无引用的 `emby://` 文件仅删除孤儿（1 条），空 path 叶子逐层清理且保留仍有 files/子路径的父路径；SQL 的 `idFile` 列表来自 `get_asInt()` + `std::to_string`，无注入。
- **R240 FilteredMovies**：`_TEXT_OPERATORS` 全部为 `LIKE`/`NOT LIKE`，`ESCAPE '\'` 仅用于 LIKE 语法（无 `=` 配 ESCAPE 的非法语法）；转义顺序 `\`→`%`→`_` 正确；`verify-addon-filteredmovies --tarball sources/kodi-addon-filteredmovies/fm.tar.gz` 完整通过（0001→0009 应用、Python 全家桶、R240 LIKE/title/非法过滤测试、R198–R207 单测）。
- **R240 Emby 回写**：`KodiLibraryReadError` 在 DB 打开/PRAGMA/视图查询失败时抛出，`sync_once` 捕获后 `library_ok=False`、跳过 `prepare_actions`、保留 pending 与收藏基线；库文件不存在或空路径同样判不可用；返回值 `last_error` 取自更新后的 `state["last_error"]`。
- **R239/R241/R243**：`aipq-engine.sh`/`vxp-engine.sh --restore` 校验保存档位后调用既有 `apply_preset`，无偏好/无效值/节点缺失均返回 0；`picture-preset-restore.service` 与既有 `dune-settings-restore.service` 同为 `After=local-fs.target` + `Before=kodi.service`；`DialogVideoInfo` 搜索按钮 `RunScript(plugin.video.filteredmovies, ?mode=launch_filter)` 命中 `default_entry.main` 单参数分支 → `router("?mode=launch_filter")`；R241 时间码底片/标签几何与 `hh:mm:ss` 格式经 kdk/Python 校验；R243 音量曲线测试从补丁抽取真实 C++ 代码 g++ 编译运行，50% = -12.041dB / gain 0.250（旧 -30dB / 0.032），0% 静音、100% 0dB，单调与逆运算均通过。

## 三、本轮修改文件

- `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`（`EmbyClient.cpp` 新增 `EmbyCancelTransfer` + curl 取消选项）
- `packages/addons/script/dune-features/system.d/picture-preset-restore.service`（末尾换行）
- `tools/dune-control-r242/test_emby_switch.py`（lint 清理 + black 格式化）
- 新增 `tools/dune-r244/test_audit_today.py`（补丁/槽位真值表/孤儿 SQL/恢复服务/音量脚本回归）
- `scripts/lint-scope.txt`（登记 R242/R244 测试，Python 51 文件）
- `scripts/smoke-test-dune`（Python 门禁数 51、追加 R244 块）
- `README.md`、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta93`
- 文档：`docs/fix/R244_audit_today.md`、`docs/wb-followup-R244.md`、`docs/fix/R244_checks_push_log.md`

## 四、验证结果

- `python3 tools/dune-r244/test_audit_today.py`：PASS（输出 `R244 audit assertions OK`）。
- `python3 tools/dune-control-r242/test_emby_switch.py`、`python3 tools/kodi-r243/test_volume_curve.py`：PASS。
- `bash scripts/lint.sh -v` 连续两轮：`FAIL=0 SKIP=1`（Python py_compile/pyflakes/flake8/pylint/black/mypy 51 文件、Shell、C、kdk 3.4.0 errors=0 warnings=0 全 PASS；aarch64 交叉 ASan 工具缺失按既有记录 SKIP）。
- `bash scripts/smoke-test-dune` 连续两轮：`PASS=354 FAIL=0 SKIP=113`。
- 皮肤专项：`skin_audit.py` 全部通过、`verify-skin-clean.py` PASS、`skin_button_contract.py` PASS（78 checks）。
- 补丁与 C++：干净 `emby-r168-base` 上 `102→105→117→119` 顺序 `patch -p1 --fuzz=0 --batch` 4/4 通过；`EmbyClient.cpp`/`EmbyService.cpp`/`MediaSettings.cpp` g++ 语法编译 rc=0；补丁 123 零 fuzz 应用通过。
- `bash scripts/verify-addon-filteredmovies --tarball sources/kodi-addon-filteredmovies/fm.tar.gz`：PASS（补丁栈 0001→0009 + 全部测试）。

## 五、未验证项 / WB 交接

- 本机无完整交叉构建树与 FFmpeg 开发头文件：未编译完整 `kodi.bin`，`GUIWindowVideoBase.cpp` 仍为补丁应用 + 人工复核；需 WB 按 `docs/wb-followup-R244.md` 构建并真机验收。
- beta93 尚未 WB 构建；真机验收项详见 `docs/wb-followup-R244.md`（R239–R243 全部功能 + R244 回归重点）。
- 剧库插件保持独立安装（不集成进固件）：最终包为 `plugin.video.juku-0.81.6-linux-arm64-clean.zip`（SHA256 `9588ed6440027f8e612c28148bd3247c704429964710a6a3bd548342f66ff9fe`；相对 0.81.4 移除每小时 UpdateAddonRepos 并清理上游/旧 clean 仓库）；**配套仓库包已撤下不推荐**（旧 `repository.juku.clean-1.0.5.zip` 虽为本地 file:// 离线源不指向上游，但仓库更新路径有被上游更高版本覆盖同 id 插件的风险）。