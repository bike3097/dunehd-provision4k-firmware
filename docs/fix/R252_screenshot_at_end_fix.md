# R252（beta99）：参考 CoreELEC 22 截图源码，改用帧尾回调抓取视频层，彻底修复截屏花屏

日期：2026-12-26
范围：Kodi 补丁 130（`xbmc/utils/ScreenshotAML.cpp`）、版本/门禁/文档
未改：皮肤 2.0.0~rc174、插件/selftest、R246 的 `ScreenshotSurfaceAML.cpp` overlay 全屏重绘与 RAII 状态恢复逻辑（补丁 124 原文件保留）、R251 补丁 129 与 WiFi 配置。

## 一、为什么 R246 之后截屏仍花屏

R246（补丁 124）修了 GUI overlay 后缓冲脏区、GL 状态残留与视频抓帧格式校验，但用户实测仍花屏。重新核对历史样本：

- `screenshot00001.png`（beta82，21:08:08）与 `screenshot00002.png`（21:09:09）对应 `dune-logs-v5.4-20261223_211902重启前.tar.gz`：当时正在播放 4K UHD 蓝光 HEVC Main10 / Dolby Vision 3840x2160 23.98（`Stream #0:0: hevc (Main 10) yuv420p10le bt2020/smpte2084`，`hdrType: dolbyvision`）。
- `screenshot00003.png`（beta92，19:01:12）对应 `dune-logs-v6.2-20261224_190138.tar.gz`：同为 4K UHD 蓝光 DV Main10，截屏日志 `blended video layer 1920x1080`，且同秒解码器超时/Reset。
- 三张花屏图共同特征：OSD/字幕清晰正确，透明背景处是左侧彩条 + 整屏噪点；说明 GUI overlay 抓取已正确，脏像素来自 `/dev/amvideocap0` 视频层抓帧。

### 根因：`CAP_FLAG_AT_CURRENT` 读取无引用保护的 `cur_dispbuf`

核对本机内核源码（`CoreELEC/linux-amlogic` 分支 `amlogic-4.9-20` 提交 `50c8e815...`）：

- `drivers/amlogic/media/video_sink/video.c:1436-1448`：`ext_get_cur_video_frame()` 直接返回 `cur_dispbuf` 与当前 `vd_if0_canvas0` 寄存器值，`ext_put_video_frame()` 为空实现，**不增加 vframe 引用**。
- `drivers/amlogic/media/video_sink/amvideocap.c:925-1000`：`amvideocap_read()` 在 `*ppos == 0` 时调用 `amvideocap_capture_one_frame_wait()`；当 `want.at_flags == CAP_FLAG_AT_CURRENT(0)` 时立即同步执行 `amvideocap_capture_one_frame(priv, NULL, 0)`，再通过 `ext_get_cur_video_frame()` 取帧做 GE2D 转换。
- 4K 10bit / 双轨 DV 播放时解码器帧池轮转快，叠加强制 I/P 切换、DV BL/EL 图层切换或解码器 Reset（如 19:01:12 样本），`cur_dispbuf` 指向的 vframe 可能已被回收/复用或画布切换尚未稳定；GE2D 仍按请求宽高输出完整字节数，`GET_FRAME_FORMAT/WIDTH/HEIGHT` 返回值也完全合法，所以 R246 的字节数/格式/宽高校验全部通过，把垃圾像素混进截图。
- 另两处 R246 偏离上游稳定实现：强制 `GE2D_FORMAT_S24_BGR`（0x01500200）；把 `pread(..., 0)` 改成 `lseek+read`（`amvideocap_fops` 无 `.llseek`，`lseek` 失败但被忽略，只靠新 fd `f_pos=0` 勉强工作，不利于重试）。

## 二、CoreELEC 22 截图源码参考

参考 `CoreELEC/xbmc` 分支 `aml-5.15.196-22.0`（commit `6382444e4d1464dee48e4d61dafbe86921188a6d`）的 `xbmc/utils/ScreenshotAML.cpp`：

- 用 `CAP_FLAG_AT_END(2)`；`AMVIDEOCAP_IOW_SET_WANTFRAME_WAIT_MAX_MS` 设等待上限；抓帧由内核帧尾回调 `ext_frame_capture_poll(cur_dispbuf)`（`video.c:1479-1503`）触发，此时 `cur_dispbuf` 仍有效且尚未释放，等同于在“当前显示帧仍被 Video Layer 引用”的窗口内取帧和 GE2D 转换。
- `pread(fd, videoBuffer, buffSize, 0)` 每次以 `ppos=0` 触发一次新抓帧；未取满则 `usleep(10000)` 后重试。
- 不强制修改输出格式，沿用驱动默认 `GE2D_FORMAT_S24_RGB`（`0x01000200`，内存字节序 B,G,R；见 `amvideocap.c` 模块初始化 `getgctrl()->want.fmt = GE2D_FORMAT_S24_RGB` 与 `ge2d.h`）。
- 22 的 `ScreenshotSurfaceGLES` / `DRMPRIMECaptureGLES` 是 Kodi 22 新 CaptureService + DRMPRIME 解码链路；本项目 21.3 Amlogic-ng 仍是 `AMLCodec` + `/dev/amvideocap0`，因此只移植与 21.3 硬件路径对应的 `ScreenshotAML.cpp` 抓帧协议，不引入 22 的 CaptureService/DRMPRIME 架构。

## 三、R252 移植实现（补丁 130）

新增 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-130-r252-screenshot-at-end.patch`，位于补丁 124 之后（`compile_check_all.sh` → P_R252，总补丁 28→29）。

### `xbmc/utils/ScreenshotAML.cpp`

1. 本地 ioctl/常量与内核 4.9 `amvideocap.h` / `ge2d.h` 对齐：
   - `AMVIDEOCAP_IOW_SET_WANTFRAME_FORMAT`、`WIDTH`、`HEIGHT`、`WAIT_MAX_MS`（`unsigned long long`，8 字节参数宽度匹配 `u64`）、`AT_FLAGS`、`GET_FRAME_FORMAT/WIDTH/HEIGHT`；
   - `CAP_FLAG_AT_CURRENT=0`、`CAP_FLAG_AT_END=2`；`GE2D_FORMAT_S24_RGB=0x01000200`；
   - `AMVIDEOCAP_MAX_WIDTH=3840`、`MAX_HEIGHT=2160`；新增 `AMVIDEOCAP_MAX_BUFFER_BYTES=8 MiB`（4Pro DTB `amvideocap max_size=<0x8>`，防止 4K GUI 3840×2160 需 24MB 时越界读 CMA 缓冲）。
2. 抓帧流程：
   - `ConfigureCapture(fd, alignedWidth, iHeight, CAP_FLAG_AT_END, true)`：显式设 `GE2D_FORMAT_S24_RGB`、宽 `alignedWidth`（与截屏 stride 严格一致）、高 `iHeight`、等待上限 60ms（覆盖 23.976/24fps 的 41.7ms 帧间隔；22 原文为 40ms）。
   - 最多 4 次 `pread(fd, buf, buffSize, 0)` 尝试（失败间隔 10ms）；成功即 `capturedAtEnd=true`；返回 `ENODATA` 判定视频层未启用直接放弃；`EAGAIN/EINTR` 继续重试；其他错误退出重试。
   - 若 AT_END 未取到帧且不是 `ENODATA`（典型为暂停/静态画面无新帧尾回调），回退一次 `CAP_FLAG_AT_CURRENT` + `pread`，保证暂停截屏也能带视频背景；有界重试避免 22 原版 100 次循环把 21.3 GUI 主线程卡住 5 秒。
   - `GET_FRAME_FORMAT/WIDTH/HEIGHT` 仍在 `close` 前读取；必须满足字节数读满、`outFormat == GE2D_FORMAT_S24_RGB`、`outWidth == alignedWidth`、`outHeight == iHeight`，否则一个字节都不写入 overlay（保留干净 GUI 黑底 + 正确字幕）。
   - 保留 R246 的 `std::nothrow` 分配、`bBlendToBuffer=false` 直写、预乘 alpha 混合公式与 `std::clamp`；保留 `CScreenshotSurfaceAML::Capture()` 的 `BeginRenderExclusion`/GfxContext 锁、mode 0 全屏重绘、GL/AdvancedSettings RAII 恢复。
   - 日志：成功 `blended verified video layer {w}x{h} (at_end={0|1})`；失败 `captured X of Y bytes (errno ...)` / `frame verify failed (...)` / 超限 `exceeds amvideocap limits`，便于 4K 10bit/DV 真机一次性确认路径。

### 与 CoreELEC 22 原文的差异（有意为之）

| 项 | CoreELEC 22 | R252 21.3 移植 | 原因 |
|---|---|---|---|
| 等待上限 | 40 ms | 60 ms | 24fps 帧间隔 41.7ms，40ms 容易每次 timeout 再重试 |
| 重试次数 | 100 次循环 | 4 次 AT_END + 1 次 AT_CURRENT 回退 | 21.3 截屏在 GUI 主线程同步执行；暂停时 AT_END 永远无新帧，100 次会卡约 5s |
| 输出格式 | 依赖默认 `S24_RGB` | 显式 `SET_WANTFRAME_FORMAT(GE2D_FORMAT_S24_RGB)` 并校验 | 抵消 R246 强设 `S24_BGR` 的偏差，保证格式确定、可验证 |
| 宽高 | 请求 `iWidth` | 请求 `alignedWidth` | 4.9 驱动 `out.width_aligned = out.width`，按 32 对齐才能与 stride 一致 |
| 缓冲保护 | 无 | ≤8 MiB 上限，超限回退干净 overlay | 4Pro DTB `max_size=8MiB`，4K GUI 3840×2160 RGB24=24.8MB 会越界 |

## 四、改动文件

- 新增 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-130-r252-screenshot-at-end.patch`
- 改 `tools/emby-r146/compile_check_all.sh`（29 补丁 / P_R252）
- 改 `scripts/smoke-test-dune`（29 补丁 / beta99 / R252 断言）、`tools/kodi-r243/test_volume_curve.py`
- 改 `projects/Amlogic-ce/devices/Amlogic-ng/options`（`1.0.1R1beta99`）、新增 `release-notes-1.0.1R1beta99`、`README.md`
- 新增本文件、`docs/wb-followup-R252.md`、`docs/fix/R252_checks_push_log.md`

## 五、验证与回滚

本地验证：
- 在权威 Kodi 21.3 基线 `e0614d7a6713369bbcfe42152223f1cdaec3dbf1` 上按 compile_check_all 顺序零 fuzz 应用全部 29 个补丁，0 `.rej/.orig`，`ScreenshotAML.cpp` 与工作副本逐字节一致；补丁 130 仅改 `xbmc/utils/ScreenshotAML.cpp`。
- `ScreenshotAML.cpp` 用桩 `utils/log.h` 执行 `g++ -std=c++17 -Wall -Wextra -Werror -fsyntax-only` 通过（本机无 spdlog/fmt 依赖，完整交叉编译由 WB 执行）。
- 两轮 lint/smoke 结果见 `docs/fix/R252_checks_push_log.md`。

回滚：删除补丁 130，`compile_check_all.sh` 去掉 P_R252 并恢复 28 补丁口径，smoke/test_volume_curve 恢复；版本退回 beta98。R246 补丁 124、R230 补丁 114/120 不受影响。

未验证边界：真实 aarch64 交叉编译、镜像与真机 4K DV/HDR10 播放/暂停截屏效果待 WB/真机验收，见 `docs/wb-followup-R252.md`。
