# R197 Emby 开机增量同步与后台变化监听修复报告

日期：2026-12-21  
源码提交：`f4838fd050`（R197，基于 `484cb1402d` R196 docs / `bb6ddd1d86` R196 源码）  
目标版本：固件 `1.0.1R1beta72`、皮肤 `2.0.0~rc156`、dune-selftest `v5.2`  
关联：`docs/wb-followup-R197.md`、`docs/fix/R196_log_followup_fixes.md`

## 一、结论

1. 已确认旧行为的问题：`CEmbyService::Start()` 每次开机都会无条件入队同步；`CEmbyLibrary::Sync()` 固定拉取 `Movie` / `Series` / `Episode` 全量元数据，逐条重写 Kodi 视频库，再执行全量 `CleanupStale` 与 `PurgeOrphanedEmbyPaths`。即使 Emby 媒体库没有任何变化，也会打开视频库、重写全部条目并刷新海报墙。
2. R197 已改为**开机轻量对账 + 本地持久化索引/游标 + 增量变化查询 + WebSocket 事件实时监听**：
   - 启动先读取 `special://profile/emby_sync_state.json`，用轻量清单（仅 Id/Type/Etag）对账新增/删除/类型变化，并用 `MinDateLastSavedForUser` 查询游标以来的元数据/用户数据变化；
   - **无变化时不打开 Kodi 视频库、不写库、不 `CleanupStale`、不清播放缓存、不刷媒体库、不弹同步提示**，只推进游标并静默结束；
   - 有变化时只对涉及条目执行新增/更新/删除，剧集删除同步清理分集索引与视频库行，有删除时执行 `PurgeOrphanedEmbyPaths` 回收孤儿文件/路径缓存；
   - 后台通过 `/embywebsocket` 监听 `LibraryChanged` 的 `ItemsAdded` / `ItemsUpdated` / `ItemsRemoved`，3 秒防抖合并后按条目增量处理；断线指数退避重连（1–60 秒），重连后补漏对账；WebSocket 持续不可用时每 5 分钟后台兜底增量对账；
   - 首次安装升级（无状态文件/状态不匹配）仍走一次全量同步重建索引；设置页「立即同步 Emby 媒体库」保留**手动全量重建**；退出登录继续清空视频库并删除状态文件；
   - 后台对账让位正在运行的 Emby 服务器扫描进度条，不再抢占/打断扫描状态显示。
3. 同步补全中英文文案 `#39652`（Emby library is up to date）与 `#39653`（Emby library updated: {} changed, {} removed），并扩充 mock 单测与 smoke 门禁。
4. 已完成本机可执行的门禁：Emby 客户端宿主单测 `PASS=99 FAIL=0`、smoke `PASS=306 FAIL=0 SKIP=113`、`verify-kdk --strict` ×2 PASS、皮肤清理/按钮契约 PASS、`lint.sh -v` FAIL=0 SKIP=1、5 个 Emby cpp 使用 Kodi 真实头文件 `-Wall -Wextra` 独立编译零警告、权威基线 101→102→105 零 fuzz 应用。固件交叉构建与真机验收需 WB 按 `docs/wb-followup-R197.md` 闭环。

## 二、旧链路问题定位

| 位置 | 旧行为 | 问题 |
|---|---|---|
| `CEmbyService::Start()` | 已登录就入队 `SYNC` | 每次开机必然触发一次完整同步 |
| `CEmbyLibrary::Sync()` | 固定 `GetItems("Movie")` / `GetItems("Series")` / `GetItems("Episode")` 全量拉元数据、图案、用户数据 | 无变化也全量请求并逐条写库 |
| 同步收尾 | 无条件 `CleanupStale` + `PurgeOrphanedEmbyPaths` + 清播放缓存 + `Announce OnRefresh` | 无变化也清理并刷新海报墙 |
| 变化感知 | 无 WebSocket / 事件监听，无增量游标 | 只能靠再次全量同步发现变化 |

## 三、实现细节

### 3.1 本地索引与同步游标（`EmbyLibrary.cpp`）

- 状态文件：`special://profile/emby_sync_state.json`，权限 `0600`；先写 `.tmp` 再 `CFile::Rename` 原子替换；文件包含：
  - `version`（=1）、`serverUrl`、`userId`、`cursorUtc`；
  - `items[id] = {type, seriesId, etag}` 本地条目索引（Movie / Series / Episode）；
  - `favourites[id] = {name, target, thumb, isFolder}` 本地收藏索引，供增量同步重建 `[Emby]` 收藏；
- `LoadSyncState` 会校验版本、`serverUrl`、`userId` 与游标非空；文件缺失/损坏/切换服务器或用户时回退全量同步；
- 游标取 `当前 UTC - 10 分钟` 作为重叠窗口，避免服务器/Kodi 时钟轻微偏差或上一轮同步期间的改动漏掉；重复应用同一条目是幂等的；
- 全量同步成功后保存完整索引与新游标；`Purge`（退出登录）删除状态文件；
- 任意条目写入 Kodi 视频库失败时（`summary` 写入失败计数 `writeFailures > 0`）返回失败，**不推进磁盘上的游标/索引**，下次对账会重试失败条目，不会静默跳过更新。

### 3.2 启动/手动同步流程（`CEmbyLibrary::Sync`）

- 新增 `forceFull` 参数（默认 `false`）：
  - 无有效状态或 `forceFull=true`：走原有全量同步与 `CleanupStale` / `PurgeOrphanedEmbyPaths` 收尾，并重建本地索引/游标（全量日志保持 `EmbyLibrary: sync complete for ...` 不变，保留原有监控/回归断言）；
  - 有有效状态：进入 `SyncIncremental`：
    1. `GetItemManifest("Movie,Series,Episode")`：轻量查询（`EnableUserData=false&EnableImages=false&ImageTypeLimit=0`，不请求大字段），仅用 `Id/Type/Etag` 对账：
       - 索引里没有的 Id → `added`；
       - 类型变化或 Etag 变化的 Id → `updated`；
       - 清单里消失的索引 Id → `removed`；
    2. `GetChangedItems(..., state.cursorUtc)`：带 `MinDateLastSavedForUser` 查询游标后保存/变更过的条目（只传该参数，避免与 `MinDateLastSaved` 做 AND 导致仅用户数据变化的条目漏查）；
    3. 对 `added`/`updated` 中未出现在变化查询结果里的 Id，调用 `GetItemsByIds`（按 50 个一批 `Ids=` 查询）补全完整元数据；
    4. 若 `added/removed/upserts` 全为空：仅更新游标并保存状态，设置 `summary.noChanges=true`，**不构造 `CVideoDatabase`、不写库、不 CleanupStale、不刷媒体墙**；
    5. 有变化：打开视频库，应用删除与 upsert：
       - 电影删除尝试 `emby://play/<id>` 与 `.iso` 两种路径；
       - 剧集删除调用 `DeleteTvShow`，并清理索引中 `seriesId` 相同的分集与剩余 DB 行；
       - 分集 upsert 如果索引/详情里缺父剧集且 DB 中也不存在，先 `GetItemsByIds` 补拉父剧集再写；
       - 剧集更新时合并 DB 已有季号与待写分集季号，重建 season artwork；
       - 电影/剧集收藏状态同步更新到收藏索引；
       - 有删除时调用 `PurgeOrphanedEmbyPaths` 回收孤儿文件/路径缓存；不调用全量 `CleanupStale`；
    6. 成功后保存游标/索引，并调用 `SyncFavourites` 应用收藏。

### 3.3 后台 WebSocket 事件监听（`EmbyClient.*` / `EmbyService.*`）

- `CEmbyClient` 新增：
  - `GetItemManifest`：轻量清单分页查询，解析 `Etag`；
  - `GetChangedItems`：要求非空游标，使用 `MinDateLastSavedForUser`；
  - `GetItemsByIds`：按 50 个 Id 分批拉取 `Movie,Series,Episode` 完整详情；
  - `GetItemsQuery`：统一分页与防重复页保护（保留原 `lastFirstId` 保护）；
  - `CEmbyWebSocket`：基于 libcurl `CURLOPT_CONNECT_ONLY=1` 的 RFC6455 客户端，握手请求 `/embywebsocket?api_key=...&deviceId=...`（并带 `X-Emby-Token` 头）；支持客户端掩码帧、文本/分片消息、ping/pong、close、500ms 轮询返回与 20 秒空闲 ping；日志仅打印 `hostPort`，不打印 token/签名 URL。
- `CEmbyService` 新增：
  - `Task::Type::APPLY_EVENTS`、`Task.background`、`Task.forceFull`、事件 Id 列表；
  - `StartEventListener` / `StopEventListener` / `WatchEvents`：在启动已登录、登录成功时启动监听；退出登录/Stop 时停止；
  - 监听线程解析 `MessageType == "LibraryChanged"`（兼容对象/字符串形 `Data`）的 `ItemsAdded/ItemsUpdated/ItemsRemoved`，3 秒防抖合并后入队 `APPLY_EVENTS`；监听线程不直接写库，所有写库动作由单 worker 串行处理；
  - `QueueBackgroundSync`：首次连接不走补漏；断线重连成功和 WebSocket 连接持续不可用满 5 分钟时入队后台增量对账；连接失败指数退避（1/2/4/…/60 秒，可被停止信号唤醒）；
  - `DoSync(bool background, bool forceFull)`：
    - 启动自动同步 `background=true`；设置页 `RequestSync()` 手动同步 `background=false, forceFull=true`；
    - 后台无变化：只更新活动状态为“Emby library is up to date”，不弹开始/结果 toast、不刷新媒体库；后台失败只记日志不弹错误；
    - 后台有变化：完成 `ClearPlaybackCache("sync-complete")` + `Announce OnRefresh` + 结果通知；
    - 若后台同步期间服务器扫描进度正在运行，后台同步不停止 watcher，也不覆盖 `SERVER_SCAN` 进度与弹窗；手动同步/登录仍按原行为接管进度；
  - `DoApplyEvents`：调用 `CEmbyLibrary::ApplyEvents`；无状态时自动回退一次 `Sync` 建状态；只处理事件涉及条目；成功后刷新缓存/媒体库并通知，服务器扫描进行中时不抢占扫描进度/不弹逐条事件 toast（但仍执行库更新与刷新）。

### 3.4 文案、测试与门禁

- 英文 `strings.po`（通过 `kodi-102-native-emby.patch` 提供）与中文 `zhcn-extra.json` 增加：
  - `#39652`：Emby library is up to date / Emby 媒体库已是最新
  - `#39653`：Emby library updated: {} changed, {} removed / Emby 媒体库已更新：{} 项变更，{} 项移除
- `tools/emby-r146/mock_emby.py`：
  - 新增 `/embywebsocket` 握手与 `LibraryChanged` 帧推送；
  - 新增 `manifest-user` / `changed-user` / `byids-user` 场景，覆盖轻量清单、`MinDateLastSavedForUser`、`Ids=` 查询。
- `tools/emby-r146/client_test.cpp` 新增 21 项断言（清单查询参数/字段、游标空值拒绝、变化查询、按 Id 补拉、WebSocket 握手与消息接收）；单测总数 `PASS=99 FAIL=0`。
- `scripts/smoke-test-dune` §34 增加 R197 静态断言：增量入口、状态文件、无变化分支必须在打开视频库前返回、增量不得调用 `CleanupStale`、全量清理后保存新索引、WebSocket/事件处理/后台静默逻辑、mock/单测用例、文案范围扩至 `39610..39653`。
- 发布说明 `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72` 增加 R197 条目与 WB 交接引用。

### 3.5 冗余代码/文件清理

- `CEmbyClient::GetItems` 保留原签名，但请求构造/分页逻辑收敛到 `GetItemsQuery`，避免全量/轻量/按 Id/增量四套重复代码；
- 移除未实际消费的 `EmbySyncSummary::incremental` 字段及重复赋值，只保留 `noChanges`、`removed` 等实际用于控制流程/汇总的字段；
- 增量无变化日志中的条目计数改为显式一次遍历统计，去掉重复 lambda；
- 未新增临时/备份文件；`tools/emby-r146/__pycache__` 为本地测试运行生成的忽略缓存，不纳入提交。

## 四、本机门禁结果（提交前实际复跑）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/run_tests.sh`（EMBY_SRC_DIR 指向补丁工作树） | PASS=99 FAIL=0 |
| `bash scripts/smoke-test-dune` | PASS=306 FAIL=0 SKIP=113（本机无镜像/target，113 条镜像级判据 SKIP） |
| `bash scripts/verify-kdk --strict` ×2 | errors=0 warnings=0 muted=0 PASS |
| `python3 scripts/verify-skin-clean.py` | PASS（include 56 全使用、media 111 全引用、透明误用 0、版本一致） |
| `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1（Python 31 文件、Shell、C、kdk 全过；aarch64 交叉 ASan 工具未装 SKIP） |
| 补丁应用 | 权威基线解包 + `kodi-101.50` → `kodi-102`（R197）→ `kodi-105` 全部 `patch -p1 --fuzz=0` 零 fuzz、0 `.rej/.orig` |
| Emby C++ 编译 | 5 个 Emby `.cpp`（EmbyClient/EmbyFile/EmbyLibrary/EmbyService/GUIDialogEmby）用 Kodi 真实头文件 + `-std=c++17 -Wall -Wextra` 编译通过、零警告；`tools/emby-r146/compile_check.py` 对 5 个 Emby `.cpp` 全部编译通过（该脚本因借用旧 `compile_commands.json`，其余非 Emby 受检文件缺 libavutil 等依赖导致整体 rc=1，非本轮改动问题） |
| `bash tools/emby-r146/compile_check_all.sh` | SKIP（rc=3：本仓库无 `sources/kodi/kodi-e0614*.tar.gz` 与含 `compile_commands.json` 的正式构建目录；需 WB 构建机补跑并归档） |

## 五、文件清单

- `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`
  - `xbmc/filesystem/Emby/EmbyTypes.h`：`EmbyItem` 增加 `etag`；
  - `xbmc/filesystem/Emby/EmbyClient.h/.cpp`：增量查询接口、`GetItemsQuery`、`CEmbyWebSocket`；
  - `xbmc/filesystem/Emby/EmbyLibrary.h/.cpp`：同步状态、增量对账、`ApplyEvents`、全量同步索引回写、`Purge` 删除状态；
  - `xbmc/filesystem/Emby/EmbyService.h/.cpp`：事件监听线程、防抖任务、后台/手动同步控制、活动状态保护；
  - `addons/resource.language.en_gb/resources/strings.po`：`#39652/#39653`。
- `projects/Amlogic-ce/packages/mediacenter/kodi-language-zh_cn/scripts/zhcn-extra.json`：`#39652/#39653` 中文文案。
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`：R197 说明。
- `scripts/smoke-test-dune`：R197 门禁断言。
- `tools/emby-r146/mock_emby.py`、`tools/emby-r146/client_test.cpp`：增量/WS 测试。
- 文档：`docs/fix/R197_emby_incremental_sync.md`、`docs/wb-followup-R197.md`。

## 六、仍需 WB/真机闭环

1. **Kodi 重编**：必须 clean 重编 Kodi 使 `kodi-102-native-emby.patch` R197 生效；beta71/beta72 旧二进制不包含本改造。
2. **真机首轮升级**：首次启动因无 `emby_sync_state.json` 会执行一次全量同步并生成状态文件（`chmod 600`）；第二次无变化重启应只出现 `EmbyLibrary: incremental sync no changes (...)` 与 `EmbyService: library unchanged for ...`，不再出现 `EmbyLibrary: sync complete for ...` 全量日志/全库重写。
3. **WebSocket 与事件**：真机确认 `EmbyClient: event WebSocket connected to ...` 与 `EmbyService: event listener connected to ...` 日志；在 Emby 添加/删除/标记已看/收藏后 3 秒级内增量写库并刷新；若服务器/反代不支持 WebSocket，应看到失败日志并每 5 分钟后台增量兜底仍可发现变化。
4. **手动全量**：设置页点击「立即同步 Emby 媒体库」应执行全量重建并出现 `EmbyLibrary: sync complete for ...`；退出登录应删除 `emby_sync_state.json` 并清空视频库。
5. 其余 WB 构建回执与真机验收项见 `docs/wb-followup-R197.md`。