# WB 交接与构建回执：beta72 合入 R204（电视直播入口 + 撤销音乐页音乐会入口）

> **更新（R205 / rc161 / dune-control 1.0.11）**：设置已新增「直播电视」分类；底部导航槽位由点击循环升级为原生选择面板（`script.dune-control slot N`，插件未启用保留循环兜底）。皮肤版本为 `2.0.0~rc161`、dune-control 为 `1.0.11`，构建/验收请以 `docs/fix/R205_live_tv_settings_slot_picker.md` 与 `docs/wb-followup-R205.md` 为准。

日期：2026-12-22  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉工具链、无 Kodi 正式构建树、无真机）  
源码提交：`b7ddcee7be` — `R204: 移除音乐页音乐会入口，底部导航新增电视直播选项（皮肤 rc160）`（docs 提交在其后）  
目标版本：`1.0.1R1beta72`（皮肤 `2.0.0~rc160`；插件 `plugin.video.filteredmovies 1.6.7`；dune-control `1.0.10`；dune-selftest `v5.2`）  
关联：`docs/wb-followup-R203.md`、`docs/fix/R204_tv_live_entry.md`、`docs/fix/R203_concert_musicvideo.md`  
说明：本单为最新交接单。**皮肤由 rc159 更新为 rc160**；Kodi 106 补丁与 `plugin.video.filteredmovies 1.6.7` 要求沿用 R203/R202（若构建树已按 R203 编过 Kodi 106 与插件 1.6.7，可只 clean 重编 `skin.bluray` 与重打 beta72；否则先补齐 101→106 补丁并 clean 重编 Kodi、重编插件 1.6.7）。R198–R203 其余验收项继续有效，其中 **R203 的「音乐」页「音乐会」侧栏入口已按用户反馈撤销**，不得再按旧 R203 单验证该入口。

## 一、WB 需要做的事

1. 拉取 `coreelec-21-cpm` 最新 HEAD（含 R204 `b7ddcee7be` 及其后 docs 提交）。
2. 确认 Kodi 补丁按序应用到 106：`101.50 → 102 → 103 → 104 → 105 → 106`；106 仅改 `xbmc/filesystem/Emby/EmbyLibrary.cpp`。**R204 不修改 Kodi 补丁**；若已有按 R203 编好的含 106 的 `kodi.bin` 可复用，否则 clean 重编 Kodi。
3. clean 重编 `skin.bluray` rc160；`plugin.video.filteredmovies 1.6.7` 若已按 R202 编好可复用，否则 clean 重编；重新打包/重编 beta72（此前按 R203/rc159 编出的 beta72 必须重做）。
4. 构建树校验：
   ```bash
   grep -n 'version="2.0.0~rc160"' <build>/skin.bluray/addon.xml
   grep -n 'msgstr "电视直播"' <build>/skin.bluray/language/resource.language.zh_cn/strings.po
   grep -n 'Live TV' <build>/skin.bluray/language/resource.language.en_gb/strings.po
   ! grep -q '31621\|videodb://musicvideos/titles/' <build>/skin.bluray/1080p/MyMusicNav.xml
   ! grep -q '31621' <build>/skin.bluray/language/resource.language.zh_cn/strings.po
   ! grep -q '31621' <build>/skin.bluray/language/resource.language.en_gb/strings.po
   grep -n 'home.slot[1-7]),music)">Skin.SetString(home.slot[1-7],tv)' <build>/skin.bluray/1080p/SkinSettings.xml
   grep -n 'ActivateWindow(TVChannels)' <build>/skin.bluray/1080p/Home.xml
   grep -n 'EMBY_SYNC_STATE_VERSION = 2\|WriteMusicVideoToDb\|SetDetailsForMusicVideo' <kodi-src>/xbmc/filesystem/Emby/EmbyLibrary.cpp
   test ! -e <build>/plugin.video.filteredmovies/.github
   test ! -e <build>/plugin.video.filteredmovies/dev
   ```
   注：`grep -n` 数量应为 7 槽位（`SkinSettings.xml` 7 条 `music→tv`；`Home.xml` 7 个槽位各有 `ActivateWindow(TVChannels)`）。
5. 构建后门禁（任一 FAIL 阻断发布）：
   ```bash
   bash tools/emby-r146/compile_check_all.sh    # 含干净基线 101→106 零 fuzz + 单文件交叉编译
   DUNE_FM_TARBALL=<kodi-addon-filteredmovies-源码包.tar.gz> bash scripts/verify-addon-filteredmovies
   DUNE_FM_TARBALL=<kodi-addon-filteredmovies-源码包.tar.gz> bash scripts/smoke-test-dune
   bash scripts/lint.sh -v
   bash scripts/verify-kdk --strict
   python3 scripts/verify-skin-clean.py
   python3 scripts/skin_button_contract.py
   python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray
   ```
6. 真机升级（保留现有 `/storage/.kodi/userdata`，验证升级不改用户已有 `home.slotN` 配置）并重启 Kodi，抓取 `/storage/.kodi/temp/kodi.log` 脱敏回传；旧 overlay 若存在仍按既有流程处理 `/storage/.kodi/addons/plugin.video.filteredmovies`。

## 二、真机验收（在 R198–R203 验收项基础上，R203 音乐页入口作废）

1. 皮肤显示 `2.0.0~rc160`。主界面底部导航默认仍为「影片/连续剧/音乐/图片/网络/设置/收藏」，用户已有槽位配置不被覆盖。
2. 进入 设置 → 外观 → 皮肤设置 → 底部导航：对「音乐」槽位（默认第 3 位）按一次右键/确认，标签应由「音乐」变为「电视直播」；再按顺序确认后续循环为 视频 → 图片 → 网络 → 设置 → 收藏 → 无 → 影片；7 个槽位都一致。
3. 返回主界面：原「音乐」位置显示「电视直播」按钮（中文字样完整不截断、图标 `nav_tv_*` 正常）；点击进入 `TVChannels`，能看到 IPTV 频道列表并播放有声音/画面（不是回到音乐页或报错窗口）；返回键回主界面且焦点正确。
4. 未配置 PVR/IPTV 频道的干净环境：确认「电视直播」选项仍可选中并写入 `home.slotN=tv`，不会导致皮肤设置崩溃；配置好 `pvr.iptvsimple` 或现有 IPTV 源后复测频道列表。
5. 主界面「音乐」页左侧分类不再有「音乐会」项（仅保留歌手/专辑/歌曲/流派/最近添加）；「连续剧」仍不出现 Emby 音乐会/演唱会（Kodi 106 继续生效，R203 迁移与日志验收项保留）。
6. 回归 R202 FilteredMovies SQLite 演唱会筛选/电视剧 playcount、R201 全局背景、R200 WAL 缓存、R199 筛选页、R198 原生搜索、R197 Emby 增量/WebSocket。

## 三、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | `b7ddcee7be` — `R204: 移除音乐页音乐会入口，底部导航新增电视直播选项（皮肤 rc160）`（docs 提交在其后） |
| 目标版本 / 皮肤 / 插件（开发侧已填） | 固件 `1.0.1R1beta72`；皮肤 `2.0.0~rc160`；`plugin.video.filteredmovies 1.6.7`；dune-control `1.0.10`；dune-selftest `v5.2` |
| 本轮源文件变更（开发侧已填） | `MyMusicNav.xml` 删除 `#31621` 音乐会入口；`SkinSettings.xml` 7 槽位循环改为 `movies→tvshows→music→tv→video→pictures→network→settings→favorites→none→movies`；`zh_cn` 删除 `#31621`、`#31852` 改「电视直播」；`en_gb` 删除 `#31621`、保留 `Live TV`；`addon.xml`/`package.mk` rc160；`changelog.txt`；`scripts/smoke-test-dune`（rc160 + 30n 改断言）；`release-notes-1.0.1R1beta72`；R203 两份文档加取代说明；新增 `docs/fix/R204_tv_live_entry.md`、`docs/wb-followup-R204.md` |
| 开发侧本地门禁（已填） | XML 良构 PASS（Home/SkinSettings/MyMusicNav/addon）；槽位循环脚本 PASS（7 槽位 10 项全覆盖、music 后为 tv）；`smoke-test-dune` PASS=312 FAIL=0 SKIP=113（含 30n R203/R204 断言与 23i 电视入口 7 槽位/图标/双语；镜像级因无产物 SKIP）；`lint.sh -v` FAIL=0 SKIP=1（Python 35 文件 + Shell + C + kdk 全过；aarch64 交叉 ASan 未装 SKIP）；`verify-kdk --strict` errors=0/warnings=0/muted=0 PASS；`verify-skin-clean.py` PASS（include 56、media 111、透明误用 0、版本一致）；`skin_button_contract.py` PASS 78；`skin_audit.py` 全过（xml 81/info 129/var 92/include 545/texture 467/po 263/localize 334［94 提示］/version 1/focus 201）；`compile_check_all.sh` 与真实交叉编译/真机本机未执行（无工具链/构建树/真机，不虚报） |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| 本轮是否仅重编 `skin.bluray` rc160；Kodi 106 / 插件 1.6.7 是否复用既有产物（WB 填） | |
| `compile_check_all.sh` 结果（若重编 Kodi，尤其是 `EmbyLibrary.cpp` 编译）（WB 填） | |
| 安装树皮肤版本 rc160 / 中文「电视直播」/ 音乐页无音乐会入口与 #31621 / 7 槽位 music→tv 校验（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| `kodi.bin` 是否含 106 重编产物 / 时间戳 / ABI 门禁（WB 填） | |
| `smoke-test-dune`（镜像级）PASS/FAIL/SKIP（WB 填） | |
| `lint.sh -v` FAIL/SKIP（WB 填） | |
| `verify-kdk --strict` / `verify-skin-clean.py` / `skin_button_contract.py` / `skin_audit.py`（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| 真机升级后 skin.bluray 版本 rc160、既有 `home.slotN` 配置保留（WB/用户填） | |
| 真机皮肤设置把「音乐」槽位点一次切到「电视直播」截图与主界面按钮文字/图标截图（WB/用户填） | |
| 真机点击「电视直播」进入 IPTV 频道列表并播放出画有声、返回键/焦点正常截图与 `kodi.log`（WB/用户填） | |
| 真机音乐页无「音乐会」侧栏项、连续剧无音乐会回归截图（WB/用户填） | |
| Kodi 106 Emby 迁移日志 `stored N concert episodes as music videos` / `cleanup scanned ... music video rows`（若本轮重编 Kodi 或首次升级时 WB/用户填） | |
| R198–R203 回归结论（WB/用户填；R203 音乐页入口除外）（WB 填） | |
| 站点/更新日志/selftest.txt SHA 同步结果（WB 填） | |
| 真机 R204 验收结论（WB/用户填） | |

## 四、限制说明（不虚报）

- 本机 VM 无 CoreELEC 交叉工具链、无正式 Kodi 构建目录、无 Kodi 进程/真机；**未编译 `kodi.bin`/`skin.bluray` 包，未做真机视觉/遥控/IPTV 播放验收**；`compile_check_all.sh` 与镜像级冒烟只能由 WB 在构建机跑通。
- `tv` 槽位动作 `ActivateWindow(TVChannels)` 已对照 Kodi Omega `WindowTranslator.cpp` 确认映射到 `WINDOW_TV_CHANNELS`（合法窗口名）；`Home.xml` 7 个槽位均已有对应 `key="tv"` 按钮与 `nav_tv_*` 图标，本轮只改标签/循环顺序与撤销音乐页入口，未改动 PVR 窗口或 IPTV 插件。
- 若真机点击「电视直播」后无频道可看，通常是 PVR 客户端（`pvr.iptvsimple`）或 IPTV 源未配置，不是皮肤入口问题；需回传 `kodi.log` 中 PVR 相关片段进一步定位。
- 本轮未重新应用/编译 Kodi 补丁（106 未改动）；R203 的 Emby 音乐会归类与迁移测试结果沿用 `docs/fix/R203_concert_musicvideo.md`，仍需 WB 真机确认。