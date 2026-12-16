# R131 主题背景全页同步修复（skin.bluray rc136）

## 背景
- 先 `git pull` 拉取最新：`a2a2eb9f16 release: 1.0.1R1beta56 (R130)`（当前分支 `coreelec-21-cpm`）。
- 用户反馈：主题配色下“插件背景色不随主题同步”，要求检查其他页是否同样问题，并借助 kdk 校验。
- kdk 使用教程/口径沿用仓内 `docs/kdk-validation-rc129.md`：kdk 3.4.0（KodiDevKit CLI），
  `bash scripts/verify-kdk` 会把 `files/` 拷成 `skin.bluray/` 再跑官方十项（Variables/Includes/Maps/
  Labels/Fonts/IDs/Images/XML Validation/File Integrity/Kodi Repo），
  `kdk validate --help` 确认支持 `--json/--list/--strict/--report`。

## 根因（三处叠加）
1. **「界面主题（一键切换）」条件链互相打断**：`SkinSettings.xml` 中同一 `<item>` 内多条
   `<onclick condition="...ui.theme...">`，Kodi 对每条 `<onclick>` 是**逐条实时求值**。
   经典黑金→OPPO 时第一条 `Skin.SetString(ui.theme,1)` 先执行，后续依赖
   `!String.IsEqual(Skin.String(ui.theme),1)` 的三条立刻变假，结果只改了 `ui.theme`，
   `bg_style/menu.bg_theme/nav.style` 仍停在 0；反向 OPPO→经典时后段条件又把 `ui.theme` 拉回 1，切换无效。
2. **首启只初始化 ui.theme**：`Startup.xml` 只写 `ui.theme=1`，不写 `menu.bg_theme`；
   `MenuBgTextureVar` 在 `menu.bg_theme` 为空时直接落到 `menu_gold.png`，导致 OPPO 主题下
   所有 `GlobalBackground` 页面仍是黑金底，而设置页/文字/焦点已是 OPPO 深蓝银灰。
3. **设置页 fallback 固定蓝色**：`Settings.xml` 全屏底衬 fallback 写死 `colordiffuse="oppo_bg"`，
   黑金主题下变量异常时可能露出蓝色底。

## 修复
- `1080p/SkinSettings.xml`
  - 一键切换改用临时键 `theme.switch`：前两条按当前 `ui.theme` 锁定本次方向（classic/oppo），
    后续所有写入只判断 `theme.switch`，一次写齐 `ui.theme + bg_style + menu.bg_theme + nav.style`，
    最后清为 `none`；不再有依赖执行中被修改的 `ui.theme` 的条件。
- `1080p/Startup.xml`
  - 新增一次迁移 `theme.sync.v1`：OPPO 主题下若 `bg_style/menu.bg_theme/nav.style` 为空或 0，
    升级后首次启动对齐为 1；保留用户自定义值（2/3/4）；写入标记后不再覆盖后续独立选择。
- `1080p/Variables.xml`
  - `MenuBgTextureVar` / `MenuBgLabelVar`：显式 `menu.bg_theme`（0/1/2）优先，未设置时跟随 `ui.theme`
    （OPPO→`menu_blue.png`，黑金→`menu_gold.png`）。
  - `BgTextureVar` / `HomeBgVar` / `BgStyleLabelVar`：显式 `bg_style` 优先，未设置时跟随 `ui.theme`。
  - `NavStyleLabelVar`：与 `NavFocusColorVar` 实际优先级一致（`ui.theme=1` 强制 OPPO 蓝块；
    黑金主题下按 `nav.style` 0/空=黑金、1=OPPO、2=银、3=红），修正空值误显示。
- `1080p/Settings.xml`
  - 设置页底色 fallback 从固定 `oppo_bg` 改为 `$VAR[ThemePanelVar]`，双主题均不留蓝底。

## 页面覆盖审计
- 使用 `GlobalBackground` 的 22 个窗口全部通过 `MenuBgTextureVar` 集中修复：
  AddonBrowser(插件 10040)、DialogVideoInfo、EventLog、FileManager、LoginScreen、MyFavourites、
  MyMusicNav、MyMusicPlaylistEditor、MyPics、MyPlaylist、MyPrograms、MyPVRChannels、MyPVRGuide、
  MyPVRProviders、MyPVRRecordings、MyPVRSearch、MyPVRTimers、MyVideoNav、SettingsCategory、
  SettingsProfile、SettingsSystemInfo、SkinSettings。
- Settings(10004) 走 `SetupBgVar` 并修正 fallback；Home 走用户壁纸/七板块背景（设计如此）。
- 其余对话框/OSD 背景均已使用 `Theme*` 变量或全屏黑色 scrim；仅保留有意的固定色：
  `DialogBusy` 起播加载页的 OPPO 蓝底（R111 设计，冒烟 §28 有判据）、黑色遮罩/压暗层。

## 复测
- [x] `bash scripts/verify-kdk`：kdk 3.4.0，**errors=0 warnings=0 muted=523**（news 压缩到 1466 字符）
- [x] `python3 .../skin_audit.py --root ...`：8 项全 PASS（xml 80 / info 129 / var 87 / include 414 / texture 646 / po 260 / localize 335 / version / focus 194）
- [x] `ant -f packages/mediacenter/kodi-theme-bluray/verify/build.xml`：`BUILD SUCCESSFUL`（validate+audit+kdk）
- [x] `bash scripts/lint.sh`：FAIL=0
- [x] `bash scripts/smoke-test-dune`：**PASS=232 FAIL=0 SKIP=104**，新增 §29g-5 R131 判据：
  模拟 Kodi 逐条条件执行验证一键切换双向完整写四项；模拟 Startup 迁移旧残留且保留自定义；
  Python 解析 Variables 验证菜单/壁纸/导航变量在空值/显式值下的输出；确认 Settings fallback 不再硬编码 oppo_bg。
- [x] 旧问题回归：R127 DialogSelect/DialogKeyboard/DialogNumeric、R134 DialogConfirm、R129/R125 OSD 停止键/返回分层/LOCALIZE、R130 boot-trace 判据均仍 PASS。

## 版本
- skin.bluray `2.0.0~rc136`（`addon.xml` 与 `package.mk` 同步），changelog 与 addon news 已更新。
- 待用户 WorkBuddy 增量编译后真机复测：切经典黑金↔OPPO，检查插件、媒体库、收藏、文件管理、系统设置分类、皮肤设置背景一致，并确认切回经典不再失效。
