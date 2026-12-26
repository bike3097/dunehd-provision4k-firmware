# R255 详情页「继续播放」修正与 DuneRemote v1.5.0 历史播放

版本：固件 `1.0.1R1beta102`，皮肤 `2.0.0~rc175`，DuneRemote `v1.5.0 (versionCode 29)`。本轮为源码修复，镜像由 WB 构建，真机验收见 `docs/wb-followup-R255.md`。

## 一、详情页「继续播放」条件修正

### 根因

Kodi 21.3 `GUIDialogVideoInfo`（窗口 12003）中，`CONTROL_BTN_RESUME = 9` 的点击行为是原生 `Play(true)`，进入 `CVideoPlayActionProcessor::ACTION_RESUME`，读取视频库书签（`GetResumePoint()`）后从断点续播。`CGUIDialogVideoInfo::Update()` 只对 id=9 做 `CONTROL_ENABLE` / `CONTROL_DISABLE`，**从不会用 `SetVisible` 隐藏按钮**；按钮是否出现完全由皮肤 XML 的 `<visible>` 条件决定。

旧皮肤 `DialogVideoInfo.xml` 使用：

```xml
<visible>Integer.IsGreater(ListItem.PercentPlayed,0)</visible>
```

`PercentPlayed` 是取整后的百分比：书签进度小于 0.5% 时会被取整为 0，按钮被误隐藏；而 Kodi 仍把该条目视为可续播（`IsPartWay()` 为真）。另外，未播放条目依赖此项隐藏，但条件语义与 C++ 的启用条件并不完全一致。

### 修复

`packages/mediacenter/kodi-theme-bluray/files/1080p/DialogVideoInfo.xml`：

```xml
<control type="button" id="9">
  ...
  <visible>ListItem.IsResumable</visible>
</control>
```

- `ListItem.IsResumable` 底层调用 `CFileItem::IsResumable()`；对非目录项等价于 `GetResumePoint().IsPartWay()`，与 Kodi 21.3 `CGUIDialogVideoInfo::Update()` 的启用/禁用判定同源。
- 未播放（无书签）：隐藏「继续播放」，只显示「播放」。
- 播放中断留下书签（含 0.5% 以下极小进度）：显示「继续播放」，点击从 Kodi 书签续播。
- 已看完（Kodi 播放到阈值自动清除书签，或手动清除书签）：隐藏「继续播放」。已看完但仍保留书签的极少数场景由 Kodi 自身判断，皮肤不另造阈值。
- 「播放」（id=8）保持原生 `Play()` 从头播放，`defaultcontrol=8`；未添加任何 onclick，选集（id=60）、收藏（id=61）、返回（id=62）、预告/导演（id=11/13）与 `Includes.xml` 的 R231 海报进度条件均未改。
- 电影与剧集分集共用 `DialogVideoInfo.xml`，规则一致；剧集详情的「选集」仍进入季/集列表。

关键源码核对：`GUIDialogVideoInfo.cpp`（Omega / 21.3 分支）：`CONTROL_BTN_RESUME=9` 对应 `Play(true)`；`Update()` 仅 enable/disable id=9；`CVideoPlayActionProcessor::OnResumeSelected()` 设置 `STARTOFFSET_RESUME`；`CFileItem::IsResumable()` 对非目录项走 `GetResumePoint().IsPartWay()`。

## 二、DuneRemote v1.5.0 历史播放

DuneRemote 侧在 `duneremote-app` 分支完成并已构建发布包：

- 媒体页第 4 个页签「历史播放」，支持「全部 / 电影 / 剧集 / 其他」筛选、手动同步、海报、类型角标、Emby 来源角标、进度条、续播时间、空态/离线提示。
- 数据模型 `PlaybackHistoryEntry`：最多 300 条，按 `lastPlayedAtMs` 倒序；key 规则 `kodi:movie:<id>`、`kodi:episode:<id>`、`emby:<type>:<id>`、`kodi:file:<path>`、`kodi:title:<title>|<subtitle>`。
- 持久化 `SharedPreferences(playback_history_v1)` JSON 编解码；损坏/重复条目清洗，同 key 取最新；不保存密码、Emby token、Basic Auth 或带鉴权 URL。
- 进入历史：播放开始立即入库（影视库/Emby 详情页点击回调），同时跟踪 Kodi `Player.GetItem` 快照（含电视端或其他遥控器起播）；每 5 秒节流落盘，停止/退出/切后台/断开/关机前落盘；进度 ≥95% 清除续播点但保留历史。
- 同步回补：`VideoLibrary.GetMovies/GetEpisodes` 的 `lastplayed` 解析后与本地历史合并，保留本地较新的断点。
- 续播：Kodi 库条目 `Player.Open(resume=true)`；Emby 条目重新 `resolveStreamUrl` 后 `Player.Open` + `Player.Seek`（800ms 重试一次）；直链条目 `Player.Open` + `Player.Seek`；剧集（Series）先解析到目标分集再记录。
- 验证：单元测试 102/102 PASS（`HistoryFeatureTest` 11 项、`KodiJsonRpcClientMockWebServerTest` 新增 2 项，连续两轮），Detekt 0 issue，Android Lint `No issues found`，Release R8 混淆 + v2 签名通过，`aapt2 dump badging` 确认 `versionCode=29 versionName=1.5.0`。
- APK：`apk/DuneRemote-v1.5.0.apk`，2,401,996 字节，SHA-256 `6029cfcfd91e0fe6708a97c5894a0e9583de6dc6ecb759ff58559a52a0cbab1e`，证书 SHA-256 `e74864fbf5df744852fdf2b0c6f697388d0fca27bc582a944dd8e9b8b2644a19`（与 v1.4.3 一致，可覆盖安装）。

## 三、版本、文件与影响范围

- 固件唯一版本源 `projects/Amlogic-ce/devices/Amlogic-ng/options`：`DUNE_RELEASE_TAG="1.0.1R1beta102"`，新增 `release-notes-1.0.1R1beta102`。
- 皮肤：`packages/mediacenter/kodi-theme-bluray/package.mk` 与 `files/addon.xml` 升至 `2.0.0~rc175`，`files/changelog.txt` 增补 rc175，`addon.xml` `<news>` 置顶 rc175 并裁剪最旧条目维持 ≤1500 字符。
- 修改文件：
  - `packages/mediacenter/kodi-theme-bluray/files/1080p/DialogVideoInfo.xml`（id=9 visible 条件与注释）
  - `packages/mediacenter/kodi-theme-bluray/package.mk`、`files/addon.xml`、`files/changelog.txt`
  - `projects/Amlogic-ce/devices/Amlogic-ng/options`、`release-notes-1.0.1R1beta102`
  - `scripts/smoke-test-dune`（版本断言 + R255 门禁块）
  - `README.md`、`docs/fix/R255_resume_history.md`、`docs/wb-followup-R255.md`、`docs/fix/R255_checks_push_log.md`
- Kodi 内置补丁仍 30 个；设备内核补丁仍 9 个；`script.dune-control 1.0.17`、`dune-features 1.0.12`、`dune-selftest v6.4` 不变。
- DuneRemote 源码/APK/文档在 `duneremote-app` 分支：`DuneRemote/` 下新增 `PlaybackHistoryModels.kt`、`PlaybackHistoryCodec.kt`、`KodiHistoryParser.kt`、`HistoryController.kt`、`HistoryPage.kt`、`HistoryFeatureTest.kt`、`docs/v1.5.0-历史播放与续播说明.md` 等，APK 位于分支 `apk/DuneRemote-v1.5.0.apk`，tag `DuneRemote-v1.5.0`。

## 四、验证与验收

- 本地静态与门禁：`python3 -B scripts/verify-skin-clean.py`、`ant -f packages/mediacenter/kodi-theme-bluray/verify/build.xml validate audit kdk`、`bash scripts/lint.sh`、`bash scripts/smoke-test-dune`（两轮结果与提交见 `docs/fix/R255_checks_push_log.md`）。
- DuneRemote：`./gradlew :app:testDebugUnitTest :app:detekt :app:lintDebug --offline` 两轮通过（102 tests / 0 failures / 0 errors，Detekt 0，Lint 0 issues）；`./gradlew :app:assembleRelease --offline` 成功并签名校验通过。
- 真机验收：按 `docs/wb-followup-R255.md` 的检查项执行（未播放隐藏、低进度显示、播放中断续播、看完隐藏、DuneRemote 历史分类与点击续播）。
- 回滚：还原 `DialogVideoInfo.xml` 的 `<visible>` 与皮肤/固件版本相关文件即可；无数据迁移、无内核/播放器 C++ 改动。
