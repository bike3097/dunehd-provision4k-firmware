# Tencent Aurora 4 Pro — 自研蓝光播放器项目

> 腾讯极光盒子 4 Pro (A4111, Amlogic S905X4-J / Meson SC2) 自研蓝光播放器固件  
> 支持 Dolby Vision FEL 双层、AV1 4K@60、HDMI 2.1 eARC

## 硬件

| 参数 | 值 |
|------|------|
| SoC | Amlogic S905X4-J (Meson SC2) |
| CPU | 4× Cortex-A55 @ 2.0 GHz |
| GPU | Mali-G31 MP2 |
| RAM | 4GB LPDDR4 |
| Flash | 64GB eMMC |
| WiFi | BCM43752 PCIe WiFi 6 |
| Ethernet | Amlogic 内置 RGMII PHY (MDIO 0) |

## 仓库结构

```
├── ARCHITECTURE.md          ⭐ 完整技术架构 (硬件规格 + DoVi FEL 数据流)
├── REAL_HW_INFO.md          真实硬件参数
├── FIRMWARE_COMPARISON.md   腾讯 vs Dune 对比
├── BLURAY_COREELEC_DEV.md   CoreELEC 蓝光机开发笔记
├── board/tencent/aurora4pro/
│   └── sc2_s905x4_tencent_aurora4pro.dts   ⭐ 自研 DTS
├── kernel/
│   ├── configs/aurora4pro_defconfig        ⭐ 自研内核 Kconfig
│   └── patches/
├── rootfs/init.d/
│   ├── 00-do-vi             dovi.ko 最先加载
│   ├── 10-media             VPU + amvdec
│   ├── 20-network           ETH + WiFi
│   └── 30-sysfs             /sys /proc
├── scripts/
│   ├── toolchain.sh         交叉工具链安装
│   ├── pack-all.sh          打包刷机包
│   ├── compile_dtb.sh       DTS → DTB 独立编译
│   ├── eval_cells.py        cpp 后 C 算术求值
│   └── expand_dts.py        #include 展开
├── build.sh                 主构建入口
└── Makefile
```

## 快速开始

```bash
# 1. 安装工具链
./scripts/toolchain.sh

# 2. 独立编译 DTB (无需完整内核)
bash scripts/compile_dtb.sh

# 3. 编译内核 + 模块
./build.sh kernel

# 4. 打包刷机包
./build.sh all
```

## 关键技术发现

Dune HD Pro Vision 4K (tv184a) 与腾讯极光 4 Pro (ohm) 共用同一套 Amlogic ohm 平台基础，bootloader 完全一致 (01.01.210312)。两者仅硬件选型不同（WiFi / PHY），内核代码库相同。

## 合规说明

本仓库仅包含自研代码（DTS、defconfig、init.d 脚本、构建脚本）和公开硬件规格文档。所有原厂二进制驱动 (.ko)、固件分区 (.img) 等 proprietary 内容不纳入版本控制。

---

基于 Amlogic S905X4-J (Meson SC2) · ohm 参考设计
