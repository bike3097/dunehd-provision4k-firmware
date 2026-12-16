# R127 对话框“没有确定按钮/取消无法选中”与虚拟键盘一次性修复

## 现象与根因

1. **“选择要添加的媒体库”对话框没有确定按钮**
   - Kodi 21 `CGUIDialogSelect::OnInitWindow()`（`xbmc/dialogs/GUIDialogSelect.cpp`）在多选模式会调用
     `EnableButton(true, 186)`，随后把 `CONTROL_EXTRA_BUTTON`（**id=5**）设为可见并写入“确定”。
   - 本皮肤 `DialogSelect.xml` 只实现了列表 3/6 与取消按钮 7，**缺少 id=5 控件**，多选时自然没有“确定”。
   - `Dialog().multiselect` 的确认只能通过 id=5（extra button）或 id=8（extra button2）触发；按“取消”会清空选择。
   - 截图右侧竖排的“确定/取消/默认”是底层 `DialogAddonSettings` 的 9000 按钮组（被半透明遮罩盖住），
     不是前景选择框的按钮；前景选择框只有底部“取消”。

2. **选中不了“取消”**
   - `DialogSelect.xml` 的列表 id=3/6 没有 `onright`，取消按钮 id=7 没有 `onleft/onright`；
     这些是散控件，Kodi 只按显式方向动作导航，遥控器右键无法从列表进入按钮区，左键也无法返回列表。

3. **虚拟键盘问题**
   - 旧 `DialogKeyboard.xml` 的功能键文案写成了 include 标签之间的裸文本（`/> label="..."`），
     include 参数解析丢弃这些文本 → 布局/上档/大写/符号/空格/退格/完成/取消等按钮**全部没有文字**。
   - 字母键只排到 151 / 171，缺 Kodi 键盘四行 13 列中的 152 / 172；德/法/符号布局第 13 列字符不可输入。
   - ZXCV 行上下映射从 160→141 开始整体错一列；英文与中文输入法布局行尾较短，方向键会落到被 C++
     隐藏的键或跳去无关按钮，导致“一操作就不见了/卡住”。

4. **数字键盘（DialogNumeric）连带问题**
   - 13 个 `KeyboardKey` 没有传导航参数，沿用默认 `noop`，遥控器方向键在数字键盘上完全不能移动。

## 处理清单

- [x] `DialogSelect.xml`：补 id5（确定，`$LOCALIZE[186]`）与 id8（插件的 extra button2），保留 id7（取消 `$LOCALIZE[222]`）；
      底部三按钮固定布局不重叠；单选时 C++ 自动隐藏 id5，多选时显示 id5 并写入“确定”。
- [x] `DialogSelect.xml`：列表 3/6 的 `onright` 根据 `Control.IsVisible(5)` 指向 5（多选）或 7（单选）；
      id7 的 `onleft` 先看 8 再看当前可见列表 3/6，`onright` 可到 5；id5/id8 支持回到列表；上下键也可进出。
- [x] `Includes.xml`：新增 `KeyboardKeyCell`（grouplist 行内键，无 onleft/onright 交给 grouplist；上下用
      `Control.IsVisible` 判断目标，隐藏时停在原键避免卡死）。
- [x] `DialogKeyboard.xml`：改为 5 行水平 grouplist；四行字母键补齐 100-112 / 120-132 / 140-152 / 160-172（含 152/172）；
      上下按同列映射（160→140 等）；功能键文案改为合法 `<param name="label" value="$LOCALIZE[...]"/>`；
      功能键/底栏上下左右闭环；保留 Kodi 21 全控件契约（311/312/313/314/300-310/8/32）。
- [x] `DialogNumeric.xml`：13 个数字/确认/分段键补齐 onup/ondown/onleft/onright；退格键 id23 补导航。
- [x] `scripts/smoke-test-dune` 新增 29g-1/2/3 静态回归判据（按钮/导航/13列/文案/无裸文本/noop）。
- [x] `skin.bluray` 升 `2.0.0~rc133` 并更新 news。
- [x] 验证：`scripts/lint.sh`、kdk、`skin_audit.py`、`smoke-test-dune` 全通过。
