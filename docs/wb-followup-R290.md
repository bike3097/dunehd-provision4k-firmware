# WB 交接单：R290 IPTV 直播遥控上下键切台/左右键音量（下一版 beta124）

## 交付内容

- 修改 `packages/mediacenter/kodi-theme-bluray/keymaps/zz-bluray-playback.xml`
  （打包到 `/usr/share/kodi/system/keymaps/zz-bluray-playback.xml`），新增 `FullscreenLiveTV` 节：
  - `<left>VolumeDown</left>`、`<right>VolumeUp</right>`：直播全屏左右键调音量，不再
    `StepBack/StepForward` 快进快退；
  - `<up>ChannelUp</up>`、`<down>ChannelDown</down>`：直播全屏上下键直接切台，绕开
    `pvrplayback.confirmchannelswitch=true` 时 Up/Down 的 `NO_SWITCH` 预览需 OK 流程；
  - 不改 `FullscreenVideo` / `VideoOSD`；录像/回放/本地视频仍走 `FullscreenVideo`，左右键
    保持默认 `StepBack/StepForward` 快进快退（Kodi `WindowTranslator` 按 PVRChannelInfoTag
    区分直播窗口，录像 CFileItem 只有 recording 标签）。
- 根因：默认 `remote.xml` 的 `FullscreenLiveTV` 左右键是 StepBack/StepForward、上下键是
  Up/Down；设备 `guisettings.xml` 当前 `confirmchannelswitch=true`、`channelentrytimeout=0`；
  keymap 不支持条件/单键多动作，因此按窗口拆分。未改 Kodi 核心、未改 `guisettings.xml`。
- 单按数字 `0`：Kodi 原生 `SwitchToPreviousChannel()` 特例，会在当前台与上一台间来回切换
  （3↔4），先按 1 再按 0 会拼成频道 10；无设置项可关，属正常电视行为，本轮保留未改。
- 门禁：`scripts/smoke-test-dune` 新增 R290 断言（`FullscreenLiveTV` 四方向映射、
  `FullscreenVideo` 不被覆盖、文档断言）。
- 文档：`docs/fix/R290_iptv_live_tv_remote_keys.md`。

## 构建要求

- 本修复只涉及 keymap XML，**不需要重新编译 `kodi.bin`**，Kodi 补丁不变；请与 R283/R284/
  R285/R287/R288/R289 一起打包生成 beta124 系统镜像。
- 发布回执请确认：镜像内 `/usr/share/kodi/system/keymaps/zz-bluray-playback.xml` 含
  `FullscreenLiveTV` 节且 left=VolumeDown、right=VolumeUp、up=ChannelUp、down=ChannelDown；
  `FullscreenVideo` 节仍无 left/right 覆盖。
- 真机动态验证已在 beta123 上用临时 bind mount 完成并恢复（目标 md5 恢复
  `2f4ea2381292113dadf2bbdce8c61f1e`，`/storage/r290` 已删，无残留挂载），当前 beta123
  运行态未改变；正式生效需进 beta124。

## 真机验收（beta124）

1. 全屏播放 IPTV 直播：按遥控器上/下键应直接切换到上一台/下一台，无需按 OK；按左/右键应
   出现音量条并调节音量，不再快进/快退。
2. 播放录像/回放或本地视频：按左右键应仍是快进/快退（Kodi StepBack/StepForward），按上下键
   保持原有行为。
3. 观察 `confirmchannelswitch=true` 保留时，直播上下键仍直接切台；打开 OSD（OK 调出）后
   左右键应正常在 OSD 控件间导航，不误触音量。
4. 单按 `0` 在最近两个频道间来回切换属 Kodi 原生行为，验收记录现象即可，不作为缺陷。
5. 验收通过后回填发布回执，并按 R287/R288 交接单清理 beta123 遗留的 `/storage/.config` 覆盖项。
