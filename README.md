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
├── DEVELOPMENT_PLAN.md      ⭐ 开发主控文档 (分阶段路线 + 设备绑定 + 验收标准)
├── OTHER_FUNCTIONS.md       ⭐ 功能架构与精简设计 (五层模块 + 保留/裁剪矩阵 + 死配置修复)
├── DTS_ANALYSIS.md          ⭐ DTS 对比与修复报告 (腾讯原厂 DTB ↔ CoreELEC DTS，逐节点核查)
├── BRAND_MENU_RESTORE.md    ⭐ 品牌改名与菜单 1:1 还原 (逆向 Dune 固件提取英中菜单文本)
├── FUNCTION_COMPARISON.md   ⭐ 功能对比文档 (腾讯原厂 ↔ Dune 蓝光机 ↔ 精简 CoreELEC)
├── BOUNDARY_RESOLUTION.md   ⭐ 已知边界处置报告 (B1-B9 闭环/实机预案)
├── VS10_ENGINE.md           ⭐ VS10 引擎移植与转换决策架构 (cpm 逆向 + 决策矩阵 + §7 CE-NO 兼容评估)
├── NG_MIGRATION.md          ⭐ 迁 CE-NG 4.9 方案 (dovi.ko 取证 + 加载链 + 迁移清单)
├── COMMUNITY_DTB.md         ⭐ 社区 DTB 取证部署 (4pro NG 修复WiFi/蓝牙/蓝灯, 型号验证+三项修复核验)
├── NG_DRIVER_SLIST.md       ⭐ NG 驱动白名单+功能裁剪 (66 模块分类/config 关53项/options 裁剪矩阵)
├── CoreELEC-cpm/            ⭐ 第三方 cpm CE-NG 源码 (cpm-code/CoreELEC master / 内核4.9, HEAD 976e9a6)
│                               + 配套 xbmc=cpm-code/xbmc commit b5b3eb1 (DV/VS10 fork, 构建时拉取)
├── device-guard/            ⭐ 设备绑定骨架 (schema/allowlist/指纹采集/L2L4 门禁/测试)
├── ARCHITECTURE.md          完整技术架构 (硬件规格 + DoVi FEL 数据流)
├── REAL_HW_INFO.md          真实硬件参数
├── FIRMWARE_COMPARISON.md   腾讯 vs Dune 对比
├── BLURAY_COREELEC_DEV.md   CoreELEC 蓝光机开发笔记 (硬件/驱动技术笔记)
├── backup/ne-custom-archive/ NE 源码独占定制存档 (options.ne.custom，源码已删，迁移参考用)
├── build-custom/slim/       内核驱动/功能精简脚本 (可复现)
├── build-custom/config/     精简版 options 备份
├── backup/tencent_firmware/ 腾讯极光4 Pro 原厂固件解包 (驱动白名单来源)
├── board/tencent/aurora4pro/
│   └── sc2_s905x4_tencent_aurora4pro.dts   ⭐ 自研 DTS
├── kernel/
│   ├── configs/aurora4pro_defconfig        ⭐ 自研内核 Kconfig
│   └── patches/
├── rootfs/init.d/
│   ├── 00-do-vi             DV 检测 (NE:内核原生 / NG:/storage/dovi.ko，见 NG_MIGRATION.md)
│   ├── 10-media             VPU + amvdec
│   ├── 20-network           ETH + WiFi
│   └── 30-sysfs             /sys /proc
├── scripts/
│   ├── toolchain.sh         交叉工具链安装
│   ├── pack-all.sh          打包刷机包
│   ├── compile_dtb.sh       DTS → DTB 独立编译
│   ├── eval_cells.py        cpp 后 C 算术求值
│   ├── expand_dts.py        #include 展开
│   ├── vs10-engine.sh       ⭐ VS10 转换决策引擎 (DV直通/转HDR10/转SDR/bypass)
│   └── tests/               device-guard + vs10-engine 单测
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

## CoreELEC 蓝光机定制（2026-12-05 新增）

基于 **CoreELEC 21.3-Omega / Kodi 21**，1:1 还原 Dune HD Pro Vision 4K 界面，减肥为纯蓝光播放器。

> **最终目标**：编译一套完整精简固件，**仅能在腾讯极光4 Pro (A4111) 上运行，其余盒子无法使用**（设备绑定）。
> **开发按阶段推进**：见 [DEVELOPMENT_PLAN.md](DEVELOPMENT_PLAN.md)（Phase 0~8，含设备绑定专项设计与验收标准）。

| 交付物 | 说明 |
|--------|------|
| `DEVELOPMENT_PLAN.md` | ⭐ 开发主控文档：分阶段路线、设备绑定（硬件锁）方案、验收标准 |
| `OTHER_FUNCTIONS.md` | ⭐ 功能架构与精简：五层模块划分、保留/裁剪矩阵、死配置修复、瘦身统计 |
| `DTS_ANALYSIS.md` | ⭐ DTS 对比修复：原厂 DTB 反编译、GPIO/PHY 逐项核对、编译验证证据 |
| `BRAND_MENU_RESTORE.md` | ⭐ 品牌改名与菜单还原：逆向 Dune 官方翻译表、Dune HD 品牌、英中双语菜单 |
| `device-guard/` | ⭐ 设备绑定骨架：指纹 schema / allowlist 模板 / 采集脚本 / L2L4 门禁 / 测试 |
| `BOUNDARY_RESOLUTION.md` | ⭐ 已知边界处置：B1 门禁误锁死/B2 dovi.ko/B3 BD-J 已修复 + B4-B8 实机预案 + B9 基线评估 |
| `VS10_ENGINE.md` | ⭐ VS10 引擎：cpm 源码逆向 + 决策矩阵 + §7 CE-NO 5.15 向下兼容评估 |
| `NG_MIGRATION.md` | ⭐ 迁 CE-NG 4.9：`dovi.ko` 取证（4.9.y/SC2/stb2.4）+ 迁移清单 + 6 阶段执行计划 |
| `scripts/vs10-engine.sh` | ⭐ VS10 决策引擎：按片源×电视能力自动 DV直通/转HDR10/转SDR/bypass，9/9 单测 |
| `CoreELEC-cpm/` | ⭐ 第三方 cpm 源码（cpm-code/CoreELEC master，内核4.9 + cpm-code/xbmc DV/VS10 fork）；`3rdparty/bootloader/dtb.img`=社区修复 DTB；NE 源码已删，定制存档于 `backup/ne-custom-archive/` |
| `COMMUNITY_DTB.md` / `backup/community_dtb/` | ⭐ 社区 DTB（4pro NG 修复 WiFi/蓝牙/蓝灯）：型号验证 + 原件/反编译 DTS + 部署路径 |
| `NG_DRIVER_SLIST.md` / `build-custom/slim/amlogic-ng-slim.sh` | ⭐ NG 驱动白名单 + 功能裁剪：原厂模块分类 + config 精简脚本（关53项/防死配置）+ options 裁剪矩阵 |
| `build-custom/slim/` | 源码精简说明：DTS/DTB 白名单、驱动裁剪（详见 `slim/README.md`）|
| `backup/tencent_firmware/` | 腾讯4 Pro 原厂固件 + 14 分区 + 原厂 dt.img（备用）|
| `skin.dunehd/` | DuneHD 仿制皮肤（主界面/海报墙/播放页/详情页），素材来自 Dune 官方固件 |
| `DEPLOY.md` | 一键部署指南（在盒子上运行 `scripts/deploy.sh`）|
| `CORELEC_BUILD.md` | 从源码构建定制镜像的完整方案 + `build-custom/` 补丁 |
| `boot_assets/` | Dune 风格开机画面（boot-logo-1080.bmp.gz / oemsplash.png）|
| `extra/` | 40 个白名单驱动（dovi.ko 等，不入库）；`_removed/` 归档 4 个裁剪驱动，见 `extra/README.md` |
| `backup/` | Dune 官方固件解包资源，`backup/README.md` 有清单 |

分阶段开发见 [DEVELOPMENT_PLAN.md](DEVELOPMENT_PLAN.md)，快速部署见 [DEPLOY.md](DEPLOY.md)，源码构建见 [CORELEC_BUILD.md](CORELEC_BUILD.md)。

## 关键技术发现

Dune HD Pro Vision 4K (tv184a) 与腾讯极光 4 Pro (ohm) 共用同一套 Amlogic ohm 平台基础，bootloader 完全一致 (01.01.210312)。两者仅硬件选型不同（WiFi / PHY），内核代码库相同。

Dune 的 `.aai` 私有图标格式已破解（8 字节头 + BGRA 像素），824 个图标可用 `scripts/aai2png.py` 无损转 PNG，供 Kodi 皮肤直接使用。

**dovi.ko 资源**（迁 CE-NG 4.9 用，见 `NG_MIGRATION.md`）：`backup/dovi/` 下三份 —— `dovi_s905x4_ce-ng.ko`（⭐ vermagic `4.9.y` / SC2 / stb2.4，符号与 Dune 原厂一致，**CE-NG 推荐**）、`dovi_s905x4_oem_5.4.61.ko`（Dune odm.img 原厂存档）、`dovi_tencent_a4pro.ko`（腾讯4Pro 专帖 NE 5.4 重编版）。部署位置：`/storage/dovi.ko`（CE-NG 引导层自动加载）。

## 合规说明

本仓库仅包含自研代码（DTS、defconfig、init.d 脚本、构建脚本）和公开硬件规格文档。所有原厂二进制驱动 (.ko)、固件分区 (.img) 等 proprietary 内容不纳入版本控制。

---

基于 Amlogic S905X4-J (Meson SC2) · ohm 参考设计
