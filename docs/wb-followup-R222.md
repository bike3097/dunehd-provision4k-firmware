# R222 交接单：物理移除重复缓存，只保留单层 FastVFS（beta82）

目标版本：`1.0.1R1beta82`
开发侧产出：`kodi-113-r222-remove-duplicate-cache.patch`、`docs/fix/R222_remove_duplicate_cache.md`、`docs/fix/R223_plugin_first_click_fix.md`、`docs/fix/R224_vfs_emby_addon_audit.md`、`release-notes-1.0.1R1beta82`（含皮肤 `2.0.0~rc167`）
基线：`e0614d7a6713369bbcfe42152223f1cdaec3dbf1`

## 一、本轮改了什么

- 物理删除 `BlurayIsoCache.cpp/.h` 并从 CMake 移除，`CBlurayIsoCache` 不再编入 `kodi.bin`。
- `DVDInputStreamBluray` 移除 ISO 页缓存成员、锁、fallback、`ReadRaw()`、`ReadBlocks()` 包装和全部事件重置调用；ISO 直接走底层文件流。
- `AdvancedSettings` 移除 `blurayisocache` XML 配置及 3 个缓存字段。
- 删除已无调用方的 `CDVDInputStreamFile::IsFastVFS()`、`CEmbyFile::IsFastVFS()`、`CEmbyFile::GetInnerFile()`。
- `File.cpp` 保留 `CFastCurlFile::IsEligible(url) || url.IsProtocol("emby")` 的单层缓存旁路；FastVFS 的 100MB RingBuffer + 2MB 块级 LRU 是网络/Emby 播放唯一缓存；SMB/NFS 等非 FastVFS 源仍用 Kodi 原生 `CFileCache`。

## 二、WB 构建步骤

1. **必须从干净 Kodi 解压树重新打补丁**，不能复用已打旧补丁的 build 源码；按以下顺序应用 11 个补丁，`--fuzz=0 --batch`，确认无 `.rej/.orig`：

   ```bash
   kodi-101.50-builtin-fastvfs.patch
   kodi-102-native-emby.patch
   kodi-105-video-nav-info-click.patch
   kodi-106-r203-concert-musicvideo.patch
   kodi-107-r207-concert-rules.patch
   kodi-108-r209-volume-percent.patch
   kodi-109-r211-fastvfs-iso-stream.patch
   kodi-110-r215-emby-fastvfs-playback.patch
   kodi-111-r218-log-noise.patch
   kodi-112-r221-single-fastvfs-arbiter.patch
   kodi-113-r222-remove-duplicate-cache.patch
   ```

2. 运行 `tools/emby-r146/compile_check_all.sh`：应零 fuzz 应用 11 个补丁并完成真实交叉 flags 编译检查（开发机缺基线 tar/build 时 SKIP 不算通过）。
3. 因补丁删除源文件与 CMake 条目，建议删除旧 Kodi 解压/编译目录与 `image/.stamps/kodi` 后全量重编 Kodi，避免 CMake 残留 `BlurayIsoCache.cpp.o` 引用；再执行 `scripts/image release` 与 `mkimage`。
4. 运行 `scripts/smoke-test-dune`（应包含 R222、R223、R224 断言）、`scripts/ci-local.sh`、`scripts/lint.sh -v`、`scripts/verify-kdk --strict`，并回填本文件构建回执。
5. 构建产物确认：`kodi.bin` 中不应再有 `CBlurayIsoCache::` / `enable Bluray ISO cache` 字符串；应保留 `ISO direct stream mode without separate ISO cache`、`FastVFS eligible URL bypasses Kodi CFileCache`。

## 三、真机验收

| 项目 | 操作 | 通过标准 |
|---|---|---|
| Emby ISO 单层缓存 | 播放 4K UHD ISO（含 39–91GB 样本），抓取 `kodi.log` | 出现 `ISO direct stream mode without separate ISO cache` 与 `ISO direct-range mode active`；不得出现 `CBlurayIsoCache`、`enable Bluray ISO cache`、针对 `emby://` 或 HTTP 视频的外层 `CFileCache::Open` / `using double memory cache` |
| Emby MKV 单层缓存 | 播放 4K MKV，拖动 | 仅一路 FastVFS `opened`；无外层 `CFileCache`；起播/拖动正常 |
| 本地/SMB ISO 回归 | 抽测本地 USB 或 SMB ISO | 可正常播放；无 `CBlurayIsoCache` 相关日志（该缓存已删除）；接受直读流式读取，必要时后续单独评估是否只用 Kodi 原生缓存而不恢复第二套 ISO 页缓存 |
| 既有问题闭环 | 播放此前出现 `CAMLCodec::GetPicture decoder timeout` 的 F1 ISO 约 2–3 分钟 | 观察超时/卡顿是否消失；若仍复现，附 `dmesg`、`kodi.log` 与操作时序 |
| beta80–beta81 累积项 | 按 R219/R221 交接单回归 DTB 日志降噪与 PSR15/黑边扫描 | 无新退化；`dmesg` 无 R219 六项旧噪声 |

## 四、回退

- 若 beta82 出现异常，可回退 beta81 固件；R222 仅改 Kodi VFS/设置解析与版本号，不涉及 DTB、驱动、校正参数或用户数据格式。
- 旧用户的 `<blurayisocache>` 配置保留在 XML 中也无影响，Kodi 不再读取。

## 五、WB 构建回填（待填）

- 11 补丁应用：待填
- `compile_check_all.sh`：待填
- 全家桶 / `ci-local.sh` / `smoke-test-dune`：待填
- 镜像与 `kodi.bin` SHA256：待填
- 真机验收结果：待填
