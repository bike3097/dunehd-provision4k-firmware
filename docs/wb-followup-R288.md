# WB 交接单：R288 播放 ISO 后 Kodi 退出时 kodi.service 被标 Failed（ExecStop 空 MAINPID，下一版 beta124）

## 交付内容

- 修改 `projects/Amlogic-ce/packages/mediacenter/kodi/system.d/kodi.service`：
  `ExecStop=/bin/kill -TERM $MAINPID` →
  `ExecStop=-/bin/sh -c 'if [ -n "$$MAINPID" ]; then exec /bin/kill -TERM "$$MAINPID"; fi'`
  （加 `[R288/beta124]` 注释；其余 `TimeoutStopSec=15`、`Restart=always`、`RestartSec=2`、
  `ExecStopPost` 等不变）。
- 根因：beta123 真机 JSON-RPC 播放 `emby://play/15044.iso` 9.54s 后 `Application.Quit`，
  Kodi 优雅退出约 10.27s（无 15s 超时/SIGKILL），但 systemd 运行 ExecStop 时 MAINPID 已空，
  `/bin/kill -TERM` 报 `kill: you need to specify whom to kill` 且控制进程 status=1，服务被标
  `Failed with result 'exit-code'`（2s 后仍自动拉起）。shell 条件包装在 MAINPID 为空时直接
  成功跳过、有 PID 时照常发 TERM，消除失败状态与日志报错。
- 门禁：`scripts/smoke-test-dune` 新增 R288 门禁（kodi.service 必须为条件包装、不得回到裸
  `/bin/kill`、保留 TimeoutStopSec=15/Restart=always；文档断言）。
- 文档：`docs/fix/R288_kodi_execstop_nonfatal.md`。

## 构建要求

- 本修复只改 `kodi` 包的 `system.d/kodi.service` systemd 单元文件，**不需要重新编译
  `kodi.bin`**，35 个 Kodi 补丁不变；请按常规重新打包/合并 `kodi` 包 systemd 文件生成
  beta124 系统镜像。
- 与 R287（dhd-wait-ready）、R283/R284/R285（皮肤）一起打包 beta124。
- 发布回执确认镜像内 `/usr/lib/systemd/system/kodi.service` 的 `ExecStop` 行含
  `$$MAINPID` 条件包装（不是旧 `/bin/kill -TERM $MAINPID`）。

## 真机验收（beta124）

1. 进入影片库播放一个 UHD/蓝光 ISO（如 `emby://play/15044.iso`）数秒后退出/重启 Kodi
   （JSON-RPC `Application.Quit` 或界面“重启 Kodi”），等待自动回到桌面。
2. `journalctl -b -u kodi.service` 应看到 `Deactivated successfully`，随后 `Scheduled restart
   job` / `Started kodi.service`；不得出现 `kill: you need to specify whom to kill`、
   `Control process exited, code=exited, status=1/FAILURE`、`Failed with result 'exit-code'`。
3. 再执行显式 `systemctl restart kodi.service`（或虚拟环绕菜单重启）确认 MAINPID 存在时仍能
   正常向 Kodi 发 TERM，退出耗时 <15s、无 SIGKILL、无 kodi_crashlog；`systemctl --failed`
   0 项，显示模式正常恢复。
4. 若 `/storage/.config/system.d/kodi.service.d/10-execstop-nonfatal.conf` 还留有 beta123
   runtime 覆盖，验收后删除并 `systemctl daemon-reload`，改由 beta124 vendor 文件生效。
