# 2026-12-17 Kodi 日志分析（beta59 / 21.3）

分析文件：`kodi.log`（21:02 启动，新会话）、`kodi.old.log`（20:45–21:01 会话）。
结论：**没有内核 panic、OOM、段错误或 Kodi 自身致命崩溃记录；新会话启动干净。**
旧会话有几个真实问题（播放超时/ISO 打不开/ALSA 错误/蓝屏服务异常）需区分处理。

## 1. 新会话（kodi.log，21:02）——健康

- Kodi 21.3（21.3-Omega，CPM 构建），skin.bluray `2.0.0~rc136` 从 `/usr/share/kodi/addons/skin.bluray` 加载；
- 语言已是 `zh_cn`，字体 `Default`（R143 默认值已在这轮启动生效）；
- 21:02:21 加载皮肤 → 21:02:31 Emby 同步结束，约 10 秒，无业务 error；
- 仅剩良性告警：
  - `Skipping addon 'xbmc.versioncheck': missing version attribute`（随系统自带，无影响）
  - `JSONRPC Could not parse Setting.Details.SettingList`（远程控制/App 查询设置列表的无害告警）
  - `UPower` D-Bus 不可用（CoreELEC 无 UPower，无害）
  - Emby `EMBY_widget_refresh` / `clienttimeout` 插件提示（插件自身提示）

## 2. 旧会话（kodi.old.log）真实问题

### 2.1 观影卡顿：Emby 本地流转发 5 秒超时（严重度中）

- 20:56:04 起播放《怪兽大学》成功，但 20:56:09 出现：
  `CCurlFile::CReadState::FillBuffer Failed: Timeout was reached(28)`
- 同时 `advancedsettings.xml` 配了 `<curlclienttimeout>5</curlclienttimeout>`（5 秒）。
- 本地 Emby `localhost:57342` 代理源盘（F: 影片目录）码率高/盘速抖动时 5 秒即断流，表现为卡顿/重缓冲；
  随后 websocket `Interrupted/603` 也由此引发。
- 建议：用户配置 `/storage/.kodi/userdata/advancedsettings.xml` 把 `curlclienttimeout` 提高到 30
  （或删掉过低的超时配置），网络/磁盘慢时不要用 5 秒。此文件是用户自定义，不在固件源码内。

### 2.2 4 部蓝光 ISO 点播直接失败（严重度中，属 Emby/路径映射）

- 20:55:36–20:55:56 连续点播 4 个 `videodb://movies/titles/...`：
  - `Error on dvdnav_open_stream`
  - `CVideoPlayer::OpenInputStream - error opening [videodb://movies/titles/203...]`
  - `Error getting F:/影片/.../*.bluray.iso/`
- 根因：Emby 媒体库条目里的文件路径仍是服务器 Windows 盘符 `F:/影片/...`，
  普通 MKV 由 Emby 插件走 `localhost:57342/emby_addon_mode/...` 代理成功；
  但 `.bluray.iso` 是光盘镜像，Kodi 走 `dvdnav` 需要本地可读目录/UDF，插件没有把它正确转成 HTTP 流。
- 不是固件崩溃；解决方向：ISO 原盘用 SMB/NFS 直接挂载或本地挂载后播放（不用 Emby 代理），
  或在 Emby 插件里关闭 ISO 直连/改用原生路径。截图外的问题可后续专项处理。

### 2.3 暂停/恢复后 ALSA 报错（严重度中）

- 20:57:15 播放中多次：`CAESinkALSA::HandleError snd_pcm_writei -77 (File descriptor in bad state)`。
- HDMI 音频在暂停/恢复/切换音频格式后 sink 句柄失效；可能表现为无声、卡住或需要重开视频。
- 这是 Amlogic ALSA 已知边界问题，和皮肤/UI 无关；本次新日志未复现（还没播放）。
  若再遇：记录 `dmesg`，尝试设置 → 系统 → 音频输出切换设备/重选 HDMI 或开启直通对比。

### 2.4 系统重启/关机前 CoreELEC-settings 蓝牙 D-Bus 异常（严重度低）

- 21:01:30：`dbus_bluez.py Release: NotImplementedError`（service.coreelec.settings 线程）。
- Python 回调异常，只终止该蓝牙 agent 线程，不会导致内核死机；
  但旧日志在这里**戛然而止**，没有 Kodi 正常关机日志，21:02:19 新进程启动。
  说明这次是断电/硬复位/进程被直接终止，或是上次卡住后用户强制重启。
  单凭 kodi.log 无法区分「系统卡死」与「人工断电」；若复现卡死，请提供重启后的 `dmesg` / journal。

### 2.5 第三方皮肤 skin.confluence.minsk 引发一连串报错（严重度低，已回退）

- 20:49 用户装/切到 `skin.confluence.minsk` 后：
  - `script.skinvariables` JSON 解析失败 / 插件找不到；
  - `Skin has invalid include: HiddenObject`；
  - 多个 `Window Translator: Can't find window` / `invalid destination window`；
  - Python 回调异常，最后切回 bluray 后恢复。
- 该第三方皮肤依赖缺失/不兼容 Kodi 21.3，建议不要作为日常皮肤；与本固件皮肤无关。

## 3. Emby 相关其它告警（非崩溃）

- 206 条 `No mediastreams found`（多数是 `.bluray.iso` 条目，同一 ISO 路径问题）；
- 26 条 `AspectRatio not detected`（花絮/短片视频无宽高比元数据，可忽略）；
- Emby 下载/刮削过程中的 404/超时属插件网络波动。

## 4. 用户自定义脚本告警（非崩溃，建议整理）

- `CPythonInvoker Script invoked without an addon`：`FAVCHECK.py`、`FileSize`、`R5plot.py`、`HistoryRecord` 等；
- `[R5plot.py] 系统版本校验失败，静默退出`（脚本不认识 beta59 版本号）；
- `[HistoryRecordScript] Error saving JSON: [Errno 2] No such file or directory: ''`。
  这些脚本直接放在 `/storage` 下被 Kodi 21 以无 addon 方式执行；当前只是 warning，未来 Kodi 版本会拒绝执行，
  且部分脚本每次播放都起 Python 进程会增加延迟，建议后续封装成正式插件或关闭不用的脚本。

## 5. 本次固件对应修复

- 图片弹窗问题 → R143 重写 `DialogProgress.xml` / `DialogExtendedProgressBar.xml`，皮肤升 `rc137`；
- 默认英文/按键音 → R143 重写 `cn-defaults-heal.py`（旧标记不再跳过，首次强制收敛 + 每次开机自愈）；
- 日志中 2.1/2.2/2.3/2.4 属用户环境/Emby 插件/上游音频问题，给出以上建议，后续按需专项修。