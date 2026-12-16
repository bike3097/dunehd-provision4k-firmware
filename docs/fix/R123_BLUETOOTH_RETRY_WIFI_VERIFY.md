# R123 蓝牙冷启动 hciattach 重试修复 + WiFi 真机核验

## 蓝牙问题复核

- [x] 真机初检：`brcmfmac_sdio-firmware-aml.service` 为 `failed`，`rfkill` 蓝牙为 Soft blocked；
  `hciattach /dev/ttyS1 bcm43xx` 冷启动偶发 `Failed to reset chip, command failure`，导致 `hci0` 缺失。
- [x] 手动排查：解除 rfkill 后执行 `hciattach -s 115200 /dev/ttyS1 bcm43xx 2000000` 成功，
  找到 `/etc/firmware/BCM4362A2.hcd` 并加载，说明硬件/HCD 正常，问题为冷启动时序偶发失败且服务无重试。
- [x] 修复 `brcmfmac_sdio-firmware-aml.service`：增加
  `Restart=on-failure` / `RestartSec=2` / `StartLimitIntervalSec=60` / `StartLimitBurst=6`，
  保留 `ExecStartPre=rfkill unblock bluetooth` 与 `ExecStopPost=rfkill block bluetooth`。
- [x] 运行时用新 unit 替换验证（`/run/systemd/system/brcmfmac_sdio-firmware-aml.service`，仅当前启动生效）：
  - 服务 `active (running)`，无失败单元；
  - `hci0: Type: Primary Bus: UART`，`BD Address: 10:2C:6B:FD:FA:0F`，`UP RUNNING`；
  - `Patch found: /etc/firmware/BCM4362A2.hcd`，`bluetoothctl show` 显示 `Powered: yes`；
  - `rfkill list bluetooth` 为 Soft blocked: no。

## 自检脚本配套修复

- [x] 4.9 内核没有 `/sys/class/bluetooth/hci0/address`，自检此前误报 MAC 为空；
  增加 `hcitool dev` 兜底读取 `hci0` BD Address，真机识别为 `MAC 10:2C:6B:FD:FA:0F`。
- [x] 将 WiFi 驱动查询速率时的无害日志 `CFG80211-ERROR) wl_cfg80211_get_station : Could not get rate (-23)`
  精确归入已知噪声，不掩盖真实错误/崩溃信号。
- [x] smoke-test 增加蓝牙重试、hcitool 兜底和 rate 噪声 3 条回归断言。

## WiFi 真机核验

- [x] `wlan0` 状态 `up`，MAC `10:2c:6b:fd:fa:0e`，IP `192.168.1.13/24`，默认路由经 `wlan0`。
- [x] connman 当前连接 `501-5G`（5GHz 信道 36 / 80MHz），关联 RSSI -58 dBm；
  dmesg 显示 `connection succeeded`。
- [x] 网关 `192.168.1.1` ping：2 发 2 收，0% 丢包，平均 4.4 ms。
- [x] 公网 `223.5.5.5` ping：2 发 2 收，0% 丢包，平均 16.4 ms；DNS `192.168.1.1`。
- [x] 配置层国家码 `CN`（ccode=CN / country_list=CN:CN/0）；运行时 regdom 读回 `00` 仍为观察项，不影响当前联网。
- [x] 结论：WiFi 驱动、关联、IP、路由、DNS、内外网连通均正常。

## 真机复测结果

- [x] 修复后运行 R123 自检：`PASS=55 WARN=0 FAIL=0`，`RC=0`。
- [x] hci0 存在 PASS、systemd failed 单元 PASS（无失败单元）、super 动态分区 PASS。
- [x] 注意：`/run` 下 unit 覆盖仅当前启动有效；需通过 WorkBuddy 增量编译把源码 unit 刷入固件后永久生效。

## 云端检测

- [x] `bash scripts/lint.sh -v`：`FAIL=0 SKIP=1`
- [x] `bash scripts/smoke-test-dune`：`PASS=215 FAIL=0 SKIP=104`
