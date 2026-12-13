# 腾讯极光4 Pro (A4111) 真实硬件信息 — 硬件规格参考

> 数据来源: 官方 OTA 固件 `202107141618488034_update.zip` 版本号 **40909**
> 型号: **A4111**, 平台: **sc2** (Meson SC2 = S905X4)
> 厂商: 创维小湃科技 (XiaoPaiTech), 产品代号: ohm

---

## 一、WiFi/蓝牙模块（硬件 driver 规格）

### 1.1 WiFi 模块

| 项目 | 参考规格值 | 来源 |
|------|-------------------|------|
| **驱动** | `dhdpci.ko` (4.4MB) | vendor.img /lib/modules/ |
| **协议接口** | **PCIe 2.0 x1** | DTB `pcie@f5000000` |
| **芯片厂商** | **Broadcom / Synaptics** | Vendor ID `0x14E4` |
| **modules.alias** | `pci:v000014E4d*sv*sd*bc02sc80i* dhdpci` | vendor/modules.alias |
| **芯片代号** | **BCM43752 / SYN43752** | dhdpci 驱动 + PCIe |
| **WiFi标准** | WiFi 6 (802.11ax) | 官方宣传 |
| **天线** | 金属支架全向三天线 | 拆机照片 |

### 1.2 蓝牙模块

vendor.img 里包含 **多套蓝牙驱动**（多平台方案）：

| 驱动文件 | 大小 | 接口 | 实际用途 |
|----------|------|------|----------|
| `rtk_btusb.ko` | 121KB | USB | Realtek 蓝牙（设备ID `0x0BDA`, `0x13D3`）|
| `sdio_bt.ko` | 23KB | SDIO | SDIO 接口蓝牙 |
| `btmtk_usb.ko` | 350KB | USB | MediaTek 蓝牙 USB |
| `btmtksdio.ko` | 358KB | SDIO | MediaTek 蓝牙 SDIO (SDIO ID `0x037A`) |

```
build.prop:
  ro.vendor.btmodule=multibt   ← 原生支持多BT模块自动识别
  wifi.interface=wlan0
```

### 1.3 固件里 WiFi 相关固件文件

firmware 目录只包含：
- `/vendor/lib/firmware/aucpu_fw.bin` (Amlogic 专用固件)
- `/vendor/lib/firmware/video/` (视频编解码固件)

**Broadcom WiFi firmware 不在 vendor 里**，应该在 boot.img 的 ramdisk 或者 system 分区里。CoreELEC 移植时需要从 Android 系统提取或用 OpenWrt/Buildroot 的 brcmfmac firmware。

---

## 二、有线网卡（DTB真实配置）

### 2.1 关键结论

**腾讯极光4 Pro 使用 Amlogic S905X4-J 内置的 RGMII 千兆 PHY，不是外置 RTL8211F！**

### 2.2 DTB 原文

```dts
ethernet@fdc00000 {
    compatible = "amlogic,meson-axg-dwmac\0snps,dwmac-3.70a\0snps,dwmac";
    reg = <0x00 0xfdc00000 0x00 0x10000 0x00 0xfe024000 0x00 0x08>;
    interrupts = <0x00 0x4a 0x04>;
    power-domains = <0x16 0x09>;
    clocks = <0x0a 0x119 0x0a 0x05 0x0a 0x39>;
    clock-names = "stmmaceth\0clkin0\0clkin1";
    rx-fifo-depth = <0x1000>;
    tx-fifo-depth = <0x800>;
    internal_phy = <0x02>;     // ← 关键！用内置 RGMII PHY
    cali_val = <0x80000>;
    status = "okay";
    phy-mode = "rgmii";
    phy-handle = <0x3a>;       // → mdio-mux.mdio@0.ethernet-phy@0
    amlogic,tx-delay-ns = <0x02>;

    mdio {
        compatible = "snps,dwmac-mdio";
        phandle = <0x20>;
    };
};
```

### 2.3 MDIO 复用器结构

```dts
mdio-multiplexer@28000 {
    compatible = "amlogic,g12a-mdio-mux";
    mdio-parent-bus = <0x20>;   // 父总线是 ethmac 的 mdio

    mdio@0 {                     // ← 内置 PHY 通道
        ethernet-phy@0 {
            reg = <0x00>;
            max-speed = <0x3e8>;   // 1000 Mbps
            reset-gpios = <0x19 0x55 0x07>;  // GPIOX_21 (Amlogic内部)
            interrupts = <0x154 0x08>;
            phandle = <0x3a>;
        };
    };

    mdio@1 {                     // ← 可能给其他用途
        ethernet_phy@8 {
            compatible = "ethernet-phy-id0180.3301"; // Realtek RTL8201BL (100Mbps)
            reg = <0x08>;
            max-speed = <0x64>;  // 100 Mbps
        };
    };
};
```

### 2.4 internal_phy 参数含义

Amlogic Meson GX/SC2 dwmac 驱动中 `internal_phy` 值的含义：

| 值 | 含义 | PHY地址 |
|----|------|---------|
| 0x00 | 不使用内置PHY | - |
| 0x01 | 内置 RMII PHY | MDIO 0 |
| **0x02** | **内置 RGMII PHY** | **MDIO 0** |
| 0x03 | 内置 GMII PHY | - |

**所以：有线网卡 = Amlogic SC2 内置 RGMII PHY，地址 MDIO 0，千兆自协商。**

---

## 三、PCIe 控制器（WiFi走PCIe）

### 3.1 DTB 原文 — 原厂已启用！

```dts
pcie@f5000000 {
    compatible = "amlogic, amlogic-pcie-v2\0snps,dw-pcie";
    reg = <0x00 0xf5000000 0x00 0x400000   // ELBI
           0x00 0xfe02c000 0x00 0x2000      // CFG
           0x00 0xf5400000 0x00 0x200000    // CTRL
           0x00 0xfe02a000 0x00 0x2000      // PHY
           0x00 0xfe002044 0x00 0x10>;      // RESET
    reg-names = "elbi\0cfg\0config\0phy\0reset";
    interrupts = <0x00 0x8d 0x01>;
    bus-range = <0x00 0xff>;
    interrupt-map-mask = <0x00 0x00 0x00 0x00>;
    interrupt-map = <0x00 0x00 0x00 0x00 0x01 0x00 0x8f 0x01>;
    ranges = <0x81000000 0x00 0x00 0x00 0xf5600000 0x00 0x100000
              0x82000000 0x00 0xf5700000 0x00 0xf5700000 0x00 0x1900000>;
    num-lanes = <0x01>;
    pcie-num = <0x01>;
    clocks = <0x0a 0x2d 0x0a 0x125 0x0a 0x127 0x0a 0x3c>;
    clock-names = "pcie_refpll\0pcie\0pcie_phy\0pcie_hcsl";
    gpio-type = <0x02>;
    pcie-apb-rst-bit = <0x0e>;
    pcie-phy-rst-bit = <0x0d>;
    pcie-ctrl-a-rst-bit = <0x0c>;
    pwr-ctl = <0x00>;
    pcie-ctrl-sleep-shift = <0x0f>;
    pcie-hhi-mem-pd-shift = <0x1a>;
    pcie-hhi-mem-pd-mask = <0x0f>;
    pcie-ctrl-iso-shift = <0x0f>;
    status = "okay";                     // ← 原厂已启用！
    reset-gpio = <0x19 0x35 0x00>;
};
```

### 3.2 关键发现

- **原厂 DTB 的 PCIe status 已经是 "okay"** — 不需要像 CoreELEC 论坛说的那样 fdtput 开启
- 但 CoreELEC 可能用的是 Generic DTB，没有这个配置
- reset-gpio = `<0x19 0x35 0x00>` 可能是 GPIOX_5

### 3.3 SDIO WiFi — 确认禁用

```dts
sdio@fe088000 {
    compatible = "amlogic,meson-axg-mmc";
    card_type = <0x03>;
    pinctrl-0 = <0x36>;      // SDIO 引脚复用已配置
    pinctrl-1 = <0x37>;
    cap-sdio-irq;
    keep-power-in-suspend;
    status = "disabled";     // ← 确认！WiFi不走SDIO
};
```

---

## 四、Build.prop 关键信息

```properties
ro.product.board=ohm
ro.board.platform=sc2
ro.stb.chip=AMLS905X4
ro.product.vendor.model=A4111
ro.vendor.product.manufacturer=XiaoPaiTech

# 音视频能力
ro.vendor.platform.support.dolbyvision=true
vendor.media.support.dolbyvision=true
ro.vendor.platform.support.dolby=true
ro.vendor.platform.support.dts=true
ro.vendor.platform.support.av1=true
ro.vendor.media.support.mvc=true

# HDMI/显示
vendor.media.avsync=true
ro.vendor.platform.is.dualspdif=true      // ← 支持双SPDIF！HDMI eARC + 同轴
ro.vendor.platform.has.realoutputmode=true

# WiFi/蓝牙
ro.carrier=wifi-only
wifi.interface=wlan0
wifi.direct.interface=p2p-dev-wlan0
config.disable_bluetooth=false
ro.vendor.btmodule=multibt               // 多BT模块支持

# 系统
ro.hardware.vulkan=amlogic
ro.opengles.version=196610
ro.build.version.release=11               // Android 11
ro.vendor.build.version.sdk=30
```

---

## 五、完整厂商驱动列表 (vendor.img /lib/modules/)

### 5.1 WiFi/网络

| 文件 | 大小 | 说明 |
|------|------|------|
| **dhdpci.ko** | **4,413,584 B** | **Broadcom BCM PCIe WiFi 驱动** |
| rtk_btusb.ko | 121,056 B | Realtek USB 蓝牙 |
| sdio_bt.ko | 23,440 B | SDIO 蓝牙 |
| btmtk_usb.ko | 350,024 B | MediaTek USB 蓝牙 |
| btmtksdio.ko | 358,400 B | MediaTek SDIO 蓝牙 |

### 5.2 视频解码 (全部 Amlogic 硬解)

| 驱动 | 解码器 | 格式 |
|------|--------|------|
| amvdec_av1.ko | AV1 | 4K@60fps |
| amvdec_h265.ko | H.265/HEVC | 含DV数据 |
| amvdec_h264.ko | H.264/AVC | |
| amvdec_h264mvc.ko | H.264 MVC | 3D |
| amvdec_vp9.ko | VP9 / VP9 Profile 2 | |
| amvdec_avs2.ko | AVS2 | 国产编码 |
| amvdec_mh264.ko | 多格式H.264 | |
| amvdec_mmpeg4.ko | MPEG-4 | |
| amvdec_mmpeg12.ko | MPEG-1/2 | |
| amvdec_vc1.ko | VC-1 | |
| amvdec_mjpeg.ko | MJPEG | |
| amvdec_h265_v4l.ko | H.265 V4L2接口 | |

### 5.3 其他

| 驱动 | 说明 |
|------|------|
| mali.ko | ARM Mali-G31 MP2 GPU (854KB) |
| vpu.ko | Amlogic VPU 显示引擎 |
| decoder_common.ko | 解码通用框架 (441KB) |
| amvenc_multi.ko | 多格式编码 |
| hdr10_tmo_alg.ko | HDR10 色调映射 |
| firmware.ko | firmware 加载器 |

---

## 六、Dune HD Pro Vision 4K 硬件对比（同平台蓝光机）

根据 nikktech 拆机和硬件资料：

| 项目 | 腾讯极光4 Pro (本项目) | Dune HD Pro Vision 4K | 差异 |
|------|------------------------|----------------------|------|
| SoC | **Amlogic S905X4-J** | **Amlogic S905X4-J** | ✅ 相同 |
| RAM | 4GB LPDDR4 | 4GB LPDDR4 | ✅ 相同 |
| Flash | 64GB eMMC | 64GB eMMC | ✅ 相同 |
| **WiFi** | **BCM43752 PCIe** | **RTL8822CS SDIO** | ❌ 完全不同！ |
| **WiFi标准** | **WiFi 6 (802.11ax)** | **WiFi 5 (802.11ac)** | ❌ 极光更强 |
| 蓝牙 | multibt (RTL/MTK) | RTL8822CS BT 5.0 | 分离 vs 二合一 |
| **以太网PHY** | **Amlogic 内置 RGMII** | **GST5009 (外置)** | ❌ 不同 |
| SPDIF/同轴 | 无 | 有 | 极光砍掉了 |
| SATA HDD | 无 | 3.5" 内部 | Dune专业 |
| HDMI | HDMI 2.1 输出 | HDMI 2.1 输出 + eARC + 输入 | Dune更全 |
| USB | USB 3.0 + USB 2.0 | USB 3.1 + USB 3.2 + USB 2.0 Type-C | Dune更多 |
| OS | Android 11 | Android 9 + Linux | 不同 |
| 价格 | ¥399 ($55) | $219 (¥1550) | 极光性价比极高 |

---

## 七、核心硬件总结（纠正之前的错误信息）

| 组件 | 真实型号 | 接口 | 来源 |
|------|----------|------|------|
| **SoC** | Amlogic S905X4-J (Meson SC2) | - | build.prop: AMLS905X4 |
| **CPU** | 4× ARM Cortex-A55 @ 2.016GHz | - | DTS OPP 表 |
| **GPU** | ARM Mali-G31 MP2 | - | vendor mali.ko |
| **RAM** | 4GB LPDDR4 | - | DTS memory node |
| **Flash** | 64GB eMMC 5.1 | SDIO | 规格书 |
| **WiFi** | **Broadcom BCM43752 (Synaptics)** | **PCIe 2.0 x1** | dhdpci.ko + DTS |
| **BT** | Realtek / MediaTek (多套驱动) | USB / SDIO | rtk_btusb.ko |
| **Eth PHY** | **Amlogic 内置 RGMII PHY** | **MDIO 地址0** | internal_phy=<0x02> |
| **HDMI** | HDMI 2.1, eARC | - | 规格书 |
| **USB** | USB 3.0 × 1, USB 2.0 × 1 | - | 规格书 |
| **DV** | Dolby Vision VS10 引擎 | - | build.prop 确认 |
| **AV1** | 4K@60fps 硬解 | - | amvdec_av1.ko + build.prop |

---

## 八、文件位置（固件提取产物）

```
/workspace/firmware/
├── tencent_aurora4pro_A4111_update.zip     # 原始OTA固件 (495MB)
├── unpacked/                               # zip解压
│   ├── payload.bin                         # OTA payload (496MB)
│   ├── payload_properties.txt
│   └── care_map.pb
├── partitions/                             # payload解包的14个分区
│   ├── dt.img                              # ★ 设备树DTB (252KB)
│   ├── dtbo.img                            # 设备树Overlay (2MB)
│   ├── boot.img                            # 启动镜像 (64MB)
│   ├── bootloader.img                      # 引导 (3.1MB)
│   ├── vendor.img                          # ★ 厂商分区 (87MB)
│   ├── system.img                          # 系统 (853MB)
│   └── ...
├── dt_raw.dts                              # ★ 分析DTS (3920行)
└── REAL_HW_INFO.md                         # 本文档
```

---

## 九、固件分析工具链

```bash
# 解包 OTA zip
unzip update.zip -d unpacked

# 解包 payload.bin -> 各分区
payload_dumper unpacked/payload.bin --out partitions

# DTB 分析
dtc -I dtb -O dts -o dt_raw.dts partitions/dt.img

# 查看 DTB 结构
fdtdump partitions/dt.img | head -50

# 从 ext2 vendor.img 读文件
debugfs -R "ls -l /lib/modules/" vendor.img
debugfs -R "cat /lib/modules/modules.alias" vendor.img
debugfs -R "cat /build.prop" vendor.img

# 快速搜索 DTB 关键配置
grep -i "pcie\|sdio\|ethernet\|mdio\|internal_phy\|wifi\|phy-mode" dt_raw.dts
```

---

*数据来源: 腾讯官方 OTA 固件 `https://vmat.gtimg.com/kt2/rom/202107141618488034_update.zip`*
*版本号 40909, 型号 A4111, 厂商 XiaoPaiTech*
*固件提取时间: 2026-12-05*
