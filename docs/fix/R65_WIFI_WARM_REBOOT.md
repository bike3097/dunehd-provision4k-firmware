# R65 WiFi 软重启后不启用：WL_REG_ON 从未被拉低

> **已被 R67 更正（2026-12-14）**：本文"DTS 补 `gpio_wl_reg_on`"的结论作废——
> 基树 label 是 `pcie_A`（`&pcie` 编译直接失败），且 `GPIOX_6` 已由 `aml_wifi`
> 独占，dhd 走 `BCMDHD_PLATDEV` 读 `pdev->dev.of_node`（PCI 设备为 NULL）也与属性无关。
> 现行方案见 `R67_WIFI_WARM_REBOOT_FIX.md`（`/dev/wifi_power` ioctl）。

一句话结论：**软重启后 wlan0 出不来，不是驱动版本、不是固件、也不是 DTB 匹配错，
而是 WiFi 模块的供电脚 WL_REG_ON 在整个开机过程里没有被拉低过一次**——芯片带着上一次
运行中的固件状态起来，dhd 的 `dhdpcie_probe_attach` 读到的是脏的共享内存结构，直接失败；
冷启动能好，是因为断电期间芯片真掉过电。

## 1. 日志证据（dune-logs-20261213_212344）

| 时间 | 现象 | 说明 |
|---|---|---|
| 0.512s | `aml_wifi wifi: [wifi_dev_probe] no interrupt pin` | 内核 aml-wifi 平台驱动在跑，但节点没给供电/中断脚 |
| 7.548s | `dhd_wlan_init_gpio: gpio_wl_reg_on=-1` + `======== PULL WL_REG_ON(-1) HIGH! ========` | GPIO 段整段空操作，宏里的 -1 就是"没有这个脚" |
| 29.914s | `dhdpcie_bus_attach: dhdpcie_probe_attach failed` → `dhdpcie_pci_probe: PCIe Enumeration failed` | 软重启后的第一次探测 |
| 35.850s / 36.070s | 同样失败，但每次都有 `PCI_PROBE ... vendor 0x14E4, device 0x449D(good PCI location)` | **链路在、枚举在、芯片不应答**，所以 rescan 三次全废 |
| 21:08 / 21:23 | `wlan0 present ... MAC=10:2c:6b:fd:fa:0e` | 这两次之前是冷启动，芯片重新上过电 |

结论：三次 `remove+rescan` 失败不是流程写错，而是**没有低电平脉冲，复位无从谈起**。

## 2. 驱动源码为什么不会自己复位（118.81 源码实证）

- `dhd_gpio.c` `dhd_wlan_set_power(adapter, on)`：
  `on` 时只做 `gpio_direction_output(gpio_wl_reg_on, 1)`；`off` 时才 `... 0`。
  **没有"先拉低再拉高"的序列**，pin 本来就是高，再写 1 等于没动作。
- `dhd_gpio.c:388` `dhd_wlan_request_gpio(gpio, FALSE, ...)` 只 `gpio_request`，不设方向，
  所以引脚初始电平完全由 bootloader/内核早期决定。
- `dhd_module_cleanup`（`dhd_linux.c:14992`）只 `dhd_bus_unregister` + `dhd_wifi_platform_unregister_drv`，
  **不调 set_power(FALSE)**；`RMMOD_POWER_DOWN_LATER` 在 `Makefile:288` 是注释掉的。
  → 卸载/重载模块也不会掉电，只是重新 attach 一次脏状态。
- `dhdpcie_pci_shutdown` 同样只停队列/关中断/停 RPM，不断电、不 devreset。

## 3. 改了什么

**DTS（`board/tencent/aurora4pro/…aurora4pro.dts` 与 `build-custom/slim/` 同名副本，两份同步）**

1. `&pcie` 增 `gpio_wl_reg_on = <&gpio GPIOX_6 GPIO_ACTIVE_HIGH>;`
   依据原厂 DT：`aml_wifi { power_on-gpios = <0x19 0x38 0x00> }`，`0x38=56=GPIOX_6`
   （同族 `reset-gpio=0x35=53=GPIOX_3`）。
2. 根节点增 `wifi { power_on-gpios = <&gpio GPIOX_6 GPIO_ACTIVE_HIGH>; }`
   让内核 aml-wifi 平台驱动在每次启动（含软重启）给模块做一次掉电/上电。
   不重复声明 `compatible`/`status`，避免与继承链里的同名属性冲突。

**`wifi-selfheal.sh`：失败路径改成四级阶梯（每级成功即退出）**

1. `PCIe FLR`：`echo 1 > /sys/bus/pci/devices/<BDF>/reset`
2. `PCIe 主机控制器 unbind/rebind`：PERST 重新拉低，链路重训 + 重新枚举
3. `rmmod + modprobe dhdpci`：重走 `_dhd_module_init` 的电源与 attach（配合 DTB 新脚）
4. 原有 `remove + rescan`（最多 3 次）

另外把 `dmesg | grep gpio_wl_reg_on=` 的结果写进自愈日志，作为"DTB 有没有生效"的判据。

## 4. 刷完后该看到什么

```sh
# 1) DTB 是否生效（关键判据）
dmesg | grep -E "Get GPIO from DTS|gpio_wl_reg_on="
#   期望：======== Get GPIO from DTS(pcieA@f5000000) ======== / gpio_wl_reg_on=56
#   仍是 -1  -> DTB 没编进去，或 of_node 不是 pcie 节点（见 §6）

# 2) 自愈是否跑了哪一级
cat /storage/.kodi/temp/wifi-selfheal.log
#   期望软重启后出现 OK: wlan0 appeared after stepN ...

# 3) 若两方抢同一个脚
dmesg | grep -i "gpio_request(56)"
#   出现 done failed -16 (EBUSY) -> 按 §6a 处理
```

## 5. 与"起播慢"的关系

无关。起播慢是 Kodi filecache 与 VFS 双重排队 + strm302 每次多一跳，见另一条线；
本项只解决"软重启后 WiFi 能不能起来"。

## 6. 还没确认的，以及两条后备

**未确认项**：内核 aml-wifi 驱动在 probe 时到底是"低→高脉冲"还是"只置高"，需要实机 dmesg 确认
（我们手上没有 NG 内核源码树）。若它只置高，DTB 这一半仍不足以复位，走后备 b。

**a) 两方抢脚（EBUSY）**

把 `&pcie` 里的 `gpio_wl_reg_on` 去掉，只留 `wifi.power_on-gpios`，让 aml-wifi 独占该脚，
dhd 回到 `-1` 的旧行为（不报错），复位交给 aml-wifi 做。

**b) 手工脉冲验证（不猜脚号）**

```sh
# 先确认脚号：只在驱动已 request 该脚时才会出现在 debugfs
cat /sys/kernel/debug/gpio | grep -i "WL_REG_ON"
# 形如 "gpio-56 (WL_REG_ON0)"，取 56

modprobe -r dhdpci
echo 56 > /sys/class/gpio/export
echo out > /sys/class/gpio/gpio56/direction
echo 0 > /sys/class/gpio/gpio56/value; sleep 0.2
echo 1 > /sys/class/gpio/gpio56/value; sleep 0.3
echo 56 > /sys/class/gpio/unexport
modprobe dhdpci
```

若这样能立刻把 wlan0 拉起来，就确认是供电脚问题，下一步把它做成开机单元
（比 `wifi-selfheal.sh` 的 15s 延迟更早跑，赶在模块自动加载之前），而不是塞在自愈里。

## 7. 回退

`git revert <本提交>` 即可；`wifi-selfheal.sh` 的四级阶梯是纯增量，旧的三次 rescan 在阶梯第 4 级仍保留。
