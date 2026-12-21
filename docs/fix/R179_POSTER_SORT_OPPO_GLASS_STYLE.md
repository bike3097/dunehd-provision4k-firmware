# R179 海报墙排序下拉：按 OPPO UDP-203 官方菜单样式重做

日期：2026-12-21  
范围：`packages/mediacenter/kodi-theme-bluray/files/1080p/MyVideoNav.xml`、`media/sort_panel_border.png`、`media/sort_dot.png`、删除 R178 的 8 张 `sort_*.png`、皮肤版本/日志、`scripts/smoke-test-dune`  
对应版本：皮肤 `2.0.0~rc145`（基线 `7d18d6f1e8`；仅皮肤包，需 WB/用户重编皮肤）

## 1. 用户反馈与调整方向

用户看过 R178 预览后反馈：**“文字和边框大小检查，还有样式不好看，可以参考 oppo 官方的布局样式”**。

对照 OPPO UDP-203 官方菜单实拍（设置两栏、字幕/语言选项列表）与仓库既有 OPPO 风格实现（`SettingsCategory.xml`）确认官方特征是：

- 透明/半透明深色玻璃面板，**1px 细浅色边框**，不是厚描边；
- **平铺列表行**，没有一层层独立的圆角卡片/间隙；
- 标题左对齐、正文左对齐，行间极细 1px 分隔线；
- 当前/选中项用**整行扁平高亮条**，选项前可有**小圆点**标记；
- 文字大小克制，列表行字高约为行高的 45%–55%。

R178 的“标题卡 + 8 张 300×44 圆角卡片 + 22px 图标 + 4px 卡片间隙”属于社区影库卡片风，不是 OPPO 官方布局，本轮整体替换。

## 2. R179 实现（MyVideoNav.xml）

### 2.1 排序下拉面板 group id=9000

几何：`posx=1346 posy=210 width=340 height=416`；右边界 `1686` 与排序按钮对齐；高度 = 标题 `48` + `8×46`。

| 元素 | 规格 | 说明 |
|---|---|---|
| 玻璃底板 | 340×416，`ThemePanelNoFocusVar`（OPPO 为 `CC1A2B40`，黑金为 `CC16161A`）+ 30% 冷黑 `4D000000` 压底 | 总不透明度约 86%，亮海报上文字仍可读，同时保留 OPPO 玻璃透感 |
| 外边框 | `sort_panel_border.png` 340×416，1px 白色 alpha 38%，方角，最上层绘制 | 对齐 OPPO 官方细边框，不会盖住焦点行、也不被焦点行盖住 |
| 标题行 | 48 高；18×22 `sort_icon.png`（`ThemeSecondaryVar`，x=20 y=13）+ `$LOCALIZE[31805]`「排序方式」（默认 Body 27px 白色，x=48，`aligny=center`） | 左对齐，无独立标题卡；标题行底 1px `40FFFFFF` 分隔线 y=47 |
| 列表行 | 8 行 `radiobutton` id=9101..9108，每行 340×46，无卡片底/无圆角块/无间隙；y=48+46×i | 行间 1px `1FFFFFFF` 细分隔线 x=16..323，共 7 条 |
| 行文字 | `Small` 23px、白色、左对齐 `textoffsetx=40`、`aligny=center` | 字高/行高 = 23/46 = 50%，对齐 OPPO 设置行比例（30/64 ≈ 47%） |
| 当前排序项 | `radiowidth=8 radioheight=8 radioposx=20 radioposy=19`；`sort_dot.png` 白色圆点（48×48 源图缩 8px） | 非焦点 `ThemeAccentVar`（OPPO 蓝 `5C93C8` / 黑金 `C8A85C`），焦点 `ThemeFocusVar` 白色；未选中态四态贴图透明（`white.png` + `colordiffuse="transparent"`） |
| 焦点行 | `texturefocus` = `row_focus_l.png` 蒙版 × `RowFocusBgVar`（OPPO `2E6DA4` / 黑金 `243B57`），铺满 340×46，圆角约 4px；`focusedcolor=ThemeFocusVar` 白字 | 与设置页 `SettingsCategory.xml` 同一套扁平焦点条，不再使用独立圆角卡片 |
| 排序行为 | 保留 9101..9108 的 `Container.SetSortMethod(7/40/16/17/9/41/42/45)`、`Skin.SetString(ui.sort,...)`、`Skin.SetString(sortmenu,close)`、`SetFocus(23)`、上下循环、左右自环；9102 仍含 `ui.sort` 空值兜底 | 行为零改动 |

### 2.2 排序触发按钮 id=23 与图标

- R178 为 `220×52` `button_capsule.png` 胶囊 + 居中文字；R179 改为 `posx=1466 posy=152 width=220 height=48` 扁平框：
  - `texturefocus` = `row_focus_l.png` × `RowFocusBgVar`；`texturenofocus` = `row_focus_l.png` × `ThemePanelNoFocusVar`（无描边，仅换底块色）；
  - `<align>left</align>` + `<textoffsetx>46</textoffsetx>`，文字从 x=1512 开始；`focusedcolor=ThemeFocusVar`；
  - 左侧 `sort_icon.png` 18×22 移到 x=1484 y=165（`ThemeSecondaryVar`）；右侧 `sort_arrow_down.png` 16×10 移到 x=1652 y=171（展开 `ThemeBrightVar` / 收起 `ThemeSecondaryVar`）；
  - 文字/图标/箭头间距：图标右 1502 → 文字 1512（10px）；右边界 1686，箭头右 1668（18px 内边距）。
- 按钮与面板右边界统一 1686；按钮底 200 → 面板顶 210（10px 间距）。

### 2.3 资源增删

- 新增：`media/sort_panel_border.png`（340×416，1px 白色 alpha 38% 方角边框，+antialias 生成，像素级 1px）；`media/sort_dot.png`（48×48 白色实心圆，用于 8px 选中圆点）。
- 删除：R178 新增的 `sort_title.png` / `sort_dateadded.png` / `sort_year.png` / `sort_rating.png` / `sort_runtime.png` / `sort_lastplayed.png` / `sort_playcount.png` / `sort_random.png`（OPPO 官方布局不使用语义图标，避免死资源）。
- 保留：`sort_icon.png`（按钮和面板标题共用）、`sort_arrow_down.png`。

### 2.4 版本与门禁

- `addon.xml` / `package.mk` 升至 `2.0.0~rc145`；`changelog.txt` 新增 rc145 条目；`addon.xml <news>` 加 rc145 并裁掉 rc137–rc134 旧条目，news 长度 1191 字符（<1500，kdk 0 warning）。
- `scripts/smoke-test-dune`：版本断言 rc144→rc145；27f 改写为 R179 断言：group 尺寸 340×416、8 行 340×46、`row_focus_l.png` ×8、`sort_dot.png` ×16 且与 `textureradioon` 数量一致、`sort_panel_border.png` ×1、无 `osd_menu_row`/`button_capsule`、`radiowidth=8`、`textoffsetx=40`、按钮 23 为 220×48 + `textoffsetx=46`、旧 8 张排序图标文件不存在、排序动作/记忆/收起/回焦/默认空值条件完整。

## 3. 文字与边框尺寸检查

| 项 | R178 | R179 | 判定 |
|---|---|---|---|
| 面板/卡片边框 | 卡片贴图带边缘层叠 | 面板统一 1px 白 alpha 38% 细边框；行无边框 | 对齐 OPPO 细边框，无厚描边 |
| 列表行高 | 44 + 4 间隙 | 46，连续通铺 | 更接近官方密排列表 |
| 行文字 | Small 23 / 44（52%） | Small 23 / 46（50%） | 与 OPPO 设置行 30/64（47%）同量级 |
| 面板标题 | Small 23（比正文小） | Body 27（比正文大 4px） | 层级正确 |
| 选中标记 | 22px 图标色变 | 8px 圆点，x=20..28，文字 x=40（12px 间距） | 对齐 OPPO 左侧小圆点 |
| 按钮 | 220×52 胶囊、居中 | 220×48 扁平块、左对齐（46px 缩进） | 与面板行高/边距统一 |
| 面板宽度 | 300 | 340（右边界对齐 1686） | 行文字不挤，与按钮同右边界 |

## 3.1 双主题一致性核验

结论：**统一**。排序下拉与按钮没有写死任何 OPPO 蓝/黑金金，全部随 `ui.theme` 走主题变量；且焦点块、面板底、文字色与仓库既有 `SettingsCategory.xml` / `Defaults.xml` 的同一套变量一致。

| 部件 | 使用变量 | OPPO 主题（ui.theme=1） | 黑金主题（ui.theme=0） |
|---|---|---|---|
| 面板玻璃底 | `ThemePanelNoFocusVar` | `CC1A2B40` | `CC16161A` |
| 面板压底 | 中性黑 `4D000000` | 30% 黑 | 30% 黑 |
| 排序按钮非焦点底 | `ThemePanelNoFocusVar` | 半透明深蓝 | 半透明暖黑 |
| 排序按钮焦点底 / 行焦点条 | `RowFocusBgVar`（与 `Defaults.xml` button/radiobutton 默认焦点、与 `SettingsFocusBgVar` 当前同值） | `FF2E6DA4` | `FF243B57` |
| 标题/正文/按钮文字 | `ThemePrimaryVar`；焦点文字 `ThemeFocusVar` | 白色 | 暖白 `F2EFE6` / 焦点纯白 |
| 排序图标、副标题 | `ThemeSecondaryVar` | 浅蓝灰 `D6DEE8` | 暖灰 `9C9A93` |
| 按钮箭头 | `ThemeBrightVar` | 亮蓝 `7FB4E0` | 亮金 `F0D696` |
| 当前排序圆点 | `ThemeAccentVar`（焦点白 `ThemeFocusVar`） | 蓝 `5C93C8` | 金 `C8A85C` |
| 1px 边框、分隔线 | 中性白 alpha 38% / 25% / 12% | 同 | 同（中性细线，不抢主题色） |

- 与既有 OPPO 风格实现对照：`SettingsCategory.xml` 左栏同样用 `ThemePanelNoFocusVar` 做玻璃底，列表焦点同样用 `row_focus_l.png` 蒙版着色；R179 只是把该语言应用到 340×416 的排序下拉，并补上 OPPO 官方截图中的 1px 细边框与选中圆点。
- 黑金主题下焦点条仍是皮肤全局的深蓝 `FF243B57`（与设置页/默认按钮焦点一致，不是本页写死）；面板、标题、箭头、圆点则切回暖金/暖灰，视觉与黑金主题统一。
- 黑金合成预览 `R179-Poster-Sort-Preview-Gold.png`、双主题并排对照 `R179-Theme-Consistency.png`（均按 rc145 资源合成，非真机截图）。

## 4. 验证结果

| 项目 | 结果 |
|---|---|
| `scripts/verify-kdk` | **PASS**（errors=0 warnings=0 muted=6） |
| `scripts/skin_button_contract.py` | **PASS (78 checks)** |
| `scripts/lint.sh` | **FAIL=0 SKIP=1** |
| `scripts/smoke-test-dune` | **PASS=290 FAIL=0 SKIP=112** |
| `git diff --check` | 通过 |

## 5. 后续构建与真机验收

1. 仅改皮肤包与资源，**不需要重编 kodi.bin**；WB 增量编译需强制重编 `kodi-theme-bluray`（清该包 stamp/build 或 `scripts/rebuild kodi-theme-bluray`）。
2. 产物核验：镜像内 `skin.bluray/addon.xml` 为 `2.0.0~rc145`；`1080p/MyVideoNav.xml` 含 `<width>340</width><height>416</height>`、`sort_panel_border.png`、`sort_dot.png`；`media/sort_panel_border.png`、`media/sort_dot.png` 存在，R178 的 8 张 `sort_*.png` 不存在。
3. 真机验收点：
   - 海报墙右上角显示 220×48 扁平「添加时间」按钮（左排序图标 + 左对齐文字 + 右箭头），不再是被拉长的胶囊；
   - 展开后为 340×416 深色半透明玻璃面板 + 1px 细白边框；标题行「排序方式」左对齐；8 行通铺、1px 细分隔线、Small 23px 文字，无独立圆角卡片、无 22px 图标；
   - 当前排序项左侧显示 8px 圆点（非焦点 OPPO 蓝 / 黑金金）；焦点行整行蓝色扁平高亮条 + 白字 + 白色圆点（若当前项即焦点）；
   - 上下移动焦点条与分隔线/边框互不遮挡；选择任一排序方式正常排序、记忆并收起回焦按钮；菜单仍在海报墙上层；
   - 黑金/OPPO 双主题切换：面板、焦点条、圆点、箭头颜色随 `ui.theme` 正确变化。

## 6. 未完成/限制

- 本 VM 无 Kodi ARM 构建树，无法产出新镜像或真机截图；以上为 XML/资源/门禁级验证。
- 合成设计预览见交付附件 `R179-Poster-Sort-Preview.png`（按 rc145 皮肤资源合成，**非真机截图**，仅用于确认布局、文字与边框比例）。
