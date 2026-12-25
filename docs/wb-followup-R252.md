# R252 / beta99 WB 构建与真机截屏验收交接单

日期：2026-12-26
基线：`beta98`（源码已推 R251，未构建）→ 本轮 `1.0.1R1beta99`（合并 R251+R252 一起构建）
仓库：`/home/user/Doubao/chats/38459604496519170/beta23-src`，分支 `coreelec-21-cpm`

## 一、本轮改动（源码已提交，待构建）

1. **Kodi 补丁 130** `kodi-130-r252-screenshot-at-end.patch`：参考 CoreELEC 22 `aml-5.15.196-22.0` `xbmc/utils/ScreenshotAML.cpp`，把 `/dev/amvideocap0` 抓视频层从 `CAP_FLAG_AT_CURRENT` 改为 `CAP_FLAG_AT_END` 帧尾回调（`WAIT_MAX_MS=60`、最多 4 次 + 10ms 间隔），暂停/静态画面回退一次 `AT_CURRENT`；显式 `GE2D_FORMAT_S24_RGB`（撤回 R246 的 BGR 强设）、`pread(...,0)` 重试、`GET_FRAME_*` 校验、8MiB 缓冲上限；保留 R246 overlay 全屏重绘/RAII 恢复/预乘混合。
2. **30 个补丁口径修正**：本轮总补丁 28→29（含 R251 的 129），`compile_check_all.sh` 加入 P_R252 并更新 29 补丁文案；`smoke-test-dune`、`tools/kodi-r243/test_volume_curve.py` 同步。
3. 版本 `1.0.1R1beta99`、`release-notes-1.0.1R1beta99`、README、R252 报告同步；皮肤/插件/selftest 未动。

## 二、WB 构建机必须执行

1. `git fetch && git reset --hard origin/coreelec-21-cpm`，确认 HEAD 为 R252 提交、工作树干净；确认 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/` 共 29 个 `.patch`。
2. 干净解包构建 beta99（本版同时包含 R251 FEL ISO EOF 补丁 129、WiFi DPC 线程化/CPU1 隔离/L1SS 关闭与 R252 截屏补丁 130）：
   - `bash tools/emby-r146/compile_check_all.sh`：必须真实通过，输出“二十九个内置补丁”“二十九补丁全量编译检查”，29 个补丁零 fuzz、0 `.rej/.orig`，46+/46 编译项包含 `ScreenshotAML.cpp`（同文件条目模板，不得 SKIP）；
   - 全量镜像 tar + img.gz、SHA256、站点同步与回执 `docs/fix/BETA99_WB_BUILD_RECEIPT.md`；
   - FastVFS harness、lint、smoke、kdk、skin clean/audit/button 全部复跑。
3. 若固件包缓存未刷新，强制重打 `kodi` 包；无需改内核/DTB（amvideocap 驱动与 `max_size=<0x8>` 已存在）。

## 三、镜像静态验收

- Kodi 源码树（或镜像内二进制 strings/调试日志）确认 `ScreenshotAML.cpp` 含 `CAP_FLAG_AT_END`、`AMVIDEOCAP_WAIT_MAX_MS`、`GE2D_FORMAT_S24_RGB`、`at_end=` 日志串；
- 确认镜像不含 `GE2D_FORMAT_S24_BGR` 抓帧代码路径（旧 R246 强设已撤回）；
- 确认 `options` 为 `1.0.1R1beta99`，补丁目录 29 个文件，`compile_check_all.sh` P_R252 在 P_R251 之后。

## 四、真机截屏验收（刷 beta99 后）

打开 Kodi debug 日志（用户当前已开启），逐项截屏并记录：

1. **4K UHD 蓝光 HEVC Main10 / Dolby Vision 播放中截屏**（重点回归，至少 3 张，覆盖不同时间点）：
   - 画面应为真实视频帧 + 字幕/OSD，无左侧彩条、无整屏彩色/灰白噪点、无字幕重排；
   - `kodi.log` 应有 `CScreenshotAML::CaptureVideoFrame - blended verified video layer 1920x1080 (at_end=1)`；
   - **不得**出现 `frame verify failed`、`captured 0 of ...`、`exceeds amvideocap limits` 等失败日志（若偶发一次 `at_end=1` 失败后 `at_end=0` 成功，需记录并回传该播放时间点）。
2. **同一 4K DV 片暂停后截屏**（有字幕/无字幕各 1 张）：画面与暂停帧一致，无花屏；日志成功行可为 `at_end=0`（暂停回退），耗时不应超过约 0.5 秒。
3. **4K DV 带 OSD + 字幕截屏**（按 OK 唤出进度条/字幕可见时截 1 张）：OSD 面板、字幕位置正确，无残影/黑块。
4. **1080p HDR10 / SDR MKV、普通 8bit 视频播放中与暂停截屏各 1 张**：颜色顺序正常（B,G,R 与默认 `S24_RGB` 对应）、无花屏；确认撤回 BGR 强设后红蓝通道不再互换。
5. **主界面截屏 1 张**：与 beta97 行为一致，无 GUI 脏区/黑块。
6. **连续快速截屏 5 张**（播放中连按）：均正常、不卡死、不崩溃；每次截屏延迟不超过约 0.5 秒（AT_END 正常 1 帧内 ≈42ms）。
7. **4K GUI 分辨率（若用户设置 3840×2160 GUI）**：日志出现 `exceeds amvideocap limits, keeping overlay` 时截图应为干净黑底 + 正确 OSD/字幕（禁止花屏/内核越界）；同时回传日志，后续可另立缩放方案。
8. 真机运行 `dune-selftest` 无新增 FAIL；导出 `dune-logs` 并附带上述截图原图。

判据：所有截图均不得出现彩条/整屏噪点/字幕错位；4K DV 播放中至少出现 `at_end=1` 成功日志；如仍花屏，请回传新截图、`kodi.log` 中对应 `CScreenshotAML` 行与 `dmesg`，需按新证据排查 GE2D 10bit 转换或内核 amvideocap 补丁。

## 五、回滚与风险

- 补丁 130 只改 `ScreenshotAML.cpp` 抓帧协议；若真机 AT_END 在暂停/特定片源下等不到帧，已回退 `AT_CURRENT`，最坏耗时约 4×60ms+4×10ms ≈ 280ms 后回退，不会长时间卡界面。
- 若 `AT_END` 回调抓到的帧仍花屏（极小概率为 GE2D 10bit 转换缺陷），日志会显示 `at_end=1` 成功但像素异常，需要追加内核 `amvideocap` 或改走 `video_capture`/DRMPRIME 路径，按真机新日志另开轮次；回滚只需删除补丁 130 并恢复 28 补丁版本。
- R251 的 WiFi 变更（dpci kthread / L1SS 关闭 / CPU1 隔离）与 FEL EOF 补丁 129 一起进入 beta99，真机按 `docs/wb-followup-R251.md` 复测。
