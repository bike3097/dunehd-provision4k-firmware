# R144：Emby 添加影视库改为后台同步 + 右上角通知条

## 1. 用户诉求

用户明确要求：点击添加 Emby 影视库并确定后，**不应该出现任何对话框**，应直接同步/刮削
Emby 服务器上的影片元数据，只用**通知消息**提示正在扫描/同步。

## 2. 复核定位

- 用户截图中的 800x200 亮蓝面板 @(560,440) + 190x44 胶囊「否」按钮 @(1130,620)，
  与 R143 之前 `DialogExtendedProgressBar.xml`（window 10151）逐像素吻合；
  R143 之前 `DialogProgress.xml`（10101）只是“看起来相似”，实机触发路径是 10151。
- Kodi 21.3 源码：
  - `xbmc/interfaces/legacy/Dialog.cpp`：`DialogProgressBG::create()` 取
    `CGUIDialogExtendedProgressBar`（窗口 10151），`GetHandle(heading)`；
  - `xbmc/dialogs/GUIDialogExtendedProgressBar.cpp`：窗口 `MODELESS`，
    控件 ID 为 `30` 标题、`31` 任务/正文、`32` 进度；
  - `xbmc/video/VideoInfoScanner.cpp` 的 Kodi 自身扫描也复用 10151。
- Emby Next Gen（MediaBrowser/plugin.video.emby，12.5.4）：
  - `helper/utils.py` 的 `create_ProgressBar()` 使用 `xbmcgui.DialogProgressBG()`；
  - `database/library.py` 在 AddLibrarySelection / LibraryUpdateSelection 后执行
    `create_ProgressBar(LibraryAddId, "Emby", "添加媒体库")` 并后台逐项同步 Emby 服务器
    返回的影片元数据（`get_Items` / `update_Item`），并不调用 Kodi 刮削器；
  - 因此“直接刮削 Emby 服务器影片”本来就在后台进行，旧皮肤只是把后台进度条错画成模态对话框。
- R143 将 10151 改成右下角 690x170 状态面板，仍像一块悬浮对话框，不符合“通知消息”的要求。

## 3. 修复（R144）

- 重写 `packages/mediacenter/kodi-theme-bluray/files/1080p/DialogExtendedProgressBar.xml`：
  - 右上角 520x120 通知条（@(1320,60)，与 `DialogNotification.xml` 通知同位置/同主题底色）；
  - 保留 `id30` 标题、`id31` 任务、`id32` 细进度条；
  - 无全屏遮罩、无按钮、无可聚焦控件；窗口仍是 Kodi 的 MODELESS 10151，不抢焦点。
- Emby 点击确定后的“添加媒体库 / 查询内容变更 / 正在处理更新”直接后台同步，
  仅以右上角通知条显示进度；Kodi 自身扫描也复用同一通知条样式。
- 保留 R143 对 `DialogProgress.xml`（10101）的契约修复。
- 皮肤版本 `rc137 → rc138`，固件发布标签 `beta60 → beta61`。

## 4. 校验

- `scripts/smoke-test-dune` §32：新增断言要求 `DialogExtendedProgressBar.xml`
  含 30/31/32、无 `<include>` 遮罩、无 `<button>`、唯一定位在右上角的通知组（x≥1200, y≤120）。
- `packages/addons/script/dune-features/scripts/dune-selftest.sh` 20d：线上检查 rc138+ 且无遮罩/按钮。
- `scripts/lint.sh` 通过。
