# R284：电视频道列表按右键焦点困在滚动条，回不到列表/底部按钮

## 现象（beta123 真机，2027-01-01）

用户反馈频道列表也有与 R283（DialogSelect 下键到不了取消）同类的遥控器焦点问题。
真机复测确认：在「电视频道」窗口（`MyPVRChannels.xml`，窗口 10700）的频道列表上按遥控器
「右」键，焦点会移到右侧滚动条（`currentcontrol.label` 变成 `8/18` 这类页码/序号文本）；
之后按「左」「右」都没有反应，按「上/下」只在滚动条内翻页，回不到频道列表，也到不了
底部工具条和底部「返回」按钮，只能按返回键退出窗口。频道录制、搜索、定时、提供商四个
PVR 列表窗口的滚动条存在同一配置缺失。

## 真机动态复现证据（beta123，SSH + JSON-RPC）

修复前（设备为 `1.0.1R1beta123`，BUILD_ID `d21741eaa2...`，系统皮肤原版 md5
`8bc999948818c82583a3c5c7c882fda9`）：

```text
GUI.ActivateWindow(tvchannels) -> 10700 电视频道 | 焦点 CCTV16 奥林匹克
Input.Down x? -> ... -> 组: 央视高清 -> 返回     # 列表下键到工具栏/返回本身正常
Input.Up x2   -> 组: 央视高清 -> CCTV16 奥林匹克
Input.Right   -> 10700 | 8/18                  # 焦点进入滚动条 60
Input.Left x2 -> 10700 | 8/18                  # 左键无反应，回不到频道列表
Input.Up x2   -> 10700 | 0/18                  # 上下键只在滚动条内翻页
Input.Down x2 -> 10700 | 8/18
```

`kodi.log` 无 `error <general>`、无 `asked to focus, but it can't`、无崩溃；这是焦点导航
配置缺失，不是 Kodi 异常。OSD 频道列表（`DialogPVRChannelsOSD.xml` 列表 id=11，仅列表
无底部按钮）按上/下 18 项后回绕、返回键关闭正常；`MyPVRChannels` 底部工具条「显示隐藏
频道」单选（id=6）在 IPTV Simple 无隐藏频道时由 C++ `SetVisible(HasHiddenChannels())`
隐藏，因此左右遍历跳过它属正常。

## 根因

`MyPVRChannels.xml` / `MyPVRRecordings.xml` / `MyPVRSearch.xml` / `MyPVRTimers.xml`
的列表 `id=50` 均配置了 `<onright>60</onright>`，把焦点交给滚动条 `id=60`，但这四个
窗口的 `scrollbar id=60` 没有配置任何方向键导航（`MyPVRProviders.xml` 的滚动条 60 同缺）；
进入滚动条后 Kodi 无 `onleft/onright` 动作可执行，焦点无法离开。仓库里其它对话框
（`DialogSettings.xml`、`DialogAddonSettings.xml`、`FileBrowser.xml` 等）的滚动条 60
都配了 `onleft` / `onright`，PVR 列表是唯一漏配的一组。R283 修的是列表只有 `onright`
没有 `ondown` 导致下键回绕；本次是滚动条有入口无出口的同类焦点死胡同。

## 修复

在以下 5 个 PVR 窗口的 `scrollbar id=60` 开头补 `onleft/onright` 回到列表 `id=50`，
不改动列表 `onright>60`（保留原右键进滚动条能力）与滚动条上下键翻页行为：

- `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRChannels.xml`
- `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRRecordings.xml`
- `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRSearch.xml`
- `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRTimers.xml`
- `packages/mediacenter/kodi-theme-bluray/files/1080p/MyPVRProviders.xml`

```xml
<!-- R284：列表右键会聚焦滚动条，滚动条必须能左右返回列表 id=50；
     否则焦点困在滚动条上（左右无反应、下键到不了底部工具条/返回）。 -->
<onleft>50</onleft><onright>50</onright>
```

## 门禁

- `scripts/smoke-test-dune` 新增 R284 门禁：5 个 PVR 文件的滚动条 60 必须含 R284 注释
  且 `onleft`/`onright` 均为 `50`；并扫描 `1080p/*.xml` 全局规则：任何非滚动条控件的
  `onleft/onright/onup/ondown` 指向某个 `scrollbar id` 时，该滚动条必须至少有一条
  导航指向同文件内有效的非滚动条控件，防止再出现「有入口无出口」的滚动条死胡同。
- 同时校验本修复文档与 `docs/wb-followup-R284.md` 存在。

## 真机动态复测结果（beta123，2027-01-01 12:31）

设备为 `1.0.1R1beta123`（BUILD_ID `d21741eaa29634d6d79689dbaf7476f638214d0c`，含
R282，尚未包含 R283/R284）。`/usr` 为只读 squashfs，测试时把修改后的
`MyPVRChannels.xml`（md5 `277d1156a65c60b631603c4dd93aa8f5`，含 1 处 R284）放到
`/storage/MyPVRChannels-r284.xml`，`mount --bind` 临时覆盖
`/usr/share/kodi/addons/skin.bluray/1080p/MyPVRChannels.xml`，仅执行
`systemctl restart kodi.service`，未改任何设置项、未重启整机。测完已 `umount` 恢复
原文件（md5 回到 `8bc999948818c82583a3c5c7c882fda9`，`grep -c R284` 为 0、无 bind），
删除 `/storage/MyPVRChannels-r284.xml` 并再次重启 Kodi 回主界面。

JSON-RPC + `Input.*` 实测（`GUI.GetProperties` 读取窗口与当前焦点标签）：

```text
OPEN  | 10700 电视频道 | CCTV13 新闻
Down x17 -> CCTV16 奥林匹克；Down18 -> 组: 央视高清；Down19 -> 返回   # 列表下键仍可到底部
Up1 -> 组: 央视高清；Up2 -> CCTV16 奥林匹克
Right -> 8/18（滚动条）| Left -> CCTV16 奥林匹克                    # 修复：左键返回列表
Right -> 8/18 | Right -> CCTV16 奥林匹克                            # 修复：右键也返回列表
Right -> 8/18 | Up -> 0/18 | Left -> CCTV8 电视剧                   # 滚动条上下翻页保留，左键回列表
Down1..8 -> CCTV9..CCTV16；Down9 -> 组: 央视高清；Down -> 返回；Select -> 10000 主界面
```

复测期间 `kodi.log` 无 `error <general>`、无 `asked to focus, but it can't`；
`journalctl -u kodi.service` 两次重启均 `Deactivated successfully`（8–9 秒，无
`stop-sigterm timed out`/SIGKILL）。当前设备已恢复 beta123 原版皮肤文件、未留临时覆盖；
正式生效需 WB 将 5 个 XML 打进 beta124 系统镜像。
