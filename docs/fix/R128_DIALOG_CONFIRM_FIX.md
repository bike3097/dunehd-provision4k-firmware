# R128 DialogConfirm 确认框渲染错乱修复（rc134）

## 问题现象
- 电视实机截图（CoreELEC NG / Kodi 21.3 / skin.bluray rc133，ui.theme=1）：
  - 「管理媒体库」列表（DialogSelect，R127 修复后已正常）选中「删除媒体库」按确定后，
    弹出的确认框只剩一大块亮蓝焦点底色，右下角露出一个小「否」字，
    面板、正文、是/否按钮的位置与尺寸全部错乱；下方仍能看到列表窗口的「取消」。
- 用户反馈：确认框看不出内容、按钮无法正常选择。

## 本地取证（Windows 环境 → SSH 192.168.1.13）
- 已连接盒子拉取最新 `/storage/.kodi/temp/kodi.log`（79KB → 持续增长），确认：
  - Kodi 21.3、内核 4.9.269、skin.bluray 2.0.0~rc133 已加载；
  - DialogSelect.xml 在 22:09:58 正常加载，启动后无 skin/GUI error；
  - DialogConfirm.xml 在启动时以 KEEP_IN_MEMORY 预加载，日志里没有解析错误
    （说明是布局/渲染结构问题，不是 XML 语法错误）。
- 从盒子 `/usr/share/kodi/addons/skin.bluray/1080p/` 下载实际 XML 与仓库一致。
- 对照 Kodi 21 Omega 源码（GUIDialogYesNo.cpp / GUIDialogBoxBase.cpp / GUIControlFactory.cpp）
  与官方 Estuary DialogConfirm.xml：
  - C++ 对确认框要求：textbox id=9、progress id=20、button 11(是)/10(否)/12(自定义)，
    `CGUIDialogYesNo::OnInitWindow` 固定隐藏 id12、隐藏 id20，并把焦点放到 id10（否）。
  - 旧版 DialogConfirm.xml 把 `<depth>DepthDialog+</depth>` 写在 `<control type="group">` 内部
    （Kodi 里 window 根的 depth 才是窗口层级；control 里的 depth 是立体 3D 深度字段，对 group 无效），
    且整框挂在 `<centertop>/<centerleft>` 的 group 里、子控件全用老式 `<posx>/<posy>`。
    同固件上渲染正常的 DialogSelect / DialogKeyboard 都是「窗口级 depth + 扁平绝对坐标」，
    没有 group 嵌套。group 内控件在 CoreELEC 21.3 上坐标/纹理被错误拉伸，导致确认框面板与
    按钮错位、只露出焦点底块和「否」。

## 修复内容（rc133 → rc134）
文件：`packages/mediacenter/kodi-theme-bluray/files/1080p/DialogConfirm.xml`
- `<window type="dialog">` 根下直接放 `<depth>DepthDialog+</depth>`；删除 group 外壳。
- 全部控件改为 `<controls>` 的直接子控件、绝对坐标：
  - 遮罩 0,0,1920x1080（scrim）
  - 面板 460,330,1000x420（ThemePanelVar）
  - 顶线 460,330,1000x3（ThemeAccentVar）
  - 正文 textbox id=9：505,400,910x180（Body / 居中 / 自动滚动）
  - 倒计时 progress id=20：505,592,910x18（保留 C++ SetAutoClose 契约）
  - 按钮区 grouplist id=9000：460,620,1000x60，横向居中，含
    button 11=是(`$LOCALIZE[107]`)、10=否(`$LOCALIZE[106]`)、12=自定义（默认隐藏，C++ 控制），
    每个 300x60，焦点底 RowFocusBgVar，非焦点底 ThemePanelVar。
- 去掉旧 grouplist 的 onup/ondown/onleft/onright 自环（避免把方向键吞在原地）；
  左右/上下焦点交给 Kodi grouplist 自动处理（含隐藏 id12 的自动重排）。
- 旧裸数字 `<label>106/107</label>` 改为 `$LOCALIZE[106]/[107]`。

版本/更新日志：
- `files/addon.xml` version → `2.0.0~rc134`，news 增加 rc134 条目
- `package.mk` PKG_VERSION → `2.0.0~rc134`

## 回归判据（scripts/smoke-test-dune 新增 29g-4）
- DialogConfirm.xml：
  - `<window type="dialog">` 根直接含 `<depth>DepthDialog+</depth>`；
  - controls 下不得存在 `group` 容器或嵌套 `<depth>`；
  - id=9 textbox、id=20 progress、id=9000 grouplist 必须是 `<controls>` 直接子控件；
  - grouplist 不得自环方向键；
  - 按钮 11/10/12 齐全，label 为 `$LOCALIZE[107]/[106]`；
  - 面板几何 460,330,1000x420 正确。

## 验证
- [x] 本地 SSH 盒子取证：拉取最新 kodi.log + 实际 1080p XML，确认问题与结构差异
- [x] `bash scripts/lint.sh`：FAIL=0（kdk errors=0 warnings=0）
- [x] `skin_audit.py`：全部通过（xml/info/var/include/texture/po/localize/version/focus）
- [x] `bash scripts/smoke-test-dune`：PASS=228 FAIL=0 SKIP=104
- [x] 兼容远端 selftest v4.2 提交：smoke-test R125 判据由只认 `SELFTEST_VER="4.1"` 改为接受 `4.1/4.2`，修复远端合并后该判据误报
- [x] git commit & push origin coreelec-21-cpm
- [ ] 用户 WorkBuddy 增量编译后实机复测：
      管理媒体库 → 删除媒体库 → 确认框应完整显示居中 1000x420 面板 + 正文 + 「否/是」按钮，
      默认焦点停在「否」，左右键可在「否/是」间切换，确定/返回生效；
      添加视频源确认、切换皮肤确认同样复测。

## 风险与边界
- 只改确认框（WINDOW_DIALOG_YES_NO 10100），不影响 DialogSelect / DialogKeyboard / 播放页。
- 若实机仍异常，下一步可在盒子上通过 `kodi-send` 打开确认框并抓 `--debug` 日志确认控件坐标，
  或回退为与 Estuary 完全同构的 group 居中版本做 A/B。