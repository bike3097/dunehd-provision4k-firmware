# R199 FilteredMovies XML 全家桶 / Python 全家桶检查与优化修复报告

日期：2026-12-22  
源码提交：`e1bbed11e4`（R199；docs 提交在其后）  
目标版本：固件 `1.0.1R1beta72`、皮肤 `2.0.0~rc157`、插件 `plugin.video.filteredmovies 1.6.4`  
关联：`docs/fix/R198_filteredmovies_de_t9_oppo.md`、`docs/wb-followup-R198.md`、`docs/wb-followup-R199.md`

## 一、结论

R199 在 R198 已推送的 FilteredMovies 去 T9 / 全屏筛选基础上，按用户要求对插件执行 **XML 全家桶**（XML 良构、控件 id/导航/默认控制、自定义窗口 id、字体、贴图引用与冗余、Home 属性读写、settings/XML 字符串引用、中英文语言同步、addon 元数据、kdk addon validate）和 **Python 全家桶**（语法、pyflakes、flake8、pylint、black、mypy），并落实上一轮确认的优化项。全部本机可执行门禁已复测通过；固件镜像编译与真机视觉/交互验收仍需 WB 按 `docs/wb-followup-R199.md` 闭环。

本轮共生成打包期补丁 `0003-filteredmovies-r199-full-audit-opt.patch`（37 文件，+3601 / -3323 行，含 8 处二进制变更：`icon.png`、`resources/filter.jpg` 替换及 6 张无引用贴图删除），`scripts/unpack` 按既有 `GIT binary patch` 分支走 `git apply`，可按 0001→0002→0003 零 fuzz 顺序应用。

## 二、改动明细

### 2.1 进度、评分与缓存（`lib/query_cache.py`、`lib/video_library.py`）

1. **混合/纪录片模式剧集进度**：新增 `_attach_tvshow_progress()`，`get_mixed_items` 与 `get_documentary_items` 返回的 tvshow 条目补挂 `partial_progress`，修复这两种媒体类型下剧集续播进度条缺失；`get_tvshow_items / get_set_items` 同步透传 `access`。
2. **评分区间边界**：改为半开区间模型 `(lo, hi, include_top)`：
   - `9-8` → `[8.0, 9)`，查询 `8.0..8.999`；`8-7` → `[7.0, 8)`，查询 `7.0..7.999`；`10-9` → `[9.0, 10]`（含 10）；`6 分以下` → `< 6.0`；
   - 修复 8.0 分同时落入两个相邻区间的问题；相邻/重叠自动合并（如 6 分以下 + 7-6 → `< 7.0`，9-8 + 8-7 → `7.0..8.999`，全选 → `< 10.01`）。
3. **聚合进度查询缓存**：新增 `lib/query_cache.py`，`get_or_build(name, access, builder, *args, ttl=30.0)` 以 `special://temp/filteredmovies-query-cache/` 存 JSON，缓存签名包含访问方式缓存键与 SQLite 文件 path/mtime_ns/size；片库变化立即失效，TTL 30 秒；写入使用临时文件原子替换，失败只告警不抛。`inprogress_episodes` 与 `movieset_progress` 接入缓存；JSON 往返字符串键通过 `_map_get` 兼容 int/str key。

### 2.2 筛选预取与状态（`lib/filter_cache.py`、`lib/window_handler.py`）

1. **预取等待与清理**：`_WAIT_SECONDS` 由 1.0 秒放宽到 6.0 秒；新增 `_prune_stale()` 在 `start()` 清理超过 600 秒的 `.pending/.json/.tmp` 残留；`take()` 使用 `xbmc.Monitor().waitForAbort(0.05)` 替代循环 `xbmc.sleep(50)`。
2. **结果计数与重置高亮**：新增 `_is_default_state()` / `_update_reset_color()`，筛选窗口写 Home 属性 `MFG.ResetColor`（非默认=强调色，默认=次级色 fallback `FFD6DEE8`）；`update_highlights` 与 `_handle_filter_click` 均刷新该属性；`cleanup()` 额外清理 `MFG.ResetColor`、`MFG.ResultCount`。
3. `FILTER_MAP` / `FILTER_ID_TO_INFO_MAP` 补 `typing.Dict/Tuple` 类型注解（兼容 Python 3.8 / kdk 校验）；移除重复 `import os`；裸 `except:` 统一改为 `except Exception:`；消除局部变量重定义。

### 2.3 入口拆分与本地化（`default.py`、`service.py`、`lib/default_entry.py`、`lib/service_entry.py`、`lib/media_info.py`、`lib/sqlite_library.py`）

1. `default.py` 与 `service.py` 改为 4 行薄入口，原逻辑分别迁入 `lib/default_entry.py`、`lib/service_entry.py`，解决 kdk“入口脚本过长”与 pylint 全局变量等问题；`default_entry.main(argv=None)` 从 `argv/sys.argv` 解析 `HANDLE`。
2. 新增 `_loc(message_id)` 与 `apply_selector_properties(position=None, initial_tab=None)`：弹窗标题/按钮使用新增本地化字符串 `32046–32051`（中英同步：自动播放下一集未开启、确定、取消、停止确认、后台播放、返回），并按设置写 `MFG.SelectorBgColor`（透明度 0–100 转 alpha `{:02X}FFFFFF`）；字幕/音轨/倍速/媒体选择器及筛选页打开时刷新选择器属性。
3. `filter_list` 写 `MFG.ResultCount`，`launch_filter` 初始置 `0`；`delete_skip_point` 未用参数改名 `_show_title`；字幕/音轨列表只取需要的返回项并保留回调所需 `current_index/is_enabled`；`select_playback_speed` / `confirm_stop_playback` 本地化。
4. `media_info.py` 的 `raise Exception(...)` 改 `raise RuntimeError(...)`；`sqlite_library.py` 的 `sqlite3 = None` 加 `# type: ignore[assignment]`；`default_context_menu_hook.py` 修复硬编码 `special://home/addons/plugin.video.filteredmovies/default.py`，改用 `xbmcaddon.Addon().getAddonInfo("path")` 拼真实安装路径（兼容系统预装 `special://xbmc/addons`）。

### 2.4 XML / 皮肤与资源

1. `Custom_5111_MovieFilter.xml`：重置按钮 `6999` 的 `textcolor` 改 `$INFO[Window(Home).Property(MFG.ResetColor)]`；第一行右侧新增结果计数 label `共 $INFO[Window(Home).Property(MFG.ResultCount)] 部`；保持 CRLF。
2. `Custom_1113_OSDSubtitleList.xml`、`Custom_1115_OSDAudioList.xml`、`Custom_1116_SpeedSelect.xml`：背景统一为方角/圆角两套，统一使用 `$INFO[Window(Home).Property(MFG.SelectorBgColor)]` 与 `diffuse/dialog_blur_square.png` / `diffuse/dialog_blur_round.png`（圆角 `border="10"`），按 `MFG.UseRounded` 条件显示；删除 1116 的 `<!-- Yellow for active -->` 注释。
3. 清理 6 个无引用贴图：`colors/rounded_white.png`、`common/dialog-outline.png`、`common/dialog.png`、`common/rounded_square_100.png`、`diffuse/fm_dialog_blur.png`、`overlays/fm_shadow2.png`，并确认剩余贴图无未引用项。
4. `icon.png` 用 ImageMagick 压平透明底到 `#0B1526`（512×512 sRGB 无 alpha）；`resources/filter.jpg` 裁缩为 1920×1080，满足 kdk 尺寸要求。
5. 删除上游非运行期文件 `.github/`、`dev/`、`CLAUDE.md`、`.gitignore`（插件源内 `.py` 由 17 个减为 15 个；`package.mk` 原有清理行保留无害）。

### 2.5 元数据与描述

- `addon.xml`：版本 `1.6.3.1` → `1.6.4`；新增 `<license>GPL-2.0-only</license>`、`<news>`；中英文描述统一为 7 条（补齐 ISO 字幕、fanart 全局背景、VS10/重启接口条目）。
- 中英文 `strings.po` 各新增 `32046–32051`，共 35 条且双语一致，保持 CRLF。

### 2.6 门禁、测试与发布说明

- `tools/filteredmovies-r199/check_plugin.py`：统一 XML/Python 审计脚本（8 个 XML 良构/控件 id/导航/defaultcontrol/窗口 id、4 字体在宿主皮肤、贴图存在且 0 未引用、83 个 Home 属性有写入方、settings/XML 字符串引用、35 条中英同步、addon 元数据/薄入口/上下文菜单路径、15 个 py 的 AST/pyflakes/flake8/pylint/black --check/mypy、`kdk addon validate --strict`）。
- `tools/filteredmovies-r199/test_r199.py`：行为单测覆盖评分区间不重叠与合并、普通/混合/纪录片 tvshow 进度、SQLite mtime 缓存失效、set progress 缓存与 single-movie 过滤。
- `tools/filteredmovies-r198/test_filter_window.py`：新增 `MFG.ResetColor` 与 `cleanup()` 清理断言。
- `scripts/verify-addon-filteredmovies`：版本期望改 `1.6.4`；R198 运行期契约与断言改为合并读取薄入口 + `lib/*_entry.py`；新增 `patch_applied >= 3` 的 R199 静态断言；接入 R199 单测与 `check_plugin.py`。
- `scripts/smoke-test-dune`：新增 R199 补丁/门禁/测试工具存在性断言。
- `scripts/lint-scope.txt`：登记 `py: tools/filteredmovies-r199/check_plugin.py`；`scripts/pylintrc` 的 `ignored-modules` 增加 `xbmcvfs,xbmcplugin`。
- 发布说明 `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`：补充 R199 条目、测试/真机确认项与 WB 文档引用（版本号仍 beta72 / rc157，不另起 beta）。

## 三、本机门禁结果（提交前实际复跑）

| 门禁 | 结果 |
|---|---|
| `bash scripts/verify-addon-filteredmovies --tarball /tmp/fm-upstream.tar.gz` | PASS：sha256 一致；0001→0002→0003 零 fuzz 应用（0003 走 `git apply` 含二进制变更/删除）；addon `1.6.4`；15 个 py 语法 OK；R196/R198/R199 静态断言 OK；R198/R199 行为单测 OK；XML/Python 全家桶审计 OK；ADDON_PATH 修正 OK |
| `python3 tools/filteredmovies-r199/check_plugin.py <插件树>` | PASS：8 XML、5 自定义窗口、4 字体、35 条中英字符串、83 Home 属性、15 py；pyflakes/flake8/pylint/black/mypy 全过；`kdk addon validate --strict` 0 errors / 0 warnings |
| `python3 tools/filteredmovies-r199/test_r199.py <插件树>` | PASS（评分区间/进度/缓存/失效） |
| `python3 tools/filteredmovies-r198/test_filter_window.py <插件树>` | PASS（默认态/多选/重置/主题/损坏状态/ResetColor/cleanup） |
| `DUNE_FM_TARBALL=/tmp/fm-upstream.tar.gz bash scripts/smoke-test-dune` | PASS=309 FAIL=0 SKIP=112（无镜像/target，镜像级判据 SKIP） |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1（32 个 Python 文件 py_compile/pyflakes/flake8/pylint/black/mypy 全过；Shell/C/kdk 全过；aarch64 交叉 ASan 工具未装 SKIP） |
| `bash scripts/verify-kdk --strict` ×2 | errors=0 warnings=0 muted=0 PASS（两次） |
| `python3 scripts/verify-skin-clean.py` | PASS（include 56 全使用、media 111 全引用、透明误用 0、版本一致） |
| `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| 插件工作树 | 已删除 `dev/`、`.github/`、`CLAUDE.md`、`.gitignore`、6 张未引用贴图；无 `__pycache__` 进入补丁；`strings.po` 保持 CRLF 且 35 条双语一致 |

说明：`kdk addon validate` 仅保留上游固有能力性 hints（`xbmc.python 3.0.1` 建议、`xbmc.sleep` 提示、`special://database` library_access 提示、`strings.po` CRLF 提示），无错误/警告；`xbmc.python 3.0.0` 与 strings CRLF 为与仓库既有风格一致而有意保留，未引入新问题。

## 四、文件清单

- `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/patches/0003-filteredmovies-r199-full-audit-opt.patch`（新增，37 文件，+3601/-3323）
- `scripts/verify-addon-filteredmovies`、`scripts/smoke-test-dune`、`scripts/lint-scope.txt`、`scripts/pylintrc`
- `tools/filteredmovies-r198/test_filter_window.py`（补断言）
- `tools/filteredmovies-r199/check_plugin.py`、`tools/filteredmovies-r199/test_r199.py`（新增）
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`
- 文档：`docs/fix/R199_filteredmovies_full_audit_opt.md`、`docs/wb-followup-R199.md`

## 五、仍需 WB / 真机闭环

1. **clean 重编镜像内插件**：至少 clean 重编 `kodi-addon-filteredmovies`（若 WB 已按 R198 编过 beta72，也需重新打包或重编以带入 R199；皮肤未改，仍为 rc157）。补丁按 0001→0002→0003 顺序应用，0003 含二进制变更/删除，`scripts/unpack` 需走 `git apply` 分支；安装树 `addon.xml` 应为 `1.6.4`。
2. **删除旧 overlay**：若设备存在 `/storage/.kodi/addons/plugin.video.filteredmovies`，删除后重启，避免旧 1.6.3/1.6.3.1 覆盖层遮蔽镜像内 1.6.4。
3. **真机验收项**：混合/纪录片模式的剧集续播进度条；评分区间 8-7/9-8/10-9 边界与多选合并；筛选页「共 N 部」计数与重置按钮高亮；字幕/音轨/倍速浮层背景跟随选择器不透明度与圆角设置（OPPO 深蓝/经典黑金两套主题）；全局背景上下文菜单入口在系统预装路径下可用；片库增删后聚合进度缓存及时刷新。
4. **本机未做**：云主机无 CoreELEC 交叉工具链、无正式构建树、无 Kodi 图形进程与真机；未生成固件镜像、未做真机视觉/遥控验收，以上由 WB 完成并回填回执。