# R178 海报墙右上角排序下拉视觉重做

日期：2026-12-21  
范围：`packages/mediacenter/kodi-theme-bluray/files/1080p/MyVideoNav.xml`、8 张排序语义图标、皮肤版本/日志、`scripts/smoke-test-dune`  
对应版本：皮肤 `2.0.0~rc144`（基线 `2c6b66c6de`；仅皮肤包，需 WB/用户重编皮肤）

## 1. 问题与根因

用户反馈海报墙右上角下拉框与上一轮播放 OSD「更多」浮层一样，是纯文本、无样式、和 BluRay 皮肤不匹配。

| # | 根因 | 修复 |
|---|---|---|
| 1 | 排序菜单 `group id=9000` 是固定 300×452 `solid.png` 纯色底板 + 2px `focus.png` 描边，没有任何标题层级或圆角卡片 | 去掉固定底板/边框，改为标题卡 + 分隔线 + 8 张独立 `300×44` 圆角卡片行 |
| 2 | 8 个按钮只有文字、无图标，全部居中；按钮 `x=12 width=226` 在 300 宽面板里右侧留 62px、左侧 12px，明显不平衡 | 每行卡片占满 300 宽（左右对齐按钮栏），22px 语义图标在 x=16、文字从 x=52 左对齐 |
| 3 | 菜单项之间无焦点卡片态，也看不出当前排序项 | 焦点行用 `RowFocusBgVar` 圆角卡 + 白字 + `ThemeBrightVar` 图标；已选项通过 `radiobutton` 的 `selected` 切到 `ThemeAccentVar` 亮色图标 |
| 4 | 8 个排序项没有对应语义图标 | 新增 `sort_title/dateadded/year/rating/runtime/lastplayed/playcount/random.png`（96×96 白色 alpha 线稿，`colordiffuse` 随主题染色） |
| 5 | 菜单展开时右上角按钮箭头无状态反馈 | 展开时箭头切 `ThemeBrightVar`，收起时 `ThemeSecondaryVar` |

## 2. 实现要点

- **排序按钮 23** 保持 `posx=1466 posy=150 w=220 h=52` 胶囊；`sort_icon.png` 左、`sort_arrow_down.png` 右；箭头新增按 `Skin.String(sortmenu)==open` 切换亮/次色的两枚 `image`（不占焦点链）。
- **排序菜单** `group id=9000`：
  - 几何：`posx=1386 posy=210 width=300 height=424`；右边界 1686 与排序按钮对齐；顶边距按钮底 8px；高度 = 44 + 8×44 + 7×4 = 424。
  - 标题卡：`300×32` `osd_menu_row.png` + `ThemePanelVar`；`sort_icon.png` 18×22（`ThemeAccentVar`，x=12 y=5）；标题 `$LOCALIZE[31805]`（`Small`、`ThemeBrightVar`、x=40）；分隔线 `300×1` `ThemeDividerVar` y=36。
  - 8 行 `radiobutton`：尺寸 `300×44`，y 依次 `44/92/140/188/236/284/332/380`（间隙 4）；`font Small`、`align left`、`aligny center`、`textoffsetx=52`；`texturefocus` = `osd_menu_row_focus.png` `RowFocusBgVar`，`texturenofocus` = `osd_menu_row.png` `ThemePanelVar`；`focusedcolor` = `ThemeFocusVar`。
  - 图标：`radiowidth=22 radioheight=22 radioposx=16 radioposy=11`；四态：off-nofocus `ThemeSecondaryVar`、on-nofocus `ThemeAccentVar`、off-focus `ThemeBrightVar`、on-focus `ThemeBrightVar`。
  - 已选条件：`9101` title、`9102` dateadded（含空值兜底）、`9103` year、`9104` rating、`9105` runtime、`9106` lastplayed、`9107` playcount、`9108` random。
  - 保留全部既有行为：`Container.SetSortMethod(7/40/16/17/9/41/42/45)`、`Skin.SetString(ui.sort,...)`、`Skin.SetString(sortmenu,close)`、`SetFocus(23)`，以及上下循环与左右自环焦点链；id 仍为 `9101..9108`。
- **新图标**（96×96 透明底白色线稿，圆角描边）：`sort_title.png`（标题三行）、`sort_dateadded.png`（日历+加号）、`sort_year.png`（日历网格）、`sort_rating.png`（五角星）、`sort_runtime.png`（时钟）、`sort_lastplayed.png`（回溯时钟）、`sort_playcount.png`（播放圆环）、`sort_random.png`（交叉随机箭头）。
- **版本与文案**：`addon.xml` / `package.mk` 升至 `2.0.0~rc144`，`changelog.txt` 与 `addon.xml <news>` 新增 rc144 条目（压缩 news 长度保持 kdk 0 warning）。
- **回归门禁**：`scripts/smoke-test-dune` 版本断言 rc143→rc144；新增 27f 断言排序菜单为标题卡 + 8 张 300×44 卡片 + 8 张图标文件存在 + 9 处非焦点卡贴图 + 8 处焦点卡贴图 + 排序动作/记忆/收起/回焦/默认空值条件完整。

## 3. 验证结果

| 项目 | 结果 |
|---|---|
| `scripts/verify-kdk` | **PASS**（errors=0 warnings=0 muted=6） |
| `scripts/skin_button_contract.py` | **PASS (78 checks)** |
| `scripts/lint.sh` | **FAIL=0 SKIP=1** |
| `scripts/smoke-test-dune` | **PASS=290 FAIL=0 SKIP=112**（112 条镜像级判据因本机无构建镜像 SKIP） |
| `git diff --check` | 通过 |

## 4. 后续构建与真机验收

1. 仅改皮肤包与图标/自测脚本，**不需要重编 kodi.bin**；WB 增量编译时强制重编 `kodi-theme-bluray`（删该包 stamp/build 或 `scripts/rebuild kodi-theme-bluray`）即可。
2. 产物核验：镜像内 `/usr/share/kodi/addons/skin.bluray/addon.xml` 为 `2.0.0~rc144`；`1080p/MyVideoNav.xml` 含 `sort_title.png`、`<width>300</width><height>424</height>`；8 张 `media/sort_*.png` 均存在。
3. 真机验收点：
   - 进入影片库海报墙 → 焦点移到右上角「添加时间」胶囊 → 按确认/下键展开排序菜单：标题卡「排序方式」+ 排序图标 + 分隔线；8 张独立圆角卡片、左侧语义图标、左对齐文字；不再出现 300×452 纯黑底板和右 62px 空边；
   - 上下移动焦点：焦点行变 `RowFocusBgVar` 高亮卡 + 白字 + 亮色图标；当前排序项图标始终以 `ThemeAccentVar` 亮色标识；
   - 选中「标题/添加时间/年份/评分/片长/最近播放/播放次数/随机」均能正常排序、记忆并自动收起回焦按钮；
   - 菜单展开时右上角按钮箭头变亮色；黑金/OPPO 双主题切换颜色正确；
   - 菜单渲染在海报墙之上，不被海报遮挡。

## 5. 未完成/限制

- 本 VM 无 Kodi ARM 构建树，无法产出新镜像或真机截图；以上为 XML/门禁/资源级验证。
- 合成设计预览见交付附件 `R178-Poster-Sort-Preview.png`（按 rc144 皮肤资源合成，**非真机截图**，仅用于确认布局与配色方向）。