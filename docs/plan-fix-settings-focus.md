# 修复计划：设置页（10004）左右联动"选项无法选中 / 一按方向键就没了"

- 版本：皮肤 2.0.0~rc127 → **rc128**；固件标签 1.0.1R1beta51 → **1.0.1R1beta52**
- 反馈来源：群友 yikegunshi ——「设置可以进去，里边的选项没办法选，方向键一操作就不见了」
- 影响面：皮肤 `skin.bluray` 设置主菜单窗口（`Settings.xml`，window 10004），不影响播放页、二级设置页（10032）与插件设置对话框

## 一、现象与复现路径

1. 首页进「设置」→ 左列 5 个分类（播放 / 外观 / 网络与蓝牙 / 系统 / 关于）正常显示，焦点在左列时橙色文字 + 左侧竖条正常。
2. 按右键进入右列条目后：**屏幕上看不到任何焦点指示**——左列竖条随失焦消失，右列被选中的那一项和未选中的看起来一模一样。
3. 此时上下移动：光标实际在动，但没有任何视觉反馈；再按一下就"什么都没了"，不知道自己在哪一项。

## 二、根因（源码级静态定位，非猜测）

### 根因 1（主因）：右列焦点态写死了 list 50 的 id

`Includes.xml` 的 `SettingOptionItemFocusedR`（仅被 `Settings.xml` 的 list 50–54 使用）里三处判据全部硬编码 `Control.HasFocus(50)`：

```xml
<include content="FocusCaret"><param name="visible" value="Control.HasFocus(50)"/></include>
<include content="FocusLabel"><param name="visible" value="Control.HasFocus(50)"/></include>
<control type="label"><visible>!Control.HasFocus(50)</visible>...</control>
```

于是焦点在 **51/52/53/54**（外观 / 网络与蓝牙 / 系统 / 关于）时：

- 焦点竖条 `FocusCaret` → 判 50 为假 → 不画；
- 焦点文字 `FocusLabel`（橙色）→ 判 50 为假 → 不画；
- 兜底普通文字 → 判 50 为假 → 成立 → 用正文色画。

结果：**这 4 列永远没有选中指示**（只有默认分类「播放」那一列 50 是有高亮的）。左列一失焦、竖条消失，整屏就再无高亮 —— 与反馈的"没办法选 / 一操作就不见了"完全对得上。

### 根因 2（加重）：左列竖条只在"有焦点"时画，没有"当前分类"常驻标记

5 条竖条的 `<visible>Control.HasFocus(2x)</visible>`，焦点一进右列就全灭。右列又没高亮（根因 1），于是**整页零焦点指示**。OPPO 203 的 Setup Menu 里当前分类始终有标记，不会因为焦点移到右列就消失。

### 根因 3（隐患）：左列 `onright` 写死、底部返回的 `onup` 也写死

- 左列 5 个按钮的 `onright` 硬编码 50/51/52/53/54；右列是按 `Skin.String(settings.cat)` 互斥显示的。两者一旦不同步（例如开窗默认焦点在 20「播放」，而 `settings.cat` 记住的是 `sys`），右键就会指向一个 **visible=false 的列表**，焦点无处可去。
- `BottomNav` 的「返回」按钮 `onup` 默认是 50（本页没传参），同样可能指到隐藏的 50。

### 根因 4（隐患）：开机/开窗时分类与焦点可能不一致

`<onload>` 只在 `settings.cat` 为空时写 `play`，其余情况沿用上次分类，但 `defaultcontrol` 永远落在 20「播放」——记住分类 ≠ 焦点位置时就出现"左列高亮播放、右列显示系统"的错位。

## 三、修法（逐项，做完打钩）

- [x] **F1 焦点判据参数化**：`SettingOptionItemFocusedR` 增加 `<param name="col">50</param>`，三处判据改为 `Control.HasFocus($PARAM[col])`；`Settings.xml` 5 个列表各传自己的 id（50/51/52/53/54）。→ 直接消灭根因 1。
- [x] **F2 当前分类常驻标记**：左列 5 条竖条 `visible` 从 `Control.HasFocus(2x)` 改为 `String.IsEqual(Skin.String(settings.cat),X)`。焦点在右列时左列仍标出"你在哪个分类"，与 203 一致。焦点态文字（`focusedcolor`）不变。→ 消灭根因 2。
- [x] **F3 左列 `onright` 改条件链**：每个按钮 5 条 `onright`，前 4 条按 `settings.cat` 定向到当前可见列，最后一条兜底 `50`。→ 兜住根因 3 的第一半。
- [x] **F4 底部返回 `onup` 指向稳定控件**：本页改用 `<include content="BottomNav"><param name="up" value="24"/></include>`，从「返回」上移落到**一直可见**的左列末项「关于」。→ 兜住根因 3 的第二半。
- [x] **F5 开窗焦点与分类对齐**：在保留"记住上次分类"的前提下，新增 4 条条件 `onload`，用内置 `SetFocus(2x)` 把焦点放到记住的分类上（SetFocus 失效时不清空分类，仍由 F3 的条件链保证可操作）。→ 缓解根因 4。
- [x] **F6 冒烟判据**：新增 §25e/§25f/§25g——
  - 25e：`SettingOptionItemFocusedR` 定义体内**不得**出现字面量 `Control.HasFocus(50)`，必须用 `$PARAM[col]`；
  - 25f：`Settings.xml` 5 处调用都传了 `col`，且值与所在 list id 一致（python 解析，逐列比对）；
  - 25g：左列 5 条竖条按 `settings.cat` 判断（不再只认焦点）+ 左列每个按钮都有 ≥5 条 `onright`（含兜底）。
- [x] **F7 版本与发布说明**：`package.mk` / `addon.xml` → `2.0.0~rc128`；`options` 的 `DUNE_RELEASE_TAG` → `1.0.1R1beta52`；新增 `release-notes-1.0.1R1beta52`。
- [x] **F8 三条校验复跑**：`skin_audit.py`（8 项 PASS）／`ant build.xml`（BUILD SUCCESSFUL）／`bash scripts/smoke-test-dune`（FAIL=0，PASS 数上升）。
- [x] **F9 提交推送**：`git push origin HEAD:coreelec-21-cpm`。

## 四、红线（本轮不动）

- 不动 `SettingsCategory.xml`（10032）、`DialogAddonSettings.xml`：两者控件 id 与官方 Estuary Omega 一致，不是本次故障点。
- 不动 `settings.cat` 的存储语义、不动 5 分类 × 5 列表的互斥结构，`id 50` 语义保持不变（检测器契约）。
- 不动颜色/字体/布局坐标，不改版本以外的打包脚本。

## 五、验证边界（说清做不到的部分）

- 云主机无 root、无 `/dev/loop*`，**不能编译完整镜像**，本轮只能做源码/XML/冒烟级验证；
- 真机"焦点是否看得见"必须上机确认：本轮的静态判据能保证"5 列都画焦点"，但无法替代肉眼验证；
- 若上机后仍无高亮，下一手怀疑对象是 `FocusCaret`/`ThemeBrightVar` 变量在双主题下的取值，需要用户提供 `kodi.log` 里 `skin.bluray (version: …)` 那一行与一张焦点态屏摄。

## 六、执行结果（已完成）

| 项 | 落地位置 | 结果 |
| --- | --- | --- |
| F1 | `Includes.xml` `SettingOptionItemFocusedR` + `Settings.xml` 5 处调用 | 完成，冒烟 25e/25f PASS |
| F2 | `Settings.xml` 左列 5 条竖条 `visible` | 完成，冒烟 25g 计数 10 处 |
| F3 | `Settings.xml` 左列 20-24 的 `onright` | 完成，每按钮 5 条（25g PASS） |
| F4 | `Settings.xml` 底部 `BottomNav` 传 `up=24` | 完成 |
| F5 | `Settings.xml` 4 条条件 `onload` → 内置 `SetFocus(2x)` | 完成 |
| F6 | `scripts/smoke-test-dune` 新增 25e/25f/25g | 完成 |
| F7 | `2.0.0~rc128` / `1.0.1R1beta52` / `release-notes-1.0.1R1beta52` | 完成 |
| F8 | audit 8 项 PASS；ant BUILD SUCCESSFUL；smoke PASS=159 FAIL=0 SKIP=104 | 完成 |
| F9 | 提交 `1f7bf4cba7`，已推 `origin/coreelec-21-cpm` | 完成 |

### 补充说明

- F5 最初用的是 `Control.SetFocus(21)`，核对 Kodi 内置函数表后改为 `SetFocus(id)`：
  `Control.SetFocus(id,position)` 是给**列表**定位用的，按钮这类控件用 `SetFocus(id)` 才可靠。
- 冒烟里 25e 的"参数判据"计数固定为 3（焦点竖条 / 焦点字 / 普通字各一处），少于 3 即判失败。
- 审计提示里剩下的 63 条是 `include` 类的历史提示（含 `Home.xml` 的 `NavFocusStyle` 收到未声明参数
  `key`，来自仓库里另一个 session 的焦点图改动），不是本轮改动引入，本轮未动它。
