# WB 交接单：R289 IPTV 数字键输入不显示数字、单数字需等 2 秒或按 OK 才切台（下一版 beta124）

## 交付内容

- 皮肤 `skin.bluray` 新增 `PVRChannelNumberInput` 输入提示（只读、不抢焦点、不绑定动作）：
  - `packages/mediacenter/kodi-theme-bluray/files/1080p/Includes.xml`：新增 include 定义
    `PVRChannelNumberInput`（`$INFO[PVR.ChannelNumberInput]`，`Clock` 62px，`300×124`
    `scrim` 底 + 左侧 5px 强调条，`visible=!String.IsEmpty(PVR.ChannelNumberInput)`）。
  - `VideoFullScreen.xml`：引用该 include（全屏直播右上角 `x=1500 y=48`，避开左上播放信息条）。
  - `MyPVRChannels.xml`、`MyPVRGuide.xml`、`DialogPVRChannelsOSD.xml`：引用该 include
    （顶部居中 `x=800 y=4`，避开页头标题/右侧文本与金色分隔线）。
- 根因：Kodi 核心实际已把按键写入 `PVR.ChannelNumberInput`，但 `skin.bluray` 整个皮肤没有
  任何窗口引用该 infolabel，屏幕无数字反馈；同时单数字频道存在同前缀候选（1 与 10~17）时
  Kodi 默认等待 `numericchannelswitchtimeout=2000ms`，期间按 OK 会被 `PVRGUIActionListener`
  当作立即执行输入缓冲，造成「看不到数字、必须按 OK 才跳」。
- 调台等待时间：`projects/Amlogic-ce/packages/mediacenter/kodi/config/advancedsettings.xml`
  新增 `<pvr><numericchannelswitchtimeout>1000</numericchannelswitchtimeout></pvr>`
  （Kodi 默认 2000ms → 1 秒；唯一完整频道号仍立即切台）。未改
  `guisettings.xml`（`confirmchannelswitch` 只影响上下键预览确认，与数字键无关）。
- 门禁：`scripts/smoke-test-dune` 新增 R289 门禁（include 定义与可见条件、4 个窗口各引用一次
  且坐标正确、advancedsettings 值 1000、文档断言）。
- 文档：`docs/fix/R289_iptv_numeric_channel_input.md`。

## 构建要求

- 本修复只涉及皮肤 XML 和 `advancedsettings.xml`，**不需要重新编译 `kodi.bin`**，35 个
  Kodi 补丁不变；请与 R283/R284/R285/R287/R288 一起打包生成 beta124 系统镜像。
- 发布回执请确认：
  - 镜像内 `/usr/share/kodi/addons/skin.bluray/1080p/Includes.xml` 含 `PVRChannelNumberInput`
    定义，`VideoFullScreen.xml` / `MyPVRChannels.xml` / `MyPVRGuide.xml` /
    `DialogPVRChannelsOSD.xml` 各含 R289 引用；
  - 镜像内 `/usr/share/kodi/system/advancedsettings.xml` 含
    `<pvr><numericchannelswitchtimeout>1000</numericchannelswitchtimeout></pvr>`（由
    `projects/Amlogic-ce/packages/mediacenter/kodi/config/advancedsettings.xml` 合并生成）。
- 真机动态验证已在 beta123 上用临时 bind mount + 临时 profile advancedsettings 完成并恢复，
  当前 beta123 运行态未改变；正式生效需进 beta124。

## 真机验收（beta124）

1. 全屏播放 IPTV 直播，按遥控器数字键（如单按 `1` 或依次按 `1`、`3`）：屏幕应立刻显示大号
   数字（全屏右上角胶囊提示），单数字约 1 秒后自动切台，两位唯一频道号立即切台，全程无需按 OK。
2. 在电视频道列表（10700）、EPG 指南（10708）、频道 OSD（10608，播放中切频道列表）内按数字：
   顶部居中应显示已输入号码，超时后自动清空；列表/指南只定位高亮，按 OK 播放（Kodi 原生设计）。
3. 确认全屏数字提示不遮挡左上 `Player.ShowInfo` 播放信息条，列表/指南内不遮挡页头标题、
   右侧页头文本和金色分隔线，不抢焦点、不影响列表按键导航。
4. 记录 `kodi.log` 无 `invalid include` / `unresolved include` / `error evaluating` 与新
   error；验收通过后回填发布回执。若 beta123 runtime 还留有 R287/R288 的 `/storage/.config`
   覆盖脚本/unit，验收后按对应 WB 回执清理。
