# R230：beta82 真机回传截屏花屏、关机无法关机与自检误报修复（beta85）

## 一、输入与证据链

- 设备：Dune HD Pro Vision 4K，固件 `1.0.1R1beta82`，Kodi `21.3 Git:e0614d7a6713369bbcfe42152223f1cdaec3dbf1`（32 位 ARM，kernel 4.9.269，Python 3.11.9），`skin.bluray 2.0.0~rc167`，`dune-selftest v5.4`。
- 回传附件：重启前/后两轮日志包（`dune-logs-v5.4-20261223_211902`、`212427`）、独立 `kodi-debug.log`（15729 行）、第三轮 `kodi.log`、三张截屏 `screenshot00000/1/2.png`、两次关机 crashlog（`kodi_crashlog_20261223213837.log`、`213925.log`，`kodi_crash.log` 为后者副本）。
- 独立 `kodi-debug.log` 与重启前日志包内 `kodi.log` 前 15729 行逐行一致（两份日志均从 `2024-02-28 01:26:16` NTP 对时前启动，PID 4210）；独立 debug 副本截断于 21:15:31 的播放请求，日志包内 `kodi.log` 续至 21:19:10 及后续关机记录，属同一会话的完整/截断副本，不是两次独立启动。
- 重启前日志包自检 v5.4 汇总 `PASS=143 WARN=1 FAIL=1`；重启后 `PASS=141 WARN=1 FAIL=1`。两次唯一 FAIL 都是 `验收4 播放稳定性` 命中 2 行 `CAMLCodec::OpenDecoder decoder timeout: 5s`（`kodi.log:2314`、`12236`）；唯一的 WARN 为旧版跨行 `addon.xml` 导致 `验收1 FilteredMovies 版本 未知`（v5.5 已修）。

## 二、截屏花屏

### 现象

- `screenshot00000.png`：主界面正常（不透明全屏窗口完整重绘）。
- `screenshot00001.png`（21:08:08，播放中）与 `screenshot00002.png`（21:09:09，暂停后）：左侧红绿蓝竖条、下半屏灰白噪点块、字幕在横向/纵向被重排重复，视频画面丢失。

### 根因

1. `CScreenshotSurfaceAML::Capture()` 在 `gui->GetWindowManager().Render()` 后直接 `glReadPixels`，没有先清空整屏；且 `EndRenderExclusion()` 在读取前就释放。
2. 播放时视频走 Amlogic 独立硬件平面，GL 层只画透明背景上的字幕/OSD。Kodi 的局部分块脏区重绘只为字幕/OSD 区域清屏和重绘；后缓冲未覆盖区域保留旧 AFBC/未初始化 GPU 数据。`VideoFullScreen::ClearBackground()` 仅在当前裁剪/重绘区域生效，且 `CScreenshotSurfaceAML` 没有任何 `glClear`/`glFinish`。
3. `CScreenshotAML::CaptureVideoFrame()` 打开 `/dev/amvideocap0`、ioctl 或 `pread` 失败时静默跳过，保留已经包含花屏 overlay 的缓冲；`CScreenShot::TakeScreenshot()` 随后把 alpha 全部强制为 `0xFF`，把透明黑底上的噪点固化成不透明截图。主界面全屏不透明重绘因此正常。

### 修复（补丁 114：`kodi-114-r230-screenshot-aml-backbuffer.patch`）

- `xbmc/platform/linux/ScreenshotSurfaceAML.cpp`：
  - 保存 `GL_SCISSOR_TEST`、`GL_COLOR_WRITEMASK`、`GL_COLOR_CLEAR_VALUE` 状态；
  - 关闭剪裁并打开全通道写掩码，`glClearColor(0,0,0,0)` + `glClear(GL_COLOR_BUFFER_BIT)` 整屏清为透明黑；
  - 调 `MarkDirty()` 强制全屏脏区重绘，`Render()` 后 `glFinish()`；
  - 按 `GL_VIEWPORT` 的宽高 `viewport[2]/[3]` 读取（修正原代码用 `viewport[2]-viewport[0]` 且读取 `viewport[2]` 数量的问题），读取前清理旧 GL 错误，读取后检查 `glReadPixels` 错误并在失败时记 ERROR 返回 false；
  - `EndRenderExclusion()` 移到 `glReadPixels` 之后，并恢复 GL 状态；
  - success 时记 `Capture - captured WxH` 的 DEBUG 日志。
- `xbmc/utils/ScreenshotAML.cpp`：
  - 校验 buffer/宽高；
  - open/ioctl/pread 失败、短读、videoBuffer 分配失败均记 LOGDEBUG 诊断日志，并保留干净的透明 overlay（最终为黑底+字幕，不再有噪声）；
  - `pread` 改为 `ssize_t`，按 `!= buffSize` 判断短读；修正 `bBlendToBuffer=false` 时 `memset(0xff, buffSize)` 的潜在越界（改为 `iWidth*iHeight*4`）；混算 float 转 uchar 显式 `static_cast`。

## 三、关机无法关机

### 现象与时间线

- 两次通过关机菜单关机（21:38:05 / 21:38:58 附近）均卡住；日志显示服务停止、脚本 `R217_SHUTDOWN ... done` 正常，`Application stopped`（21:38:06.634 / 21:39:00.192）之后没有 `unload skin`/`Exiting the application`，随后 systemd 于 21:38:45 / 21:39:30 重新拉起 Kodi。
- 两次 crashlog 的 core 时间戳分别为 21:38:06 / 21:39:00，与 `Application stopped` 同秒；主线程 LWP 4238/7144 栈为 `#0 _PyEval_EvalFrameDefault` ← `#1 /usr/lib/python3.11/lib-dynload/_ctypes.so`，栈损坏，SIGSEGV。

### 根因

1. 项目 `projects/Amlogic-ce/packages/mediacenter/kodi` 覆盖了基础包，但 `patches/` 只追加自研补丁，未继承 `packages/mediacenter/kodi/patches/kodi-100.10-handle-SIGTERM.patch`；实际源码 `TMSG_POWERDOWN` 仍为先 `Stop(EXITCODE_POWERDOWN)` 再 `Powerdown()`。
2. `CLogindUPowerSyscall::Powerdown()` 在同步调用 logind `PowerOff` 前调用 `InhibitDelayLockShutdown()` 申请并自己持有 shutdown delay inhibitor；于是关机流程被自身延迟锁阻挡/阻塞，无法正常完成清理与断电。
3. 退出阶段 `XBPython::~XBPython()` 执行 `PyThreadState_Swap(...)` + `PyDict_Clear(PyImport_GetModuleDict())` + `Py_Finalize()`。插件（ctypes/libdbus/设备绑定等）遗留回调在解释器销毁期间重入 `_PyEval_EvalFrameDefault`，形成 `_ctypes.so` 段错误，导致 kodi.sh 写 crashlog、服务被 `Restart=always` 拉起，表现为“关机无法关机”。

### 修复

- 补丁 115：`kodi-115-r230-powerdown-shutdown.patch`
  - `xbmc/application/Application.cpp/.h`：
    - 新增 `SetExitCode(int)` 与 `m_ExitCodeSet`，保存首个退出码（供 CEC/OnQuit 使用）；
    - `TMSG_POWERDOWN`：先 `SetExitCode(EXITCODE_POWERDOWN)`，再 `Powerdown()`；失败时记 `LOGERROR` 并回退 `Stop(EXITCODE_POWERDOWN)`；
    - `TMSG_RESTART/TMSG_RESET`：同上，先 `SetExitCode(EXITCODE_REBOOT)` 再 `Reboot()`，失败记 ERROR 并回退 `Stop(EXITCODE_REBOOT)`；
    - `TMSG_RESTARTAPP`：`SetExitCode(EXITCODE_RESTARTAPP)` 后 `Stop(EXITCODE_RESTARTAPP)`；
    - **保留** `TMSG_QUIT` 的 `Stop(EXITCODE_QUIT)`（不照搬 CoreELEC 补丁仅 SetExitCode 的做法，避免普通退出不退出）；
    - `Stop()` 内仅在 `!m_ExitCodeSet` 时写入入参退出码，`OnQuit` 公告使用 `m_ExitCode`。
  - `xbmc/platform/linux/powermanagement/LogindUPowerSyscall.cpp/.h`：
    - `Powerdown()` 移除 `InhibitDelayLockShutdown()`，不再自持 shutdown 延迟锁；
    - 删除因此不再使用的 `InhibitDelayLockShutdown()`、`ReleaseDelayLockShutdown()` 与 `m_delayLockShutdownFd` 死代码/成员，析构只释放 sleep 延迟锁。
- 补丁 116：`kodi-116-r230-xbpythonshutdown.patch`
  - `xbmc/interfaces/python/XBPython.cpp`：析构时不调用 `PyDict_Clear/Py_Finalize`，仅记 INFO `XBPython: skipping interpreter finalization during shutdown`；各插件子解释器已由 `CPythonInvoker` 在 `CApplication::Stop()` 中结束，主解释器交由进程退出回收，避免 ctypes 回调重入崩溃。

### 为何不照搬 CoreELEC `kodi-100.10`

- 该补丁把 `TMSG_QUIT` 也改成仅 `SetExitCode()` 不调用 `Stop()`，在本项目保留普通 Quit 语义会出问题，因此只采用其“先保存 exitcode 再 Powerdown/Reboot”的顺序思想，保留 `TMSG_QUIT -> Stop()`。
- 该补丁未处理 `XBPython` 退出时 ctypes 回调崩溃；本次独立补丁 116 处理。

## 四、自检 v5.7 与日志对照

- `dune-selftest.sh` 版本 `5.6 -> 5.7`，`dune-features` `1.0.4 -> 1.0.5`：
  - 验收4 统计正则从 `'CAMLCodec::GetPicture.*timeout|decoder timeout'` 改为 `'CAMLCodec::GetPicture.*decoder timeout|decoder timeout - elf:'`；排除正常配置行 `CAMLCodec::OpenDecoder decoder timeout: 5s`（起播 DEBUG 配置），真实错误行来自 `AMLCodec.cpp` `decoder timeout - elf:[{:d}ms]`；
  - `scripts/smoke-test-dune` 的正/负 mock 增加 `OpenDecoder decoder timeout: 5s` 正例与真实 `decoder timeout - elf:[...]` 负例，并断言 v5.7/1.0.5。
- 日志核对结论：
  - 重启前 464 次 `[script.dune-control/memory] rpc Player.GetItem failed: Invalid params.`、`installaddon called with invalid number of parameters`、FastVFS HTTP 字幕父目录 404 均来自 beta82 未含的 R228 修复，beta85 一并包含；
  - 重启后新会话 `after/kodi.log` 错误/警告计数为 0；`JSONRPC Server: Failed to bind IPv4 serversocket` 后紧接 `Successfully initialized`，为 IPv6 双栈占端口产生的 debug 噪声，不阻塞功能，本轮未改；
  - `kodi.log` 中 AI PQ `aipq_en=127` 等状态行留待后续专项核对，本轮未定性为故障。

## 五、验证与待真机项目

- 补丁应用：在干净 Kodi `e0614` 基线（`/home/user/audit-kodi/kodi-dune`）上按顺序零 `--fuzz=0` 应用 101.50→116 + dovi 共 17 个补丁，全部成功、无 `.rej/.orig`，应用后目标文件与本次修改树逐字节一致。
- 本地门禁：其结果见下方“门禁结果”；所有 C++ 修改仍需 WB 构建机在真实工具链下重编与真机复测后才能宣称生效。
- 必须在 beta85 真机复测：
  1. 播放中截屏、暂停截屏、主界面截屏各一张，均无彩条/噪点/重复字幕；
  2. 设置菜单关机和重启各一次，系统正常断电/重启，无新的 `kodi_crashlog`、无 `_ctypes.so -> _PyEval_EvalFrameDefault`；
  3. `systemctl stop kodi` 或普通退出可正常结束；
  4. `dune-selftest v5.7` FAIL=0，且存在 `OpenDecoder decoder timeout: 5s` 时验收4 不误报。

## 门禁结果

- `scripts/smoke-test-dune`：`PASS=336 FAIL=0 SKIP=113`（含 R230 补丁/17 补丁 compile_check/v5.7 正负 mock；SKIP 为开发机无构建产物镜像级判据）。
- `scripts/lint.sh -v`：`FAIL=0 SKIP=1`（Python py_compile/pyflakes/flake8/pylint/black/mypy、Shell bash/dash/shellcheck、C cppcheck/clang-tidy/ASan+UBSan 全通过；SKIP 为缺 aarch64 交叉 ASan 工具链）。
- `scripts/verify-kdk --strict`：`errors=0 warnings=0 muted=0` PASS。
- `scripts/audit-extra-scope.sh`：脚本汇总 `FAIL=2 SKIP=3`，两项 FAIL 系本机环境缺 `python3 -m ruff` 模块与 `dtc` 不在 PATH（脚本日志分别为 `No module named ruff`、空日志，非源码错误）；同环境改用 `/home/user/.local/bin/ruff check --select F,E9 <lint-scope py>` 输出 `All checks passed!`，用 `/home/user/.build/dtc` 反编译并通过 `scripts/check-r219-dtb.py`（`R219 六处 DTB 属性反编译核验 OK`），等价项通过；SKIP 为缺 filteredmovies 上游源码包/ant/aarch64。
- `scripts/ci-local.sh`：`FAIL=0 SKIP=7`（lint/aipq-bench/skin-audit/smoke PASS；SKIP 为缺少构建产物与交叉工具链的 compile-check/ASan/harness/Emby/ant 项）。
- 补丁应用：在干净基线 `/home/user/audit-kodi/kodi-dune` 复制到 `/tmp/kodi-verify`，按 101.50→116→dovi 顺序应用 17 个补丁，默认 fuzz 全部 `OK`，结果与 `/tmp/kodi-fresh` 修改树逐字节一致；真实交叉编译仍由 WB 构建机执行 `compile_check_all.sh`。
