# Dune HD Pro Vision 4K 定制固件

> 面向 **腾讯极光 4 Pro（A4111 / Amlogic S905X4-J / Meson SC2）** 的自研蓝光播放器固件。基于 CoreELEC 21.3 Omega + Kodi 21.3，对标 Dune HD Pro Vision 4K（tv184a，同平台），界面品牌保留 DuneHD。

![version](https://img.shields.io/badge/version-1.0.1R1beta15-blue)
![platform](https://img.shields.io/badge/platform-S905X4--J%20%7C%20CoreELEC%2021.3-green)
![kernel](https://img.shields.io/badge/kernel-4.9.269-orange)
![kodi](https://img.shields.io/badge/Kodi-21.3-ef5da8)
![status](https://img.shields.io/badge/status-beta-yellow)
![license](https://img.shields.io/badge/license-GPL--2.0-blueviolet)
![language](https://img.shields.io/badge/language-中文-orange)

把一台通用 Android 电视盒子改造成**开箱即用的 Dolby Vision 蓝光播放器**：DV FEL 双层、VS10 画质、正版蓝光整链、源码音频透传，保留 DuneHD 品牌界面，同时收敛掉一切不必要的服务与标识。

---

## 目录

- [为什么做这个项目](#为什么做这个项目)
- [功能特性](#功能特性)
- [系统架构](#系统架构)
- [硬件支持](#硬件支持)
- [快速开始](#快速开始)
- [从源码构建](#从源码构建)
- [目录结构](#目录结构)
- [文档索引](#文档索引)
- [版本与发布](#版本与发布)
- [合规与许可](#合规与许可)
- [已知边界](#已知边界)
- [免责声明](#免责声明)

---

## 为什么做这个项目

腾讯极光 4 Pro 与 Dune HD Pro Vision 4K 共用同一套 Amlogic ohm 平台（bootloader 完全一致），硬件仅 WiFi / PHY 选型不同，内核代码库相同。本项目的目标不是"在盒子上装 Kodi"，而是**复刻 Dune HD 蓝光机的完整体验**：

- **开箱即用的 DV**：内置从原厂固件提取的 dovi5 blob，开机自动校验补齐成 `dovi5.ko`，用户无需自行寻找 5 内核驱动。
- **忠实还原的品牌与交互**：DISTRONAME 统一为 DuneHD，关于页、菜单、OSD、开屏画面按原厂对齐。
- **安全的远程控制**：8080 JSON-RPC 通道**默认关闭**，开启必须配置用户名和密码。
- **可维护、可复现**：版本单一真值、大文件白名单、发布 SOP、逐版文档索引，全部纳入版本控制。

> 设计红线：**不动 5.15 版 dovi blob、DTB 与任何 `.ko` 二进制**；8080 默认关闭且开启需认证；版本号全局单一来源。详见 [RELEASE_SOP.md](docs/decision/RELEASE_SOP.md)。

---

## 功能特性

### 画质与 Dolby Vision
- **DV FEL 双层 + VS10**：按片源与电视能力在 SDR / DV / HDR10+ 间选择输出路径，设置中可选 DV 调校档位。
- **HDR10+ 优先级**：HDR10+ 电视播放同时带 HDR10+ 与 DV 的片源时保持原生直通，不走 DV 转换。
- **AI PQ 画质**：自研画面增强插件，默认关闭，按需开启。
- **片源信息角标**：tinyppi 插件在 OSD 显示片源 HDR/DV 类型。

### 音频
- **源码透传全开**：AC3、E-AC3、DTS、DTS-HD MA、TrueHD 直通，HDMI 与光纤 SPDIF 均可输出，正版蓝光的 DTS-HD MA / TrueHD 不再被降级为 PCM。
- **存量升级迁移**：老用户 `/storage` 中旧 ALSA 设备名格式启动时按 id 自动纠正，透传项自动补齐，幂等且不改动其它设置。
- **声道默认 2.0**：规避 surround71 下 PCM fd 竞态导致的写入报错。

### 播放与内容
- **正版蓝光整链**：libbluray + libaacs + libbdplus 打通，内置 63.7 MB / 190846 条 `KEYDB.cfg`，BD-J、HDMV、MVC、3D 均可读取。
- **AV1 4K@60**、HDMI 2.1 eARC。
- **NAS 海报墙**：SMB / NFS 读片，海报索引与预告片关联完整。

### 系统与可靠性
- **官方设置插件**：使用 CoreELEC 21.3 自带的 `service.coreelec.settings`，网络、服务、系统、更新、备份恢复、恢复出厂均走官方设置。
- **开机自愈三件套**：`boot-trace` 记录启动轨迹、`skin-selfheal` 清理旧皮肤残留、`webserver-selfheal` 在 Kodi 启动前校正 8080 设置。
- **默认开启 SSH**，开屏画面为原厂黑底 DUNE HD + LOADING（24bit 位深，无花屏）。
- **WiFi 自愈**：BCM / AP  PCIe WiFi 6，开机探测与重扫自愈。
- **8080 远程控制**：默认关闭；开启需在官方设置中配置用户名与密码，仅暴露 JSON-RPC。

### 两种交付包
| 包 | 用途 |
|---|---|
| `*.tar` | OTA / Recovery 升级包 |
| `*-Generic.img.gz` | 整盘刷机包 |

---

## 系统架构

> 本节按系统架构视角给出分层模式、模块边界、数据治理与容量要点；完整论证见 [docs/decision/](docs/INDEX.md)。

### 架构模式：五层递进

系统按"越往下越接近硬件、越往上越接近用户"分为五层，每层只依赖其下层的稳定接口：

```mermaid
flowchart TB
    L4["L4 交付层<br/>tar 升级包 · img.gz 刷机包 · GitHub Releases · 静态发布站"]
    L3["L3 应用与交互层<br/>Kodi 21.3 · skin.estuary.modv2 · 自研插件(AI PQ/tinyppi) · 8080 JSON-RPC · 自愈脚本"]
    L2["L2 运行时与系统层<br/>CoreELEC 21.3 Omega · init.d · 音频透传 · Webserver 认证"]
    L1["L1 内核与驱动层<br/>Linux 4.9.269 · DTS/DTB · dovi5 blob · WiFi/蓝牙/以太网白名单驱动"]
    L0["L0 硬件底座<br/>S905X4-J (SC2) · 4GB LPDDR4 · 64GB eMMC · AP6275P WiFi6"]

    L0 --> L1 --> L2 --> L3 --> L4
```

**分层约束**：自研改动尽量落在 L3（插件 / 脚本 / 皮肤）与 L2（配置 / init.d）；L1 的二进制 blob、DTB、`.ko` 属冻结区，改动需单独授权并全量回归。

### 模块划分

| 模块 | 职责 | 是否参与构建 |
|---|---|---|
| `CoreELEC-cpm/` | CE 源码树 + 自研包与补丁 + 内核 config（内层独立 git，源码主线） | ✅ 构建真源 |
| `build-custom/` | 构建期覆盖文件（历史残留层） | ❌ 不参与当前编译 |
| `dune-firmware/` | 原厂分区表、关键二进制、解包脚本 | ❌ 仅取证 |
| `firmware-analysis/` | 字符串提取、差异清单、分析脚本 | ❌ 仅取证 |
| `forbxy-research/` | 跨机型可复用结论 | ❌ 仅参考 |
| `boot_assets/` | 开屏图、bootlogo 源 | ✅ 打包入镜像 |
| `kernel/` `rootfs/` `board/` `extra/` `device-guard/` | 早期自研内核 / rootfs / 设备守护实验产物 | ❌ 历史保留 |
| `scripts/` | 构建、部署、审计、贴图生成、自检工具 | ✅ 部分参与 |
| `docs/` | 一切给人看的文字（报告 / 决策 / 手册） | ❌ 文档 |

### 数据模型与单一真值

三条硬规矩贯穿全仓库：

1. **源码仓库只放"能重编出镜像的东西"**：删掉后镜像仍能编出 → 就是产物或取证物，走白名单或放 `docs/`。
2. **版本号只有一个来源**：`CoreELEC-cpm/projects/Amlogic-ce/devices/Amlogic-ng/options` 中的 `DUNE_RELEASE_TAG` 是唯一真值，`CUSTOM_VERSION` / 镜像名 / release-notes 全部引用它。
3. **单文件入库上限 5 MB**（超了登记到 [BINARIES.md](BINARIES.md)），**超过 50 MB 一律禁止入库**。

文档侧用 [docs/INDEX.md](docs/INDEX.md) 维护"哪份报告仍说真话"的五分类有效性表；二进制侧用 [BINARIES.md](BINARIES.md) 登记白名单与剔除记录。

### 容量提示

| 项 | 量级 | 说明 |
|---|---|---|
| 仓库总体积 | 约 480 MB（Gitee GC 后） | 内层约 5.2 万 commits，外层 42 commits |
| 单文件闸门 | 5 MB 登记 / 50 MB 禁止 | 见 BINARIES.md |
| `KEYDB.cfg` | 63.7 MB | 上游 CoreELEC 自带，剔除会与上游 rebase 冲突，保留 |
| 中文字体 | 15.7 MB | R60 换为 OFL 的 Noto Sans CJK SC，构建必需 |
| 固件包 | 265 MB / 289 MB | **走 GitHub Releases，不入库** |

---

## 硬件支持

| 参数 | 值 |
|---|---|
| SoC | Amlogic S905X4-J（Meson SC2） |
| CPU | 4× Cortex-A55 @ 2.0 GHz |
| GPU | Mali-G31 MP2 |
| RAM | 4 GB LPDDR4 |
| Flash | 64 GB eMMC |
| WiFi | BCM43752 / AP6275P PCIe WiFi 6 |
| Ethernet | Amlogic 内置 RGMII PHY（MDIO 0） |
| 对标机型 | Dune HD Pro Vision 4K（tv184a，同平台） |

> 项目在 **腾讯极光 4 Pro（A4111）** 真机验证。同平台机型的移植结论见 [docs/reference/REAL_HW_INFO.md](docs/reference/REAL_HW_INFO.md)。

---

## 快速开始

### 下载

| 渠道 | 地址 |
|---|---|
| **GitHub Releases**（推荐） | https://github.com/bike3097/dunehd-provision4k-firmware/releases |
| 静态发布站 | https://a306768c82f888957.app.workbuddy.host/?sharecode=VJLRPHHBVY |

当前版本 `1.0.1R1beta15` 提供 `*.tar`（升级包，289 MB）与 `*-Generic.img.gz`（刷机包，265 MB）。下载后**务必用 `.sha256` 文件校验**，SHA 同时列在 Release Notes 中。

### 安装

1. **刷机包**：用救援/线刷工具将 `*-Generic.img.gz` 整盘写入 eMMC。
2. **升级包**：在 Recovery / OTA 中选择 `*.tar` 升级。
3. 首次开机后开启 SSH，运行真机自检脚本 `dune-selftest.sh` 验证四项核心项（DV/FEL、音频透传、WiFi、8080 口径）。

> 操作手册见 [docs/build/DEPLOY.md](docs/build/DEPLOY.md)。升级会保留 `/storage` 用户数据，但建议先备份。

---

## 从源码构建

构建需要 Linux 主机与 `aarch64-linux-gnu` 交叉工具链。

```bash
# 1. 安装交叉工具链（首次）
./scripts/toolchain.sh

# 2. 内核 / 模块 / DTB 等底层构件（早期自研入口）
make all            # 或 ./build.sh all

# 3. CoreELEC 完整镜像（当前主线，内层仓库）
cd CoreELEC-cpm
./scripts/build-dune-dual      # 构建 NG + NE 双镜像
./scripts/image release        # 生成可发布 tar / img.gz
```

版本号由 `options` 中的 `DUNE_RELEASE_TAG` 决定，无需手动改其他文件。出镜像前请逐条执行 [RELEASE_SOP.md](docs/decision/RELEASE_SOP.md) 的十步检查，任一步不合规即停止。详细构建方案见 [CORELEC_BUILD.md](docs/build/CORELEC_BUILD.md)。

---

## 目录结构

```
dunehd-provision4k-firmware/
├── README.md              ← 本文件，项目唯一入口
├── CHANGELOG.md           ← 唯一更新日志（功能变化，不含编译测试流水）
├── BINARIES.md            ← 大文件登记表与体积闸门
├── build.sh / Makefile    ← 早期自研构建入口
├── docs/                  ← 全部报告，见 docs/INDEX.md
│   ├── build/      构建、编译、迁移、上游同步
│   ├── reverse/    逆向、取证、对比、功能裁决
│   ├── fix/        修复报告（R 编号）
│   ├── decision/   决策记录、边界、仓库治理、发布 SOP
│   └── reference/  手册、硬件信息、使用说明
├── CoreELEC-cpm/          ← CE 源码树快照（构建真源，内层独立 git）
├── build-custom/          ← 构建注入层（历史残留，不参与当前编译）
├── dune-firmware/         ← 原厂解包（只留结论性材料）
├── firmware-analysis/     ← 逆向取证
├── forbxy-research/       ← 跨机型参考
├── boot_assets/           ← 开屏图、bootlogo 源
└── scripts/               ← 构建 / 部署 / 审计 / 自检工具
```

---

## 文档索引

[docs/INDEX.md](docs/INDEX.md) 维护全部技术报告的**有效性表**（仍有效 / 部分 / 已被取代），回答"哪份报告还在说真话"。常用入口：

| 想做什么 | 看哪里 |
|---|---|
| 当前固件有哪些功能、版本口径 | [CHANGELOG.md](CHANGELOG.md) |
| 某份技术报告还有效吗 | [docs/INDEX.md](docs/INDEX.md) |
| 怎么编译、怎么部署 | [docs/build/CORELEC_BUILD.md](docs/build/CORELEC_BUILD.md)、[docs/build/DEPLOY.md](docs/build/DEPLOY.md) |
| 发布流程与红线 | [docs/decision/RELEASE_SOP.md](docs/decision/RELEASE_SOP.md) |
| dev 路线、设备绑定、验收标准 | [docs/decision/DEVELOPMENT_PLAN.md](docs/decision/DEVELOPMENT_PLAN.md) |
| 大文件为什么入库、体积闸门 | [BINARIES.md](BINARIES.md) |

---

## 版本与发布

- **对外版本**：`1.0.1R1beta15`（对标 Dune HD 官方 `260724_0207_r24`）。
- **内部修订**：R 编号为开发/审计序号，不对外；`beta` 为发布通道。
- **版本真值**：唯一来源为 `options` 中的 `DUNE_RELEASE_TAG`。
- **发布记录**：每次发布的包、SHA、更新日志见 [GitHub Releases](https://github.com/bike3097/dunehd-provision4k-firmware/releases)。
- **更新日志**：[CHANGELOG.md](CHANGELOG.md) 只记功能变化，不含编译/测试流水。

---

## 合规与许可

- **自研代码采用 GPL-2.0**，完整条款见仓库根目录 [LICENSE](LICENSE)。范围包括 DTS、defconfig、init.d 脚本、构建脚本、Python 工具与文档。
- 所有原厂二进制驱动（`.ko`）、固件分区（`.img`）等 proprietary 内容**不纳入版本控制**（唯一例外为已登记的 dovi5 blob，见 [BINARIES.md](BINARIES.md)）；它们不受本 LICENSE 授权。
- 字体**全部为 OFL 开源许可**（R60 起）：Noto Sans CJK SC、Fredoka One、Ranchers，已彻底移除此前受限字体。字体的 OFL 许可独立于本项目 GPL-2.0。
- 上游 `CoreELEC-cpm/` 内的 CoreELEC / Kodi 遵循各自许可证（GPL 系列），**不受本仓库 LICENSE 覆盖**；本项目仅在其上做定制整合。
- 品牌的保留仅用于兼容对标机型的用户体验，不构成对 Dune HD 商标权利的声明。

> 代码许可证为 GPL-2.0：这意味着基于本项目自研部分的再分发须同样以 GPL-2.0 开源。商业分发或闭源集成前请自行评估许可证兼容性。

---

## 已知边界

- **自检脚本版本**：真机自检脚本头部标注 `2.8 (R58/beta16…)`，固件当前为 `beta15`。该脚本已随 SHA `9cd4d684` 发布，改动会破坏已发版同口径，按发布 SOP 记录，**在下一个发版窗口统一修正**。
- **8080 通道**：默认关闭；早期文档曾描述"免密"，已废止。现行口径为开启必须配置用户名与密码，仅 JSON-RPC。
- **历史大文件**：98.5 MB APK blob 仍在 git 历史中，剔除属重写历史的不可逆操作，需单独授权；当前 Gitee GC 后仓库约 480 MB，远低于配额。

---

## 免责声明

本项目为个人技术研究与固件定制成果，**非 Dune HD、腾讯或 CoreELEC 官方产品**。刷机有风险，操作前请完整备份并确认设备型号。固件按"现状"提供，不附带任何明示或暗示担保；因使用本固件造成的设备损坏、数据丢失或版权纠纷，作者不承担责任。所有引用来源与第三方组件，请在重要场景下自行核验其时效性与许可状态。

---

基于 Amlogic S905X4-J（Meson SC2）· ohm 参考设计 · CoreELEC 21.3 Omega
