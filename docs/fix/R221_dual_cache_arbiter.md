# R221 蓝光 ISO 双层缓存系统化定位与彻底收口报告

日期：2026-12-23  
范围：Kodi VFS 缓存链路（补丁 101.50 / 109 / 110 / 112）、`File.cpp`、`DVDInputStreamBluray.cpp`、`EmbyFile`  
目标版本：`1.0.1R1beta81`  
关联：`docs/fix/R211_fastvfs_iso_stream.md`、`docs/fix/R215_beta75_playback_fix.md`、`docs/fix/R220_extra_audit_and_fix.md`、`docs/wb-followup-R215.md`

## 一、结论速览

| 问题 | 结论 |
|---|---|
| 双缓存是否彻底修复？ | **运行时路径已由 R211/R215 关闭，但判据层面未彻底**；本轮 R221 把判据收敛为单一权威来源，从结构上杜绝复发 |
| 源码 VFS 是否有第二个相同功能？ | **有**：`CBlurayIsoCache`（ISO 页缓存）与 `CFileCache`/`CDoubleCache`（通用文件缓存）都与内置 FastVFS 的 RingBuffer+LRU 功能重叠；二者不是被删除，而是被判定旁路，靠判据一致性维持单层 |
| 冲突怎么出现？ | 判据分散在 3 处且逐层硬编码，任一层漏判就叠加第二套缓存；beta75 已实测复现（`CBlurayIsoCache` 2875 次预取/2634 次淘汰与 FastVFS direct-range 同时读） |
| 采取的措施 | 移除判据分裂、优化为递归穿透单一判据 + 创建前二次复核（见 §四）；**不删除** `CBlurayIsoCache`/`CFileCache` 类，以保留本地/SMB 非 FastVFS 源与 Kodi 上游调用方 |

## 二、系统化定位（证据链）

### 2.1 现象与影响

beta75 真机 22:00:25 播放 F1 4K ISO 约 2 分 10 秒出现 `CAMLCodec::GetPicture decoder timeout - elf:[6866ms]`；同期日志有 `CBlurayIsoCache::LogStats - stop: 126793 reads, 128418 pageHits / 350 pageMisses, 2875 pfLoads, 2634 evicts`，且 FastVFS `ISO direct-range mode active` 在读。表现为两套 ISO 缓存同时工作，重复内存拷贝与预读争抢单流 RingBuffer。

### 2.2 全树缓存实现盘点（已确认事实）

| 缓存实现 | 位置 | 构造点 | 功能 | 与 FastVFS 关系 |
|---|---|---|---|---|
| `CCurlBuffer`（内置 FastVFS） | `xbmc/filesystem/StreamFast/CurlBuffer.cpp` | `FastCurlFile.cpp` | 100MB RingBuffer + 100MB 2MB 块 LRU(`g_lru_cache`) + `DeferredSessions` 延迟关闭会话 | 主加速层，HTTP/HTTPS/DAV 视频唯一应生效的缓存 |
| `CBlurayIsoCache` | `xbmc/cores/VideoPlayer/DVDInputStreams/BlurayIsoCache.cpp` | `DVDInputStreamBluray.cpp:3039`（唯一） | 256KB 页 / 64MB / 前向预读 + 独立 worker | **第二个相同功能**（ISO 页级缓存）；R211/R215 判定旁路 |
| `CFileCache` / `CDoubleCache` / `CSimpleFileCache` / `CCircularCache` | `xbmc/filesystem/FileCache.cpp`、`CacheStrategy.h` | `File.cpp:331`（唯一） | 通用文件缓冲，`CDoubleCache` 为前后双 circular buffer | **第二个相同功能**（通用文件缓冲）；R151 判定旁路 |
| `CDirectoryCache` | `xbmc/filesystem/DirectoryCache.h` | 目录层 | 目录列表缓存 | 非视频流缓存，不冲突 |
| `vfs.stream.fast` 插件 | 用户自装，固件不含 | — | 第三方 FastVFS 引擎 | `FileFactory.cpp:94` 内置判定在插件遍历之前，内置优先；selftest 提示可卸载 |

结论：**源码 VFS 中确实存在与 FastVFS 功能重叠的第二套 ISO 缓存（`CBlurayIsoCache`）和第二套通用缓存（`CFileCache`/`CDoubleCache`）**。它们不能物理删除——`CBlurayIsoCache` 服务于本地 USB/SMB 非 FastVFS ISO（真机矩阵第 22 条），`CFileCache` 服务于 SMB/NFS/CDDA/Shoutcast/VFS 插件 API。正确做法是让判据在 FastVFS 路径上绝对可靠地旁路它们。

### 2.3 根因：判据分裂（最可能原因及证据）

旁路是否生效由三处**独立、口径不一致**的判据决定：

1. `File.cpp:288`：`const bool fastVfsEligible = CFastCurlFile::IsEligible(url);` —— 静态 URL 判定，且对 `emby://` 返回 false（协议不是 http）。
2. `CDVDInputStreamFile::IsFastVFS()`（补丁 109）：`dynamic_cast<CFastCurlFile*>(m_pFile->GetImplementation())` —— 只认顶层一个类型。beta75 Emby 顶层是 `CEmbyFile`，判据漏判 → `CBlurayIsoCache` 复活（已由 beta75 日志证实）。
3. `CEmbyFile::IsFastVFS()`（补丁 110）：硬编码再穿透一层 `m_file.GetImplementation()`。

三处判据逐个补丁打洞，属于**逐层硬编码**。只要新增任何包装层（如 `CFileCache` 包住 `CEmbyFile`、或未来新 VFS），`IsFastVFS()` 即刻漏判，双缓存回归。这就是"是否彻底修复"的否定答案：运行时已修，结构未收口。

### 2.4 排除项（尚未确认假设的核对）

- `File.cpp` 的 `fastVfsEligible` 对 `emby://` 返回 false：默认 `buffermode=4` 下 `IsNetworkFilesystem`/`IsInternetStream("emby://")` 均为 false，故 `useKodiCache` 保持 false，不会创建 `CFileCache`。但**若调用方带 `READ_CACHED`**，就会给 `emby://` 套上 `CFileCache`（含 `CDoubleCache`），形成 `CFileCache -> CEmbyFile -> CFastCurlFile` 三层缓存。这是潜在冲突窗口，本轮一并消除。
- `CurlBuffer.cpp` 内部的 RingBuffer 与 `g_lru_cache`、`DeferredSessions` 是同一引擎内顺序预读/随机块/会话复用的分级设计，功能不同，不是冲突双缓存。

## 三、修复方案（移除判据分裂 + 优化为单一权威判据）

新增 `kodi-112-r221-single-fastvfs-arbiter.patch`，5 个文件：

| 文件 | 改动 |
|---|---|
| `xbmc/filesystem/Emby/EmbyFile.h/.cpp` | 新增 `IFile* GetInnerFile() const`（仅 PLAYBACK 模式返回内部 `m_file.GetImplementation()`）；`IsFastVFS()` 复用该入口 |
| `xbmc/cores/VideoPlayer/DVDInputStreams/DVDInputStreamFile.cpp` | `IsFastVFS()` 改为递归穿透 `CFileCache::GetFileImp()` / `CEmbyFile::GetInnerFile()`，深度上限 8 防环；任一底层 IFile 为 `CFastCurlFile` 即 true |
| `xbmc/filesystem/File.cpp` | `fastVfsEligible` 增加 `|| url.IsProtocol("emby")`，与 `IsFastVFS` 单一口径，消除 `emby://` 误套 `CFileCache` 窗口 |
| `xbmc/cores/VideoPlayer/DVDInputStreams/DVDInputStreamBluray.cpp` | 创建 `CBlurayIsoCache` 的条件加 `&& !m_pstream->IsFastVFS()` 作为第二道保险 |

**为什么是"移除和优化"而非删除类**：移除的是三处分裂判据（逐层硬编码），优化为单一递归权威判据；保留 `CBlurayIsoCache`/`CFileCache` 两个类本身，确保非 FastVFS 源与 Kodi 上游调用方零回归。

## 四、验证结果

- 补丁 112 对权威基线（9 补丁之上）零 fuzz 应用，10 补丁序列 `REJ=0`。
- `compile_check_all.sh` 十补丁 34/34 真实交叉 flags 编译检查通过（`File.cpp`、`DVDInputStreamFile.cpp`、`DVDInputStreamBluray.cpp`、`EmbyFile.cpp` 全部 OK）。
- 全家桶两遍复测与门禁/冒烟结果见 `docs/fix/BETA81_WB_BUILD_RECEIPT.md` 与 `cache/incremental-beta81-*`。
- **未覆盖范围**：本机无真机，beta81 上 `CAMLCodec::GetPicture decoder timeout` 是否彻底消失仍需上机确认；若仍复现，需附播放后立即采集的 `dmesg`、debug 级 `kodi.log`、操作时序，转而定位解码/显示链路而非 VFS 缓存。

## 五、移交豆包（真机验收清单）

1. 播放 Emby ISO（含 4K UHD）：日志出现 `skip Bluray ISO cache: FastVFS already buffers source` 与 `ISO direct-range mode active`，**不得**出现 `enable Bluray ISO cache` / `CBlurayIsoCache::Start` / `CBlurayIsoCache::LogStats`；重点确认 `CAMLCodec::GetPicture decoder timeout` 是否消失。
2. 播放 Emby MKV：同一次播放仅一条 `FastVFS: opened`，无第二条黑边扫描会话与批量 worker reset，无 `OutputPicture timeout`。
3. 本地 USB/SMB ISO 抽测：非 FastVFS 源仍正常播放（保留 `CBlurayIsoCache`），确认无回归。
4. 回归 beta76–beta80 交接单（R215–R219）全部真机项，异常按对应 `docs/wb-followup-R*.md` 回退。
