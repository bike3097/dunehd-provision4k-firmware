# R21 真机问题修复报告：WiFi 驱动恢复 + Skin Shortcuts 只读写入

**版本**：260724_0207_r24-R21　**日期**：2026-12-08
**平台**：Amlogic-ng / S905X4-J / Linux 4.9.269 / Kodi 21.3 Omega
**性质**：基于真机三份日志（dmesg / CoreELEC Debug 包 / kodi.log+kodi.old.log）的系统化定位与修复

---

## 一、修复总览

| 问题 | 现象 | 根因 | 修复 | 验证 |
|---|---|---|---|---|
| **WiFi 不可用** |  PCIe 芯片识别但 wlan0 从未出现 | 真驱动 `dhdpci.ko` 从未编进镜像 | 恢复 `ap6xxx-aml` 包并启用 | 驱动/固件/alias 全 PASS |
| **Skin Shortcuts 报错** | 每次开机弹窗、主菜单构建失败 | 脚本写只读 squashfs 皮肤目录 | 符号链接重定向到可写区 | 镜像回读 PASS |
| AUCPU load fail | 启动日志 `error -2` | 0.745s 早期时序告警 | **不改**（无害，见第四节） | 声卡 5 设备枚举正常 |

---

## 二、WiFi 失效：根因与修复（核心）

### 2.1 证据链（真机 + 源码双证，逐层排除）

| 层级 | 证据 | 结论 |
|---|---|---|
| 硬件 | PCI 总线 `0000:01:00.0 vendor=0x14e4 device=0x449d class=0x028000` | 芯片 BCM43752A2/AP6275P 被正确枚举，硬件 OK |
| PCIe | dmesg `amlogic-pcie-v2 f5000000.pcieA: link up` | PCIe 链路建立 OK |
| 内核框架 | dmesg `bcmdhd_init_wlan_mem 101.10.361.10 prealloc ok` | 仅为 8MB DMA 预留（`CONFIG_AMLOGIC_WIFI=y`），**不是驱动在跑** |
| 驱动 | 整份 Debug 日志 `wlan0`、`dhdpci`、固件加载记录**零出现** | 没有驱动认领 `14e4:449d` |
| 源码 | `bcmdevs.h: BCM43752_D11AX_ID = 0x449d` 与真机设备 ID 完全一致 | 驱动源码支持该芯片 |
| 配置 | 设备级 `options` 注释称"WiFi 走内核态 brcmfmac"，但内核是 `# CONFIG_BRCMFMAC is not set` | **错误假设**，是根因 |

### 2.2 根因

设备级 `options` 从 Aurora4Pro 定制之初就误判 WiFi 走"内核态 brcmfmac"，把官方默认的 `ap6xxx-aml` 包从 `ADDITIONAL_DRIVERS` 裁掉。但内核从未编译 `CONFIG_BRCMFMAC`；真正能驱动 PCIe `14e4:449d` 的是外挂模块 **`dhdpci.ko`**（`bcmdhd.101.10.591.x`，`CONFIG_BCMDHD_PCIE=y`，`MODULE_NAME=dhdpci`），来自 `ap6xxx-aml` 包。

> 这不是 R20 清理引入的回归——该包自定制起就被设备级覆盖裁掉，一直处于休眠；R20 只是物理删除了本就未启用的目录，结果一致。R21 从根上纠正了这个错误假设。

### 2.3 修复动作

1. 从 `backup-driver-prune-20261208/` 恢复 `ap6xxx-aml` 包，源码缓存重新下载（SHA256 与官方一致，未被代理篡改）。
2. 设备级 `ADDITIONAL_DRIVERS` 加回 `ap6xxx-aml`，并改写错误注释。
3. 编译产出 `dhdpci.ko` + `dhdpci.conf`（固件路径指向 `/usr/lib/firmware/brcm/pcie/`，与 R20 升级的博通 PCIe 固件配套）。

### 2.4 镜像回读验证（全部 PASS）

- `dhdpci.ko` 存在于 `.../modules/4.9.269/ap6xxx-aml/`
- `vermagic=4.9.269 SMP preempt mod_unload modversions aarch64` — 与内核**完全一致**
- `alias: pci:v000014E4d*sv*sd*bc02sc80i*` — Broadcom `14E4` + 无线 class `0280`，**精确匹配真机 `14e4:449d class=0x028000`**，模块加载会自动认领设备
- PCIe 固件 `fw_bcm43752a2_pcie_ag.bin` + `nvram_ap6275p.txt` + CLM 齐全（R20 升级版）

---

## 三、Skin Shortcuts 报错：根因与修复

### 3.1 根因（日志铁证，推翻"重启可消失"）

kodi.log 第 313–331 行调用栈：

```
xmlfunctions.py:109 build_menu
  → xmlfunctions.py:761 writexml: tree.write(path)
  → OSError: [Errno 30] Read-only file system:
      '/usr/share/kodi/addons/skin.estuary.modv2/xml/script-skinshortcuts-includes.xml'
```

`scription.skinshortcuts` 把生成的主菜单 includes 写回**只读 squashfs** 皮肤目录 → 写入失败 → 主菜单 includes 缺失（日志 227 行 `Error loading include file`、282–289 行多条 `invalid include skinshortcuts-*`）。`kodi.old.log` 同样错误，说明**每次开机必现**，重启不会好。

### 3.2 修复（最小侵入，零改插件/皮肤代码）

关键洞察：Python `tree.write()` 底层用 `open(path,'wb')`，会**跟随符号链接**；Kodi 的 `<include file>` 也按相对路径读取链接目标。

在 `kodi-theme-modv2` 打包时，把 `script-skinshortcuts-includes.xml` 做成符号链接：

```
/usr/share/kodi/addons/skin.estuary.modv2/xml/script-skinshortcuts-includes.xml
  → /storage/.kodi/userdata/script-skinshortcuts-includes.xml
```

- 写入：Python 沿链接落到可写的 `/storage` ✅
- 读取：Kodi 沿链接读到生成的文件 ✅
- 插件代码、皮肤 XML 均无需改动，避免引入新 bug

镜像回读确认：链接存在、目标正确指向 `/storage/.kodi/userdata` ✅

---

## 四、未改动项说明

| 项 | 判断 |
|---|---|
| **AUCPU `error -2`** | 发生在内核 0.745s 极早期，rootfs overlay 未就绪的时序告警；固件 `aucpu_fw.bin` 确在镜像，声卡 5 设备（AML-AUGESOUND 模拟/HDMI/SPDIF）枚举正常，不影响透传。为一条无害日志重编内核不划算，保持原样。 |
| 蓝牙 HCD / DV-VS10 / 灯条 / 硬解 / 卷标 DUNEHD | R20 已验证正常，维持不变。 |

---

## 五、交付与验证

- **双包**：`Dune-HD-Pro-Vision-4K_260724_0207_r24-R21.tar`（298M 升级包）+ `...-Generic.img.gz`（273M 固件包）
- **校验**：两包 SHA256 OK、DTB 与源一致、MBR 55aa
- **镜像回读**：11/11 PASS（驱动 / alias / 固件 / 符号链接 / 版本戳 / 内核框架）
- **版本戳**：BUILD_ID = `765fdcb`（R21 新提交，先提交后编译，消除了 R20 滞后一版的问题）
- **提交**：内层 `765fdcb`、外层 `2d63546`

## 六、刷机后真机确认项（用户在外，返回后执行）

1. WiFi：设置页开启 WiFi，应能扫描到热点并连接（`wlan0` 出现）。
2. Skin：开机不再弹 "Unable to build menu"，主菜单显示完整。
3. 可选自检：跑 `/storage/dune-selftest.sh`，WiFi 项应为 PASS。

若 WiFi 仍不可用，抓取 `dmesg | grep -iE 'dhdpci|dhd|firmware|wlan'` 发回，大概率是固件文件名或 nvram 匹配细节，可据此微调。
