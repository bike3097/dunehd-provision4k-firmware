# 腾讯极光4 Pro (A4111) 精简蓝光机开发文档

> **方案**: CoreELEC (Amlogic-ne, Kernel 5.4) + 原厂 dt.img + BCM43752 WiFi
> **目标**: 移除 OTA/Launcher/腾讯全家桶/流媒体 — 只保留蓝光播放核心功能
> **内核对齐**: 两边都是 Linux 5.4.x (TX=5.4.86, CE-NE=5.4.xx)
>
> **⚠️ 开发总纲以 [DEVELOPMENT_PLAN.md](DEVELOPMENT_PLAN.md) 为准**：本文是硬件/驱动技术笔记，按阶段执行的路线、设备绑定（硬件锁）方案、验收标准均在主控文档中。
> - **最终目标**：编译一套完整、可刷机、深度精简的固件
> - **硬约束**：固件**只能在腾讯极光4 Pro (A4111) 上运行，其余盒子无法使用**（设备绑定方案见主控文档第 1 节）

---

## 一、硬件与驱动映射（固件实锤）

### 1.1 SoC 能力矩阵

| 特性 | 腾讯极光4 Pro | 内核 | CoreELEC-NE 支持 | 备注 |
|------|---------------|------|-------------------|------|
| SoC | **S905X4-J** | Linux 5.4.86 | ✅ 5.4.x | DV licensed |
| AV1 硬解 | ✅ amvdec_av1.ko | 5.4 | ✅ | 4K@60fps |
| HEVC DV (VS10) | ✅ build.prop 确认 | 5.4 | ✅ | P5/P7 模式 |
| **DV FEL 双层** | ✅ dovi.ko (需use Amlogic driver module** | 关键! |
| Dolby MS12 | ✅ dolby_fw_dolbyms12 | 5.4 | 🟡 需移植 | Audio 处理 |
| DTS-HD/TrueHD | ✅ amvdec_* | 5.4 | ✅ 直通 | HDMI eARC |
| Mali-G31 GPU | ✅ mali.ko | 5.4 | ✅ | OpenGL ES 3.2 |

### 1.2 WiFi / 蓝牙

| 项目 | 真实配置 | CoreELEC 处理 |
|------|----------|----------------|
| WiFi 芯片 | Broadcom BCM43752 | dhdpci.ko (腾讯原生) |
| WiFi 接口 | PCIe 2.0 x1 | 已启用，无需改 DTB |
| WiFi 标准 | WiFi 6 (802.11ax) | 完整支持 |
| 蓝牙 | multibt (RTL+MTK 双驱动) | 自动识别 |
| **关键**: 原厂 DTB `pcie@f5000000 status="okay"` | ✅ 已开启 | **不需要 fdtput!** |

### 1.3 有线网卡

| 项目 | 真实配置 | CoreELEC 处理 |
|------|----------|----------------|
| 类型 | Amlogic **内置 RGMII PHY** (非外置) | 直接支持 |
| DTB | `internal_phy = <0x02>` | 用原厂 dt.img |
| 模式 | RGMII, 1000 Mbps | 千兆自协商 |
| TX delay | 2 ns | DTB 已配 |

### 1.4 DTB 选型（核心决策）

| DTB | 说明 | 推荐度 |
|-----|------|--------|
| **原厂 dt.img** | ✅ 精确匹配 WiFi(PCIe BCM43752)/Eth(内置PHY)/PCIe已启 | ⭐⭐⭐⭐⭐ |
| `sc2_s905x4_sei_smb_280` | Dune Box R 4K/Homatics, 可能用SDIO WiFi | ⚠️ WiFi不通 |
| `sc2_s905x4_ugoos_x4` | 通用, 可能PCIe但无内置PHY | ⚠️ |
| `sc2_s905x4_4g_1gbit` | 通用 | ⚠️ |

**结论**: 用**腾讯原厂 dt.img**（252KB），CoreELEC 不自带，但可以手动替换！

---

## 二、固件资源对比（哪些要、哪些不要）

### 2.1 保留（蓝光机核心）

| 模块 | 来源 | 大小 | 用途 |
|------|------|------|------|
| **dt.img** | TX partitions | 252KB | 精确硬件匹配 |
| **dhdpci.ko** | TX vendor/lib/modules | 4.4MB | Broadcom PCIe WiFi |
| amvdec_av1/avc/h265/vp9/etc | TX vendor/lib/modules | ~2.5MB | AV 硬解 |
| mali.ko | TX vendor/lib/modules | 854KB | GPU |
| vpu.ko | TX vendor/lib/modules | 116KB | 显示引擎 |
| **dovi.ko** | Dune/TX vendor (搜一下) | ~1.5MB | DV FEL 处理 |
| firmware.ko | TX vendor/lib/modules | 44KB | 固件加载器 |
| aml_chcon.ko | TX vendor/lib/modules | 10KB | Selinux 绕过 |

### 2.2 抛弃（蓝光机不需要）

| 模块 | 说明 |
|------|------|
| **8822cs/8821cs/8723bu/... 全家桶** | Dune 独有的 RTL WiFi 驱动 |
| **bcmdhd.ko / dhd.ko / aml_sdio.ko** | SDIO WiFi 驱动，极光4 Pro 用 PCIe |
| **mlan.ko / moal.ko** | Marvell WiFi |
| **sprdwl_ng.ko / sprdbt_tty.ko** | Spreadtrum 无线 |
| **wlan_mt7663_* / wlan_mt76x8_* / wlan_6174.ko** | MediaTek WiFi |
| **uwe5621_bsp_sdio.ko** | UWE5621 SDIO WiFi |
| **ssv6x5x.ko** | Silead WiFi |
| **vlsicomm.ko** | VLSI 通信 |
| **8189es/88x2cu/9012p/...** | Dune 额外 RTL USB WiFi |
| 腾讯 Launcher | Launcher 应用 |
| 腾讯 OTA | 升级组件 |
| amvenc_multi.ko | 编码（播放器不需要） |
| jpegenc.ko | JPEG 编码 |
| dvb_demux.ko / aml_hardware_dmx.ko | DVB 数字电视 |
| ci.ko | CAM 卡接口 |
| encoder.ko | 编码通用 |
| stream_input.ko | 流媒体输入 |

### 2.3 移植清单（从 Dune 拿）

| 资源 | 用途 | 在哪 |
|------|------|------|
| **dovi.ko** | DV FEL 双层必须 | Dune boot/vendor (搜) |
| **Dune HD Player** | 蓝光导航 UI | Dune system/app |
| **BD-Java** | 蓝光菜单 | Dune system |
| **Dune libbluray 补丁** | 蓝光原盘增强 | Dune lib |
| **Dolby MS12 配置** | 音频处理 | Dune odm |

---

## 三、CoreELEC 精简方案实施步骤

### Step 1: 准备 CoreELEC Amlogic-ne

```bash
# 下载 CoreELEC 21/22 Amlogic-ne (Kernel 5.4)
# https://coreelec.org/download/ -> Generic -> Amlogic-ne.aarch64

# 写入 U 盘/SD卡
dd if=CoreELEC-Amlogic-ne.aarch64-*.img of=/dev/sdX bs=4M
```

### Step 2: 替换 DTB（关键！）

```bash
# CoreELEC 启动后，/flash 分区可写
mount -o rw,remount /flash

# 用腾讯原厂 dt.img 替换
cp dt.img /flash/dtb.img
# 或者: dtc -I dtb -O dtb -o /flash/dtb.img dt_raw.dts

# 验证
fdtdump /flash/dtb.img | grep -A5 "pcie"
# 应该看到: status = "okay"
```

### Step 3: WiFi 驱动注入

```bash
# 从腾讯 firmware use Amlogic driver module
# 腾讯没有放 brcmfmac firmware，CoreELEC 需要
# 方案 A: 用 CoreELEC 自带的 brcmfmac + 从 OpenWrt 或 Android 提取 firmware

# /flash/user-update.sh 实现:
cat > /flash/user-update.sh << 'EOF'
#!/bin/sh
mount -o rw,remount /flash

# 1. 放 dhdpci.ko
cp /flash/extra/dhdpci.ko /tmp/dhdpci.ko

# 2. 启用 WiFi (如果需要额外配置)
# 原厂 DTB PCIe 已是 okay，无需 fdtput

# 3. load driver at boot
echo "insmod /tmp/dhdpci.ko" >> /flash/autostart.sh

sync
reboot
EOF
chmod +x /flash/user-update.sh
```

### Step 4: use Amlogic driver module（DV FEL）

```bash
# 搜索 Dune HD 固件里的 dovi
# (boot 加密了，但可能在 vendor/bootloader/system 里)
# 方法 1: 从 CoreELEC Forum CE-NG DV Thread 下载
# 方法 2: 用腾讯 Android 原生的 dovi.ko (如果有)
# 方法 3: 用 Dune HD Android 升级包的 boot.img (老版本可能未加密)

# 放置位置
mkdir -p /flash/extra
cp dovi.ko /flash/extra/dovi.ko

# 在 user-update.sh 或 autostart.sh 加载
echo "insmod /flash/extra/dovi.ko" >> /flash/autostart.sh
```

### Step 5: 精简 CoreELEC 功能

```
移除模块 (Add-ons):
├── 腾讯视频/爱奇艺/优酷/斗鱼 → 全部移除 (蓝光机不要流媒体)
├── DVB-S/C/T tuner 模块       → 移除 (极光4 Pro 没有 tuner)
├── PVR IPTV Simple Client     → 可选保留
├── Emby/Jellyfin 客户端      → 可选保留
└── Retroplayer (游戏模拟)    → 移除 (不玩游戏)

保留核心:
├── KODI 视频播放器 (video)
├── 蓝光原盘播放 (libbluray + BD-Java)
├── SMB/NFS/SFTP 网络文件系统
├── Dolby Vision 引擎 (AML + dovi.ko)
├── DTS-HD/TrueHD 直通
├── 字幕支持 (PGS/VOB/ASS/SRT)
├── 章节/音轨切换
└── CEC HDMI 控制

禁用系统服务:
├── bluetooth.service (如果不用无线遥控)
├── wpa_supplicant (暂时保留，WiFi 需要)
├── sshd (按需)
└── cron.timer
```

---

## 四、DTB 关键配置速查（原厂实锤）

### 4.1 PCIe (WiFi) — 已启用，不用动

```dts
pcie@f5000000 {
    status = "okay";          // 原厂已开启!
    num-lanes = <0x01>;
    reset-gpio = <0x19 0x35 0x00>;
    // Broadcom BCM43752 会枚举成 PCIe 设备
};
sdio@fe088000 { status = "disabled"; };  // SDIO WiFi 已禁用
```

### 4.2 有线网卡 — 内置 RGMII PHY

```dts
ethernet@fdc00000 {
    phy-mode = "rgmii";
    internal_phy = <0x02>;    // ← 内置 RGMII PHY
    phy-handle = <0x3a>;
    amlogic,tx-delay-ns = <0x02>;
    
    mdio-mux@28000 {
        mdio@0 {             // ← 内置 PHY 在 MDIO 0
            ethernet-phy@0 {
                reg = <0x00>;
                max-speed = <0x3e8>;  // 1000 Mbps
            };
        };
        mdio@1 {             // ← 备用通道, 有 RTL8201 (100M)
            ethernet_phy@8 {
                compatible = "ethernet-phy-id0180.3301";
                reg = <0x08>;
                max-speed = <0x64>;
            };
        };
    };
};
```

### 4.3 内核 OPP 频率

| 频率 | 电压 | 状态 |
|------|------|------|
| 2.016 GHz | 900 μV | 满频 |
| 1.908 GHz | 880 μV | |
| 1.8 GHz | 860 μV | |
| 1.5 GHz | 830 μV | |
| 1.2 GHz | 790 μV | |
| 1.0 GHz | 770 μV | |
| 500 MHz | 730 μV | 节能 |

---

## 五、dovi.ko 提取攻略

### 5.1 从 CoreELEC Forum 下载（最简单）

```
Forum: CE-NG Dolby Vision (+FEL) for DV-licensed SOCs
地址: https://discourse.coreelec.org/t/ce-ng-dolby-vision-fel-for-dv-licensed-socs-s905x2-s922x-z-s905x4/50953

搜索 "s905x4 dovi.ko" 或 "dovi sc2"
帖子里有人分享:
- CE-NG (Kernel 4.9) 版本: 老方案, 需要用户提供
- CE-NE (Kernel 5.4) 版本: 直接复用 Android 原生 dovi.ko ← 推荐!
```

### 5.2 使用原厂 module

```
Dune HD 早期 firmware 可能用明文 boot.img (非加密)
找 2023-2024 版本, 版本号更低的可能没加密

或者直接use OpenWrt or Buildroot:
# Dune HD Homatics Box R 4K Plus OTA
# 解包后在 /system/lib64/modules/ 下找 dovi.ko
```

### 5.3 验证 dovi.ko 是否匹配内核

```bash
# CoreELEC 上
uname -r  # 应该是 5.4.xx

# 检查 dovi.ko 版本
modinfo /flash/extra/dovi.ko 2>/dev/null || strings dovi.ko | grep -i "kernel\|version"

# 加载测试
insmod dovi.ko
dmesg | grep -i dovi
# 成功会看到: dovi: Dolby Vision driver loaded
```

---

## 六、移除无用功能清单

### 6.1 系统层面

| 移除项 | 原功能 | 理由 |
|--------|--------|------|
| 腾讯 Launcher | 安卓桌面 | CoreELEC 用 KODI |
| OTA 升级 | 腾讯远程升级 | CoreELEC 自带 |
| Tencent Video | 流媒体 APP | 蓝光机不用 |
| QQ/微信/斗鱼 | 通讯/直播 | 蓝光机不用 |
| Google Play | 应用商店 | 精简系统 |
| Android TV 框架 | Live Channels | 没有 tuner |
| DVB tuner 驱动 | dvb_demux, ci, aml_hardware_dmx | 极光4 Pro 无 tuner |
| 编码驱动 | amvenc_multi, jpegenc, encoder | 播放器不编码 |
| aml_sdio.ko | SDIO host | WiFi 走 PCIe |

### 6.2 Dune HD 全家桶驱动（全部删除）

```
8822cs.ko       8821cs.ko       8723bu.ko       8723du.ko
8821cu.ko       8852bs.ko       88x2cu.ko       88x2es.ko
9012p.ko        8189es.ko       8189xu.ko
bcmdhd.ko       dhd.ko          aml_sdio.ko
mlan.ko         moal.ko
sprdwl_ng.ko    sprdbt_tty.ko
wlan_mt7663_sdio.ko   wlan_mt7663_usb.ko
wlan_mt7663_usb_prealloc.ko   wlan_mt76x8_usb.ko
wlan_6174.ko    ssv6x5x.ko      uwe5621_bsp_sdio.ko
vlsicomm.ko
```

### 6.3 保留（含来源）

```
/flash/
├── dtb.img              ← 腾讯原厂 dt.img
├── dhdpci.ko            ← 腾讯 vendor/lib/modules/
├── dovi.ko              ← Dune/Forum 下载
├── autostart.sh         ← insmod 脚本
├── user-update.sh       ← 首次启动配置
└── CoreELEC (系统文件)
```

---

## 七、启动顺序与自动配置

### 7.1 autostart.sh（首次启动自动运行）

```bash
#!/bin/sh
# /flash/autostart.sh

echo "=== 极光4 Pro 蓝光机启动 ==="

# 1. 加载 WiFi 驱动 (如果 CoreELEC 没识别)
if ! lsmod | grep -q dhdpci; then
    insmod /flash/dhdpci.ko
    sleep 2
fi

# 2. 加载 Dolby Vision FEL 驱动
if [ -f /flash/dovi.ko ]; then
    insmod /flash/dovi.ko 2>/dev/null
    dmesg | tail -5 | grep -i dovi
fi

# 3. 配置网络 (如果需要)
# connmanctl enable wifi
# connmanctl connect wifi_XXXX

# 4. 设置 HDMI CEC
# echo 1 > /sys/class/aml_hdmitx/cec_enable

echo "=== 系统就绪 ==="
```

### 7.2 user-update.sh（固件升级后保留）

```bash
#!/bin/sh
# /flash/user-update.sh
# 每次 CoreELEC 升级后自动运行

mount -o rw,remount /flash

# 确保 dt.img 正确 (dt.img 不会被 CE 升级覆盖)
# dt.img 是腾讯原厂，不会变

# 确保 WiFi driver 文件存在
if [ ! -f /flash/dhdpci.ko ]; then
    echo "需要从腾讯固件use Amlogic driver module"
fi

sync
```

---

## 八、故障排查速查

| 现象 | 可能原因 | 排查命令 | 解决 |
|------|----------|----------|------|
| 黑屏 | HDMI/EDID/DRM | `echo 1792 > /sys/class/drm/card0-HDMI-A-1/modes` | 换 KODI 显示设置 |
| WiFi 起不来 | driver 没 load | `lsmod \| grep -i dhd` | insmod /flash/dhdpci.ko |
| WiFi 有驱动无 SSID | firmware 缺失 | `dmesg \| grep -i firmware` | 补 brcmfmac firmware |
| 有线网卡不通 | PHY 配置 | `mdio-tool read 0x00` | 原厂 dt.img 应该 OK |
| 千兆变百兆 | RGMII delay | `ethtool eth0` | DTB tx-delay-ns 改 2 |
| DV 不显示 FEL | dovi.ko 没 load | `dmesg \| grep -i dovi` | 换匹配内核的 dovi.ko |
| BD-Java 菜单不显示 | 缺 Java | `apt-get install openjdk-17-jre` | CoreELEC 仓库 |
| 4K 60fps 卡顿 | 解码没开 | KODI 设置→播放器→AML | 启用硬解码 |
| HDMI eARC 无声 | CEC/eARC 设置 | 功放选 HDMI eARC 模式 | KODI 设置 |

---

## 九、固件文件索引

```
/workspace/firmware/                              # 腾讯极光4 Pro firmware reference
├── tencent_aurora4pro_A4111_update.zip          # 原始 OTA (495MB)
├── partitions/
│   ├── dt.img            ← ★ 核心：原厂设备树 (252KB)
│   ├── dtbo.img           设备树 overlay (2MB)
│   ├── boot.img           加密，不可直接用
│   ├── bootloader.img     3.1MB
│   ├── vendor.img         87MB (含所有驱动)
│   │   └── lib/modules/
│   │       ├── dhdpci.ko  ← ★ 提取 WiFi 驱动
│   │       ├── amvdec_*   ← ★ AV 硬解驱动
│   │       ├── mali.ko    ← ★ GPU
│   │       └── vpu.ko
│   └── ...
└── dt_raw.dts                                ← ★ 原厂 DTB 分析 (3920行)

/workspace/dune_firmware/                       # Dune HD Pro Vision 4K firmware reference
├── dune_firmware_tv184a_260724_r24.dff         原始 (610MB)
├── partitions/
│   ├── boot.img           加密
│   ├── vendor.img         224MB (全家桶驱动)
│   └── ...
└── unpacked/
```

---

## 十、开发路线图

> **本节为历史简版。完整、权威的分阶段路线（含设备绑定 Phase 3、完整固件编译 Phase 7、实机验收 Phase 8）以 [DEVELOPMENT_PLAN.md](DEVELOPMENT_PLAN.md) 为准。** 下方旧 Phase 1~4 仅作技术要点速查。

### （旧）Phase 1: CoreELEC USB 启动验证（1天）

```
✅ 下载 CoreELEC 21 Amlogic-ne
✅ 写入 U 盘
✅ 替换 dtb.img 为原厂 dt.img
✅ 首次启动测试
✅ HDMI 输出 → 4K@60Hz OK?
✅ 有线网卡 → ethtool eth0, link speed 1000?
✅ USB → 读蓝光原盘?
```

### （旧）Phase 2: WiFi 适配（2天）

```
✅ 从腾讯 firmware use Amlogic driver module
✅ 找 brcmfmac firmware (OpenWrt/CoreELEC 仓库)
✅ autostart.sh insmod
✅ wlan0 出现?
✅ SSID 扫描正常?
✅ WPA2 连接?
```

### （旧）Phase 3: DV FEL + 蓝光导航（3天）

```
✅ 下载 dovi.ko (CE Forum)
✅ autostart.sh insmod
✅ FEL 测试视频播放?
✅ 蓝光 ISO 播放?
✅ BD-Java 菜单?
✅ DTS-HD/TrueHD 直通?
```

### （旧）Phase 4: 精简与固化（2天）

```
✅ KODI 移除流媒体/游戏/ tuner 插件
✅ autostart.sh 固化所有 insmod
✅ 制作一键配置包
✅ 备份 flash 分区
✅ 烧写 eMMC (可选)
```

---

## 附录 A: 内核版本确认

```
=== 腾讯极光4 Pro (原厂) ===
Linux version 5.4.86 (autobuildpublish@sky1728)
Android (6443078 based on r383902) clang 11.0.1
#1 SMP PREEMPT Sat Jul 10 17:18:38 HKT 2021

=== Dune HD Pro Vision 4K ===
Linux version 5.4.125 (build@build3)
Android (6443078 based on r383902) clang 11.0.1
#1 SMP PREEMPT Fri Jul 24 17:21:44 UTC 2026

=== CoreELEC-NE ===
Linux version 5.4.xxx (Amlogic NE 分支)
→ 和 Android 同大版本! dovi.ko 直接兼容!

=== CoreELEC-NG ===
Linux version 4.9.xxx (老分支)
→ dovi.ko 不能直接用 Android 的
→ 官方说 -ng 分支 "End-of-Life"
→ 有 NG 专属的 dovi.ko 但需要用户提供
→ 不推荐!
```

---

*文档基于腾讯官方固件 A4111 (2021-07) 和 Dune HD TV184a (2026-07) 实测提取*
*所有 DTB/Driver 配置均来自实际固件分析*
*更新时间: 2026-12-05*
