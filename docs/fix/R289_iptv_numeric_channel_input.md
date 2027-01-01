# R289：IPTV 数字键直接调台不显示数字、单数字等待 2 秒或按 OK 才切台

## 现象（beta123 真机，2027-01-01）

用户反馈全屏看 IPTV 时按遥控器数字键屏幕没有显示输入的数字，感觉必须按 OK 键才跳台，
与电视机直播操作不符，询问能否修改或通过 CoreELEC 设置解决。

## 根因（皮肤未渲染数字输入 + Kodi 默认 2 秒同前缀等待）

1. **Kodi 核心已收到数字，但皮肤完全没有渲染入口**

   Kodi 21.3 `xbmc/pvr/PVRChannelNumberInputHandler.cpp` 把遥控器数字写入输入缓冲，并通过
   `xbmc/pvr/guilib/guiinfo/PVRGUIInfo.cpp` 的 `PVR_CHANNEL_NUMBER_INPUT`（infolabel
   `PVR.ChannelNumberInput`）发布。Estuary 皮肤在 `Includes_PVR.xml` 定义
   `PVRChannelNumberInput`（`<visible>!String.IsEmpty(PVR.ChannelNumberInput)</visible>`，
   `<label>$INFO[PVR.ChannelNumberInput]</label>`），并用于 `DialogSeekBar.xml`、
   `MyPVRChannels.xml`、`MyPVRGuide.xml`、`DialogPVRChannelsOSD.xml`。

   本固件 `skin.bluray 2.0.0~rc175` 整个 `1080p` 目录没有任何 `PVR.ChannelNumberInput`
   引用（真机 `grep -c PVR.ChannelNumberInput Includes.xml` = 0）。核心状态正常更新但屏幕
   没有任何数字反馈，用户无法判断输入是否生效。

2. **单数字频道存在同前缀候选，Kodi 会等待 `numericchannelswitchtimeout`（默认 2000ms）**

   `CPVRChannelNumberInputHandler::AppendChannelNumberCharacter()` 的逻辑：
   - 当前输入缓冲已唯一匹配某个频道号（没有其他频道号以该前缀开头）→ 立即
     `ExecuteAction()` 切台，**不需要 OK**；
   - 仍有其他候选（例如「央视高清」1..17 中单按 `1`，同时存在 `1` 与 `10`~`17`）→ 启动
     定时器等待后续数字，超时时间来自 `CAdvancedSettings`
     `m_iPVRNumericChannelSwitchTimeout`（默认 2000ms，`advancedsettings.xml` 的
     `<pvr><numericchannelswitchtimeout>`，范围 50~60000）。

3. **按 OK 会立即执行当前缓冲，造成「必须按 OK 才跳」的观感**

   `xbmc/pvr/guilib/PVRGUIActionListener.cpp` 的 `ACTION_SELECT_ITEM`（OK）分支先处理
   「频道预览确认」，随后调用 `CheckInputAndExecuteAction()` 立即执行已输入号码。因此单按
   1~9 时：屏幕不显示数字 → 等 1~2 秒没动静 → 按 OK 立刻切台，用户便认为数字键本身不生效。

   `guisettings.xml` 当前 `pvrplayback.confirmchannelswitch=true` 只作用于频道上下键预览
   后的 OK 确认，以及 `pvrplayback.channelentrytimeout`（当前 0）同属上下键预览延迟，
   **不控制数字键直接调台**；改成 false 不能解决本轮问题。

## 修复

### 1. 皮肤新增数字输入提示（不改 Kodi 核心）

- `packages/mediacenter/kodi-theme-bluray/files/1080p/Includes.xml` 新增参数化 include
  `PVRChannelNumberInput`：`300×124` 半透明 `scrim` 底 + 左侧 5px 主题强调条 + `Clock`
  62px 亮色数字居中；`<visible>!String.IsEmpty(PVR.ChannelNumberInput)</visible>`，只读
  显示，不设 `id`、不抢焦点、不绑定任何按键动作。
- 四个窗口各引入一次（与 Estuary 覆盖的窗口一致）：
  - `VideoFullScreen.xml`：全屏直播右上角 `x=1500 y=48`，避开左上 `Player.ShowInfo`
    播放信息条（`x160..1080 y48..160`）；
  - `MyPVRChannels.xml`、`MyPVRGuide.xml`、`DialogPVRChannelsOSD.xml`：默认顶部居中
    `x=800 y=4`（`800..1100 × 4..128`），避开左侧页头标题、右侧 C++ 页头文本
    （`x≥1120`）与 `y=132` 金色分隔线。

### 2. Kodi 默认数字调台等待 2000ms → 1000ms

- `projects/Amlogic-ce/packages/mediacenter/kodi/config/advancedsettings.xml` 新增：

  ```xml
  <pvr>
    <numericchannelswitchtimeout>1000</numericchannelswitchtimeout>
  </pvr>
  ```

  单按带同前缀候选的数字后约 1 秒无后续输入即自动切台；输入唯一完整频道号（如 `13`）仍立即
  切台。CoreELEC 图形设置没有数字输入提示或数字调台超时项，因此显示必须改皮肤、超时走
  Kodi `advancedsettings.xml` 默认值。

## 真机动态复测（beta123，2027-01-01）

设备 `1.0.1R1beta123`、Kodi 21.3、`skin.bluray 2.0.0~rc175`。真机 `/usr` 为只读
squashfs，沿用 R283/R284/R285 的验证方式：读取真机原 XML，补入同一份 R289 片段生成 5 个临时
皮肤文件（`Includes.xml` + 上述 4 个窗口）放到 `/storage/r289/`，逐个 `mount --bind` 覆盖到
`/usr/share/kodi/addons/skin.bluray/1080p/`；临时写入 `/storage/.kodi/userdata/advancedsettings.xml`
（仅 `<pvr><numericchannelswitchtimeout>1000</numericchannelswitchtimeout></pvr>`）；只执行
`systemctl restart kodi.service`，未重启整机、未改 `guisettings.xml`。

JSON-RPC 实测结果：

| 场景 | 步骤 | 实测 |
|---|---|---|
| 单数字自动切台（不按 OK） | 打开频道 2（channelid 65，CCTV2 财经），按 `number1` | +0.15s：`PVR.ChannelNumberInput='1'`，仍在频道 2；+0.60s：仍为 `'1'`、频道 2；约 1.19s 时自动切到频道 1（CCTV1 综合），输入标签清空，全程未发 `select`(OK) |
| 两位频道号 | 在频道 1 按 `number1` → 0.15s 后按 `number3` | 按 1 后 `PVR.ChannelNumberInput='1'`；按 3 后 +0.25s 采样输入缓冲为 `'13'`、切台异步进行中；随后播放项为 13 `CCTV13 新闻`，未按 OK |
| 频道列表窗口 10700 | `GUI.ActivateWindow(tvchannels)` 后按 `number1` | +0.15s：`PVR.ChannelNumberInput='1'`、窗口「电视频道」当前焦点项 `1 CCTV1 综合`；+1.15s 输入缓冲清空（列表内数字仅定位/高亮频道，原生 Kodi 需 OK 播放） |
| EPG 指南窗口 10708 | `GUI.ActivateWindow(tvguide)` 后按 `number1` | +0.15s：`PVR.ChannelNumberInput='1'`、窗口「电视指南」，随后输入超时清空 |
| 皮肤加载日志 | 重启 Kodi 后检查新增 `kodi.log` | `invalid include` / `unresolved include` / `error evaluating` / `failed to load skin` / `PVRChannelNumberInput` 命中 0 条 |

说明：Kodi 内建截图在本机仍输出全黑（R261 记录），无法提供像素级电视截图；数字可见性由
「皮肤 XML 已含可见 label + 真机 `PVR.ChannelNumberInput` 在按键后确为非空值 + 重启后皮肤
解析无报错」三层证据核对。beta124 打包后仍建议在电视上目视确认右上角/顶部居中数字提示样式。

### 清理与恢复

测后已逐个 `umount` 5 个 bind mount，删除 `/storage/r289/` 与临时
`/storage/.kodi/userdata/advancedsettings.xml`，重启 Kodi 回主界面。真机 5 个皮肤文件 MD5
恢复为镜像原值（`Includes.xml f60b7e0a...`、`VideoFullScreen.xml e10d387690...`、
`MyPVRChannels.xml 8bc99994...`、`MyPVRGuide.xml b94875c4...`、
`DialogPVRChannelsOSD.xml 11b6e60f...`），`mount | grep skin.bluray` 无残留，
`systemctl is-active kodi.service` 为 active。当前 beta123 运行态未改变，正式生效需随
beta124 打包。

## 边界与后续

- 全屏直播：修复后按数字显示已输入号码，1 秒超时或完整唯一号码自动切台，无需 OK。
- 频道列表 / EPG 指南：Kodi 21 原生 `CGUIWindowPVRChannels::OnInputDone()` /
  `CGUIWindowPVRGuide::OnInputDone()` 只把选中项定位到对应频道，不直接播放；这是 Kodi 核心
  既有设计，皮肤层只能显示数字，不能改变选择语义。若要求频道列表内按数字也直接切台，需要
  改 Kodi C++ 核心并重新编译 `kodi.bin`，不在本轮皮肤修复范围。
