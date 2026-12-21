# WB 交接与构建回执：beta72 合入 R205（直播电视设置分类 + 底部导航槽位选择面板）

> **更新（R206 / rc162 / dune-control 1.0.12）**：设置 → 系统新增「备份与恢复」入口；`script.dune-control` 升至 `1.0.12`，新增 `settings_backup.py` 与 `dune-settings-restore.service`（Kodi 启动前应用 pending 恢复），皮肤升至 `2.0.0~rc162`。构建/回执请以 `docs/fix/R206_settings_backup_restore.md` 与 `docs/wb-followup-R206.md` 为准。

日期：2026-12-22  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉工具链、无 Kodi 正式构建树、无真机）  
源码提交：`4c2746cb6f` — `R205: 设置新增直播电视分类 + 底部导航槽位原生选择面板（皮肤 rc161 + dune-control 1.0.11）`（docs 提交在其后）  
目标版本：`1.0.1R1beta72`（皮肤 `2.0.0~rc161`；`script.dune-control 1.0.11`；插件 `plugin.video.filteredmovies 1.6.7`；dune-selftest `v5.2`）  
关联：`docs/wb-followup-R204.md`、`docs/fix/R205_live_tv_settings_slot_picker.md`、`docs/fix/R204_tv_live_entry.md`、`docs/fix/R203_concert_musicvideo.md`  
说明：本单为最新交接单。**皮肤由 rc160 升 rc161、dune-control 由 1.0.10 升 1.0.11**；Kodi 106 补丁与 `plugin.video.filteredmovies 1.6.7` 要求沿用 R203/R202（未变）。R198–R205 其余验收项继续有效；R204 的「电视直播」槽位与循环顺序仍保留，但槽位点击现在优先弹选择面板（插件未启用回退原循环）。R203 的「音乐会」侧栏入口仍为已撤销状态。

## 一、WB 需要做的事

1. 拉取 `coreelec-21-cpm` 最新 HEAD（含 R205 `4c2746cb6f` 及其后 docs 提交）。
2. 确认 Kodi 补丁按序应用到 106：`101.50 → 102 → 103 → 104 → 105 → 106`；**R205 不改 Kodi 补丁**；若已有按 R203 编好的含 106 的 `kodi.bin` 可复用，否则 clean 重编 Kodi。
3. clean 重编 `skin.bluray` rc161 **和** `script.dune-control` 1.0.11（Python addon 必须重打包进镜像）；`plugin.video.filteredmovies 1.6.7` 若已按 R202 编好可复用，否则 clean 重编；重新打包/重编 beta72（此前按 R204/rc160/1.0.10 编出的 beta72 必须重做）。
4. 构建树校验：
   ```bash
   grep -n 'version="2.0.0~rc161"' <build>/skin.bluray/addon.xml
   grep -n 'version="1.0.11"' <build>/script.dune-control/addon.xml
   grep -n 'name="slot"\|SLOT_OPTIONS\|handle_slot_command' <build>/script.dune-control/default.py
   grep -n '30640\|30650' <build>/script.dune-control/resources/language/resource.language.zh_cn/strings.po
   grep -c 'RunScript(script.dune-control,slot,[1-7])' <build>/skin.bluray/1080p/SkinSettings.xml   # 期望 7
   grep -n '!System.AddonIsEnabled(script.dune-control)' <build>/skin.bluray/1080p/SkinSettings.xml
   grep -n 'id="56"' <build>/skin.bluray/1080p/Settings.xml
   grep -n 'Addon.OpenSettings(pvr.iptvsimple)\|AddonBrowser\|PvrSettings\|PVRChannelManager\|PVRGroupManager\|TVGuide\|TVRecordings\|TVTIMERS\|TVChannels' <build>/skin.bluray/1080p/Settings.xml
   grep -n 'msgctxt "#31622"' <build>/skin.bluray/language/resource.language.zh_cn/strings.po
   grep -n 'EMBY_SYNC_STATE_VERSION = 2\|WriteMusicVideoToDb' <kodi-src>/xbmc/filesystem/Emby/EmbyLibrary.cpp
   test ! -e <build>/plugin.video.filteredmovies/.github && test ! -e <build>/plugin.video.filteredmovies/dev
   ```
   注：`Settings.xml` 左列应有 7 个 `onfocus SetProperty(settings.cat,...)`（play/look/net/sys/live/about/emby），右列应有 7 个列表 `50–56`。
5. 构建后门禁（任一 FAIL 阻断发布）：
   ```bash
   bash tools/emby-r146/compile_check_all.sh
   DUNE_FM_TARBALL=<kodi-addon-filteredmovies-源码包.tar.gz> bash scripts/verify-addon-filteredmovies
   DUNE_FM_TARBALL=<kodi-addon-filteredmovies-源码包.tar.gz> bash scripts/smoke-test-dune
   bash scripts/lint.sh -v
   bash scripts/verify-kdk --strict
   python3 scripts/verify-skin-clean.py
   python3 scripts/skin_button_contract.py
   python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray
   ```
6. 真机升级（保留 `/storage/.kodi/userdata`，验证既有 `home.slotN` 配置不被覆盖）并重启 Kodi，抓取 `/storage/.kodi/temp/kodi.log` 脱敏回传；旧 overlay 若存在仍按既有流程处理 `/storage/.kodi/addons/plugin.video.filteredmovies`。

## 二、真机验收（在 R198–R204 验收项基础上）

1. 版本：皮肤 `2.0.0~rc161`、脚本插件 `script.dune-control 1.0.11`。
2. 设置 → 直播电视（第 5 个分类，位于「系统」与「关于」之间）：
   - 左列 7 个分类上下循环正常、焦点竖条随分类常驻、右列 8 项列表可上下选中、返回键回左列/退出正常，无焦点丢失。
   - 「打开电视直播」进入频道列表；「IPTV 源设置」在 `pvr.iptvsimple` 启用时打开插件设置（M3U/XMLTV 配置页），禁用/未安装时打开插件浏览器；「直播电视设置」打开 PVR 设置页；「频道管理」「频道分组」「电视节目单」「录制列表」「定时录制」均能打开对应窗口/对话框，不报错、不闪退。
   - 未配置 IPTV/无频道时进入相关窗口有合理空态，不卡死；回传 `kodi.log` 确认无 `Window not found` / 条件错误。
3. 设置 → 外观 → 皮肤设置 → 底部导航：
   - 点击任一个槽位（如第 3 个「音乐」）弹出 Kodi 原生选择框：标题含「底部导航入口 + 槽位号」，10 项为 影片/连续剧/音乐/电视直播/视频/图片/网络/设置/收藏/留空；当前值带「（当前）」且列表预选在当前项。
   - 选「电视直播」后设置页标签立即变为「电视直播」，主界面该槽位显示电视直播图标/文字；选「留空」后该槽位隐藏；取消返回不改原值。
   - 7 个槽位逐一验证选择/取消；快速连续点击不重复推进槽位（插件启用时不得触发旧循环兜底）。
   - 临时禁用 `script.dune-control` 后再次点击槽位：应回退为旧的点击循环（每次推进一个入口），确认兜底可用后恢复启用。
4. 主界面点击「电视直播」进入 `TVChannels`，IPTV 频道列表可出画、有声、切台；返回键焦点正常。
5. 回归 R203/R204：连续剧无 Emby 音乐会、音乐页无「音乐会」侧栏项；R202 FilteredMovies SQLite 演唱会筛选/电视剧 playcount；R201 全局背景；R200 WAL 缓存；R199 筛选页；R198 原生搜索；R197 Emby 增量/WebSocket。

## 三、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | `4c2746cb6f` — `R205: 设置新增直播电视分类 + 底部导航槽位原生选择面板（皮肤 rc161 + dune-control 1.0.11）`（docs 提交在其后） |
| 目标版本 / 皮肤 / 插件（开发侧已填） | 固件 `1.0.1R1beta72`；皮肤 `2.0.0~rc161`；`script.dune-control 1.0.11`；`plugin.video.filteredmovies 1.6.7`；dune-selftest `v5.2` |
| 本轮源文件变更（开发侧已填） | `Settings.xml` 新增第 7 分类「直播电视」（按钮 26 / 列表 56，8 个入口）并调整左列 7 项布局与条件链；`SkinSettings.xml` 7 槽位新增 dune-control `slot N` 调用与禁用兜底；皮肤中英 `strings.po` 新增 `#31622–#31629`；皮肤 `addon.xml`/`package.mk` rc161、`changelog.txt`；`dune-control/default.py` 新增 `slot` 命令/槽位选择对话框，`addon.xml`/`package.mk` 1.0.11，中英 `strings.po` 新增 `#30640–#30650`；`scripts/smoke-test-dune`（rc161/1.0.11 + 7 分类断言 + 30o R205 mock）；`release-notes-1.0.1R1beta72`；R204 两份文档加取代说明；新增 `docs/fix/R205_live_tv_settings_slot_picker.md`、`docs/wb-followup-R205.md` |
| 开发侧本地门禁（已填） | XML 良构 PASS（Settings/SkinSettings/两个 addon.xml）；左右分类静态校验 PASS（7/7 集合一致，左按钮各 7 条 onright 且带 Action(Right)）；`smoke-test-dune` PASS=313 FAIL=0 SKIP=113（含 30o R205：设置 9 入口/槽位调用/兜底/取消/非法参数/当前项 Python mock；镜像级因无产物 SKIP）；`lint.sh -v` FAIL=0 SKIP=1（Python 35 文件 + Shell + C + kdk 全过；aarch64 交叉 ASan 未装 SKIP）；`verify-kdk --strict` 0/0/0 PASS；`verify-skin-clean.py` PASS（include 56、media 111、透明误用 0、版本一致）；`skin_button_contract.py` PASS 78；`skin_audit.py` 全过（xml 81/info 129/var 92/include 547/texture 468/po 271/localize 342［94 提示］/version 1/focus 203）；四个 `.po` `msgfmt --check` PASS；`compile_check_all.sh` 与真实交叉编译/真机本机未执行（无工具链/构建树/真机，不虚报） |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| 本轮是否重编 `skin.bluray` rc161 + `script.dune-control` 1.0.11；Kodi 106 / 插件 1.6.7 是否复用（WB 填） | |
| `compile_check_all.sh` 结果（若重编 Kodi，尤其 `EmbyLibrary.cpp`）（WB 填） | |
| 安装树版本 rc161 / dune-control 1.0.11 / 7 槽位 `slot,1..7` / 设置 live 分类与 8 入口 / 新字符串校验（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| `kodi.bin` 是否含 106 重编产物 / 时间戳 / ABI 门禁（WB 填） | |
| `smoke-test-dune`（镜像级）PASS/FAIL/SKIP（WB 填） | |
| `lint.sh -v` FAIL/SKIP（WB 填） | |
| `verify-kdk --strict` / `verify-skin-clean.py` / `skin_button_contract.py` / `skin_audit.py`（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| 真机设置「直播电视」分类 8 入口逐一打开结果与 `kodi.log` 无 window/condition 错误（WB/用户填） | |
| 真机槽位选择面板截图（10 项/当前项标记/预选）与选择「电视直播」/「留空」/取消结果（WB/用户填） | |
| 真机禁用 `script.dune-control` 后循环兜底回归（WB/用户填） | |
| 真机主页「电视直播」进 IPTV 频道列表、出画有声、切台/返回（WB/用户填） | |
| 真机无 PVR/未装 iptvsimple 场景回退与空态（WB/用户填） | |
| R198–R204 回归结论（WB/用户填；R203 音乐页入口仍作废）（WB 填） | |
| 站点/更新日志/selftest.txt SHA 同步结果（WB 填） | |
| 真机 R205 验收结论（WB/用户填） | |

## 四、限制说明（不虚报）

- 本机 VM 无 CoreELEC 交叉工具链、无正式 Kodi 构建目录、无 Kodi 进程/真机；**未编译 `kodi.bin`/皮肤/插件包，未做真机视觉、遥控焦点、DialogSelect 外观与 IPTV 播放验收**。
- `Settings.xml` 中 PVR 窗口/对话框动作 `ActivateWindow(PvrSettings)`、`TVChannels`、`TVGuide`、`TVRecordings`、`TVTIMERS`、`PVRChannelManager`、`PVRGroupManager` 已对照 Kodi Omega `WindowTranslator.cpp` 映射表确认存在；`Addon.OpenSettings(pvr.iptvsimple)` 为 Kodi 内置命令且用 `System.AddonIsEnabled(pvr.iptvsimple)` 做互补回退到 `AddonBrowser`，但未在真机执行；若 `PVRChannelManager`/`PVRGroupManager` 对话框不能由 `ActivateWindow` 打开，需回传日志后改走 PvrSettings 内部按钮。
- 槽位选择面板采用 `xbmcgui.Dialog().select()` + 皮肤 `DialogSelect.xml`，当前项以文本「（当前）」和 `preselect` 标出，不显示图标（DialogSelect 简表未扩展图标以避免影响音轨/字幕选择框）；选中后通过 `Skin.SetString(home.slotN,<value>)` 即时写入，未直接编辑 `guisettings.xml`。
- 槽位 `none` 对应 `home.slotN=none` 隐藏该槽位，与旧循环逻辑一致；选择面板取消返回 `-1` 不写入；非法参数（非 1–7）记录 WARN 并忽略。
- R205 未修改 Kodi 106 补丁与 FilteredMovies 插件；R203 Emby 音乐会归类与 R204 去音乐页入口仍沿用前次验证结果，需 WB 重新打包后在真机回归。