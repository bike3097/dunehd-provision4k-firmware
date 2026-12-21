# WB 交接与构建回执：beta72 合入 R203（主界面音乐会迁入音乐→音乐会）

日期：2026-12-22  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉工具链、无 Kodi 正式构建树、无真机）  
源码提交：`564cbd10e2` — `R203: 主界面连续剧音乐会迁入音乐→音乐会（Emby musicvideo + 皮肤入口）`（docs 提交在其后）  
目标版本：`1.0.1R1beta72`（皮肤 `2.0.0~rc159`；插件 `plugin.video.filteredmovies 1.6.7`；dune-control `1.0.10`；dune-selftest `v5.2`）  
关联：`docs/wb-followup-R202.md`、`docs/fix/R203_concert_musicvideo.md`  
说明：本单为最新交接单，**皮肤由 rc158 更新为 rc159，Kodi 新增 106 补丁**；插件保持 `filteredmovies 1.6.7`（R202 已编可复用）。R198–R202 其余验收项继续有效。

> **注意：本单的皮肤部分已被 R204 / rc160 取代**：`MyMusicNav.xml` 的「音乐会」入口与 `#31621` 已撤销，皮肤版本改为 `2.0.0~rc160`，底部导航槽位提供「电视直播」并前移至「音乐」之后；Kodi 106 补丁与插件 1.6.7 要求继续有效。请合并按 `docs/wb-followup-R204.md` 执行构建与验收。

## 一、WB 需要做的事

1. 拉取 `coreelec-21-cpm` 最新 HEAD（含 R203 `564cbd10e2` 及其后 docs 提交）。
2. 确认 Kodi 补丁按序应用：`kodi-101.50-builtin-fastvfs.patch` → `kodi-102-native-emby.patch` → `kodi-103-dv-l5-subtitle-signal-mode.patch` → `kodi-104-fix-dovi-rpu-writen-uint64.patch` → `kodi-105-video-nav-info-click.patch` → `kodi-106-r203-concert-musicvideo.patch`。106 仅改 `xbmc/filesystem/Emby/EmbyLibrary.cpp`（文本补丁无二进制）：新增音乐会 Series 识别、写入 musicvideo、删除旧 tvshow/episode、musicvideo stale 清理、同步状态版本 1→2 触发一次全量迁移。
3. clean 重编 `kodi`（确认 106 已打入并重编 `kodi.bin`）与 `skin.bluray`（rc159）；`plugin.video.filteredmovies 1.6.7` 可复用 R202 产物，若未编过 R202 需 clean 重编。重新打包/重编 beta72（此前按 R198–R202 编过的 beta72 必须重做）。
4. 构建树校验：
   ```bash
   grep -n 'version="2.0.0~rc159"' <build>/skin.bluray/addon.xml
   grep -n '音乐\|Concerts\|31621' <build>/skin.bluray/language/resource.language.zh_cn/strings.po
   grep -n 'videodb://musicvideos/titles/' <build>/skin.bluray/1080p/MyMusicNav.xml
   grep -n 'EMBY_SYNC_STATE_VERSION = 2\|WriteMusicVideoToDb\|SetDetailsForMusicVideo' <kodi-src>/xbmc/filesystem/Emby/EmbyLibrary.cpp
   test ! -e <build>/plugin.video.filteredmovies/.github
   test ! -e <build>/plugin.video.filteredmovies/dev
   ```
5. 构建后门禁（任一 FAIL 阻断发布）：
   ```bash
   bash tools/emby-r146/compile_check_all.sh    # 必跑：干净基线 101→106 零 fuzz + 单文件交叉编译
   DUNE_FM_TARBALL=<kodi-addon-filteredmovies-源码包.tar.gz> bash scripts/verify-addon-filteredmovies
   DUNE_FM_TARBALL=<kodi-addon-filteredmovies-源码包.tar.gz> bash scripts/smoke-test-dune
   bash scripts/lint.sh -v
   bash scripts/verify-kdk --strict
   python3 scripts/verify-skin-clean.py
   python3 scripts/skin_button_contract.py
   python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray
   ```
6. 真机升级（保留 `/storage/.kodi/userdata/emby_sync_state.json` 以验证 v1→v2 自动迁移；如想验证全新安装另测）并重启 Kodi，抓取 `/storage/.kodi/temp/kodi.log` 脱敏回传；真机旧 overlay 若存在，仍按既有流程处理 `/storage/.kodi/addons/plugin.video.filteredmovies`。

## 二、真机验收补充（在 R198–R202 验收项基础上）

1. 皮肤显示 `2.0.0~rc159`；`kodi.log` 出现 Emby 同步状态升级/全量同步一次，包含 `stored N concert episodes as music videos`（N>0 时）与 `cleanup scanned ... music video rows`。
2. 主界面底部导航进入「连续剧」：原音乐会/演唱会不再出现在电视剧列表；进入「音乐」：左侧分类出现「音乐会」，点击后显示音乐会音乐视频列表（海报/标题/年份正常），确认播放有声、拖动/字幕/OSD 正常，返回键回到主界面音乐导航。
3. 确认普通电视剧仍完整保留在「连续剧」，未被误判成音乐视频；如 Emby 中的音乐会条目是 `Movie` 类型则不在本补丁规则内（仍为电影），需 Emby 侧加「音乐会/演唱会/音乐」类型或标题关键词后重同步。
4. 在 Emby 侧新增/修改/删除一个音乐会分集，确认后台 WebSocket 事件/5 分钟对账后音乐视频列表增删改正确；删除音乐会系列时音乐视频行被清理，`kodi.log` 无 SQL 报错。
5. 回归 R202（FilteredMovies SQLite 演唱会筛选/电视剧 playcount）、R201 全局背景、R200 WAL 缓存、R199 筛选页、R198 原生搜索。

## 三、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | `564cbd10e2` — `R203: 主界面连续剧音乐会迁入音乐→音乐会（Emby musicvideo + 皮肤入口）`（docs 提交在其后） |
| 目标版本 / 皮肤 / 插件（开发侧已填） | 固件 `1.0.1R1beta72`；皮肤 `2.0.0~rc159`；`plugin.video.filteredmovies 1.6.7`；dune-control `1.0.10`；dune-selftest `v5.2` |
| 本轮源文件变更（开发侧已填） | 新增 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-106-r203-concert-musicvideo.patch`（仅 `EmbyLibrary.cpp`：音乐视频写入/旧行清理/stale 清理/state v2）；皮肤 `MyMusicNav.xml` 新增音乐会入口、`zh_cn`/`en_gb` 字符串 #31621、`addon.xml`/`package.mk` rc159、`changelog.txt`；`scripts/smoke-test-dune`、`tools/emby-r146/compile_check_all.sh`、`tools/emby-r146/README.md`、`release-notes-1.0.1R1beta72`；文档两份 |
| 开发侧本地门禁（已填） | 干净基线 `xbmc-e0614d7a...` 应用 101→106 零 fuzz，无 .rej/.orig，产物与工作树一致；`ci-local.sh` FAIL=0（lint/aipq/skin-audit/smoke PASS，编译类/交叉工具类因缺依赖 SKIP）；emby-r146 mock 单测 PASS=99 FAIL=0；`lint.sh -v` FAIL=0 SKIP=1（35 py 全过）；smoke PASS=312 FAIL=0 SKIP=113；`verify-kdk --strict` 0/0/0 PASS；`verify-skin-clean.py` PASS；`skin_button_contract.py` PASS 78；`skin_audit.py` 全部通过（xml 81/info 129/var 92/include 545/texture 467/po 264/localize 335/version 1/focus 201）；`compile_check_all.sh` 本地 SKIP（无构建目录/工具链） |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| 101→106 补丁是否零 fuzz 应用（WB 填） | |
| `compile_check_all.sh` 结果（尤其 `EmbyLibrary.cpp` 编译）（WB 填） | |
| 安装树皮肤版本 rc159 / `MyMusicNav.xml` 音乐会入口 / #31621 字符串校验（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| `kodi.bin` 是否含 106 重编产物 / 时间戳 / ABI 门禁（WB 填） | |
| `smoke-test-dune`（镜像级）PASS/FAIL/SKIP（WB 填） | |
| `lint.sh -v` FAIL/SKIP（WB 填） | |
| `verify-kdk --strict` / `verify-skin-clean.py` / `skin_button_contract.py` / `skin_audit.py`（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| 真机升级后 `emby_sync_state.json` version=2 与日志 `stored N concert episodes as music videos` / `cleanup scanned ... music video rows`（WB/用户填） | |
| 真机主界面「连续剧」无音乐会 / 「音乐」→「音乐会」可见可播截图与 `kodi.log`（WB/用户填） | |
| 真机普通电视剧回归、WebSocket 新增/修改/删除音乐会分集验证（WB/用户填） | |
| R198–R202 回归结论（WB/用户填） | |
| 站点/更新日志/selftest.txt SHA 同步结果（WB 填） | |
| 真机 R203 验收结论（WB/用户填） | |

## 四、限制说明（不虚报）

- 本机 VM 无 CoreELEC 交叉工具链、无正式 Kodi 构建目录、无 Kodi 进程/真机；**未编译 `kodi.bin`/`EmbyLibrary.cpp`，未做真机视觉/遥控/播放验收**；`compile_check_all.sh` 本地为 SKIP，必须由 WB 在构建机跑通。
- 106 号补丁改到的 API 已对照 Kodi 21.3 基线头文件核对（`SetDetailsForMusicVideo`/`GetMusicVideoId`/`DeleteMusicVideo`/`GetMusicVideosNav`/`SetArtist`/`SetAlbum` 等存在且为 public）；Emby 公共逻辑由 mock 单测（99 项）覆盖，但音乐视频写入数据库与 UI 行为需 WB 重编后真机验证。
- 规则按「音乐会/演唱会/演奏会/concert 关键词或唯一音乐类型」识别；若用户 Emby 中音乐会元数据既无上述类型、标题也无关键词，可能仍留在连续剧，可在真机回传该条目 Emby 类型/Genres 后按需扩展规则。
- 皮肤新增字符串 `#31621` 为 `音乐→音乐会` 入口专用，仅改 `MyMusicNav.xml` 一处引用；`skin.bluray` 所有门禁本地通过。
