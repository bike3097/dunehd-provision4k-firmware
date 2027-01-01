# R288：播放影片 ISO 后退出 Kodi，kodi.service 被标 Failed（ExecStop 空 MAINPID 报错）

## 现象与复测（beta123 真机，2027-01-01）

用户反馈“把影片 ISO 重启 Kodi 黑屏”。此前 R282 已修复 Kodi 退出时 AVChange 定时任务挂住
导致 15s `stop-sigterm` 超时被 SIGKILL 的问题；R277 已修复 `BdCloseWorker` 析构死锁。
本轮在 beta123（boot #7）按相同路径做动态复测：通过 JSON-RPC `Player.Open` 打开
`emby://play/15044.iso`（《双子杀手》UHD ISO），播放约 9.54s（`speed=1`，音频流已建立）后
发送 JSON-RPC `Application.Quit` 触发 Kodi 优雅退出与 systemd 自动拉起：

- Kodi 日志（`kodi.old.log`）：`13:20:28.699 Stopping the application...` →
  `13:20:32.557 Application stopped` → `13:20:35.588 Dll Destroyed IPTV Simple` →
  `13:20:38.140 unload skin` → `13:20:38.970 Exiting the application...`，退出过程约
  10.27s，**未达到 15s `TimeoutStopSec`，无 SIGKILL、无 stop-sigterm 超时、无 kodi_crashlog**；
  R282 修复有效，不是之前那种退出卡死。
- 但 systemd 日志出现新的失败：

```text
13:20:39 (kill)[17179]: kodi.service: Referenced but unset environment variable evaluates to an empty string: MAINPID
13:20:39 kill[17179]: kill: you need to specify whom to kill
13:20:39 systemd[1]: kodi.service: Control process exited, code=exited, status=1/FAILURE
13:20:39 systemd[1]: kodi.service: Failed with result 'exit-code'.
13:20:41 systemd[1]: kodi.service: Scheduled restart job, restart counter is at 1.
13:20:43 systemd[1]: Started kodi.service.   (新 kodi.bin PID 17256)
```

随后 Kodi 在 14.85s 被自动拉起、16.38s JSON-RPC 就绪，`systemctl --failed` 0 项、显示
`1080p60hz`、无 DV/显示残留；但“控制进程 status=1 / Failed with result 'exit-code'”会让
服务在重启窗口处于 failed 状态，日志也留下明显错误，属于黑屏/重启异常观感的一部分。

## 根因

`projects/Amlogic-ce/packages/mediacenter/kodi/system.d/kodi.service` 原为：

```ini
ExecStop=/bin/kill -TERM $MAINPID
```

Kodi 自然退出（JSON-RPC `Application.Quit`、播放 ISO 后退出等）时，systemd 在主进程已退出
后运行 `ExecStop`，此时 `$MAINPID` 为空；systemd 展开为空字符串后实际执行 `/bin/kill -TERM`，
`kill` 因缺少目标返回 status=1，systemd 把控制进程失败记为 `Failed with result 'exit-code'`
（`Restart=always` 仍会在 2s 后拉起，因此画面是黑屏等待后恢复）。正常 `systemctl stop/restart`
时 MAINPID 存在、原命令可正常发 TERM，问题只在主进程已经自然退出时暴露。

## 修复（R288，beta124）

将 `kodi.service` 的 `ExecStop` 改为 shell 条件包装（`$$MAINPID` 原样传给 shell，避免 MAINPID
为空时 systemd 报 “unset environment variable” 告警）：

```ini
# [R288/beta124] ...
ExecStop=-/bin/sh -c 'if [ -n "$$MAINPID" ]; then exec /bin/kill -TERM "$$MAINPID"; fi'
```

- 主进程仍在（显式 `systemctl stop/restart`、`vsurround-ctl restart`）：systemd 为 ExecStop
  进程设置 `MAINPID` 环境变量，shell 判断非空后 `exec /bin/kill -TERM "$MAINPID"`，行为与原
  命令一致；外层 `-` 前缀再兜底忽略退出码。
- 主进程已自然退出：`$MAINPID` 为空，shell 跳过 kill，`exit 0`，无报错、无 Failed，服务
  正常 `Deactivated successfully` 并由 `Restart=always` 自动拉起。
- `TimeoutStopSec=15`、`Restart=always`、`RestartSec=2`、`ExecStopPost` 等其余配置不变。

## 验证（beta123 真机，2027-01-01）

已在真机 `/storage/.config/system.d/kodi.service.d/10-execstop-nonfatal.conf` 部署临时 drop-in
并 `systemctl daemon-reload`：

- 先验证显式 stop 路径：用临时探针服务（ExecStart=/bin/sleep 60、同样的 ExecStop 条件包装）
  执行 `systemctl stop`，`MainPID=20113`，ExecStop 日志显示 `PROBE_STOP_MAINPID=[20113]`，
  stop 耗时 42ms 且成功向主进程发 TERM；证明 `$$MAINPID` 包装不影响正常停止/重启路径。
- 再跑 R288 动态复测（13:29，beta123 boot #7）：JSON-RPC `Player.Open` 播放
  `emby://play/15044.iso` 至 11.05s 后 `Application.Quit`：
  - `kodi.old.log`：`13:29:30.358 Exiting the application...`（优雅退出，无 SIGKILL）；
  - systemd：`13:29:30 kodi.service: Deactivated successfully.` → `13:29:32 Scheduled
    restart job, restart counter is at 3` → `13:29:36 Started kodi.service`（新 `kodi.bin`
    PID 20395）；
  - 旧 PID 到新 Kodi 进程就绪 13.56s，JSON-RPC 就绪 14.60s；journal 无 `kill: you need to
    specify whom to kill`、无 `Control process exited`、无 `Failed with result`；
  - `systemctl --failed` 0 项；`/sys/class/display/mode=1080p60hz`；无 kodi_crashlog；
    `dune-selftest.sh --no-bundle`：`PASS=202 WARN=1 FAIL=0`。
- 限制说明：本会话禁止执行设备重启/关机/强制重启操作，因此未做整机冷启动复测；“播放 ISO
  后重启 Kodi”已按官方 JSON-RPC 退出路径动态复测，整机重启与显式 `systemctl restart
  kodi.service` 的最终回归留待 beta124 真机验收（此前的 `systemctl restart` 日志均为
  `Deactivated successfully`，且包装后的显式 stop 已用探针验证）。

## 遗留与清理

- beta123 真机当前保留 `/storage/.config/system.d/kodi.service.d/10-execstop-nonfatal.conf`
  临时生效 R288；beta124 内置同逻辑 vendor unit 后，建议删除该 runtime 覆盖并
  `systemctl daemon-reload`。
- 是否仍存在其他“播放 ISO 后黑屏”原因：本轮 ISO 测试未出现 15s SIGKILL 或解码/显示残留，
  显示模式 1080p60hz 正常；如 beta124 上仍偶发黑屏，需要结合当次 `kodi.log`/`kodi.old.log`
  与 journal 再定位（例如 TV 切源/DV 协商或 emby 插件加载）。
