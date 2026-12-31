# WB 增量构建交接（R277 → beta120）

## 背景

beta119 真机动态复核确认：R276 已让 dune-control 脚本干净退出并触发独立 `systemd-run` 定时重启，但播放过蓝光 ISO 后，Kodi 仍会在 `Exiting the application...` 之后卡住直至 `TimeoutStopSec=15` SIGKILL，黑屏约 17 秒。gdb 现场线程栈定位到根因：`DVDInputStreamBluray.cpp` 的 `BdCloseWorker` 单例内部是 detach 且永不退出的 worker（阻塞在 `m_cv.wait()`），Kodi 退出时函数局部静态对象析构对仍有等待者的 `m_cv` 调用 `pthread_cond_destroy()`，主线程死锁。详见 `docs/fix/R277_beta119_bdclose_worker_exit_hang.md`。

## 需要进入 beta120 的改动

1. 新增 Kodi 补丁 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-135-r277-bdclose-worker-exit-hang.patch`
   - 修改 `xbmc/cores/VideoPlayer/DVDInputStreams/DVDInputStreamBluray.cpp` 的 `BdCloseWorker::Instance()`：
     - 旧：`static BdCloseWorker instance; return instance;`
     - 新：`static BdCloseWorker* instance = new BdCloseWorker(); return *instance;`
   - 进程级单例有意不析构，避免退出时 `~condition_variable` / `pthread_cond_destroy` 等待仍在 `m_cv.wait()` 的 detached worker 造成死锁。
   - 这是 C++ 源码改动，**必须重新编译 kodi.bin**（不能只做脚本层增量覆盖）。
2. 补丁序列/门禁同步
   - `tools/emby-r146/compile_check_all.sh`：新增 `P_R277`，补丁总数 33→34，追加零 fuzz 应用与 `--patch "$P_R277"` 编译检查；当前补丁序列为 101.50→…→134→135→dovi。
   - `scripts/smoke-test-dune`：所有补丁计数断言 33→34，新增 R277 门禁。
   - `tools/kodi-r243/test_volume_curve.py`：计数文案 33→34。
3. 文档
   - `docs/fix/R277_beta119_bdclose_worker_exit_hang.md`
   - `docs/wb-followup-R277.md`
4. WB 发布时请同步 `README.md` 补丁序列表（135 R277，共 34 个）与 `release-notes-1.0.1R1beta120`（如按惯例由 WB 生成）。

不改：`dune-control/default.py`、`vsurround-ctl.sh`、`kodi.service`（保留 R276 的 `TimeoutStopSec=15` 兜底）、内核、DHD、ALSA 插件、虚拟环绕默认配置。

## 构建后镜像必检

- 构建树中的 `DVDInputStreamBluray.cpp`（或 `compile_check_all.sh` 的 fresh 基线应用结果）包含 `static BdCloseWorker* instance = new BdCloseWorker();`，且 `BdCloseWorker::Instance()` 中不再存在函数局部静态对象 `static BdCloseWorker instance;`。
- `compile_check_all.sh` 输出应包含：`三十四个内置补丁` 零 fuzz 全部应用成功、0 `.rej/.orig`，`三十四补丁全量编译检查` 成功（含 R277 对 `DVDInputStreamBluray.cpp` 的真实交叉编译）。
- `kodi.bin` 相对 beta119 的 SHA256 应发生变化（kodi 包被重编），且新镜像 `/usr/lib/kodi/kodi.bin` 与构建产物一致。
- `smoke-test-dune` 全量通过（R277 门禁 + 既有门禁，补丁计数 34）。

## 真机验收清单（beta120）

1. 播放蓝光 ISO（如《双子杀手》2160p TrueHD 15044）≥10 秒后，通过 DuneHD 增强功能切换虚拟环绕开/关（或直接 `systemctl restart kodi.service`）。
2. `journalctl -u kodi.service` 应出现 `Stopping kodi.service...` → `Deactivated successfully` → `Started kodi.service`，全程约 4–8 秒；不得出现 `State 'stop-sigterm' timed out. Killing.`、`Killing process ... SIGKILL`、`Failed with result 'timeout'`。
3. `kodi.old.log` 无 `script didn't stop in 5 seconds`；`Exiting the application...` 后进程立即退出，不再滞留约 9 秒到超时。
4. 对照回归：空闲状态、播放普通 MKV 状态各重启一次，同样干净退出；连续 3 次循环（UHD ISO / MKV / 空闲）全部通过。
5. 重启后回桌面正常，虚拟环绕状态与菜单选择一致，播放蓝光/TrueHD 音频（2ch PCM vsurround 链路）、`dune-selftest.sh` FAIL=0、无 `kodi_crash.log`、`systemctl --failed` 为空。
