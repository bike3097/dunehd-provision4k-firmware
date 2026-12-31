# R278 beta119 全量日志复查（R277 之外的遗漏项审计）

> 对象：Dune HD Pro Vision 4K，`1.0.1R1beta119`（内核 4.9.269，Kodi 21.3）
> 材料：beta119 真机 SSH 采集的 `dune-selftest v6.12`、`dmesg`/`journalctl`、`kodi.log`/`kodi.old.log` 关闭段、`dune-control.log`、`wifi-selfheal.log`、`vsurround-ctl.sh status`、PCM 状态、`/flash/boot-trace/boot-2.log`/`live-2.log`、gdb 线程栈，以及 22:15–22:21 五轮虚拟环绕重启对照实验；并交叉核对 beta118 R275 现场日志与 `BETA119_WB_BUILD_RECEIPT.md`。
> 说明：本轮复查基于已在真机采集并保存的日志；夜间电脑端环境离线，未再新增 SSH 采样。

## 一、结论

- **未发现新的阻塞性故障。** 唯一阻塞问题仍是 R277 已修复的 `BdCloseWorker` 静态析构死锁（播放蓝光 ISO 后 Kodi 退出卡死至 15s 超时 SIGKILL）。
- 其余 error/warning 命中均已逐项归类：属于已记录的 103 DHD 模块基线、上游 systemd/CoreELEC 启动噪声、本机测试脚本参数错误或 info 级别正常日志，当前无需追加固件改动。
- 没有 `kodi_crash.log`、没有 failed systemd 单元、没有内核 Oops/panic/BUG、pstore 为空；UHD ISO 与 MKV 播放均正常，FastVFS `errors=0`、无 decoder timeout。

## 二、逐项审计结果

| # | 日志证据 | 判定 | 处理 |
|---|---|---|---|
| 1 | 22:15 / 22:19 / 22:21 播放《双子杀手》15044 UHD ISO 后切换 vsurround：`Stopping` → `Exiting the application...` 后无输出 → 15s `stop-sigterm timed out` + SIGKILL；22:16 空闲与 22:18 MKV 重启干净（5–6.5s） | **阻塞，根因已定位**：`BdCloseWorker` 静态析构在 worker 仍 `m_cv.wait()` 时销毁 `m_cv`，主线程卡 `pthread_cond_destroy` | R277 补丁已提交推送；待 WB 重编 beta120 真机复验 |
| 2 | gdb 残留线程 TID 11830 在 `0x015ccaf0` 的 `pthread_cond_wait` | **非第二处死锁**：该处为 FastVFS `DeferredSessions` 清理线程 `CleanupLoop()` 的 `m_cv.wait(lock)`；`~DeferredSessions()` 会 `m_running=false` + `notify_all()` + `join()`，主线程越过 `BdCloseWorker` 后可正常回收 | R277 文档已补充说明；beta120 验收时顺带确认退出耗时 |
| 3 | `dmesg` 8.15–8.37s `_dhd_module_init: Failed to load the driver` / `Failed to load driver max retry reached` / `sdio_host is NULL`，9.86s 最终加载 `Dongle Host Driver 103.20.56.42` | 已知首载重试自愈链；`dune-selftest` v6.12 归类 `HEALED_NOISE`，最终 `dhdpci` 驻留、WiFi 使用正常 | 不改（103 过渡态已知基线） |
| 4 | `dmesg` 133 行 `disagrees about version of symbol` + 1 次 `WARNING: CPU ... __local_bh_enable_ip` 及后续 `Call trace:`/`Exception stack` | 103 模块在 4.9.269 的已知非致命基线，R274/R275 已记录；v6.12 仅在运行态确认为 103 时做有界 info 归类，其余独立 WARNING 仍 FAIL | 不改；自检 `FAIL=0 WARN=0` |
| 5 | `dhd_tcpack_suppress_set 397: already set to 0` 在播放/扫描时大量重复 | 103 二进制模块内部打印，无功能影响 | 不改（需改驱动二进制，风险大于收益） |
| 6 | 每次 Kodi 启动 journal 有 `KODI_AE_SINK env variable is deprecated` 两行、`unset environment variable KODI_DEBUG` 一行 | 上游 CoreELEC `kodi.sh`/`kodi.conf` 兼容提示，非错误；`kodi.bin` 实际已带 `--audio-backend=alsa` | 不改，避免启动脚本无谓改动 |
| 7 | `systemd-journald/udevd/logind/hostnamed bpf-firewall Attaching egress BPF program ... Argument list too long`、`/etc/credstore Read-only file system`、`90-alsa-restore.rules NAME="snd/%k"` 告警 | R212/R218 已记录的上游内核 4.9 + 新 systemd 固定启动噪声 | 不改 |
| 8 | 22:08:36 一次 `udevadm[4858]: Unknown device "/sys/bus/sdio/devices/*": No such device` | 空 glob 告警，设备为 PCIe WiFi（非 SDIO），无功能影响；仓库内未检索到该字符串来源 | 保留观察，不影响功能 |
| 9 | `smbd ... /run/samba/smbpasswd did not exist. File successfully created.` | Samba 首次创建运行态密码文件，正常 | 不改 |
| 10 | Kodi 日志 `CServiceAddonManager: failed to stop inputstream.ffmpegdirect (may have ended)` | info 级，插件已自行结束的正常提示 | 不改 |
| 11 | 测试脚本调用 `Player.GetProperties` 返回 `-32602 array element at index 2/3 does not match` | 是本轮 SSH 测试脚本误写 `videocodec`/`totaltime` 参数名导致，与播放器无关 | 测试脚本问题，不涉及固件 |
| 12 | `FastVFS: close summary ... errors=0`；UHD ISO 与 MKV 起播、PCM RUNNING；无 `decoder timeout`；无 `kodi_crash.log`；`systemctl --failed` 0 项 | 播放与系统健康正常；beta118 收据提过的 `Worker Low Speed/Timeout` 瞬态本轮未再出现 | 无需处理 |

## 三、启动与自检复核

- `/flash/boot-trace/boot-2.log`：`M1=8.73s`、`M2=16.57s`、`M3=21.28s`、`DESKTOP REACHED`，`boot_status=OK`、`reset_hard=no`、`reset_soft=no`、pstore 为空；与 beta118 的 9.12/16.32/21.07s 处于同一水平。
- `dune-selftest v6.12`：`PASS=206 WARN=0 FAIL=0`，总体结论「核心项无 FAIL」，无崩溃信号；DHD 运行态为 `103.20.56.42(20260506-3)(ab62e2f)`。
- `wifi-selfheal.log`：22:08 段完成 5 级流程，最终 `wlan0 operstate=dormant`（未关联 AP，当前为有线，正常），无 FAIL。
- 虚拟环绕状态：开启时 `covered=yes channels=2.0`，PCM `state: RUNNING` 且 `hw_ptr` 递增；无 ALSA 资源占用/重配报错。

## 四、后续

- 仍以 `docs/wb-followup-R277.md` 的 beta120 验收清单为准：重点验证播放 UHD ISO 后切换虚拟环绕不再出现 `stop-sigterm timed out` / SIGKILL，并顺带确认 R277 修复后 `DeferredSessions` 退出 join 正常、`dune-selftest` 仍 `FAIL=0`。
- 若 beta120 真机再出现新的独立 WARNING/Call trace 或 `kodi_crash.log`，再按新故障处理；已知 103 基线不作为回归失败。
