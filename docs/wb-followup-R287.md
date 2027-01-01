# WB 交接单：R287 偶发重启不进桌面（DHD 模块 init 与 ConnMan 启动竞态，下一版 beta124）

## 交付内容

- 新增 `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/dhd-wait-ready.sh`
  （可执行 0755）：轮询 `/sys/module/dhdpci/initstate` 到 `live`，最长 15s 有界超时，超时也
  `exit 0`；日志 `/storage/.kodi/temp/dhd-wait-ready.log`（100 行轮转 `.old`）。
- 新增 `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/systemd/system/dhd-wait-ready.service`
  （oneshot + RemainAfterExit，`ExecStart=/usr/lib/libreelec/dhd-wait-ready.sh`，`TimeoutStartSec=25`；
  故意不写 `[Install]`，不随 multi-user 拉起）。
- 新增 `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/systemd/system/connman.service.d/10-dhd-wait-ready.conf`
  （`Wants=dhd-wait-ready.service`、`After=dhd-wait-ready.service`）。
- 根因：beta123 boot #6 内核日志显示 connmand 在 dhd `_dhd_register_if()` 注册 wlan0 窗口内
  `dhd_open` 触发 NULL pointer Oops（`dhd_get_pub -> wl_ext_autochannel -> ...`）；connmand
  卡死导致 Type=dbus 的 `connman.service` 永久阻塞 `Before=multi-user.target`，整条
  graphical→kodi 启动链卡住，手动重启后（boot #7 DHD 晚约 2s 完成注册）正常进桌面。
- 门禁：`scripts/smoke-test-dune` 新增 R287 门禁（脚本可执行/`sh -n`/live 立即通过、coming→live
  轮询、缺失超时 3 条仿真路径；unit 与 drop-in 关键字；文档断言）。
- 文档：`docs/fix/R287_dhd_connman_boot_race.md`。

## 构建要求

- 本修复只新增 device filesystem 里的 sh 脚本、systemd unit 与 drop-in，**不需要重新编译
  `kodi.bin`**，35 个 Kodi 补丁不变。
- `scripts/image` 对 `devices/Amlogic-ng/filesystem/*` 做 `cp -PR`，会复制
  `usr/lib/systemd/system/connman.service.d/10-dhd-wait-ready.conf`；请确认镜像内：
  - `/usr/lib/libreelec/dhd-wait-ready.sh` 存在且权限 0755；
  - `/usr/lib/systemd/system/dhd-wait-ready.service` 与
    `/usr/lib/systemd/system/connman.service.d/10-dhd-wait-ready.conf` 存在；
  - `systemctl show connman.service -p After` 包含 `dhd-wait-ready.service`。
- 与 R288（kodi.service ExecStop）、R283/R284/R285（皮肤）一起打包 beta124。

## 真机验收（beta124）

1. 刷机后先查看 `/storage/.kodi/temp/dhd-wait-ready.log`：本次启动应有 `OK: dhdpci
   initstate=live after ...ms; allow ConnMan start` 且时间早于 ConnMan 启动。
2. 连续多次重启设备（含升级后首次启动），每次 `/flash/boot-trace/boot-N.log` 应出现
   `DESKTOP REACHED`、`kodi_FAILED=no`；`dmesg` 不应再出现
   `Unable to handle kernel NULL pointer dereference` 与 `connmand` Oops 调用栈。
3. `journalctl -b -u connman -u dhd-wait-ready --no-pager` 确认 `dhd-wait-ready.service`
   在 `connman.service` 之前成功退出；`systemctl --failed` 0 项；`dune-selftest.sh --no-bundle`
   无 FAIL、无新增 WARN。
4. 若设备 `/storage/.config/system.d` 还留有 beta123 时期的 runtime 覆盖文件
   （`dhd-wait-ready.service`、`connman.service.d/10-dhd-wait-ready.conf`、`kodi.service.d/10-execstop-nonfatal.conf`），
   验收后删除并 `systemctl daemon-reload`，改由 beta124 镜像内 vendor 文件生效。
