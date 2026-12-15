# 设置主菜单（10004）代码审计报告 — 颜色 / 联动 / 遥控器方向键 / 确认键

- 审计对象：`packages/mediacenter/kodi-theme-bluray/files/1080p/Settings.xml`（297 行，window id 10004）
  及其依赖 `Includes.xml`（`SettingOptionItem` / `SettingOptionItemFocusedR` / `BottomNav`）、
  `Variables.xml`（`Theme*Var` / `SetupBgVar`）、`colors/defaults.xml`、两份 `strings.po`
- 审计基线：rc128 / beta52（HEAD `a3db3d488a`）
- 审计方式：静态解析（Python 解析 XML 取控件/id/导航/条件）+ 对 Kodi Omega 源码的行为核对
  （`GUIControlFactory::GetActions`、`GUIAction::ExecuteActions`、`GUIStaticItem`、`GUIWindowSettingsCategory`）
  + 配色对比度按 WCAG 公式对皮肤实际背景图取中位色计算
- 结论：**3 处确认为缺陷并已修**（1 处会让遥控器按确认完全无反应，属群友反馈的直接同类问题），
  颜色维度**通过**（无硬编码、双主题齐备、对比度全部达 AA），联动与方向键在修后闭环

---

## 一、结论总表

| 维度 | 结论 | 依据 |
|---|---|---|
| 颜色 | 通过（附 1 条可选优化） | 本文件 0 处硬编码色值；`setup_bg_oppo` 存在且 = 实测背景 #2B3A52；正文/焦点/竖条对比度 8.46 / 11.48 / 5.20 |
| 联动（左列↔右列） | 通过（修 1 处副作用） | 左列 `onfocus` 写 `settings.cat`，右列 5 列按 `String.IsEqual` 互斥显示；缺陷见 F3 |
| 遥控器上下左右 | 通过 | 10 个可聚焦控件四向全覆盖、无指向不存在控件、无条件自环只在最外侧（合理） |
| 确认键 | 修 2 处缺陷 | F1 死键、F2 左列确认无动作 |

---

## 二、颜色

### 2.1 无硬编码（通过）

`Settings.xml` 全文件 `colordiffuse` / `textcolor` / `focusedcolor` 取值全部是 `$VAR[...]` 或颜色名
`oppo_bg`，正则 `(#|0x|[0-9A-F]{8})` 匹配 0 处。`oppo_bg` 在 `colors/defaults.xml:62` 定义为
`FF2B3A52`，与实际 `setup_bg_oppo.png` 取中位色 **#2B3A52 完全一致**，作为变量解析失败时的兜底色成立。

### 2.2 双主题齐备（通过）

`ThemeTextVar` / `ThemeFocusVar` / `ThemeAccentVar` / `ThemeAccentDimVar` / `ThemeBrightVar` /
`ThemeSecondaryVar` / `ThemeMutedVar` / `ThemePrimaryVar` / `RowFocusBgVar` / `SetupBgVar` /
`ThemeDividerVar` 11 个变量全部存在，且都带 `String.IsEqual(Skin.String(ui.theme),1)` 分支
（1 = OPPO 深蓝灰，默认 = 经典黑金），无单主题缺失。

### 2.3 对比度实测（通过）

背景取皮肤真实图片中位色：OPPO `#2B3A52`、黑金 `#221D15`。按 WCAG 相对亮度公式：

| 用途 | 取值（OPPO / 黑金） | 对比度（OPPO / 黑金） | 判定 |
|---|---|---|---|
| 分类正文 / 列表正文 `ThemeTextVar` | FFD6DEE8 / FFF0D696 | 8.46 / 12.33 | AAA |
| 焦点文字 `ThemeFocusVar` | FFFFFFFF / FFFFFFFF | 11.48 / 16.74 | AAA |
| 焦点竖条 `ThemeBrightVar` | FF7FB4E0 / FFF0D696 | 5.20 / 7.58 | AA |
| 次级/提示 `ThemeMutedVar` | FF9AA8BC / FF5E5D58 | 4.76 / 6.94 | AA |
| 分类常驻竖条 `ThemeAccentVar` | FF5C93C8 / FFC8A85C | 3.53 / 5.15 | 装饰元素，不受 4.5 约束 |

**可选优化（不改，仅记录）**：OPPO 主题下焦点文字 `FFFFFFFF` 与正文 `FFD6DEE8` 的相对亮度比只有
1.36 倍，字色变化本身偏弱，焦点主要靠 10×68 竖条识别。若真机上仍觉得"看不准选中项"，把焦点文字
换成亮钢蓝 `FF8FC5F0`（对比 6.24，仍达 AA，且与灰蓝正文有明显饱和度差）即可；本轮不改，
避免动 `ThemeFocusVar` 波及另外 79 个窗口。

---

## 三、联动

### 3.1 机制（通过）

- 左列 5 个 `button`（20–24）各带 `<onfocus>Skin.SetString(settings.cat,<play|look|net|sys|about>)</onfocus>`，
  光标一移过去就写分类；
- 右列 5 个 `list`（50–54）`visible="String.IsEqual(Skin.String(settings.cat),<cat>)"`，互斥，同一时刻只有一列在场；
- 分类存 `Skin.String` 而非焦点，进出二级页返回后仍保持上次分类；`onload` 4 条 `SetFocus(21..24)`
  把焦点对齐到记住的分类，不会出现"左列高亮播放、右列显示系统"。

### 3.2 联动副作用（缺陷 F3，已修）

`BottomNav` 的返回按钮 `9990` 是通用 include，`onup` 只能传一个静态 id，设置页传的是 `24`（关于）。
于是：右列最后一项按 `Down` → 落到 9990 → 按 `Up` 回到 **24「关于」**，触发它的 `onfocus`，
把 `settings.cat` 从当前分类改成 `about`，右侧内容被顺手切走 —— 用户会读成"方向键一操作就不见了"。

修法：设置页不再复用 `BottomNav`，在 `Settings.xml` 内联同款返回按钮，`onup` 写成 5 条条件链
（`cat=play→20 / look→21 / net→22 / sys→23 / about→24`）+ 兜底 24，落点永远是当前分类自己的按钮，
`onfocus` 写入同值，不产生跳变。不把条件链塞进 `BottomNav` 的原因：`settings.cat` 是全局 skin string，
其他窗口的返回键会被劫持到 20–24 这些不存在的控件上。

---

## 四、遥控器上下左右

### 4.1 覆盖（通过）

解析结果：控件 17 个、带 id 10 个、**无重复 id**；10 个可聚焦控件（button 20–24、list 50–54）
`onup/ondown/onleft/onright` 四向**全部存在**。

### 4.2 目标合法性（通过）

- 所有数字型导航目标除 `9990` 外都在本文件内存在；`9990` 由 `BottomNav` include 展开（现状）/
  本轮内联（修后），均在同一 window 内；
- 无条件自环 15 处，全部位于边界意图位置：左列 `onleft` 自指（已是最左，按左不动）、
  右列 `onup`/`onright` 自指（已在首项 / 最右，按了不动）。不构成卡死。

### 4.3 左列 → 右列（通过）

每个左列按钮的 `onright` 有 5 条：4 条按当前分类定向到 50–54，最后 1 条兜底指向自己的分类列，
所以即使 `settings.cat` 与焦点短暂不同步，也不会撞到隐藏列表（Kodi 对隐藏控件不做导航目标）。

---

## 五、确认键

### 5.1 缺陷 F1：两个条目在插件未启用时是死键（已修）

Kodi 源码行为：`CGUIStaticItem` 构造时用 `CGUIControlFactory::GetActions(item,"onclick",...)` 解析
静态条目里的 `<onclick>`，条件属性被保留；执行侧 `CGUIAction::ExecuteActions()` 先按条件过滤，
**一条都不满足时直接 `return false`，不产生任何动作**。

- 52「网络与蓝牙」第 3 条（蓝牙）：只有 `condition="System.AddonIsEnabled(service.coreelec.settings)"` 一条，
  插件未启用 → 按确认**毫无反应**；
- 54「关于」第 2 条（CoreELEC 设置）：同样单条件，同样死键；
- 对照：52 第 1、2 条本来就是"启用走 RunAddon / 未启用走 ActivateWindow"的互补两条，是正确写法。

修法：给这两条补互补兜底 `Notification($LOCALIZE[31047],$LOCALIZE[31853],5000)`，
新增字符串 31853 = "系统设置插件未启用" / "System settings add-on is not enabled"，
把"没反应"变成"有解释"。

### 5.2 缺陷 F2：左列按确认什么都不发生（已修）

左列 5 个按钮的 `onclick` 只是再写一遍 `Skin.SetString(settings.cat,<自己>)` —— 而这个值在
`onfocus` 时已经写过了，等于确认键是空操作。机顶盒用户习惯是"左列选中 → 按 OK 进右列"。

修法：`onclick` 追加 `Action(Right)`，直接复用已审计通过的 `onright` 条件链，确认与右键同一条路径，
不多一份重复逻辑。

### 5.3 右列条目入口（通过）

`ActivateWindow(PlayerSettings / MediaSettings / InterfaceSettings / SkinSettings / SystemSettings /
ServiceSettings / FileManager / AddonBrowser / Profiles / SystemInfo)` 与 `Close`。
核对 `GUIWindowSettingsCategory::OnMessage`：设置类窗口的第二个参数经 `FocusElement(param)`
作为"初始停靠项"处理，取不到只是不停靠、窗口照常打开，所以
`ActivateWindow(InterfaceSettings,lookandfeel.skin)` / `,regional)` 不会打不开。
`regional` 在 Omega `system/settings/settings.xml` 里确有 `<category id="regional">`，
`lookandfeel.skin` 为皮肤设置项 id，两者都是合法参数形态。

---

## 六、修复清单

- [x] F1-1 52 蓝牙条目补 `!System.AddonIsEnabled` 兜底 Notification
- [x] F1-2 54 CoreELEC 设置条目补同名兜底
- [x] F1-3 新增语言字符串 31853（zh_cn / en_gb）
- [x] F2-1 左列 20–24 的 `onclick` 追加 `Action(Right)`
- [x] F3-1 `Settings.xml` 内联返回按钮 9990，`onup` 改 5 条分类条件链，移除 `BottomNav` 调用
- [x] V-1 冒烟新增 25h：左列确认键必须能进右列（`Action(Right)` ≥5 处）
- [x] V-2 冒烟新增 25i：静态条目里带 condition 的 onclick 必须条件互补，禁止单条件死键
- [x] V-3 冒烟新增 25j：返回按钮 `onup` 条件链 ≥5 条，且设置页不再复用 `BottomNav`
- [x] R-1 版本号 rc129 / 发布标签 beta53 + addon.xml `<news>` + 发布说明
- [x] R-2 skin_audit / ant / smoke 三条复测全绿
- [x] R-3 提交并推送 `origin/coreelec-21-cpm`

## 七、复测结果

| 校验 | 结果 |
|---|---|
| `verify/skin_audit.py` | 8 项全 PASS（xml 80 / info 129 / var 83 / include 411（63 提示）/ texture 631 / po 252 / localize 325（93 提示）/ version 1） |
| `ant -f verify/build.xml` | BUILD SUCCESSFUL（validate + audit + kdk 三层） |
| `scripts/smoke-test-dune` | PASS=162 FAIL=0 SKIP=104（新增 25h/25i/25j，较上一版 +3） |

镜像级判据仍 SKIP（云主机无 root、无 `/dev/loop*`，编不出整镜像）。

判据有效性做过反证：把「单条件 onclick」的样例单独喂给 25i 的解析逻辑，能正确报出死键，
说明这条判据不是恒绿的摆设。

## 八、补充：kdk 官方校验（见 docs/kdk-validation-rc129.md）

本页审计只覆盖设置页的四个交互维度。随后接入的 kdk（KodiDevKit 官方校验器）在整皮肤层面
又抓出 5 类问题，其中 `<texturefocus condition>` 是真行为缺陷（Kodi 不读该属性，
OSD 图标的 box 分支从未生效），已一并修掉；复测 errors 0 / warnings 0。

## 九、未覆盖面（如实声明）

- 本轮是**静态审计**，未上机；"四列是否都画出焦点""确认键是否真的进右列"最终以真机为准。
- `ThemeFocusVar` 的观感优化（见 2.3）未实施，属可选。
- `Home.xml` 的 `include 'NavFocusStyle' 收到未声明参数 ['key']` 是另一 session 引入的 include 提示，
  不在本页范围，未修。