# R184 Emby 新旧链接缓存清理

## 本轮目标

解决 Emby 服务端新旧播放链接切换后，旧 URL 或旧 `emby://` 视频库记录被缓存、重扫后出现重复条目、旧条目播放失效的问题。本轮同时补充缓存清理日志，便于真机验收定位。

## 实现内容

### 1. Emby 播放地址缓存清理

文件：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`

- `CEmbyService::ClearPlaybackCache(const std::string& reason)`：清空 `m_playbackCache` 时返回清理条数并记录 INFO 日志：
  `EmbyService: playback cache cleared ({} entries, reason={})`。
- 在以下时机清空播放地址缓存：
  - 登录成功：`reason=login`
  - 退出登录：`reason=logout`
  - 媒体库同步开始：`reason=sync-start`
  - 同步完成，刷新视频库前：`reason=sync-complete`
  - 同步失败：`reason=sync-failed`
  - 同步取消：`reason=sync-cancelled`
- 新增 `CEmbyService::InvalidatePlaybackCache(const std::string& itemId)`：
  单条删除缓存并记录 `EmbyService: playback cache invalidated for {}`。
- `CEmbyFile::Open()` 首次打开解析出的流地址失败时：
  1. 失效当前条目的播放缓存；
  2. 若确实存在缓存，关闭旧流，重新解析一次 PlaybackInfo；
  3. 重试成功记录 `CEmbyFile: reopened Emby item {} after playback cache invalidation`；
  4. 重试仍失败或本来没有缓存时，记录真实打开错误，不吞错。

### 2. Kodi 视频库孤儿 Emby 文件/路径回收

文件：`kodi-102-native-emby.patch` 中 `xbmc/video/VideoDatabase.h/.cpp`、`xbmc/filesystem/Emby/EmbyLibrary.cpp`

- 新增 `CVideoDatabase::PurgeOrphanedEmbyPaths(int& removedFiles, int& removedPaths)`：
  - 扫描 `path.strPath LIKE 'emby://%'` 的 `files` 行；
  - 通过 `LEFT JOIN movie/episode/musicvideo` 找出无归属的孤儿文件行；
  - 在事务中按 `idFile` 删除，由 `files` 删除触发器同步清理 streamdetails/bookmark/art/videoversion 等关联表；
  - 对涉及的 path 调用 `InvalidatePathHash()`，避免旧 `emby://` 路径哈希缓存残留；
  - 自底向上循环清理无 `files`、无 `tvshowlinkpath`、无子 path 引用的空 `emby://` path 行（最多 8 轮，避免父路径残留）；
  - 删除后同样失效 path 哈希。
- `CEmbyLibrary::Sync()`：在 `CleanupStale()` 媒体行清理之后、`db.Close()` 之前调用 `PurgeOrphanedEmbyPaths()`，输出：
  `EmbyLibrary: cache cleanup removed {} orphaned Emby files and {} empty paths`。
- `CEmbyLibrary::Purge()`：全量清理 Emby 媒体库时同样执行孤儿文件/路径回收并输出日志。

### 3. 检查工具修复

文件：`tools/emby-r146/compile_check.py`

- 发现 `remap_include_paths()` 只改写了 `-I<path>` 与 `-I <path>` 的旧前缀，遗漏了 `-isystem <path>` 独立参数形式，导致受检源码树与构建树不同时，编译检查实际可能读取旧构建树的头文件（本轮新接口 `PurgeOrphanedEmbyPaths` 首次编译即暴露该问题）。
- 已统一支持 `-I`、`-isystem` 的分离参数与紧贴参数形式，并保留 `.armv8a` 交叉构建产物路径不改写。
- `scripts/smoke-test-dune` 扩展 R155/R184 回归测试，`-isystem` 指向旧构建树头文件时必须重写到受检源码树，否则 `#error` 触发失败。

### 4. 日志验收关键字

R184 代码进入 WB 新镜像后，可在真机日志中检索：

```text
EmbyService: playback cache cleared
EmbyService: playback cache invalidated
CEmbyFile: reopened Emby item
CEmbyFile: failed to open refreshed stream
EmbyLibrary: cache cleanup removed
EmbyLibrary: removing ...
EmbyLibrary: cleanup scanned
```

重点确认：

1. 每次同步开始/结束均出现 `playback cache cleared`，且 `reason` 正确；
2. 旧链接切换后再次扫描，视频库只剩一条目标影片记录；
3. 出现 `cache cleanup removed N orphaned ...` 时，旧 `emby://play/...` 孤儿文件/路径确实被回收；
4. 若旧 URL 首次打开失败，能看到 `playback cache invalidated` 和 `reopened` 或 `failed to open refreshed stream`，同时日志包含具体 itemId。

## 本轮验证

| 检查项 | 结果 |
|---|---|
| 补丁干净基线 `patch --dry-run`（`/home/user/audit-kodi/emby-r168-base`） | PASS（rc=0） |
| Emby 5 个 cpp 局部编译检查（`tools/emby-r146/compile_check.py`） | PASS 5/5 |
| Emby 宿主单测（`tools/emby-r146/run_tests.sh`） | PASS 78 / FAIL 0 |
| 视频库清理 SQL 最小 SQLite schema 验证（孤儿文件/父子路径/活动引用） | PASS |
| `bash scripts/smoke-test-dune` | PASS 293 / FAIL 0 / SKIP 112（无构建镜像） |
| `bash scripts/lint.sh -v` | FAIL 0 / SKIP 1（当前 VM 缺 aarch64 交叉工具链；宿主 ASan+UBSan 8 组通过；kdk 0/0/0） |
| `ant validate audit kdk`（皮肤 `verify/build.xml`） | BUILD SUCCESSFUL，XML 81 项通过，kdk errors=0 warnings=0 muted=0 |
| `tools/fastvfs-harness`（预编译 harness，系统 libcurl 7.81 不支持源码重建） | PASS 36 / FAIL 0 |
| Emby 5 cpp cppcheck（含修改的 `EmbyService/EmbyFile/EmbyLibrary`） | 文件诊断 0（仅上游 Kodi 头文件提示） |
| Emby 5 cpp clang-tidy | 文件诊断 0（仅上游头文件提示，无 Emby 告警） |
| `scripts/asan-aarch64.sh` | SKIP（当前 VM 无 `aarch64-linux-gnu-gcc` / `qemu-aarch64`，未能新跑） |
| 补丁 `git diff --check` | PASS |

## 边界与说明

- 本轮改动位于 `kodi-102-native-emby.patch`，需要 WB 重新编译固件并打包新镜像后才能在真机生效；beta70 镜像不包含本轮修改。
- 真机视频库历史遗留数据（旧 `emby://` 路径、旧 `files` 行）会在新镜像首次完整同步或手动执行 Emby 清理时由 `CleanupStale` + `PurgeOrphanedEmbyPaths` 回收；同步中途取消时未处理条目留待下一次完整同步。
- 当前 VM 缺少 aarch64 交叉编译器与 qemu，本轮 `asan-aarch64.sh` 只能记录 SKIP；宿主 ASan+UBSan 与 Emby 单测/编译/静态检查均已通过。
