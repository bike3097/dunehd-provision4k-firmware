# WB 交接与构建回执：beta72 合入 R197（Emby 开机增量同步与 WebSocket 变化监听）

日期：2026-12-21  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉构建镜像、无真机）  
源码提交：`f4838fd050`（R197，基于 `484cb1402d` R196 docs / `bb6ddd1d86` R196 源码）  
目标版本：`1.0.1R1beta72`（皮肤 `2.0.0~rc156`、dune-control `1.0.10`、dune-selftest `v5.2`）  
关联文档：`docs/fix/R197_emby_incremental_sync.md`、`docs/fix/R196_log_followup_fixes.md`、`docs/wb-followup-R196.md`、`docs/wb-followup-R192-iso-playback.md`

## 一、WB 需要做的事（按顺序）

1. **拉取最新源码**：仓库 `dunehd-provision4k-firmware` 分支 `coreelec-21-cpm`，拉取到包含 R197 `f4838fd050` 及其 docs 提交的最新 HEAD（预期源码 HEAD 至少为 `f4838fd050`，docs 提交在其后）。
2. **确认 Kodi 补丁与版本**：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch` 行数 `6405`（R197）。在干净基线按 `kodi-101.50-builtin-fastvfs.patch` → `kodi-102-native-emby.patch` → `kodi-105-video-nav-info-click.patch` 顺序 `patch -p1 --fuzz=0 --batch` 应用，应零 fuzz、无 `.rej/.orig`。
3. **clean 重编 beta72**，至少覆盖 `kodi`、`kodi-theme-bluray`、`kodi-addon-filteredmovies`、发布说明/镜像注入阶段（R197 只改 Kodi 内置 Emby C++、语言包文案、发布说明与测试/门禁脚本，不新增固件包版本号）：
   - 构建日志确认 `kodi-102-native-emby.patch` 应用成功，R197 新增字符串/标识落地：
     - `EmbySyncState`、`emby_sync_state.json`、`SyncIncremental`、`ApplyEvents`
     - `GetItemManifest`、`GetChangedItems`、`GetItemsByIds`、`MinDateLastSavedForUser`
     - `CEmbyWebSocket`、`embywebsocket`、`LibraryChanged`
     - 文案 `#39652`（Emby library is up to date）、`#39653`（Emby library updated: {} changed, {} removed）
   - 可用构建树源码校验（比 `strings kodi.bin` 更可靠，strip 后字符串可能被裁剪）：
     ```bash
     grep -n 'emby_sync_state.json\|bool SyncIncremental\|bool CEmbyLibrary::ApplyEvents' \
       <kodi-build-src>/xbmc/filesystem/Emby/EmbyLibrary.cpp
     grep -n 'class CEmbyWebSocket\|GetItemManifest\|GetChangedItems\|GetItemsByIds' \
       <kodi-build-src>/xbmc/filesystem/Emby/EmbyClient.cpp
     grep -n 'StartEventListener\|WatchEvents\|ParseLibraryChangedMessage\|task.forceFull = true' \
       <kodi-build-src>/xbmc/filesystem/Emby/EmbyService.cpp
     grep -n 'msgctxt "#39652"\|msgctxt "#39653"' \
       <kodi-build-src>/addons/resource.language.en_gb/resources/strings.po
     ```
   - 确认镜像内语言扩展 `zhcn-extra.json` 含 `#39652/#39653`（若构建时重新生成/打包语言包，需确认中文正确显示）。
   - 皮肤/FilteredMovies/R192 补丁按 `docs/wb-followup-R196.md` 同步保留，不要回退 rc156 或 SQLite 补丁。
4. **构建后门禁**（任一 FAIL 阻断发布，归档完整 stdout/退出码）：
   ```bash
   bash scripts/smoke-test-dune                    # 期望 FAIL=0；本机基线 PASS=306 SKIP=113，构建机有镜像应减少 SKIP
   bash scripts/verify-kdk --strict                # 期望 errors=0 warnings=0 muted=0
   python3 scripts/verify-skin-clean.py            # 期望 PASS
   python3 scripts/skin_button_contract.py         # 期望 PASS (78 checks)
   bash scripts/lint.sh -v                         # 构建机有交叉工具链期望 FAIL=0 SKIP=0
   bash tools/emby-r146/compile_check_all.sh       # 必须全量编译通过并归档；本机因缺正式构建目录为 SKIP(rc=3)
   ```
5. **构建机 Emby 宿主单测（可选但推荐）**：`EMBY_SRC_DIR=<kodi-build-src> EMBY_RAPIDJSON_INCLUDE=<rapidjson>/include bash tools/emby-r146/run_tests.sh`，期望 `PASS=99 FAIL=0`（R197 新增 21 项清单/增量/WS 断言）。
6. **镜像发布前**：归档 `*.tar` / `*.img.gz` 大小与 SHA-256、`kodi.bin` 构建时间/ABI 门禁结果（确认较 beta71 为新编产物）；同步站点、更新日志与 `dune-selftest.txt` 中的 beta72 说明（包含 R197 条目）。

## 二、beta72 真机验收：R197 Emby 增量与后台监听

> 前置：设备已升级到本次重编的 Kodi，已登录 Emby；建议先备份 `/storage/.kodi/userdata/emby_session.json`（可选）。测试期间抓取 `~/.kodi/temp/kodi.log`（或 `/storage/.kodi/temp/kodi.log`）并脱敏后回传。

### A. 首次升级（无状态文件 → 一次全量建索引）

1. 升级后首次启动 Kodi 并等待 Emby 初始化完成。日志应出现：
   - `EmbyLibrary: sync complete for <服务器名> - <N> movies (<M> ISO), <S> shows, <E> episodes, <F> favourites`（全量同步完成日志）；
   - 新文件 `/storage/.kodi/userdata/emby_sync_state.json` 存在且权限为 `600`（`ls -l` 确认），内容含 `version`、`serverUrl`、`userId`、`cursorUtc`、`items`、`favourites`。
2. 若日志只有 `EmbyLibrary: incremental sync no changes ...` 而没有全量日志：说明设备原先已有状态文件或未 clean 升级；请先删除状态文件并重新登录/手动立即同步，确认首次全量路径正常。

### B. 无变化重启（核心验收）

1. 保持 Emby 媒体库不变，重启 Kodi（或退出 Kodi 再启动）。
2. 预期日志（关键词）：
   - `EmbyService: event listener connected to ...`（若服务器支持 WebSocket）；
   - `EmbyLibrary: incremental sync no changes (... manifest items, ... movies, ... shows, ... episodes)`；
   - `EmbyService: library unchanged for ...`；
   - **不应出现** `EmbyLibrary: sync complete for ...`（全量日志）、`EmbyLibrary: cleanup scanned ...`（全量清理日志）、以及大批量 `SetDetailsForMovie` 写库/`OnRefresh` 刷新记录；
   - 不应弹出“正在后台同步 Emby 媒体库…”和同步结果 toast（启动无变化保持静默）；Emby 设置对话框/进度可显示 “Emby library is up to date / Emby 媒体库已是最新”。
3. 连续再重启一次，确认结果一致且耗时明显短于旧版全量同步。

### C. 新增/更新/删除实时推送与增量处理

1. 在 Emby 服务器/管理端新增一部电影（或一集剧集），保持 Kodi 运行，等待约 3–10 秒：
   - 日志应出现 `EmbyClient: event WebSocket connected to ...`（仅连接时一次）以及 `EmbyLibrary: library event applied for <服务器名> - <X> movies, <Y> shows, <Z> episodes, <R> removed`（新增条目数按实际）；
   - 或出现 `EmbyLibrary: incremental sync complete for ... - ... updated movies, ... shows, ... episodes, ... removed`（兜底/重连同步路径）；
   - 海报墙自动刷新出新条目；不会出现全量同步/全量清理日志。
2. 在 Emby 标记某电影已看/添加收藏/修改简介，等待数秒：
   - 日志出现事件处理（`library event applied`）或兜底增量；Kodi 媒体库播放状态/收藏/简介同步更新；
   - 若正在播放，播放缓存按设计在变更同步完成时清空（`EmbyService: playback cache cleared (... reason=event-sync-complete)`）。
3. 在 Emby 删除一部电影/一集/一部剧集，等待数秒：
   - 日志出现 `EmbyLibrary: removing movie row ...` / `removing ... TV show row ...` 等删除记录与 `EmbyLibrary: library event applied ... removed`（或增量同步日志）；
   - 日志出现 `EmbyLibrary: cache cleanup removed <n> orphaned Emby files and <m> empty paths`（仅删除路径会触发孤儿清理）；
   - 海报墙对应条目消失，无残留不可播 ghost 条目；不存在全量 `CleanupStale` 日志。
4. **服务器扫描期间**：在 Emby 设置点击「扫描 Emby 服务器媒体库」触发服务器扫描，观察 Kodi Emby 设置对话框扫描进度条不被后台同步覆盖；扫描产生的 `LibraryChanged` 事件应被合并处理，扫描完成后媒体库一致；不应每 5 秒弹一次同步 toast。

### D. 手动全量重建与退出登录

1. 设置 → Emby → 点击「立即同步 Emby 媒体库」：
   - 应出现开始通知与 `EmbyLibrary: sync complete for ...` 全量日志（明确的手动全量重建）；
   - 完成后海报墙正常刷新，收藏与续播点正常。
2. 点击「退出 Emby 登录」：
   - `emby_sync_state.json` 被删除；视频库中的 Emby 行/`[Emby]` 收藏被清空；再次登录会重新走首次全量同步并重建状态文件。

### E. WebSocket 不可用降级验证（可选）

- 若 Emby 服务器版本/反向代理未正确转发 `/embywebsocket` 的 Upgrade（或返回 404/502）：
  - 日志应出现 `EmbyService: event connection to ... failed (retry in ...s): ...` 且按 1/2/4/…/60 秒退避重试；
  - 即使 WebSocket 不可用，每 5 分钟会执行一次后台增量对账（日志 `EmbyLibrary: incremental sync no changes ...` 或 `incremental sync complete ...`；通常不会后台每 5 分钟弹 toast，除非检测到媒体库变化）；
  - 在 WebSocket 不可用期间新增/删除条目，最多约 5 分钟内应通过兜底增量同步反映到海报墙。若 5 分钟后仍不同步，请回传完整日志与 Emby 服务器版本/反代配置。

## 三、已知限制 / 需要 WB 与服务端确认

- 本机无 Kodi 二进制运行环境与 Emby 真服务器，WebSocket `/embywebsocket` 握手、`LibraryChanged` 事件字段按 Emby/Jellyfin 公开协议实现，并用 mock 服务验证握手、帧解析与 `LibraryChanged` 消息接收；不同 Emby 版本若事件字段大小写/结构有差异需真机日志确认。
- 若 Emby 服务器位于 HTTPS 反向代理后且代理未转发 WebSocket Upgrade，将走 5 分钟低频兜底同步；此为设计降级，不是死循环。
- 首次升级/退出再登录的一次全量同步仍会写满库并刷新海报墙，这是预期行为（需要重建索引）；若用户希望连这次也跳过，需要预置索引文件，但升级场景无法保证索引与现有库一致，故作保留。
- 文案 `#39652/#39653` 英文在 `strings.po`（随 Kodi 编译），中文在 `zhcn-extra.json`；若镜像语言包未重新打包，可能显示英文，需构建侧确认。

## 四、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | `f4838fd050` — `R197: Emby 开机增量同步与 WebSocket 变化监听`（基于 `484cb1402d` R196 docs；docs 提交见其后提交） |
| 目标版本 / 皮肤 / selftest（开发侧已填） | 固件 `1.0.1R1beta72`；皮肤 `2.0.0~rc156`；dune-selftest `v5.2`；dune-control `1.0.10` |
| 本轮源文件变更（开发侧已填） | `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`（Emby 增量状态/对账 `EmbyLibrary`、增量查询 + WebSocket `EmbyClient`、事件监听与后台调度 `EmbyService`、`EmbyTypes` 增加 etag、英文文案 `#39652/#39653`、`strings.po`）；`projects/Amlogic-ce/packages/mediacenter/kodi-language-zh_cn/scripts/zhcn-extra.json`（中文 `#39652/#39653`）；`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`；`scripts/smoke-test-dune`；`tools/emby-r146/mock_emby.py`、`tools/emby-r146/client_test.cpp`；文档 `docs/fix/R197_emby_incremental_sync.md`、`docs/wb-followup-R197.md` |
| 开发侧本地门禁（已填） | `tools/emby-r146/run_tests.sh` PASS=99 FAIL=0（新增 21 项增量/WS 断言）；smoke PASS=306 FAIL=0 SKIP=113；`verify-kdk --strict` ×2 PASS（0/0/0）；`verify-skin-clean.py` PASS（include 56 / media 111）；`skin_button_contract.py` PASS 78；`lint.sh -v` FAIL=0 SKIP=1；权威基线 `kodi-101.50`→`kodi-102`（R197）→`kodi-105` `patch --fuzz=0` 零 fuzz 0 reject；5 个 Emby cpp 用 Kodi 真实头文件 `-std=c++17 -Wall -Wextra` 零警告编译通过（`compile_check.py` 对 5 个 Emby cpp 全部 PASS）；`compile_check_all.sh` SKIP（rc=3：本仓库缺 `sources/kodi/kodi-e0614*.tar.gz` 与正式 build 目录） |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| Kodi 补丁是否 0 fuzz 应用 / R197 源码字符串校验（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| `kodi.bin` 是否重编 / 时间戳 / ABI 门禁（WB 填） | |
| `EmbyLibrary.cpp` / `EmbyClient.cpp` / `EmbyService.cpp` / `strings.po` 校验（WB 填） | |
| `zhcn-extra.json` `#39652/#39653` 镜像打包校验（WB 填） | |
| `compile_check_all.sh` 结果（WB 填） | |
| `emby-r146/run_tests.sh` PASS/FAIL（WB 填） | |
| `lint.sh -v` FAIL/SKIP（WB 填） | |
| `smoke-test-dune`（镜像级）PASS/FAIL/SKIP（WB 填） | |
| `verify-kdk --strict` errors/warnings/muted（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| 首次升级全量 / 二次无变化重启日志附件（WB/用户填） | |
| 增删改/收藏/播放状态 WebSocket 推送增量日志附件（WB/用户填） | |
| 服务器扫描期间进度条不被覆盖 / 手动全量 / 退出登录清理（WB/用户填） | |
| WebSocket 不可用降级每 5 分钟兜底（若服务器支持情况允许）（WB/用户填） | |
| 站点/更新日志/selftest.txt SHA 同步结果（WB 填） | |
| 真机 R197 验收结论与日志附件（WB/用户填） | |

## 五、限制说明（不虚报）

- 本机 VM 无 CoreELEC 交叉工具链、无 Kodi 正式 build 目录、无真机与 Emby 服务器；未在本机生成固件镜像或运行 Kodi 进程。Kodi C++ 改动仅完成源码、补丁零 fuzz 应用、5 个 Emby 翻译单元真实头文件编译（含 `-Wall -Wextra` 零警告）、宿主 mock 单测与 smoke/静态门禁；最终以 WB clean 重编与真机日志为准。
- `tools/emby-r146/compile_check.py` 本机用旧 `compile_commands.json` 试跑时，非 Emby 受检文件因缺少 libavutil 等第三方头文件失败（与本轮改动无关）；5 个 Emby `.cpp` 全部编译通过。正式 `compile_check_all.sh` 在本机为 SKIP（rc=3），不记为通过，WB 构建机必须补跑并归档。
- mock WebSocket 只验证了 RFC6455 握手、掩码/帧读取与 `LibraryChanged` JSON 解析，不替代真实 Emby 服务器版本兼容性验证；若真机 `LibraryChanged` 事件字段与预期不同，请回传日志由开发侧补充映射。