# WB 交接与构建回执：beta72 合入 R201（FilteredMovies 全局背景适配 skin.bluray + 主界面自定义壁纸覆盖）

日期：2026-12-22  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉工具链、无 Kodi 进程、无真机）  
源码提交：`c58f0cb4b8` — `R201: FilteredMovies 全局背景适配 skin.bluray 与主界面自定义壁纸覆盖`（docs 提交在其后）  
目标版本：`1.0.1R1beta72`（皮肤 `2.0.0~rc158`；插件 `plugin.video.filteredmovies 1.6.6`；dune-control `1.0.10`；dune-selftest `v5.2`）  
关联：`docs/wb-followup-R200.md`、`docs/fix/R201_filteredmovies_bluray_background.md`  
说明：本单为最新交接单，**皮肤由 rc157 更新为 rc158、插件由 1.6.5 更新为 1.6.6**，覆盖 R200 交接单中的目标版本描述；R198–R200 其余验收项继续有效。

## 一、WB 需要做的事

1. 拉取 `coreelec-21-cpm` 最新 HEAD（含 R201 `c58f0cb4b8` 及其后 docs 提交）。
2. 确认补丁按序应用：`0001` → `0002` → `0003` → `0004` → `0005-filteredmovies-r201-bluray-background.patch`。0005 仅改 `addon.xml`（1.6.5→1.6.6、上下文菜单 visible 允许 `skin.bluray`、news）与 `lib/default_entry.py`（skin.bluray 背景保存/重置），文本补丁无二进制；上游 `PKG_VERSION`/`PKG_SHA256` 仍为 `e1f368afd1d55a0e9a9508497b9a0ccc90ce048d` / `d37a4f715873b111205b6d45c2540579e89979c88d13ecafa76a9bc56f99b04b`。
3. clean 重编 `kodi-addon-filteredmovies` 与 `skin.bluray`，再重新打包/重编 beta72（此前按 R198/R199/R200 编过的 beta72 也必须重做，确保带入 0005 与 rc158 皮肤）。
4. 构建树校验：
   ```bash
   grep -n 'version="1.6.6"\|skin.bluray' <build>/plugin.video.filteredmovies/addon.xml
   grep -n '_save_bluray_background\|bluray_custom.jpg\|bluray_menu_bg.jpg\|Skin.SetString(bg_style,4)' <build>/plugin.video.filteredmovies/lib/default_entry.py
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

## 二、真机验收补充（在 R198/R199/R200 验收项基础上）

1. 插件管理显示 `Filtered Movies 1.6.6`、皮肤 `2.0.0~rc158`。
2. 进入任意有 fanart 的影片详情页（或影片列表项）打开上下文菜单（长按菜单/「更多」），确认「设为全局背景」可见（此前在 skin.bluray 被 visible 条件隐藏）。
3. 对本地影片与 Emby 影片各执行一次「设为全局背景」：确认 `kodi.log` 无 `Unable to save skin.bluray custom background` 错误，`/storage/.kodi/userdata/bluray_custom.jpg` 与 `/storage/.kodi/userdata/bluray_menu_bg.jpg` 生成且非空；回到主界面确认显示该自定义壁纸，左右切换底部板块（影片/剧集/音乐/图片/网络/设置/收藏）及重进主界面时不再被七图联动覆盖；进入其他窗口（筛选页/设置等）确认菜单全局背景同步为自定义图。
4. 执行「重置背景」：OPPO 主题（`ui.theme=1`）应恢复 `bg_style=1`、`menu.bg_theme=1`（雪山/蓝默认）；经典黑金主题（`ui.theme=0` 或未设置）恢复 `bg_style=0`、`menu.bg_theme=0`；主界面恢复七图联动随板块切换，其他页面恢复默认菜单背景。
5. 回归 R198 原生搜索、R199 筛选页计数/重置/浮层背景、R200 WAL 进度刷新；若背景图片 URL 下载失败（断网/403），插件应提示错误而非写入空文件，日志便于定位。

## 三、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | `c58f0cb4b8` — `R201: FilteredMovies 全局背景适配 skin.bluray 与主界面自定义壁纸覆盖`（docs 提交在其后） |
| 目标版本 / 皮肤 / 插件（开发侧已填） | 固件 `1.0.1R1beta72`；皮肤 `2.0.0~rc158`；`plugin.video.filteredmovies 1.6.6`；dune-control `1.0.10`；dune-selftest `v5.2` |
| 本轮源文件变更（开发侧已填） | 新增 `patches/0005-filteredmovies-r201-bluray-background.patch`（addon.xml 1.6.6 + skin.bluray 菜单可见 + default_entry.py 背景保存/重置）；`kodi-theme-bluray/files/1080p/Home.xml` 自定义壁纸覆盖层；皮肤 `files/addon.xml`/`files/changelog.txt`/`package.mk` 升至 rc158；`scripts/verify-addon-filteredmovies`、`scripts/smoke-test-dune`、`tools/filteredmovies-r199/test_r199.py`、`release-notes-1.0.1R1beta72`；文档两份 |
| 开发侧本地门禁（已填） | `verify-addon-filteredmovies --tarball /tmp/fm-upstream.tar.gz` PASS（0001→0005 零 fuzz、addon 1.6.6、15 py、R196→R201 断言、R198/R199/R201 单测含背景落盘重置、XML/Python 全家桶、ADDON_PATH）；`lint.sh -v` FAIL=0 SKIP=1（35 个 Python 全过）；smoke PASS=311 FAIL=0 SKIP=112；`verify-kdk --strict` ×2 `0/0/0` PASS；`verify-skin-clean.py` PASS；`skin_button_contract.py` PASS 78；`skin_audit.py` 全部通过；327 个已跟踪 py AST 全通过，213/214 XML 良构（`config/addon/dummy.xml` 为预期 0 字节模板） |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| 0001/0002/0003/0004/0005 补丁是否零 fuzz 应用（WB 填） | |
| 安装树插件版本 1.6.6 / `skin.bluray` 可见条件 / `_save_bluray_background` 校验（WB 填） | |
| 安装树皮肤版本 2.0.0~rc158 / `Home.xml` `bg_style,4` 覆盖层校验（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| `kodi.bin` 是否保留 R192/R197 重编产物 / 时间戳 / ABI 门禁（WB 填） | |
| `verify-addon-filteredmovies` PASS/FAIL（WB 填） | |
| `smoke-test-dune`（镜像级）PASS/FAIL/SKIP（WB 填） | |
| `lint.sh -v` FAIL/SKIP（WB 填） | |
| `verify-kdk --strict` / `verify-skin-clean.py` / `skin_button_contract.py` / `skin_audit.py`（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| 真机「设为全局背景」菜单可见截图/日志（WB/用户填） | |
| 真机自定义壁纸落盘路径/文件大小、主界面切板块不被覆盖、其他页面同步截图/日志（WB/用户填） | |
| 真机重置背景后 OPPO/经典主题恢复默认截图/日志（WB/用户填） | |
| R198/R199/R200 回归（原生搜索、筛选页计数/重置/浮层背景、WAL 进度刷新）结论（WB/用户填） | |
| 站点/更新日志/selftest.txt SHA 同步结果（WB 填） | |
| 真机 R201 验收结论（WB/用户填） | |

## 四、限制说明（不虚报）

- 本机 VM 无 CoreELEC 交叉工具链、无 Kodi 正式构建树、无真机；未生成固件镜像、未运行 Kodi 进程、未做真机视觉/遥控验收。
- 背景保存/重置逻辑由打桩单测（本地 fanart 写入两份目标文件 + `Skin.SetString` 命令断言）与静态断言验证；URL 下载路径仅做了代码审查与异常处理，真实 Emby 远程图片下载、淡入淡出覆盖层视觉效果及重置后主题默认背景需 WB 重编 rc158 皮肤与 1.6.6 插件后真机复核。
- `verify-addon-filteredmovies` 使用已校验 SHA-256 的 `/tmp/fm-upstream.tar.gz` 跑通，构建机请传入实际上游源码包路径。
- R200 报告/WB 单中“皮肤 rc157、插件 1.6.5”为当时历史状态；以本单 rc158/1.6.6 为准。
