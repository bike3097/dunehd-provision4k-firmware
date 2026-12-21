# WB 交接与构建回执：beta72 合入 R202（FilteredMovies SQLite genre + 混合/纪录片电视剧 playcount）

日期：2026-12-22  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉工具链、无 Kodi 进程、无真机）  
源码提交：`fcb807a55c` — `R202: FilteredMovies SQLite genre 与混合/纪录片电视剧 playcount 修复`（docs 提交在其后）  
目标版本：`1.0.1R1beta72`（皮肤 `2.0.0~rc158` 不变；插件 `plugin.video.filteredmovies 1.6.7`；dune-control `1.0.10`；dune-selftest `v5.2`）  
关联：`docs/wb-followup-R201.md`、`docs/fix/R202_filteredmovies_sqlite_genre_tvplaycount.md`  
说明：本单为最新交接单，**插件由 1.6.6 更新为 1.6.7，皮肤仍为 2.0.0~rc158**，覆盖 R201 交接单中的目标插件版本描述；R198–R201 其余验收项继续有效。

## 一、WB 需要做的事

1. 拉取 `coreelec-21-cpm` 最新 HEAD（含 R202 `fcb807a55c` 及其后 docs 提交）。
2. 确认补丁按序应用：`0001` → `0002` → `0003` → `0004` → `0005-filteredmovies-r201-bluray-background.patch` → `0006-filteredmovies-r202-sqlite-genre-tvplaycount.patch`。0006 仅改 `addon.xml`（1.6.6→1.6.7、news）、`lib/sqlite_library.py`（新增 `_add_genre_names` 填充 `genre` 属性）与 `lib/video_library.py`（两处 `tv_props` 补 `playcount`），文本补丁无二进制；上游 `PKG_VERSION`/`PKG_SHA256` 仍为 `e1f368afd1d55a0e9a9508497b9a0ccc90ce048d` / `d37a4f715873b111205b6d45c2540579e89979c88d13ecafa76a9bc56f99b04b`。
3. clean 重编 `kodi-addon-filteredmovies`，再重新打包/重编 beta72（此前按 R198–R201 编过的 beta72 也必须重做，确保带入 0006）。皮肤 `skin.bluray` 本轮未改，若构建树已经是 R201 的 `2.0.0~rc158` 可复用；未编过 R201 则按 R201 交接单一并 clean 重编皮肤。
4. 构建树校验：
   ```bash
   grep -n 'version="1.6.7"\|1.6.7: fetch genre names' <build>/plugin.video.filteredmovies/addon.xml
   grep -n '_add_genre_names\|JOIN genre target\|if "genre" in props' <build>/plugin.video.filteredmovies/lib/sqlite_library.py
   grep -n -B2 -A1 '"playcount"' <build>/plugin.video.filteredmovies/lib/video_library.py
   grep -n 'version="2.0.0~rc158"' <build>/skin.bluray/addon.xml
   grep -n 'String.IsEqual(Skin.String(bg_style),4)' <build>/skin.bluray/1080p/Home.xml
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

## 二、真机验收补充（在 R198–R201 验收项基础上）

1. 插件管理显示 `Filtered Movies 1.6.7`、皮肤 `2.0.0~rc158`。
2. 保持默认视频库访问方式 `sqlite`（插件设置未改为 JSON-RPC）：进入 FilteredMovies 的「演唱会」筛选页，确认仅带「音乐」类型的影片能显示，带「音乐+剧情」多类型的影片仍按严格单类型规则不进入演唱会列表；`kodi.log` 无 SQL 报错、列表不再全空。
3. 进入「全部」与「纪录片」模式：确认电视剧条目播放次数信息完整；首次无本地状态缓存或走默认热度排序时，电视剧不再因缺少 `playcount` 被当成 0 播放而排到所有电影之后；切换「最新上线/最新入库/最近观看/评分/随机」排序正常。
4. 回归 R201 全局背景菜单/落盘/重置与主界面覆盖层、R200 WAL 进度刷新、R199 筛选页计数与重置、R198 原生搜索；若数据库文件异常，确认仍按既有提示引导改用 JSON-RPC。

## 三、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | `fcb807a55c` — `R202: FilteredMovies SQLite genre 与混合/纪录片电视剧 playcount 修复`（docs 提交在其后） |
| 目标版本 / 皮肤 / 插件（开发侧已填） | 固件 `1.0.1R1beta72`；皮肤 `2.0.0~rc158`（本轮未改）；`plugin.video.filteredmovies 1.6.7`；dune-control `1.0.10`；dune-selftest `v5.2` |
| 本轮源文件变更（开发侧已填） | 新增 `patches/0006-filteredmovies-r202-sqlite-genre-tvplaycount.patch`（addon.xml 1.6.7 + sqlite_library.py `_add_genre_names` + video_library.py 两处 tv_props `playcount`）；`scripts/verify-addon-filteredmovies`、`scripts/smoke-test-dune`、`tools/filteredmovies-r199/test_r199.py`、`release-notes-1.0.1R1beta72`；文档两份。皮肤文件无变更 |
| 开发侧本地门禁（已填） | `verify-addon-filteredmovies --tarball /tmp/fm-upstream.tar.gz` PASS（0001→0006 零 fuzz、addon 1.6.7、15 py、R196→R202 断言、R198/R199/R202 单测含真实 SQLite 演唱会筛选与混合/纪录片电视剧 playcount、XML/Python 全家桶、ADDON_PATH）；`lint.sh -v` FAIL=0 SKIP=1（35 个 Python 全过）；smoke PASS=312 FAIL=0 SKIP=112；`verify-kdk --strict` ×2 `0/0/0` PASS；`verify-skin-clean.py` PASS；`skin_button_contract.py` PASS 78；`skin_audit.py` 全部通过（xml 81/info 129/var 92/include 545/texture 467/po 263/localize 334/version 1/focus 201）；327 个已跟踪 py AST 全通过，213/214 XML 良构（`config/addon/dummy.xml` 为预期 0 字节模板） |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| 0001–0006 补丁是否零 fuzz 应用（WB 填） | |
| 安装树插件版本 1.6.7 / `_add_genre_names` / 两处 `tv_props` `playcount` 校验（WB 填） | |
| 安装树皮肤版本 2.0.0~rc158 / `Home.xml` `bg_style,4` 覆盖层校验（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| `kodi.bin` 是否保留 R192/R197 重编产物 / 时间戳 / ABI 门禁（WB 填） | |
| `verify-addon-filteredmovies` PASS/FAIL（WB 填） | |
| `smoke-test-dune`（镜像级）PASS/FAIL/SKIP（WB 填） | |
| `lint.sh -v` FAIL/SKIP（WB 填） | |
| `verify-kdk --strict` / `verify-skin-clean.py` / `skin_button_contract.py` / `skin_audit.py`（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| 真机默认 SQLite 模式下「演唱会」筛选结果截图/日志（WB/用户填） | |
| 真机「全部/纪录片」电视剧播放次数与混合热度排序截图/日志（WB/用户填） | |
| R198–R201 回归（原生搜索、筛选页、WAL 缓存、全局背景）结论（WB/用户填） | |
| 站点/更新日志/selftest.txt SHA 同步结果（WB 填） | |
| 真机 R202 验收结论（WB/用户填） | |

## 四、限制说明（不虚报）

- 本机 VM 无 CoreELEC 交叉工具链、无 Kodi 正式构建树、无真机；未生成固件镜像、未运行 Kodi 进程、未做真机视觉/遥控验收。
- SQLite `genre` 修复由真实 `sqlite3` 临时库单测验证（建 `movie_view`/`genre`/`genre_link`/`art` 表并执行插件实际 SQL），未在真实 Kodi 视频库文件上跑；混合/纪录片 `playcount` 由 JSON-RPC 打桩请求与本地排序单测验证；真实 Emby 库数据与遥控界面需 WB 重编插件 1.6.7 后真机复核。
- `verify-addon-filteredmovies` 使用已校验 SHA-256 的 `/tmp/fm-upstream.tar.gz` 跑通，构建机请传入实际上游源码包路径。
- R201 报告/WB 单中“插件 1.6.6”为当时历史状态；以本单插件 1.6.7、皮肤 rc158 为准。