# R240：SQLite 数据库 / 字段 / SQL 注入审计与修复

日期：2026-12-25  
基线：`de20ddf3c8`（R239，beta93 源码未 WB 构建）；本轮继续并入待构建的 beta93，不新开 beta94  
版本：固件 `1.0.1R1beta93`、`plugin.video.filteredmovies 1.6.7 + 0009`、`script.dune-control 1.0.15`、`skin.bluray 2.0.0~rc170`、`dune-features 1.0.11`、`dune-selftest v6.3`、Kodi 内置补丁仍 23 个（修订 102）

## 一、审计范围

按用户要求检查 SQLite 数据库、字段与 SQL 注入问题，覆盖仓库全部 SQLite 访问点：

1. FilteredMovies 插件 SQLite 直读层：`lib/sqlite_library.py`（由上游 `plugin.video.filteredmovies` `e1f368af` + 补丁 0001–0008 应用后得到最终源码，逐行审计；新增补丁 0009 修复）。
2. `script.dune-control` 的 Emby 回写读库：`emby_writeback.py`（`read_kodi_library`、`_table_columns`、`sync_once`）。
3. `dune-selftest.sh` 的 `MyVideos*.db` 只读统计。
4. Kodi 原生 Emby 补丁 `kodi-102-native-emby.patch` 的 `CVideoDatabase::PurgeOrphanedEmbyPaths` 及其中全部 SQL。
5. `kodi-fs-maintain.sh` 的 `sqlite3 integrity_check / wal_checkpoint / VACUUM` 维护链路与执行时机。

## 二、字段与 schema 核对（Kodi 21 / schema 131）

对照本机 Kodi 21.3 源码 `xbmc/video/VideoDatabase.cpp`（`CreateTables` / `CreateViews`）与 `xbmc/utils/DatabaseUtils.cpp` 的字段映射逐项核对：

| 媒体 | SQLite 视图/表 | 使用的字段 | 结论 |
|---|---|---|---|
| 电影 | `movie_view` | `idMovie`、`c00`、`c11`（runtime）、`c16`（originaltitle）、`premiered`、`rating`、`idSet`、`strSet`、`playCount`、`lastPlayed`、`dateAdded`、`resumeTimeInSeconds`、`totalTimeInSeconds`、`strPath`、`strFileName`、`isDefaultVersion` | 全部存在，字段语义与 Kodi `DatabaseUtils` 一致；`premiered` 为 TEXT，`CAST(... AS INTEGER)` 取年份正确 |
| 剧集 | `tvshow_view` | `idShow`、`c00`、`c05`（premiered）、`c09`（originaltitle）、`totalCount`、`watchedcount`、`dateAdded`、`lastPlayed`、`rating`、`strPath` | 全部存在；`tvshow_view` 无 `playCount`，SQLite 层按 `totalCount/watchedcount` 计算 1/0，引用无误 |
| 单集 | `episode_view` | `idEpisode`、`idFile`、`idShow`、`c00`、`c09`（runtime）、`c12`（season）、`c13`（episode）、`playCount`、`resumeTimeInSeconds`、`totalTimeInSeconds`、`strPath`、`strFileName` | 全部存在 |
| 电影合集 | `sets` | `idSet`、`strSet`、`strOverview`；统计子查询从 `movie_view` 取 `idSet`、`isDefaultVersion`、`premiered`、`rating`、`dateAdded`、`lastPlayed`、`playCount` | 全部存在 |
| 关联表 | `genre`/`genre_link`、`country`/`country_link`、`tag`/`tag_link` | `{field}_id`、`media_id`、`media_type`、`name` | 表名/列名与 Kodi schema 一致 |
| 图片 | `art` | `media_id`、`media_type`、`type`、`url`；`media_type` 取 `movie`/`tvshow`/`episode`/`set` | 与 Kodi `MediaType*` 常量一致（合集为 `set`） |
| 版本 | `version` | `idVersion` | `_VIDEO_SCHEMA={21:131,22:150}`，本机 Kodi 21.3 对应 `VideoDatabase.cpp` 返回 131，一致 |

`emby_writeback.py` 读取 `movie_view`/`episode_view`/`musicvideo_view`/`tvshow_view` 的 `id*`、`strFileName`、`strPath`、`playCount`、`resumeTimeInSeconds`、`totalTimeInSeconds` 均为 Kodi 21 实际列，并用 `PRAGMA table_info` 做缺列兼容。

## 三、SQL 注入审计结论

**未发现可利用的 SQL 注入。** 具体边界：

- FilteredMovies：
  - 所有筛选值（标题关键词、类型/地区/标签、年份/评分/时长区间）均通过 `?` 绑定参数传入，数值经 `float()` 转换；
  - 动态 SQL 片段只来自静态白名单：`_TABLES`/`_FIELDS`/`_TITLE`/`_LIST_METHODS`/`_TEXT_OPERATORS` 的固定键，表名、列名、排序方向（只区分 `descending` 与其它）、媒体类型（由请求 method 映射）不会直接接受外部字符串；
  - `_add_art`/`_add_genre_names` 的 `IN (...)` 占位符只按条目数量生成，值全部绑定；每批最多 500 条（501 个参数，低于 SQLite 999 参数限制）；
  - `movieid`/`tvshowid`/`season`/`LIMIT`/`OFFSET` 均绑定，`sqlite3.connect` 使用 `Path.as_uri()` + `mode=ro`，事务只执行 `BEGIN` 与只读 `SELECT`；未发现写库语句或 `PRAGMA` 拼接外部输入；
  - 发现并修复的问题并非 SQL 注入：`LIKE` 模式字符串直接拼接了用户值，`%`/`_` 被当作通配符（例如关键词输入 `%` 匹配全部影片）。已改为转义 `\`、`%`、`_` 并在 SQL 中显式 `ESCAPE '\'`。
- Emby 回写：视图名、ID 列和表达式来自静态元组与静态元组选出的列名白名单；`PRAGMA table_info({name})` 的 `name` 仅来自内部四个固定视图名；没有外部值拼入 SQL；数据库路径经 `urllib.parse.quote` 编码后作为只读 URI。无注入面。
- `dune-selftest.sh`：两条 `SELECT COUNT(*)` 为固定字面量 SQL，只读连接；`MyVideos*.db` 路径由固定 `/storage/.kodi/userdata/Database` glob 得到，无用户参数。`immutable=1` 仅在 `mode=ro` 因缺 WAL 写权限失败时用于自检统计的只读回退，不写库。
- Kodi 原生 Emby（补丁 102）：`PurgeOrphanedEmbyPaths` 的 SQL 均为固定语句，原 `DELETE FROM files WHERE idFile IN (" + fileIds + ")` 的 `fileIds` 来自上一查询的数据库文本列；虽然 `idFile` 为 integer primary key，仍改为 `get_asInt()` 后 `std::to_string()` 拼接，去除数据库字符串直拼 SQL 的形态。其余 102 补丁新增 SQL 均为固定语句。
- `kodi-fs-maintain.sh`：只执行固定 `PRAGMA integrity_check`、`PRAGMA wal_checkpoint(TRUNCATE)`、`VACUUM`，数据库路径来自固定目录 glob 并以 shell 引号保护；无动态拼接 SQL。

## 四、确认缺陷与修复

| # | 严重度 | 问题 | 根因 | 修复 |
|---|---|---|---|---|
| 1 | P1 数据完整性 | Kodi 视频库暂时读不到时可能把 Emby 远端收藏全部取消 | `emby_writeback.read_kodi_library()` 对 SQLite 打开/查询失败直接返回 `({}, {})`；`sync_once` 只对“文件不存在”判定 `library_ok=False`，把失败当成空库；`prepare_actions` 用空 `media` + 空收藏集合对比基线，生成所有基线收藏的 `favorite=false` 动作并回写 Emby；`db_path` 为空（未发现视频库）时也没有判为不可用 | 新增 `KodiLibraryReadError`，已存在库打不开/`PRAGMA`/视图查询失败一律抛错；`sync_once` 捕获后置 `library_ok=False` 跳过 `prepare_actions`，保留基线与离线队列；未发现 DB 路径（空串）同样置 `library_ok=False`；返回字典的 `last_error` 改为写回 `state["last_error"]`（`library_unavailable` 不再只落盘不返回） |
| 2 | P1 数据丢失风险 | Emby 孤儿清理可能误删多版本/花絮的视频库引用 | Kodi 21 多版本电影/花絮文件只在 `videoversion` 表关联到 `movie`，本身没有独立 `movie` 行；原 `PurgeOrphanedEmbyPaths` 只排除 `movie`/`episode`/`musicvideo` 主表引用，会把当前电影的非默认版本/花絮 `files` 行当孤儿删除（`delete_file` 触发器还会删其 art/streamdetails/bookmark/videoversion） | 补丁 102 的孤儿查询增加 `AND NOT EXISTS (SELECT 1 FROM videoversion vv JOIN movie vm ON vm.idMovie=vv.idMedia WHERE vv.idFile=files.idFile AND vv.media_type='movie')`；`DeleteMovie` 级联已先删除失效版本的 `videoversion` 行，因此失效文件仍可回收，有效多版本资产保留 |
| 3 | P2 筛选正确性 | FilteredMovies 标题关键词/文本筛选中的 `%`、`_` 被当成 SQL 通配符 | `_TEXT_OPERATORS` 直接 `pattern.format(value)` 拼 LIKE 模式；输入 `%` 返回全库、`_` 匹配任意单字符，且无 `ESCAPE` | 补丁 0009 新增 `_like_pattern()` 转义 `\`、`%`、`_`，`genre/country/tag` 与文本条件统一 `LIKE ? ESCAPE '\'` / `NOT LIKE ? ESCAPE '\'` |
| 4 | P2 排序契约 | SQLite 直读层请求 `sort.method="title"` 时按 ID 排序 | `_order_sql` 只查 `_FIELDS`，其中没有 `title`（标题列在 `_TITLE`），未命中后回退 `v.{id}` | 补丁 0009 在 `_order_sql` 增加 `title` 分支：`COALESCE(_TITLE[media], '') COLLATE NOCASE ASC/DESC` |
| 5 | P2 健壮性 | 非法过滤规则抛 `KeyError`/`ValueError` 逃出 SQLite 层 | `_read_once` 只把 `sqlite3.Error` 包装为 `SQLiteLibraryError`，未知字段/操作符、非法区间值/长度、错误参数类型未捕获；`LibraryAccess` 只捕获 `SQLiteLibraryError`，异常会继续冒泡并绕过 JSON-RPC 回退 | 补丁 0009 在 `_read_once` 捕获 `(KeyError, TypeError, ValueError)` 并转 `SQLiteLibraryError("Invalid library request: ...")`；`between` 校验必须为 2 个边界，触发 `LibraryAccess` 的 JSON-RPC 回退；现有调用方参数不变 |
| 6 | P2 并发/锁 | Kodi 正在启动/停止/重载时可能被维护脚本执行独占 VACUUM | `kodi-fs-maintain.sh` 仅把 `systemctl is-active kodi` 返回 `active` 当在线，`activating/reloading/deactivating/maintenance` 会进入完整 VACUUM/e4defrag 分支 | 在线保护改为 `case` 匹配 `active|activating|reloading|deactivating|maintenance`，这些状态只做 fstrim + 只读碎片评估，不执行 VACUUM/e4defrag |

### 已核查、无需改动或保留观察的项

- FilteredMovies `SQLiteLibrary._transaction`：`mode=ro` + `BEGIN` 保证只读快照并校验 `version`；`SQLiteLibraryError` 由 `LibraryAccess.read` 回退 JSON-RPC；锁重试最多 5 次、单次超时 1.5s（极端全锁时最长约 8.25s，UI 线程等待属既有设计，未改）。
- 查询缓存 `query_cache._signature` 已同时包含主库与 `-wal` 的 mtime_ns/size，WAL 提交后能失效缓存，未发现 SQLite 字段问题。
- `emby_writeback` 的 SQLite 访问未显式 `BEGIN` 事务，逐视图 `SELECT` 期间 Kodi 更新可能跨快照；读取错误现在会中止本轮基线比较，不会产生误回写，属可接受的短窗口观察项。
- `dune-selftest.sh` 的 SQLite URI 直接拼接固定 `/storage/.../MyVideos*.db` 路径，未做 URI 编码；CoreELEC 固定路径不含 `?`/`#`/`%`，当前无实际风险，本轮未改动 selftest 版本与脚本。
- `LIKE` 对 ASCII 大小写不敏感沿用原查询语义（Kodi JSON-RPC 兼容行为）；中文/全角字符按字节精确匹配。
- 原生 Emby 孤儿清理按 8 轮自底向上删除空 `path`（仅 `emby://%` 且无 files/tvshowlinkpath/子 path 引用）；深层路径超过 8 轮时由下一次同步继续清理，不影响正确性。

## 五、改动文件

- 新增 `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/patches/0009-filteredmovies-r240-sqlite-audit.patch`：`lib/sqlite_library.py` + `addon.xml` news。
- 修改 `packages/addons/script/dune-control/emby_writeback.py`：`KodiLibraryReadError`、已存在库读取失败抛错、空 DB 路径判不可用、返回 `state["last_error"]`。
- 修改 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`：`PurgeOrphanedEmbyPaths` 保护 `videoversion` 资产、`idFile` 数字转换后拼接（hunk 头同步为 `+94`，仍 23 个补丁）。
- 修改 `projects/Amlogic-ce/packages/mediacenter/kodi-fs-maintain/scripts/kodi-fs-maintain.sh`：在线状态范围扩展。
- 修改测试与门禁：`tools/filteredmovies-r199/test_r199.py`（LIKE 转义、`%`/`_`/SQL 注入字面值、标题排序、非法过滤异常）、`tools/dune-control-r207/test_p1.py`（损坏库抛错、库不可用不取消收藏）、`scripts/smoke-test-dune`（追加 R240 静态/文档门禁）。
- 文档：`docs/fix/R240_sqlite_audit_fix.md`、`docs/wb-followup-R240.md`、`README.md`、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta93`。

## 六、验证结果

- 修复前基线复现：新测试在未打 0009 的源码树上失败（关键词 `%` 返回全库、`_` 返回全库；SQL 注入字面值未按普通值处理）；在未改 `emby_writeback.py` 时新增测试失败（损坏库场景被当成正常库，`ok=True` 且收藏基线被改写）。
- `python3 tools/filteredmovies-r199/test_r199.py <0001–0009 应用树>`：PASS（含新增 `test_sqlite_like_escape_title_sort_and_invalid_filters`）。
- `python3 tools/dune-control-r207/test_p1.py`：15/15 PASS（含新增 `test_read_library_corrupt_db_raises`、`test_sync_once_library_unavailable_preserves_favorites`）。
- `bash scripts/verify-addon-filteredmovies --tarball /tmp/fm-audit/upstream.tar.gz`：PASS，sha256 一致，0001→0009 全部应用，addon 1.6.7，Python/XML 全家桶（含 black/mypy/pylint）、行为单测全部通过。
- 干净 Kodi 基线（`kodi-dune.tar.gz`，`e0614d7a…`）按序 `patch -p1 --fuzz=0 --batch` 应用 23 个补丁：23/23 成功，0 reject；修改后的 102 hunk（`+94`）同步后无偏移问题。
- SQLite 模拟验证 `PurgeOrphanedEmbyPaths` 孤儿查询：默认版本文件、非默认版本/花絮文件、剧集文件均保留，仅真正无引用的文件被选中。抽取补丁 102 修改后的 `PurgeOrphanedEmbyPaths` 做独立 stub `g++ -std=c++17 -fsyntax-only -Wall -Wextra` 与 `cppcheck --enable=warning,performance`：均通过。
- 两轮 `bash scripts/lint.sh -v`：均 `FAIL=0 SKIP=1`（Python 48 项 py_compile/pyflakes/flake8/pylint/black/mypy、Shell bash/dash/shellcheck、C cppcheck/clang-tidy/ASan+UBSan 8 组、kdk errors=0 warnings=0；唯一 SKIP 为本机缺 aarch64 交叉 ASan 工具链）。
- `bash scripts/verify-kdk --strict`：`errors=0 warnings=0 muted=0` PASS。
- 两轮 `DUNE_FM_TARBALL=/tmp/fm-audit/upstream.tar.gz bash scripts/smoke-test-dune`：均 `PASS=351 FAIL=0 SKIP=112`（SKIP 为无构建镜像/target 产物的镜像级判据；含 R240 新增门禁）。
- 限制：本机无 Kodi 运行进程、无完整 Kodi 构建树/compile_commands.json 与 aarch64 交叉工具链，未执行 Kodi 全量 C++ 编译与真机 SQLite 并发压测；`compile_check_all.sh` 按设计 SKIP，beta93 待 WB 重编 `kodi.bin`、重打 FilteredMovies 与 dune-control 后在真机核对（见 `docs/wb-followup-R240.md`）。

## 七、结论

- **SQL 注入：未发现可利用注入**；所有值参数化、动态标识符白名单化。已修复 LIKE 通配符语义问题并补 `ESCAPE`，新增 SQL 注入字面值回归测试。
- **字段：未发现字段名错误**；Kodi 21 schema 131 的 `movie_view`/`tvshow_view`/`episode_view`/`sets`/关联表字段核对一致。
- **数据完整性：修复 2 个 P1 级隐患**（库暂不可读时误清 Emby 收藏；Emby 孤儿清理误删多版本/花絮 `files` 引用），以及 4 个 P2 级正确性/健壮性/并发问题。