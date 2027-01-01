# R287：偶发重启不进桌面——ConnMan 抢跑打开 wlan0 触发 DHD 内核 Oops 卡死启动链

## 现象（beta123 真机，2027-01-01）

用户反馈设备偶尔重启后无法进入桌面，必须手动再重启一次才能进入。真机 `/flash/boot-trace/`
保留完整启动记录，boot #1~#7 中只有 boot #6 失败：

| boot | 启动时间（本地） | 结果 | 关键里程碑 |
|---|---|---|---|
| #6 | 11:58:56（升级 beta122→beta123 后首启） | **未进桌面** | `M1 up=8.71s`；到 `up=144.99s` 仍 `kodi_alive=0`、`kodi_FAILED=no`，无 M2/M3，无 reset_hard/reset_soft |
| #7 | 12:01:57（用户手动再重启） | 正常进桌面 | `M1=8.79s M2=20.42s M3=26.06s`，`DESKTOP REACHED` |

boot #1~#5 均正常。也就是说不是升级包损坏，也不是 Kodi 进程本身崩溃，而是启动链上某一环
偶发把 `multi-user.target / graphical.target / kodi.service` 全部卡住，手动重启改变了模块加载时序后恢复。

## 根因（boot #6 内核日志铁证）

`/flash/boot-trace/live-6.log`：约 `up=9.835s`，DHD 驱动模块
`103.20.56.42(20260506-3)(ab62e2f)` 在 `_dhd_register_if()` 注册 `wlan0` 的窗口内，
`connmand`（PID 3804）立刻打开 `wlan0`，触发内核 NULL pointer Oops：

```text
Unable to handle kernel NULL pointer dereference at virtual address 0x00000000000008c0
Call trace:
 dhd_get_pub
 wl_ext_autochannel
 wl_ext_iapsta_attach_name
 dhd_open
 dev_open
 dev_change_flags
 dev_ifsioc
 dev_ioctl
```

Oops 后驱动 `_dhd_module_init: Exit err=0` 仍返回（模块 initstate 仍会变为 live），但
`connmand` 已死/卡在 rtnl 锁：`/flash/boot-trace/prev-wifi-selfheal-7.log` 与当前
`/storage/.kodi/temp/wifi-selfheal.log` 的 boot #6 段停在

```text
11:59:11 OK: wlan0 present at first check (operstate=unknown...)
```

之后 `ip link set wlan0 up` 没有下文，说明网络接口锁被 Oops 挂住。`connman.service` 为
`Type=dbus`、`BusName=net.connman`、`Before=network.target multi-user.target shutdown.target`、
`Restart=on-failure`；connmand 死亡后无法重新获取 D-Bus 名称，`connman.service` 永远处于
activating，`Before=multi-user.target` 把 `graphical.target → kodi.service` 整条链阻塞，
`kodi_FAILED=no`、无崩溃日志、boot-trace 只看到无限等待。

对照 boot #7（正常）：`live-7.log` 显示 `_dhd_register_if` 11.5118s、`dhd_open Enter`
11.5139s、`Register interface [wlan0]` 11.5149s，之后 `_dhd_module_init: Exit err=0`；
boot-7 的模块加载比 boot-6 晚约 2s，connmand 的 `dhd_open` 落在注册完成后，未触发 Oops。
说明这是启动时序竞态，不是模块必崩。boot #6/#7 的 WiFi 首载各有 8 行 probe 失败后自愈记录
（`dhd_bus_register failed err=-1`、`meson-mmc: Error: sdio_host is NULL` 等），boot-7 最终
`Firmware up` 成功且无 Oops；自检已把这类自愈记录归为已知噪声。

真机当前模块与接口状态：`/sys/module/dhdpci/initstate` 存在且为 `live`（模块名是 `dhdpci`，
不是 `dhd`/`bcmdhd`）；`/sys/bus/pci/devices/0000:01:00.0/driver -> dhdpcie`。

## 修复（R287，beta124）

新增“等待 dhdpci 模块 init 完成再放行 ConnMan”的有界门闩：

1. `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/dhd-wait-ready.sh`
   - 轮询 `/sys/module/dhdpci/initstate`（每 0.1s），等到 `live` 立即 `exit 0` 放行；
   - 最长 `DHD_WAIT_TIMEOUT=15s` 有界兜底，超时只写 `WARN` 并 `exit 0`，绝不阻塞开机；
   - 日志写 `/storage/.kodi/temp/dhd-wait-ready.log`（超过 100 行轮转 `.old`），记录开始与耗时；
   - 只读 sysfs，不写系统分区、不操作网络接口、不 `eval`；支持 `DHD_WAIT_SYSFS` /
     `DHD_WAIT_LOG_DIR` / `DHD_WAIT_TIMEOUT` 环境变量用于主机/真机离线和仿真测试。
2. `.../usr/lib/systemd/system/dhd-wait-ready.service`
   - `Type=oneshot`、`RemainAfterExit=yes`、`ExecStart=/usr/lib/libreelec/dhd-wait-ready.sh`、
     `TimeoutStartSec=25`、`After=basic.target`；
   - **故意不写 `[Install]`/`WantedBy`**：只由 connman 的 drop-in 拉起，避免 connman 因
     `ConditionPathExists` 被跳过时本单元反而拖慢桌面。
3. `.../usr/lib/systemd/system/connman.service.d/10-dhd-wait-ready.conf`
   - `Wants=dhd-wait-ready.service` + `After=dhd-wait-ready.service`，让 ConnMan 在所有
     wlan0 注册窗口结束后才启动，从根上避免 connmand 在 `_dhd_register_if()` 期间 `dhd_open`。

启动耗时影响：boot #7 日志（RTC 未校时阶段）显示 connman 于 01:26:07 Starting、01:26:08
Started，DHD 在 01:26:10 执行 `dhd_open`，eth0 DHCP 与 multi-user/graphical 在 01:26:18
就绪。加门闩后 ConnMan 改为等 `dhdpci` initstate=live（约 01:26:11.5）后再启动，预计网络/桌面
启动后移约 1~4s；如 DHD 模块失败/缺失，最多等待 15s 后仍继续启动，随后由既有
`wifi-selfheal.service`（延迟 15s）做电源复位/重载兜底，不会出现永久卡死。

## 验证（beta123 真机，2027-01-01）

> 安全限制：本会话禁止执行任何可能导致设备重启、关机或强制重启的操作，因此未做真机冷启动
> 验证；已做真机动态部署、依赖校验、脚本仿真与自检，下一次用户重启或 beta124 刷机后做冷启动验收。

已在真机部署等价的 runtime 覆盖（`/storage/.config/system.d/dhd-wait-ready.service` 指向
`/storage/.config/dhd-wait-ready.sh`，以及 `connman.service.d/10-dhd-wait-ready.conf`）：

- `systemctl daemon-reload` 成功；`systemctl cat connman.service` 末尾出现 drop-in；
  `systemctl show connman.service -p After -p Wants` 均包含 `dhd-wait-ready.service`。
- `systemctl start dhd-wait-ready.service` 成功：日志
  `2027-01-01 13:26:37 OK: dhdpci initstate=live after 0ms; allow ConnMan start`。
- 仿真测试：假 sysfs `initstate=coming` 启动脚本，500ms 后写 `live`，脚本轮询到并退出 0，
  日志 `OK: dhdpci initstate=live after 500ms`；假 sysfs 缺失 + `DHD_WAIT_TIMEOUT=1` 时
  1s 后 `WARN: dhdpci not live after 1s (initstate=missing)` 且退出 0，证明超时不会卡启动。
- `systemctl --failed` 0 项；`dune-selftest.sh --no-bundle`：`PASS=202 WARN=1 FAIL=0`
  （WARN 为 boot #6 强制重启后 `/flash` 文件系统修复的良性 `init: ### Filesystem errors corrected`
  dmesg 行，重启后不再出现）。
- 真机冷启动验收待下一轮：确认 `/flash/boot-trace` 出现 `DESKTOP REACHED`；`dmesg` 无
  `Unable to handle kernel NULL pointer`；`journalctl -b -u connman` 显示 ConnMan 启
  动前已有 `dhd-wait-ready` 的 `OK: dhdpci initstate=live` 记录。

## 遗留与清理

- 当前 beta123 真机通过 `/storage/.config/system.d` 与 `/storage/.config/dhd-wait-ready.sh`
  临时生效 R287，下一次重启也会生效；beta124 已内置同名 vendor 单元与 drop-in 后，建议
  删除这两个 runtime 覆盖（避免 `/storage` 本地同名文件遮蔽后续 vendor 更新）。
- `dune-selftest.sh` 版本未改（保持 6.12）；新增门禁在 `scripts/smoke-test-dune` 的 R287 段
  （脚本语法/权限/仿真生命周期 + unit 与 drop-in 关键字 + 文档断言）。
