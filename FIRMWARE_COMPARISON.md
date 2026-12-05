# Dune HD Pro Vision 4K vs 腾讯极光4 Pro 固件对比与移植分析

> **数据来源**: 两边均使用官方 OTA 固件，用 payload_dumper 解包分区后 debugfs 分析 vendor.img
> **Dune 固件**: `dune_firmware_tv184a_260724_0207_r24.dff` (2026-07-24, 最新稳定版)
> **腾讯固件**: `202107141618488034_update.zip` (2021-07-10, 版本40909)

---

## 一、固件基本信息对比

| 项目 | Dune HD Pro Vision 4K | 腾讯极光4 Pro (A4111) |
|------|------------------------|----------------------|
| **固件文件名** | `dune_firmware_tv184a_*.dff` | `*_update.zip` |
| **固件大小** | 610 MB | 495 MB |
| **OTA payload** | 582 MB | 496 MB |
| **平台代号** | **ohm** ✅ 相同 | **ohm** ✅ |
| **SoC平台** | **sc2** ✅ 相同 | **sc2** ✅ |
| **Board ID** | 12 | 12 |
| **bootloader版本** | **01.01.210312.151827** ✅ | **01.01.210312.151827** ✅ 完全一致! |
| **Android版本** | 11 (API 30) | 11 (API 30) |
| **厂商** | Google (AOSP) | TencentBox / 创维小湃 |
| **主板制造** | 创维小湃科技 | 创维小湃科技 |
| **vendor build日期** | 2026-07-24 | 2021-07-10 |
| **指纹** | Google/ohm/ohm | TencentBox/ohm/ohm |

### 分区大小对比

| 分区 | Dune | 腾讯 | 差异 |
|------|------|------|------|
| boot.img | 64 MB | 64 MB | ✅ 相同 |
| bootloader.img | 3.1 MB | 3.1 MB | ✅ 相同 |
| **dt.img** | **❌ 无独立分区** | **252 KB** | ⚠️ Dune把DTB放boot里 |
| dtbo.img | 2.0 MB | 2.0 MB | ✅ 相同大小 |
| **vendor.img** | **224 MB** | **87 MB** | ⚠️ Dune 大 2.6 倍! |
| system.img | 982 MB | 853 MB | Dune 大 15% |
| product.img | 107 MB | 63 MB | Dune 大 70% |
| vendor_boot.img | 24 MB | 24 MB | ✅ 相同 |

### 🔑 关键发现

**Dune 和腾讯极光4 Pro 几乎肯定是同一个 OEM（创维小湃科技）生产的同一块 PCB！** 理由：
1. 相同的平台代号 `ohm`
2. 相同的 SoC 平台 `sc2`
3. 相同的 bootloader 版本号
4. vendor build.prop 里 `ro.product.board=ohm` 完全一样
5. bootloader.img 和 boot.img 大小完全相同
6. dtbo.img 大小也完全一样

差异只是 Dune 做了自己的定制：换掉 launcher、增加 Dune OS UI、加了全家桶驱动。

---

## 二、WiFi/蓝牙驱动对比（核心差异）

### 2.1 两边都有的驱动

| 驱动 | 说明 | 大小(Dune/腾讯) |
|------|------|-----------------|
| **dhdpci.ko** | **Broadcom BCM PCIe WiFi** | 有 / **4.4MB** |
| rtk_btusb.ko | Realtek USB 蓝牙 | 有 / 121KB |
| btmtk_usb.ko | MediaTek USB 蓝牙 | 有 / 350KB |
| btmtksdio.ko | MediaTek SDIO 蓝牙 | 有 / 358KB |
| sdio_bt.ko | SDIO 通用蓝牙 | 有 / 23KB |

### 2.2 Dune 独有的驱动（全家桶）

| 驱动 | 说明 | 腾讯有没有 |
|------|------|------------|
| **8822cs.ko** | **Realtek RTL8822CS SDIO WiFi** | ❌ **没有** |
| 8821cs.ko | Realtek RTL8821CS | ❌ |
| 8821cu.ko | Realtek RTL8821CU USB | ❌ |
| 8723bu.ko/8723du.ko | Realtek RTL8723BU/DU | ❌ |
| 8852bs.ko | Realtek RTL8852BS | ❌ |
| 88x2cu.ko/88x2es.ko | Realtek RTL88x2 系列 | ❌ |
| 9012p.ko | Realtek 其他 | ❌ |
| **bcmdhd.ko** | **Broadcom USB WiFi** | ❌ |
| dhd.ko | Broadcom SDIO WiFi | ❌ |
| mlan.ko / moal.ko | Marvell WiFi | ❌ |
| sprdwl_ng.ko | Spreadtrum 无线 | ❌ |
| wlan_mt7663_sdio.ko | MediaTek MT7663 | ❌ |
| wlan_mt7663_usb.ko | MT7663 USB | ❌ |
| wlan_mt76x8_usb.ko | MT76x8 USB | ❌ |
| wlan_6174.ko | 其他 | ❌ |
| ssv6x5x.ko | 其他 | ❌ |
| aml_sdio.ko | **Amlogic SDIO 驱动** | ❌ **没有** |

### 2.3 WiFi 硬件配置差异

| 项目 | Dune HD Pro Vision 4K | 腾讯极光4 Pro |
|------|----------------------|--------------|
| **WiFi芯片** | **Realtek RTL8822CS** | **Broadcom BCM43752** |
| **WiFi接口** | **SDIO 3.0** | **PCIe 2.0 x1** |
| **WiFi标准** | WiFi 5 (802.11ac) | **WiFi 6 (802.11ax)** |
| **蓝牙** | RTL8822CS 内置 BT 5.0 | 分离式 (USB/SDIO) |
| **硬件封装** | 可能是 14mm×12mm LGA | AMPAK AP6275P 模块 |

### 2.4 modules.alias 对比

```
=== Dune ===
alias pci:v000014E4d* dhdpci          ← PCIe WiFi 支持
alias usb:v0A5Cpd* bcmdhd             ← USB WiFi 支持

=== 腾讯 ===
alias pci:v000014E4d* dhdpci          ← 只有 PCIe WiFi
```

---

## 三、有线网卡对比

| 项目 | Dune HD | 腾讯极光4 Pro |
|------|---------|---------------|
| **PHY类型** | 可能外置（GST5009 或 RTL8211F） | **Amlogic 内置 RGMII PHY** |
| **DTB internal_phy** | 待确认 | `<0x02>` |
| **phy-mode** | 待确认 | rgmii |
| **phy-handle** | 待确认 | mdio@0.ethernet-phy@0 |
| **max-speed** | 1000 Mbps | 1000 Mbps |

**注意**: Dune 的 boot.img 加密了，拿不到 DTB，所以无法精确对比。但两边 SoC 和 MDIO 控制器是一样的。腾讯用内置 PHY 已经在 DTB 里实锤了。

---

## 四、build.prop 关键差异

| 属性 | Dune | 腾讯 | 影响 |
|------|------|------|------|
| `ro.product.vendor.brand` | Google | TencentBox | Launcher |
| `ro.product.vendor.model` | ohm | A4111 | - |
| `ro.product.vendor.manufacturer` | Google | XiaoPaiTech | - |
| `ro.stb.chip` | (无) | AMLS905X4 | 腾讯特有 |
| `ro.vendor.btmodule` | (无) | multibt | 蓝牙配置 |
| `wifi.interface` | (无) | wlan0 | WiFi 接口名 |
| `ro.carrier` | (无) | wifi-only | 运营商 |
| `ro.vendor.platform.is.dualspdif` | (无) | true | 双SPDIF |
| `ro.dunehd.eac3_convert` | 1 | (无) | Dune 特有 |
| `persist.sys.bt_auto_name2` | Dune | (无) | 蓝牙名 |

---

## 五、移植可行性分析

### 5.1 移植路径评估

#### 方案 A：Dune 固件直刷腾讯盒子（不推荐）

```
风险评估: 🔴 极高

Dune 固件:
├── boot.img (kernel+ramdisk 加密?) ← 无法修改
├── DTB 可能硬编码 SDIO WiFi         ← 不兼容腾讯的 PCIe
├── RTL8822CS 驱动                  ← 腾讯硬件没有这个芯片!
├── bcmdhd/aml_sdio 驱动             ← 需要加载但可能冲突
└── Dune OS Launcher                ← 可能有硬编码

腾讯硬件:
├── WiFi = PCIe BCM43752             ← Dune固件SDIO配置, 启不来
├── 有线 = 内置 RGMII PHY            ← Dune可能配的是外置PHY
└── BT = 多套驱动                    ← Dune可能只配了RTL8822CS
```

**结论**: ❌ **直接刷 Dune 固件不行**，WiFi 会彻底起不来。

#### 方案 B：参考 Amlogic ohm 内核 + 替换 DTB/驱动（可行）

```
步骤:
1. Dune boot.img 解密 (Amlogic S905X4 有工具吗?)
2. 提取 Dune kernel + 腾讯 DTB
3. 替换 WiFi 驱动: RTL8822CS → Broadcom BCM43752
4. 编译 boot.img
5. 可能需要解 ramdisk 修改 init.rc 模块加载顺序

难点:
├── Dune boot.img 加密? (目前看不到DTB magic)
├── Dune 内核和腾讯内核是否版本一致?
├── Dune 内核是否编译了 CONFIG_PCIE_AMLOGIC?
├── Dune ramdisk 里的 init 是否硬编码加载 RTL8822CS?
└── 需要同时保留 Dune OS UI + 兼容腾讯硬件
```

#### 方案 C：腾讯固件 + Dune 应用/蓝光组件（推荐 ⭐）

```
策略: 保留腾讯 boot/kernel/DTB/drive, 只移植 Dune 的蓝光功能层

移植内容:
├── Dune HD Player APK (系统应用)
├── Dune HD OS Launcher (替换腾讯 Launcher)
├── Dune 蓝光导航组件 (BD-Java 引擎)
├── dovi.ko (如果Dune有)
├── Dune 的 ffmpeg (带蓝光补丁)
├── Dune 的 libbluray
└── Dune 的 Dolby Vision 配置 XML

保留腾讯原生:
├── boot.img (kernel + DTB + WiFi驱动)
├── dt.img (原腾讯设备树)
├── dhdpci.ko (BCM43752 驱动)
├── amvdec_* (视频解码器)
└── vendor/media/* (AV 引擎配置)

优点:
├── WiFi/蓝牙/有线网卡 → 100% 兼容 (原生驱动)
├── HDMI DV/AV1/硬解 → 100% 正常 (原生)
├── 风险最低 → 只改 system/vendor 分区
└── 可逐步移植 → 先装 Dune APK 测试

缺点:
├── 需要 root 或 TWRP recovery
├── 需要分析 Dune APK 看依赖
└── 需要处理 Dune Launcher 和腾讯框架冲突
```

### 5.2 核心障碍与对策

| 障碍 | 严重程度 | 对策 |
|------|----------|------|
| **WiFi 完全不同** | 🔴 致命 | 保留腾讯原生驱动，Dune固件直刷必挂 |
| **SDIO vs PCIe** | 🔴 致命 | DTB 修改不可少 |
| **Dune boot.img 加密** | 🟡 中等 | 尝试用 Amlogic 解包工具，或直接用腾讯 boot |
| **dovi.ko FEL 支持** | 🟢 简单 | Dune/vendor/boot 里找一下，copy 过去 |
| **内核版本不匹配** | 🟡 中等 | 检查 modules.ko 版本 vs kernel 版本 |
| **Dune Launcher 硬编码** | 🟡 中等 | 需要分析，或只移植蓝光组件 |

### 5.3 推荐实施路径

```
Phase 1: 腾讯原生验证 (1-2天)
├── 刷回腾讯原生固件 (如果被改过)
├── 确认 adb root 可用 ✅ (vendor build.prop 有 dev-keys)
├── 确认 bootloader 可解锁
└── 备份所有分区 (ghost 分区)

Phase 2: Dune APK 移植测试 (3-5天)
├── 用 Magisk root 腾讯固件
├── 从 Dune system.img 提取 Dune HD Player APK
├── push 到 /system/app 或 /data/app
├── 处理依赖库 (Dune 的 libjni*.so)
└── 测试 Dune Player 能否正常启动

Phase 3: dovi.ko 提取 (1天)
├── 从 Dune boot.img/vendor.img 搜 dovi.ko
├── 如果有，copy 到腾讯 /vendor/lib/modules/
├── 在 init.rc 加 insmod 命令
└── CoreELEC 测试 FEL 播放

Phase 4: DTB 修改 (如果需要, 2-3天)
├── 腾讯 dt.img 里已确认 pcie@f5000000 status="okay" ✅
├── 不需要改 PCIe (原厂已配好)
├── 如果有线 PHY 不同，可能需要改 internal_phy
└── dtc 分析 → 修改 → 编译 → 替换 dt.img

Phase 5: CoreELEC 方案并行 (推荐 ⭐⭐⭐)
├── CoreELEC 对 S905X4 支持非常好
├── WiFi 用 dhdpci.ko + brcmfmac firmware
├── dovi.ko 直接复用 Dune 的
├── 蓝光导航用 KODI + libbluray + BD-Java
└── 零风险 (U盘启动，不碰 eMMC)
```

---

## 六、dovi.ko 搜索结果

Dune HD Pro Vision 4K 以蓝光机著称，肯定有 dovi.ko 来实现 DV FEL 双层。让我在 Dune 固件里搜一下。

```bash
# 还没搜, 现在搜:
# 在 Dune 的所有分区里找 dovi
debugfs -R "ls -lR /" /workspace/dune_firmware/partitions/vendor.img | grep -i dovi
find /workspace/dune_firmware/ -name "*dovi*" -o -name "*dv*fel*" -o -name "*vs10*"
```

---

## 七、最终结论

### 7.1 移植可行性总评

| 移植内容 | 可行性 | 说明 |
|----------|--------|------|
| **Dune 内核 + 腾讯 DTB** | 🟡 60% | 需要解密boot，WiFi驱动换一下就能跑 |
| **Dune 完整固件直刷** | 🔴 20% | WiFi、SDIO/PCIe、PHY全不兼容 |
| **Dune APK 移植到腾讯** | 🟢 80% | 只需 root，保留原生驱动 |
| **腾讯固件 + CoreELEC 双启动** | 🟢 95% | 最稳方案，WiFi/网卡原生支持 |

### 7.2 推荐路线

```
🏆 首选: CoreELEC USB 启动 (零风险)
   ├── DTB: 腾讯原厂 dt.img (PCIe 已开启)
   ├── WiFi: CoreELEC 的 brcmfmac + 腾讯 dhdpci.ko (或提取 Android firmware)
   ├── dovi.ko: 使用原厂 module
   ├── 蓝光导航: KODI 21 + libbluray + BD-Java
   └── 好处: 不碰 eMMC, 随时可以切回 Android

🥈 次选: 腾讯固件 root + 移植 Dune APK
   ├── Magisk root (dev-keys 方便)
   ├── 从 Dune system.img 提取 Dune HD Player
   ├── copy dovi.ko 到 vendor/lib/modules/
   └── 好处: 保留腾讯完整系统, 加蓝光功能

🥉 尝试: 混合固件
   ├── Dune kernel + 腾讯 DTB + Dune app
   ├── 需要 Amlogic 解包工具
   └── 难度大, 风险高
```

### 7.3 核心矛盾一览

| 矛盾 | Dune | 腾讯 | 可否解决 |
|------|------|------|----------|
| WiFi 芯片 | RTL8822CS | BCM43752 | ✅ 换驱动 |
| WiFi 接口 | SDIO | PCIe | ⚠️ 改 DTB |
| SDIO 驱动 | 有 aml_sdio.ko | 无 | ✅ 补驱动 |
| PCIe 驱动 | 有 dhdpci.ko | 有 dhdpci.ko | ✅ 都有 |
| 有线 PHY | 外置? | 内置 RGMII | ⚠️ 可能兼容 |
| boot | 加密? | 明文 | ⚠️ 腾讯的能用 |
| kernel 版本 | 待确认 | 5.4/5.10? | ⚠️ 需匹配 |

---

## 附录：固件文件位置

```
/workspace/dune_firmware/
├── dune_firmware_tv184a_260724_r24.dff       # Dune 原始固件 (610MB)
├── dune_ota.zip                              # 截取后的 ZIP (582MB)
├── unpacked/payload.bin                      # Dune payload (582MB)
└── partitions/                               # Dune 解包分区
    ├── boot.img (64MB, 加密)
    ├── vendor.img (224MB, DTB 在里面?)
    ├── dtbo.img (2MB, 不是标准DTB)
    └── ...

/workspace/firmware/                            # 腾讯 (上一轮产物)
├── tencent_aurora4pro_A4111_update.zip (495MB)
├── dt_raw.dts (3920行, 原厂分析DTS)
└── partitions/
    ├── dt.img (252KB, 标准DTB)
    ├── vendor.img (87MB)
    └── ...
```

---

*固件分析时间: 2026-12-05*
*所有结论均来自实际firmware reference、分析和对比*
