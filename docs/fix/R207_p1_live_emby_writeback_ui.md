# R207 P1 体验补全 修复报告

日期：2026-12-22  
源码提交：`b1e5f268fc`（R207 源码；docs 提交在其后）  
目标版本：固件 `1.0.1R1beta72`、皮肤 `2.0.0~rc163`、`script.dune-control 1.0.13`、`plugin.video.filteredmovies 1.6.7`（补丁 `0007`，需 clean 重编）、Kodi 补丁 `101.50 → 107`、dune-selftest `v5.2`  
关联：`docs/fix/R206_settings_backup_restore.md`、`docs/fix/R203_concert_musicvideo.md`、`docs/wb-followup-R206.md`、`docs/wb-followup-R207.md`

## 一、结论

按 P1 路线图完成六项能力，全部在本机完成静态门禁、单元测试与离线 smoke 回归；真机与完整交叉编译项已列入 WB 回执（`docs/wb-followup-R207.md`）。

| P1 项 | 交付结果 |
|---|---|
| P1-1 直播助手 | 新增 `live_assistant.py`（纯标准库）+ `default.py` 的 `live` 命令 + 皮肤设置「直播助手」入口/频道列表按钮：频道号直输（`5`/`5.1`、前导零兼容、多候选选择）、当前分组频道列表与 EPG 当前/下一节目、分组切换并记忆、上次频道、录制/预约标记、定时录制冲突提示、直播流信息、当前频道录制开关；状态原子写入 `/storage/.config/dune-settings/live.json`（0600） |
| P1-2 Emby 双向同步 | 新增 `emby_writeback.py`：Kodi 已播/续播进度/收藏回写 Emby；本地基线 + 本地优先冲突规则；失败动作进入 `pending` 离线队列并指数退避（30s→1800s 封顶）；401/403/网络错误本轮短路退避；库被锁/不可读时保留队列不误报成功；修复 `strPath+strFileName` 拆分路径解析 Emby id；新增 `dune-emby-writeback.service/.timer`（开机 90s 后首跑、每 2 分钟）与设置「Emby → 立即同步 / 同步状态 / Emby 归类规则」 |
| P1-3 Emby 归类规则可配置 | 新增 `emby_rules.py` 配置读写/校验/菜单 + `kodi-107-r207-concert-rules.patch`：C++ `CEmbyLibrary` 读取 `/storage/.config/dune-settings/emby_rules.json`（环境变量 `DUNE_EMBY_RULES_FILE` 可覆盖），按 mtime/size 热加载；模式 `auto`/`strict`/`off`，支持包含/排除关键词与类型、`force_concert`/`force_not_concert`（剧集 ID/名称精确匹配）；优先级 `off > force_not > force_concert > exclude > include/strict/auto 启发式`。补丁同时修复 106 引入的两处 Kodi 21.3 编译问题（`StringUtils::ToLower` 返回值重载、受保护 `GetMusicVideoId`） |
| P1-4 FilteredMovies 增强（不做 T9） | 新增补丁 `0007-filteredmovies-r207-p1-filter-presets.patch`：筛选方案保存/应用/删除（最多 8 套，编码存皮肤字符串）、最近搜索（最多 8 条）与标题关键词筛选、A-Z 首字母快速定位、时长筛选（≤30/30-60/60-90/90-120/≥120 分钟）并与年份/类型/评分组合、排序状态复用现有皮肤记忆并随方案保存/恢复；`filter.az`/`filter.keyword` 不参与复杂过滤规则误用；继续观看进度沿用 R202 已有统一数据源与卡片逻辑（本轮未改数据库结构） |
| P1-5 播放器记忆 | 新增 `player_memory.py` + `service.py`（`xbmc.service` 常驻）：按剧集（`show:<tvshowid>` 跨集共享）/电影/音乐视频/直播频道记忆音轨（语言+名称→语言→名称→索引匹配）、字幕开关与字幕轨、音频延迟（±10s，0.025 步进）、字幕延迟（±10s，0.1 步进 Action 应用）；播放起播 1s 后应用、每秒采样、每 10s 与停播/播完/错误时落盘；最多 300 条；`player_memory.json` 目录 0700/文件 0600；设置「系统 → 播放器记忆」可查看/清空单条或全部；写盘失败弹 #30757 并记日志 |
| P1-6 界面一致性 | 皮肤新增公用类 `StateNotice`（空态/网络失败 #31865/插件缺失 #31866，统一深蓝玻璃底+强调竖条+主题正文色）接入 10 个窗口；新增 `DuneControlButton` 统一蓝金按钮与插件未启用兜底；PVR 频道列表与 OSD 弹层增加台标列及 `icon_pvr.png` 缺失兜底；确认框/通知/扩展进度条/Emby 进度条主题统一；`Font.xml` 新增 `Large` 大字体集（#31870）；皮肤 PO 新增 #31860–#31866/#31870 并修复重复 ID（原 #31632–#31636 保留给详情页旧语义） |

## 二、改动明细

### 1. `script.dune-control 1.0.13`

- 新增：
  - `live_assistant.py`：`LiveAssistant`、`find_by_number`、`format_channel_line`、`epg_text`、`find_timer_conflicts`、`channel_badges`、`load_state/save_state`；JSON-RPC 使用 `PVR.GetChannels`/`PVR.GetChannelGroups`/`PVR.GetChannelGroupMembers`/`PVR.GetBroadcasts`/`PVR.GetTimers`/`Player.Open`。
  - `emby_rules.py`：`load_rules`/`save_rules`/`normalize_rules`/`is_concert_series`/`add_rule`/`remove_rule`/`rules_summary`；单字段最多 64 项、单项 ≤80 字符，写入采用临时文件+`os.replace`。
  - `emby_writeback.py`：读取 `MyVideos*.db` 的 `movie_view`/`episode_view`/`musicvideo_view` 与 `favourites.xml`，拼接 `strPath`+`strFileName` 解析 `emby://play/<id>`；产出播放完成、续播位置（1 秒 = 10,000,000 ticks，容差 5 秒）、收藏动作；调用 Emby `PlayedItems`、`FavoriteItems`、`Items/{id}/UserData`；`--sync` CLI 入口；文件锁 `/tmp/dune-emby-writeback.lock` 防止手动同步与定时器并发。
  - `player_memory.py`：`make_item_key`、`capture_snapshot`、`find_stream_index`、`remember`、`clear_items`、`needs_apply`、`subtitle_actions`；延迟按步进取整并限制 ±10s。
  - `service.py`：`PlayerMemoryService` 监听 `onAVStarted/onPlayBackStopped/onPlayBackEnded/onPlayBackError`；所有 Kodi 调用异常兜底，不打断播放。
  - `system.d/dune-emby-writeback.service` + `.timer`：`ConditionPathExists=/storage/.kodi/userdata/emby_session.json`，无 session 跳过；`OnBootSec=90s`、`OnUnitActiveSec=2min`、`WantedBy=timers.target`。
- `default.py`：新增命令 `live`、`emby-sync`、`emby-status`、`emby-rules`、`emby`、`player-memory`；对应交互菜单与顶层异常兜底；新增 #30757「保存播放器记忆失败」用于设置写入/清空失败提示。
- `addon.xml` / `package.mk`：版本 `1.0.12 → 1.0.13`；声明 `xbmc.service` 扩展；安装 5 个新 Python 模块与 2 个 systemd 单元；`post_install` 启用 `dune-emby-writeback.timer`（保留 `dune-settings-restore.service`）。
- 双语 `strings.po`：新增 #30681–#30757 共 76 条（含 #30757）；`msgfmt --check` 通过。

### 2. Kodi 补丁 `kodi-107-r207-concert-rules.patch`

- 文件：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-107-r207-concert-rules.patch`（仅改 `xbmc/filesystem/Emby/EmbyLibrary.cpp`，252 行）。
- `ConcertRuleSet`、`ParseConcertRules`、`GetConcertRules`（mtime+size 缓存、mutex 保护）、`RuleListMatches`、`RuleKeywordMatches`、`RuleForced`；`IsConcertSeries` 接入规则与优先级。
- 编译修复（由 `tools/emby-r146/compile_check.py` 单 TU 编译发现并修复）：`NormalizedTag` 与 `GetRuleStringArray` 改为复制后调用返回 void 的 `StringUtils::ToLower`；新增 `FindMusicVideoId` 通过公开 `db.GetMusicVideoInfo(path, tag, -1, VideoDbDetailsNone)` 取 `tag.m_iDbId`，替换 106 引入的受保护 `GetMusicVideoId` 调用（2 处）。
- `tools/emby-r146/compile_check_all.sh` 与 README 纳入 `107`（按 101.50→102→105→106→107 顺序零 fuzz 应用并编译受检 cpp）；`scripts/smoke-test-dune` 同步断言。

### 3. FilteredMovies 补丁 `0007`

- 文件：`projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/patches/0007-filteredmovies-r207-p1-filter-presets.patch`（697 行，改 `addon.xml`、`lib/default_entry.py`、`lib/sqlite_library.py`、`lib/video_library.py`、`lib/window_handler.py`、中英 `strings.po`、`Custom_5111_MovieFilter.xml`）；addon 版本保持 `1.6.7`，news 更新。
- 筛选值传入修正：`if val:` 过滤空字符串，避免空筛选污染状态；SQLite `runtime` 支持 `is/isnot/lessthan/greaterthan/between`；`video_library` 增加时长、A-Z、关键词规则与本地过滤，系列电影走合集标题过滤。
- 菜单交互：`AZ_BUTTON_ID=7001`、`PRESET_BUTTON_ID=7002`、`SEARCH_BUTTON_ID=7003`，控件 ID 匹配范围扩到 `1000..8999`；方案/最近搜索以 base64 JSON 存 `Skin.String(MFG.Presets)` / `Skin.String(MFG.RecentSearch)`；界面属性 `MFG.AZLabel`/`MFG.SearchLabel` 及按钮高亮状态；全部文案走 PO（#32052–#32065）。
- 单测：`tools/filteredmovies-r207/test_r207.py` 覆盖筛选过滤、方案保存/应用/删除、最近搜索去重与上限、按钮状态；`scripts/verify-addon-filteredmovies` 增加 0007 行为断言。

### 4. 皮肤 `skin.bluray 2.0.0~rc163`

- `Settings.xml`：
  - 「直播电视」分类顶部新增「直播助手」`$LOCALIZE[31860]` → `RunScript(script.dune-control,live)`；插件未启用弹 #31631。
  - 「Emby」分类新增「立即同步」#31861、`同步状态`#31862、「Emby 归类规则」#31863；「系统」分类新增「播放器记忆」#31864；均带插件未启用兜底通知。
- `Includes.xml`：
  - `StateNotice` 公用类（x/y/w/tw/h/title/visible 参数，`ThemePanelNoFocusVar` 底 + `ThemeAccentVar` 竖条 + `ThemePrimaryVar` 正文）。
  - `DuneControlButton` 公用按钮（统一焦点/非焦点蓝金贴图，按 `System.AddonIsEnabled(script.dune-control)` 执行 `RunScript(script.dune-control,<cmd>)` 或提示 #31631）。
- `MyPVRChannels.xml`：列表/焦点行增加台标缺失兜底；底部操作条加入「直播助手」按钮（id 9901）；空态/无 PVR 插件（#31866）/网络失败（#31865）/普通空态（#31598）三类 StateNotice。
- `DialogPVRChannelsOSD.xml`：频道 OSD 列表从 SimpleList 改为带 48×48 台标列的自定义 list，底层 `icon_pvr.png` 兜底、上层 `ListItem.Icon`。
- `AddonBrowser.xml`/`MyFavourites.xml`/`MyMusicNav.xml`/`MyPics.xml`/`MyPrograms.xml`/`MyPVRRecordings.xml`/`MyPVRSearch.xml`/`MyPVRTimers.xml`/`MyVideoNav.xml`：接入 StateNotice，区分网络失败/插件或内容缺失/普通空态。
- `DialogNotification.xml`（左侧强调竖条）、`DialogExtendedProgressBar.xml`（次级文字主题色）、`customEmby.xml`（进度条底槽主题色）；`DialogConfirm` 依赖 `Defaults.xml` 默认主题契约（校验通过，无冗余显式主题标签）。
- `Font.xml`：新增 `fontset id="Large" idloc="31870"`，全字体号较默认放大。
- 双语 `strings.po`：新增 #31860–#31866、#31870；修复重复 ID（#31632–#31636 保持原详情页用途）。
- `addon.xml`/`changelog.txt`/`package.mk`：版本 `2.0.0~rc162 → 2.0.0~rc163`；news 总长 1477 字符（≤1500，裁剪最旧 rc150 条目）。

### 5. 门禁、测试与发布说明

- `tools/dune-control-r207/test_p1.py`（新增，522 行，13 项）：直播号码匹配/格式化/EPG/录制冲突/RPC 状态；Emby 规则优先级/模式/读写编辑；播放器记忆延迟/键/流匹配/持久化；service 应用偏好与快照落盘；Emby 回写 split-path 读取、队列保留、网络与认证短路、`sync_once` 状态。
- `tools/filteredmovies-r207/test_r207.py`（新增，244 行）：P1-4 离线行为单测。
- `scripts/lint-scope.txt`：纳入 5 个 dune-control 新模块、`test_p1.py`、`test_r207.py` 等。
- `scripts/verify-addon-filteredmovies`：增加 0007 行为校验（方案/最近搜索/A-Z/时长/排序记忆相关 XML/PO/单测）；`scripts/verify-skin-clean.py` 增加 `check_p1_states()` 校验 StateNotice/网络失败/插件缺失/DuneControlButton/Large 字体/Defaults 主题契约。
- `scripts/smoke-test-dune`：版本断言升至 `1.0.13`/`rc163`；新增 30q R207 段（调用 `test_p1.py` + 静态断言 addon/package/timer/PO/patch/皮肤公用类）；更新 `compile_check_all.sh` 五补丁顺序断言。
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`：标题改 `rc163`/`1.0.13`，周期改 R192–R207，新增 R207 说明、WB 文档引用与真机确认项。

## 三、本机门禁结果（提交前实际复跑）

| 门禁 | 结果 |
|---|---|
| `python3 tools/dune-control-r207/test_p1.py` | PASS：13 tests OK |
| `DUNE_FM_TARBALL=/tmp/fm-r207.tar.gz bash scripts/verify-addon-filteredmovies --tarball /tmp/fm-r207.tar.gz` | PASS：R199 XML + Python 全家桶（XML/strings/settings/kdk/pyflakes/flake8/pylint/black/mypy）与 0007 行为测试、打包路径修正全部通过 |
| `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过：xml 81 / info 129 / var 92 / include 568 / texture 477 / po 281 / localize 351（94 已确认）/ version 1 / focus 203 |
| `python3 scripts/verify-skin-clean.py` | PASS（含 P1-6 状态页/空态/网络/字体缩放统一检查） |
| `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| `bash scripts/verify-kdk --strict` | PASS：errors=0 warnings=0 muted=0 |
| `python3 tools/emby-r146/compile_check.py`（干净基线零 fuzz 应用 101.50→102→105→106→107 后，以 107 指向 EmbyLibrary.cpp） | 1/1 编译通过（`xbmc_filesystem_Emby_EmbyLibrary.cpp.o`） |
| 五补丁零 fuzz 序列（权威基线 `/home/user/audit-kodi/kodi-dune.tar.gz`） | PASS：101.50/102/105/106/107 应用无失败，`.rej/.orig=0`；106+107 工作树与补丁一致 |
| PO `msgfmt --check` | PASS：皮肤与 dune-control 四个 `.po` 均通过（皮肤 281 条、dune-control 176 条） |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1（Python py_compile/pyflakes/flake8/pylint/black/mypy、Shell、C、kdk 全过；aarch64 交叉 ASan 未装 SKIP） |
| `DUNE_FM_TARBALL=/tmp/fm-r207.tar.gz bash scripts/smoke-test-dune` | PASS=316 FAIL=0 SKIP=112（112 条镜像级判据因无构建产物 SKIP） |
| R203 既有 Emby 单测 | 以 `EMBY_SRC_DIR=/tmp/kodi-r207/xbmc-e0614d7a... EMBY_RAPIDJSON_INCLUDE=/home/user/audit-kodi/deps-headers/rapidjson/include bash tools/emby-r146/run_tests.sh` 复跑 PASS=99 FAIL=0 |
| `tools/emby-r146/compile_check_all.sh` 全量 | 本机无 `sources/kodi/kodi-e0614*.tar.gz` 与完整 build 树，按脚本设计 SKIP；已用等价手工序列验证补丁零 fuzz 与 107 单 TU 编译，完整多 TU 交叉编译留 WB 构建机执行 |

## 四、文件清单

- 新增：`packages/addons/script/dune-control/{live_assistant.py,emby_rules.py,emby_writeback.py,player_memory.py,service.py}`
- 新增：`packages/addons/script/dune-control/system.d/{dune-emby-writeback.service,dune-emby-writeback.timer}`
- 修改：`packages/addons/script/dune-control/{default.py,addon.xml,package.mk}`、双语 `resources/language/.../strings.po`
- 新增：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-107-r207-concert-rules.patch`
- 新增：`projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/patches/0007-filteredmovies-r207-p1-filter-presets.patch`
- 修改：皮肤 `packages/mediacenter/kodi-theme-bluray/files/1080p/{Includes.xml,Settings.xml,MyPVRChannels.xml,DialogPVRChannelsOSD.xml,AddonBrowser.xml,MyFavourites.xml,MyMusicNav.xml,MyPics.xml,MyPrograms.xml,MyPVRRecordings.xml,MyPVRSearch.xml,MyPVRTimers.xml,MyVideoNav.xml,DialogNotification.xml,DialogExtendedProgressBar.xml,customEmby.xml,Font.xml}`、`files/{addon.xml,changelog.txt}`、双语 `files/language/.../strings.po`、`package.mk`
- 新增：`tools/dune-control-r207/test_p1.py`、`tools/filteredmovies-r207/test_r207.py`
- 修改：`scripts/{lint-scope.txt,smoke-test-dune,verify-addon-filteredmovies,verify-skin-clean.py}`、`tools/emby-r146/{compile_check_all.sh,README.md}`
- 修改：`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`
- 文档：`docs/fix/R207_p1_live_emby_writeback_ui.md`、`docs/wb-followup-R207.md`

## 五、仍需 WB / 真机闭环

1. WB 拉取 `coreelec-21-cpm` 最新 HEAD（含源码 `b1e5f268fc` 与随后的 docs 提交），按序应用 Kodi 补丁 101.50→102→103→104→105→106→107 后 clean 重编 Kodi（`kodi.bin`）；**107 含对 106 引入代码的编译修复**，未含 107 的 106 构建可能编译失败或行为不完整。
2. clean 重编 `plugin.video.filteredmovies`（`1.6.7` + 补丁 `0007`）、`skin.bluray rc163`、`script.dune-control 1.0.13`，重新打包/重编 `beta72`；确认镜像中 `dune-emby-writeback.timer` 与既有 `dune-settings-restore.service` 均启用。
3. 本机无 CoreELEC 交叉工具链/正式 Kodi 构建树/真机：未执行完整交叉编译、未实际运行 Kodi 的 C++ 归类热加载、systemd 定时器、Emby REST 写回、直播 JSON-RPC、播放器记忆服务与真机 UI 焦点/过扫描（本轮仅静态核查与离线 mock）；全部由 WB 与真机按 `docs/wb-followup-R207.md` 验收。
4. 已知范围边界：Emby 回写只回传 Kodi 相对基线发生变化的播放/收藏状态；首次遇见的条目只建立基线、不覆盖远端，远端变化仍由 Emby→Kodi 增量同步负责；回写只监听视频播放（`isPlayingVideo()`），纯音频/电台不进入播放器记忆；`emby_session.json` 不写入状态文件、日志不打印 token。
5. FilteredMovies 版本号保持 `1.6.7`（按项目约定同一版本补丁递增），WB 必须确保 0007 已进入构建；`sources/` 残留 overlay 需按旧流程清理后验证。
