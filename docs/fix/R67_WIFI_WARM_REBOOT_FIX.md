# R67 · WiFi 软重启修复（更正 R65 的错误结论）+ DTB 编译验证

日期：2026-12-14
范围：`board/tencent/aurora4pro/sc2_s905x4_tencent_aurora4pro.dts`、
`filesystem/usr/lib/libreelec/wifi-selfheal.sh`、新增 `wifi-power-cycle.py`、
`scripts/wifi-reset-ladder.sh`。
取代：`docs/fix/R65_WIFI_WARM_REBOOT.md` 中"DTB 补 gpio_wl_reg_on"的结论。

## 一、编译测试先暴露了 R65 的硬错误

本次在 VM 上补齐了真正的编译链：从 CoreELEC 内核树 `scripts/dtc` 的
`_shipped` lexer/parser 编出 dtc（DTC 1.4.5-gb1a60033），再从
`CoreELEC/linux-amlogic` 分支 `amlogic-4.9-20` 稀疏拉取
`arch/arm64/boot/dts/amlogic` 与 `include/`，对板级 DTS 做
`cpp -nostdinc -undef -D__DTS__` + `dtc -I dts -O dtb`。

第一次编译直接失败：

```
Error: ...dts:39.1-6 Label or path pcie not found
FATAL ERROR: Syntax error parsing input tree
```

基树里是 `pcie_A: pcieA@f5000000`（`mesonsc2.dtsi:1222`），根本没有 `pcie`
这个 label。也就是说 **R65 打进去的 DTS 改动从来没有被编进任何镜像**，
设备上跑的 DTB 与仓库源文件并不一致 —— 这解释了为什么改 DTB 一直"没效果"。

## 二、源码层面把"补属性"这条路彻底否掉

1. **脚已经被占。** 这条继承链的 `sc2_s905x4_ah212.dts:238` 本来就有：

   ```
   wifi {
       compatible = "amlogic, aml_wifi";
       interrupt_pin = <&gpio GPIOX_7 ACTIVE_HIGH>;
       power_on_pin  = <&gpio GPIOX_6 ACTIVE_HIGH>;   /* 0x38 = 56 */
   };
   ```

   `drivers/amlogic/wifi/wifi_dt.c` 的 `wifi_setup_dt()` 在 probe 时
   `gpio_request(power_on_pin, "sdio_wifi")` 并 `set_power(1)`。GPIO 56 从此
   归 aml_wifi 独占，dhd 再去 `gpio_request` 同号只会 `-EBUSY`。

2. **dhd 压根不读 DTB 里的这个属性。** `dhdpci.ko`（101.10.591.118.81）里
   `strings` 查不到任何 compatible 串，说明编译走的是 `BCMDHD_PLATDEV` 分支：

   ```c
   root_node = adapter->pdev->dev.of_node;   /* dhd_gpio.c:353 */
   ```

   PCI 设备下面没有 DT 子节点时该指针就是 NULL，于是
   `gpio_wl_reg_on = -1`，接着打印 `PULL WL_REG_ON(-1) HIGH!`（空操作）。
   所以 `-1` 的成因是"没有 of_node"，不是"DTB 少了一个属性"。

3. **aml_wifi 只置高、不脉冲。** `set_power()` 是
   `gpio_direction_output(pin, value)`，probe 时一次性拉高；冷启动时脚默认是低，
   等于天然有一次"低→高"，芯片被复位；软重启时脚一直是高，芯片带着上次的固件
   状态，于是 `dhdpcie_probe_attach` 必失败。

## 三、正解：厂商自己导出的硬复位入口

`wifi_dt.c` 注册了字符设备 `/dev/wifi_power`，ioctl：

| 命令 | 值 | 行为 |
|---|---|---|
| `WIFI_POWER_UP` | `_IO('m',3)` = `0x6d03` | `pci_remove()` → 供电低 200ms → 高 200ms → `pci_reinit()`（整条 PCIe 总线 rescan，最多 20 条） |
| `WIFI_POWER_DOWN` | `0x6d04` | 只掉电 |

`pci_remove()` 会把 BCM 设备连同它的父桥（`16c3:abcd`）一起摘掉，`pci_reinit()`
再全总线重扫 —— 这就是缺失的"低电平脉冲 + 链路重训 + 重新枚举"三件套，
完全是原厂留的复位通道，不用碰 sysfs、不用碰 DTB。

## 四、本次改动

1. **DTS 回到可编译状态**：`&pcie` → `&pcie_A`，保留 `reset-gpio = GPIOX_3`
   （与原厂 dt.img 一致），删掉 `gpio_wl_reg_on` 与 `wifi { power_on-gpios }`
   两处无效/冲突属性，并在原位留下原因说明。
2. **新增 `wifi-power-cycle.py`**（装到 `/usr/lib/libreelec/`）：调 `0x6d03`，
   支持 `--down / --check / --wait N`；退出码 0 成功、2 无 `/dev/wifi_power`、
   3 ioctl 失败，日志可据此分辨"设备不存在"还是"驱动拒绝"。
3. **`wifi-selfheal.sh` 阶梯从 4 级变 5 级**：step 0 = `/dev/wifi_power`
   电源硬复位（首选）；后面的 FLR / host rebind / 模块重载 / remove+rescan
   保持原样作为兜底。FAIL 文案与文档指向同步更新。
4. **`scripts/wifi-reset-ladder.sh`** 同样加 step 0（内联 python ioctl，
   不依赖已安装的 helper），`pulse` 模式降级为取证用。

## 五、编译与静态测试结果（全部在 VM 上跑）

| 项目 | 结果 |
|---|---|
| `cpp` 预处理 | 5645 行，无 error |
| `dtc -I dts -O dtb` | **exit 0，0 Error / 0 FATAL**，产物 70,402 B |
| DTB 反 dump 校验 | `pcieA@f5000000.reset-gpio = <0x16 0x35 0x0>`（GPIOX_3，与原厂 0x35 一致）；`wifi.power_on_pin = <0x16 0x38 0x0>`（GPIOX_6）；`gpio_wl_reg_on` / `power_on-gpios` 残留计数 0 |
| `sh -n` | `wifi-selfheal.sh`、`wifi-reset-ladder.sh` 均通过 |
| `python3 -m py_compile` | `wifi-power-cycle.py` 通过 |
| ioctl 常量推导 | `_IO('m',3)` = `0x6d03`，与头文件 `wifi_dt.c:105-107` 对齐 |
| 脚本行为 | 设备不存在→rc 2；普通文件→`Inappropriate ioctl for device`→rc 3；`--check`→rc 0 |

## 六、上机后的判据

软重启 → 等 40s → `sh /storage/wifi-reset-ladder.sh`，看：

```
step 0: /dev/wifi_power ioctl WIFI_POWER_UP(0x6d03)
    ioctl ok, power cycled + bus rescanned
OK: wlan0 已出现 (MAC=...)
```

同时 dmesg 应出现 `pci wifi reinit!` / `rescanning pci device`，以及
`dhdpcie_probe_attach` 成功、`Firmware up`。若 `step 0` 之后仍无 wlan0，
说明该方案不成立，再回落到 1–4 级并回报日志。

## 七、回滚

- DTS：`git checkout -- board/tencent/aurora4pro/` 与原 `build-custom/slim/` 副本。
- 运行时：`python3 wifi-power-cycle.py --down` 可单独掉电验证；脚本本身不改任何
  持久配置，删掉文件即回到原行为。
