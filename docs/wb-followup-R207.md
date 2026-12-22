# WB 交接与构建回执：beta72 合入 R207（P1 直播助手 / Emby 回写与规则 / FilteredMovies 增强 / 播放器记忆 / 界面一致性）

日期：2026-12-22  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉工具链、无完整 Kodi 构建树、无 Kodi 进程、无真机）  
源码提交：`b1e5f268fc`（R207 源码；docs 提交在其后，以 `git log` 为准；上一笔 `e6bd77cc2a`）  
目标版本：`1.0.1R1beta72`（皮肤 `2.0.0~rc163`；`script.dune-control 1.0.13`；插件 `plugin.video.filteredmovies 1.6.7` + 补丁 `0007`；Kodi 补丁 `101.50 → 107`；dune-selftest `v5.2`）  
关联：`docs/fix/R207_p1_live_emby_writeback_ui.md`、`docs/wb-followup-R206.md`、`docs/fix/R206_settings_backup_restore.md`、`docs/fix/R203_concert_musicvideo.md`  
说明：本单为最新交接单。**皮肤 rc162 → rc163、dune-control 1.0.12 → 1.0.13、Kodi 新增补丁 107、FilteredMovies 新增补丁 0007**。R198–R206 的验收项继续有效（尤其 R203/R204 音乐会归类与电视直播入口、R205 直播设置与槽位选择、R206 备份恢复与 `dune-settings-restore.service`）。本轮新增 `dune-emby-writeback.service/.timer`，必须在镜像构建/打包中实际安装并启用。

## 一、WB 需要做的事

1. 拉取 `coreelec-21-cpm` 最新 HEAD（含 `b1e5f268fc` 与随后的 docs 提交）。
2. **Kodi 补丁按序应用到 107**：`kodi-101.50-builtin-fastvfs.patch` → `kodi-102-native-emby.patch` → `kodi-103-...` → `kodi-104-...` → `kodi-105-video-nav-info-click.patch` → `kodi-106-r203-concert-musicvideo.patch` → `kodi-107-r207-concert-rules.patch`，然后 **clean 重编 Kodi（`kodi.bin`）**。重要：107 除了增加 `ConcertRuleSet`/规则热加载，还修复了 106 引入的两处 Kodi 21.3 编译问题（`NormalizedTag`/`GetRuleStringArray` 的 `StringUtils::ToLower` 返回值重载、受保护 `GetMusicVideoId`→公开 `GetMusicVideoInfo` 封装 `FindMusicVideoId`）；缺 107 的 106 构建可能编译失败或归类规则无效。**此前按 R206/106 编出的 `kodi.bin` 不可复用。**
3. **FilteredMovies 必须 clean 重编**（`kodi-addon-filteredmovies` 版本仍 `1.6.7`，但新增 `patches/0007-filteredmovies-r207-p1-filter-presets.patch`，`addon.xml` news 已更新；CoreELEC 若对同版本缓存跳过重编，请删除该 addon 的 build/unpack 缓存后重编）。
4. **clean 重编 `skin.bluray` rc163 与 `script.dune-control` 1.0.13**（含新文件 `live_assistant.py`、`emby_rules.py`、`emby_writeback.py`、`player_memory.py`、`service.py` 与 systemd 单元 `dune-emby-writeback.service/.timer`；`post_install` 会 `enable_service dune-emby-writeback.timer`，并保留 `dune-settings-restore.service`）。重新打包/重编 `beta72`（此前 rc162/1.0.12 的 beta72 必须重做）。
5. 安装树/镜像校验（`<root>` 为安装树或镜像挂载根，按构建机实际路径替换）：
   ```bash
   grep -n 'version="2.0.0~rc163"' <root>/usr/share/kodi/addons/skin.bluray/addon.xml
   grep -n 'version="1.0.13"' <root>/usr/share/kodi/addons/script.dune-control/addon.xml
   for f in live_assistant.py emby_rules.py emby_writeback.py player_memory.py service.py; do
     test -f <root>/usr/share/kodi/addons/script.dune-control/$f || echo "MISSING $f"
   done
   grep -n 'point="xbmc.service" library="service.py"' <root>/usr/share/kodi/addons/script.dune-control/addon.xml
   test -f <root>/usr/lib/systemd/system/dune-emby-writeback.service
   test -f <root>/usr/lib/systemd/system/dune-emby-writeback.timer
   grep -n 'ExecStart=-/usr/bin/python3 /usr/share/kodi/addons/script.dune-control/emby_writeback.py --sync\|ConditionPathExists=/storage/.kodi/userdata/emby_session.json' <root>/usr/lib/systemd/system/dune-emby-writeback.service
   grep -n 'OnBootSec=90s\|OnUnitActiveSec=2min\|Unit=dune-emby-writeback.service\|WantedBy=timers.target' <root>/usr/lib/systemd/system/dune-emby-writeback.timer
   ls -l <root>/etc/systemd/system/timers.target.wants/ 2>/dev/null | grep dune-emby-writeback.timer   # 或 rootfs 对应 usr/etc/systemd/system/timers.target.wants，按构建期 enable_service 实际落地位置确认
   grep -n 'RunScript(script.dune-control,live)' <root>/usr/share/kodi/addons/skin.bluray/1080p/Settings.xml
   grep -n 'RunScript(script.dune-control,emby-sync)\|RunScript(script.dune-control,emby-status)\|RunScript(script.dune-control,emby-rules)\|RunScript(script.dune-control,player-memory)' <root>/usr/share/kodi/addons/skin.bluray/1080p/Settings.xml
   grep -n 'name="StateNotice"\|name="DuneControlButton"' <root>/usr/share/kodi/addons/skin.bluray/1080p/Includes.xml
   grep -n 'fontset id="Large"' <root>/usr/share/kodi/addons/skin.bluray/1080p/Font.xml
   grep -n 'msgctxt "#31860"\|msgctxt "#31864"\|msgctxt "#31865"\|msgctxt "#31866"\|msgctxt "#31870"' <root>/usr/share/kodi/addons/skin.bluray/language/resource.language.zh_cn/strings.po
   grep -n 'msgctxt "#30681"\|msgctxt "#30757"' <root>/usr/share/kodi/addons/script.dune-control/resources/language/resource.language.zh_cn/strings.po
   grep -n '32052\|32065' <root>/usr/share/kodi/addons/plugin.video.filteredmovies/resources/language/resource.language.zh_cn/strings.po
   grep -n 'MFG.Presets\|filter.az\|filter.duration' <root>/usr/share/kodi/addons/plugin.video.filteredmovies/lib/window_handler.py <root>/usr/share/kodi/addons/plugin.video.filteredmovies/lib/video_library.py
   test ! -e <root>/usr/share/kodi/addons/script.dune-control/__pycache__
   ```
   关键：`dune-emby-writeback.timer` 必须在构建产物中被 `post_install` 启用（`timers.target.wants/` 存在软链或等效 enable 结果）；若未启用，手动「立即同步」仍可用，但后台每 2 分钟回写不会跑，本单不通过。
6. 构建后门禁（任一 FAIL 阻断发布）：
   ```bash
   bash tools/emby-r146/compile_check_all.sh          # 必须 PASS，含 101.50→102→105→106→107 零 fuzz 与受检 cpp 全编译
   DUNE_FM_TARBALL=<kodi-addon-filteredmovies-源码包.tar.gz> bash scripts/verify-addon-filteredmovies
   DUNE_FM_TARBALL=<kodi-addon-filteredmovies-源码包.tar.gz> bash scripts/smoke-test-dune
   bash scripts/lint.sh -v
   bash scripts/verify-kdk --strict
   python3 scripts/verify-skin-clean.py
   python3 scripts/skin_button_contract.py
   python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray
   EMBY_SRC_DIR=<构建树 Kodi 源码根> EMBY_RAPIDJSON_INCLUDE=<rapidjson include> bash tools/emby-r146/run_tests.sh
   ```
   若 `compile_check_all.sh` 在 `EmbyLibrary.cpp` 报 `NormalizedTag`/`GetMusicVideoId` 编译错误，先确认 107 是否按序应用（107 已含修复）；仍失败请回传完整编译日志与补丁应用输出。
7. 真机升级（保留 `/storage/.kodi/userdata` 与已有 `/storage/.config/dune-settings/`、`/storage/.config/{pppoe/pppoe.conf,aipq/preset,vxp/preset,dovi5.conf}`），重启后抓取：
   - `/storage/.kodi/temp/kodi.log`、`/storage/.kodi/temp/log/dune-control.log`
   - `journalctl -b -u dune-emby-writeback.timer -u dune-emby-writeback.service -u kodi.service`
   - `systemctl status dune-emby-writeback.timer`、`systemctl list-timers --all | grep dune-emby-writeback`
   - `/storage/.config/dune-settings/` 下 `emby_writeback.json`、`emby_rules.json`、`live.json`、`player_memory.json`（如存在，脱敏后回传；不要上传 `emby_session.json`）
   - 若发现异常另附 `ls -la /storage/.config/dune-settings /usr/share/kodi/addons/script.dune-control /usr/share/kodi/addons/plugin.video.filteredmovies`（脱敏）

## 二、真机验收

1. **版本/服务基础**：皮肤 `2.0.0~rc163`、`script.dune-control 1.0.13`、`plugin.video.filteredmovies 1.6.7`；`systemctl is-enabled dune-emby-writeback.timer` 为 `enabled`，`dune-settings-restore.service` 仍 enabled；`journalctl -b -u kodi.service` 无皮肤 XML/缩略图/PO 警告，`dune-control` 服务日志出现 `[script.dune-control/memory] service started`。
2. **P1-1 直播助手**：
   - 设置 → 直播电视 → 首项「直播助手」可打开菜单；`MyPVRChannels` 频道页底部工具条「直播助手」按钮可打开同一菜单（插件禁用时提示「DuneHD 增强功能插件未启用」、无死键）。
   - 菜单 7 项：输入频道号（试 `5`、`5.1`、前导 `05`、不存在的号码）、选择频道（当前分组，带当前/下一节目与录制/预约标记）、切换频道分组（选后重开/重启仍记住）、返回上次频道、当前/下一节目详情、直播流信息（播放直播时有编码/分辨率/码率等，未播放提示「当前没有播放视频」）、录制/取消录制当前频道。
   - 若当前频道与已有定时录制时间重叠，录制前出现冲突确认框（列出冲突节目名，选「否」不录制，选「是」继续）；无冲突时直接发送录制切换并提示。
   - 频道列表页与播放中频道 OSD 弹层均显示频道台标；人为让某频道无台标（或选无台标频道）显示 `icon_pvr.png` 兜底，不出现空白破图。
   - 无 PVR 插件/频道为空/断网分别显示对应 StateNotice 提示，不落回 Estuary 白底。
3. **P1-2 Emby 双向回写**：
   - 先在 Emby 正常登录（`/storage/.kodi/userdata/emby_session.json` 存在；若未登录，定时服务应静默跳过、日志不刷错误）。
   - 设置 → Emby 新增「立即同步」「同步状态」「Emby 归类规则」三项；「同步状态」显示上次尝试/成功/状态/变化数/待重试数。
   - 播放一部电影到中间停止：手动「立即同步」后 Emby 网页端该影片出现续播进度（容差约几秒）；继续播放到结束（或标记已播），同步后 Emby 显示已播且续播进度清除；在 Kodi 切换收藏心形后同步，Emby 收藏状态同步变化；剧集单集同理。
   - 不点手动同步，等待 `dune-emby-writeback.timer` 2 分钟内触发；`emby_writeback.json` 权限 600、目录 700；日志不出现 accessToken/session 内容。
   - 断网后播放并停播，等待/手动同步：队列 `pending` 增加、状态为 `queued`，不出现密集请求/卡 UI；恢复网络后重试成功，`pending` 归零；若连续失败，等待间隔逐级增长（30s 起）。
   - 重启设备后队列/状态保留，未完成项继续重试；快速连续点「立即同步」不产生并发写入（忙碌时提示/跳过，不崩溃）。
   - 混合场景：在 Kodi 本地改播放进度/收藏后远端也发生变化时，以本地变化为准；首次同步不会把旧的 Kodi 历史状态批量覆盖远端（首次仅建基线）。
4. **P1-3 Emby 归类规则**：
   - 设置 → Emby → Emby 归类规则：可看当前状态、切换 `auto/strict/off`、增删包含关键词/类型、排除关键词/类型、强制归入/排除（剧集 ID 或名称）、恢复默认；保存后弹「规则已保存」，`/storage/.config/dune-settings/emby_rules.json` 权限 600、内容为规范化 JSON。
   - 配置生效（下一次 Emby 同步/重启 Kodi 后观察）：例如在 `force_not_concert` 加入某音乐会剧集名，它应保留在「连续剧」；在 `force_concert` 加入普通剧集名，它应迁入音乐视频库并从连续剧移除；`exclude_keywords` 命中剧集名则不归类；`strict` 仅按自定义规则、`off` 完全关闭自动归类（后续改回 `auto` 可恢复）。
   - 规则 JSON 损坏/不可读时回退 `auto` 默认规则，不崩溃；日志有明确错误但不刷屏。
5. **P1-4 FilteredMovies 增强（不做 T9）**：
   - 打开筛选页：A-Z 按钮弹出「全部+A–Z」，选某字母后只显示该首字母标题，按钮高亮显示 `A-Z: X`；再次选全部恢复。
   - 搜索按钮：输入关键词后只显示标题匹配项；最近搜索最多 8 条、重复搜索置顶去重、可选最近项或清空；不出现 T9/数字键盘。
   - 时长筛选（仅电影/演唱会/纪录片的电影条目）：五档与年份/类型/评分可组合，结果与数量正确；剧集/合集不因时长条件报错或空白。
   - 方案按钮：保存当前筛选条件（含排序）命名后出现在列表；可应用、删除、最多 8 套；重启 Kodi 后方案与最近搜索仍在（存皮肤字符串）。
   - 排序方式切换后关闭重开筛选窗口保持上次排序；继续观看进度条在电影/剧集卡片显示正常；对比默认主题与黑金主题按钮/焦点/次级文字配色一致。
   - 确认 0007 的 PO 新文案中文/英文显示无方块、无乱码。
6. **P1-5 播放器记忆**：
   - 播放某剧集 S01E01，切换音轨、打开字幕（选某语言/名称字幕）、调整音频延迟（如 +0.2s）与字幕延迟（如 0.5s），停止；播放同一剧 S01E02 时约 1 秒后自动应用相同音轨/字幕与延迟（无需手动再设）；换一部电影不串用；若剧集内找不到对应语言字幕，则优先按名称/索引兜底或保持不崩溃。
   - 播放一部电影设置音轨/字幕后重播自动恢复；直播频道（有视频时）记住音轨/字幕偏好；播放不同频道不串用。
   - 设置 → 系统 → 播放器记忆：列表显示已记忆条目（标题/时间/音轨/字幕/延迟），可清空单条或全部；清空后重播不再自动应用；状态文件 `/storage/.config/dune-settings/player_memory.json` 权限 600、最多保留 300 条。
   - 将状态文件目录改为只读（或模拟写入失败）后清空/保存，应弹出「保存播放器记忆失败/Failed to save player memory」并记日志，不静默成功、不影响播放。
7. **P1-6 界面一致性**：
   - 10 个窗口（AddonBrowser、Favourites、MusicNav、Pics、Programs、PVRChannels、PVRRecordings、PVRSearch、PVRTimers、VideoNav）在空库/无 PVR 插件/断网时显示统一深蓝玻璃 StateNotice 与强调竖条，无白底白字、无 Estuary 风格回退。
   - 通知条左侧有主题强调竖条；确认框/扩展进度条/Emby 扫描进度条文字与底槽颜色跟随主题（OPPO 深蓝/黑金切换后均正常）。
   - 设置 → 界面 → 皮肤 → 字体可选「大字体/Large」，切换后全皮肤文字放大且不裁切、不重叠（重点看主界面底栏、设置右列、列表行、弹窗按钮）；切回默认正常。
   - 过扫描边界：屏幕四角/边缘文字与底部导航无超出安全区（本机仅做 56px 静态边距检查，真机需目视确认；异常可用 Kodi 内置画面缩放校准兜底）。
   - 检查皮肤字符串无重复 ID、设置列表项可滚动/焦点正常/返回键正常，菜单项不重叠。
8. **回归 R198–R206**：
   - R206 设置→系统「备份与恢复」仍可备份/恢复/重启 pending 生效；`dune-settings-restore.service` 与 `dune-emby-writeback.timer` 不冲突，启动日志均无错误。
   - R205 直播电视分类 8 入口、底部导航槽位选择面板；R203/R204 Emby 音乐会不再出现在连续剧、电视直播入口可打开 IPTV 频道列表；R197 开机无变化不全量同步、WebSocket 更新；R198–R202 FilteredMovies 原有筛选/字幕音轨选择器/倍速/全局背景/排序/续播不退化；ISO 播放有声不卡顿。

## 三、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | `b1e5f268fc`（R207 源码；docs 提交在其后；上一笔 `e6bd77cc2a`） |
| 目标版本 / 皮肤 / 插件（开发侧已填） | 固件 `1.0.1R1beta72`；皮肤 `2.0.0~rc163`；`script.dune-control 1.0.13`；`plugin.video.filteredmovies 1.6.7`（含 0007 补丁，需 clean 重编）；Kodi 补丁 `101.50→107`；dune-selftest `v5.2` |
| 本轮源文件变更（开发侧已填） | dune-control：新增 `live_assistant.py`、`emby_rules.py`、`emby_writeback.py`、`player_memory.py`、`service.py`、`system.d/dune-emby-writeback.{service,timer}`；`default.py` 新增 `live/emby-sync/emby-status/emby-rules/emby/player-memory` 命令与多语言提示；`addon.xml`/`package.mk` 升 1.0.13、声明 xbmc.service、安装新模块/单元并启用 `dune-emby-writeback.timer`；双语 PO 新增 #30681–#30757。Kodi：新增 `kodi-107-r207-concert-rules.patch`（Emby 音乐会归类规则热加载 + 106 的 ToLower/GetMusicVideoId 编译修复）。FilteredMovies：新增 `0007-filteredmovies-r207-p1-filter-presets.patch`（筛选方案/最近搜索/A-Z/时长/排序记忆与 UI/PO/单测）。皮肤：`Includes.xml` 新增 StateNotice/DuneControlButton，`Settings.xml` 新增直播助手/Emby 立即同步/状态/规则/播放器记忆入口，`MyPVRChannels.xml`/`DialogPVRChannelsOSD.xml` 台标兜底+直播助手按钮，10 窗口空态/网络/插件缺失，通知/进度条/Emby 主题统一，`Font.xml` Large 字体集，PO 新增 #31860–#31866/#31870 并修重复 ID，版本升 rc163；`verify-addon-filteredmovies`/`verify-skin-clean.py`/`smoke-test-dune`/`lint-scope.txt`/`compile_check_all.sh`/README/`release-notes-1.0.1R1beta72` 同步更新；新增两套单测与 R207 两份文档 |
| 开发侧本地门禁（已填） | XML 良构/skin_audit 全过（xml 81/info 129/var 92/include 568/texture 477/po 281/localize 351［94 已确认］/version 1/focus 203）；`verify-kdk --strict` 0/0/0 PASS；`verify-skin-clean.py` PASS；`skin_button_contract.py` PASS 78；四个 `.po` `msgfmt --check` PASS；`tools/dune-control-r207/test_p1.py` 13/13 OK；`verify-addon-filteredmovies`（R199 全家桶+0007 行为）PASS；`lint.sh -v` FAIL=0 SKIP=1（Python/Shell/C/kdk 全过，aarch64 交叉 ASan 未装 SKIP）；`smoke-test-dune` PASS=316 FAIL=0 SKIP=112（镜像级因无产物 SKIP）；`emby-r146/run_tests.sh` PASS=99 FAIL=0；权威基线零 fuzz 依次应用 101.50→102→105→106→107 无 `.rej/.orig`；`compile_check.py` 107 单 TU（`EmbyLibrary.cpp`）1/1 编译通过；`compile_check_all.sh` 与完整交叉编译本机未执行（无完整构建树/工具链，不虚报） |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| Kodi 补丁应用顺序/结果：101.50→102→103→104→105→106→107 零 fuzz（WB 填） | |
| 是否 clean 重编 Kodi（含 106+107）、FilteredMovies 1.6.7（含 0007）、skin rc163、dune-control 1.0.13（WB 填） | |
| 安装树校验：rc163 / 1.0.13 / 5 个新 py / `dune-emby-writeback.service/.timer` / `timers.target.wants` 已启用（WB 填） | |
| 安装树校验：Settings.xml 5 个新入口、Includes StateNotice/DuneControlButton、Font Large、PO #31860–#31866/#31870 & #30681–#30757、FilteredMovies #32052–#32065/0007 代码、无 `__pycache__`（WB 填） | |
| `compile_check_all.sh` 结果（五补丁零 fuzz + 受检 cpp 编译数/失败数）（WB 填） | |
| `run_tests.sh`（Emby mock 单测）结果（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| `kodi.bin` 是否含 106+107 重编产物 / 时间戳 / ABI 门禁（WB 填） | |
| `smoke-test-dune`（镜像级）PASS/FAIL/SKIP（WB 填） | |
| `lint.sh -v` FAIL/SKIP（WB 填） | |
| `verify-kdk --strict` / `verify-skin-clean.py` / `skin_button_contract.py` / `skin_audit.py`（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| 真机：皮肤 rc163、dune-control 1.0.13、FM 1.6.7、`dune-emby-writeback.timer` enabled、`dune-settings-restore.service` 未受影响（WB/用户填） | |
| 真机 P1-1 直播助手：频道号 5/5.1/前导零、分组切换/记忆、上次频道、EPG、录制冲突确认、直播流信息、录制开关、台标兜底、频道页按钮、禁用兜底（WB/用户填） | |
| 真机 P1-2 Emby 回写：立即同步/状态、已播/续播/收藏回写、2 分钟定时器、断网 pending/退避/恢复、重启队列保留、无 token 日志、文件权限（WB/用户填） | |
| 真机 P1-3 归类规则：规则增删/模式切换/保存 JSON 600、force/ exclude/ strict/off 生效、热加载、损坏回退 auto（WB/用户填） | |
| 真机 P1-4 FilteredMovies：A-Z/最近搜索/关键词/时长组合/方案保存应用删除重启保留/排序记忆/主题配色/无 T9（WB/用户填） | |
| 真机 P1-5 播放器记忆：跨集/电影/频道应用音轨字幕延迟、查看/清空、写入失败提示 #30757、文件权限/最多 300 条（WB/用户填） | |
| 真机 P1-6 界面：10 窗口空态/断网/缺插件 StateNotice、通知/弹窗/进度条主题、Large 字体切换、过扫描目视、无白底文字（WB/用户填） | |
| 真机回归：R198–R206（含 R206 备份恢复/启动 pending、R203/R204 音乐会与直播入口、R205 设置与槽位、R197 增量同步、ISO 播放）（WB/用户填） | |
| 真机日志/产物：kodi.log、dune-control.log、journalctl、状态文件脱敏回传（WB/用户填） | |
| 站点/更新日志/selftest.txt SHA 同步结果（WB 填） | |
| 真机 R207 验收结论（WB/用户填） | |

## 四、限制说明（不虚报）

- 本机 VM 无 CoreELEC 交叉工具链、无正式 Kodi 构建目录、无 Kodi 进程/真机；**未编译打包、未验证真机 UI 焦点/滚动/过扫描、未实际执行 systemd 定时器与启动顺序、未验证真实 Emby 服务器 REST 端点/认证/收藏回写、未执行直播 JSON-RPC 与播放器记忆服务运行期**。
- `kodi-107` 只通过宿主 `compile_check.py` 对 `EmbyLibrary.cpp` 单 TU 编译（1/1）；C++ 归类规则的真实 Kodi 运行时读取、热加载缓存、Emby 同步后条目迁移需 WB 完整重编并由真机验证。`compile_check_all.sh` 已纳入 107，但在本机缺少 `sources/kodi/kodi-e0614*.tar.gz` 与完整构建树，故只做了权威基线的零 fuzz 补丁应用与单 TU 编译，完整门禁交 WB 执行。
- `emby_writeback.py` 依赖 `/storage/.kodi/userdata/emby_session.json` 与 `MyVideos*.db`/`favourites.xml` 的字段格式；已用临时 SQLite 与 mock API 覆盖 `movie_view/episode_view/musicvideo_view` 与 split-path，真实设备 Emby 库表结构/路径格式需真机确认。Emby 回写只处理本地相对基线发生变化的条目（本地优先），首次仅建基线；只监听视频播放（`isPlayingVideo()`），纯音频/电台不参与播放器记忆；`pending` 重试按 30s 起指数退避至 1800s，非立即必达。
- `dune-emby-writeback.service` 为 oneshot、`ExecStart` 前缀 `-` 且 `ConditionPathExists` 依赖登录 session，未登录时不会回写也不会报错刷屏；WB 必须确认 `dune-emby-writeback.timer` 在 `timers.target.wants` 中实际启用。`emby_rules.json` 写入采用临时文件+fsync+`os.replace`，规则最多 64 项/字段、单项 ≤80 字符；损坏文件回退 `auto` 启发式。
- `player_memory.json` 写入失败时服务侧只记日志不打断播放，设置菜单操作失败弹 #30757；服务仅覆盖 `isPlayingVideo()`，纯音频频道/电台不在本轮范围；延迟上下限 ±10s，字幕延迟通过 Kodi Action 0.1s 步进，长距离调整耗时随步数增加（上限 200 步）。
- FilteredMovies 版本号保持 `1.6.7`，补丁 `0007` 必须进入构建；方案/最近搜索保存在皮肤字符串（`MFG.Presets`/`MFG.RecentSearch`），受皮肤设置存储影响，清除皮肤用户数据会丢失；最多 8 套方案/8 条最近搜索；时长筛选仅对电影类型有效（剧集/合集不支持 runtime），A-Z/关键词按标题首字母/子串匹配，系列电影按合集标题过滤。
- `skin.bluray` 的 `addon.xml` news 总长 1477 字符（≤1500），为容纳 rc163 裁剪了最旧 rc150 行；`DialogConfirm` 依赖 `Defaults.xml` 默认主题契约，已通过 kdk strict 与 `verify-skin-clean.py`，真机弹窗显示仍需确认。
- R207 仅升级到 `1.0.1R1beta72` 内轮次，不升 `beta73`；`emby_session.json` 故意不写入/不打印，请勿将状态文件、日志或备份 zip 发到公开位置。
