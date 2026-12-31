# R276：beta118 开启虚拟环绕后自动重启 Kodi 黑屏约 34 秒（beta119）

## 一、真机现场与日志时间线

- 设备：Dune HD Pro Vision 4K，`1.0.1R1beta118`，SSH `192.168.1.12` 实时采集。
- 用户操作：DuneHD 增强功能 → 音频 → TV 立体声虚拟环绕（PCM 2.0）→ 开启；随后重新播放《F1：狂飙飞车 2025 2160p TrueHD Atmos》UHD 蓝光 ISO（84,278,181,888 B）。

### 1. 自动重启不是 1 秒，而是约 34 秒

| 时间 | 证据 |
|---|---|
| 20:59:42.541 | 插件日志：`设置虚拟环绕=on -> 成功 | ... Kodi restart scheduled (about 1s)` |
| 20:59:43.789 | `kodi.old.log`：`Quitting due to POSIX signal` → `Stopping the application...` |
| 20:59:43 | `journal`：`Stopping kodi.service...` |
| 20:59:45.800–45.853 | CoreELEC-settings 关机收尾 `R217_SHUTDOWN ... done` 正常 |
| 20:59:50.994 | `kodi.old.log` ERROR：`CPythonInvoker(13, .../script.dune-control/default.py): script didn't stop in 5 seconds - let's kill it` |
| 20:59:54.764 | `kodi.old.log`：`XBPython: skipping interpreter finalization during shutdown` → `Exiting the application...`，之后无任何日志 |
| 21:00:13 | `journal`：`kodi.service: State 'stop-sigterm' timed out. Killing.`，SIGKILL `kodi.sh`(4377) 与 `kodi.bin`(4404)，`Main process exited, code=killed, status=9/KILL` |
| 21:00:17 | `journal`：`Started kodi.service...`，新 `kodi.bin` PID 10392 |
| 21:00:18 | 新 `kodi.log`：`Starting Kodi (21.3) ... 1.0.1R1beta118`，ALSA 设备枚举恢复 |

结论：不是系统重启/内核崩溃，也没有 `kodi_crash.log`；是 **Kodi 退出阶段卡死**：开启虚拟环绕的 `--restart` 是在 dune-control 的模态菜单仍打开时、由 Kodi 服务 cgroup 内的子进程发起 `systemctl restart kodi.service` 的。Kodi 收到 SIGTERM 后 5 秒内等不到仍停在 `Dialog().select()` 的 dune-control 脚本退出，强杀 Python 解释器线程；随后主流程已打印 `Exiting the application...`，但进程仍存活约 19 秒，systemd 等满 `TimeoutStopSec=30` 后 SIGKILL，再 `RestartSec=2` + 启动约 4 秒，用户看到约 34 秒黑屏。

附带隐患：旧实现 `( sleep 1; systemctl restart kodi.service ) &` 直接在 `kodi.service` cgroup 内运行，systemd 停止服务时会把发起重启的 systemctl 客户端一起 SIGTERM。

### 2. 重启后的播放与虚拟环绕状态（当前正常）

- `vsurround-ctl.sh status`：`on (plugin present, override present, config /storage/.config/vsurround.conf)`；
  `device=ALSA:hdmi:CARD=AMLAUGESOUND,DEV=0|AML-AUGESOUND covered=yes channels=2.0`；
  预设 `standard`（`width=1.45 ambience=0.30 bass_mono_hz=180 decor_delay_ms=0.35 gain=0.95`）。
- `/proc/10392/maps` 已有 `/usr/lib/alsa/libasound_module_pcm_vsurround.so`，说明新 Kodi 进程确实加载了 ALSA 插件。
- 播放链路：21:01:09 打开 `emby://play/15038.iso`；21:01:13 `Successful opened audio decoder truehd`；21:01:14 `Creating audio stream (codec id: 86060, channels: 8, sample rate: 48000, no pass-through)`；这是 TrueHD 解码输出 8 声道，Kodi 随后按 `channels=2.0` 下混。
- 硬件实际参数：`/proc/asound/card0/pcm0p/sub0/hw_params` 为 `MMAP_INTERLEAVED / S16_LE / channels: 2 / rate: 48000`，`status: RUNNING`，`owner_pid: 10407`；21:02–21:07 多次复查 `hw_ptr/appl_ptr` 持续推进（3 秒差值 ≈ 144,000 帧），无 underrun/decoder timeout/ALSA 报错。
- 结论：当前 TrueHD 影片的声音是 Kodi 解码并下混为 2 声道 PCM 后经过 vsurround 插件输出，虚拟环绕确实在链路上；不是 3..8 声道直通。
- 播放期间 21:06:33 出现 1 次 `FastVFS: Worker Low Speed/Timeout. Retry... (1/5)`，对应 NAS（192.168.1.9）偶发读慢；21:07 复查 ping 1.4–1.6 ms、PCM 持续 RUNNING、无第二次重试或报错，属单次瞬态网络重试，未影响播放。

## 二、修复（R276）

### 1. dune-control：先收菜单、退出脚本，再调度重启

文件：`packages/addons/script/dune-control/default.py`

- 新增全局 `_DEFERRED_RESTART`、`_defer_kodi_restart()`、`_finish_deferred_restart()`。
- `_pick_vsurround()` 切换开关改为只执行 `vsurround-ctl.sh on|off`（不再带 `--restart`），成功后标记延迟重启。
- `_pick_vsurround_preset()` 预设变更同样只执行 `vsurround-ctl.sh preset <name>`；仅当虚拟环绕已开启时标记延迟重启。
- `menu_audio()` 在每次子操作返回后检查 `_DEFERRED_RESTART`，立即返回，关闭所有 `Dialog().select()` 菜单层。
- `main()` 在 `menu_audio()` 返回后调用 `_finish_deferred_restart()`：提示现有字符串 `#30766`「Kodi 正在重启，稍候生效」，再执行 `vsurround-ctl.sh restart`，脚本随即正常退出。这样 Kodi 收到停止信号时不再有模态 Python 脚本被杀。

### 2. vsurround-ctl.sh：独立于 Kodi cgroup 的瞬态定时器

文件：`packages/addons/script/dune-features/scripts/vsurround-ctl.sh`

- 新增子命令 `vsurround-ctl.sh restart`。
- `restart_kodi()` 优先用 `systemd-run` 创建瞬态定时器：
  ```
  systemd-run --quiet --collect --unit=vsurround-restart-$$ --on-active=2s \
      --timer-property=AccuracySec=100ms /usr/bin/systemctl restart kodi.service
  ```
  - 独立 unit 在 `kodi.service` cgroup 外运行，停止 Kodi 不会把 systemctl 客户端一起杀掉。
  - `AccuracySec=100ms` 必须显式指定：真机 systemd 255 默认 timer 精度 1 分钟，实测不加时 `--on-active=1s` 的测试定时器延迟十几秒才触发；加上后 2 秒定时器按预期在 3 秒内执行完毕（已在 beta118 真机以 `/tmp` 测试文件验证，不触碰 Kodi）。
  - `systemd-run` 不存在或返回失败时回退旧的 `( sleep 1; systemctl restart kodi.service ) &`；Kodi 未运行时打印 `not running` 不重启。

### 3. kodi.service：停止超时兜底 30s → 15s

文件：`projects/Amlogic-ce/packages/mediacenter/kodi/system.d/kodi.service`

- `TimeoutStopSec=15`（原 30），并注明 `[R276]`。
- 正常退出/重启只需数秒；若将来其他插件再次拖住 Kodi 退出，最多 15 秒就由 systemd 兜底结束并重启，黑屏时长从 ~34 秒上限压到 ~19 秒以内。

## 三、测试与验证

- `python3 -m py_compile packages/addons/script/dune-control/default.py tools/dune-control-r272/test_vsurround_menu.py`：通过。
- `python3 tools/dune-control-r272/test_vsurround_menu.py`：通过。覆盖 active 预设变更仅保存并置 `_DEFERRED_RESTART`、`_finish_deferred_restart()` 调 `vsurround restart` 并提示 30766、on→off 切换同样延迟、inactive/current/failure 不触发重启。
- `sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh`：`vsurround host tests: all PASS`。新增 mock `systemd-run` 验证 `on --restart`、`restart`、`preset --restart` 均走 `--on-active=2s --timer-property=AccuracySec=100ms /usr/bin/systemctl restart kodi.service` 且不直接调用 systemctl；mock `systemd-run` 失败时回退到直接 `systemctl restart`。
- `scripts/smoke-test-dune`：见提交前门禁输出（R276 断言 + 全量）。
- 真机验证（非中断）：在 beta118 上用 `systemd-run --on-active=2s --timer-property=AccuracySec=100ms /bin/sh -c 'echo timer-ok > /tmp/...'` 验证定时器 3 秒内触发并自行清理；未重启正在播放影片的 Kodi。

## 四、待 beta119 真机验收

1. 播放中/空闲时开启虚拟环绕，菜单应自行退回桌面，Kodi 重启耗时约 2–6 秒，无 30 秒卡死；`journalctl -u kodi.service` 不应出现 `State 'stop-sigterm' timed out` / `SIGKILL`。
2. `kodi.old.log` 中不应出现 `script didn't stop in 5 seconds - let's kill it`（dune-control 菜单脚本），应出现 `Kodi 重启调度 -> 成功` 与 `vsurround: Kodi restart scheduled (about 2s, detached)`。
3. 切换虚拟环绕预设（light/standard/strong）在开启状态下同样走延迟重启且不卡死。
4. 重启后确认 `vsurround-ctl.sh status` 为 `on ... covered=yes`，播放 TrueHD 影片时 `/proc/asound/card0/pcm0p/sub0/hw_params` 为 `channels: 2 / S16_LE / 48000` 且 vsurround 已加载。
