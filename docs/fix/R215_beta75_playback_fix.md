# R215 beta75 真机日志复查与播放链路修复报告

日期：2026-12-22  
范围：固件 R215（目标版本 `1.0.1R1beta76`，Kodi 补丁 110 + FilteredMovies 补丁 0008 + 自检脚本微调）  
输入：beta75 真机 `kodi.log`（21:54:51–22:00:34）、`kodi.old.log`、`dune-logs-v5.3-20261222_215513.tar.gz`、`dune-selftest-v5.3-20261222_215513.txt`（PASS=123 / WARN=0 / FAIL=0）  
关联：`docs/fix/R211_fastvfs_iso_stream.md`、`docs/fix/R214_playback_log_fix.md`、`docs/wb-followup-R215.md`

## 一、结论速览

| 项目 | beta75 真机证据 | 结论 |
|---|---|---|
| R214 无 EDID 字体兜底 / R212 旧日志降噪 | `HDMI EDID(disp_cap) 非空（14 行模式）`；`Loaded 12 TTF font file(s) for fontset 'Default' in 3 ms`；无 `ProbeResolutions failed`；GUI `1920x1080@60Hz`；自检 0 FAIL | 已修复，保持 |
| R211 ISO 双层缓存旁路（Emby 路径） | 21:58:16 `FastVFS: session reused` 后紧接 `CDVDInputStreamBluray::OpenStream - enable Bluray ISO cache`、`CBlurayIsoCache::Start`；22:00:26 `CBlurayIsoCache::LogStats - stop: 126793 reads, 128418 pageHits / 350 pageMisses, 2875 pfLoads (0 failed), 2634 evicts`，同时 FastVFS ISO direct-range 在读 | **失效（R215 修复）**：`IsFastVFS()` 只认顶层 `CFastCurlFile`，Emby 顶层是 `CEmbyFile` 包裹，旁路条件未命中，双层缓存回归 |
| MKV 同一影片两路 FastVFS 会话 / 11 次 worker reset | 21:55:33/36 同 URL（5211 代理）两次 `FastVFS: opened`（T:6994/T:7006）；第一路 `reads=138 bytes=34903879 resets=11`；第二路 `reads=4069 bytes=1065654087 resets=2`；21:56:33 `OutputPicture - timeout waiting for buffer` | **根因定位（R215 修复）**：第二次打开来自 `ActiveAreaDetector::ScanFileForActiveArea` 用 `CFile::Open("emby://play/14735")` 另开会话，按 5%~88% 远距采样导致 worker reset 与 `OutputPicture` 缓冲超时 |
| ISO 跳过黑边扫描日志重复两次 | 21:58:28 与 22:00:14 两次 `skipping ISO/UDF active-area scan: emby://play/15038.iso`（第二次由 L5 状态切换唤醒） | **R215 修复**：`unsupported-iso/unsupported-fastvfs` 设置 `m_permanentSkip`，L5 唤醒后不再重扫 |
| ISO `CAMLCodec::GetPicture decoder timeout` | 22:00:25 `decoder timeout - elf:[6866ms]`（播放 F1 4K ISO 约 2 分 10 秒后，期间 21:59:36 有 1 次 `FastVFS: worker reset target=1061158912`；FastVFS `errors=0 resets=1`）；beta75 已无 DV toggle/vsync stall/Configure 超时 | 解码器 6.9 秒未出帧；当前与双层缓存 churn（2875 次预取/2634 次淘汰）+ 音频切换（21:59:39 TrueHD→AC3）后读链路争用高度相关。R215 去掉 `CBlurayIsoCache` 后需真机复测；若仍出现，抓取播放后立即 `dmesg` 与开启 debug 的 `kodi.log` 再定位 |
| `Create - unsupported protocol(emby)` | 21:55:33 `emby://play/14735?mimetype=...`、21:58:08 `emby://play/15038.iso?...`、21:58:08/17 `emby://play/` | **日志噪声（R215 修复）**：`Application::PlayFile` 的 `CDirectoryFactory::Create(item)` 探测与 `CVideoPlayer` 外挂字幕目录扫描触发；emby 是仅文件 VFS，不应报 warning |
| `CreateLoader - unsupported protocol(chapter)` | 21:59:25 打开书签/章节面板时 `chapter://emby/play/15038.iso/1..6` 共 6 条警告 | **R215 修复**：Emby 流无本地可 seek 文件，章节缩略图路径本来不可用；保留章节列表，跳过 Emby 的 `chapter://` 缩略图生成（同时避免另开网络流） |
| `Control 100 in window 13001 ... focus` | 21:59:30 打开字幕选择器（`?mode=select_subtitle`）：加载 `Custom_1112_MediaSelect.xml` 后立即报错；窗口 defaultcontrol=100（字幕列表），但 onInit 前 `MFG.SelectorTab`/显隐条件尚未完成聚焦 | **R215 修复**：FilteredMovies 补丁 0008 将 defaultcontrol 改为始终可见的 Tab 按钮 10，onInit 仍按 initial_tab 聚焦字幕/音轨列表 |
| 自检判据偏差 | 自检 21:55:13 运行早于首次播放与 21:59:53 增量同步完成，且只匹配 `EmbyLibrary: sync complete for`，漏掉 `incremental sync no changes` / `incremental sync complete for` | **R215 修正自检**：识别增量同步/无变化记录；FastVFS 旁路判据增加 `skip Bluray ISO cache` / `ISO direct-range mode active` |
| 旧插件残留 warning | `plugin.video.filteredmovies` 1.6.7（/usr/share/kodi/addons）与旧 1.6.3（/storage/.kodi/addons）并存，系统版生效、旧版忽略 | 非固件缺陷；升级后建议删除 `/storage/.kodi/addons/plugin.video.filteredmovies` 旧目录。DBus UPower / JSONRPC SettingList 属 CoreELEC 无害噪声 |

## 二、根因分析

### 2.1 Emby ISO 双层缓存回归（补丁 109 漏判包裹层）

R211 补丁 109 在 `CDVDInputStreamBluray::OpenStream` 中通过 `m_pstream->IsFastVFS()` 判断是否跳过 `CBlurayIsoCache`，而 beta75 的实现只做：

```cpp
return m_pFile && dynamic_cast<CFastCurlFile*>(m_pFile->GetImplementation()) != nullptr;
```

Emby 播放路径（`emby://play/15038.iso`）的顶层 `IFile` 是补丁 102 的 `CEmbyFile`，它内部再用 `CFile m_file.Open(streamUrl)` 打开 5211 代理的 HTTP URL，`CFastCurlFile` 在第二层。顶层 `dynamic_cast<CFastCurlFile*>` 必失败 → `IsFastVFS()==false` → `OpenStream` 落入 `sourceLength > 0` 分支启动 `CBlurayIsoCache`。日志中 `FastVFS: session reused`（第一条 CEmbyFile 会话被复用）与 `enable Bluray ISO cache` 并存正是该路径。

### 2.2 MKV 两路 FastVFS 会话与 worker reset

第二路 `FastVFS: opened` 的时间点（21:55:36.287 T:7006）紧跟 `Constructing CRendererAML`（21:55:36.286），对应 `CRenderManager::Configure` 启动的 `CActiveAreaDetector`。`ScanFileForActiveArea()` 只跳过 `plugin://`、`pvr://` 和 `.iso/.img/udf://`，对 MKV 的 `emby://play/14735` 直接 `CFile::Open(path, READ_NO_CACHE)`；`CEmbyFile` 再次解析并打开同一条 HTTP，于是产生第二条 FastVFS 100MB Ring/LRU 会话。黑边检测按 5%~88% 采样远距 seek，触发第一路 11 次 `worker reset`（目标位置覆盖 2.65GB~53.4GB 全片），抢占带宽后出现 `OutputPicture timeout waiting for buffer`。这不是 Emby 代理重复，也不需要用户改 5211 配置。

## 三、R215 修改内容

### 3.1 Kodi 补丁 110：`kodi-110-r215-emby-fastvfs-playback.patch`

1. `xbmc/filesystem/Emby/EmbyFile.h/.cpp`
   - 新增 `CEmbyFile::IsFastVFS() const`：仅 `Mode::PLAYBACK` 且内部 `CFile::GetImplementation()` 为 `CFastCurlFile` 时返回 true；IMAGE 模式不参与。
2. `xbmc/cores/VideoPlayer/DVDInputStreams/DVDInputStreamFile.cpp`
   - `CDVDInputStreamFile::IsFastVFS()` 穿透 `CEmbyFile` 一层：顶层 `CFastCurlFile` 或 `CEmbyFile::IsFastVFS()` 均视为 FastVFS。
   - 结果：Emby ISO 进入补丁 109 的 `skip Bluray ISO cache: FastVFS already buffers source` 分支，不再创建 `CBlurayIsoCache`；本地/SMB/非 FastVFS 源仍保持原缓存。
3. `xbmc/cores/VideoPlayer/VideoRenderers/ActiveAreaDetector.h/.cpp`
   - `ScanFileForActiveArea()` 在 `plugin://`/`pvr://` 之后、ISO 分支之前，跳过 `emby://` 与 `CFastCurlFile::IsEligible(CURL(filePath))` 的 HTTP(S) 源，原因记为 `unsupported-fastvfs`，日志 `skipping Emby/FastVFS active-area scan`（脱敏 URL）。
   - `RunOneScan()` 对 `unsupported-iso` 与 `unsupported-fastvfs` 均设置 `m_permanentSkip`，`Start()` 重置；`RunOneScan()`/`ThreadProc()` 检测后直接退出，避免 L5 切换重复唤醒重扫。
4. `xbmc/filesystem/DirectoryFactory.cpp`
   - `CDirectoryFactory::Create(CURL)` 对 `emby://` 在构造目录前返回 `nullptr`，不再打印 `Create - unsupported protocol(emby)`；`emby://` 本就是 CEmbyFile 文件 VFS，无目录实现。
5. `xbmc/cores/VideoPlayer/VideoPlayer.cpp`
   - `OpenInputStream()` 外挂字幕扫描条件增加 `!isEmbyVfs`，跳过 `emby://` 的 `ScanForExternalSubtitles`，消除 `emby://play/` 目录探测警告（Emby 字幕仍由内嵌字幕/外置条目走原有加载链路）。
6. `xbmc/video/dialogs/GUIDialogVideoBookmarks.cpp`
   - 章节缩略图仅在非 `emby://` 路径生成 `chapter://...` art，保留章节列表与跳转；消除 6 条 `CreateLoader - unsupported protocol(chapter)` 并避免播放中另开网络流提取缩略图。

### 3.2 FilteredMovies 补丁 0008：`0008-filteredmovies-r215-selector-default-focus.patch`

`Custom_1112_MediaSelect.xml`：
```xml
-    <defaultcontrol>100</defaultcontrol>
+    <defaultcontrol>10</defaultcontrol>
```
control 10 为字幕 Tab 按钮，始终可见可聚焦；`onInit()` 末尾仍按 `initial_tab` 调用 `setFocus(subtitle_list/audio_list)`，不改变现有字幕/音轨交互。

### 3.3 自检与门禁

- `dune-selftest.sh`：Emby 同步日志识别 `incremental sync complete` / `incremental sync no changes`；FastVFS 双重缓存旁路识别 `skip Bluray ISO cache` / `ISO direct-range mode active`；版本保持 v5.3（与 R214 一致，无新 FAIL/WARN 项）。
- `tools/emby-r146/compile_check_all.sh`：补丁列表由 7 个增至 8 个，按 `101.50→102→105→106→107→108→109→110` 顺序零 fuzz 应用并纳入 `compile_check.py --patch`。
- `scripts/smoke-test-dune`：新增 R215 断言（补丁 110 关键字与顺序、0008 XML 改动、自检判据、beta76 发布说明/交接文档）；beta75 tag 断言更新为 beta76。
- `options`：`DUNE_RELEASE_TAG` 升至 `1.0.1R1beta76`；新增 `release-notes-1.0.1R1beta76`。

## 四、本机验证

- 补丁 110 对 `baseline 108+dovi+109` 源码树 `patch -p1 --fuzz=0 --batch` 8 个文件全部零 fuzz 应用成功。
- 补丁 0008 对 `Custom_1112_MediaSelect.xml` 零 fuzz 应用成功，defaultcontrol 变为 10。
- `sh -n`/`bash -n`、`smoke-test-dune`、`lint.sh -v`、`verify-kdk --strict`、相关 Python 单测结果见交付回复与 `docs/wb-followup-R215.md`。
- 未在本机交叉编译完整 Kodi 镜像（无完整构建树）；`kodi.bin` 与 FilteredMovies 由 WB 构建机按新补丁序列增量/clean 构建并出回执。

## 五、仍需真机确认（升级 beta76 后）

1. 启动仍应为 `HDMI EDID 14 行`、`Loaded 12 TTF`、无 `ProbeResolutions failed`。
2. 播放 Emby ISO（含 4K UHD ISO）：应出现 `skip Bluray ISO cache: FastVFS already buffers source` 与 `ISO direct-range mode active`，**不得**再出现 `enable Bluray ISO cache` / `CBlurayIsoCache::Start` / `CBlurayIsoCache::LogStats`。
3. 播放 Emby MKV：同一次播放只应有**一条** `FastVFS: opened`；不应出现第二条（黑边扫描）会话与 `skipping...` 之外的 worker reset；观察 `OutputPicture timeout` 是否消失。
4. 播放日志不应再出现 `Create - unsupported protocol(emby)`、`CreateLoader - unsupported protocol(chapter)`、`Control 100 in window 13001 ... focus`；`skipping ISO/UDF active-area scan` 每次播放最多 1 条。
5. 重点复测上次出现的 `CAMLCodec::GetPicture decoder timeout`（本次 6866ms，伴随一次音频切换/worker reset）：去掉双层缓存后若仍出现，请同时抓取播放结束后的 `dmesg`、开启 debug 日志的 `kodi.log`、以及当时是否切换音轨/字幕/章节，便于继续定位解码器/显示链路。
6. 可顺手删除旧插件目录 `/storage/.kodi/addons/plugin.video.filteredmovies`（1.6.3），消除版本并存 warning。
