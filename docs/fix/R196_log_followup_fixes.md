# R196 后续测试日志复查与未闭环问题修复报告

日期：2026-12-21  
源码提交：`bb6ddd1d86`（R196，基于 `c57025463a` R195）  
目标版本：固件 `1.0.1R1beta72`、皮肤 `2.0.0~rc156`、dune-selftest `v5.2`  
复查日志：用户后续上传的 `kodi.old.log`、`kodi.log`（均为 beta71，Kodi 编译时间 2026-12-21 14:43:24）  
关联：`docs/fix/R195_logv51_review_and_fixes.md`、`docs/wb-followup-R196.md`

## 一、结论

1. 上一轮 v5.1 日志压缩包（`00_MANIFEST.txt` + 16 个采集文件）已全部检查；10 个 MISS 为可选文件未生成，不是漏检。本轮两份新日志也已逐条分类：`kodi.old.log` 1045 行（18:14:12–19:56:38，29 error / 60 warning），`kodi.log` 735 行（19:57:08–21:13:24，13 error / 24 warning）。
2. 本轮把新日志暴露、当前源码尚未修复的项全部落到源码：
   - **Emby 每次同步误删 192 条分集（新根因）**：`CleanupStale` 用错 `GetEpisodesNav` 基础路径，`tvshowid` 被 Kodi 忽略，每个 show 都枚举全库 192 条分集，第二个 show 起把全部 192 条判为 duplicate 并删除；下次同步重插后再次删除，循环往复。已改为规范路径 `videodb://tvshows/titles/<idShow>/-1/`，并新增分集扫描计数日志。
   - **FilteredMovies SQLite 锁导致海报墙闪空**：新增打包期补丁 `0001-filteredmovies-sqlite-lock-resilience.patch`，SQLite 读/写遇 locked/busy 做 5 次短退避重试，重试耗尽后 `LibraryAccess.read` 用同一 JSON-RPC payload 回退，不再返回空列表。
   - **皮肤缺少 `DefaultBackground` include**：`Includes.xml` 真正定义 1920×1080 `solid.png` + `colordiffuse="E6000000"`（90% 黑），与 OSD 深色玻璃底统一；`GlobalBackground` 底层引用该公共 include（被不透明壁纸覆盖，无视觉变化），kdk 保持 0 error / 0 warning / 0 muted。
   - **FastVFS 尾块预取失败日志字节数失真**：`DownloadRange` 失败时把预分配的 `buffer` 缩到实际收到字节数，日志 `got=` 不再把 `want` 原样打印成已收到。
3. 不能在本机处理、需 WB/真机闭环的项（R192 Kodi C++ 补丁合入、beta72 clean 重编、beta71 残留 overlay 清理、真机验收、Emby item 1917 服务端 500 核查）已写入 `docs/wb-followup-R196.md`，并填好源码侧回执字段。

## 二、两份新日志分类对账

| 类型 | 位置/数量 | 判定 | 当前源码状态 |
|---|---|---|---|
| error/warning | `kodi.log` 298/329/615：3 次 `Skin has invalid include: DefaultBackground ... at line 14` | 真实：插件 `Custom_5111_MovieFilter.xml:14` 引用宿主皮肤 include，皮肤只有注释没有定义 | **R196 已修**（rc156） |
| warning | `kodi.log` 373/565：2 次 `[plugin.video.filteredmovies] SQLite video library: database is locked` | 真实：Emby 同步写库期间插件 SQLite 读 2 秒超时；同段另有 12 次 `Filtered list populated with 0 items` | **R196 已修**：重试 + JSON-RPC 回退 |
| 清理日志 | `kodi.log` 19:59:46–20:00:05：192 条 `EmbyLibrary: removing duplicate episode row ... (idEpisode=1..192)`，cleanup removed 192，cache cleanup removed 192 orphaned files | 真实根因：不是历史脏数据自愈，而是每轮同步误删全部分集（详见第三节） | **R196 已修** |
| warning | `kodi.old.log` 817：`FastVFS: tail prefetch failed ... want=655360 got=655360` | 低优先级日志 bug：`got` 打印的是预分配 buffer 大小，不是实际收到字节数 | **R196 已修**：403 现在如实记录 `got=0` |
| warning/error | `kodi.old.log` 823–840：403 + underflow；743–746：404；917–929：Emby item 1917 `PlaybackInfo failed ... HTTP 500` | 403 刷新重试已在 R192 源码（beta71 未编入）；1917 单条 500 为服务端/旧请求，同片 15037 播放正常 | 403 待 WB 重编复测；1917 交 WB/Emby 服务端核查 |
| warning | `kodi.old.log` 817/693–703/1004–1012 等：ISO 扫描/重开失败与 T9 XML missing | beta71 仍加载 `/storage/.kodi/addons/plugin.video.filteredmovies` 旧 overlay；R193 已修系统包 `ADDON_PATH`，但旧 overlay 会遮蔽系统目录 | 需 WB/真机删除旧 overlay（见交接§三） |
| 无害噪声 | UPower DBus、JSONRPC `Setting.Details.SettingList`、`unsupported protocol(emby)`、`unhandled libbluray event 34` | 上游/探测噪声，不阻断播放 | 不修，记录为已知噪声 |

正常情况下（两份日志均确认）：HEVC / TrueHD / DCA 解码与起播正常；FastVFS 主播放 `errors=0`；《水之道》ISO 播放 109–114s；Bluray 缓存 98757 reads / 100155 hits / 99 misses；OSD 信息窗口 `DialogFullScreenInfo.xml` / `DialogPlayerProcessInfo.xml` 成功加载。日志全部为 beta71（R192–R195 均未编入），不能把已修源码项误判为未修。

## 三、Emby 每轮误删 192 条分集的根因与修复

### 根因

旧 `CleanupStale` 调用：

```cpp
db.GetEpisodesNav("videodb://tvshows/titles/", episodes, -1, -1, -1, -1, showTag->m_iDbId)
```

Kodi 的 `CVideoDbUrl` 把 `videodb://tvshows/titles/` 解析成 itemType `tvshows`，`CVideoDatabase::GetFilter` 只有在 itemType 为 `episodes` 时才应用 `tvshowid` 过滤条件。于是：

1. 11 个 show 的循环中，每次 `GetEpisodesNav` 都返回全库 **192 条分集**；
2. 第一个 show 把 192 条路径全部写入 `seenEpisodePaths`；
3. 第二个 show 再次枚举同一批 192 条，全部被判定为 `duplicate`，逐条调用 `db.DeleteEpisode(id)`，把唯一的 192 条 episode 行全部删掉；后续 show 枚举为空；
4. `DeleteEpisode` 不删 `files` 行，接着 `PurgeOrphanedEmbyPaths` 清掉 192 个孤儿文件；
5. 下一次同步时 episode 表为空，重新插入行号又恰好是 1..192，然后再次被全删——所以 v5.1 日志和后续新日志都看到完全相同的 `idEpisode=1..192`。R195 文档把它误判为“历史重复行清理正常”，本轮更正。

### 修复

- 改用规范剧集路径：`StringUtils::Format("videodb://tvshows/titles/{}/-1/", showTag->m_iDbId)`，使 URL itemType 为 `episodes`，查询范围限定到 `episode_view.idShow = 当前剧集`；
- 新增 `episodeRows` 扫描计数并输出：`EmbyLibrary: cleanup scanned {} episode rows, removed {} stale/duplicate episode rows`；
- 对已经受影响的设备：此前 cleanup 后分集表为空，升级 beta72 后下一次 Emby 同步会重新写入 192 条分集；cleanup 每轮应为 `scanned 192 episode rows, removed 0`，后续重启不再出现 `removing duplicate episode row`。若仍出现，请回传新 `kodi.log`。

上述 Kodi 代码在 `kodi-102-native-emby.patch` 的 `EmbyLibrary.cpp`（hunk 行数同步 813→825），需 WB 重编 Kodi 后才生效。

## 四、FilteredMovies SQLite 锁与空列表修复

- 上游源码版本锁定 `e1f368afd1d55a0e9a9508497b9a0ccc90ce048d`（v1.6.3），tarball SHA256 不变。
- 新增打包期补丁：`projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/patches/0001-filteredmovies-sqlite-lock-resilience.patch`，CoreELEC `scripts/unpack` 会自动 `patch -p1` 应用（与 kodi-addon-tinyppi 相同机制）。
- 补丁内容：
  - `lib/sqlite_library.py`：`_SQLITE_TIMEOUT=1.5s`，`_TRANSACTION_ATTEMPTS=5`，仅对 `locked`/`busy` 类 `SQLiteLibraryError` 以 0.05/0.1/0.2/0.4s 退避重试；`write_index` 同样重试；非锁错误立即失败；
  - `lib/library_access.py`：SQLite 重试耗尽后调用同一个 `jsonrpc_request(payload)`，Kodi JSON-RPC 返回结构与 SQLite 后端一致；成功时以 `LOGINFO` 记录 `SQLite video library busy (...); served request via JSON-RPC fallback`，仍失败才走原 `_report(32045, ...)` 告警/通知。海报墙刷新不再因瞬时锁返回 0 项。
- `scripts/verify-addon-filteredmovies` 已增强：解包后自动应用 `patches/*.patch`，静态断言重试/回退标记并继续做 Python 3.11 语法检查。本机用上游原始目录生成归档验证通过（为离线校验临时替换 sha 的副本），并对 `SQLiteLibrary.read` 做真实 SQLite 锁等待与两次 locked 重试单测：锁释放后 0.43s 返回，第 3 次尝试成功。
- 注意：设备此前运行的 `/storage/.kodi/addons/plugin.video.filteredmovies` 旧 overlay 不包含该系统包与补丁，必须清理（交接§三）。

## 五、皮肤 DefaultBackground include 补齐（rc156）

- `packages/mediacenter/kodi-theme-bluray/files/1080p/Includes.xml`：
  - 补上真正定义：
    ```xml
    <include name="DefaultBackground">
      <control type="image">
        <posx>0</posx><posy>0</posy><width>1920</width><height>1080</height>
        <texture colordiffuse="E6000000">solid.png</texture>
        <aspectratio>stretch</aspectratio>
      </control>
    </include>
    ```
    90% 黑全屏底与 OSD 深色玻璃样式统一，不再依赖 Kodi 的未解析 include。
  - `GlobalBackground` 最底层加入 `<include>DefaultBackground</include>`；其上覆盖全屏不透明菜单壁纸，实际画面无变化，同时满足 kdk 对 include 被引用的要求（kdk 将 unused include 记为 error）。
- 皮肤版本 `2.0.0~rc155 → rc156`，同步 `addon.xml`（news 首条新增 rc156、移除最旧 rc146 保持长度）、`changelog.txt`、`package.mk`、beta72 release notes。
- `scripts/verify-skin-clean.py` 登记 `DefaultBackground` 为外部插件依赖 include（必须存在、不按死代码）；smoke 增加 rc156 与 include 断言。

## 六、FastVFS 尾块预取失败日志修复

- `kodi-101.50-builtin-fastvfs.patch` 中 `CurlBuffer.cpp`（hunk 行数 3962→3973）：
  - `DownloadRange` 每次 `curl_easy_perform` 后记录 `last_received = ctx.offset`；
  - 失败路径统一 `return fail()`，当 `last_received < buffer.size()` 时 `buffer.resize(last_received)`；
  - `tail prefetch failed ... want=655360 got=<实际字节>` 现在反映真实接收量（403 时为 0），不再把预分配长度当已接收长度。成功路径保持原校验与缓存逻辑不变；`return true` 不受影响。

## 七、未在本机闭环（已写入 `docs/wb-followup-R196.md`）

1. **R192 Kodi C++ 补丁合入与 beta72 clean 重编**：`docs/fix/patches/R192-iso-playback.patch`（PSR15 音频能力、ActiveArea 跳过 ISO/UDF 扫描、discSource 纳入 `.iso/.img`）。beta71 日志中 ISO 无声音/卡顿/扫描失败仍存在，是因为未编入，不是源码遗漏。
2. **WB 构建 beta72**：必须重编 `kodi`（101/102 补丁）、`kodi-theme-bluray` rc156、`kodi-addon-filteredmovies`（自动打 patches）、镜像内 release notes/selftest。
3. **真机删除 beta71 残留 overlay**：`rm -rf /storage/.kodi/addons/plugin.video.filteredmovies`，否则系统包 R193/R196 被遮蔽。
4. **Emby item 1917 PlaybackInfo HTTP 500**：旧日志单条条目异常，同片 15037 可播放；需 WB/服务端核查该条目的 MediaSources/旧数据，不属于本机可复现代码路径。
5. **真机验收**：见交接文档 §二。

## 八、本轮本地门禁（提交前实际复跑）

| 门禁 | 结果 |
|---|---|
| `bash scripts/smoke-test-dune` | PASS=306 FAIL=0 SKIP=113（本机无镜像/target，镜像级判据 SKIP） |
| `bash scripts/verify-kdk --strict` ×2 | 两次均 errors=0 warnings=0 muted=0，PASS |
| `python3 scripts/verify-skin-clean.py` | PASS（include 56 全使用、media 111 全引用、透明误用 0、kdk-ignore 0、版本一致） |
| `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1（Python 31 文件、Shell、C、kdk 全过；aarch64 交叉 ASan 因工具未装 SKIP） |
| 补丁应用检查 | 权威基线解包 + `kodi-101.50-builtin-fastvfs.patch` 后再 `kodi-102-native-emby.patch --dry-run` 零 fuzz 通过；`kodi-105-video-nav-info-click.patch` 零 fuzz；`kodi-addon-filteredmovies` 补丁在原始上游源码 dry-run/apply 通过 |
| FilteredMovies 补丁自测 | Python 3.11 语法通过；verify-addon-filteredmovies 补丁/语法/契约断言 PASS；SQLite 真实锁等待与 locked 重试单测 PASS；JSON-RPC 回退分支静态断言通过 |
| `bash tools/emby-r146/compile_check_all.sh` | SKIP（rc=3：本机无权威 Kodi 基线 tar / 含 `compile_commands.json` 构建目录；WB 构建机须执行并归档） |
