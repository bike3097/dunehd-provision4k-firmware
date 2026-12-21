# R203 主界面连续剧音乐会迁入音乐→音乐会 修复报告

日期：2026-12-22  
源码提交：`564cbd10e2`（R203 源码；docs 提交在其后）  
目标版本：固件 `1.0.1R1beta72`、皮肤 `2.0.0~rc159`、插件 `plugin.video.filteredmovies 1.6.7`（不变）  
关联：`docs/fix/R202_filteredmovies_sqlite_genre_tvplaycount.md`、`docs/wb-followup-R202.md`、`docs/wb-followup-R203.md`

> **更新（R204 / rc160）**：按用户反馈已撤销 `MyMusicNav.xml` 的「音乐会」侧栏入口与 `#31621` 字符串；保留 Kodi 106 补丁（Emby 音乐会/演唱会写入音乐视频库、不再进连续剧）。底部导航槽位新提供「电视直播」入口并前移到「音乐」后一位。构建/验收请以 `docs/fix/R204_tv_live_entry.md` 与 `docs/wb-followup-R204.md` 为准。

## 一、结论

用户反馈主界面「连续剧」里混入音乐会影片，期望归到主界面「音乐」或「音乐会」。定位确认这是 **Emby 原生同步 + 主界面媒体分类** 问题，不是 FilteredMovies 筛选页问题：

- Emby 中音乐会常被媒体库扫描成 `Series` / `Episode`，`kodi-102-native-emby.patch` 的 `CEmbyLibrary` 对所有 `Series`/`Episode` 无条件写入 Kodi `tvshow`/`episode` 表，因此必然出现在主界面「连续剧」。
- 主界面「音乐」页 `MyMusicNav.xml` 左侧仅有歌手/专辑/歌曲/流派/最近添加，没有音乐视频（音乐会）入口。

本轮修复：

| # | 问题 | 根因 | 修复 |
|---|---|---|---|
| 1 | 音乐会影片出现在主界面「连续剧」 | Emby `Series`/`Episode` 全量/增量同步都写入 `tvshow`/`episode`，未区分音乐会类；`EmbySyncState.version=1` 旧状态还会阻止重分类 | 新增 `kodi-106-r203-concert-musicvideo.patch`：识别音乐会类 `Series`，全量与增量同步将其 `Episode` 写入 Kodi `musicvideo` 表（`SetDetailsForMusicVideo`），删除旧 `tvshow`/`episode` 行，并把 `musicvideo` 纳入 stale/duplicate 清理与 Purge；同步状态版本升至 2，已有设备首次启动自动全量迁移一次 |
| 2 | 主界面「音乐」没有「音乐会」入口 | `MyMusicNav.xml` 无音乐视频分类，语言包无对应字符串 | 左侧分类新增「音乐会」（`$LOCALIZE[31621]`），点击 `ActivateWindow(Videos,videodb://musicvideos/titles/,return)` 打开 Kodi 音乐视频库；中/英文语言包补「音乐会 / Concerts」；皮肤升至 `2.0.0~rc159` |

### 音乐会类识别规则（`IsConcertSeries`）

满足任一条件即按音乐会/演唱会处理（仅作用于 Emby `Series`，电影 `Movie` 不受影响）：

1. `Genres` 任一类型为 `音乐会` / `演唱会` / `演奏会` / `concert` / `concerts` / `live concert`（大小写与首尾空白不敏感）；
2. `Name` 或 `OriginalTitle` 含 `音乐会` / `演唱会` / `演奏会` / `concert`；
3. `Genres` 仅有一个且为 `音乐` / `music`。

普通电视剧（如多类型「剧情/音乐」且标题不含上述关键词）不会被改判。音乐视频标题：单集若分集标题为空、等于系列名或为「Episode N / 第 N 集 / 第 N 期」等通用名，使用系列名；否则保留分集标题。艺人/专辑写系列名，类型确保包含音乐类；海报优先用系列封面，缩略图优先用分集剧照，背景用系列 backdrop。

## 二、改动明细

- 新增 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-106-r203-concert-musicvideo.patch`（文本补丁，仅改 `xbmc/filesystem/Emby/EmbyLibrary.cpp`）：
  - 新增 `EMBY_SYNC_STATE_VERSION = 2`；`LoadSyncState` 仅接受 v2，旧 v1 状态自动回落一次全量同步完成迁移；`SaveSyncState`/全量初始化写 v2。
  - 新增 `IsConcertSeries`、`IsConcertGenre`、`IsMusicGenre`、`HasConcertKeyword`、`IsGenericEpisodeTitle`、`BuildMusicVideoArt`、`FillMusicVideoDetails`、`WriteMusicVideoToDb`。
  - `WriteMusicVideoToDb` 写入前按 `emby://play/<id>` 与 `.iso` 两个候选清理旧 `episode` 行及旧的非 ISO `musicvideo` 冲突行，避免迁移后同时出现在连续剧和音乐会。
  - `DeleteEpisodeRowById` 扩展为同时删除 `musicvideo` 行；`DeleteAnyEmbyRow` 同步覆盖。
  - `CleanupStale` 增加 `syncedMusicVideos` 参数与 `GetMusicVideosNav("videodb://musicvideos/titles/", ...)` 扫描，清理 Emby 的 stale/duplicate 音乐视频行；Purge 传空集合一并清空。
  - `ApplyLibraryChanges`（增量与 WebSocket 事件）：`Series` 循环识别音乐会类后删除旧 `tvshow` 行、记录状态但不计入 `shows`；`Episode` 循环音乐会类走 `WriteMusicVideoToDb`，仍以 `Episode` 类型写入同步状态以匹配 Emby manifest/增量清单；删除音乐会系列时按 `seriesId` 清理其音乐视频行。
  - `Sync`（全量）：预先构建 `concertSeries` 集合；系列循环对音乐会系列删除旧 `tvshow` 行并记录状态；分集循环对音乐会分集写 `musicvideo` 并加入 `syncedMusicVideos`；最后清理 stale 电视/音乐视频行。
- 皮肤 `skin.bluray`：
  - `files/1080p/MyMusicNav.xml`：左侧音乐分类在「流派」后新增 `$LOCALIZE[31621]`「音乐会」，动作 `ActivateWindow(Videos,videodb://musicvideos/titles/,return)`。
  - `files/language/resource.language.zh_cn/strings.po` 新增 `#31621` `msgstr "音乐会"`；`en_gb` 新增 `msgstr "Concerts"`。
  - `files/addon.xml`、`package.mk`：`2.0.0~rc158` → `2.0.0~rc159`；`addon.xml` news 增加 rc159 条目（裁剪最旧条目，总长 1438 字符 ≤1500）；`files/changelog.txt` 顶部补 rc159 说明。
- 门禁与发布说明：
  - `scripts/smoke-test-dune`：皮肤版本期望与负向夹具改 `2.0.0~rc159`；compile-check 断言改四个内置补丁（新增 kodi-106）；新增 30n R203 断言（补丁含 `EMBY_SYNC_STATE_VERSION = 2` / `IsConcertSeries` / `WriteMusicVideoToDb` / `GetMusicVideosNav`，皮肤含 `31621` / `videodb://musicvideos/titles/` / 中英字符串）。
  - `tools/emby-r146/compile_check_all.sh`：纳入 `kodi-106-r203-concert-musicvideo.patch` 并顺序零 fuzz 应用；`tools/emby-r146/README.md` 同步说明四补丁。
  - `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`：周期改 R192–R203，标题皮肤 rc159，新增 R203 条目、WB 文档 R203 与最新重编要求（Kodi 含 106 补丁、skin.bluray rc159）。

## 三、本机门禁结果（提交前实际复跑）

| 门禁 | 结果 |
|---|---|
| 干净基线 `xbmc-e0614d7a...` 按序 `patch -p1 --fuzz=0` 应用 101→106 | PASS：无 .rej/.orig，101→106 全部零 fuzz；补丁后 `EmbyLibrary.cpp` 与工作树 `cmp` 一致 |
| `bash scripts/ci-local.sh` | FAIL=0 SKIP=7：PASS lint、aipq-bench、skin-audit、smoke；emby-r146-tests/compile-check-all 等因当前环境缺构建目录/交叉工具链 SKIP |
| `EMBY_SRC_DIR=/tmp/kodi-r203 EMBY_RAPIDJSON_INCLUDE=/tmp/rapidjson-1.1.0/include bash tools/emby-r146/run_tests.sh` | PASS=99 FAIL=0（真实 EmbyClient.cpp + mock Emby，含 WebSocket LibraryChanged） |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1：Python 35 文件 py_compile/pyflakes/flake8/pylint/black/mypy；Shell；C；kdk 全过；aarch64 交叉 ASan 未装 SKIP |
| `DUNE_FM_TARBALL=/tmp/fm-upstream.tar.gz bash scripts/smoke-test-dune` | PASS=312 FAIL=0 SKIP=113（含 30n R203 断言） |
| `bash scripts/verify-kdk --strict` | PASS：errors=0 warnings=0 muted=0 |
| `python3 scripts/verify-skin-clean.py` | PASS（include 56、media 111、透明误用 0、版本一致） |
| `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过（xml 81 / info 129 / var 92 / include 545 / texture 467 / po 264 / localize 335［94 条已人工确认提示］/ version 1 / focus 201） |
| 改动 XML 解析 | `MyMusicNav.xml`、`addon.xml` XML 良构 |

## 四、文件清单

- `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-106-r203-concert-musicvideo.patch`（新增）
- `packages/mediacenter/kodi-theme-bluray/files/1080p/MyMusicNav.xml`
- `packages/mediacenter/kodi-theme-bluray/files/language/resource.language.en_gb/strings.po`
- `packages/mediacenter/kodi-theme-bluray/files/language/resource.language.zh_cn/strings.po`
- `packages/mediacenter/kodi-theme-bluray/files/addon.xml`
- `packages/mediacenter/kodi-theme-bluray/files/changelog.txt`
- `packages/mediacenter/kodi-theme-bluray/package.mk`
- `scripts/smoke-test-dune`
- `tools/emby-r146/compile_check_all.sh`、`tools/emby-r146/README.md`
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`
- 文档：`docs/fix/R203_concert_musicvideo.md`、`docs/wb-followup-R203.md`

## 五、仍需 WB / 真机闭环

1. WB 拉取最新 HEAD 后按序应用 Kodi 补丁 `101.50`→`102`→`103`→`104`→`105`→`106`，clean 重编 Kodi（kodi.bin）与 `skin.bluray` rc159，再重新打包/重编 beta72；插件 `plugin.video.filteredmovies 1.6.7` 可复用 R202 构建产物（若构建树未编过 R202 需一并 clean 重编）。
2. 本机无 CoreELEC 交叉工具链、无 Kodi 正式构建目录与真机，`compile_check_all.sh` 在本地为 SKIP；**`EmbyLibrary.cpp` 尚未经过真实交叉编译编译验证**，需 WB 构建机跑 `compile_check_all.sh` 通过后再发布。
3. 真机验证：首次开机因同步状态 v1→v2 自动全量同步一次，日志应出现 `stored N concert episodes as music videos` 与 `cleanup scanned ... music video rows`；主界面「连续剧」不再出现音乐会/演唱会，主界面「音乐」→「音乐会」可看到并播放音乐视频（有声/拖动/字幕正常）；若音乐会原本是 Movie 类型则仍在电影库，需要 Emby 侧将其归类为音乐会类型（或加入音乐类型）后才能被本规则识别。
4. 回归 R197 增量同步/WebSocket 事件、R202 FilteredMovies 演唱会筛选与电视剧 playcount。
