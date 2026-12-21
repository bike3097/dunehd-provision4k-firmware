# WB 交接与构建回执：beta72 合入 R198（FilteredMovies 去 T9、全屏筛选重置、原生搜索与 OPPO 主题统一）

日期：2026-12-21  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉构建镜像、无真机）  
源码提交：`9df075d0cb`（R198，基于 `7ec02631ba` R197 docs / `f4838fd050` R197 源码）  
目标版本：`1.0.1R1beta72`（皮肤 `2.0.0~rc157`、插件 `plugin.video.filteredmovies 1.6.3.1`、dune-control `1.0.10`、dune-selftest `v5.2`）  
关联文档：`docs/fix/R198_filteredmovies_de_t9_oppo.md`、`docs/fix/R197_emby_incremental_sync.md`、`docs/wb-followup-R197.md`

## 一、WB 需要做的事（按顺序）

1. **拉取最新源码**：仓库 `dunehd-provision4k-firmware` 分支 `coreelec-21-cpm`，拉取到包含 R198 `9df075d0cb` 及其 docs 提交的最新 HEAD。
2. **确认插件补丁与版本**：
   - 插件包 `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/package.mk` 上游 `PKG_VERSION` / `PKG_SHA256` 未变（仍为 `e1f368afd1d55a0e9a9508497b9a0ccc90ce048d` / `d37a4f715873b111205b6d45c2540579e89979c88d13ecafa76a9bc56f99b04b`）；
   - `patches/0001-filteredmovies-sqlite-lock-resilience.patch` → `patches/0002-filteredmovies-r198-no-t9-oppo-ui.patch` 顺序应用；0002 为 `git diff --binary` 格式（含 `t9_btn_88x62.png` 删除），`scripts/unpack` 已能识别 `GIT binary patch` 并走 `git apply`；在干净源码树按顺序验证 `patch -p1`（0001）+ `git apply -p1`（0002）应零 fuzz、无 `.rej`。
   - 预期安装后插件 `addon.xml` 版本 `1.6.3.1`，且安装目录不再有 `lib/t9_helper.py`、`resources/char_map.json`、`1080i/Custom_1117_CharSelector.xml`、`media/common/t9_btn_88x62.png`。
3. **确认皮肤版本与搜索改动**：
   - `packages/mediacenter/kodi-theme-bluray/package.mk`、`files/addon.xml` 均为 `2.0.0~rc157`；
   - `files/1080p/DialogVideoInfo.xml` 控件 id=302 只剩两行 onclick：`Dialog.Close(all,true)` + `VideoLibrary.Search`，全皮肤 1080p 不再出现 `launch_t9`；
   - `files/addon.xml` 的 `<news>` 已压到 1500 字符内（kdk repo.schema 限制）。
4. **clean 重编 beta72**：至少 clean 重编 `kodi-addon-filteredmovies`、`kodi-theme-bluray` 与镜像打包阶段；Kodi 本体无本轮改动，但需保留 R192/R197 已有补丁与重编产物。
   - 构建日志确认 `0001`、`0002` 补丁均已应用；安装树内 `plugin.video.filteredmovies/addon.xml` 版本为 `1.6.3.1`，无上述 T9 文件，5111 XML 可被 `ET.parse` 解析。
   - 构建树校验命令：
     ```bash
     grep -n 'version="1.6.3.1"' <build>/plugin.video.filteredmovies/addon.xml
     grep -n 'def apply_theme_properties\|RESET_BUTTON_ID = 6999\|def _reset_filters' \
       <build>/plugin.video.filteredmovies/lib/common.py \
       <build>/plugin.video.filteredmovies/lib/window_handler.py
     test ! -e <build>/plugin.video.filteredmovies/lib/t9_helper.py
     test ! -e <build>/plugin.video.filteredmovies/resources/skins/Default/media/common/t9_btn_88x62.png
     grep -n 'VideoLibrary.Search' <build>/skin.bluray/1080p/DialogVideoInfo.xml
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
   本机无镜像时 smoke 期望 `FAIL=0`（镜像级判据 SKIP）；构建机有镜像应减少 SKIP 并用实际 PASS/FAIL 填写下方回执。
6. **镜像发布前**：归档 `*.tar` / `*.img.gz` 大小与 SHA-256、`kodi.bin` 构建时间/ABI 门禁结果（确认 R192/R197 仍在）；同步站点、更新日志与 `dune-selftest.txt` 的 beta72 说明（包含 R198 条目、皮肤 rc157）。

## 二、beta72 真机验收：R198 FilteredMovies 与详情页搜索

> 前置：先删除旧测试残留覆盖层（若存在）：`rm -rf /storage/.kodi/addons/plugin.video.filteredmovies`，重启 Kodi；抓取 `/storage/.kodi/temp/kodi.log` 脱敏回传。

### A. 详情页原生搜索（重点）

1. 进入影片库/海报墙任意影片详情页，点击右上「搜索」胶囊。
2. 预期：详情页关闭 → 进入 Kodi 影片库底层窗口 → **弹出 Kodi 原生搜索键盘**（不是海报墙，也不是旧 T9 数字九宫格）。
3. 输入完整片名或部分关键词并确认：应弹出 Kodi 影片库匹配列表（Select 对话框）；选择条目后进入对应影片详情/播放列表；取消搜索应停留在影片库页面，不卡死、不黑屏。
4. 检查 `/storage/.kodi/temp/kodi.log`：不应再出现 `Launching T9 Window`（旧版）或 `Window 1117` 相关加载日志；不应报 `Skin has invalid include: DefaultBackground`。

### B. 筛选页全屏布局与重置

1. 从主页/遥控入口打开 FilteredMovies 筛选页（`RunScript(plugin.video.filteredmovies, 0, ?mode=launch_filter)`）。
2. 预期：左侧旧数字键盘/九宫格完全消失；筛选行从左侧 60px 全宽铺开；下方海报墙 6 列排列，顶部筛选条与海报墙无重叠；顶部新增「重置筛选」按钮可遥控聚焦（第一行最右按右进入，向下进入媒体类型行）。
3. 依次选择类型/地区/年份/排序/媒体类型，确认仅当前选中项高亮、列表即时刷新；选择两个以上评分（如 8-7 与 7-6）确认多选生效，选「评分」默认项恢复默认；选择「电影」「剧集」等单一媒体类型确认海报角标隐藏，选「全部」恢复。
4. 点击「重置筛选」：所有筛选恢复默认（最新上线/全部/类型/地区/年份/评分），海报墙刷新为默认列表；退出重进筛选页状态保持正常。
5. OPPO 主题（`ui.theme=1`）与黑金主题（`ui.theme=0`）分别验证：焦点底色为深蓝/暗金，选中文字为亮蓝/浅金，未选中/次级文字为灰蓝/灰米色且清晰可读，无白底白字或硬编码金色。

### C. 字幕/音轨/倍速选择器主题一致

1. 播放视频，呼出播放 OSD → 字幕 / 音轨 / 倍速选择器（1112/1113/1115/1116）。
2. 两套主题下核对焦点行底色、选中项强调色、未选中项文字色与筛选页/OSD 导航同体系，无白底、无旧金色残留。

### D. 附加回归

1. 皮肤版本：Kodi 系统信息/插件管理应显示 BluRay 蓝光 `2.0.0~rc157`；Filtered Movies `1.6.3.1`。
2. 筛选页/详情页进入退出、返回键（ESC/全局返回/NavBack）正常，无脚本报错、无 `NameError`。
3. 如出现异常，请回传完整 `kodi.log` 与操作步骤（含当时主题、入口按键、是否删除旧 overlay）。

## 三、已知限制 / 需要 WB 确认

- 本机无法运行 Kodi 图形界面与真机遥控焦点，筛选页 6 列布局、重置按钮焦点路径、详情页原生搜索效果与两套主题视觉需真机截图/实拍确认。
- `0002` 补丁含二进制删除（`t9_btn_88x62.png`）；已确认 `scripts/unpack` 对 `GIT binary patch` 走 `git apply`，但若 WB 构建流程曾自行改为只调用 GNU `patch`，需恢复/确认走 `git apply`，否则会留下旧按钮贴图或补丁应用失败（旧文件未被引用不会影响功能，但版本门禁会报残留）。
- `verify-addon-filteredmovies` 需要上游源码 tarball（或缓存）；本机用从 GitHub 下载并校验过 SHA-256 的 `/tmp/fm-r198-upstream.tar.gz` 跑通，构建机请传入实际 tarball 路径。
- 本机未交叉编译固件，不虚报镜像/真机结果；最终以 WB clean 重编与真机验收为准。

## 四、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | `9df075d0cb` — `R198: FilteredMovies 去 T9 全屏筛选重置与详情页原生搜索`（docs 提交在其后） |
| 目标版本 / 皮肤 / 插件（开发侧已填） | 固件 `1.0.1R1beta72`；皮肤 `2.0.0~rc157`；`plugin.video.filteredmovies 1.6.3.1`；dune-control `1.0.10`；dune-selftest `v5.2` |
| 本轮源文件变更（开发侧已填） | 新增 `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/patches/0002-filteredmovies-r198-no-t9-oppo-ui.patch`（23 文件，+380/-2600；去 T9、全屏筛选+6999 重置、主题变量、只读事务）；插件 `package.mk` 注释；皮肤 `package.mk`/`files/addon.xml`/`files/changelog.txt`/`files/1080p/DialogVideoInfo.xml`（rc157 + 原生 `VideoLibrary.Search`）；`scripts/verify-addon-filteredmovies`、`scripts/smoke-test-dune`；`tools/filteredmovies-r198/test_filter_window.py`；`release-notes-1.0.1R1beta72`；文档两份 |
| 开发侧本地门禁（已填） | `verify-addon-filteredmovies --tarball /tmp/fm-r198-upstream.tar.gz` PASS（sha256/0001→0002 零 fuzz/addon 1.6.3.1/17 py/R196+R198 静态断言/FilterWindow 行为单测/ADDON_PATH）；`test_filter_window.py` PASS；smoke PASS=308 FAIL=0 SKIP=112；`lint.sh -v` FAIL=0 SKIP=1；`verify-kdk --strict` ×2 `0/0/0` PASS；`verify-skin-clean.py` PASS；`skin_button_contract.py` PASS 78；工作树 `pyflakes .` 零输出、XML 全解析通过、无 t9 残留 |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| 0001/0002 补丁是否零 fuzz 应用 / `git apply` 二进制删除结果（WB 填） | |
| 安装树插件版本 1.6.3.1 / T9 文件已消失校验（WB 填） | |
| 皮肤 rc157 / 302 仅 close + `VideoLibrary.Search` / 1080p 无 `launch_t9`（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| `kodi.bin` 是否保留 R192/R197 重编产物 / 时间戳 / ABI 门禁（WB 填） | |
| `verify-addon-filteredmovies` PASS/FAIL（WB 填） | |
| `smoke-test-dune`（镜像级）PASS/FAIL/SKIP（WB 填） | |
| `lint.sh -v` FAIL/SKIP（WB 填） | |
| `verify-kdk --strict` errors/warnings/muted（WB 填） | |
| `verify-skin-clean.py` / `skin_button_contract.py`（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| 真机删除旧 overlay 后筛选页全屏/6 列/重置按钮截图（WB/用户填） | |
| 真机详情页「搜索」弹原生键盘 + 匹配列表截图/日志（WB/用户填） | |
| 真机 OPPO/黑金双主题筛选页与 1112/1113/1115/1116 配色截图（WB/用户填） | |
| 真机回归日志附件（无 T9/Window 1117/DefaultBackground 报错，无 NameError）（WB/用户填） | |
| 站点/更新日志/selftest.txt SHA 同步结果（WB 填） | |
| 真机 R198 验收结论（WB/用户填） | |

## 五、限制说明（不虚报）

- 本机 VM 无 CoreELEC 交叉工具链、无 Kodi 正式构建树、无真机图形环境；未生成固件镜像，未运行 Kodi 进程；未做真机视觉/遥控验证。
- 逻辑验证采用 Python 打桩单测（打桩 `xbmc`/`xbmcgui`/`xbmcvfs`/`xbmcaddon` 模块，覆盖默认态、点击、多选、重置、主题属性切换、状态损坏兜底、ESC 关闭），不替代 Kodi 真实运行时与真机验收。
- `verify-addon-filteredmovies` 的补丁应用验证使用干净上游 tarball（SHA-256 `d37a4f...04b`），`0002` 通过 `git apply --check` 验证；`scripts/unpack` 在构建机是否启用取决于其实际执行路径，已在本机对照其源码确认 `GIT binary patch` 分支存在。
