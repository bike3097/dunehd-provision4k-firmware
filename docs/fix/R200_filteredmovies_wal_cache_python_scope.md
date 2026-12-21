# R200 FilteredMovies XML/Python 全家桶复查修复与 WAL 缓存修复报告

日期：2026-12-22  
源码提交：`1a84aafaa9`（R200；docs 提交在其后）  
目标版本：固件 `1.0.1R1beta72`、皮肤 `2.0.0~rc157`、插件 `plugin.video.filteredmovies 1.6.5`  
关联：`docs/fix/R199_filteredmovies_full_audit_opt.md`、`docs/wb-followup-R199.md`、`docs/wb-followup-R200.md`

## 一、结论

本轮对 FilteredMovies 插件、宿主皮肤与仓库自研 Python/XML 再次做 XML 全家桶 + Python 全家桶复查，发现并修复 3 类问题：

1. **SQLite WAL 缓存失效盲区（真实行为缺陷）**：R199 的聚合进度缓存只跟踪主数据库文件 `st_mtime_ns/st_size`。Kodi 数据库若运行在 WAL 模式，提交先写入 `-wal` 侧车文件，主库在 checkpoint 前不变化，会导致进度缓存最坏延迟 TTL 30 秒。现已把 `-wal` 的 mtime/size 纳入缓存签名，WAL 提交立即失效；同时缓存临时文件按 `pid + thread id` 隔离，避免并发刷新互相覆盖同一 `.tmp` 文件。
2. **Python 检查范围遗漏**：`lint-scope.txt` 未登记 `CoreELEC-settings/scripts/patch-r195-release-hint.py`（此前漏检但实际全过），也未纳入 R198/R199 两个行为单测工具。本轮补齐登记，并按 pyflakes/flake8/pylint/black/mypy 全套清理两个测试脚本（导入拆分、重复赋值去除、未用参数改名、类型注解与定向 lint 注释，不改变测试逻辑）。
3. **XML 复查**：全仓 214 个已跟踪 XML 中 213 个良构解析通过，唯一失败 `config/addon/dummy.xml` 为上游 `a64fa13868` 的 0 字节占位模板（预期）；宿主皮肤 81 个 XML 经 `skin_audit.py` 全通过（localize 94 条为已人工确认的内核字符串提示）；插件补丁树经 `check_plugin.py` 的 8 XML/5 窗口/4 字体/35 字符串/83 Home 属性/贴图引用/kdk addon validate --strict 全通过。

## 二、改动明细

- 新增补丁 `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/patches/0004-filteredmovies-r200-wal-query-cache.patch`（`addon.xml` 1.6.4→1.6.5 + `news`，`lib/query_cache.py`）：
  - `_signature(access)`：在 SQLite 主库 mtime/size 之后追加 `{sqlite_path}-wal` 的 mtime/size（不存在记 `sqlite-wal-none`），WAL 提交/截断/checkpoint 均改变签名并触发重建。
  - `_cache_path(name, signature)` 直接使用已计算的签名，避免同一调用内两次 stat 造成路径与载荷签名不一致。
  - 缓存临时文件由固定 `name.tmp` 改为 `name.<pid>.<thread_id>.tmp`，`os.replace` 原子替换；异常/残留仍由 `_prune()` 600 秒清理。
- `tools/filteredmovies-r199/test_r199.py`：新增 `test_sqlite_wal_invalidates_cache()`，验证 `-wal` mtime 变化与 size 变化都会使进度缓存重建；清理 lint 问题。
- `tools/filteredmovies-r198/test_filter_window.py`：拆分单行多 import、去除未用 `FILTER_MAP` 与重复 `Addon` 赋值、清理未用参数与类型注解、局部 protected-access 注释；行为断言不变。
- `scripts/lint-scope.txt`：新增 3 条 `py:` 登记（`patch-r195-release-hint.py`、`tools/filteredmovies-r198/test_filter_window.py`、`tools/filteredmovies-r199/test_r199.py`），Python 检查范围 32→35 个文件。
- `scripts/verify-addon-filteredmovies`：版本期望更新为 `1.6.5`；R199 断言移除旧版本号硬编码；新增 `patch_applied >= 4` 的 R200 断言（版本/news、`sqlite-wal`、`threading.get_ident()`、去固定 `.tmp`）。
- `scripts/smoke-test-dune`：新增 R200 补丁/verify/单测/检查范围登记断言。
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`：补充 R200 条目，标题周期改 `R192–R200`。

## 三、本机门禁结果（提交前实际复跑）

| 门禁 | 结果 |
|---|---|
| `bash scripts/verify-addon-filteredmovies --tarball /tmp/fm-upstream.tar.gz` | PASS：sha256 一致；0001→0002→0003→0004 零 fuzz 应用；addon `1.6.5`；15 个 py 语法 OK；R196/R198/R199/R200 静态断言 OK；R198/R199 行为单测（含 WAL 失效）OK；XML/Python 全家桶检查 OK |
| `python3 tools/filteredmovies-r199/test_r199.py /tmp/fm-r199-full` | PASS（评分区间、混合/纪录片进度、SQLite mtime + WAL 缓存失效、set 进度缓存） |
| `python3 tools/filteredmovies-r198/test_filter_window.py /tmp/fm-r199-full` | PASS |
| `python3 tools/filteredmovies-r199/check_plugin.py <插件树>` | PASS：8 XML/5 窗口/4 字体/35 字符串/83 Home 属性/15 py；pyflakes/flake8/pylint/black/mypy 全过；`kdk addon validate --strict` 0 errors/0 warnings |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1：Python 35 个文件 py_compile/pyflakes/flake8/pylint/black/mypy 全过；Shell/C/kdk 全过；aarch64 交叉 ASan 工具未装 SKIP |
| `DUNE_FM_TARBALL=/tmp/fm-upstream.tar.gz bash scripts/smoke-test-dune` | PASS=310 FAIL=0 SKIP=112（无镜像/target，镜像级 SKIP） |
| `bash scripts/verify-kdk --strict` ×2 | 两次均 errors=0 warnings=0 muted=0 PASS |
| `python3 scripts/verify-skin-clean.py` | PASS（include 56、media 111、透明误用 0、版本一致） |
| `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过（xml 81 / info 129 / var 92 / include 545 / texture 461 / po 263 / localize 334［94 条已人工确认提示］/ version 1 / focus 201） |
| 全仓已跟踪文件解析 | 327 个 `.py` 全部按 Python 3.11 AST 解析通过；214 个 `.xml` 中 213 个良构，`config/addon/dummy.xml` 为预期 0 字节模板 |

## 四、文件清单

- `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/patches/0004-filteredmovies-r200-wal-query-cache.patch`（新增）
- `scripts/lint-scope.txt`、`scripts/verify-addon-filteredmovies`、`scripts/smoke-test-dune`
- `tools/filteredmovies-r198/test_filter_window.py`、`tools/filteredmovies-r199/test_r199.py`
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`
- 文档：`docs/fix/R200_filteredmovies_wal_cache_python_scope.md`、`docs/wb-followup-R200.md`

## 五、仍需 WB / 真机闭环

1. WB 拉取最新源码后需按 0001→0002→0003→0004 顺序应用补丁，clean 重编 `kodi-addon-filteredmovies` 并以 `addon.xml` 版本 `1.6.5` 为准（若此前已按 R198/R199 编过 beta72，需重新打包/重编带入 R200；皮肤仍为 rc157）。
2. 真机删除旧 overlay `/storage/.kodi/addons/plugin.video.filteredmovies` 后重启，复核：播放一集停止后回筛选页进度应及时刷新（WAL 模式无需等 30 秒）、筛选页计数/重置高亮、浮层背景透明度/圆角与 R198 原生搜索回归。
3. 本机未交叉编译镜像、未运行 Kodi 进程、未做真机验证，以上由 WB 完成并回填 `docs/wb-followup-R200.md` 回执。