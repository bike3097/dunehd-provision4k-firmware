# R185 海报墙点击直接播放 / 无法进入详情页修复

## 问题现象

从视频库海报墙（`MyVideoNav` 默认视图 panel 51）或列表视图（list 50）点击影片，直接开始播放/续播，不能进入影片详情页（窗口 12003）。

## 代码审计结论（根因）

### 1. 皮肤侧写法本身正确

`packages/mediacenter/kodi-theme-bluray/files/1080p/MyVideoNav.xml` 中：

- 列表 `control type="list" id="50"` 与海报墙 `control type="panel" id="51"` 均有 `<onclick>Action(Info)</onclick>`；
- `Action(Info)` 会被 Kodi `CActionTranslator` 映射为 `ACTION_SHOW_INFO`；
- 收到 `ACTION_SHOW_INFO` 后，`CGUIWindowVideoBase::OnMessage` → `OnItemInfo(iItem)` → `ShowInfoAndRefresh` → `CGUIDialogVideoInfo`（窗口 12003）。

历史 rc88/rc89 仅修改了皮肤写法，但无法解决以下内核侧断点。

### 2. Kodi 内核只对 listProvider 执行容器 clickActions

`xbmc/guilib/GUIBaseContainer.cpp` 的 `CGUIBaseContainer::OnClick(int actionID)`：

- 当 `actionID == ACTION_SELECT_ITEM || actionID == ACTION_MOUSE_LEFT_CLICK` 时，原实现仅在 `m_listProvider` 非空（list provider 容器）分支执行 `m_clickActions`；
- `MyVideoNav` 的 list 50 / panel 51 是普通目录容器，`m_listProvider` 为空，因此容器级 `<onclick>Action(Info)</onclick>` 被完全忽略；
- 代码随后把 `GUI_MSG_CLICKED` 发给父窗口，走默认选择链路：`CGUIMediaWindow::OnMessage` → `OnSelect` → `CGUIWindowVideoBase::OnSelect` → `OnFileAction(iItem, GetDefaultSelectAction(), "")`；
- `GetDefaultSelectAction()` 读取 `myvideos.selectaction`，Kodi 默认值 `1 = ACTION_PLAY_OR_RESUME`，因此确认键直接播放/续播。

结论：**不是路径或 Emby VFS 问题，而是皮肤 clickActions 在内核普通容器上未生效，落回了默认播放动作。**

## 修复内容

### 1. 新增 Kodi 内核补丁

文件：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-105-video-nav-info-click.patch`

- 修改 `xbmc/guilib/GUIBaseContainer.cpp` 的 `CGUIBaseContainer::OnClick()`；
- 在 `m_listProvider` 分支之后、回退 `focusedLayout/SendWindowMessage` 之前，对普通 list/panel 容器：
  1. 取当前选中项 `GetSelectedItem()` 并校验范围；
  2. 判断 `m_clickActions.HasActionsMeetingCondition()`；
  3. 使用 `std::shared_ptr<CGUIListItem>` 持有当前项（避免动作触发 GUI 重载销毁容器后 item 悬空）；
  4. 对父目录项（`".."`，`IsParentFolder()`）不消费动作，落回原窗口默认选择链路，保证按 OK 仍能返回上一级目录；
  5. 其它条目调用 `m_clickActions.ExecuteActions(0, GetParentID(), item)` 并返回 `true`；
- 若容器没有满足条件的 clickAction，保留原逻辑（发送 `GUI_MSG_CLICKED`，走默认选择动作），不影响其它窗口/列表行为。

修复后的完整链路：

```text
遥控确认 / 鼠标左键
  → CGUIBaseContainer::OnClick(ACTION_SELECT_ITEM / ACTION_MOUSE_LEFT_CLICK)
  → m_clickActions.ExecuteActions(...)  [Action(Info)]
  → GUI_MSG_EXECUTE → CBuiltins Action → ACTION_SHOW_INFO
  → CGUIBaseContainer::OnAction(ACTION_SHOW_INFO) → OnClick(ACTION_SHOW_INFO)
  → GUI_MSG_CLICKED(action=ACTION_SHOW_INFO)
  → CGUIWindowVideoBase::OnMessage → OnItemInfo(iItem)
  → ShowInfoAndRefresh → CGUIDialogVideoInfo（12003 详情页）
```

详情页默认焦点仍是播放按钮（id8），按 OK 才真正开始播放；返回键回到海报墙。

### 2. 皮肤注释校正

文件：`packages/mediacenter/kodi-theme-bluray/files/1080p/MyVideoNav.xml`

- 移除 rc89 中“clickActions 被拦截后执行空动作”的错误归因注释；
- 更新为 R185 实际根因与补丁说明；
- list 50 与 panel 51 的 `<onclick>Action(Info)</onclick>` 保持不变。

### 3. 回归门禁

文件：`scripts/smoke-test-dune`

- 新增 34r185 回归断言：
  - `kodi-105-video-nav-info-click.patch` 位于 `kodi-104` 之后；
  - 补丁确实在 `CGUIBaseContainer::OnClick` 普通容器分支中按“取选中项 → 判断 clickActions → 排除父目录项（保留返回上一级） → 执行动作 → 返回 true”顺序实现；
  - `MyVideoNav.xml` 的 list 50 与 panel 51 均且仅有一处 `<onclick>Action(Info)</onclick>`，且 XML 良构。

## 代码审计与残留检查

- 未修改 `myvideos.selectaction` 默认值：保留用户在其它视频窗口的行为和自定义设置；只在 `MyVideoNav` 显式配置 `Action(Info)` 时优先进入详情页。
- 未引入硬编码路径或临时绕过逻辑；补丁只使用 Kodi 现有容器/动作 API。
- 未新增死代码/死文件；皮肤注释与内核实际实现一致。
- Emby 同步进入视频库的影片与本地库影片走同一 `CGUIWindowVideoBase::OnItemInfo` → `CGUIDialogVideoInfo` 链路，不依赖 Emby VFS 播放打开路径。

## 本轮验证

| 检查项 | 结果 |
|---|---|
| `patch -p1 --dry-run`（干净基线 `/home/user/audit-kodi/emby-r168-base`） | PASS（rc=0） |
| 补丁应用至完整源码树并 `g++ -c xbmc/guilib/GUIBaseContainer.cpp` | PASS（rc=0，生成对象 `r185-baseline/GUIBaseContainer.o`） |
| `ant validate audit kdk`（皮肤 `verify/build.xml`） | BUILD SUCCESSFUL；XML 81 项通过，语义审计全部通过，kdk errors=0 warnings=0 muted=0 |
| `bash scripts/smoke-test-dune` | PASS 294 / FAIL 0 / SKIP 112（含新增 34r185 断言） |
| `bash scripts/lint.sh -v` | PASS，FAIL=0 / SKIP=1（当前 VM 缺 aarch64 交叉工具链；宿主 ASan+UBSan 8 组通过） |
| `cppcheck`（修改文件 `GUIBaseContainer.cpp`） | 新增代码段 909–929 无诊断；仅存在上游既有 style 提示 |
| `clang-tidy`（`bugprone-*` / `clang-analyzer-*`，修改文件） | 新增代码段无诊断（rc=0；仅上游既有告警） |
| 补丁 `git diff --check` | PASS |

## 真机验收（需 WB 重新构建镜像）

beta70 镜像不包含 R185，需要 WB 重新编译并打包后验证：

1. 进入视频库海报墙，选中影片按遥控 OK（或鼠标左键）：应进入详情页（窗口 12003），不直接播放；
2. 观察详情页默认焦点是否在播放按钮 id8，按 OK 后才开始播放；
3. 切换列表视图重复步骤 1，行为一致；
4. 在详情页按返回键应回到海报墙且焦点保持；
5. 对 TV 剧集/文件夹项点击应进入对应的剧集/文件夹详情页，而非直接播放。
