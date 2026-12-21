# R202 FilteredMovies SQLite genre 与混合/纪录片电视剧 playcount 修复报告

日期：2026-12-22  
源码提交：`fcb807a55c`（R202 源码；docs 提交在其后）  
目标版本：固件 `1.0.1R1beta72`、皮肤 `2.0.0~rc158`（本轮未改皮肤）、插件 `plugin.video.filteredmovies 1.6.7`  
关联：`docs/fix/R201_filteredmovies_bluray_background.md`、`docs/wb-followup-R201.md`、`docs/wb-followup-R202.md`

## 一、结论

在 R201 推送后继续交叉审计 FilteredMovies 与宿主皮肤，又发现并修复 2 个明确功能缺陷；本轮不涉及皮肤改动，`skin.bluray` 保持 `2.0.0~rc158`：

| # | 问题 | 根因 | 修复 |
|---|---|---|---|
| 1 | 默认 SQLite 直读模式下「演唱会」筛选页始终为空 | `resources/settings.xml` 的 `video_library_access` 默认 `sqlite`；`video_library.get_concert_items()` 请求 `genre` 属性并在本地严格判断 `len(genres) == 1 and genres[0] == "音乐"`；但 `sqlite_library._FIELDS["movie"]` 不含 `genre`，`_select_items()` 只为 `_FIELDS` 中声明的属性生成列，导致 SQLite 返回的每个条目都没有 `genre` 键，全部被过滤掉 | `lib/sqlite_library.py` 新增 `_add_genre_names()`：当 `props` 含 `genre` 且媒体为 movie/tvshow 时，按 500 条分批查 `genre_link JOIN genre` 填充 `item["genre"]` 列表；`get_concert_items()` 上游音乐类型筛选与本地严格单类型规则保持不变 |
| 2 | 「全部 / 纪录片」查询的电视剧缺少 `playcount` 属性 | `video_library.get_mixed_items()` 与 `get_documentary_items()` 的 `tv_props` 未包含 `playcount`，而本地 `sort_items_locally()` 的 `playcount` 分支依赖该键（缺失时按 0 处理），列表项的播放次数信息也不完整；`get_tvshow_items()` 已有该属性 | 两处 `tv_props` 均补入 `playcount`，与电影条目混合排序时电视剧不再被当成 0 播放 |

其余审查点（SQLite 查询/过滤字段、评分区间合并、进度缓存与 WAL 失效、全局背景落盘与重置、皮肤 Home 覆盖层、上下文菜单可见条件、Emby 增量同步衔接）未发现新的确定性缺陷。既有「高级设置指定非 SQLite 数据库时提示用户改选 JSON-RPC」的文案与行为保持原设计，不自动改写用户设置。

## 二、改动明细

- 新增 `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/patches/0006-filteredmovies-r202-sqlite-genre-tvplaycount.patch`（文本补丁，无二进制）：
  - `addon.xml`：版本 `1.6.6` → `1.6.7`，news 增加 1.6.7 条目（news 总长 555 字符 ≤1500）。
  - `lib/sqlite_library.py`：新增 `_add_genre_names(db, media, items, id_key)`，分批查询 `genre_link`/`genre` 并填充 `genre` 数组属性；在 `_select_items()` 的 `art` 处理后按需调用。
  - `lib/video_library.py`：`get_documentary_items()` 与 `get_mixed_items()` 的 `tv_props` 各补 `"playcount"`。
- 测试：
  - `tools/filteredmovies-r199/test_r199.py` 新增 `test_sqlite_concert_genre_filter()`：用真实 `sqlite3` 建 `movie_view`/`genre`/`genre_link`/`art` 表，验证纯「音乐」影片返回、「音乐+剧情」与纯「剧情」被排除。
  - 新增 `test_mixed_and_documentary_tvshow_playcount()`：验证混合/纪录片查询请求的 `VideoLibrary.GetTVShows` 属性包含 `playcount`，且本地热度排序中 `playcount=9` 的电视剧排在 `playcount=2` 的电影前。
- 门禁与发布说明：
  - `scripts/verify-addon-filteredmovies`：版本期望 `1.6.7`；R201 断言不再要求已被覆盖的旧 `version="1.6.6"` 字面量；新增 R202 静态断言（addon 版本与 news、`_add_genre_names`、`JOIN genre target`、`if "genre" in props`、两处 tv_props 的 `playcount`）。
  - `scripts/smoke-test-dune`：新增 30m R202 断言（0006 补丁、1.6.7、SQLite genre、`playcount`、两个单测、verify R202 标记）。
  - `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`：周期改 R192–R202，新增 R202 条目，更新 WB 文档列表与最新重编插件版本 1.6.7。

## 三、本机门禁结果（提交前实际复跑）

| 门禁 | 结果 |
|---|---|
| `bash scripts/verify-addon-filteredmovies --tarball /tmp/fm-upstream.tar.gz` | PASS：sha256 一致；0001→0006 零 fuzz 应用；addon `1.6.7`；15 个 py 语法 OK；R196/R198/R199/R200/R201/R202 静态断言 OK；R198/R199/R202 行为单测 OK（含真实 SQLite 演唱会筛选、混合/纪录片电视剧 playcount）；XML/Python 全家桶检查 OK；ADDON_PATH 校验 OK |
| `python3 tools/filteredmovies-r199/test_r199.py <插件树>` | PASS（评分区间、进度、WAL 缓存失效、全局背景、SQLite 演唱会筛选、电视剧 playcount） |
| `python3 tools/filteredmovies-r198/test_filter_window.py <插件树>` | PASS |
| `python3 tools/filteredmovies-r199/check_plugin.py <插件树>` | PASS：XML/strings/settings/kdk + pyflakes/flake8/pylint/black/mypy 全过；`kdk addon validate --strict` 0 errors/0 warnings |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1：Python 35 文件 py_compile/pyflakes/flake8/pylint/black/mypy 全过；Shell/C/kdk 全过；aarch64 交叉 ASan 工具未装 SKIP |
| `DUNE_FM_TARBALL=/tmp/fm-upstream.tar.gz bash scripts/smoke-test-dune` | PASS=312 FAIL=0 SKIP=112（无镜像/target，镜像级 SKIP） |
| `bash scripts/verify-kdk --strict` ×2 | 两次均 errors=0 warnings=0 muted=0 PASS |
| `python3 scripts/verify-skin-clean.py` | PASS（include 56、media 111、透明误用 0、版本一致） |
| `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过（xml 81 / info 129 / var 92 / include 545 / texture 467 / po 263 / localize 334［94 条已人工确认提示］/ version 1 / focus 201） |
| 全仓已跟踪文件解析 | 327 个 `.py` 全部按 Python 3.11 AST 解析通过；214 个 `.xml` 中 213 个良构，`config/addon/dummy.xml` 为上游预期 0 字节占位模板 |

## 四、文件清单

- `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/patches/0006-filteredmovies-r202-sqlite-genre-tvplaycount.patch`（新增）
- `tools/filteredmovies-r199/test_r199.py`
- `scripts/verify-addon-filteredmovies`
- `scripts/smoke-test-dune`
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`
- 文档：`docs/fix/R202_filteredmovies_sqlite_genre_tvplaycount.md`、`docs/wb-followup-R202.md`

## 五、仍需 WB / 真机闭环

1. WB 拉取最新 HEAD 后，补丁按序 `0001`→`0006` 应用；clean 重编 `kodi-addon-filteredmovies`（确认 `addon.xml` 为 `1.6.7`），重新打包/重编 beta72。皮肤 `skin.bluray` 本轮无改动，沿用 R201 的 `2.0.0~rc158`（若未编过 R201 仍需一并 clean 重编）。
2. 真机删除旧 overlay `/storage/.kodi/addons/plugin.video.filteredmovies` 后重启，在默认 `video_library_access=sqlite` 下验证「演唱会」筛选页能显示纯音乐类型影片、混合类型按规则排除，日志无 SQL 错误；在「全部 / 纪录片」验证电视剧条目播放次数与混合排序。
3. 回归 R198 原生搜索、R199 筛选页、R200 WAL 缓存、R201 全局背景；本机无交叉工具链、无 Kodi 进程与真机，未做编译和真机视觉/遥控验收。