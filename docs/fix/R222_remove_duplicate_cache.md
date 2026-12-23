# R222 移除重复缓存、保留单层缓存

目标版本：`1.0.1R1beta82`（Kodi 补丁 113）  
基线：`e0614d7a6713369bbcfe42152223f1cdaec3dbf1` + 补丁 101.50/102/105/106/107/108/109/110/111/112 + 本补丁 113

## 一、问题与结论

beta81（补丁 112）只把 `CBlurayIsoCache` 的创建收敛为运行时判据旁路，`CBlurayIsoCache` 类、ISO 专用页缓存、`blurayisocache` 配置以及多层 `IsFastVFS()` 判据仍然留在源码与 `kodi.bin` 里。用户反馈“缓存重复”后，本轮不再保留两套实现，直接物理删除重复缓存：

| 缓存实现 | R222 处理 | 最终职责 |
|---|---|---|
| FastVFS `CFastCurlFile` + `CCurlBuffer`（100MB RingBuffer + 100MB 2MB 块级 LRU） | **保留，唯一网络/Emby 缓存** | HTTP/HTTPS/DAV 视频与 Emby 解析出的视频流 |
| `CBlurayIsoCache`（`BlurayIsoCache.cpp/.h`） | **物理删除** | 不再存在；ISO 不再经过第二套页缓存/预读 worker |
| `CFileCache`（Kodi 上游通用文件缓存） | **保留给非 FastVFS 源** | SMB/NFS/CDDA/Shoutcast/VFS 插件等 Kodi 上游调用方；FastVFS/`emby://` 路径在 `File.cpp` 直接禁止外包 `CFileCache` |
| `CDoubleCache` | 保留上游实现 | 仅用于 `READ_MULTI_STREAM` 双缓冲，不是第二套独立缓存 |
| `CDirectoryCache` | 保留 | 目录元数据缓存，与媒体流无关 |

因此，Emby/HTTP 播放路径最终只有 FastVFS 一层缓存；`CBlurayIsoCache` 及 `blurayisocache` 配置已从源码和构建中彻底移除。

## 二、改动明细（补丁 113）

补丁文件：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-113-r222-remove-duplicate-cache.patch`

1. **删除文件**
   - `xbmc/cores/VideoPlayer/DVDInputStreams/BlurayIsoCache.cpp`
   - `xbmc/cores/VideoPlayer/DVDInputStreams/BlurayIsoCache.h`
   - `xbmc/cores/VideoPlayer/DVDInputStreams/CMakeLists.txt` 移除两项构建条目。

2. **`DVDInputStreamBluray.cpp/.h`**
   - 删除 `m_isoCache`、`m_isoCacheMutex`、`m_isoCacheFallbacks`、`ReadRaw()` 及全部 `ResetAccessPattern()` 调用。
   - `ReadBlocks()` 直接调用 `ReadBlocksDirect()`；`OpenStream()` 只打开 `CDVDInputStreamFile`，不再创建任何 ISO 页缓存。
   - 日志固定为 `CDVDInputStreamBluray::OpenStream - ISO direct stream mode without separate ISO cache (... bytes)`。
   - 删除不再使用的 `settings/AdvancedSettings.h` 引用。

3. **`AdvancedSettings.cpp/.h`**
   - 删除 `blurayisocache` 的 XML 解析（`pagesize` / `maxbytes` / `forwardprefetchpages`）。
   - 删除 `m_blurayIsoCachePageSize`、`m_blurayIsoCacheMaxBytes`、`m_blurayIsoCacheForwardPrefetchPages` 三个字段及默认值。
   - 用户旧 `advancedsettings.xml` 中残留的 `<blurayisocache>` 段会被忽略，不影响启动。

4. **清理 R211/R215/R221 遗留判据死代码**
   - 删除 `CDVDInputStreamFile::IsFastVFS()` 及头文件声明。
   - 删除 `CEmbyFile::IsFastVFS()`、`CEmbyFile::GetInnerFile()` 及 `FastCurlFile.h` 引用。
   - 删除 `DVDInputStreamFile.cpp` 中 `FileCache.h`/`FastCurlFile.h`/`EmbyFile.h` 引用。
   - 历史补丁 109/110/112 文件保留用于追溯；补丁 113 在补丁 112 之后应用，最终源码中这些函数与 ISO 缓存类均不存在。

5. **`File.cpp` 单层缓存约束**
   - 保留并更新注释：`CFastCurlFile::IsEligible(url) || url.IsProtocol("emby")` 命中时不再外包 `CFileCache`。
   - `CBlurayIsoCache` 已物理移除，`emby://` 不再可能形成 `CFileCache -> CEmbyFile -> CFastCurlFile` 的第二层缓存。
   - 不修改 `filecache.buffermode`；SMB/NFS 等非 FastVFS 源继续使用 Kodi 原生缓存。

## 三、验证

- 干净基线按 `101.50 → 102 → 105 → 106 → 107 → 108 → 109 → 110 → 111 → 112 → 113` 顺序 `patch -p1 --fuzz=0 --batch` 应用通过，无 `.rej/.orig`。
- 最终源码树中 `BlurayIsoCache.cpp/.h` 已删除，`CMakeLists.txt`、`AdvancedSettings`、`DVDInputStreamBluray`、`DVDInputStreamFile`、`EmbyFile` 无 `CBlurayIsoCache`/`blurayisocache`/`IsFastVFS`/`GetInnerFile`/`ReadRaw` 残留（`CurlBuffer.cpp` 中两处历史缺陷注释除外）。
- 本机 `g++ -fsyntax-only`：`EmbyFile.cpp`、`File.cpp`、`DVDInputStreamFile.cpp` 通过（复用 `r183-work` 的交叉检查头文件路径）；`DVDInputStreamBluray.cpp` / `AdvancedSettings.cpp` 依赖 libbluray/libavutil 头文件，由 WB 构建机真实交叉编译闭环。
- `tools/emby-r146/compile_check_all.sh` 已纳入补丁 113 与第十一个补丁参数；开发机缺权威基线 tar/`compile_commands.json` 时按预期 SKIP，WB 构建机需给出真实 34/34 编译结果。
- 本地门禁：`smoke-test-dune` PASS=327 FAIL=0 SKIP=113；`lint.sh -v` FAIL=0 SKIP=1；`verify-kdk --strict` errors=0 warnings=0；`ci-local.sh` FAIL=0 SKIP=7（缺交叉工具链/依赖项按预期 SKIP）。
- `dune-selftest.sh` 单层缓存日志识别改为 `ISO direct stream mode without separate ISO cache`，不再识别已删除的 `skip Bluray ISO cache`。
- 真机验收（待 WB 构建 beta82 后）：播放 Emby 4K ISO/MKV，日志应出现 `ISO direct stream mode without separate ISO cache` 与 `ISO direct-range mode active`，不得出现 `CBlurayIsoCache` / `enable Bluray ISO cache` / `CFileCache::Open`（针对 FastVFS 路径）；本地 USB/SMB ISO 抽测可正常播放。