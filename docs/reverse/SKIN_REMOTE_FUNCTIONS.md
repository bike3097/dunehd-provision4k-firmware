# 自研蓝光机皮肤 — 遥控器交互功能开发记录

**日期**：2026-12-05
**基线**：CoreELEC-cpm NG 4.9 / Kodi 21 / skin.dunehd 1.1.0
**方法**：系统化问题定位（取证明根因 → 最小修复 → 验证）+ 编程专家七步闭环

---

## 1. 需求与现象

用户要求：虚拟键盘可用；遥控器上下左右移动、确认键确认；导航栏左右移动；播放页左右移动与按键功能；完善皮肤功能。

沙箱无实机，故以**静态取证 + 确定性生成 + 模拟验证**为口径；实机项明确标注待验。

## 2. 系统化定位：根因（取证，非推测）

| 现象 | 证据 | 最可能根因 | 确认度 |
|------|------|-----------|--------|
| 虚拟键盘不可用 | `DialogKeyboard.xml` 仅 5 控件/1 id/0 onclick，只有 edit 框，**无任何字母按钮** | 键盘是空壳 | ✅ 确证 |
| 导航/确认失效 | `Home.xml` 8 个 group 有 id=50..57，但真正接收焦点的 `<button>` **无 id**；高亮 `Control.HasFocus(group_id)` 指向不可聚焦的 group → 永不亮、方向键无效 | 焦点控件 id 缺失 | ✅ 确证 |
| 播放页左右无效 | `VideoFullScreen.xml` 4 按钮无 onleft/right/up/down，且无快进/快退按钮 | 焦点链缺失 | ✅ 确证 |
| 其他对话框 | DialogConfirm/VideoInfo 2 按钮无导航；DialogSelect 单 list（Kodi 内建已覆盖，无需改） | 部分缺失 | ✅ 确证 |

**未确认假设**：物理遥控器键值映射（CoreELEC 内核 keymap 是否绑定 A4Pro 遥控器）——沙箱无法测，Kodi 标准方向键 action 为内置。

## 3. 修复与开发（影响面：皮肤三树同源）

皮肤三树（`skin.dunehd/`、`build-custom/.../skin.dunehd/files/`、`CoreELEC-cpm/.../kodi-theme-dunehd/files/`）由 P0-G4 建立一致性约束，本轮所有改动三树同步。

### 3.1 虚拟键盘（重写）

`scripts/gen_dialog_keyboard.py` 确定性生成 `DialogKeyboard.xml`：

| 项 | 实现 | 依据 |
|----|------|------|
| 布局 | QWERTY 3 行(26 字母) + 数字行(1-9) + 功能行(0/Shift/Symbols/Space/◀/▶/Bksp/Done/Cancel) = 44 按钮 | Dune 遥控器输入场景 |
| 字母/数字 | `<label>'A'</label>`（带引号），Kodi 键盘窗口内建：点击即输入字符到聚焦 edit | skin.sio2 / reFocus 真实皮肤惯例 |
| 功能键 | `Shift`/`Symbols`/`CursorLeft`/`CursorRight`/`BackSpace`/`Enter`/`Close` | kodi.wiki Action_IDs 确认存在 |
| 控制 id | edit=50、digits=100-109、A-Z=120-145、Bksp=8、Done=300、Cancel=301、Shift=302、Symbols=304、◀=305、▶=306、Space=310 | kodi.wiki 标准 id |
| 遥控器导航 | 每按钮显式 onleft/onright/onup/ondown（几何最近邻，同行/同列优先） | 上下左右可移动 |
| edit 框 | onup→300(Done)、ondown→120(Q)；左右由 Kodi 内建处理光标 | 标准做法 |

### 3.2 主菜单 Home（修复焦点链）

`scripts/patch-home-focus.py`：group 去掉 id → button 用 50..57（`defaultcontrol=50` 仍指向首按钮）；按 4 列×2 行补 4 向导航，首尾环绕。
`scripts/patch-settings-btn-focus.py`：P2-G5 引入的"视频设置"入口按钮（门禁检出遗漏）补 id=58 + 导航。

遥控器模拟验证：
- 从 50 连按右键：`50→51→52→53→50` ✅ 环绕
- 从 53 连按右键：`53→50→51→52→53` ✅ 环绕
- 50 按下→54，54 按上→50 ✅ 上下贯通

### 3.3 播放页（增强）

`scripts/gen_videofullscreen.py` 重写 `VideoFullScreen.xml`：

- 6 个播放按钮：75(快退) 70(上一个) 71(播放/暂停) 72(停止) 73(下一个) 74(快进)
- onclick 用 `PlayerControl(Forward/Rewind/Previous/Play/Stop/Next)`（kodi.wiki 确认 `Forward`/`Rewind` 为合法参数）
- 每按钮 4 向导航，左右线性环绕；`defaultcontrol=-` 保持 Kodi 播放页惯例（不抢焦点，方向键唤出 OSD）
- 保留顶部信息条/进度条(60)/DV 标识/时间显示

### 3.4 其他对话框

`scripts/patch-dialog-focus.py`：DialogConfirm（50=Yes/51=No）、DialogVideoInfo（50=Play/51=Close）两按钮互环绕导航。DialogSelect 单 list 由 Kodi 内建覆盖，不改。

## 4. 验证（系统化定位要求：可证伪）

### 4.1 静态门禁 `scripts/check-skin-focus.py`

检出并修复 1 个真实遗漏（设置入口按钮无 id/导航）。三树均 PASS：
- 14 个 XML 合法
- 可聚焦控件 id 完整、无重复
- ≥2 按钮窗口导航完整、无悬空目标
- Home 网格环绕正确

### 4.2 遥控器模拟

- Home 左右环绕、上下贯通：✅
- 键盘字母行 Q→P 连按右、A→Z→1→0 连按下：✅
- Done 按钮 onclick=Enter：✅

### 4.3 回归

device-guard 9/9、VS10 9/9；6 个 Python 脚本语法通过；三树 410 文件全一致。

## 5. 实机待验（沙箱无法完成）

1. 遥控器物理键值映射（CoreELEC 内核 keymap → A4Pro 遥控器）
2. 虚拟键盘字符实际输入到 edit（尤其中文输入法场景）
3. 播放页 OSD 唤出与左右快进快退手感
4. 确认键（Select）在各按钮的实际触发

## 6. P5 增强（2026-12-05，OSD 菜单系统）

在 P4 遥控器交互基础上，按 Dune 官方翻译表 `osd_menu_*` 补全播放页 OSD 菜单，详见 `SKIN_P5_GAP_CLOSURE.md`：

- **VideoOSD.xml**（新增，Kodi `WINDOW_DIALOG_VIDEO_OSD`=12901）：15 项菜单（音轨/字幕/播放列表/时间搜寻/缩放/画面/音频同步/图文电视/3D/信息/延展信息/DVD菜单/角度/关闭），2 列网格 + 4 向导航环绕，action 全部经 kodi.wiki 官方 Action/Window IDs 取证。
- **菜单按钮 id=76**：加在播放控制条，`ActivateWindow(videoosd)` 显式唤出；接入 75→70→...→74→76→75 导航环。
- **功能键提示条**：红绿黄蓝 4 色图标 + 双语 Help/Style/Skin/View（`controls_button_*`）。
- **详情页双语**：`DialogVideoInfo` 播放/返回 → `$LOCALIZE[30128/30129]`。
- 验证：三树门禁 3/3 PASS、图片引用 168/168、字符串引用 39/39、三树零差异。

## 7. 回滚

改动前备份：`backup/skin-keyboard-bak/`、`backup/home-focus-bak/`、`backup/settings-btn-bak/`、`backup/skin-video-fullscreen-bak/`、`backup/skin-dialog-focus-bak/`、`backup/p5-osd-bak/`（P5 完整树）。三树同步，恢复时按对应编号还原即可。生成器与 patch 脚本（`gen_dialog_keyboard.py`/`gen_videofullscreen.py`/`gen_video_osd.py`/`apply_p5.py`/`patch-osd-entry.py`/`patch-*-focus.py`）均幂等可重放。
