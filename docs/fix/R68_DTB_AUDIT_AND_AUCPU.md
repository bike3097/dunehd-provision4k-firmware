# R68 · DTB 审计 + AUCPU `-2` 判定

日期：2026-12-14
对象：`sc2_s905x4_tencent_aurora4pro.dts`（R67 后的版本）、`aml_aucpu` 驱动。

## 一、DTB：0 个错误，96 条告警全是命名风格

用内核树（`CoreELEC/linux-amlogic` @ `amlogic-4.9-20`）自己编的 DTC 1.4.5 重编：

| 项 | 结果 |
|---|---|
| `cpp` 预处理 | 通过，无 error |
| `dtc -I dts -O dtb` | **exit 0，Error 0 / FATAL 0**，产物 70,402 B |
| 告警 | 96 条，全部为 `unit_address_vs_reg`(72)、`simple_bus_reg`(20)、`unit_address_format`(1)、`pci_bridge`(1) 及其派生(2) |

`pci_bridge` 那三条是 DTC 的规则盲区：它要求 PCI 控制器节点名必须是 `pci`/`pcie`，而
Amlogic 基树里叫 `pcieA@f5000000`。改名会把 sysfs 路径从 `f5000000.pcieA` 变成别的，
日志、脚本、自检里都在引用这个名字，**不动**。其余告警都是厂商 DT 的地址命名习惯，
不影响内核解析。

## 二、与原厂 `dt.img` 的逐项对照

| 子系统 | 原厂 DT | 我方 DTB | 判定 |
|---|---|---|---|
| 型号 | `sc2_s905x4_ah212` 系列 | `Tencent Aurora 4 Pro` / `sc2_s905x4_tencent_aurora4pro` | 一致 |
| eMMC `emmc@fe08c000` | okay | okay | 一致 |
| SD 槽 `sd@fe08a000` | disabled | disabled | 一致 |
| PCIe `pcieA@f5000000` | `reset-gpio=<GPIOX_3>` | `reset-gpio=<0x16 0x35 0x0>` | 一致（R67 修 label 后才真正生效） |
| WiFi 供电 | `aml_wifi.power_on-gpios=<56>` | `wifi.power_on_pin=<0x16 0x38>` | 一致（基树本来就有） |
| WiFi 中断 | — | `interrupt_pin=<GPIOX_7>` | 基树给定 |
| 以太网 | `internal_phy=0`、`enet_type=3`、`rst_pin=<GPIOZ_15, flags=0x7>` | 同前三项，`rst_pin=<GPIOZ_15, flags=0x1>` | **差异：少 OPEN_DRAIN 位**；有线千兆实测正常，不动 |
| MDIO/PHY | `mdio-multiplexer@28000` + `ethernet-phy@0` + `ethernet_phy@8 (0180.3301)` | 无 mdio-mux 节点，PHY 由驱动自动扫描 | 功能正常，不改 |
| 内存节点 | 无（u-boot 传 `/memory`） | 无 | 一致 |
| DV | `amdolby_vision` (sc2) | 有 | 一致 |
| AUCPU | 有 `aucpu` 节点 | 有 | 一致 |

**结论：DTB 没有必须修的项。** 唯一可选改动是以太网复位脚的 OPEN_DRAIN 位和 mdio PHY 节点，
但两者都不影响现有功能（有线千兆、DHCP、NAS 实测均正常），改了反而引入未知风险。

## 三、AUCPU `-2`：不是"缺文件"，是"来不及"

```
[    0.737186] aml_aucpu aucpu: Direct firmware load for aucpu_fw.bin failed with error -2
[    4.336xxx] kernel-overlays-setup: added firmware from /usr/lib/kernel-overlays/base/lib/firmware
```

`-2` = ENOENT。固件其实在镜像里：`/usr/lib/kernel-overlays/base/lib/firmware/aucpu_fw.bin`，
16,600 B，sha256 `73c7dfdc…3e33f`。问题是驱动 `CONFIG_AMLOGIC_AUCPU=y`，probe 发生在
0.737 s，而把固件铺进 `/run/kernel-overlays/firmware` 的 `kernel-overlays-setup` 到 4.336 s
才跑——`/lib/firmware` 那时是指向空目录的软链，所以 ENOENT 是必然的，**改 DTB 或把文件
放到 `/storage` 都救不了**。

## 四、能不能"正常加载"：能，但要换形态

| 做法 | 结果 | 代价 |
|---|---|---|
| 保持 `=y` | 永远 `-2`，改不了 | — |
| `CONFIG_AMLOGIC_AUCPU=m` + `/usr/lib/modules-load.d/aucpu.conf` | 固件就位后 `modprobe aml_aucpu`，走通 `request_firmware`，日志出现 `Amlogic Aucpu driver installed` | DSP 上电常驻，多一个运行期故障点，待机功耗可能上升 |
| `# CONFIG_AMLOGIC_AUCPU is not set` | 三行错误消失，DSP 不上电 | 无 |

依据（都来自源码/配置，不是推测）：

- `drivers/amlogic/dvb/aucpu/Kconfig`：`tristate`，`default m` → 可以编成模块；
- `Makefile`：`obj-$(CONFIG_AMLOGIC_AUCPU) += aml_aucpu.o` → 模块名 `aml_aucpu.ko`；
- 依赖 `AMLOGIC_MEDIA_CODEC_MM=y`（`linux.aarch64.conf:1337`），不阻碍 =m；
- 镜像配置 `linux.aarch64.conf:1671` 当前是 `CONFIG_AMLOGIC_AUCPU=y`；
- `modules-load.d` 机制在 CoreELEC 里已有（`amlvideodri.conf` 同款），
  `systemd-modules-load` 在 kernel-overlays 之后执行，时间窗对得上。

**功能收益为 0**：`aml_aucpu` 服务的是 DVB 音频 DSP，4 Pro 没有 tuner、CoreELEC 不开 DVB，
Kodi 软解/直通/DV 全绕开它。所以要么为了日志干净直接关掉，要么为了"形态正确"改 =m，
两条路对播放体验完全等价。

## 五、处置（已执行）

按"零收益优先"的口径，改配置而不是改驱动：

```
projects/Amlogic-ce/devices/Amlogic-ng/linux/linux.aarch64.conf
- CONFIG_AMLOGIC_AUCPU=y
+ # CONFIG_AMLOGIC_AUCPU is not set
```

不改 DTS：`aucpu` 节点留着无害（没有驱动绑定就不 probe），
`linux,dsp_fw` 是 `shared-dma-pool` 且 `reusable`，其它驱动可复用，不浪费 8 MiB。

改后预期：`aml_aucpu` 三行（`Direct firmware load ... -2` /
`load aucpu_fw.bin fail` / `load start_aucpu_fw fail`）整体消失；
自检 §6 会走"未见 aucpu_fw load fail"的 PASS 分支；§15 的已知噪声表里保留
aucpu 正则只为兼容旧镜像，不影响新镜像。
