# Phase E — 驱动源码物理移除（腾讯极光4 Pro 专用）

> 日期：2026-12-05
> 基线：`CoreELEC-cpm/`（cpm-code/CoreELEC，内核 4.9）
> 目标：**保留 4Pro 必需的无线/蓝牙/有线/媒体/GPU/DV 驱动源码，其余与 4Pro 无关的驱动源码物理移除**（不只是 config 关闭）。
> 依据：腾讯原厂 `vendor/modules.load`（48/66 模块）+ 社区 DTB（WiFi/蓝牙/蓝灯已修）+ options 设备级覆盖后的实际编译链。

---

## 1. 取证结论（删除前）

### 1.1 实际会被编译进镜像的驱动/固件包（仅 4 个 + 1 依赖）

设备级 `options` 覆盖后，`ADDITIONAL_DRIVERS` / `FIRMWARE` 收敛为：

| 包 | 来源 | 作用 | 谁引用 | 处置 |
|----|------|------|--------|------|
| `gpu-aml` | projects/.../linux-drivers | GPU（Mali，opengl-meson 栈）| options `ADDITIONAL_DRIVERS` | ✅ 保留 |
| `media_modules-aml` | projects/.../linux-drivers/amlogic | 媒体硬解模块（amvdec_* 等）| options `ADDITIONAL_DRIVERS` | ✅ 保留 |
| `opentee_linuxdriver` | projects/.../linux-drivers/amlogic | **含 dovi-loader.sh（DV FEL 加载链）** | `opengl-meson` 依赖 + service | ✅ 保留（DV 命脉）|
| `misc-firmware` | packages/linux-firmware | 杂项固件 | options `FIRMWARE` | ✅ 保留 |
| `brcmfmac_sdio-firmware-aml` | projects/.../linux-firmware | **4Pro WiFi(PCIe)+BT patchram 固件** | options `FIRMWARE` | ✅ 保留（无线蓝牙）|
| `kernel-firmware` / `intel-ucode` | packages/linux-firmware | 构建链依赖 | `linux/package.mk` 第47/68行 `PKG_DEPENDS_UNPACK` + `misc-firmware` 依赖 | ✅ 保留（构建依赖，不可删）|

> 有线网卡：`CONFIG_DWMAC_MESON`/`STMMAC_ETH` 是**内核态**（=y），无独立源码包，config 已保留。
> 蓝牙内核栈：`CONFIG_BT` 系列在 config 保留；4Pro 原厂 BT 模块 `btmtksdio`/`rtk_btusb` 对应内核态，固件由 `brcmfmac_sdio-firmware-aml`(patchram) 提供。

### 1.2 关键依赖链（删除安全性）

- `opentee_linuxdriver` 被 `projects/Amlogic-ce/devices/Amlogic-ng/packages/opengl-meson/package.mk:10` 依赖 → **绝不能删**（删则 GLES + DV 加载链断裂）。
- 所有待删包：用 `PKG_DEPENDS.*包名` 全树扫描，**无任何包依赖它们** → 删除不会导致编译断裂。
- 包发现机制：`scripts/get` 用 `find ${PACKAGES}/ -type f -name package.mk` 自动收集 → 删目录即彻底移除，无需改 packages.mk。
- `rtlwifi` 内核补丁目录不在 `PKG_PATCH_DIRS`（= `default`/`rockchip` 等）→ 删除不影响内核补丁序列。

---

## 2. 保留清单（4Pro 必需）

```
CoreELEC-cpm/
├── projects/Amlogic-ce/packages/linux-drivers/gpu-aml/                 # GPU
├── projects/Amlogic-ce/packages/linux-drivers/amlogic/media_modules-aml/  # 媒体硬解
├── projects/Amlogic-ce/packages/linux-drivers/amlogic/opentee_linuxdriver/ # DV/dovi-loader（命脉）
├── projects/Amlogic-ce/packages/linux-firmware/brcmfmac_sdio-firmware-aml/ # WiFi+BT 固件
├── projects/Amlogic-ce/packages/linux-firmware/amlogic/rtkbt-firmware-aml/ # Realtek BT 固件（4Pro 原厂 rtk_btusb）
├── projects/Amlogic-ce/packages/linux-firmware/amlogic/bl301_*/           # Amlogic BT 固件变体（蓝牙兜底）
├── packages/linux-firmware/misc-firmware/                              # 杂项固件
├── packages/linux-firmware/kernel-firmware/                            # 构建链依赖（linux PKG_DEPENDS_UNPACK）
└── packages/linux-firmware/intel-ucode/                                # 构建链依赖（同上）
```
内核态（config 保留，无源码包）：`DWMAC_MESON`/`STMMAC`(有线)、`BRCMFMAC`+`BRCMUTIL`(WiFi)、`BT`+`BREDR`+`RFCOMM`+`HIDP`(蓝牙)、`DOLBYVISION`+`DOLBY_FW`(DV)、`AMLOGIC_MEDIA_*`(硬解)、`mali`(GPU)。

---

## 3. 删除清单（与 4Pro 无关，共 N 个包）

### 3.1 第三方 USB WiFi / 其他厂商无线驱动
| 包 | 路径 | 原因 |
|----|------|------|
| RTL8192DU | packages/linux-drivers/RTL8192DU | 4Pro 是 Broadcom PCIe，无 RTL USB WiFi |
| RTL8812AU | packages/linux-drivers/RTL8812AU | 同上 |
| bcm_sta | packages/linux-drivers/bcm_sta | Broadcom STA 私有 sta.ko；4Pro 用内核 brcmfmac，不用 STA |
| aic8800-sdio | projects/.../linux-drivers/aic8800-sdio | AIC 无线，4Pro 无 |
| RTL8192EU/CU/8188EU/8851BU/8192DU/8821CU | projects/.../linux-drivers/RTL* | Realtek USB WiFi 全家桶 |
| smartchip | projects/.../linux-drivers/smartchip | 第三方 |
| amlogic/qca6174-aml, qca9377-aml, ap6xxx-aml, ssv6xxx-aml, mt7668-wifi-bt | projects/.../linux-drivers/amlogic/ | 高通/Amlogic SDIO WiFi，4Pro 无（是 PCIe Broadcom）|
| amlogic/RTL8852BS, RTL8822CS, RTL8822BU, RTL8822CU, RTL8821CS, RTL8189FS, RTL8723DS, RTL8822BS, RTL8189ES, RTL8188FTV, RTL8723BS, RTL8152 | projects/.../linux-drivers/amlogic/RTL* | Realtek 全家桶（含 RTL8152 USB 网卡，4Pro 是板载 DWMAC）|
| amlogic/uwe5631-aml | projects/.../linux-drivers/amlogic/uwe5631-aml | 串口设备 |
| amlogic/w1-aml | projects/.../linux-drivers/amlogic/w1-aml | 1-Wire GPIO |
| amlogic/wifi_dummy-aml | projects/.../linux-drivers/amlogic/wifi_dummy-aml | WiFi 占位桩，4Pro 有真 WiFi |

### 3.2 GPU 变体（4Pro 用 opengl-meson 私有栈，不用 mesa mali）
| 包 | 路径 |
|----|------|
| mali-bifrost / mali-midgard / mali-utgard | packages/linux-drivers/mali-* |

### 3.3 DVB / 电视 / 遥控 / 手柄 / VFD
| 包 | 路径 | 原因 |
|----|------|------|
| dvb 全套（crazycat/digital_devices/dvb-latest/depends）| packages/linux-driver-addons/dvb/ | 蓝光机无 DVB 电视 |
| imon-mce, sundtek-mediatv, hdhomerun, steamcontroller, sapphire | packages/addons/driver/ | MCE 遥控/电视棒/游戏手柄 |
| openvfd-driver | projects/.../linux-drivers/openvfd-driver | VFD 数码屏，4Pro 无（蓝灯走 DTB LED）|

### 3.4 无关固件包
| 包 | 路径 | 原因 |
|----|------|------|
| iwlwifi-firmware, firmware-imx, firmware-dragonboard | packages/linux-firmware/ | Intel WiFi/IMX/高通平台（kernel-firmware + intel-ucode 是构建链依赖，已移入保留）|
| dvb-firmware, wlan-firmware, brcmfmac_sdio-firmware-imx/-rpi | packages/linux-firmware/ | DVB/通用 WiFi/其他平台 brcmfmac（通用版 brcmfmac_sdio-firmware 一并移除，4Pro 用 -aml 版）|
| rtl8723bs_bt | packages/linux-firmware/rtl8723bs_bt | Realtek SDIO BT，4Pro 用 patchram |
| wlan-firmware, qca-firmware-aml | projects/.../linux-firmware/ | 通用/高通固件（蓝牙固件 rtkbt/bl301 已列入保留）|

### 3.5 RTL WiFi 内核补丁（不在 PKG_PATCH_DIRS，纯死代码）
- `packages/linux/patches/rtlwifi/`（6.9/6.10/6.11）—— 内核 4.9 根本不引用这些 6.x 补丁。

---

## 4. 执行方式（可回滚）

```sh
# dry-run（只看会删什么，不删）
sh scripts/prune-drivers.sh --dry-run

# 实际执行（先自动备份到 backup/driver-prune-backup/，再删）
sh scripts/prune-drivers.sh --apply

# 回滚
sh scripts/prune-drivers.sh --restore
```

备份：删除前把每个待删目录 `cp -a` 到 `backup/driver-prune-backup/`（保留相对路径），并生成 `removed_manifest.txt`。
git 层面：`CoreELEC-cpm/` 是 git 仓库，删除可用 `git checkout -- <path>` 恢复（备份为双保险）。

---

## 5. 执行结果（2026-12-05 已 apply）

| 项 | 结果 |
|----|------|
| 实际删除驱动源码目录 | **52 个**（原计划 54，kernel-firmware/intel-ucode 因是构建链真实依赖被恢复并移入保留）|
| 备份 | `backup/driver-prune-backup/`（2.4M，52 条 manifest，147 子目录，可 `--restore` 回滚）|
| 通用驱动包 `packages/linux-drivers` | 6 → **0** |
| Amlogic WiFi 驱动 `projects/.../linux-drivers/amlogic` | 20+ → **2**（media_modules-aml + opentee_linuxdriver）|
| Amlogic 固件 `projects/.../linux-firmware/amlogic` | 6 → **4**（brcmfmac-aml + rtkbt + bl301×2... 实际保留 4 个）|
| dovi-loader.sh（DV 命脉）| ✅ 存在 |
| 目标构建链 7 个必需包 | ✅ 7/7 存在 |
| options 实际赋值行无已删包引用 | ✅（e.g. 为注释，非赋值）|
| libmali 的 mali-* 条件依赖 | 不触发（Amlogic-ng 用 opengl-meson）|
| device-guard / VS10 回归 | ✅ 9/9 + 9/9 |
| 脚本 shell 语法 | ✅ |

> **误删修正记录**：首轮 dry-run 54 项含 `kernel-firmware`/`intel-ucode`，apply 后精确依赖扫描发现它们被 `linux/package.mk:47,68` 的 `PKG_DEPENDS_UNPACK` 和 `misc-firmware` 无条件依赖 → 立即从备份恢复，移入保留清单，manifest 同步更新为 52。这体现了"删除前依赖取证 + 删除后精确复扫"双保险的必要性。

## 6. 验证口径

- [x] 保留的包目录仍存在且完整
- [x] 删除清单中所有目录均已不存在（残留 0）
- [x] `opentee_linuxdriver/dovi-loader.sh` 仍存在（DV 命脉）
- [x] options 的 `ADDITIONAL_DRIVERS`/`FIRMWARE` 引用的包全部存在
- [x] 无 `PKG_DEPENDS` 指向已删包（目标构建链无断裂；其他平台 defaults 与 libmali 条件依赖不激活）
- [x] 所有 shell 脚本 `sh -n` 通过
- [x] device-guard / VS10 回归测试 9/9 + 9/9

## 7. 仍待实机

- 无线：`ip link` 看 wlan0、`nmcli` 扫描（brcmfmac PCIe + patchram 固件）
- 蓝牙：`bluetoothctl` 配对
- 有线：`ip link`/`ethtool eth0` 千兆协商
- 这些与 config 层裁剪的验证口径一致（`BOUNDARY_RESOLUTION.md` B4/B5）。
