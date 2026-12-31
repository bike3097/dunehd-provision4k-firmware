# WB 增量构建交接（R276 → beta119）

## 背景

beta118 真机动态复核：虚拟环绕开启后播放正常，但通过 DuneHD 增强功能 → 音频 → TV 立体声虚拟环绕切换开关时，`--restart` 在 dune-control 模态菜单尚未关闭时发起 `systemctl restart kodi.service`，Kodi 等不到 Python 脚本退出，5 秒后强杀解释器并卡在退出收尾，systemd 等满 `TimeoutStopSec=30` 才 SIGKILL，实际黑屏约 34 秒。R276 修复自动重启流程并收紧兜底停止超时。

## 需要进入 beta119 的改动

1. `projects/Amlogic-ce/packages/mediacenter/kodi/system.d/kodi.service`
   - `TimeoutStopSec=30` → `TimeoutStopSec=15`（带 `[R276]` 注释）。
2. `packages/addons/script/dune-control/default.py`
   - 新增 `_DEFERRED_RESTART`、`_defer_kodi_restart()`、`_finish_deferred_restart()`；
   - 虚拟环绕开关与预设改为只改配置，菜单关闭/脚本退出前再执行 `vsurround-ctl.sh restart`；
   - 未新增语言字符串，复用 `#30766`。
3. `packages/addons/script/dune-features/scripts/vsurround-ctl.sh`
   - 新增 `vsurround-ctl.sh restart`；
   - `restart_kodi()` 优先 `systemd-run --quiet --collect --unit=vsurround-restart-$$ --on-active=2s --timer-property=AccuracySec=100ms /usr/bin/systemctl restart kodi.service`；失败回退旧的后台 `systemctl restart`。
4. 测试与门禁：`tools/dune-control-r272/test_vsurround_menu.py`、`packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh`、`scripts/smoke-test-dune`（R276 段）。

不改内核、DHD、ALSA 插件源码、Kodi 二进制、虚拟环绕默认配置。

## 构建后镜像必检

- `/usr/lib/systemd/system/kodi.service`：`TimeoutStopSec=15`，且不含 `TimeoutStopSec=30`。
- `/usr/share/kodi/addons/script.dune-control/default.py`（或构建产物对应 addon 路径）：包含 `_finish_deferred_restart`、`_run("vsurround", ["restart"], timeout=5)`，不包含 `args.append("--restart")` / `[target, "--restart"]`。
- `/usr/lib/coreelec/vsurround-ctl.sh`：可执行，含 `restart)`、`--timer-property=AccuracySec=100ms`、`/usr/bin/systemctl restart kodi.service`。
- 真机 `/usr/bin/systemd-run`、`/usr/bin/systemctl` 存在（beta118 已确认，systemd 255）。

## 真机验收清单

1. 复现路径：主界面 → 插件 → 我的插件 → 程序插件 → DuneHD 增强功能 → 音频 → TV 立体声虚拟环绕（PCM 2.0）→ 关闭/开启。菜单自动关闭后约 2–6 秒 Kodi 重启回桌面，不再黑屏 30 秒。
2. `journalctl -u kodi.service` 中不应出现 `State 'stop-sigterm' timed out`、`Killing process ... SIGKILL`、`Main process exited, code=killed, status=9/KILL`。
3. 重启前 `kodi.old.log`：dune-control 脚本应正常退出，不应出现 `CPythonInvoker(... script.dune-control/default.py): script didn't stop in 5 seconds - let's kill it`；应出现 `[dune-control][AUDIO] Kodi 重启调度 -> 成功` 与 `vsurround: Kodi restart scheduled (about 2s, detached)`。
4. 开启状态下切换虚拟环绕预设（轻/标准/强）同样自动重启成功、无超时。
5. 重启后播放 TrueHD/UHD ISO：`vsurround-ctl.sh status` 为 `on ... covered=yes`；`/proc/asound/card0/pcm0p/sub0/hw_params` 为 `S16_LE / channels: 2 / 48000`；`/proc/$(pidof kodi.bin)/maps` 含 `libasound_module_pcm_vsurround.so`；`kodi.log` 无 crash/decoder timeout/ALSA 报错。
6. `dune-selftest.sh v6.12` 保持 `FAIL=0`。

## 已知非阻塞项（无需本轮修改）

- beta118 播放期间偶发 1 次 `FastVFS: Worker Low Speed/Timeout. Retry... (1/5)`（21:06:33），当次 NAS ping 1.4–1.6 ms、PCM 持续 RUNNING、无后续重试，属单次网络读慢瞬态，不是固件故障。
- Kodi 播放 TrueHD 时日志 `Creating audio stream ... channels: 8` 是解码器输出声道数；硬件实际输出为 2 声道 S16_LE，虚拟环绕插件已加载并生效于下混后的 PCM。
