# R290：IPTV 直播遥控上下键直接切台、左右键调音量（回放保留快进快退）

## 现象（beta123 真机，2027-01-01）

用户反馈全屏看 IPTV 直播时：

1. 遥控器上下键不能像电视机一样直接切台，会进入频道信息/预览，需要按 OK 才切换；
2. 遥控器左右键走的是快退/快进，不是音量加减，与电视机直播操作不符；
3. 如果有可回放的录像/点播内容，希望左右键仍然可以快进快退；
4. 询问单按数字 `0` 在当前台与上一个台之间来回切换（3→4 后按 `0` 回 3，再按 `0` 回 4）是否正常。

## 根因（Kodi 21.3 源码与真机 keymap）

1. **默认 keymap 把直播全屏的左右键映射为快进快退，上下键仍是焦点移动**

   真机 `/usr/share/kodi/system/keymaps/remote.xml` 默认键位：
   - `<FullscreenLiveTV>`：`left=StepBack`、`right=StepForward`、`up=Up`、`down=Down`，
     `pageplus=ChannelUp`、`pageminus=ChannelDown`；
   - `<FullscreenVideo>`：`left=StepBack`、`right=StepForward`、`up=ChapterOrBigStepForward`、
     `down=ChapterOrBigStepBack`；
   - 音量加/减在默认配置里是 `volumeplus/volumeminus` 两个独立键，不是左右方向键。

   本固件已有 `zz-bluray-playback.xml`（R124/R261）只覆盖 `FullscreenVideo` 与 `VideoOSD` 的
   快进/快退、返回和切集，没有 `FullscreenLiveTV` 节，因此直播仍走系统默认。

2. **`confirmchannelswitch=true` 时，上下键（ACTION_MOVE_UP/DOWN）只预览不切台**

   真机 `guisettings.xml` 当前 `pvrplayback.confirmchannelswitch=true`、
   `pvrplayback.channelentrytimeout=0`。Kodi
   `xbmc/pvr/guilib/PVRGUIActionListener.cpp::GetChannelSwitchMode()` 对
   `ACTION_MOVE_UP/DOWN` 在 `confirmchannelswitch=true` 时返回 `NO_SWITCH`（先弹频道信息/
   预览，需要 OK 确认）；而 `ACTION_CHANNEL_UP/DOWN` 无论该设置如何都返回
   `INSTANT_OR_DELAYED_SWITCH`。真机 `channelentrytimeout=0`，所以把上下键映射成
   `ChannelUp/ChannelDown` 后按一下立即 `SwitchToCurrentChannel()`，无需 OK，也不需要修改
   `guisettings.xml`（可保留用户设置）。

3. **keymap XML 不支持按条件或单键多动作，只能按窗口区分直播与回放**

   Kodi `xbmc/input/keymaps/ButtonTranslator.cpp` 的 `MapAction()` 每个按键只保留一个动作、
   无 condition 属性，不能在单条 keymap 中按 `Player.SeekEnabled` 动态切换左右键行为。但
   `xbmc/input/WindowTranslator.cpp::GetVirtualWindow()` 会按播放项类型选择虚拟窗口：
   - 直播频道（`CurrentFileItem().HasPVRChannelInfoTag()`）→ `WINDOW_FULLSCREEN_LIVETV`
     （10800，`FullscreenLiveTV`，数字输入/频道预览虚拟窗口均 fallback 到 10800）；
   - 录像（PVR recording）→ `CFileItem(const std::shared_ptr<CPVRRecording>&)` 只设置
     `m_pvrRecordingInfoTag`、不设置频道标签（`xbmc/FileItem.cpp:251-256`），本地视频/点播
     同理不是直播频道，因此仍走 `WINDOW_FULLSCREEN_VIDEO`（`FullscreenVideo`）。

   所以只要在 `zz-bluray-playback.xml` 新增 `FullscreenLiveTV` 节覆盖直播全屏，不改
   `FullscreenVideo`，就能天然实现「直播左右键音量、录像/回放/点播左右键快进快退」。

4. **单按数字 `0` 切换上一个台是 Kodi 原生设计，不是固件/R289 问题**

   Kodi `xbmc/pvr/guilib/PVRGUIActionsChannels.cpp` 的
   `CPVRChannelSwitchingInputHandler::AppendChannelNumberCharacter()`：

   ```cpp
   // special case. if only a single zero was typed in, switch to previously played channel.
   if (GetCurrentDigitCount() == 0 && cCharacter == '0')
   {
     SwitchToPreviousChannel();
     return;
   }
   ```

   `CPVRPlaybackState::OnPlaybackStarted()` 每次切台时把 `lastPlayed` 与
   `previousToLast` 交换记录。于是 3→4 后 `previous=3`，按 `0` 切回 3，此时 `previous=4`，
   再按 `0` 又切回 4，形成来回切换；这与电视机「0 键返回上一频道」的用法一致。若先按 `1`
   再按 `0`，输入缓冲非空会拼成频道 `10`，不会触发上一台。CoreELEC/Kodi 图形设置没有关闭
   该行为的选项（需改 Kodi 核心），本轮不修改核心，保留原生行为。

## 修复

只修改 `packages/mediacenter/kodi-theme-bluray/keymaps/zz-bluray-playback.xml`（打包目标
`/usr/share/kodi/system/keymaps/zz-bluray-playback.xml`，`zz-` 前缀保证在 `remote.xml` 与
`keyboard.xml` 之后加载覆盖默认），新增 `FullscreenLiveTV` 节：

```xml
<FullscreenLiveTV>
  <remote>
    <left>VolumeDown</left>
    <right>VolumeUp</right>
    <up>ChannelUp</up>
    <down>ChannelDown</down>
  </remote>
</FullscreenLiveTV>
```

- `FullscreenVideo`、`VideoOSD` 两节保持 R124/R261 原样，未改任何左右键动作；录像/回放/
  本地视频左右键仍是 Kodi 默认 `StepBack/StepForward` 快进快退。
- 未改 `guisettings.xml`、未改 Kodi 核心、未新增设置项；`confirmchannelswitch=true` 与
  `channelentrytimeout=0` 保持不变。

## 真机动态复测（beta123，2027-01-01）

设备 `1.0.1R1beta123`、Kodi 21.3。沿用 R289 的验证方式：真机 `/usr` 为只读 squashfs，
把补入 `FullscreenLiveTV` 的同一份 keymap 放到 `/storage/r290/zz-bluray-playback.xml`
（md5 `81af1ba2fec0a9fe462ed76802307ed0`），`mount --bind` 覆盖
`/usr/share/kodi/system/keymaps/zz-bluray-playback.xml`，仅 `systemctl restart kodi.service`。
测前读取真机 `guisettings.xml`：`pvrplayback.confirmchannelswitch=true`、
`pvrplayback.channelentrytimeout=0`，全程未改。

1. **keymap 加载**：重启后挂载目标 md5 = `81af1ba2fec0a9fe462ed76802307ed0`，`kodi.log`
   出现 `Loading special://xbmc/system/keymaps/zz-bluray-playback.xml`，无
   `Error loading keymap` / `Doesn't contain <keymap>` / `invalid keymap`。
2. **音量动作语义**（`Input.ExecuteAction` 直接验证被映射的目标动作）：初始 `(volume=60,
   muted=false)`；执行 `volumedown` 后 `(55,false)`；执行 `volumeup` 后 `(60,false)`；
   `Application.SetVolume/SetMute` 恢复 `(60,false)`。
3. **单按 0 上一台切换**（`Player.Open` 频道 3=channelid 27、4=channelid 24 后连续
   `number0`）：4→3 用时 1.17s，3→4 用时 1.54s，确认来回切换，与源码分析一致。
4. **上下切台目标动作语义**（`confirmchannelswitch=true` 不变，直接执行 `channelup` /
   `channeldown`）：频道 3 执行 `channelup` 后 0.75s 到频道 4；执行 `channeldown` 后 2.23s
   回到频道 3（均无需 `select`/OK；时间包含流起播耗时）。
5. **回放/录像不受影响**：`FullscreenVideo` 节未包含 `left/right` 覆盖，仓库 diff 仅新增
   `FullscreenLiveTV` 与注释；按 Kodi 窗口分发，录像/本地视频走 `FullscreenVideo`，左右键仍为
   默认 `StepBack/StepForward`。
6. **清理恢复**：`umount` 挂载、删除 `/storage/r290`、停止播放并回主界面、重启
   `kodi.service`；最终 `mount | grep keymaps` 为空，目标 keymap md5 恢复原值
   `2f4ea2381292113dadf2bbdce8c61f1e`，`kodi.service` active，beta123 运行态未改变。

### 验证边界

- 真机没有外部物理遥控注入通道，JSON-RPC `Input.ExecuteAction` 直接执行动作、不经过 keymap
  翻译。因此「物理左/右/上/下键被映射为 Volume/Channel 动作」由 keymap 加载日志、XML 内容与
  Kodi `zz-` 后加载覆盖规则共同验证；目标动作的切台/音量语义与耗时已用真机动态实测。
- `channelup`/`channeldown` 是 Kodi 原生频道切换动作，按当前活动分组顺序切台；`0` 键行为
  属于 Kodi 核心，未改。
- 正式生效需进入 beta124 打包；当前 beta123 仍是原 keymap。

## 门禁

`scripts/smoke-test-dune` 新增 R290 断言：`FullscreenLiveTV` 节存在且 remote 四个方向映射
正确、`FullscreenVideo` 无 `left/right` 覆盖（确保回放快进快退保留）、文档与 WB 关键内容
断言。
