# R180 皮肤复测与 OSD 玻璃列表重做：R177 更多浮层 + R179 排序下拉终检

日期：2026-12-21  
范围：`packages/mediacenter/kodi-theme-bluray/files/1080p/VideoOSD.xml`、`MyVideoNav.xml`、`Variables.xml`、`media/` 边框资源、`addon.xml`、`package.mk`、`changelog.txt`、`scripts/smoke-test-dune`  
对应版本：皮肤 `2.0.0~rc146`（基线 `4c1f849936`；仅皮肤包，无需重编 `kodi.bin`，真机需强制重编 `kodi-theme-bluray`）

## 1. 本轮目标

用户要求：**复测前两轮皮肤功能（R177 播放 OSD「更多」浮层、R178/R179 海报墙排序下拉）是否存在 bug；本轮重点检查皮肤相关功能、界面优化和布局美化、方框文字大小与字体样式；最后做 kdk 检查修复与复测，无问题后推送源码。**

复测结论：R177/R179 的视觉方向（OPPO 官方半透明玻璃列表）保留，但发现两类真实功能缺陷（详见第 2 节），且 OSD「更多」主面板/画质子面板仍是 R177 的旧卡片风，与本轮 R179 排序下拉及设置页的 OPPO 玻璃语言不统一。本轮一次修复以下问题：

1. OSD 主菜单焦点进入「画质」三档子菜单后主菜单消失（导航断链）；
2. 画质子菜单固定 `posy=403`，不随上方可选行显隐移动，与「画质」行错位；
3. OSD 更多/画质子菜单与 R179 OPPO 玻璃列表不统一（圆角卡片 + 无边框 + 大图标）；
4. 海报墙排序下拉在焦点离开到顶栏/底栏后仍挂屏、左右键自环不能返回触发按钮、残留 `sortmenu=open` 导致再次进入焦点错乱。

## 2. 复测发现的缺陷与根因

### 2.1 缺陷 A：画质子菜单聚焦时「更多」主菜单消失

- 旧 `group id=70102` 的 `<visible>` 只列举主菜单行焦点（含 70013「画质」行），未包含 `Control.HasFocus(70031/70032/70033)`。
- 用户按右键从「画质」进入「转 DV / 转 HDR10 / 转 SDR」后，焦点落在 70031..70033，主菜单条件不成立 → 主面板整体隐藏，只剩子菜单悬空。
- 修复：`70102` 的 `<visible>` 追加 `Control.HasFocus(70031) | Control.HasFocus(70032) | Control.HasFocus(70033)`，与子菜单 `70104` 的可见条件形成对称闭环；子菜单按左键 `onleft=70013` 回到画质行。

### 2.2 缺陷 B：画质子菜单与「画质」行垂直错位

- 旧 `group id=70104` 固定在 `posy=403`，不感知「播放列表(70018)」「碟片菜单(70019)」「TinyPPI(70023)」等可选行的显隐；非直播电影下「画质」行会因上方行数变化而上移 46/92px，子菜单仍停在原处。
- 修复：`70104` 改为默认 `posy=480`（无播放列表电影，画质行为第 5 项，行中心 `318+48+4×46+23=573`，与子面板中心 `480+93=573` 对齐），另加两条 0ms conditional slide：
  - `condition="VideoPlayer.Content(LiveTV)"`：偏移 `-92`，绝对 `posy=388`，子面板中心 `481`，对齐 LiveTV 画质行中心（第 3 项：`318+48+2×46+23=481`）；
  - `condition="!VideoPlayer.Content(LiveTV) + Control.IsVisible(70018)"`：偏移 `+46`，绝对 `posy=526`，子面板中心 `619`，对齐播放列表可见时画质行中心（第 6 项：`318+48+5×46+23=619`）。

### 2.3 缺陷 C：排序下拉焦点逃逸与按键自环（R179 遗留）

- `group id=9000` 仅按 `Skin.String(sortmenu)=open` 显示，焦点上到顶栏/下到底栏后菜单不收起，悬在画面上；再次回到排序按钮可能残留展开态。
- 8 个排序行 `onleft/onright` 为自环 `910x`，按左右键不能回到触发按钮 23，只能上下循环。
- 修复：
  - `group 9000` 外层可见条件保持 `String.IsEqual(Skin.String(sortmenu),open)`；内层新增无 id 焦点守卫 group，`<visible>Control.HasFocus(23) | 任一 910x</visible>`，焦点离开菜单域立即隐藏；
  - 按钮 23 增加 `<onfocus>Skin.SetString(sortmenu,close)</onfocus>`，复位残留 open；展开箭头可见条件 `open + HasFocus(23)`，收起箭头 `!open | !HasFocus(23)`；
  - 8 行 `onleft/onright` 统一改为 `23`，左右键返回触发按钮；`onup/ondown` 循环、点击排序/记忆/`sortmenu=close`/`SetFocus(23)` 原样保留。

## 3. R180 视觉实现：统一为 OPPO 官方玻璃列表

视觉基准与 R179 排序下拉一致：半透明深色玻璃底板 + **1px 白色 alpha 38% 细边框** + 48 高标题条（左对齐标题 + 标题分隔线）+ 平铺 46 高列表行（无卡片/无间隙）+ 行间 alpha 12% 细分隔线 + 整行扁平蓝色焦点条 `row_focus_l.png` + 20px 缩进图标 + Small 23px 左对齐文字。

### 3.1 播放 OSD「更多」主面板（group id=70102 / grouplist id=70103）

| 元素 | R177 | R180 | 说明 |
|---|---|---|---|
| 面板几何 | 380×554，无边框半透明黑 | `posx=1100 posy=318 width=380`，高度按可见行数 416/462/508/554 | 位置不变，高度自适应 |
| 玻璃底板 | `ThemePanelNoFocusVar` 等 | `OsdMenuGlassVar`（OPPO `DB18283C` / 黑金 `DB151518`），约 86% 不透明 | 单层 `solid.png`，不随行数叠层，行背景无缝 |
| 外边框 | 无 | 5 张边框：`osd_menu_border_{416,462,508,554}.png`，1px 白 alpha 38% 方角，y=47 标题分隔线 alpha 25%，行分隔线 alpha 12% | 随可见行数切换，标题/行分隔线烘焙在边框层最上方，不遮焦点行 |
| 标题行 | 纯文本标题 | 48 高：20×20 `osd_star.png`（`ThemeAccentVar`，x=20 y=14）+ `$LOCALIZE[31437]`「更多」Body 27px 白色，x=48 y=0 w=310 h=48 `aligny=center` | 与 R179 排序面板同规格 |
| 列表行 | 15 行 380×48 独立圆角卡片、26px 图标、Body 27 | 15 行全部 380×46、无 itemgap、无卡片底；`texturefocus=row_focus_l.png × RowFocusBgVar`，移除 `texturenofocus` | 行高/字高 = 46/23 = 50%，对齐 R179 |
| 行文字 | Body 27、居中/右对齐 | `Small` 23px、左对齐 `aligny=center`、`textoffsetx=56`、白字 | 与 R179 排序行同字体字号 |
| 行图标 | 26×26 | 24×24，`radioposx=20 radioposy=11`，四态色保留（非焦点 `ThemeSecondaryVar` / 焦点 `ThemeBrightVar`） | 图标与文字间距 56-20-24=12px |
| 行序/行为 | 15 行 | 行序、labels、onclick、visible 全部原样保留 | 行为零改动 |

高度自适应组合（`70102` 内 8 个互斥条件组，各含 `solid.png × OsdMenuGlassVar` + 对应边框）：

- 基础 8 行（非 LiveTV：停止/静音/音轨/视频设置/画质/播放信息/书签/播放器设置；LiveTV：停止/音轨/画质/播放信息/播放器设置/录/频道/指南）= 416；
- `+1` 可选行（播放列表 70018 / 碟片菜单 70019 / TinyPPI 70023 三选一）= 462；
- `+2` 可选行 = 508；`+3` = 554；
- A=播放列表、B=碟片菜单、C=TinyPPI 在非 LiveTV 下可共存，LiveTV 下 A/B 恒不可见，因此统一公式 `8 + A + B + C`。

### 3.2 画质三档子面板（group id=70104 / grouplist id=70105）

| 元素 | R177 | R180 |
|---|---|---|
| 几何 | 固定 `posy=403`，无边框 | `posx=1492 posy=480 width=220 height=186`，按 LiveTV / 播放列表条件 0ms 平移到 388 / 526 |
| 可见性 | 焦点 70013/70031/70032/70033 | 保持，且新增主面板对 70031..70033 的焦点兼容 |
| 玻璃底/边框 | 旧卡片 | `OsdMenuGlassVar` + `osd_quality_border_186.png`（1px 白 alpha 38%，标题 y=47 分隔线 alpha 25%，行分隔线 alpha 12%） |
| 标题 | 纯文本 | 48 高：20×20 `osd_vs10_dialog.png`（`ThemeSecondaryVar`，x=20 y=14）+ `$LOCALIZE[31434]`「画质」Body 27px 白字 x=48 y=0 w=156 h=48 `aligny=center` |
| 列表行 | 3 行旧卡片 | 3 行 220×46，`Small` 23px、`textoffsetx=56`、`row_focus_l.png`、图标 24×24 at 20,11；`offnofocus=ThemeMutedVar` / `onnofocus=ThemeAccentVar` / `offfocus=ThemeSecondaryVar` / `onfocus=ThemeBrightVar` |
| 行为 | `Action(vs10.*)`、selected、onleft | 全部原样保留，`onleft=70013` 回画质行 |

### 3.3 主题变量（Variables.xml）

新增 `OsdMenuGlassVar`：OPPO `DB18283C`、黑金 `DB151518`，为 R179 `ThemePanelNoFocusVar(80%) + 30% 冷黑` 的等效 86% 不透明合成色。R180 新增/修改的玻璃底、外边框、焦点条、图标四态、标题/正文/分隔线全部走既有主题变量，**没有硬编码颜色**，OPPO 与黑金两套主题自动同步；边框与分隔线只使用白色 + alpha，叠在任一主题玻璃底上对比一致。

### 3.4 文字与字体规格终检

| 用途 | 字体 | 字号 | 行高/框高 | 对齐 |
|---|---|---|---|---|
| 面板标题（更多 / 画质 / 排序方式） | 皮肤字库 `fzltdhk.ttf`（Font.xml Body） | 27px | 48 | 左对齐，`aligny=center` |
| 列表行（15 行 / 3 行 / 8 行） | 同上 Small | 23px | 46 | 左对齐，`aligny=center` |
| 图标 | — | 24×24（排序面板标题 18×22、OSD 标题 20×20） | — | x=20，文字 x=56（排序 x=40） |
| 边框 | 1px 白色 alpha 38% | — | 方角 | 最上层绘制 |

标题 48 / 行 46 / 字号 27+23 三处面板完全一致；没有出现标题大于行高、字贴边、图标与文字重叠或边框遮挡焦点行。

## 4. 资源增删

- 新增：`media/osd_menu_border_416.png`、`osd_menu_border_462.png`、`osd_menu_border_508.png`、`osd_menu_border_554.png`、`osd_quality_border_186.png`。
- 删除：`media/osd_menu_row.png`、`media/osd_menu_row_focus.png`（R177 旧圆角卡片资源，已无引用，`git rm` 清理避免死资源）。
- 保留：`row_focus_l.png`、`solid.png`、`osd_star.png`、`osd_vs10_dialog.png`、`vs10_dv/hdr10/sdr.png` 及全部 OSD 图标。

## 5. 门禁与复测结果

| 检查 | 命令 | 结果 |
|---|---|---|
| kdk 规范校验 | `bash scripts/verify-kdk` | **PASS** errors=0 warnings=0 muted=6 |
| 皮肤按钮契约 | `python3 scripts/skin_button_contract.py` | **PASS**（78 checks） |
| 静态 lint | `bash scripts/lint.sh` | **FAIL=0**（SKIP=1） |
| 全量冒烟 | `bash scripts/smoke-test-dune` | **PASS=290 FAIL=0 SKIP=112** |
| 版本/文案 | `addon.xml` / `package.mk` / `changelog.txt` / `<news>` | rc146，news 长度 1329（<1500） |

smoke 关键断言（全部通过）：

- `[PASS] 更多浮层为 OPPO 玻璃列表(380宽/标题48/行46/Small23/图标24/四档自适应边框)`
- `[PASS] 画质三档为 220×186 OPPO 玻璃子面板(Small23/行46/LiveTV与播放列表行位跟随)`
- `[PASS] 海报墙排序下拉为 OPPO 式玻璃列表(340×416 细边框+8行340×46平铺+8px圆点，排序逻辑不变)`

### 5.1 验证边界与真机验收点

本 VM 没有 Kodi ARM 构建树，无法实际启动 Kodi 运行皮肤；以上为 kdk / XML / 资源级静态校验。以下运行期行为需要真机强制重编 `kodi-theme-bluray` 后验收（无需重编 `kodi.bin`）：

1. 播放电影打开「更多」：按播放列表/TinyPPI/碟片菜单不同显隐，确认面板高度在 416/462/508/554 间切换、边框不露底不裁切；
2. 「更多」中焦点移到「画质」按右键进入三档：确认主面板不消失、子面板中心与「画质」行中心对齐；分别验证普通电影、播放列表打开、LiveTV 直播三种行位；按左键返回画质行；
3. 海报墙排序下拉：焦点上/下离开到顶栏或底栏时菜单立即隐藏；重进时展开箭头状态正确；8 行左右键返回排序按钮；8 个排序动作、记忆与回焦保持原行为；
4. OPPO 主题与黑金主题各走一遍上述 1–3，确认底色/焦点条/图标强调色切换正常；
5. 真机若字宽略溢（投影/字体渲染差异），优先保持 23px 与 `textoffsetx=56`，不要改行高 46。

## 6. 预览图

`R180-OSD-More-Preview.png`（项目根目录，1920×1080）：按皮肤真实资源（`OsdMenuGlassVar` 玻璃底、`osd_menu_border_508.png`、`osd_quality_border_186.png`、`row_focus_l.png`、真实图标与 `fzltdhk.ttf`）合成的设计预览，**非真机截图**。场景：非 LiveTV + 播放列表可见 + TinyPPI 可见 = 10 行（面板高 508）；焦点位于画质子菜单「转 HDR10」(70032)，主面板保持显示，子面板 `y=526` 中心 619 对齐「画质」行中心 619，用于同时展示 R180 的玻璃列表规格与缺陷 A/B 的修复效果。