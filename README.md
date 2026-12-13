# Tencent Aurora 4 Pro — 自研蓝光播放器项目

> 腾讯极光盒子 4 Pro (A4111, Amlogic S905X4-J / Meson SC2) 自研蓝光播放器固件
> 支持 Dolby Vision FEL 双层、AV1 4K@60、HDMI 2.1 eARC
> 对标 Dune HD Pro Vision 4K（tv184a，同平台），界面品牌保留 DuneHD。

## 硬件

| 参数 | 值 |
|------|------|
| SoC | Amlogic S905X4-J (Meson SC2) |
| CPU | 4× Cortex-A55 @ 2.0 GHz |
| GPU | Mali-G31 MP2 |
| RAM | 4GB LPDDR4 |
| Flash | 64GB eMMC |
| WiFi | BCM43752 / AP6275P PCIe WiFi 6 |
| Ethernet | Amlogic 内置 RGMII PHY (MDIO 0) |

## 快速入口

| 想做什么 | 看哪里 |
|---|---|
| 这个仓库是什么、目录怎么分工 | 本文件下方「目录职责」 |
| 某份技术报告还有效吗 | [docs/INDEX.md](docs/INDEX.md) |
| 当前固件有哪些功能、版本口径 | [CHANGELOG.md](CHANGELOG.md) |
| 大文件为什么入库、体积闸门 | [BINARIES.md](BINARIES.md) |
| 怎么编译、怎么部署 | [docs/build/CORELEC_BUILD.md](docs/build/CORELEC_BUILD.md)、[docs/build/DEPLOY.md](docs/build/DEPLOY.md) |
| dev 路线、设备绑定、验收标准 | [docs/decision/DEVELOPMENT_PLAN.md](docs/decision/DEVELOPMENT_PLAN.md) |

## 目录职责（三条硬规矩）

**规矩一：源码仓库只放"能重编出镜像的东西"。** 删掉它镜像还能编出来 → 就是产物或取证物，走白名单或放 docs/。
**规矩二：版本号只有一个来源。** `CoreELEC-cpm/projects/Amlogic-ce/devices/Amlogic-ng/options` 里的 `DUNE_RELEASE_TAG` 是唯一真值。
**规矩三：单文件入库上限 5 MB，超了登记到 [BINARIES.md](BINARIES.md)；超过 50 MB 一律禁止入库。**

| 目录 | 放什么 | 不放什么 |
|---|---|---|
| `CoreELEC-cpm/` | CE 源码、自研包与补丁、内核 config | 编译产物（.ko/.o/BUILD/.stamp） |
| （已移除）`skin.dunehd/` | 旧皮肤源已于 R62 物理删除（R10 下线，历史残留，不参与编译）；如需恢复从 git 历史检出 | 不再保留目录；当前皮肤在 `CoreELEC-cpm/.../kodi-theme-modv2/` |
| `build-custom/` | 构建期覆盖文件（历史残留层） | 需要长期维护的源 |
| `dune-firmware/` | 原厂分区表、关键二进制、解包脚本 | 整包 APK、完整 rootfs |
| `firmware-analysis/` | 字符串提取、差异清单、分析脚本 | 中间 dump |
| `forbxy-research/` | 别的机型的可复用结论 | 可直接编译的完整树 |
| `boot_assets/` | 开屏图、bootlogo 源 | 生成的 .img |
| `docs/` | 一切给人看的文字（报告/决策/手册） | 可执行代码 |

当前镜像默认皮肤是 **skin.estuary.modv2**（源码 `CoreELEC-cpm/packages/mediacenter/kodi-theme-modv2/`）；自研 `skin.dunehd` 已于 R10 下线，旧皮肤源两份目录（顶层 + `build-custom/packages/`）在 R62 物理删除，仅保留 git 历史。

## 目录结构

```
blu-ray-player-system-backup/
├── README.md              ← 本文件，唯一入口
├── CHANGELOG.md           ← 唯一更新日志（功能变化，不含编译测试流水）
├── BINARIES.md            ← 大文件登记表
├── Makefile / build.sh    ← 构建入口
├── docs/                  ← 全部报告，见 docs/INDEX.md
│   ├── build/      构建、编译、迁移、上游同步
│   ├── reverse/    逆向、取证、对比、功能裁决
│   ├── fix/        修复报告（R 编号）
│   ├── decision/   决策记录、边界、仓库治理
│   └── reference/  手册、硬件信息、使用说明
├── CoreELEC-cpm/          ← CE 源码树快照（构建用的真东西，内层独立 git）
├── build-custom/          ← 构建注入层（历史残留，不参与当前编译；原 skin.dunehd 副本已删）
├── dune-firmware/         ← 原厂解包（只留结论性材料）
├── firmware-analysis/     ← 逆向取证
├── forbxy-research/       ← 跨机型参考
├── boot_assets/ board/ kernel/ rootfs/ device-guard/ extra/ firmware-flash/ scripts/
```

## 关键技术发现

Dune HD Pro Vision 4K (tv184a) 与腾讯极光 4 Pro (ohm) 共用同一套 Amlogic ohm 平台基础，bootloader 完全一致 (01.01.210312)。两者仅硬件选型不同（WiFi / PHY），内核代码库相同。

Dune 的 `.aai` 私有图标格式已破解（8 字节头 + BGRA 像素），824 个图标可用 `scripts/aai2png.py` 无损转 PNG，供 Kodi 皮肤直接使用。

**dovi.ko 资源**（迁 CE-NG 4.9 用，见 [docs/reverse/DOVI_KO_OPTIMIZATION_REPORT.md](docs/reverse/DOVI_KO_OPTIMIZATION_REPORT.md)）：`dovi_s905x4_ce-ng.ko` 为 CE-NG 推荐（vermagic 4.9.y / SC2 / stb2.4）。当前固件内置 5.15.170-android14 dovi5 blob（patch 成 vermagic 4.9.269），红线：不动 blob、不改 dtb、不替换 .ko。

## 发布 SOP（每次出镜像照做）

见 [docs/decision/RELEASE_SOP.md](docs/decision/RELEASE_SOP.md)：① 同步基线 → ② 版本三处一致 → ③ 体积闸门 → ④ 禁用类型闸门 → ⑤ 字体引用一致性 → ⑥ 贴图重生成 → ⑦ 编译回读 → ⑧ 真机四项自检 → ⑨ 提交 → ⑩ 更新 INDEX/CHANGELOG。任一步不合规就停。

## 合规说明

本仓库仅包含自研代码（DTS、defconfig、init.d 脚本、构建脚本）和公开硬件规格文档。所有原厂二进制驱动 (.ko)、固件分区 (.img) 等 proprietary 内容不纳入版本控制。字体全部为 OFL 开源许可（R60 起）。

---

基于 Amlogic S905X4-J (Meson SC2) · ohm 参考设计
