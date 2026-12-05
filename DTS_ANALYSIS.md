# 腾讯极光 4 Pro DTB 引导 CoreELEC — DTS 对比与修复报告

> ⚠️ **基线变更注记（2026-12-05）**：文中 `CoreELEC-src/.../slim/` 的 NE 5.4 DTS 备份已随源码删除；修复后的 DTS 仍在 `board/tencent/aurora4pro/` 与 `build-custom/slim/`（独立目录，未受影响）。迁 NG 4.9 后 DTB 处置见 `NG_MIGRATION.md` §2。本文保留 NE 时期分析作历史取证。

> 用系统化问题定位 + 编程专家方法，对照腾讯原厂 Android DTB，逐节点核查并修复 CoreELEC DTS。
> 分析日期：2026-12-05 · 对象：`sc2_s905x4_tencent_aurora4pro.dts`

---

## 1. 现象与结论

**现象**：自研 DTS 用于引导 CoreELEC（Amlogic-ne / 内核 5.4.210）时存在两类问题：
1. **编译期致命错误**：使用了内核中不存在的 GPIO 符号 `GPIOX_21`，dtc 直接 `FATAL ERROR`。
2. **配置与硬件不符**：PCIe WiFi reset GPIO、`ethmac` PHY 配置与腾讯原厂 Android DTB 不一致。

**结论**：已修复并通过**完整 include 链的 cpp 预处理 + dtc 编译验证**（exit 0，72447 字节 DTB），关键硬件参数与原厂逐字节对齐。三份 DTS 副本已同步。

---

## 2. 证据链

### 2.1 原厂 DTB 反编译（第一手硬件真相）

从腾讯 4 Pro 原厂 OTA 的 `dt.img` 提取并反编译：

| 项 | 原厂值 | 说明 |
|----|--------|------|
| `amlogic-dt-id` | `sc2_s905x4_ah212` | **印证** CoreELEC 的 `ah212_linux.dts` 基线正确 |
| `pcie@f5000000` | `status=okay`, `reset-gpio=<0x19 0x35 0x00>` | `0x35`=53=`GPIOX_3`(SC2)，flags=0=ACTIVE_HIGH |
| `ethernet@fdc00000` | `internal_phy=<2>`, `phy-handle=<0x3a>`, `phy-mode=rgmii`, `tx-delay=<2>` | `internal_phy` 与 `phy-handle` **共存是原厂设计**，非 bug |
| PHY 节点 | `reset-gpios=<0x19 0x55 0x07>` | `0x55`=85=`GPIOZ_15`，flags=7=ACTIVE_LOW\|OPEN_DRAIN |
| `sdio@fe088000` | `status=disabled` | 4 Pro 无 SDIO WiFi（用 PCIe BCM43752） |
| `sd@fe08a000` | `status=disabled` | 4 Pro 无 SD 卡槽 |

### 2.2 CoreELEC 继承链（权威可编译参考）

```
sc2_s905x4_tencent_aurora4pro.dts   (本项目)
  └─ sc2_s905x4_ugoos_x4.dts
      └─ sc2_s905x4_ugoos_am7.dts
          ├─ sc2_s905x4_ah212_linux.dts   ← 原厂同型号基线
          └─ coreelec_sc2_common.dtsi
              └─ meson-sc2.dtsi
```

关键发现（`@` 内为文件真实定义）：

| 层 | `&ethmac` 配置 | PHY reset |
|----|---------------|-----------|
| `sc2_common.dtsi` | `status=okay` | — |
| `ah212_linux.dts` | `phy-handle=<&internal_ephy>`, `phy-mode=rmii` | `sd_emmc_a=okay` |
| **`am7.dts`** | **`phy-handle=<&external_phy>`, `phy-mode=rgmii`, `tx-delay=<2>`, 删 `mc_val`** | **`external_phy` reset=`GPIOZ_15` flags=7** |

`am7` 已把 ah212 的 rmii/internal 覆盖成 rgmii/external，**与原厂一致**。

### 2.3 GPIO 编号交叉验证

内核 `meson-sc2-gpio.h`（SC2 专用）全局编号：

```
GPIOX_0=50 ... GPIOX_3=53 ... GPIOX_7=57 ... GPIOX_19=69
GPIOZ_15=85        （GPIOX 只到 GPIOX_19，无 GPIOX_21）
```

| 信号 | 原厂 DTB | CoreELEC 基类 am7 | 修复前本项目 | 修复后 |
|------|---------|------------------|-------------|--------|
| PCIe WiFi reset | `0x35`=53=GPIOX_3 | GPIOX_7=57（ah212 基线） | `GPIOX_7` ❌ | **`GPIOX_3`** ✅ |
| PHY reset | `0x55`=85=GPIOZ_15 | GPIOZ_15=85 ✅ | `GPIOX_21` ❌不存在 | **继承基类 GPIOZ_15** ✅ |

> 用原厂 PHY reset（85=GPIOZ_15）与基类 am7 的 GPIOZ_15 相互印证，证明两者 GPIO 编号体系一致，故原厂 PCIe reset=53=GPIOX_3 可靠。

---

## 3. 根因与修复

**根因**：自研 DTS 重复定义了 `&ext_mdio.external_phy`（用了不存在的 `GPIOX_21`）和 `&ethmac`（额外加 `internal_phy`/`cali_val` 与基类 external_phy 模式冲突），且 PCIe reset 沿用了 ah212 基线的 `GPIOX_7` 而非原厂的 `GPIOX_3`。

**修复**（最小改动，继承基类而非重复定义）：

| # | 改动 | 依据 |
|---|------|------|
| 1 | 删除重复 `&ext_mdio` 块 | 基类 am7 已提供 `external_phy`(GPIOZ_15)，与原厂 `0x55` 一致；`GPIOX_21` 非法 |
| 2 | 删除重复 `&ethmac` 块 | 基类 am7 已配 `rgmii`+`external_phy`+`tx-delay`，与原厂一致 |
| 3 | `&pcie` reset：`GPIOX_7` → `GPIOX_3` | 原厂 `0x35`=53，flags=0 |
| 4 | `&pcie` `status="okay"` | ah212 基类写的是 `status="disable"`（拼写错误），需显式修正 |
| 5 | 保留 `sd_emmc_a/b` disabled | 原厂 sdio/sd 均 disabled |
| 6 | 保留 model/dt-id/product_desc | 设备标识 |

**风险与回滚**：PCIe reset 由 GPIOX_7 改为 GPIOX_3 需实机验证 WiFi 枚举（BCM43752）；原 DTS 已备份为 `.bak`，可随时回退。

---

## 4. 验证结果

用完整 include 链（11 个内核 DTS/DTSI + 16 个 dt-bindings 头文件）搭建真实编译环境：

| 验证项 | 结果 |
|--------|------|
| cpp 预处理（`traditional-cpp`） | ✅ exit 0，9632 行 |
| `GPIOX_21` 残留 | ✅ 0 处 |
| dtc 编译 | ✅ exit 0，72447 字节 DTB |
| 编译警告 | 仅 `unit_address_vs_reg`（Amlogic 上游固有，原厂 DTB 同样存在） |
| 反编译验证 PCIe reset | ✅ `<0x1b 0x35 0x00>` = 原厂 `0x35` |
| 反编译验证 PHY reset | ✅ `<0x1b 0x55 0x07>` = 原厂 `0x55 0x07` |
| 反编译验证 phy-mode | ✅ `rgmii` |
| sd_emmc_a/b | ✅ 均 `disabled` |
| 三份副本 md5 | ✅ 一致（`7d442064...`） |

---

## 5. 产物与未覆盖范围

**产物**：
- 反编译原厂 DTB/DTS：`backup/tencent_firmware/dts/aurora4pro_original.{dtb,dts}`
- 修复后验证 DTB：`backup/tencent_firmware/dts/sc2_s905x4_tencent_aurora4pro.fixed.dtb`
- 修复后 DTS（3 份）：`CoreELEC-src/.../slim/`、`build-custom/slim/`、`board/tencent/aurora4pro/`
- 回滚备份：`CoreELEC-src/.../slim/sc2_s905x4_tencent_aurora4pro.dts.bak`

**未覆盖（需实机验证，沙箱无法完成）**：
- PCIe BCM43752 WiFi 枚举与 `dhdpci.ko` 驱动绑定
- 千兆网口链路（external_phy 实际协商）
- 原厂 `internal_phy=2` 在 CoreELEC 5.4 驱动下的语义差异（本修复走基类标准 dwmac 外部 PHY 路径）

---

*本文档随实机验证结果更新。分析产物保留在 `backup/tencent_firmware/dts/` 供复核。*
