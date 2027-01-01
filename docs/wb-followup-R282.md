# WB 增量构建交接（R282 → 下一版 beta123）

## 背景

beta122 真机动态复测确认 R281、R279 已通过，但 R277 复测仍失败：播放《双子杀手》2160p TrueHD UHD ISO（`emby://play/15044.iso`）约 8–9 秒后执行 `systemctl restart kodi.service`，systemd 仍等满 15 秒 `State 'stop-sigterm' timed out. Killing.` 后 SIGKILL，`Failed with result 'timeout'`。gdb 线程栈显示主线程停在 `CJobManager::CancelJobs()`，JobWorker 停在 `CVideoPlayer::SetAVChange()` 提交的 `CLambdaJob` 里的 `nanosleep`（`sleep_for(timeout)`，默认 15 秒）；`CancelJobs()` 等待全部 worker 退出，而该 lambda 不可取消。详见 `docs/fix/R282_avchange_job_exit_hang.md`。

## 需要进入下一版（beta123）的改动

1. 新增 Kodi 补丁 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-136-r282-avchange-job-exit-hang.patch`（第 35 个内置补丁）
   - `xbmc/utils/JobManager.h`：新增 `m_cancelRequested` 原子标志与 `bool IsCancelling() const`；
   - `xbmc/utils/JobManager.cpp`：构造/`Restart()` 清零，`CancelJobs()` 入口置 true；
   - `xbmc/cores/VideoPlayer/VideoPlayer.cpp`：`SetAVChange` 定时任务由单次 `sleep_for(timeout)` / `sleep_for(2s)` 改为 100ms 分片等待，发现 `IsCancelling()` 或 AVChange generation 变化立即返回。
   - 这是 C++ 源码改动，**必须重新编译 kodi.bin**（不能只做脚本层增量覆盖）。
2. 补丁序列/门禁同步
   - `tools/emby-r146/compile_check_all.sh`：新增 `P_R282`，补丁总数 34→35，追加零 fuzz 应用与 `--patch "$P_R282"` 编译检查；当前补丁序列为 `101.50→…→134→135→136→dovi-cmv40`。
   - `scripts/smoke-test-dune`：所有补丁计数断言 34→35，新增 R282 门禁。
   - `tools/kodi-r243/test_volume_curve.py`：计数文案 34→35。
3. 文档
   - `docs/fix/R282_avchange_job_exit_hang.md`
   - `docs/wb-followup-R282.md`
4. WB 发布时请同步 `README.md` 补丁序列表（136 R282，共 35 个）与 `release-notes-1.0.1R1beta123`（如按惯例由 WB 生成）。

不改：R277 `BdCloseWorker` 补丁、`kodi.service`（保留 `TimeoutStopSec=15` 兜底）、`dune-control/default.py`、`vsurround-ctl.sh`、DHD 103 overlay、内核 4.9.269、DTB、ALSA 1.2.11、虚拟环绕插件与默认 stock 配置。

## 构建后镜像必检

- 构建树 `xbmc/cores/VideoPlayer/VideoPlayer.cpp` 中 `SetAVChange` 已无 `std::this_thread::sleep_for(std::chrono::seconds(timeout));` 与 `std::this_thread::sleep_for(2s);`，出现 `[R282]` 与 `IsCancelling()`；`JobManager.h/.cpp` 含 `m_cancelRequested` 和 `IsCancelling()`。
- `compile_check_all.sh` 输出应包含：`三十五个内置补丁` 零 fuzz 全部应用成功、0 `.rej/.orig`，`三十五补丁全量编译检查` 成功（含 R282 对 `VideoPlayer.cpp`/`JobManager.cpp` 的真实交叉编译）。
- `kodi.bin` 相对 beta122 的 SHA256 应发生变化（kodi 包被重编），且新镜像 `/usr/lib/kodi/kodi.bin` 与构建产物一致。
- `smoke-test-dune` 全量通过（R282 门禁 + 既有门禁，补丁计数 35）。

## 真机验收清单（beta123）

1. 播放《双子杀手》2160p TrueHD UHD ISO（15044）≥8 秒后，通过虚拟环绕菜单或 `systemctl restart kodi.service` 重启 Kodi。
2. `journalctl -u kodi.service` 应为 `Stopping kodi.service...` → `Deactivated successfully` → `Started kodi.service`，全程约 4–8 秒；不得出现 `State 'stop-sigterm' timed out. Killing.`、`Killing process ... SIGKILL`、`Failed with result 'timeout'`。
3. 对照回归：空闲、普通 MKV《暴雪将至》（14605）、UHD ISO（15044）三种状态各重启一次均干净退出；开启虚拟环绕（`vsurround-ctl.sh on --restart`）状态下再测 UHD ISO 一次。
4. 重启后回桌面正常、虚拟环绕状态与菜单一致、播放蓝光/TrueHD 音频正常、`systemctl --failed` 为空、无 `kodi_crash.log`、`dune-selftest.sh --no-bundle` FAIL=0。
