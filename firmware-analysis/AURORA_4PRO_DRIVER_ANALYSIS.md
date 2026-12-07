# 腾讯极光 4Pro 原厂固件驱动逆向分析报告

> 生成时间：2026-12-06 12:30 GMT+8
> 分析对象：`202107141618488034_update.zip`（496 MB，A4111 原厂 OTA）
> 方法：payload.bin → 14 个分区镜像（已解包）→ debugfs 提取内核模块 / dtc 解析 DTB / strings 静态取证
> 合规：用户合法拥有的设备固件，分析目的为 CoreELEC 驱动兼容性适配（互操作/资产盘点），不涉破解或绕过授权
> 证据文件：`firmware-analysis/` 目录（DT 源码、build.prop、6 个驱动 .ko 共 5.2 MB）

---

## 一、设备身份确认（build.prop 铁证）

| 属性 | 值 | 含义 |
|---|---|---|
| `ro.product.vendor.model` | **A4111** | 腾讯极光 4Pro（6S 是 A4112） |
| `ro.product.vendor.brand` | TencentBox | 腾讯原厂 |
| `ro.product.vendor.manufacturer` | XiaoPaiTech | 小派代工 |
| `ro.board.platform` | **sc2** | Amlogic S905X4 平台 |
| `ro.stb.chip` | **AMLS905X4** | 芯片型号 |
| `ro.vendor.platform.support.dolbyvision` | true | 杜比视界支持 |
| `ro.carrier` | wifi-only | 无蜂窝 |
| `wifi.interface` | wlan0 | WiFi 接口 |
| `ro.vendor.btmodule` | **multibt** | 多蓝牙模块共存 |

内核版本（`sdio_bt.ko` vermagic）：**5.4.86 SMP preempt mod_unload modversions aarch64**，Android 11（clang 11.0.1）。

---

## 二、三大驱动分析结论

### 2.1 WiFi：博通 BCM43752A2（PCIe）

| 项目 | 证据 | 结论 |
|---|---|---|
| 驱动模块 | `vendor/lib/modules/dhdpci.ko`（4.3 MB） | 博通 `bcmdhd` 全宏驱动 |
| 源码路径（内嵌） | `../vendor/wifi_driver/broadcom/ap6xxx/bcmdhd.101.10.361.x/dhd_linux.c` | **Broadcom ap6xxx / bcmdhd 101.10.361.x** |
| 固件目录 | `vendor/etc/wifi/43752a2/` | 含 `fw_bcm43752a2_pcie_ag.bin`、`clm_bcm43752a2_pcie_ag.blob`、`config_bcm43752a2_pcie_ag.txt`、`nvram_ap6275p.txt` |
| 支持的芯片字符串 | `bcm43752a2_pcie_ag`、`bcm43752a1_pcie_ag`、`bcm43751a2_pcie_ag`、`ap6275hh3` 等 | 主用 **BCM43752A2** |
| PCI ID | 驱动 alias `pci:v000014E4d*sv*sd*bc02sc80i*` | 博通 vendor `0x14E4`（与 forbxy 插件的 `14e4:449d` 一致） |
| wpa_supplicant | `wpa_supplicant.conf` `ap_scan=1` | 标准 nl80211 驱动 |

**结论**：WiFi 是 **Broadcom BCM43752A2，PCIe 接口，博通 ap6xxx/bcmdhd 驱动**。这与 forbxy 插件中 4Pro 的 **AP6275P 版本**完全吻合——`nvram_ap6275p.txt` 就是铁证。BCM43752A2 与 AP6275P 是同一博通芯片家族的不同命名（BCM43752 = AP6275P 系列）。

> 重要：这说明你这台 A4111 是 **rev A/B/C 博通版本**，不是 rev D 的 RTL8852 版本。**P0 中只需吸收 AP6275P 分支，RTL8852 分支与你无关。**

### 2.2 蓝牙：博通 BCM4362A2（三合一 combo 的 BT 部分）

| 项目 | 证据 | 结论 |
|---|---|---|
| 固件 | `vendor/etc/bluetooth/BCM4362A2.hcd` | **BCM4362A2** 蓝牙固件 |
| HAL | `vendor/lib/libbt-vendor_bcm.so` | 内含 `BCM4362A2`、`BCM4359C0`、`BCM4354A2` 字符串，博通蓝牙 HAL |
| 内核模块 | `rtk_btusb.ko`（Realtek USB BT）、`btmtksdio.ko`/`btmtk_usb.ko`（联发科 BT）、`sdio_bt.ko` | 原厂 ROM 为多芯片通用固件，打包了多家 BT 驱动（multibt） |
| 自动配对 | `ro.vendor.autoconnectbt.macprefix=00:CD:FF`、`nameprefix=Amlogic_RC` | 遥控器蓝牙自动配对 |

**结论**：实际启用的是 **博通 BCM4362A2 蓝牙**（与 WiFi 同属博通 combo 芯片 BCM43752/AP6275P 的 BT 部分）。原厂固件里的 `rtk_btusb.ko`、`btmtk*`、`sdio_bt.ko` 是通用 ROM 为兼容其他机型打包的，**本机不使用**。这与 CoreELEC 侧的机制一致——CoreELEC 用 `brcmfmac_sdio-firmware-aml.service` 加载 `BCM4362A2.hcd`，forbxy 插件 README 也明确写"蓝牙由 80-brcmfmac_pci.rules 启动，加载 BCM4362A2.hcd"。

### 2.3 有线网卡：Amlogic SC2 内置 MAC + 片上 100M PHY（不是外接芯片！）

| 项目 | 证据 | 结论 |
|---|---|---|
| MAC 控制器 | DTB `ethernet@fdc00000`：`compatible = "amlogic,meson-axg-dwmac", "snps,dwmac-3.70a", "snps,dwmac"` | **Synopsys DWMAC 3.70a**，Amlogic meson 胶水层 |
| 接口 | `phy-mode = "rgmii"`、`amlogic,tx-delay-ns = <2>` | RGMII |
| PHY | `ethernet_phy@8`：`compatible = "ethernet-phy-id0180.3301"`，`reg = <8>`，`max-speed = <0x64>`(=100) | **Amlogic SC2 片上集成 PHY（Meson G12A Internal PHY）** |
| PHY 驱动 | Linux 内核 `drivers/net/phy/meson-gxl.c`，`PHY_ID_MATCH_EXACT(0x01803301)` → `"Meson G12A Internal PHY"` | 由 meson-gxl 驱动，非 Motorcomm/Realtek |
| 速度 | `max-speed = 100` + Linux 社区佐证 "It is a 100M PHY" | **只有 100M（百兆），不是千兆** |

**关键纠正**：`0180.3301` 不是外接 PHY 芯片（我一度怀疑 Motorcomm 裕太微，经查证 Linux 主线 motorcomm.c 无此 ID 后排除）。它是 **Amlogic S905X4(sc2) SoC 内部集成的百兆 PHY**，OUI `0x0180` 是 Amlogic 自定义 ID，由 `meson-gxl.c` 驱动。Linux 邮件列表和 CoreELEC 论坛（HK1 RBOX X4 同为 S905X4）均有 `PHY ID 01803301` = internal 100M PHY 的确证。

> 这意味着：4Pro 的网口是**百兆**的（受 SoC 内置 PHY 限制），固件里没有任何外接以太网 PHY 驱动（如 RTL8211F / YT8511 / Motorcomm）。CoreELEC 侧 `stmmac` + `meson-gxl` 已原生支持，无需额外适配。

---

## 三、对 P0 集成的直接影响

| 原假设 | 逆向结论 | 调整 |
|---|---|---|
| 需确认是博通还是 Realtek WiFi | **确认是博通 BCM43752A2 / AP6275P** | 只吸收 AP6275P 分支，忽略 RTL8852 分支 |
| 蓝牙需适配 Realtek | **确认是博通 BCM4362A2** | 沿用 CoreELEC 的 brcmfmac + BCM4362A2.hcd，无需 rtk_btusb |
| 有线网卡驱动型号未知 | **Amlogic 内置 DWMAC + 100M 片上 PHY** | CoreELEC 原生支持，无需任何额外驱动 |
| 需要双 DTB | 机型 A4111 + 博通版本，对应 `sc2_s905x4_tencent_aurora_4pro_ap6275p_ng` | 当前单 DTB 若 dt-id 匹配则可继续用；否则换 AP6275P 版 DTB |

**当前源码树状态**：`3rdparty/bootloader/dtb.img` 是单 DTB（文件名 `sc2_s905x4_tencent_aurora4pro.dtb`，87 KB），与插件的 `..._ap6275p_ng` dt-id 命名不同但可能功能等效。建议实机验证 `cat /proc/device-tree/coreelec-dt-id`，若 WiFi/蓝牙/灯条已正常则无需更换。

---

## 四、REA 技能使用情况说明

按用户要求调用了逆向技能（REA）。本次受限于环境：
- REA MCP 工具未在当前会话注册；
- `npx rea-agents@latest` 因 npm 镜像策略（`EALLOWREMOTE`，腾讯镜像拒绝 remote tarball）与 Node 版本不匹配（`^22.23.4` vs 当前 `v22.22.3`）无法安装。

因此改用等效的本地静态取证方法完成分析（debugfs 解 ext4 镜像 → 提取 .ko → strings/readelf 分析；dtc 解析 DTB → 提取 compatible/reg/max-speed；build.prop 交叉验证）。所有结论均基于可复现的文件证据，证据文件已保存供复核。若需 REA 图形化深度反编译（如 dhdpci.ko 函数级分析），需在环境允许时重装 REA 引擎后补充。

---

## 五、最终答案汇总

| 问题 | 答案 |
|---|---|
| WiFi 驱动型号 | **Broadcom BCM43752A2 / AP6275P**，驱动 `dhdpci.ko`（bcmdhd 101.10.361.x，ap6xxx），PCIe，PCI vendor 0x14E4 |
| 蓝牙驱动型号 | **Broadcom BCM4362A2**，固件 `BCM4362A2.hcd`，HAL `libbt-vendor_bcm.so`；原厂 ROM 打包的 rtk_btusb/btmtk 为通用兼容，本机不用 |
| 有线网卡驱动型号 | **Synopsys DWMAC 3.70a**（`amlogic,meson-axg-dwmac`）+ **Amlogic SC2 片上 100M PHY**（`meson-gxl.c`，PHY ID 01803301）。无外接 PHY 芯片，百兆网口 |
| 对 P0 的影响 | 只需博通 AP6275P 分支；蓝牙/有线网卡 CoreELEC 已原生支持，无需额外驱动 |
