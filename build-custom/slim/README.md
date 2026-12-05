# CoreELEC Amlogic-ne 源码精简（仅腾讯极光4 Pro）

对 `CoreELEC-src/`（coreelec-21 分支，Kodi 21.2 / CoreELEC 21.3-Omega）的定制，目标：**编译出的固件只包含腾讯极光4 Pro (A4111 / S905X4-J) 的 DTS/DTB 与驱动**。

## 一、改动清单

| 文件 | 改动 | 目的 |
|------|------|------|
| `projects/Amlogic-ce/devices/Amlogic-ne/packages/linux/package.mk` | `post_patch()` 调用精简脚本；`pre_make_target()` 调用 config 精简；`makeinstall_target()` 只装目标 DTB | 集成项目 DTS、裁剪 DTS/DTB、关闭无用驱动 |
| `projects/Amlogic-ce/devices/Amlogic-ne/packages/linux/slim/amlogic-ne-slim.sh` | 新增 | 精简执行脚本（DTS 白名单过滤 + Makefile 裁剪） |
| `projects/Amlogic-ce/devices/Amlogic-ne/packages/linux/slim/sc2_s905x4_tencent_aurora4pro.dts` | 新增 | 项目自带 DTS 的自包含副本 |
| `projects/Amlogic-ce/devices/Amlogic-ne/bootloader/dtb.conf` | 清空 multidtb（原文件备份为 `.aurora-orig`） | 移除其他机型的多 DTB 组合 |
| `projects/Amlogic-ce/devices/Amlogic-ne/bootloader/subdevice_config.sh` | Generic 分支设默认 `DEVICE_DTB` | 镜像自动内置正确 DTB，无需手动放置 |

## 二、DTS 白名单（实测依赖链，共 12 个）

目标 DTS `sc2_s905x4_tencent_aurora4pro.dts` 通过 `#include "sc2_s905x4_ugoos_x4.dts"` 继承，递归依赖链如下（已通过逐层抓取 `#include` 确认）：

```
sc2_s905x4_tencent_aurora4pro.dts   ← 项目自带（新增）
└── sc2_s905x4_ugoos_x4.dts
    └── sc2_s905x4_ugoos_am7.dts
        ├── sc2_s905x4_ah212_linux.dts
        │   ├── meson-sc2.dtsi
        │   │   ├── meson-ir-map.dtsi
        │   │   └── mesong12a-bifrost.dtsi
        │   ├── mesonsc2_drm.dtsi
        │   └── partition_normal_linux.dtsi
        │       └── firmware_system.dtsi
        └── coreelec_sc2_common.dtsi
            └── coreelec_common.dtsi
```

**12 个白名单文件全部保留**，`arch/arm64/boot/dts/amlogic/` 下其余 `.dts/.dtsi` 在构建时删除。

## 三、驱动精简（关闭项 / 保留项）

**关闭**（蓝光机不需要）：
`CONFIG_DVB_CORE`、`CONFIG_DVB_USB`、`CONFIG_RTL8XXXU`、`CONFIG_USB_SERIAL`、`CONFIG_SND_USB`、`CONFIG_DVB_NET`、`CONFIG_DVB_STREAMING`

**保留**（核心功能）：
- `CONFIG_BRCMFMAC` / `CONFIG_CFG80211` / `CONFIG_MAC80211` — BCM43752 WiFi（PCIe）
- `CONFIG_PCIE_DW` / `CONFIG_PCIE_DW_HOST` — PCIe 控制器
- `CONFIG_DWMAC_MESON` / `CONFIG_MESON_GXL_PHY` — 千兆有线（内置 RGMII PHY）
- `CONFIG_PINCTRL_MESON_SC2` / `CONFIG_ARCH_MESON` — SC2 平台
- Amlogic 解码 / VPU / GPU / Dolby Vision 相关（内核原生支持）

## 四、DTB 引导路径

```
项目 DTS → 编译 → sc2_s905x4_tencent_aurora4pro.dtb
                    ↓ makeinstall 只装这个
              device_trees/sc2_s905x4_tencent_aurora4pro.dtb
                    ↓ subdevice_config.sh 设 DEVICE_DTB
              mkimage 复制为 /dtb.img（启动盘根目录）
                    ↓ U-Boot fatload dtb.img
              内核以极光4 Pro DTB 启动
```

其他盒子的 dtb 不在镜像里 → 即使刷入也无法用正确 DTB 启动（设备绑定的第一道锁）。

> 原厂 `dt.img`（252KB，从腾讯固件解包）备份在 `backup/tencent_firmware/partitions/dt.img`，
> 可作为 DTS 对照/回退。项目 DTS 基于 ugoos_x4 + 原厂 dt.img 配置修改。

## 五、复现步骤

```bash
# 1. 源码已浅克隆/下载到 CoreELEC-src/（coreelec-21 分支）
# 2. 上述改动已在源码树中完成（本目录是副本，便于版本管理）
# 3. 编译时改动自动生效：
cd CoreELEC-src
PROJECT=Amlogic DEVICE=Generic ARCH=aarch64 make image
```

## 六、验证

精简脚本已用模拟内核树测试：20 个 DTS → 9 个白名单文件，Makefile 的 `dtb-y` 只保留 `sc2_s905x4_tencent_aurora4pro.dtb`，config 精简脚本正确生成。所有 shell 脚本 `sh -n` 语法检查通过，dtb.conf XML 合法。

## 七、待实机验证（Phase 4/8）

- 项目 DTS 的 `&ethmac` 同时有 `internal_phy=<2>` 和 `phy-handle=<&external_phy>`，需实机确认网口是否为千兆
- dovi.ko vermagic（5.4.61-android11）与 CoreELEC 内核（5.4.210）小版本差异，需 insmod 验证
- 设备绑定 L1/L2/L3 门禁在 Phase 3 植入，本轮只做了 DTB 层的基础锁定
