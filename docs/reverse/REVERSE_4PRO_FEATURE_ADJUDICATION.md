# 4Pro 固件逆向 × 已开发待验功能裁决报告

> 日期：2026-12-07
> 目标机：腾讯极光 4 Pro（A4111 / Amlogic S905X4-J / sc2 / Android 11 / CoreELEC NG 4.9 / Kodi 21）
> 逆向技能：reverse-engineer-anything（REA）
> 触发：`已开发待实机验 + 上一轮是否支持` → 逆向 4Pro 固件取证 → 完善/移除不支持功能

---

## 0. 引擎可用性与证据等级（诚实声明）

REA 分析引擎在本次会话**未能启动**：REA MCP 工具未注册，`rea` CLI 不在 PATH，
`npx rea-agents` 因 Node 版本不满足（需 ≥22.23.4，当前 22.22.3）及镜像策略受阻而失败。
按 REA 技能 `connection-and-recovery.md` 指引，本次改用**本地静态取证**（`unzip/strings/od/DTS 反编译`），
证据等级标注为 **静态观察（shell）**，**不等同于 REA Evidence**，也未执行任何目标机运行时操作。

**合规**：分析对象为用户本人合法持有的 4Pro / Dune 固件与 Dune 移植 APK，用于本自用固件的兼容性对齐，
不涉及破解、绕过授权、窃取商业秘密或未授权访问。

---

## 1. 决定性事实：4Pro 与原厂蓝光机是两套硬件平台

| 维度 | 原厂 Dune HD Pro Vision 4K | 本项目底座 4Pro |
|------|---------------------------|----------------|
| SoC | Realtek RTD1619DR | Amlogic S905X4-J（sc2） |
| 系统 | Android 7.1 私有 Dune 框架 | Android 11（vendor.prop 实锤）+ CoreELEC |
| 画质引擎 | **Realtek VXP 硬件** | 无 VXP，Amlogic PP/PQ |
| DAC | **ESS ES90xx（XMOS/HD audio）** | Amlogic T9015 + dummy codec（DTS 实锤） |
| 前面板 | **内置 FIP/VFD 显示屏** | 无内置屏，仅 **USB 外接 VFD**（APK 实锤） |
| DV/VS10 | Dolby VS10 | Amlogic `amdolby_vision` 内核模块（APK 实锤） |

> 结论原点：**不能因为原厂翻译表里有 `vxp_*` / `ess_dac_*` / `fip_*` 文案，就认为 4Pro 支持这些硬件。**
> 文案来自 Realtek 原厂 skin，被整体移植；硬件支持必须以 4Pro 固件/DTS/APK 的实际引用为准。

---

## 2. 取证来源（可回查）

| 证据 | 文件 | 关键命中 |
|------|------|---------|
| 4Pro Dune 移植 APK | `dune-firmware/apk/dune-aurora-final.apk` → `classes.dex` | DV sysfs 6 处、USB VFD 服务栈、`ess_dac`=0、`vxp` 有效实现=0 |
| USB VFD 设备过滤 | APK `res/xml/usb_device_filter.xml` | VID `0x1a86`(CH340/CH341)、PID `0x5512`/`0x5523` |
| 4Pro 设备树 | `firmware-analysis/4pro_dt.dts` | `tca6507@45` 蓝灯、`sc2_codec_T9015`+`aml_dummy_codec`、无 ESS、无 VXP、efusekey 节点 |
| Android vendor 属性 | `firmware-analysis/vendor_build.prop` | `ro.vendor.platform.support.dolbyvision=true`、`vendor.media.support.dolbyvision=true`、`A4111`/`XiaoPaiTech` |
| 原厂 UI 真相源 | `backup/extracted/dune_ui/translations_full/dune_language_english.txt` | `vxp_*` 16 项、`ess_dac_*` 12 项、`fip_*` 9 项（证明文案存在≠硬件支持） |

---

## 3. 逐项裁决（用户要的"完善 or 移除"）

图例：✅保留/完善 ｜ ❌移除/隐藏 ｜ 🟡保留但诚实降级

### 3.1 VS10 / Dolby Vision —— ✅ 完善（节点路径对齐 4Pro 实锤）

APK `classes.dex` 静态命中的**真实 sysfs 路径**：

```
/sys/class/amdolby_vision/src_format
/sys/module/aml_media/parameters/dolby_vision_mode
/sys/class/amhdmitx/amhdmitx0/dv_cap
/sys/class/amdolby_vision/amdv_tmin_lum
/sys/class/amdolby_vision/amdv_tmin_pq
/sys/class/amdolby_vision/force_priority
```

当前 `vs10-engine.sh` 使用路径存在偏差：

| 用途 | 当前脚本 | 4Pro APK 实锤 | 裁决 |
|------|---------|--------------|------|
| DV mode | `/sys/module/amdolby_vision/parameters/dolby_vision_mode` | `/sys/module/aml_media/parameters/dolby_vision_mode` | ❌不符 → 加多候选 fallback |
| DV cap | `/sys/devices/virtual/amhdmitx/amhdmitx0/dv_cap` | `/sys/class/amhdmitx/amhdmitx0/dv_cap` | ❌不符 → 加多候选 fallback |
| src_format | 无 | `/sys/class/amdolby_vision/src_format` | ➕ 新增探测 |

**动作**：`vs10-engine.sh` 改为多候选路径探测（`first_existing`），保持 mock 兼容，不破坏既有测试。

### 3.2 VXP 画质增强 —— ❌ 移除功能入口（4Pro 无 Realtek VXP 硬件）

- 原厂 `vxp_*` 是 **Realtek RTD1619DR 专有硬件引擎**（自适应对比/阴影/高光增强）。
- 4Pro Dune APK `vxp` 仅 3 处命中，均为 dex 字节码随机噪声（`vxpS` / `nVxPHR` / `T!vXp %`），**无类、无 sysfs、无设置逻辑**。
- 4Pro DTS 无 VXP 节点。
- 当前 `vxp-engine.sh` 写的是 Amlogic `amvideo/sharpness/contrast/saturation` 近似节点，属"伪 VXP"。

**动作**：从设置插件"视频"分类**移除 VXP 档位入口**（避免误导用户以为有原厂 VXP）；
`vxp-engine.sh` 脚本本体保留但标注为"通用画质偏好（非 VXP）"，不再以 VXP 名义暴露。

### 3.3 ESS DAC —— ❌ 移除（4Pro 无 ESS 芯片）

- 原厂 `ess_dac_*` 12 项为 ESS ES90xx 硬件滤波/输入源设置。
- 4Pro APK `ess_dac` 命中 **0**；DTS 音频链路为 `sc2_codec_T9015` + `aml_dummy_codec` + SPDIF/eARC，**无 ESS I2C 器件**。
- `ess-hw-detect.sh` 探测 I2C 0x48/0x50 + `sabre/es90` 声卡名 → 4Pro 恒为 `not_present`。

**动作**：从"高级"分类移除 ESS DAC 展示项；探测脚本保留（供未来换硬件时自动识别）。

### 3.4 FIP / VFD 显示屏 —— ✅ 完善（4Pro 支持 USB 外接 VFD，非内置）

APK `classes.dex` 证实 4Pro Dune 移植版有**完整 USB VFD 服务栈**：

```
dunehd.bg.UsbVFDService / VfdFd650Service / VfdTm1628Service / VfdHelper
/sys/devices/platform/fd650_dev/leds/fd650_dev/write
/sys/class/tm1628_leds/write
res/xml/usb_device_filter.xml: VID 0x1a86, PID 0x5512 / 0x5523
```

- 4Pro **无内置 FIP**，但支持 **USB 外接 VFD 模块**（CH340/CH341 + FD650/TM1628 驱动芯片）。
- 内核树 `AMLGX` 有 `tm1628 auxdisp` 补丁，具备驱动基础。

**动作**：`ess-hw-detect.sh` 的 `detect_fip()` 增加 **USB VFD 节点探测**（fd650_dev / tm1628_leds）；
把 `fip_display` 能力重命名为 `usb_vfd`（诚实：4Pro 是外接而非内置 FIP），返回 `present` 仅当节点真实存在。

### 3.5 device-guard 设备指纹 —— ✅ 保留（DTS 有 efusekey 硬件基础）

- 4Pro DTS 有 `efusekey`、`otp_tee_base`、`key-device="efuse"`、`serial@7a000`、`meson-gx-ao-secure` syscon。
- `device-fingerprint.sh` 的 efuse/SN/CID/MAC 字段在 4Pro 有硬件基础，但路径需实机确认（保持"待实机验"标注）。
- 软门禁（rc=0）设计保持不变，避免变砖。

### 3.6 8080 webserver —— ✅ 保留（后期遥控器唯一控制通道，不在本次改动范围）

---

## 4. 改动清单（后续动作）

| 文件 | 动作 |
|------|------|
| `vs10-engine.sh` | DV_MODE / DV_CAP 多候选 fallback，新增 src_format 探测 |
| `ess-hw-detect.sh` | detect_fip → usb_vfd，增加 fd650/tm1628 节点探测 |
| `default.py` | 视频分类移除 VXP combo；高级分类 ESS 项改为 usb_vfd；新增字符串 |
| `strings.po`（en_gb/zh_cn） | 新增/调整对应字符串 |
| 测试 | mock 覆盖多候选路径与 USB VFD 探测 |

---

## 5. 未验证项（仍需目标机）

- 4Pro 内核 `aml_media.dolby_vision_mode` 与 `amdolby_vision.dolby_vision_mode` 哪个真实可写（两者都探测）。
- USB VFD 节点是否需插入外接模块后才出现（预期行为，不插则 not_present 属正确）。
- device-fingerprint 的 efuse/CID 路径实机可读性。
