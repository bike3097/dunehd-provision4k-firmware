# R283：选择对话框（DialogSelect）遥控器下键到不了「取消」

## 现象（beta122 / beta123 真机，2027-01-01）

IPTV Simple Client 打开「配置」时弹出「插件配置和设置」选择框，列表有
`添加插件配置 / 编辑插件设置 / 编辑 "Migrated Add-on Config" [启用] / 删除插件配置`，
底部是「取消」。按遥控器下方向键只会在列表里逐项移动并回绕到首项，永远到不了「取消」；
用户反馈其他插件配置界面也有同样问题（全部复用 Kodi 通用 `DialogSelect` 窗口 12000）。

## 真机动态复现证据（beta123，SSH + JSON-RPC）

```text
kodi-send -a "Addon.OpenSettings(pvr.iptvsimple)"
GUI.GetProperties -> currentwindow id=12000 label=选择对话框
                     currentcontrol.label=编辑 "Migrated Add-on Config" [启用]
Input.Down  x4 -> 焦点只在一/三/四项之间循环，始终不是「取消」
Input.Right x1 -> currentcontrol.label=取消        # 只有右键能到
Input.Left  x1 -> 回到列表
```

`kodi.old.log`（beta122，11:32:57 启动）11:33:16 加载 `DialogSelect.xml`，11:43 前后
没有 `asked to focus, but it can't` 报错，也无 Kodi 崩溃日志；说明不是窗口/点击崩溃，
而是焦点导航配置缺失。当前 beta123 启动日志同样无 UI 错误。

## 根因

`packages/mediacenter/kodi-theme-bluray/files/1080p/DialogSelect.xml` 中简表 `list id=3`
与详表 `list id=6` 只为 `onright` 配了去底部按钮（id8 额外 → id7 取消 → id5 确定）的规则，
没有配 `ondown`。Kodi 源码 `CGUIBaseContainer::OnDown()`：

```cpp
CGUIAction action = GetAction(ACTION_MOVE_DOWN);
bool wrapAround = action.GetNavigation() == GetID() || !action.HasActionsMeetingCondition();
if (m_orientation == VERTICAL && MoveDown(wrapAround))
  return;
CGUIControl::OnDown();
```

列表没有 `ondown` 时 `wrapAround=true`，到末项调用 `MoveDown(true)` 回绕到首项，直接 return，
永远不会把焦点交给下方按钮。列表只有 `onright` 一条出路，所以遥控器按「下」到不了「取消」；
此问题影响所有使用 `CGUIDialogSelect` 的插件配置/选项选择界面。既有 R127 门禁只检查了
列表的 `onright` 和取消按钮的 `onleft/onright`，漏掉了列表 `ondown`，因此门禁误判通过。

## 修复

在 `DialogSelect.xml` 的 `list id=3` 与 `list id=6` 各加三条带条件的 `ondown`，条件与
`onright` 完全一致：

```xml
<ondown condition="Control.IsVisible(8)">8</ondown>
<ondown condition="!Control.IsVisible(8) + Control.IsVisible(7)">7</ondown>
<ondown condition="!Control.IsVisible(8) + !Control.IsVisible(7) + Control.IsVisible(5)">5</ondown>
```

Kodi 列表内部先处理逐项下移，只有到末项 `MoveDown(false)` 返回 false 时才走
`CGUIControl::OnDown()` 执行该焦点跳转，所以长列表/音轨字幕详表滚动不受影响；末项继续按
下键即落到最左可见按钮（单选为「取消」id7，多选为「取消」id7，再右移到「确定」id5）。
`取消` 按钮原有 `onup` 返回列表、`onleft` 返回列表、`ondown` 自环保持不变，形成闭环：
列表 ↔ 取消 ↔ 确定。

## 门禁

- `scripts/smoke-test-dune` R127 断言补强：`list 3/6` 必须同时具备 `onright` 和 `ondown`
  指向 id8/id7/id5 的带条件规则。
- 新增 R283 门禁：校验两个 list 的 `ondown` 条件/目标与 `onright` 完全同步，并校验本修复
  文档与 `docs/wb-followup-R283.md` 存在。

## 真机验收

WB 需重新打包 `skin.bluray`（`kodi-theme-bluray` 包）进系统镜像；`kodi.bin` 无 C++ 改动
无需重编。真机升级后复测：

1. `Addon.OpenSettings(pvr.iptvsimple)` 打开选择框，焦点在列表；
2. 连续按「下」到最后一项后再按一次，应落到「取消」，再按「确定/OK」能关闭弹窗；
3. 列表内向上/向下逐项滚动正常（含音轨/字幕等长列表，不因按一次下就跳走）；
4. 打开其他插件配置选择框（同 `DialogSelect`）按「下」同样可到「取消」；
5. 保留「右」直接到「取消」的旧路径，左/右在列表与底部按钮之间往返正常。

## 真机动态复测结果（beta123，2027-01-01 12:15）

设备已是 `1.0.1R1beta123`（BUILD_ID `d21741ea...`，含 R282）。由于 `/usr` 是只读 squashfs，
测试时把 R283 的 `DialogSelect.xml` 放到 `/storage/DialogSelect-r283.xml`，用
`mount --bind` 临时覆盖 `/usr/share/kodi/addons/skin.bluray/1080p/DialogSelect.xml`
（md5 `f799256a3aefa15790ea5626308c14dc`，含 2 处 R283 注释），仅 `systemctl restart kodi.service`，
未重启整机、未改任何配置或设置项；测完已 `umount` 恢复原文件（md5 `c7696f2c81dbdacf7f9e2688fa619d85`）
并删除临时文件、再次重启 Kodi 回到主界面。

JSON-RPC 实测（`GUI.GetProperties` + `Input.*`）：

```text
OPEN  | 12000 选择对话框 | 编辑 "Migrated Add-on Config" [启用]
Down1 | 12000 选择对话框 | 编辑 "Migrated Add-on Config" [启用]
Down2 | 12000 选择对话框 | 取消          <-- 修复后下键可达
Select| 10000 主界面     | 影片          <-- 取消能正常关闭弹窗
REOPEN 后：Right -> 取消；Up/Left -> 回到列表项；Right -> 取消；Select -> 主界面（旧路径全部保留）
```

复测期间 `kodi.log` 无 `error <general>`、无 `asked to focus, but it can't`，无崩溃；
`journalctl` 显示 kodi.service 每次 `Deactivated successfully`（7–10 秒，无 `stop-sigterm timed out`/SIGKILL）。
真机正式生效仍需 WB 将本 XML 打进 beta124 系统镜像（当前设备已恢复 beta123 原版文件，未留临时覆盖）。
