# R177 播放 OSD「更多」浮层视觉重做

日期：2026-12-21  
范围：`packages/mediacenter/kodi-theme-bluray/files/1080p/VideoOSD.xml`、皮肤版本/日志、`files/media/osd_menu_row*.png`、`scripts/smoke-test-dune`  
对应版本：皮肤 `2.0.0~rc143`（基于 beta69 源码基线 `100725920d`；需 WB/用户重编皮肤包）

## 1. 问题与根因

实拍反馈：播放 OSD「更多」浮层是一个 380×588 的半透明纯黑底板，里面只有居中纯文字；右侧每一行都出现「关」，底部还有大块留白，与 BluRay 黑金/OPPO 双主题皮肤不匹配。

| # | 根因 | 修复 |
|---|---|---|
| 1 | `radiobutton` 未设置 `radiowidth`/`radioheight` 时，Kodi 会走默认的 label2 on/off 文本渲染；中文字符串为「关」，于是每行右侧自动多出一个「关」 | 每行显式设置 `radiowidth`/`radioheight`，并提供四态 radio 图标纹理；设置尺寸后 Kodi 不再渲染自动 on/off 文案 |
| 2 | 原浮层是固定 380×588 的 `solid.png` 底板 + 上下 2px 强调线；15 行共用 `Small`/居中对齐/无图标，行高 52，9 个可见项时底部空 104px | 去掉固定底板；改为顶部标题卡 + 15 张独立圆角卡片，每行 `380×48`、行间隙 4、26px 左图标 + `Body` 左对齐文字；可见行数少时卡片自然收短 |
| 3 | 每行没有主题态区分，焦点只换底块 | 非聚焦卡片 `ThemePanelVar`、文字 `ThemePrimaryVar`、图标 `ThemeSecondaryVar`；聚焦卡片 `RowFocusBgVar`、文字 `ThemeFocusVar` 白色、图标 `ThemeBrightVar`；均走皮肤变量，自动适配黑金/OPPO 主题 |
| 4 | 画质三档子菜单同样是固定底板 + 纯文字 | 同步改为 172×72 圆角卡片（`Small` + 28px 图标），标题卡 + 分隔线，保留原三档动作与选中条件 |

## 2. 实现要点

- **主浮层** `group id=70102`：`posx=1100 posy=260 width=380 height=612`。
  - 标题条：380×32 圆角标题卡（`ThemePanelVar`）+ `osd_star.png` 24px（`ThemeAccentVar`）+ 菜单标题（`Menu` / `ThemeBrightVar`）+ 1px `ThemeDividerVar` 分隔线。
  - 列表 `grouplist id=70103`：`left=0 top=44 width=380 height=568`，`itemgap=4`。按 44 + 11×(48+4) 计算，最多 11 行完整落在 612 高度内，底边 y=872，距底栏图标（y=880）8px。
  - 15 行原有 id、顺序、可见条件、`onclick`、`onleft/onright` 全部保留：`70046,70041,70018,70010,70027,70013,70021,70028,70012,70019,70020,70023,70024,70025,70026`。
  - 行控件：`align=left`、`aligny=center`、`textoffsetx=58`、`radiowidth=26`、`radioheight=26`、`radioposx=18`、`radioposy=11`；`texturefocus=osd_menu_row_focus.png`、`texturenofocus=osd_menu_row.png`。
  - 图标映射：停止 `osd_stop.png`、静音 `osd_speaker_mute.png`、选集 `osd_playlist.png`、音轨 `osd_audio.png`、视频设置 `osd_settings.png`、画质 `osd_vs10_dialog.png`、播放信息 `osd_info.png`、书签 `osd_bookmark.png`、碟片菜单 `osd_menu.png`、设置 `icon_settings.png`、TinyPPI `osd_tinyppi.png`、直播录制 `icon_pvr_rec.png`、频道 `icon_pvr.png`、指南 `osd_guide.png`。
- **画质子菜单** `group id=70104`：`posx=1492 posy=403 width=172 height=266`。
  - 172×32 圆角标题卡 +「画质」+ 分隔线；列表 `left=0 top=42 width=172 height=224 gap=4`。
  - 三行 `70031/70032/70033` 改为 172×72 圆角卡片，`Small` 左对齐、`textoffsetx=54`、28px 图标 `vs10_dv.png` / `vs10_hdr10.png` / `vs10_sdr.png`；保留 `Action(vs10.dv/hdr10/sdr)` 与 `selected` 条件。
  - 图标四态：off-nofocus `ThemeMutedVar`、on-nofocus `ThemeAccentVar`、off-focus `ThemeSecondaryVar`、on-focus `ThemeBrightVar`。
- **新增皮肤贴图**：
  - `files/media/osd_menu_row.png`：380×48 白色 alpha 圆角卡片蒙版（圆角 12，外圈 alpha 0.42，内填充 0.88）。
  - `files/media/osd_menu_row_focus.png`：380×48 焦点蒙版（圆角 12/10，外圈-alpha 0.98，内填充 0.92）。
  - 两张均由 `colordiffuse` 染色，不写死主题色；标题卡、子菜单卡片复用同一蒙版缩放。
- **版本与文案**：`addon.xml` / `package.mk` 升至 `2.0.0~rc143`，`changelog.txt` 与 `addon.xml <news>` 新增 rc143 条目。
- **日志/注释**：`VideoOSD.xml` 顶部及 70102/70104 段落注释更新为 R177 新几何与设计说明。
- **回归门禁**：`scripts/smoke-test-dune` 27c 改为断言圆角卡片结构（标题卡 + 16 处非焦点卡贴图、15 处焦点卡贴图、15 个 radiobutton、`itemgap=4`、380×48、无 height588、`radiowidth=26`、`textoffsetx=58`）；27d 断言子菜单 4 处非焦点卡贴图与 3 处焦点卡贴图；版本断言 rc142→rc143。

## 3. 验证结果（基于 beta69 基线拉取后复跑）

| 项目 | 结果 |
|---|---|
| `scripts/verify-kdk` | **PASS**（errors=0 warnings=0 muted=6） |
| `scripts/skin_button_contract.py` | **PASS (78 checks)** |
| `scripts/lint.sh` | **FAIL=0 SKIP=1** |
| `scripts/smoke-test-dune` | **PASS=289 FAIL=0 SKIP=112**（112 条镜像级判据因本机无构建镜像 SKIP） |
| `git diff --check` | 通过 |

同步 pull 的远端 `100725920d`（beta69）只新增发布回执、日志、release notes 与 options 一行，与 R177 文件无冲突。

## 4. 需 WB/构建机执行的后续步骤

1. 本提交只改皮肤包与自测脚本，**不需要重编 kodi.bin**；增量编译时强制重装皮肤包即可：
   - 更新源码到包含 R177 提交的最新 `coreelec-21-cpm`；
   - 删除 `kodi-theme-bluray` 的 stamp/build 产物（或 `scripts/rebuild kodi-theme-bluray`）后跑增量 `scripts/image release` + `mkimage`。
2. 产物核验：
   - 镜像内 `/usr/share/kodi/addons/skin.bluray/addon.xml` 版本为 `2.0.0~rc143`；
   - `/usr/share/kodi/addons/skin.bluray/1080p/VideoOSD.xml` 包含 `osd_menu_row.png` 与 `<radiowidth>26</radiowidth>`；
   - `/usr/share/kodi/addons/skin.bluray/media/osd_menu_row.png` 与 `osd_menu_row_focus.png` 均存在；
   - 若输出日志里保留 image 级 smoke 结果，应保持 `FAIL=0`。
3. 真机验收点：
   - 播放视频 → 焦点落在底栏「更多」→ 浮层升起：标题卡「更多」+ 星号 + 分隔线；每行是独立圆角卡片、左侧图标、左对齐文字；
   - **右侧不再出现任何「关」**；
   - 上下移动焦点：焦点行变为 `RowFocusBgVar` 高亮卡片，文字白色、图标变 `ThemeBrightVar`；
   - 在亮场景画面下（例如天空/白墙）卡片与标题仍清晰可读；
   - 焦点移到「画质」：右侧出现三张 172×72 圆角卡片，三档选择/选中态工作正常；
   - 黑金主题与 OPPO 主题切换后卡片/焦点/图标颜色随之变化；
   - 行数不足 11 行时浮层底部自然收短，无旧版大块空黑底板；行数超出时可正常上下焦点滚动。

## 5. 未完成/限制

- 本 VM 没有 Kodi ARM 完整构建树，无法产出新镜像或真机截图；以上为 XML/门禁/资源级验证。
- 合成设计预览见交付附件 `R177-OSD-More-Preview.png`（按 rc143 资源合成，**非真机截图**，仅用于确认布局与配色方向）。