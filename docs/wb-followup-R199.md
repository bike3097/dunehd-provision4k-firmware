# WB 交接与构建回执：beta72 合入 R199（FilteredMovies XML/Python 全家桶清理与优化）

日期：2026-12-22  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉工具链、无 Kodi 图形进程、无真机）  
源码提交：`e1bbed11e4` — `R199: FilteredMovies XML/Python 全家桶检查修复与性能/进度/主题统一优化`（docs 提交在其后）  
目标版本：`1.0.1R1beta72`（皮肤 `2.0.0~rc157` 不变；插件 `plugin.video.filteredmovies 1.6.4`；dune-control `1.0.10`；dune-selftest `v5.2`）  
关联文档：`docs/fix/R199_filteredmovies_full_audit_opt.md`、`docs/fix/R198_filteredmovies_de_t9_oppo.md`、`docs/wb-followup-R198.md`

## 一、WB 需要做的事（按顺序）

1. **拉取最新源码**：仓库 `dunehd-provision4k-firmware` 分支 `coreelec-21-cpm`，拉取到包含 R199 `e1bbed11e4` 及随后 docs 提交的最新 HEAD。
2. **确认插件补丁与版本**：
   - 上游 `package.mk` 的 `PKG_VERSION` / `PKG_SHA256` 未变（仍为 `e1f368afd1d55a0e9a9508497b9a0ccc90ce048d` / `d37a4f715873b111205b6d45c2540579e89979c88d13ecafa76a9bc56f99b04b`）；
   - `patches/0001-filteredmovies-sqlite-lock-resilience.patch` → `0002-filteredmovies-r198-no-t9-oppo-ui.patch` → `0003-filteredmovies-r199-full-audit-opt.patch` 按顺序应用；0003 为 `git diff --binary`（含 `icon.png`/`resources/filter.jpg` 替换与 6 张无引用 PNG 删除），`scripts/unpack` 已按 `GIT binary patch` 走 `git apply`，应零 fuzz、无 `.rej`；
   - 预期安装树插件 `addon.xml` 版本 `1.6.4`，`<license>GPL-2.0-only</license>` 与 `<news>` 存在；源码/安装树不再有 `.github/`、`dev/`、`CLAUDE.md`、`.gitignore` 及 `rounded_white.png`、`dialog-outline.png`、`dialog.png`、`rounded_square_100.png`、`fm_dialog_blur.png`、`fm_shadow2.png`；
   - 确认新运行文件已随包：`lib/query_cache.py`、`lib/default_entry.py`、`lib/service_entry.py`；`default.py` / `service.py` 为薄入口（各 ≤12 行）。
3. **确认门禁与测试文件已在源码树**：
   - `tools/filteredmovies-r199/check_plugin.py`、`tools/filteredmovies-r199/test_r199.py`；
   - `scripts/verify-addon-filteredmovies` 已含 R199 断言与 `check_plugin.py`/单测调用，版本期望 `1.6.4`；
   - `scripts/smoke-test-dune` 已含 R199 补丁/门禁断言；`scripts/lint-scope.txt` 已登记 `check_plugin.py`；`scripts/pylintrc` 的 `ignored-modules` 含 `xbmc,xbmcaddon,xbmcgui,xbmcvfs,xbmcplugin`。
4. **clean 重编 beta72 镜像**：至少 clean 重编 `kodi-addon-filteredmovies` 与镜像打包阶段；皮肤本轮无改动，仍为 `2.0.0~rc157`。若 WB 已按 R198 编过 beta72，也需重新打包/重编以带入 R199（旧构建目录必须清理，避免 1.6.3/1.6.3.1 残留）。
   - 构建日志确认 0001、0002、0003 均已应用；构建树校验命令：
     ```bash
     grep -n 'version="1.6.4"' <build>/plugin.video.filteredmovies/addon.xml
     grep -n '<license>GPL-2.0-only</license>' <build>/plugin.video.filteredmovies/addon.xml
     test -f <build>/plugin.video.filteredmovies/lib/query_cache.py
     test -f <build>/plugin.video.filteredmovies/lib/default_entry.py
     test -f <build>/plugin.video.filteredmovies/lib/service_entry.py
     wc -l <build>/plugin.video.filteredmovies/default.py <build>/plugin.video.filteredmovies/service.py  # 各 ≤12
     test ! -e <build>/plugin.video.filteredmovies/dev
     test ! -e <build>/plugin.video.filteredmovies/.github
     test ! -e <build>/plugin.video.filteredmovies/CLAUDE.md
     test ! -e <build>/plugin.video.filteredmovies/resources/skins/Default/media/diffuse/fm_dialog_blur.png
     grep -n 'MFG.SelectorBgColor' <build>/plugin.video.filteredmovies/resources/skins/Default/1080i/Custom_1113_OSDSubtitleList.xml
     grep -n 'MFG.ResetColor\|MFG.ResultCount' <build>/plugin.video.filteredmovies/resources/skins/Default/1080i/Custom_5111_MovieFilter.xml
     ```
5. **构建后门禁**（任一 FAIL 阻断发布，归档 stdout/退出码）：
   ```bash
   DUNE_FM_TARBALL=<kodi-addon-filteredmovies-源码包.tar.gz> bash scripts/verify-addon-filteredmovies
   DUNE_FM_TARBALL=<kodi-addon-filteredmovies-源码包.tar.gz> bash scripts/smoke-test-dune
   bash scripts/verify-kdk --strict
   python3 scripts/verify-skin-clean.py
   python3 scripts/skin_button_contract.py
   bash scripts/lint.sh -v
   ```
   本机无镜像时 smoke 期望 `FAIL=0`（镜像级判据 SKIP）；构建机有镜像应减少 SKIP 并按实际 PASS/FAIL 填写下方回执。`verify-addon-filteredmovies` 内部会自动解包上游源码、按序应用补丁、跑 R198/R199 单测和 `check_plugin.py`（XML/strings/settings/kdk/pyflakes/flake8/pylint/black/mypy）。
6. **镜像发布前**：归档 `*.tar` / `*.img.gz` 大小与 SHA-256、`kodi.bin` 构建时间/ABI 门禁结果（确认 R192/R197 仍生效）；同步站点、更新日志与 `dune-selftest.txt` 的 beta72 说明（包含 R199 条目、插件 1.6.4）。

## 二、beta72 真机验收：R199 专项 + R198 回归

> 前置：先删除旧测试残留覆盖层（若存在）：`rm -rf /storage/.kodi/addons/plugin.video.filteredmovies`，重启 Kodi；抓取 `/storage/.kodi/temp/kodi.log` 脱敏回传。确认插件管理显示 `Filtered Movies 1.6.4`、皮肤 `2.0.0~rc157`。

### A. 进度与缓存（重点）

1. 进入「全部」或「纪录片」媒体类型的海报墙，找一部有观看记录的剧集（tvshow），确认卡片带续播进度条（此前混合/纪录片模式缺失）。
2. 播放一集并停止/看完，返回筛选页刷新，进度应随之更新（聚合缓存 TTL 30 秒且 SQLite 文件变化立即失效；最迟 30 秒内反映）。
3. 检查 `kodi.log`：不应出现 `query_cache` 读写异常/权限错误刷屏（缓存写失败应仅单条告警）。
4. 若设置中开启预取，弱网/大库下首选筛选 6 秒内出结果，不再 1 秒超时反复重查；异常中断后缓存临时文件超过 10 分钟会被清理。

### B. 评分区间与筛选

1. 评分筛选依次选 `9-8`、`8-7`、`10-9`、`6 分以下`：
   - `8-7` 的结果不再混入 8.0 分影片（8.0 只归 `9-8`）；`10-9` 包含 10 分影片；
   - 同时多选相邻区间（如 `9-8` + `8-7`）结果应为 7.0–8.999 的去重合并集，无重复卡片；
   - `6 分以下` + `7-6` 合并为 `< 7.0`；全选返回全部且无重复。

### C. 筛选页结果计数与重置高亮

1. 打开筛选页：右上应显示 `共 N 部`，N 随筛选条件变化更新；进入时初始 `0`，结果返回后显示实际数量。
2. 未修改筛选（默认态）时，「重置筛选」文字为次级色；任意修改筛选后变为强调色（OPPO 深蓝主题亮蓝 / 经典黑金主题浅金），点击重置后恢复默认态与次级色。
3. 退出筛选页再重进，无残留旧计数/旧高亮；`kodi.log` 无异常属性/KeyError 报错。

### D. 选择器浮层背景统一（1113/1115/1116）

1. 播放视频呼出 OSD → 字幕 / 音轨 / 倍速选择器；在 OPPO（`ui.theme=1`）与经典黑金（`ui.theme=0`）两套主题下分别切换圆角/方角设置与选择器透明度 0–100。
2. 预期三者背景均使用与 OSD 导航一致的 `MFG.SelectorBgColor` 透明度，圆角开时用 `dialog_blur_round.png`（border=10）、关时用 `dialog_blur_square.png`，不再回退白底/纯黑/旧贴图 `fm_dialog_blur.png`；文字清晰可读。

### E. 全局背景上下文菜单与清理回归

1. 在主界面/海报墙对影片打开上下文菜单（全局背景入口），应能正常调用插件 `default.py`（系统预装路径为 `special://xbmc/addons/plugin.video.filteredmovies` 时不再找错 `special://home/addons` 路径）。
2. 对照 R198 回归：详情页搜索走原生 `VideoLibrary.Search`、无 T9 残留；全屏筛选页 6 列与重置按钮焦点正常；无 `Skin has invalid include: DefaultBackground`、无 `NameError`、无插件脚本报错。
3. 如出现异常，请回传完整 `kodi.log` 与操作步骤（含主题、入口、圆角/透明度设置、是否删除旧 overlay）。

## 三、已知限制 / 需要 WB 确认

- 本机无法运行 Kodi 图形界面与真机遥控焦点；1113/1115/1116 背景观感、重置按钮高亮颜色、混合/纪录片进度条、上下文菜单路径与缓存刷新时效需真机截图/实拍与日志确认。
- 0003 含二进制替换/删除（`icon.png`、`filter.jpg` 与 6 张 PNG 删除）；已确认 `scripts/unpack` 对 `GIT binary patch` 走 `git apply`。若 WB 构建流程曾改为只调用 GNU `patch`，需恢复 `git apply` 分支，否则 0003 无法正确应用。
- `verify-addon-filteredmovies` 需上游源码 tarball（或缓存）；本机用已校验 SHA-256 的 `/tmp/fm-upstream.tar.gz` 跑通，构建机请传实际 tarball 路径。
- 本机未交叉编译固件、未生成镜像、未运行 Kodi；最终以 WB clean 重编与真机验收为准。

## 四、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | `e1bbed11e4` — `R199: FilteredMovies XML/Python 全家桶检查修复与性能/进度/主题统一优化`（docs 提交在其后） |
| 目标版本 / 皮肤 / 插件（开发侧已填） | 固件 `1.0.1R1beta72`；皮肤 `2.0.0~rc157`；`plugin.video.filteredmovies 1.6.4`；dune-control `1.0.10`；dune-selftest `v5.2` |
| 本轮源文件变更（开发侧已填） | 新增 `patches/0003-filteredmovies-r199-full-audit-opt.patch`（37 文件，+3601/-3323，含 8 处二进制）；`scripts/verify-addon-filteredmovies`、`scripts/smoke-test-dune`、`scripts/lint-scope.txt`、`scripts/pylintrc`；`tools/filteredmovies-r198/test_filter_window.py`；新增 `tools/filteredmovies-r199/check_plugin.py`、`tools/filteredmovies-r199/test_r199.py`；`release-notes-1.0.1R1beta72`；文档两份 |
| 开发侧本地门禁（已填） | `verify-addon-filteredmovies --tarball /tmp/fm-upstream.tar.gz` PASS（sha256/0001→0002→0003 零 fuzz/addon 1.6.4/15 py/R196+R198+R199 断言/R198+R199 单测/XML+Python 全家桶/ADDON_PATH）；`check_plugin.py` PASS（8 XML、5 窗口、4 字体、35 字符串、83 Home 属性、15 py、pyflakes/flake8/pylint/black/mypy、kdk --strict 0 errors/0 warnings）；`test_r199.py` PASS；`test_filter_window.py` PASS；smoke PASS=309 FAIL=0 SKIP=112；`lint.sh -v` FAIL=0 SKIP=1；`verify-kdk --strict` ×2 `0/0/0` PASS；`verify-skin-clean.py` PASS；`skin_button_contract.py` PASS 78 |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| 0001/0002/0003 补丁是否零 fuzz 应用 / `git apply` 二进制替换与删除结果（WB 填） | |
| 安装树插件版本 1.6.4 / license+news / 薄入口 ≤12 行 / 新 lib 文件存在（WB 填） | |
| 安装树 dev/.github/CLAUDE/.gitignore/6 张冗余贴图已消失（WB 填） | |
| 安装树 1113/1115/1116 `MFG.SelectorBgColor`、5111 `MFG.ResetColor`/`MFG.ResultCount`、源文件 `query_cache.py` 校验（WB 填） | |
| 皮肤 rc157 / R198 原生搜索与皮肤门禁仍通过（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| `kodi.bin` 是否保留 R192/R197 重编产物 / 时间戳 / ABI 门禁（WB 填） | |
| `verify-addon-filteredmovies` PASS/FAIL（WB 填） | |
| `smoke-test-dune`（镜像级）PASS/FAIL/SKIP（WB 填） | |
| `lint.sh -v` FAIL/SKIP（WB 填） | |
| `verify-kdk --strict` errors/warnings/muted（WB 填） | |
| `verify-skin-clean.py` / `skin_button_contract.py`（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| 真机删除旧 overlay 后混合/纪录片剧集进度条截图与缓存刷新日志（WB/用户填） | |
| 真机评分 9-8/8-7/10-9/6 分以下边界与合并结果截图（WB/用户填） | |
| 真机筛选页「共 N 部」计数与重置按钮高亮（默认/非默认）截图（WB/用户填） | |
| 真机 1113/1115/1116 浮层背景透明度与圆角（OPPO/黑金）截图（WB/用户填） | |
| 真机全局背景上下文菜单入口与 R198 详情页原生搜索/无 T9 回归（WB/用户填） | |
| 真机回归日志附件（无缓存异常/NameError/DefaultBackground 报错）（WB/用户填） | |
| 站点/更新日志/selftest.txt SHA 同步结果（WB 填） | |
| 真机 R199 验收结论（WB/用户填） | |

## 五、限制说明（不虚报）

- 本机 VM 无 CoreELEC 交叉工具链、无 Kodi 正式构建树、无真机图形环境；未生成固件镜像，未运行 Kodi 进程；未做真机视觉/遥控验证。
- 逻辑验证采用 Python 打桩单测（打桩 `xbmc`/`xbmcgui`/`xbmcvfs`/`xbmcaddon` 模块）与静态审计（XML/字符串/贴图/属性读写、pyflakes/flake8/pylint/black/mypy、kdk addon validate、正式 Kodi 皮肤 kdk），不替代 Kodi 真实运行时与真机验收。
- `verify-addon-filteredmovies` 的补丁应用验证使用干净上游 tarball（SHA-256 `d37a4f...04b`），0003 通过 `git apply` 验证；`scripts/unpack` 在构建机是否启用取决于其实际执行路径，已在本机对照其源码确认 `GIT binary patch` 分支存在。