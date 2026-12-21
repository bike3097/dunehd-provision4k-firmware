# R190 代码审计清理与 WB 交接准备

日期：2026-12-21
基线：`7e701ce795`（R189）
分支：`coreelec-21-cpm`

## 审计范围

R183–R189 变更（Emby 补丁 R183/R184、R185 容器点击内核补丁、R186 详情页与 dune-control 收藏、R187–R189 主界面/字标 UI）及皮肤元数据、公用 include、构建/编译门禁脚本、旧文档一致性。

## 本轮审计发现并修复

1. **死代码：TopBar 内永不可见的旧「蓝光」品牌控件**
   - `Home.xml` 自 R187 起不再调用 `TopBar`，但 `Includes.xml` 的 `TopBar` 里仍保留仅 `System.CurrentWindow=Home` 可见的竖条与 `$LOCALIZE[31000]` 品牌文字；Home 已自绘 oppo 字标，这两个控件没有任何窗口可显示。
   - 修复：删除两控件，`TopBar` 仅保留二级页面时钟/日期；更新注释；smoke 增加断言 `$LOCALIZE[31000]` 不得再出现在 `Includes.xml`。
2. **皮肤元数据描述过期**
   - `addon.xml` 中英文 description 仍写「主界面中央带 BLU-RAY 蓝光品牌标识」「底部大图标栏（光盘/音乐/图片/视频/网络/设置/收藏）」，与 R187–R189 后的真实布局不符。
   - 修复：改为当前 oppo 字标/时间/圆形玻璃电源/半透明玻璃导航栏（影片/剧集/音乐/图片/网络/设置/收藏）/详情页/双主题描述；皮肤版本 `2.0.0~rc153`，`<news>` 保持在 1500 字符内。
3. **编译门禁遗漏 R185 内核补丁**
   - `tools/emby-r146/compile_check_all.sh` 此前只零 fuzz 应用 FastVFS + Emby 两补丁并编译受检 cpp，未覆盖 R185 新增的 `kodi-105-video-nav-info-click.patch`（修改 `xbmc/guilib/GUIBaseContainer.cpp`）。
   - 修复：纳入第三补丁按序应用并传给 `compile_check.py`（产物仍隔离临时目录，校验 `.rej/.orig`）；smoke 同步断言三补丁传入。
4. **历史文档补注**
   - `R186_VIDEO_INFO_UI.md` 增加 R189 后续变更说明（旧 `detail_brand_oppo_cinema.png` 已删，改用公共 `OppoWordmark` + `CINEMA` 本地化标签）。
   - `R187_HOME_UI.md` 增加 R188/R189 后续变更说明（字标改为 192×30/(80,60)，抽成公共 include）。

## 本轮验证（本机 VM）

| 检查项 | 结果 |
|---|---|
| `ant -f verify/build.xml validate audit kdk`（连续 2 次） | BUILD SUCCESSFUL；kdk 3.4.0 `errors=0 warnings=0 muted=0` |
| `bash scripts/lint.sh -v` | PASS；`FAIL=0 SKIP=1`（仅缺 aarch64 交叉工具链） |
| `bash scripts/smoke-test-dune`（带 Ant PATH，连续 2 次） | `PASS=298 FAIL=0 SKIP=111`（无镜像产物，镜像级判据 SKIP） |
| 当前 `kodi-102-native-emby.patch` 干净基线 `patch --fuzz=0` | PASS，无 reject |
| 当前 `kodi-105-video-nav-info-click.patch` 在干净基线上 dry-run | PASS，无冲突 |
| Emby 宿主单测（`tools/emby-r146/run_tests.sh`，R183/R184 补丁源码） | `PASS=78 FAIL=0` |
| `git diff --check` | PASS |

## 本机无法完成（已写入 WB 交接文档）

- 无 aarch64 交叉工具链，`scripts/asan-aarch64.sh` 与 lint 交叉 ASan 为 SKIP。
- 无 CoreELEC/Kodi 构建目录与 `compile_commands.json`，`compile_check_all.sh` 无法完整执行（含新增 `GUIBaseContainer.cpp` 编译检查）；R185 内核补丁仅完成 dry-run/静态断言，尚未真编译/链接/真机点击验证。
- 无真机，R183–R189 的 Emby 缓存清理、详情页按键与收藏、主界面/加载页/详情页 UI 均需构建镜像后验收。
- 版本单点 `DUNE_RELEASE_TAG` 仍为 `1.0.1R1beta70`（beta70 已发布且产物不含 R183–R190），需 WB 发布时升级 beta71 并同步站点/发布说明。

交接执行清单见 `docs/wb-handoff-consolidated-R190.md`。
