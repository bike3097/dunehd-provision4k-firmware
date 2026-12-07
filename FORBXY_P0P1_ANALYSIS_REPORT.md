# forbxy 源码线 P0 / P1 深度分析报告

> 生成时间：2026-12-06 12:25 GMT+8
> 目标项目：腾讯极光 4Pro（S905X4-J / sc2）蓝光机，锁定源码 `CoreELEC-cpm` 的 `coreelec-21-cpm` 分支
> 分析对象：`forbxy/script.aurora_6s_helper`（master，v1.10.8）与 `forbxy/CoreELEC-928x` 的 `dv-fel-s5` 分支
> 关键源码已提取到相对路径 `forbxy-research/`（6.5 MB，含驱动、DTB、Kodi 补丁）

---

## 一、执行摘要

| 项 | 结论 | 是否影响当前镜像 |
|---|---|---|
| **P0** `script.aurora_6s_helper` | 成熟插件，9330 行 Python，GPL-2.0；**内核 4.9.269 与 5 项 CONFIG 与我方构建完全一致**；提供 4Pro 两款无线版本（博通 AP6275P / Realtek RTL8852）的 DTB + 驱动 + 灯条 + 唤醒 + 安卓蓝牙配对导入 | ⚠️ **DTB 会覆盖 `/flash/dtb.img`，与当前单 DTB 方案冲突；灯条/蓝牙导入可选择性吸收** |
| **P1** `dv-fel-s5` FEL | 全栈杜比视界 Profile 7 FEL 合成方案（驱动 2133 行 + Kodi 补丁 6589 行），但源码第 4 行明确写 **"for Amlogic S5 (S928X)"**，依赖 S928X 独有的 `dveldec/dvfelel` 双图层硬件解码器 | ❌ **不可移植到 S905X4/sc2；仅作技术储备** |
| `x10.5` 分支 | 经 API 逐一核对 8 分支 / 90 tag，**不存在**该名称 | 无 |

**一句话结论**：P0 有 3 项可直接为我所用（内核 ABI 已验证、灯条 TCA6507、安卓蓝牙配对导入），但**不能整包照搬**；P1 硬件路线不同，**放弃移植**，保留补丁作设计参考。

---

## 二、P0：`script.aurora_6s_helper` 逐文件分析

### 2.1 基本信息

| 属性 | 值 |
|---|---|
| 版本 | 1.10.8（2026-11-28 更新） |
| 许可 | GPL-2.0-or-later（可合法集成，需保留声明） |
| 规模 | 9330 行 Python（不含测试），最大模块 `resources/emmc/operations.py` 483 行 |
| 入口 | `default.py`（Kodi 脚本）+ `service.py`（后台服务） |
| 支持机型 | 极光 6S（A4112）、4Pro（A4111） |
| 支持分支 | NG 21.x / NO 22.x |

### 2.2 4Pro 支持矩阵（关键发现）

插件把 4Pro 按**无线芯片版本**分成两套 payload，这是当前源码树完全没有的维度：

| 4Pro 硬件版本 | 无线芯片 | PCI ID | dt-id | 我方现状 |
|---|---|---|---|---|
| rev A/B/C | AP6275P / BCM43752 | `14e4:449d` | `sc2_s905x4_tencent_aurora_4pro_ap6275p_ng` | 单 DTB 未区分 |
| rev D | RTL8852BE | `10ec:b852` | `sc2_s905x4_tencent_aurora_4pro_rtl8852_ng` | 单 DTB 未区分 |

`device.py` 的识别链：Android `build.prop` 机型 → `/proc/cpuinfo` Serial 中的 SMC chip ID 取 rev → PCI 枚举判定芯片；三者交叉验证，rev D 强制人工确认机型。**这套识别逻辑比当前源码树的单 DTB 更严谨。**

### 2.3 内核 ABI 验证（决定性证据）

插件 `load-drivers.sh` 硬性校验：

```sh
[ "$(uname -r)" = '4.9.269' ] && [ "$(uname -m)" = aarch64 ]
for flag in CONFIG_ARM64 CONFIG_SMP CONFIG_PREEMPT CONFIG_MODULE_UNLOAD CONFIG_MODVERSIONS; do ... done
```

对我方构建树 `build.DuneHD-Amlogic-ng.arm-21` 实测：

| 校验项 | 插件要求 | 我方实际 | 结果 |
|---|---|---|---|
| `kernel.release` | 4.9.269 | **4.9.269** | ✅ |
| `CONFIG_ARM64` | y | y | ✅ |
| `CONFIG_SMP` | y | y | ✅ |
| `CONFIG_PREEMPT` | y | y | ✅ |
| `CONFIG_MODULE_UNLOAD` | y | y | ✅ |
| `CONFIG_MODVERSIONS` | y | y | ✅ |

**结论**：插件附带的 `.ko`（`8852be.ko`、`rtkm.ko`、`leds-tca6507.ko`） vermagic 与 CRC 校验的**前提条件满足**。但注意插件脚本自己也强调 "Never force loading: the kernel validates vermagic and imported-symbol CRCs"——最终仍需在实机上 `insmod` 验证符号 CRC，不能只凭版本一致就断言可用。

### 2.4 功能模块清单

| 模块 | 文件 | 能力 | 与当前项目关系 |
|---|---|---|---|
| 硬件修复安装 | `resources/lib/repair.py`（433 行） | 备份→原子写入→校验→恢复；安装 DTB 到 `/flash/dtb.img` | ⚠️ 目标路径与我方 `3rdparty/bootloader/dtb.img` 冲突 |
| 设备识别 | `resources/lib/device.py`（221 行） | 机型/rev/芯片三重识别 | ✅ 可借鉴判定逻辑 |
| 灯条控制 | `resources/lib/hardware.py`（126 行） | TCA6507 三通道（strip-red/green/blue），I2C 地址 `0x45`，`/dev/i2c-3`；flock 互斥 + `/run` 崩溃恢复状态 | ✅ **当前项目缺口**，可吸收 |
| 开机第一屏 | `resources/logo/codec.py`（196 行） | AML_RES v2 资源包解析/打包，8 MB，zlib CRC + `bootup` 项；原厂素材 SHA256 固定 | ⚠️ 与我方 `boot-logo-1080.bmp.gz`（U-Boot FAT 分区）是**两套不同机制** |
| 蓝牙唤醒 | `resources/wake/`（258+174 行） | RTL8852 动态唤醒名单、HCI 关开恢复、可选待机断网 | ✅ 当前项目有蓝牙需求，可吸收 |
| 安卓蓝牙配对导入 | `resources/bluetooth/`（340+391+218+206 行） | 读取 Android 11 BLE/经典/双模配对，fscrypt v2 + TEE 解密，覆盖 CE 认证并备份；4Pro AP6275P 地址对齐 | ✅ **高价值，当前项目无此能力** |
| eMMC 双系统 | `resources/emmc/`（10+ 文件） | 安装/移除 CE 双系统、ampart 分区、OTA 快照修复、完整备份还原、健康度 | ⚠️ 当前项目是单系统，除非用户要双系统否则不用 |

### 2.5 P0 集成决策表

| 功能 | 建议 | 理由 | 集成方式 |
|---|---|---|---|
| 内核 ABI / 驱动 `.ko` | **借鉴，不照搬** | ABI 匹配已验证，但我方 DTB 为单树；直接装会覆盖 `/flash/dtb.img` | 提取 `leds-tca6507.ko` 作为源码树 package 编译，避免二进制依赖 |
| 灯条控制 | **吸收** | 当前项目缺灯条实现，代码质量高（互斥锁、崩溃恢复、读回校验） | 移植 `hardware.py` 到 `script.dune-settings`，Skin 增加灯条页 |
| 开机第一屏 | **不吸收** | 两套机制不同：插件改的是 Android logo 分区，我方改的是 U-Boot splash BMP | 保留我方 `distributions/CoreELEC/splash/` 方案 |
| 安卓蓝牙配对导入 | **评估后吸收** | 高价值但代码复杂（fscrypt/TEE），需实机验证；与 Dune 品牌定位无关，属实用功能 | 作为 `script.dune-settings` 子功能或独立 addon |
| eMMC 双系统 | **不吸收** | 我方定位单系统蓝光机，用户明确要极简 | 无 |
| DTB 双版本 | **暂不吸收** | 我方 DTB 已裁剪为单 4Pro 树且冒烟通过；除非实机是 rev D RTL8852 版本才需要 | 保留源码备查，实机验证后再定 |

---

## 三、P1：`dv-fel-s5` FEL 补丁精读

### 3.1 方案架构

`dvfel` 是一个插入 HEVC 解码器与显示路径之间的 VFM 节点（源码第 6 行注释）：

```
HEVC 解码器 ──→ [dvfel VFM node] ──→ 显示路径
                    ↑
              Kodi 合成进程（写 composed frame）
```

**工作原理**（来自 `dvfel_uapi.h`）：
1. Kodi 从 `/dev/dma_heap/heap-codecmm` 分配 1~4 对线性帧缓冲，通过 `DVFEL_IOC_REG_BUFS` 注册
2. 每帧解码后 dvfel 把基础层（BL）解压到 `in[buf]` 并投递 job（含 `pts_us`、`bl_au`、`el_au`）
3. Kodi 在 `out[buf]` 写入合成结果并 `DVFEL_IOC_JOB_DONE`
4. dvfel 压缩 `out[buf]` 送显示；支持 `DVFEL_DONE_PASSTHROUGH` 直通
5. 硬件解码的增强层（EL）通过 `dvfelel` 接收器写入 `el[buf]`，job 标记 `DVFEL_JOB_EL`

像素格式为 32-bit little-endian：Cr(10bit) / Cb(10bit) / Y(10bit) / 保留 2bit，stride = width×4。

### 3.2 关键源码

| 文件 | 行数 | 说明 |
|---|---|---|
| `dvfel-aml/sources/dvfel.c` | 2133 | VFM 节点驱动主体，含 debugfs stats/capture |
| `dvfel-aml/sources/dvfel_uapi.h` | 60 | 用户态 ioctl 接口 |
| `kodi-9900-dvfel-fel-composition.patch` | 2381 | 新增 `AMLDvFel.cpp/.h`、`felgpu.c/.h`、`dvfel_uapi.h`，改 `DVDVideoCodecAmlogic.cpp`、`BitstreamConverter.cpp`、settings |
| `kodi-9903-dvfel-compose-the-hardware-decoded-el.patch` | 750 | 硬件解码 EL 合成 |
| `kodi-9902-dvfel-el-decoder-on-all-cores.patch` | 50 | EL 解码器绑全核 |
| 补丁总计（9900~9913） | 6589 | 含截图 tonemap、蓝光章节缩略图等衍生优化 |

### 3.3 移植可行性判定：不可移植

**硬性障碍**（源码自证）：

| 证据 | 内容 |
|---|---|
| `dvfel.c` 第 4 行 | `dvfel - Dolby Vision FEL composition node for Amlogic S5 (S928X)` |
| `package.mk` | `PKG_LONGDESC="Dolby Vision FEL composition vfm node for Amlogic S5 (S928X)"` |
| `dvfel.c` 第 56 行 | `receiver of the hardware decoded EL (vfm: "dveldec dvfelel")` |
| 内核头文件依赖 | `linux/amlogic/media/codec_mm/codec_mm.h`、`vicp.h`、`video_keeper.h`、`vfm/*` |
| 硬件依赖 | `dveldec/dvfelel` 双图层解码硬件路径、`heap-codecmm` dma_heap |

**结论**：S905X4（sc2）**没有** `dveldec` 双图层解码硬件，无法产生 `el[buf]`；`dvfel.c` 2133 行中大量 S928X 特有的 VFM 操作无对应实现。强行移植等于重写驱动，工作量为数月级且无硬件可验证。

### 3.4 对比当前 VS10/DV 方案

| 维度 | 当前方案（CoreELEC-cpm） | forbxy FEL 方案 |
|---|---|---|
| 平台 | S905X4 / sc2 / NG 4.9 | S928X / S5 / CE22 6.x |
| Profile 7 处理 | libdovi 3.3.1 → 8.1 单图层转换 | 硬件双图层 FEL 合成（真 FEL） |
| CMv4.0 问题 | `kodi-dovi-cmv40-compat.patch` 条件编译降级跳过 | 不涉及（走硬件 EL） |
| VS10 引擎 | 保留（cpm 分支自带） | 不依赖 VS10 |
| 画质 | 转 8.1，丢失 FEL 动态元数据 | 理论最佳（真双层） |
| 可移植性 | — | ❌ 不可移植 |

**当前方案是 S905X4 上的唯一可行路线**，无需变更。FEL 补丁保留作设计参考（如 job 配对、pts 传递、MEL 剔除逻辑），可用于优化现有 libdovi 路径的边界处理。

---

## 四、提取的关键源码

```
forbxy-research/
├── aurora-helper/
│   ├── addon.xml / device.py / repair.py / codec.py
│   └── payload/ng-4pro/
│       ├── ap6275p/  (dtb.img, leds-tca6507.ko, load-drivers.sh, led.service, README)
│       └── rtl8852/  (dtb.img, 8852be.ko, rtkm.ko, rtl8852bs_config, *.service, README)
└── dv-fel-s5/
    ├── dvfel-aml/  (dvfel.c 2133行, dvfel_uapi.h, package.mk, Makefile)
    └── patches/    (kodi-9900 ~ 9913, 共 14 个补丁)
```

完整源码缓存在 `/root/.codebuddy/artifact/2f8a7d30-9c21-4f0b-1d8c-03cac3c96000/forbxy-research/`（aurora 24 MB + dvfel 60 MB）。

---

## 五、建议的下一步（需用户授权）

| 优先级 | 行动 | 预期收益 | 风险 |
|---|---|---|---|
| P0-1 | 把 `leds-tca6507.ko` 改造为源码树 package 编译，在 `script.dune-settings` 增加灯条页 | 补齐 4Pro 灯条控制 | 需实机验证 I2C 绑定 |
| P0-2 | 移植安卓蓝牙配对导入到 `script.dune-settings` | 原厂遥控器蓝牙配对可直接导入 | fscrypt/TEE 复杂，需实机验证 |
| P0-3 | 实机确认 4Pro 无线版本（rev A/B/C 博通 or rev D Realtek） | 决定是否需要双 DTB | 需用户在设备上执行 `lspci` |
| P1 | 关闭移植，仅归档 FEL 补丁作参考 | 避免数月无效投入 | 无 |
| -general | 在当前镜像基础上继续维护，不切换源码线 | 保住全部定制成果 | 无 |

**所有源码树变更都需要你明确授权后才会执行。** 当前未改动任何现有源码。
