# R198 FilteredMovies 去 T9、全屏筛选重置与原生搜索统一修复报告

日期：2026-12-21  
源码提交：`9df075d0cb`（R198，基于 `7ec02631ba` R197 docs / `f4838fd050` R197 源码）  
目标版本：固件 `1.0.1R1beta72`、皮肤 `2.0.0~rc157`、插件 `plugin.video.filteredmovies 1.6.3.1`  
关联：`docs/wb-followup-R198.md`、`docs/fix/R197_emby_incremental_sync.md`

## 一、结论

1. 搜索/筛选页面确认为预装第三方插件 `plugin.video.filteredmovies`（上游 1.6.3）。本轮按其源码做 R198 重构：
   - **彻底移除 T9 数字键盘检索体系**：删除九宫格/字符选择器/字母多击、T9 索引维护、`t9_helper.py`、`char_map.json`、1117 字符选择器窗口和九宫格按钮贴图；同步刷新相关设置、文案、README 与代码注释，不再保留无用设置（`input_mode` / `search_limit` / `enable_set_search` / `auto_write_search_index`）。
   - **保留并全屏化筛选页**：筛选条去掉左侧键盘后全宽铺开（1800px，左边距 60），海报墙 6 列（宽 1860）顶部对齐；保留类型、地区、年份、评分（多选）、排序、媒体类型全部筛选；新增右上「重置筛选」按钮（id `6999`），一键恢复默认状态并刷新列表。
   - **统一 OPPO / 黑金主题**：新增 `apply_theme_properties()`，按 `skin.bluray` + `ui.theme` 写入 `MFG.FocusColor`（白）、`FocusBgColor`/`FilterFocusBgColor`（OPPO 深蓝 `FF2E5C88` / 黑金 `FF7A6537`）、`AccentColor`（`FF7FB4E0` / `FFF0D696`）、`ProgressBarColor`、`SecondaryColor`、`MutedColor`；筛选页及 1112/1113/1115/1116 选择器全部改用主题属性，去掉 `FFEB9E17`、`grey`、`button_focus` 和旧 `MFG.FocusColor` 背景用法。窗口 `onInit` 也调用一次，切换主题无需重启服务。
   - **详情页搜索走 Kodi 原生搜索**：皮肤 `DialogVideoInfo.xml` 控件 `302` 去掉 `RunScript(...launch_t9)` 与 `ActivateWindow(Videos)` 分支，改为先 `Dialog.Close(all,true)` 再执行 `VideoLibrary.Search`；底层即 `MyVideoNav`，会弹出 Kodi 原生搜索键盘并按关键词显示影片库匹配列表。
2. 同时修复改造中发现的真实缺陷：`SQLiteLibrary._transaction()` 移除 `write_index` 时残留未定义的 `write` 分支会直接 `NameError`；已清理为只读 `mode = 'ro'`（保留 R196 重试/回退逻辑）。清理了 `pyflakes` 报出的未使用 import / 死代码（`default.py`、`lib/media_info.py`、`lib/video_library.py`）。
3. 门禁可执行项全部复测通过：`verify-addon-filteredmovies`（补丁零 fuzz + R198 静态断言 + FilterWindow 打桩行为单测）PASS，smoke `PASS=308 FAIL=0 SKIP=112`，`lint.sh -v` FAIL=0 SKIP=1，`verify-kdk --strict` ×2 `0/0/0`，`verify-skin-clean.py` PASS，`skin_button_contract.py` PASS（78 项）。固件镜像与真机视觉/交互验收需 WB 按 `docs/wb-followup-R198.md` 闭环。

## 二、改动明细

### 2.1 插件（`projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/`）

- 上游源码固定 commit `e1f368afd1d55a0e9a9508497b9a0ccc90ce048d` 与 SHA-256 不变；新增打包期补丁 `patches/0002-filteredmovies-r198-no-t9-oppo-ui.patch`（在 `0001` 之后应用），包含：
  - `lib/common.py`：新增 `apply_theme_properties()`；`service.py` 的 `init_skin_properties()` 改为调用它。
  - `lib/window_handler.py`：重写筛选窗口状态逻辑，删除 T9 helper/字符选择器/键盘线程；新增 `RESET_BUTTON_ID = 6999`、`_default_state()`、`_sanitize_loaded_state()`、`_reset_filters()`；评分多选、媒体类型角标由 `MFG.ShowMediaIcons` 控制；保留自定义收藏键解析。
  - `default.py`：`launch_t9()` 更名 `launch_filter()`，router `mode=launch_filter`；`_filter_query()` 移除 T9/搜索上限分支，保留 `filter_limit` 1..2000 夹取和状态 JSON 防护；`filter_list` 保持按主题筛选查询。
  - `lib/video_library.py` / `lib/library_access.py` / `lib/sqlite_library.py`：删除 T9/旧字母筛选规则、`get_search_field`、`has_t9_filter`、`write_index`、`_INDEX_FIELDS` 及写事务；SQLite 只读事务 `mode = 'ro'`；保留 R196 `_TRANSACTION_ATTEMPTS=5` / `_read_once` / `_is_busy_error` / 短超时 / JSON-RPC fallback。
  - `resources/settings.xml`：删除 4 个废弃设置，保留访问方式、圆角风格、`filter_limit`、播放列表补全、ISO 字幕、OSD 选择器位置/透明度。
  - 中英文 `strings.po`：删除 `#32002-32005`、`#32014-32017`、`#32022-32023` 共 10 条/语言；保持 CRLF，无 T9 文案残留。
  - `resources/skins/Default/1080i/Custom_5111_MovieFilter.xml`：移除旧深色 fallback 与 T9 group/panel；使用宿主 `<include>DefaultBackground</include>`；筛选区全宽 1800；新增重置按钮 6999；海报墙 6 列容器宽 1860；所有焦点底色使用 `MFG.FilterFocusBgColor`；隐藏跳转按钮 9998 按评分列 0..4 对应 5001..5005、其余 5006。
  - `Custom_1112_MediaSelect.xml`、`Custom_1113_OSDSubtitleList.xml`、`Custom_1115_OSDAudioList.xml`、`Custom_1116_SpeedSelect.xml`：焦点底色改 `MFG.FocusBgColor`，选中/强调改 `MFG.AccentColor`，次级/非焦点文字改 `MFG.MutedColor`，删除硬编码金色/灰色/`button_focus`。
  - 删除文件：`lib/t9_helper.py`、`resources/char_map.json`、`Custom_1117_CharSelector.xml`、`resources/skins/Default/media/common/t9_btn_88x62.png`；更新 `.gitignore`、`README.md`、`addon.xml`（版本 `1.6.3.1`，描述去掉 T9，改为全屏筛选/重置/原生搜索/主题跟随）。
  - 补丁 `0002` 以 `git diff --binary` 生成（含二进制删除）；`scripts/unpack` 已有 `GIT binary patch` 识别并走 `git apply` 的逻辑，可正常打包。

### 2.2 宿主皮肤与版本（`packages/mediacenter/kodi-theme-bluray/`）

- `files/1080p/DialogVideoInfo.xml` 控件 `302`：
  ```xml
  <onclick>Dialog.Close(all,true)</onclick>
  <onclick>VideoLibrary.Search</onclick>
  ```
- 版本 `2.0.0~rc156` → `2.0.0~rc157`：`package.mk`、`files/addon.xml`（版本 + news 首条）、`files/changelog.txt` 同步；`addon.xml` news 压缩控制在 1500 字符内以通过 kdk/repo.schema 门禁。
- 其他控件 `300/301/303/60/62/61` 及 `VideoOSD.xml`、`Includes.xml` 的 filteredmovies 字幕/音轨选择器兜底保持不变。

### 2.3 门禁、测试与发布说明

- `scripts/verify-addon-filteredmovies`：
  - 支持 `GIT binary patch` 补丁先 `git apply --check` 再应用，其余继续 `patch -p1`；
  - 新增 R198 断言：版本 `1.6.3.1`、T9 文件已删除且文本无 t9、`launch_filter`/`filter_list`、`apply_theme_properties` 及 OPPO/黑金色值、只读事务 `mode = 'ro'`、废弃设置已删、5111 XML 合法且含 6999/重置/DefaultBackground/主题变量、1112/1113/1115/1116 XML 合法且无硬编码旧色；
  - 运行 `tools/filteredmovies-r198/test_filter_window.py` 行为单测（打桩 Kodi API）覆盖默认态、单/多选、评分默认自动移除、重置、OPPO→黑金主题切换、损坏 Skin.State 兜底、ESC 关闭、清理属性。
- `scripts/smoke-test-dune`：版本断言 rc157；R170 的 filteredmovies 检测改到 `VideoOSD.xml`；新增 R198 门禁（0002 补丁、二进制删除、verify 脚本 R198、DialogVideoInfo 302 仅 close + `VideoLibrary.Search`、皮肤 1080p 无 `launch_t9`）；自测负向夹具 rc156→rc157 同步。
- `apps` 无改动。发布说明 `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72` 增加 R198 条目，并更新皮肤版本、验证/WB 文档引用与真机确认项。
- 新增源码测试工具：`tools/filteredmovies-r198/test_filter_window.py`。

## 三、本机门禁结果（提交前实际复跑）

| 门禁 | 结果 |
|---|---|
| `bash scripts/verify-addon-filteredmovies --tarball /tmp/fm-r198-upstream.tar.gz` | PASS：sha256 一致；0001、0002 零 fuzz 应用（0002 走 git apply 二进制）；addon.xml 1.6.3.1；17 个 py 语法 OK；R196 断言 OK；R198 静态断言 OK；FilterWindow 行为单测 OK；ADDON_PATH 修正 OK |
| `python3 tools/filteredmovies-r198/test_filter_window.py <工作树>` | PASS（默认态/评分多选/重置/主题切换/损坏状态兜底/ESC） |
| `DUNE_FM_TARBALL=/tmp/fm-r198-upstream.tar.gz bash scripts/smoke-test-dune` | PASS=308 FAIL=0 SKIP=112（本机无镜像/target，镜像级判据 SKIP） |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1（Python 31 文件 py_compile/pyflakes/flake8/pylint/black/mypy 全过；Shell/C 全过；aarch64 交叉 ASan 工具未装 SKIP） |
| `bash scripts/verify-kdk --strict` ×2 | errors=0 warnings=0 muted=0 PASS |
| `python3 scripts/verify-skin-clean.py` | PASS（include 56 全使用、media 111 全引用、透明误用 0、版本一致） |
| `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| 插件工作树静态检查 | `python3 -m pyflakes .` 零输出；XML 全部 `ET.parse` 通过；`grep -RIn 't9\|T9'` 工作树零命中 |

## 四、文件清单

- `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/patches/0002-filteredmovies-r198-no-t9-oppo-ui.patch`（新增，23 文件，+380/-2600）
- `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/package.mk`（注释去掉 T9）
- `packages/mediacenter/kodi-theme-bluray/package.mk`、`files/addon.xml`、`files/changelog.txt`、`files/1080p/DialogVideoInfo.xml`
- `scripts/verify-addon-filteredmovies`、`scripts/smoke-test-dune`
- `tools/filteredmovies-r198/test_filter_window.py`（新增）
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`
- 文档：`docs/fix/R198_filteredmovies_de_t9_oppo.md`、`docs/wb-followup-R198.md`

## 五、仍需 WB / 真机闭环

1. **clean 重编 `kodi-addon-filteredmovies` 与 `skin.bluray`（rc157）**：补丁 0001→0002 按顺序打包期应用；0002 含二进制删除，构建树需支持 `git apply`（仓库 `scripts/unpack` 已支持 `GIT binary patch`）。必须清理旧构建目录后重编，避免旧 1.6.3 文件残留在安装目录。
2. **真机删除旧 overlay**：`/storage/.kodi/addons/plugin.video.filteredmovies` 若存在旧 ZIP 覆盖层，会遮蔽镜像内新版本，需删除并重启。
3. **真机验收项**：详情页右上「搜索」→ 关闭详情页后弹出 Kodi 搜索键盘 → 输入片名出现影片库匹配列表（不再退回海报墙）；筛选页全屏布局、6 列海报墙、重置筛选按钮、评分多选、主题切换（OPPO 深蓝/经典黑金）下焦点底色/选中强调色/次级文字一致；字幕/音轨/倍速选择器同样跟随主题。
4. **本机未做**：未在云主机交叉编译固件镜像、未运行 Kodi 进程、未在真机验证视觉布局与遥控焦点；以上需 WB 构建并真机确认。
