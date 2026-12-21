# R201 FilteredMovies 全局背景适配 skin.bluray 与主界面自定义壁纸修复报告

日期：2026-12-22  
源码提交：`c58f0cb4b8`（R201 源码；docs 提交在其后）  
目标版本：固件 `1.0.1R1beta72`、皮肤 `2.0.0~rc158`、插件 `plugin.video.filteredmovies 1.6.6`  
关联：`docs/fix/R200_filteredmovies_wal_cache_python_scope.md`、`docs/wb-followup-R200.md`、`docs/wb-followup-R201.md`

## 一、结论

在 R200 之后继续对插件与宿主皮肤做交叉审计，发现并修复 2 个真实功能缺陷 + 1 个宿主皮肤配套缺口：

1. **「设为全局背景」上下文菜单在宿主皮肤永不显示**：FilteredMovies `addon.xml` 的 `kodi.context.item` 可见条件只允许 `MFG.SkinID == skin.cpm.estuary.search`，而本固件宿主皮肤是 `skin.bluray`，服务写入的 `MFG.SkinID` 也是 `skin.bluray`，导致详情页上下文菜单永远被隐藏。现同时允许 `skin.bluray` 与 `skin.cpm.estuary.search`，插件版本 1.6.6。
2. **全局背景落盘对宿主皮肤无效**：`lib/default_entry.py::set_home_background()` 只写 `Skin.SetString(CustomHomeBackground,...)`，但 `skin.bluray` 完全不读取该属性，实际背景由 `bg_style`（4=自定义 `special://profile/bluray_custom.jpg`）与 `menu.bg_theme`（2=自定义 `special://profile/bluray_menu_bg.jpg`）控制。现对 `skin.bluray`：把当前 fanart（本地路径或 URL）保存为 `userdata/bluray_custom.jpg` 与 `bluray_menu_bg.jpg`，设置 `bg_style=4` 与 `menu.bg_theme=2`；重置时按当前 `ui.theme` 恢复默认（OPPO=1/1，经典=0/0），同时清理 `CustomHomeBackground` 兼容旧皮肤。
3. **主界面七图联动会覆盖自定义壁纸**：`Home.xml` 在默认背景之后又叠加 7 张随底部导航板块切换的 `bg_oppo_1..7.jpg`，即使 `bg_style=4` 也会被覆盖。现新增全屏覆盖层（`String.IsEqual(Skin.String(bg_style),4)` 时使用 `$VAR[BgTextureVar]`），只在显式选择自定义壁纸时盖住七图；其余风格（0–3）保持七图随板块切换不变。皮肤版本 `2.0.0~rc157` → `2.0.0~rc158`，同步 `package.mk`、`addon.xml`、`changelog.txt` 与 news（裁剪最旧条目，保持 1453 字符 ≤1500）。

## 二、改动明细

- 新增 `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/patches/0005-filteredmovies-r201-bluray-background.patch`：
  - `addon.xml`：版本 `1.6.5` → `1.6.6`，news 增加 1.6.6；上下文菜单 `<visible>` 改为 `!String.IsEmpty(ListItem.Art(fanart)) + [String.IsEqual(Window(home).Property(MFG.SkinID),skin.bluray) | String.IsEqual(Window(home).Property(MFG.SkinID),skin.cpm.estuary.search)]`。
  - `lib/default_entry.py`：新增 `_is_bluray_skin()`、`_save_bluray_background()`（URL 15s 超时下载或本地复制到唯一临时文件，校验非空后写入 `special://profile/bluray_custom.jpg` 与 `bluray_menu_bg.jpg`，失败记录 ERROR 日志并提示）；`set_home_background()` 按皮肤分流，`skin.bluray` 走 `bg_style=4`/`menu.bg_theme=2`，重置按 `ui.theme` 选择 `1` 或 `0`。
- 宿主皮肤 `packages/mediacenter/kodi-theme-bluray`：
  - `files/1080p/Home.xml`：七张板块背景之后新增全屏 `image` 覆盖层（`bg_style=4` 时显示 `$VAR[BgTextureVar]`，含 300ms 淡入淡出）。
  - `package.mk`、`files/addon.xml`（版本与 rc158 news）、`files/changelog.txt` 版本 `2.0.0~rc158`。
- 测试与门禁：
  - `tools/filteredmovies-r199/test_r199.py`：`fake_translate_path` 对绝对路径按真实行为原样返回；新增 `test_bluray_home_background()`，验证本地 fanart 写入两份自定义背景文件、`bg_style=4`/`menu.bg_theme=2` 设置以及重置写 `bg_style=0`/`menu.bg_theme=0`；清理 pylint 未用参数。
  - `scripts/verify-addon-filteredmovies`：版本期望 1.6.6；R200 断言不再要求已被 R201 覆盖的旧 `version="1.6.5"` 字面量，保留 1.6.5 news 与 WAL 代码断言；新增 R201 静态断言（skin.bluray、背景文件与设置命令）。
  - `scripts/smoke-test-dune`：皮肤版本期望与负向夹具同步 `2.0.0~rc158`；新增 30l R201 断言（0005 补丁、版本 1.6.6、`skin.bluray`、`bluray_custom.jpg`、`bg_style,4`、Home 覆盖层、测试与 verify 标记）。
  - `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`：标题周期改 R192–R201、皮肤 rc158；补充 R201 条目、WB 交接文档列表与真机验收项；明确最新需 clean 重编插件 1.6.6 与皮肤 rc158。

## 三、本机门禁结果（提交前实际复跑）

| 门禁 | 结果 |
|---|---|
| `bash scripts/verify-addon-filteredmovies --tarball /tmp/fm-upstream.tar.gz` | PASS：sha256 一致；0001→0002→0003→0004→0005 零 fuzz 应用；addon `1.6.6`；15 个 py 语法 OK；R196/R198/R199/R200/R201 静态断言 OK；R198/R199/R201 行为单测 OK；XML/Python 全家桶检查 OK |
| `python3 tools/filteredmovies-r199/test_r199.py /tmp/fm-r199-full` | PASS（评分区间、进度、SQLite WAL 缓存失效、全局背景落盘/重置） |
| `python3 tools/filteredmovies-r198/test_filter_window.py /tmp/fm-r199-full` | PASS |
| `python3 tools/filteredmovies-r199/check_plugin.py <插件树>` | PASS：8 XML/5 窗口/4 字体/35 字符串/83 Home 属性/15 py；pyflakes/flake8/pylint/black/mypy 全过；`kdk addon validate --strict` 0 errors/0 warnings |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1：Python 35 文件 py_compile/pyflakes/flake8/pylint/black/mypy 全过；Shell/C/kdk 全过；aarch64 交叉 ASan 工具未装 SKIP |
| `DUNE_FM_TARBALL=/tmp/fm-upstream.tar.gz bash scripts/smoke-test-dune` | PASS=311 FAIL=0 SKIP=112（无镜像/target，镜像级 SKIP） |
| `bash scripts/verify-kdk --strict` ×2 | 两次均 errors=0 warnings=0 muted=0 PASS |
| `python3 scripts/verify-skin-clean.py` | PASS（include 56、media 111、透明误用 0、版本一致） |
| `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过（xml 81 / info 129 / var 92 / include 545 / texture 461 / po 263 / localize 334［94 条已人工确认提示］/ version 1 / focus 201） |
| 全仓已跟踪文件解析 | 327 个 `.py` 全部按 Python 3.11 AST 解析通过；214 个 `.xml` 中 213 个良构，`config/addon/dummy.xml` 为上游预期 0 字节占位模板 |

## 四、文件清单

- `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/patches/0005-filteredmovies-r201-bluray-background.patch`（新增）
- `packages/mediacenter/kodi-theme-bluray/files/1080p/Home.xml`
- `packages/mediacenter/kodi-theme-bluray/files/addon.xml`
- `packages/mediacenter/kodi-theme-bluray/files/changelog.txt`
- `packages/mediacenter/kodi-theme-bluray/package.mk`
- `scripts/verify-addon-filteredmovies`、`scripts/smoke-test-dune`
- `tools/filteredmovies-r199/test_r199.py`
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`
- 文档：`docs/fix/R201_filteredmovies_bluray_background.md`、`docs/wb-followup-R201.md`

## 五、仍需 WB / 真机闭环

1. WB 拉取最新 HEAD 后，补丁按序 `0001`→`0005` 应用；clean 重编 `kodi-addon-filteredmovies`（确认 `addon.xml` 为 `1.6.6`）与 `skin.bluray`（确认 `addon.xml`/`package.mk` 为 `2.0.0~rc158`），重新打包/重编 beta72。
2. 真机删除旧 overlay `/storage/.kodi/addons/plugin.video.filteredmovies` 后重启；进入影片详情页打开上下文菜单，确认「设为全局背景」出现；执行后确认 `/storage/.kodi/userdata/bluray_custom.jpg` 与 `bluray_menu_bg.jpg` 生成，主界面显示自定义壁纸且切换底部板块不再被七图覆盖；其他页面菜单背景同步；重置后 OPPO 主题回到雪山/蓝默认（`bg_style=1`/`menu.bg_theme=1`），经典主题回到默认（0/0）。
3. 顺带回归 R198/R199/R200 功能（原生搜索、筛选页计数/重置、浮层背景、WAL 进度刷新）并回传日志；本机无交叉工具链、无 Kodi 进程与真机，未做编译和视觉/遥控实机验收。
