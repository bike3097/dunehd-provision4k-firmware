# R261 / beta106：beta105 真机日志一次性修复（快进快退、截屏花屏、冷启动、日志残留）

- 轮次：R261（beta106，源码修复，未 WB 构建）
- 关联：`release-notes-1.0.1R1beta106`、`docs/wb-followup-R261.md`、`docs/fix/R261_checks_push_log.md`
- 输入日志：beta105 `kodi.log`、`kodi.old.log`、`dune-control.log`、`screenshot00000/1/2.png`，以及 v6.6 日志包中 boot-1/boot-2/dmesg/selftest。

## 1. 快进/快退按一下持续快进快退，必须按暂停才恢复

### 证据
- `kodi.log` 20:18:55–20:20:24 播放《蛟龙行动》期间：
  - `FastVFS: worker reset target=...` 每秒递增约 150–200MB，随后回退约 109MB/步；
  - 停播汇总 `FastVFS close summary ... seeks=54 resets=42`；
  - 伴随 `OutputPicture - timeout waiting for buffer`（20:20:09）、`decoder timeout - elf:[5000ms]`（20:01:30/20:01:40/20:20:21）。
- 源码：默认 `system/keymaps/remote.xml` `<forward>FastForward</forward>`、`<reverse>Rewind</reverse>`，`keyboard.xml` `<f>FastForward</f>`、`<r>Rewind</r>`；皮肤 `VideoOSD.xml`/`PlayerControls.xml` 使用 `PlayerControl(Rewind/Forward)`。Kodi `Application::OnAction` 对 `ACTION_PLAYER_FORWARD/REWIND` 调 `SetPlaySpeed` 循环 1→2→4→8→16→32x，只有 `ACTION_PAUSE`/`ACTION_PLAYER_PLAY` 才 `SetPlaySpeed(1)`。

### 修复
- `packages/mediacenter/kodi-theme-bluray/files/1080p/VideoOSD.xml`、`PlayerControls.xml`：快退/快进按钮 `PlayerControl(Rewind/Forward)` → `PlayerControl(SmallSkipBackward/SmallSkipForward)`。
- `packages/mediacenter/kodi-theme-bluray/keymaps/zz-bluray-playback.xml`：在 `<FullscreenVideo>` 与 `<VideoOSD>` 的 `<remote>` 增加 `<forward>PlayerControl(SmallSkipForward)</forward>`、`<reverse>PlayerControl(SmallSkipBackward)</reverse>`；新增 `<keyboard>` 段 `<f>/<r>/<fastforward>/<rewind>` 全部映射 `SmallSkipForward/Backward`，覆盖默认键表并保留 back/上下集映射。
- 行为：按一次立即前/后跳 30 秒并保持 1x；连按/长按为多次 30 秒步进，不再进入持续倍速，无需暂停解锁；倍速风暴导致的 FastVFS 反复 reset 与 decoder timeout 随之消失。

## 2. 截屏花屏（第五轮，最终定案：停止混入视频层）

### 证据
- beta105 三张真机截图：`screenshot00000.png` 左阶梯彩条+右上噪点+整屏彩条；`screenshot00001.png` 整屏 RGB 竖向彩条/噪点；`screenshot00002.png` 主体星空正常但右上阶梯状彩条/噪点。
- 历史 R230（补丁 114/120 GL backbuffer）、R246（补丁 124 强制 S24_RGB/pread）、R252（补丁 130 CoreELEC 22 `CAP_FLAG_AT_END` 帧尾回调）均在真机复现，证明该硬件/内核组合上 `amvideocap`/GE2D 对 4K 10bit/DV 输出帧的抓取本身会返回未完成或已回收缓冲。
- `kodi.log` INFO 级无任何 `CScreenshotAML` 调试行，无法证明帧尾回调拿到完整帧。

### 修复
- 新增 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-132-r261-screenshot-overlay-only.patch`（第 31 个内置补丁）：
  - `CScreenshotAML::CaptureVideoFrame` 彻底删除 `/dev/amvideocap0` 打开、`AMVIDEOCAP_*` ioctl、GE2D 转换与视频层读取；
  - 仅输出 GL 捕获的 GUI 覆盖层（字幕、OSD、菜单、通知），预乘 RGBA 中 `alpha==0` 像素填不透明黑、半透明文字保持预乘 RGB 合成到黑底、`alpha=0xff`；
  - 输出 INFO：`CScreenshotAML::CaptureVideoFrame - R261 clean overlay screenshot {W}x{H} (video layer disabled)`。
- 结果：任意播放格式/时刻截屏都不再出现彩条、噪点、脏块或半透明残影；播放中截图背景为纯黑+OSD/字幕（不含影片画面），主界面/菜单截图与原来一致。
- 取舍：不再保留任何未验证可靠性的视频层抓帧回退分支；如未来必须带影片画面，需改用硬件编码帧回调或内核 amvideocap 修复后再单独立项。

## 3. 重启/冷启动偶发无法进桌面（R260 根因修复）

- 删除 `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko`：该文件为 103.20.56.42 预编译 vendor 模块（自报 `KERNEL_VERSION = 4.9.255`），v6.6 dmesg 有 133 行 `dhdpci: disagrees about version of symbol ...`，10.669s 触发 `WARNING: CPU: 0 PID: 0 at __local_bh_enable_ip`，调用链 `osl_spin_unlock [dhdpci] → dhd_os_wake_lock → dhd_sched_dpc → dhdpcie_bus_isr`。删除后 `ap6xxx-aml` 包从 101 源码（`PKG_VERSION="c952e40780e1278a5fe2105acf6d6f1622ea4a9b"`，`bcmdhd.101.10.591.x`）与 4.9.269 同树编译，WB 重建即自动生成匹配的 `dhdpci.ko`；firmware blobs 保留。
- `smp-affinity.sh`：用 `find /proc/irq -mindepth 2 -maxdepth 2 -name "$pattern"` 取父目录 `dirname` 写 `smp_affinity`，删除 `echo "echo ..."` stdout 污染，写失败 `2>/dev/null || true`；修复旧 `smp-affinity.sh` 报 `Input/output error`。
- `boot-trace.sh`：新增 `loop_n`，删除每轮末尾全盘 `sync`，改为每 4 轮（约 12s）同步一次；M1/M2/M3、崩溃/退出事件、超时收尾仍立即同步；缓解与同盘 Kodi DB/日志争 USB SanDisk I/O（失败启动 alive 16.81s→26.90→30.64s 停写）。
- `skin-selfheal.sh`：Kodi 启动前校验 `/storage/.kodi/userdata/addon_data/skin.bluray/settings.xml` 与 `/storage/.kodi.FAILED/...` 是否为合法 XML（python3 ElementTree，无 python3 用 busybox 首尾标签兜底），非法则备份 `.skin-selfheal.bad-<ts>` 后删除让 Kodi 重建；消除 `CAddon[skin.bluray]: failed to load addon settings` / `CSkinInfo: failed to load skin settings`。
- `40-r256-io-tuning.rules`：删除两行 `ATTR{queue/nr_requests}="128"`（sda 报 `Invalid argument`），保留 deadline/read_ahead。

## 4. beta105 其他日志问题

- `dune-control.log` 20:05:31 `GetSettingValue audiooutput.ac3transcode failed: {'code': -32602, 'message': 'Invalid params.'}`：Kodi 21 `SettingsOperations` 对不可见 setting 拒绝 JSON-RPC；`audiooutput.ac3transcode` parent 为 `audiooutput.ac3passthrough`，依赖 `audiooutput.passthrough=true && audiooutput.ac3passthrough=true`。`dune-control/default.py` 新增 `GUISETTINGS_XML`、`_parse_bool_token`、`_guisettings_bool`；`_setting_bool_get` RPC 失败/无值时回退解析 `guisettings.xml` 并正常显示；`_setting_bool_set_detail` 遇 `-32602` 追加提示“AC3 转码仅在开启「音频直通」和「AC3 直通」后生效：请先在 设置→播放→音频 中开启这两项。”并不再刷 RPC WARN。
- `HandleAction - ignoring action 7`（20:20:22）：DialogPlayerProcessInfo/DialogFullScreenInfo 模态关闭动画期间确认键被丢弃的一次性 Kodi 行为，无后续异常，不改。
- `Kodi is not playing any file`（19:48:06）：停播后旧版脚本查询播放器的 legacy 异常，当前插件源码中无未捕获调用，不改。
- 启动期 DNS `Couldn't resolve host name(6)`（CoreELEC 仓库更新）、19:39:46 Emby 首次登录失败：NTP/网络就绪后 19:40:25 已重连 `192.168.1.9:8096` 并完成 288 电影/11 剧集/192 单集同步，属启动瞬态，不改。
- `decoder timeout` / `worker reset` / `OutputPicture timeout`：由持续倍速 seek 风暴触发，随快进快退改步进消除，待真机复测确认。

## 5. 门禁与真机验收

- `dune-selftest v6.6 → v6.7`：`CRASH_SIG` 补 `Call trace:` 与 `WARNING: CPU:`；新增 DHD 版本不匹配零命中检查、20s 节（keymap 四键 SmallSkip 覆盖、VideoOSD 按钮、103 overlay 不存在、R261 截屏日志）。
- `compile_check_all.sh`：纳入 `kodi-132-r261-screenshot-overlay-only.patch`，31 补丁应用与编译列表。
- 真机验收（beta106）：
  1. 播放电影按快进/快退一次：立即 +30s/-30s 后继续 1x 播放，不再持续滚动，不需要按暂停；连续按 3 次累计 90s。
  2. 播放 4K 10bit/DV 影片时截屏：不再出现彩条/噪点（画面为黑底+OSD/字幕），普通 kodi.log 出现 `R261 clean overlay screenshot`。
  3. 冷启动/重启连续 10 次：全部进入桌面；dmesg 无 `disagrees about version of symbol`、无 `WARNING: CPU`/`Call trace:`；selftest 20s 通过。
  4. 设置→音频：开启直通后 AC3 转码正常读写；未开启时提示开启直通，不再刷 `Invalid params` WARN。

## 回滚方式

- 快进/快退：回退 `VideoOSD.xml`/`PlayerControls.xml`/`zz-bluray-playback.xml` 到 beta105 版本即恢复原倍速行为（不推荐，会复现持续倍速锁死）。
- 截屏：移除 `kodi-132-r261-screenshot-overlay-only.patch` 即回到补丁 130 AT_END 路径（真机已证实会继续花屏，不推荐）。
- 启动：恢复自 `kernel-overlays/.../ap6xxx-aml/dhdpci.ko` 会重新引入 4.9.255/4.9.269 符号错配与 `WARNING: CPU`，不推荐；脚本改动逐文件可独立回退。
