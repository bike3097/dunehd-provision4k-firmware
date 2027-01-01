# R282：beta122 蓝光 ISO 播放后 Kodi 退出仍超时 SIGKILL（`CJobManager::CancelJobs` 等待 AVChange 定时休眠 JobWorker）

## 一、真机现场与结论

- 设备：Dune HD Pro Vision 4K，`1.0.1R1beta122`（内核 4.9.269，Kodi 21.3 / `e0614d7a`）。
- 前置：beta122 已并入 R281（`kodi-waitonnetwork.service` 退出码 110），并且包含 R277（`BdCloseWorker::Instance()` 堆分配不析构）。R281 已真机验证通过：`systemctl --failed` 0 项，`dune-selftest.sh --no-bundle` 输出 `PASS=200 WARN=0 FAIL=0`；R279 虚拟环绕真机验证加载正常（播放 MKV 时 `/proc/<pid>/maps` 有 `vsurround`，PCM `S16_LE 2ch 48000 RUNNING`），空闲状态 Kodi 重启约 6 秒且 `Deactivated successfully`。
- 现象（R277 复测仍失败）：通过 JSON-RPC 播放 `emby://play/15044.iso`（《双子杀手》2160p TrueHD Atmos UHD ISO）约 8–9 秒后执行 `systemctl restart kodi.service`，仍出现：

```text
Stopping kodi.service...
kodi.service: State 'stop-sigterm' timed out. Killing.
kodi.service: Killing process ... (kodi.sh) with signal SIGKILL.
kodi.service: Killing process ... (kodi.bin) with signal SIGKILL.
kodi.service: Failed with result 'timeout'.
```

  beta122 上共复现 4 次（直接 `systemctl restart` 两次、`vsurround-ctl.sh on --restart` 一次、两次 gdb 窗口采集），每次均等满 `TimeoutStopSec=15` 后被 SIGKILL；空闲状态重启 Kodi 正常（约 6 秒），说明 R277 修补的 `BdCloseWorker` 静态析构死锁不是本次剩余卡点。

## 二、gdb 线程栈与反汇编证据

在 beta122 停止窗口（`kodi.log` 出现 `Quitting due to POSIX signal` 后约 +2s 与 +7s）两次 attach `gdb -p $(pidof kodi.bin | awk '{print $1}') -batch -ex 'info threads' -ex 'thread apply all bt'`，两次栈一致，关键线程：

```text
Thread 1 (main):
  sched_yield()
  CJobManager::CancelJobs()+388 (0x00b0182c)
  CApplication::Stop(int)

Thread 19 (JobWorker):
  __clock_nanosleep_time64 -> nanosleep -> 0x0087dde0
  CJobWorker::Process()+44 (0x00b02724)
```

- `CJobWorker::Process()+44` 是 `job->DoWork()` 返回点，说明 `JobWorker` 正在执行某个 `CJob` 的 `DoWork()`，不是在等待任务队列（`GetNextJob`）。
- 对 `0x87ddac` 起函数反汇编（在真机 `/usr/lib/kodi/kodi.bin` 上执行）显示：读取 `[r0,#32]` 作为秒数 -> `nanosleep` -> `CServiceBroker::GetDataCacheCore()` -> `IsAVChangeGeneration(gen)` / `SetAVChange(false)` / 打印日志；日志字符串引用 `0x1939770 = "VideoPlayer::SetAVChange false [{}] after [{}] seconds"`，并含 `"VideoPlayer::SetAVChange true [{}]"` 等字符串。
- 对照固件实际使用的 Kodi 源码 fork（`package.mk` 的 `PKG_VERSION=e0614d7a6713369bbcfe42152223f1cdaec3dbf1`，`avdvplus/xbmc`）`xbmc/cores/VideoPlayer/VideoPlayer.cpp` 第 688 行起 `CVideoPlayer::SetAVChange(std::string from) const`：

```cpp
CServiceBroker::GetJobManager()->Submit([from = std::move(from), timeout, generation]() {
  std::this_thread::sleep_for(std::chrono::seconds(timeout));
  if (!CServiceBroker::GetDataCacheCore().IsAVChangeGeneration(generation))
    return;
  CServiceBroker::GetDataCacheCore().SetAVChange(false);
  CLog::Log(LOGDEBUG, "VideoPlayer::SetAVChange false [{}] after [{}] seconds", from, timeout);
  std::this_thread::sleep_for(2s);
  ...
});
```

  `timeout` 默认来自 `AdvancedSettings.cpp` 的 `m_guiAVChangeFlagTimeout = 15`（秒）；`CJobManager::CancelJobs()` 在 `CApplication::Stop()` 中先把 `m_running=false`，再 `while (m_workers.size()) { lock.unlock(); m_jobEvent.Set(); std::this_thread::yield(); lock.lock(); }` 等待**所有** worker 结束；而 `CLambdaJob` 没有取消回调，`sleep_for(15s)` 期间不会检查任何取消状态。
- 因此播放任意文件后（`OpenAudioStream`/`OpenVideoStream` 会调用 `SetAVChange`），在 15 秒超时窗口内停止 Kodi，`CancelJobs()` 就会等这个 sleeping worker；systemd `TimeoutStopSec=15` 到点先 SIGKILL，形成必现的黑屏约 17 秒。R277 解决了旧死锁后暴露出的正是这一处剩余卡点。

## 三、修复（R282）

新增第 35 个 Kodi 补丁：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-136-r282-avchange-job-exit-hang.patch`，改 3 个文件：

1. `xbmc/utils/JobManager.h`
   - 新增 `<atomic>` 与 `std::atomic<bool> m_cancelRequested{false};`；
   - 新增公共接口 `bool IsCancelling() const { return m_cancelRequested.load(std::memory_order_acquire); }`，供长任务轮询 JobManager 是否正在关停。
2. `xbmc/utils/JobManager.cpp`
   - 构造函数 `m_cancelRequested = false;`；
   - `Restart()` 重置 `m_cancelRequested = false;`；
   - `CancelJobs()` 入口置 `m_cancelRequested = true;`（随后保留原有清理队列/等待 worker 逻辑）。
3. `xbmc/cores/VideoPlayer/VideoPlayer.cpp`
   - `SetAVChange` 提交的 lambda 不再直接 `sleep_for(timeout)` / `sleep_for(2s)`；
   - 改为 100ms 分片等待，每片检查 `CServiceBroker::GetJobManager()->IsCancelling()` 或 `!CServiceBroker::GetDataCacheCore().IsAVChangeGeneration(generation)`，任一成立立即返回，不再执行后续 `SetAVChange(false)` / `SetAVChangeExtended(false)`；
   - 超时后的日志与两次状态切换顺序保持原语义不变；正常播放时 `IsCancelling()` 为 false，行为不变；新一次 AV 变更会提升 generation 让旧任务提前退出，也减少 stale 任务占用 worker。

不修改：`TimeoutStopSec=15`（保留兜底）、R277 `BdCloseWorker` 补丁、`dune-control`/`vsurround-ctl.sh`、内核与 DTB、ALSA/vsurround 插件。

## 四、测试与门禁

- 在干净 fork 基线 `e0614d7a` 上按序零 fuzz 应用前 34 个补丁后，再应用 `kodi-136-r282-avchange-job-exit-hang.patch`：`patch -p1 --fuzz=0 --dry-run` 三个文件全部通过，无 `.rej/.orig`。
- `tools/emby-r146/compile_check_all.sh`：补丁总数 34→35，新增 `P_R282` 变量、存在性检查、零 fuzz 应用与 `--patch "$P_R282"` 编译检查；当前序列 `... 134 → 135 → 136 → dovi-cmv40`。
- `scripts/smoke-test-dune`：所有补丁计数断言 34→35，新增 R282 门禁（补丁顺序/关键 token/编译脚本登记/两份文档），既有 R277 历史交接断言保留原文。
- `tools/kodi-r243/test_volume_curve.py`：计数文案 34→35。
- 本机 `smoke-test-dune` 与 `lint.sh` 复测结果记录在 `docs/wb-followup-R282.md`；真实交叉编译与真机验收待 WB 重编 `kodi.bin`。

## 五、beta123 真机验收清单

1. 播放《双子杀手》2160p TrueHD UHD ISO（`emby://play/15044.iso`）约 8–10 秒后执行 `systemctl restart kodi.service` 或通过虚拟环绕菜单触发重启。
2. `journalctl -u kodi.service` 必须看到 `Stopping kodi.service...` → `Deactivated successfully` → `Started kodi.service`，全程约 4–8 秒；不得出现 `State 'stop-sigterm' timed out. Killing.`、`SIGKILL`、`Failed with result 'timeout'`。
3. `kodi.old.log` 中 `Exiting the application...` 后迅速退出，不再滞留到 15 秒；无 `kodi_crash.log`；重启后 `systemctl --failed` 为 0。
4. 对照回归：空闲、播放普通 MKV（如 `emby://play/14605`）、播放 UHD ISO 三种状态各重启一次均干净退出；开启虚拟环绕（`vsurround-ctl.sh on --restart`）状态下重复 UHD ISO 场景同样通过。
5. 重启后回桌面正常，虚拟环绕状态与菜单一致，播放蓝光/TrueHD 音频链路正常，`dune-selftest.sh --no-bundle` FAIL=0。

## 六、beta122 其余脚本日志复核（无新增阻塞项）

- `/storage/dovi5-apply.log`（100 行）：均为 `config ENABLE=yes FEL=yes DV_OUTPUT=auto` → `policy(FOLLOW_SOURCE)=1` → `dv_enable=N`（桌面安全）→ `hdr10_policy 33` 正常流程，无错误；`/storage/dovi5.log` 显示 `STATUS=patched` 且 `/storage/.dovi5/dovi5.ko` 为已准备缓存并成功加载，无异常。
- `/storage/init-previous.log`：beta121 → beta122 升级流程 `KERNEL.md5 OK / SYSTEM.md5 OK / size OK`，Kernel/System/Boot Files/DTB/boot logos 全部完成，无失败。
- `/storage/kodi-fs-maintain.log`：仅 build 变更触发的在线轻量维护、extent 统计与 `fstrim: discard not supported`（eMMC 不支持 discard，脚本已正常降级），无错误。
- `/storage/.kodi/temp/log/dune-control.log`（旧记录至 2026-12-31 22:20）：虚拟环绕开关/重启调度均 `rc=0`，无 `script didn't stop in 5 seconds` 或异常退出。
- `/storage/.kodi/temp/kodi.old.log`：除 R282 退出超时相关外，仅 11:02:23 一条 `Exists - Error checking for emby://play/15044.iso`，为 Emby 虚拟路径探测的已知非阻塞日志，不影响播放（FastVFS 同一会话 `errors=0`）；当前 `kodi.log` 无 error/warning。`dbus_bluez.py` 的 `NotImplementedError` 只出现在 upgrade 前旧进程日志，属于 CoreELEC-settings 上游 `Release` 固有实现，不阻塞升级/关机，本轮不改。
- `journalctl -b` 除 103 `dhdpci.ko` 已知基线告警、systemd 对 4.9 内核的基线提示、systemd-tmpfiles `/root` 只读提示、NFS sysctl、`eth0` 驱动 busy、dbus 降权与 `udevadm sdio` 已知噪声外无新增 error/fail。
