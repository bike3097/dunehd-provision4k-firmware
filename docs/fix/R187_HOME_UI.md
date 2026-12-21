# R187 主界面真实 OPPO UDP-203 布局与电源按钮重做

> R188/R189 后续变更：左上 oppo 字标已按官方实测改为 192×30、位置 (80,60)，并抽成公共 include `OppoWordmark` 供主页/加载页/详情页统一调用；本文件保留 R187 当时改动记录。

## 目标

按真实 OPPO UDP-203 主页布局优化皮肤主界面（`Home.xml`，窗口 10000），并更换右上角电源按钮样式，解决旧版主界面观感不真实、右上电源金边大块与 OPPO 蓝色玻璃风格不统一的问题。

## 审计结论

1. **旧主界面与真实 OPPO 主页差异**
   - 旧版左上为「蓝光」金条品牌 + 宣传水印 + 皮肤版本调试号，顶部还有整屏 220px 暗幕；真实 UDP-203 主页左上只有白色 `oppo` 字标，壁纸完整通透。
   - 旧版底部为实色深蓝渐变条 + 金色收边线；真实 UDP-203 底部为半透明冷灰蓝玻璃栏，选中项为向上凸出栏面的主题蓝渐变方块，白图标白字。
   - 旧版选中项 260×220 整个方块位于栏内（y=860 起），无抬升层次；且采用白底黑图标 `_f_neutral.png` + `colordiffuse` 染色，OPPO 主题下会出现蓝底黑图标，与真机白图标不一致。
   - 旧版右上电源按钮为 96×128 金边深色圆角块 + 大号电源符号（`icon_power_f/n.png`），与 OPPO 蓝主题不统一且视觉笨重。
2. **主题兼容**
   - Kodi `<texturefocus>` 文件名不展开运行时 `$VAR`，且一个按钮只能有一张焦点贴图；若把抬升底座与图标烘焙在同一张图中，无法按主题切换染色。
   - 方案：把「抬升底座」拆为按钮下层的独立 260×300 白色渐变图片 `home_focus_tile.png`，由 `NavFocusColorVar` 运行时染成 OPPO 蓝 / 黑金金；按钮自身只画白色线条图标 `nav_<key>_f.png`，用 `NavFocusTextVar` 染色（OPPO=白、黑金=深色），文字同变量；常态 `nav_<key>_n.png` 为白色线条图标。
   - 7 个槽位各放一枚 `HomeFocusTile`（位于 grouplist 之前，保证渲染在按钮下层），仅在该槽位当前可见按钮获得焦点时显示（`Control.HasFocus(...)` 9 个候选 id 或条件）。
3. **资源清理**
   - 旧 9 组 `nav_*_f_neutral.png`（18 枚中的焦点部分）与旧 `icon_power_f/n.png` 均已无引用，删除；不再保留死文件。
   - `HomeTintVar` 只被旧主页色罩引用，色罩移除后变量成死变量，一并删除。

## 改动内容

1. `packages/mediacenter/kodi-theme-bluray/files/1080p/Home.xml`
   - 左上角改为 `oppo_wordmark.png`（x78 y48 160×45，白字标）；删除「蓝光」品牌、宣传水印、皮肤版本调试文字、顶部 `SolidRect` 暗幕与 `TopBar` include；中央保持完整纯壁纸。
   - 右上时间/日期改为 Menu/Small 字体、右对齐（x1370 宽 400，右缘 1770），弱化不与壁纸抢眼。
   - 电源按钮 id=1200 改为 64×64 圆形玻璃按钮（x1816 y42，右缘 1880 距屏边 40，与时间日期留 46px 间距）：`home_power_n.png` 失焦半透明深蓝圆 + 细白环 + 白色电源符号；`home_power_f.png` 聚焦蓝渐变实心圆 + 亮蓝外发光 + 白环；保持 `ActivateWindow(ShutdownMenu)` 与 `onup 1200 / ondown 50` 焦点链路。
   - 底部导航条改用新 `nav_bar_bg.png`（半透明冷灰蓝玻璃渐变，顶部 1px 高光边），删除底部 `GoldRule` 金线。
   - grouplist 50 改为 x50 y780 1820×300（7×260 列）；其前插入 7 枚 `HomeFocusTile`，从 y=780 起向上抬升 80px（栏顶 y=860）。
   - 按钮贴图改为 `nav_<key>_f.png` / `nav_<key>_n.png`，文字偏移 208。
2. `packages/mediacenter/kodi-theme-bluray/files/1080p/Includes.xml`
   - `NavFocusStyle` 更新为 260×300，焦点图标 `nav_$PARAM[key]_f.png` 用 `NavFocusTextVar` 染色，常态 `nav_$PARAM[key]_n.png`，`textoffsety=208`。
   - 新增公用组件 `HomeFocusTile`（x 参数 + visible 参数，260×300 图片 + `home_focus_tile.png` + `NavFocusColorVar`）。
3. `packages/mediacenter/kodi-theme-bluray/files/1080p/Variables.xml`
   - 删除死变量 `HomeTintVar`；更新导航焦点配色注释。
4. 资源
   - 新增 `home_power_n.png` / `home_power_f.png`（96×96，4×4 超采样抗锯齿）、`home_focus_tile.png`（260×300 白色渐变+顶部高光，供主题染色）。
   - `nav_bar_bg.png`（1920×220）重绘为平滑半透明玻璃渐变（纯渐变生成，无 SVG 条纹）。
   - 重做 9 组 `nav_<key>_n.png` 与新增 9 组 `nav_<key>_f.png`（260×300 白色线条图标）；删除旧 `_f_neutral.png` 9 枚与 `icon_power_f/n.png` 2 枚。
5. 版本与门禁
   - 皮肤版本升至 `2.0.0~rc150`（`files/addon.xml`、`package.mk`、`changelog.txt`、`addon.xml <news>`）。
   - `scripts/smoke-test-dune` 更新版本断言（rc150）、导航贴图检查（`_f.png`）并新增 34r187 回归：顶栏 oppo 字标/无旧品牌水印/时间日期对齐、电源按钮坐标贴图动作、玻璃底栏无金线、7 枚抬升底座顺序与坐标、NavFocusStyle 契约、全部图片尺寸与旧资源清理、NavFocusColorVar 主题色。

## 本轮验证

| 检查项 | 结果 |
|---|---|
| `ant -f verify/build.xml validate audit kdk`（连续 2 次） | BUILD SUCCESSFUL；XML 81 项 PASS；audit 全 PASS（var 92 / include 542 / texture 468 / po 262 / focus 201）；kdk 3.4.0 `errors=0 warnings=0 muted=0` |
| `bash scripts/lint.sh -v` | PASS，`FAIL=0 SKIP=1`（Python/Shell/C/ASan 8 组/kdk 全通过；aarch64 交叉工具链未安装 SKIP） |
| `bash scripts/smoke-test-dune`（连续复测） | `PASS=296 FAIL=0 SKIP=112`（含新增 34r187 回归） |
| `git diff --check` | PASS |

本轮未改 C/C++ 源码，无新增内核补丁。

## 真机验收（需 WB 重新构建镜像）

1. 主界面：左上仅白色 oppo 字标，壁纸完整无顶栏暗幕；右上时间/日期与圆形玻璃电源位置协调，遥控焦点移到电源时变蓝渐变发光，按 OK 打开关机菜单。
2. 底部：半透明冷灰蓝玻璃栏，无金线；当前选中项为 260×300 主题蓝渐变块、向上凸出栏顶 80px，白色线条图标 + 白字；左右切换时底座跟随焦点的槽位平滑移动。
3. 切换黑金主题：底栏使用 `nav_bar_bg_gold.png`，抬升底座随 NavFocusColorVar 变金色，图标与文字转深色，保持主题一致。
4. 7 个槽位（含自定义切换入口）均能正常显示对应图标与文字，焦点上/下链路（底部→电源→底部）正常。
