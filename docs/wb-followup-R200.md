# WB 交接与构建回执：beta72 合入 R200（FilteredMovies WAL 缓存修复 + Python 检查范围补齐）

日期：2026-12-22  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉工具链、无 Kodi 进程、无真机）  
源码提交：`1a84aafaa9` — `R200: FilteredMovies WAL 缓存失效修复与 Python 检查范围补齐`（docs 提交在其后）  
目标版本：`1.0.1R1beta72`（皮肤 `2.0.0~rc157` 不变；插件 `plugin.video.filteredmovies 1.6.5`；dune-control `1.0.10`；dune-selftest `v5.2`）  
关联：`docs/wb-followup-R199.md`、`docs/fix/R200_filteredmovies_wal_cache_python_scope.md`

## 一、WB 需要做的事

1. 拉取 `coreelec-21-cpm` 最新 HEAD（含 R200 `1a84aafaa9` 及其后 docs 提交）。R199 交接单 `docs/wb-followup-R199.md` 的构建与真机验收项继续有效，**插件目标版本由 1.6.4 更新为 1.6.5**。
2. 确认补丁按序应用：`0001` → `0002` → `0003` → `0004-filteredmovies-r200-wal-query-cache.patch`。0004 仅改 `addon.xml` 与 `lib/query_cache.py`（文本补丁），无新增二进制；上游 `PKG_VERSION`/`PKG_SHA256` 仍为 `e1f368afd1d55a0e9a9508497b9a0ccc90ce048d` / `d37a4f715873b111205b6d45c2540579e89979c88d13ecafa76a9bc56f99b04b`。
3. clean 重编 `kodi-addon-filteredmovies` 并重新打包/重编 beta72（若此前已按 R198/R199 编过 beta72 也必须重做，确保带入 0004）；皮肤仍为 `2.0.0~rc157`，无需改动。
4. 构建树校验：
   ```bash
   grep -n 'version="1.6.5"' <build>/plugin.video.filteredmovies/addon.xml
   grep -n 'sqlite-wal\|threading.get_ident()' <build>/plugin.video.filteredmovies/lib/query_cache.py
   test ! -e <build>/plugin.video.filteredmovies/.github
   test ! -e <build>/plugin.video.filteredmovies/dev
   ```
5. 构建后门禁（任一 FAIL 阻断发布）：
   ```bash
   DUNE_FM_TARBALL=<kodi-addon-filteredmovies-源码包.tar.gz> bash scripts/verify-addon-filteredmovies
   DUNE_FM_TARBALL=<kodi-addon-filteredmovies-源码包.tar.gz> bash scripts/smoke-test-dune
   bash scripts/lint.sh -v
   bash scripts/verify-kdk --strict
   python3 scripts/verify-skin-clean.py
   python3 scripts/skin_button_contract.py
   python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray
   ```
6. 真机删除旧 overlay `/storage/.kodi/addons/plugin.video.filteredmovies` 后重启，抓取 `/storage/.kodi/temp/kodi.log` 脱敏回传。

## 二、真机验收补充（在 R198/R199 验收项基础上）

1. 插件管理显示 `Filtered Movies 1.6.5`、皮肤 `2.0.0~rc157`。
2. 播放一集并停止/看完（制造 SQLite 进度变更），立即返回「全部」或「纪录片」筛选页刷新：剧集进度条应及时更新，不出现最长 30 秒缓存旧进度。
3. 连续快速切换筛选条件/刷新页面，`kodi.log` 不应出现 `query_cache` 写入告警或临时文件冲突；缓存目录无残留 `.tmp` 影响功能。
4. 回归 R199 的评分边界、结果计数、重置高亮、1113/1115/1116 浮层背景透明度/圆角、全局背景上下文菜单与 R198 原生搜索/无 T9；如有异常请附完整日志和操作步骤。

## 三、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | `1a84aafaa9` — `R200: FilteredMovies WAL 缓存失效修复与 Python 检查范围补齐`（docs 提交在其后） |
| 目标版本 / 皮肤 / 插件（开发侧已填） | 固件 `1.0.1R1beta72`；皮肤 `2.0.0~rc157`；`plugin.video.filteredmovies 1.6.5`；dune-control `1.0.10`；dune-selftest `v5.2` |
| 本轮源文件变更（开发侧已填） | 新增 `patches/0004-filteredmovies-r200-wal-query-cache.patch`（`addon.xml` 1.6.5 + `lib/query_cache.py` WAL 签名/并发临时文件）；`scripts/lint-scope.txt`（+3 个 Python 文件，32→35）；`scripts/verify-addon-filteredmovies`、`scripts/smoke-test-dune`、`tools/filteredmovies-r198/test_filter_window.py`、`tools/filteredmovies-r199/test_r199.py`、`release-notes-1.0.1R1beta72`；文档两份 |
| 开发侧本地门禁（已填） | `verify-addon-filteredmovies --tarball /tmp/fm-upstream.tar.gz` PASS（0001→0004 零 fuzz、addon 1.6.5、15 py、R196→R200 断言、R198/R199 单测含 WAL 失效、XML/Python 全家桶、ADDON_PATH）；`lint.sh -v` FAIL=0 SKIP=1（35 个 Python 全过）；smoke PASS=310 FAIL=0 SKIP=112；`verify-kdk --strict` ×2 `0/0/0` PASS；`verify-skin-clean.py` PASS；`skin_button_contract.py` PASS 78；`skin_audit.py` 全部通过；327 个已跟踪 py AST 全通过，213/214 XML 良构（`config/addon/dummy.xml` 为预期 0 字节模板） |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| 0001/0002/0003/0004 补丁是否零 fuzz 应用（WB 填） | |
| 安装树插件版本 1.6.5 / `sqlite-wal`+`threading.get_ident()` 校验（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| `kodi.bin` 是否保留 R192/R197 重编产物 / 时间戳 / ABI 门禁（WB 填） | |
| `verify-addon-filteredmovies` PASS/FAIL（WB 填） | |
| `smoke-test-dune`（镜像级）PASS/FAIL/SKIP（WB 填） | |
| `lint.sh -v` FAIL/SKIP（WB 填） | |
| `verify-kdk --strict` / `verify-skin-clean.py` / `skin_button_contract.py` / `skin_audit.py`（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| 真机停止播放后立即返回筛选页进度刷新截图/日志（WB/用户填） | |
| 真机快速切换筛选无缓存告警/`.tmp` 残留截图/日志（WB/用户填） | |
| R198/R199 回归（原生搜索/无 T9、评分边界、计数与重置高亮、浮层背景、上下文菜单）结论（WB/用户填） | |
| 站点/更新日志/selftest.txt SHA 同步结果（WB 填） | |
| 真机 R200 验收结论（WB/用户填） | |

## 四、限制说明（不虚报）

- 本机 VM 无 CoreELEC 交叉工具链、无 Kodi 正式构建树、无真机；未生成固件镜像、未运行 Kodi 进程、未做真机视觉/遥控验收。
- WAL 缓存失效由打桩单测（写入 `-wal` 侧车文件并改变 mtime/size）与静态断言验证；真实 Kodi 数据库日志模式与真机刷新时效需 WB 重编后在设备上复核。
- `verify-addon-filteredmovies` 使用已校验 SHA-256 的 `/tmp/fm-upstream.tar.gz` 跑通，构建机请传入实际上游源码包路径。