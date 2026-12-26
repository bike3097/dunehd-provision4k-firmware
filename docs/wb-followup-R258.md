# R258 交接单（给 WB 构建 / 真机验收）：beta105 原厂固件内核与 DTS 对齐

## 1. 版本与范围

- 固件 tag：`1.0.1R1beta105`（`projects/Amlogic-ce/devices/Amlogic-ng/options`）
- 包版本：`dune-features 1.0.14`、`dune-selftest v6.6`；皮肤仍 `skin.bluray 2.0.0~rc175`；`dune-control 1.0.17`；Kodi 补丁仍 30 个（本轮到 131，无新增/删除）。
- 内核基线仍为 Amlogic 4.9.269（不整包升级 4.9.337）；设备内核补丁 10 → 13，media_modules 补丁仍 2 个。
- 本轮为源码修复，**未 WB 构建、未真机验收**；需要按正常流程干净解包全量构建并做真机回归。

## 2. 改动清单

| 路径 | 改动 |
|---|---|
| `projects/Amlogic-ce/devices/Amlogic-ng/patches/linux/linux-15-r258-vrtc-probe-fix.patch` | 新增，1641 B：`drivers/amlogic/vrtc/aml_vrtc.c` probe/remove 错误处理与回滚、空指针防护、未使用变量清理 |
| `projects/Amlogic-ce/devices/Amlogic-ng/patches/linux/linux-16-r258-tca6507-ctl-gpio.patch` | 新增，1319 B：`drivers/leds/leds-tca6507.c` 按 DTB `ctl_gpio` 拉高灯条使能脚（可选属性，兼容其它板） |
| `projects/Amlogic-ce/devices/Amlogic-ng/patches/linux/linux-17-r258-adc-keypad-remove-fix.patch` | 新增，455 B：`drivers/amlogic/input/keyboard/adc_keypad.c` remove 删除 unregister 后的重复 `input_free_device()`，避免解绑/重载 double-put |
| `3rdparty/bootloader/dts-source/sc2_s905x4_tencent_aurora_4pro.dts` | 新增 `rtc`（VRTC）、`adc_keypad`；`dwc3@fde00000` 加 `maximum-speed = "high-speed"`、`snps,dis_u2_susphy_quirk`；`tca6507@45` 加 `ctl_gpio = <0x16 0x28 0x00>` |
| `3rdparty/bootloader/sc2_s905x4_tencent_aurora4pro.dtb`、`3rdparty/bootloader/dtb.img` | 重编 DTB，87972 B，SHA256 `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`，两份字节一致 |
| `packages/addons/script/dune-features/package.mk` | 1.0.13 → 1.0.14 |
| `packages/addons/script/dune-features/scripts/dune-selftest.sh` | v6.5 → v6.6；新增 20r 只读检查（VRTC/ADC keypad/TCA6507 ctl_gpio/DWC3 high-speed、rtc0、input、LED） |
| `projects/Amlogic-ce/devices/Amlogic-ng/options` | `DUNE_RELEASE_TAG="1.0.1R1beta105"` |
| `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta105` | beta105 发布说明（R258 置顶，历史版本沿用 beta104） |
| `scripts/smoke-test-dune` | beta105 旧版断言同步；新增 R258 门禁块；设备内核补丁数 10→13；当前 DTB SHA 更新；selftest 20r 正负 mock |
| `README.md` | 同步 beta105 / R258 特性与链接 |
| `docs/fix/R258_kernel_firmware_sync.md`、`docs/fix/R258_checks_push_log.md` | 修复说明、门禁与推送记录 |

## 3. WB 构建检查点

1. 干净解包后确认 13 个 `patches/linux/*.patch` 全部 `patch -p1 --fuzz=0` 应用成功；重点确认新增 `linux-15-r258-vrtc-probe-fix.patch`、`linux-16-r258-tca6507-ctl-gpio.patch`、`linux-17-r258-adc-keypad-remove-fix.patch` 应用后：
   - `drivers/amlogic/vrtc/aml_vrtc.c` 包含 `if (!vinput_dev)`、`IS_ERR(vrtc)`、`rtc_device_unregister(vrtc)`；
   - `drivers/leds/leds-tca6507.c` 包含 `tca6507_probe_ctl_gpio`、`GPIOF_OUT_INIT_HIGH`；
   - `drivers/amlogic/input/keyboard/adc_keypad.c` 的 remove 中仅保留 `input_unregister_device(kp->input);`，不再有紧随其后的 `input_free_device(kp->input);`。
2. 内核全量 `Image modules` 构建成功，记录 `Image`/`modules.tar` 等 SHA256 与 `.ko` 数量；确认没有因本轮修改新增 warning/error。
3. 确认镜像内 `dtb.img` 与 `sc2_s905x4_tencent_aurora4pro.dtb` SHA256 为 `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`（87972 B），`/etc/release-notes` 首行为 beta105，`/etc/os-release` 含 `1.0.1R1beta105`，`dune-features` 1.0.14、`dune-selftest.sh` v6.6。
4. 回归 `scripts/lint.sh -v`、`scripts/smoke-test-dune`、`scripts/audit-extra-scope.sh`、`python3 -B scripts/check-r219-dtb.py --selftest`、`python3 scripts/verify-skin-clean.py`、`python3 scripts/skin_button_contract.py`；Kodi 30 补丁 `compile_check_all.sh` 不应受本轮影响（如流水线重跑应保持 0 fuzz）。

## 4. 真机验收单（beta105 刷机后）

| 项 | 命令/操作 | 通过标准 |
|---|---|---|
| VRTC 节点 | `ls /proc/device-tree/rtc; cat /sys/class/rtc/rtc0/name` | 存在 `rtc` 节点；`rtc0/name` 为 `aml_vrtc` |
| RTC 启动日志 | `dmesg \| grep -iE 'hctosys\|rtc0\|aml_vrtc'` | 无 `hctosys: unable to open rtc device`，无 `failed to register rtc device` |
| 关机时间/闹钟 | 设置一次闹钟/关机再上电 | 时间可由 VRTC 恢复（无网状态也可观察），重启后时间不回到 2020 |
| ADC 实体键 | `cat /proc/bus/input/devices`，按机身 vol-/vol+/power | 出现 `Name="adc_keypad"`，按键触发 keycode 114/115/116 |
| TCA6507 灯条 | `ls /sys/class/leds/`，调 `strip-blue/brightness`、trigger | `strip-blue`（及 red/green）存在，亮度/触发生效，灯条有输出；`dmesg` 无 tca6507 probe 失败 |
| DWC3 | 插 U 盘/键鼠，`dmesg \| grep -i dwc3` | 能枚举 USB 设备，无 `dr_mode forced to host` 或新的 probe 错误 |
| 自检 20r | `dune-selftest.sh` | 20r 四项 PASS；20n/20q、R257 KNOWN_NOISE 零命中/无回归 |
| 系统与播放回归 | 启动、海报墙、Emby/剧库播放、截屏、WiFi | 与原 beta104 基线一致，无新增 kernel error/warning |

## 5. 已知限制与风险

- 原厂 Android 私有 `/sys/class/tca6507_led/*` 接口未移植，CoreELEC 继续用标准 `/sys/class/leds/strip-*`；若用户态工具硬编码私有路径，需要另行适配（R236 已记录）。
- `adc_keypad` 是否触发取决于硬件 SARADC 通道 0 的实际电压落在 `key_val ± tolerance`（630/910/20 ± 40）；真机若个别键不识别，按 `dmesg`/sysfs 读数再校准，不应先怀疑驱动补丁。
- `snps,quirk-frame-length-adjustment` 原厂为空布尔，4.9 驱动按 u32 读取，本轮未加；若真机出现 frame length 相关异常，需同时核实驱动读取方式，不能只加空属性。
- 本仓库未包含 WB 构建产物；镜像 SHA256 由 WB 回填到 `docs/fix/R258_checks_push_log.md` / 构建回执。

## 6. 回滚

删除三个 R258 内核补丁，恢复 beta104 的 DTS/DTB（旧 DTB SHA256 `749912c18816469b587ca6d4c6e9c932cdd764d3bc4c8e0c1d2084fca94e4624`，87390 B），`options` 回到 `1.0.1R1beta104`，`dune-features` 1.0.13、`dune-selftest` v6.5；回退 smoke/README/release notes。回滚后 `rtc0` 仍不存在，`hctosys` 报错只是恢复到被 R257 降级隐藏的状态。