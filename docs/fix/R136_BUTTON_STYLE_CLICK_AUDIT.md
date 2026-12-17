# R136 内置皮肤按钮样式整改 + 确定/取消点击契约核对

## 按钮样式整改

- 新增两张统一动作按钮纹理：`files/media/button_action.png`（非焦点：细描边+极淡填充）、`button_action_focus.png`（焦点：高亮描边+半透明填充），圆角矩形、双主题随 `ThemeBrightVar/ThemeAccentDimVar` 自动换色，替换原来“整块实色蓝/黑矩形”和“非焦点全透明看不见按钮”的两种旧样式。
- 统一落到 **24 个皮肤 XML、96 个紧凑居中动作按钮**（Dialogs 确认/选择/设置/媒体源/文件浏览器/插件信息/PVR 系列/播放列表/系统信息/视频库排序栏等）；文字色统一为 `ThemePrimaryVar`，焦点文字 `ThemeFocusVar`。
- 重新定义 `DlgActionButton`：
  - 去掉旧默认 `onclick=noop`（避免给 C++ sender id 按钮注入无意义动作/日志）；
  - 改成新胶囊样式；
  - 新增 `DlgCloseButton`（视觉相同，显式 `Action(close)`），仅给“返回/关闭”使用；MusicInfo / TextViewer / VideoManager 关闭 / EventLog / OSD 书签 5 处改用 DlgCloseButton。
- `DialogConfirm`：
  - 补上缺失的标题 label `id=1`（`CGUIDialogBoxBase::SetHeading()` 原本无控件可写，确认/OK/进度框没标题）；
  - 正文/按钮重新排布，按钮间距 20，不再粘成一条；
  - 自定义按钮 id12 默认 label 改为空（不再写死成“否”）。
- `DialogSelect`：底部按钮改新样式；列表右方向键按视觉顺序落到最左可见按钮（id8 → id7 取消 → id5 确定），不再跳过取消。

## 确定/取消点击契约核对（依据 Kodi 21.3 官方源码）

核对了 `GUIButtonControl::OnClick()`：按钮点击先同步发送 `GUI_MSG_CLICKED`（senderId=按钮 id）给窗口，再执行 `onclick` 动作；因此 C++ id 分发的按钮**不能写冲突 onclick**，`DlgActionButton` 旧默认 `noop` 已移除。

| 对话框 | Kodi 21.3 C++ 约定 | 皮肤按钮 | 是否存在 onclick |
|---|---|---|---|
| DialogConfirm / YesNo | NO=10, YES=11, CUSTOM=12 | 10/11/12 | 无（C++ 按 sender id 处理） |
| DialogOK（复用 DialogConfirm） | YES=11（C++ 隐藏 10/12，写入 label 186） | 11 | 无 |
| DialogSelect | CANCEL=7, EXTRA=5, EXTRA2=8 | 7/5/8 | 无 |
| DialogSettings | OK=28, CANCEL=29, CUSTOM=30 | 28/29/30 | 无 |
| DialogAddonSettings | 28/29/30 由 DlgActionButton | 28/29/30 | 无 |
| DialogKeyboard | DONE=300, CANCEL=301 | 300/301（KeyboardKeyCell） | 无 |
| FileBrowser | OK=413, CANCEL=414 | 413/414（含 415/416） | 无 |
| DialogMediaSource | OK=18, CANCEL=19 | 18/19 | 无 |
| SmartPlaylistEditor / Rule | OK=20/21、18/19 | 对应 id | 无 |
| DialogAddonInfo | 6/7/8/9/10/12/13/14 | 对应 id | 无 |

- 静态契约测试：`scripts/skin_button_contract.py`（75 项）已并入 `scripts/smoke-test-dune`，覆盖上述 id、按钮不写 onclick、DialogConfirm 标题/正文/进度齐全、DialogSelect 列表右方向可达取消、DlgActionButton 无默认 noop、DlgCloseButton 显式 close、两张新纹理存在。
- 验证结果：`skin_audit.py` 8 项全过；`skin_button_contract.py` PASS 75；`smoke-test-dune` **PASS=240 FAIL=0 SKIP=104**（SKIP 为无构建镜像的镜像级判据）。
- 说明：当前环境无 CoreELEC 完整构建树/真机，点击逻辑通过 Kodi 21.3 源码契约 + 静态审计确认，尚未做实机遥控/鼠标点击回归；刷新皮肤包或整包后建议实测确认/取消、多选确定、键盘完成/取消四类入口。

## 复测记录（2026-12-17）

- `bash scripts/verify-kdk --strict`：kdk 3.4.0 / Kodi omega / skin.bluray，**errors=0 warnings=0 muted=512，PASS**。
- `bash scripts/smoke-test-dune`：**PASS=242 FAIL=0 SKIP=104**（包含 75 项按钮契约审计、R136 selftest 诊断、真实皮肤 mock 模拟检测）。
- `dune-selftest.sh` 升级 v4.5：20d 新增“皮肤按钮样式”诊断；`--sysroot` 模拟检测（真实 skin 文件 + dune-control）20d 核心项全 PASS，总体 PASS=22 WARN=21 FAIL=0（WARN 为 mock 缺少真实硬件/驱动导致）。
