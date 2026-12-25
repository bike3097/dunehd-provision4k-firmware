# WB 交接：R240 / beta93 追加（SQLite 数据库、字段与 SQL 注入审计修复）

## 一、本轮改动清单（并入尚未构建的 beta93）

1. FilteredMovies 新增 `patches/0009-filteredmovies-r240-sqlite-audit.patch`（版本仍 `1.6.7`）：
   - `lib/sqlite_library.py`：LIKE 模式转义 `\`、`%`、`_` 并显式 `ESCAPE '\'`（标题关键词、类型/地区/标签）；`_order_sql` 支持 `sort.method="title"`（`COLLATE NOCASE`）；`between` 校验两个边界；`_read_once` 将 `KeyError/TypeError/ValueError` 转 `SQLiteLibraryError`，触发 `LibraryAccess` 的 JSON-RPC 回退而不是让异常冒泡。
   - `addon.xml` 1.6.7 news 追加 R240 说明（总长 704 字符，仍在 1500 上限内）。
2. `packages/addons/script/dune-control/emby_writeback.py`（版本保持 `1.0.15`，未新开版本）：
   - 新增 `KodiLibraryReadError`；已存在视频库打不开/`PRAGMA table_info`/视图查询失败时抛错，不再返回空库；
   - `sync_once` 捕获后置 `library_ok=False`、跳过 `prepare_actions`，保留收藏/进度基线与离线队列；未发现 DB 路径（空串）同样判 `library_ok=False`；
   - 返回结果的 `last_error` 改为 `state["last_error"]`，库不可用状态返回 `library_unavailable`。
3. Kodi 补丁 `kodi-102-native-emby.patch`（仍为 23 个内置补丁之一，未新增编号）：
   - `PurgeOrphanedEmbyPaths` 孤儿查询排除仍被有效电影 `videoversion` 引用的文件（保护 Kodi 21 多版本/花絮的 `files` 行及其 art/streamdetails）；
   - `fileIds` 改为 `get_asInt()` + `std::to_string()` 拼接，不再把数据库字符串直接拼入 `DELETE ... IN`；
   - `VideoDatabase.cpp` hunk 头同步为 `@@ -10022,6 +10022,94 @@`。
4. `projects/Amlogic-ce/packages/mediacenter/kodi-fs-maintain/scripts/kodi-fs-maintain.sh`：
   - 在线保护从只判断 `active` 扩充为 `active|activating|reloading|deactivating|maintenance`，这些状态下只做 fstrim + 只读碎片评估，不执行 VACUUM/e4defrag。
5. 测试/门禁：
   - `tools/filteredmovies-r199/test_r199.py` 新增 `test_sqlite_like_escape_title_sort_and_invalid_filters`（真实 SQLite：`%`/`_` 字面值、SQL 注入字面量、title 排序、非法过滤规则抛 `SQLiteLibraryError`）；
   - `tools/dune-control-r207/test_p1.py` 新增 `test_read_library_corrupt_db_raises`、`test_sync_once_library_unavailable_preserves_favorites`；
   - `scripts/smoke-test-dune` 追加 R240 源码/文档断言；
   - 报告与交接：`docs/fix/R240_sqlite_audit_fix.md`、`docs/wb-followup-R240.md`、`README.md`、`release-notes-1.0.1R1beta93`。
6. 版本保持：`1.0.1R1beta93`、`plugin.video.filteredmovies 1.6.7 + 0009`、`script.dune-control 1.0.15`、`skin.bluray 2.0.0~rc170`、`dune-features 1.0.11`、`dune-selftest v6.3`，不新开 beta94。

## 二、WB 构建要求

- **必须重编 `kodi.bin`**：`kodi-102-native-emby.patch` 的 `CVideoDatabase::PurgeOrphanedEmbyPaths` 有 C++ 改动；按 101.50→102→…→122→dovi-cmv40 顺序 `--fuzz=0` 重新应用 23 个补丁，确认 `VideoDatabase.cpp` 含 `NOT EXISTS (SELECT 1 FROM videoversion vv` 与 `fileIds += std::to_string(fileId)`；构建机执行 `compile_check_all.sh` 应真实 PASS（本机无交叉工具链按设计 SKIP，不等于通过）。
- 重新应用 FilteredMovies `0001`→`0009` 并重编 `plugin.video.filteredmovies`，确认镜像内 `lib/sqlite_library.py` 含 `_like_pattern`、`ESCAPE` 与 `method == "title"`，`addon.xml` news 含 `R240`。
- 重新打包 `script.dune-control 1.0.15`（新 `emby_writeback.py`），确认镜像内 `emby_writeback.py` 含 `KodiLibraryReadError` 与 `state["last_error"]`。
- 重新打包 `kodi-fs-maintain`（新脚本在线状态保护）；`skin.bluray`、`dune-features`、`dune-selftest` 本轮无改动，可沿用 beta93 已打版本。

## 三、真机验收清单（beta93 刷机后）

1. **FilteredMovies SQLite 筛选**：在标题关键词搜索输入 `100%` 或 `under_score`，只匹配包含字面 `%`/`_` 的条目，不再返回全库；`%` 单独输入不应命中全部影片。
2. **字段/写入库检查**：正常使用筛选页（电影/剧集/合集/演唱会/纪录片/搜索），`kodi.log` 无 `SQLite video library` 报错、无 `no such column`、无 JSON-RPC fallback 刷屏。
3. **Emby 回写容错**：模拟库不可用（或 Kodi 正在写库时触发定时回写）后查看 `/storage/.config/dune-settings/emby_writeback.json`，`last_error` 应为 `library_unavailable`，既有收藏基线与待重试队列保留，Emby 收藏未被取消；服务恢复后状态回到 `ok`。
4. **Emby 多版本/花絮**：若 Emby 电影存在多版本/花絮，执行一次全量同步或清理后确认非默认版本仍在 Kodi 视频库中、`files` 行未丢失（`SELECT` 检查该 `emby://` 路径仍有记录）。
5. **VACUUM 时机**：`kodi-fs-maintain run` 在 Kodi 正在启动/运行期间只记录 `online light maintenance`，不执行 VACUUM；维护模式（Kodi inactive）才执行完整 VACUUM。
6. 运行 `dune-selftest`（v6.3）与抓新日志包回传确认无回归。

## 四、已知限制

- 本机仅完成源码审计、SQLite 真实引擎单测、补丁零 fuzz 应用与离线门禁；无 aarch64 交叉编译、无 Kodi 进程与真机，`compile_check_all.sh` 需在 WB 构建机真实执行。
- `emby_writeback` 逐视图读取未加显式 SQLite 事务；暂时锁/损坏导致的读取错误已改为整轮放弃基线比较（不会误回写），但正常并发写入期间仍可能出现一次快照内局部更新，属低频观察项。
- `dune-selftest.sh` 的 MyVideos 路径未做 URI 编码（固定 `/storage` 路径无特殊字符，当前安全），未修改 selftest 版本。