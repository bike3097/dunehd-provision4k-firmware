# 其他功能架构与精简设计 — 腾讯极光4 Pro 蓝光机

> ⚠️ **基线变更注记（2026-12-05）**：文中 `CoreELEC-src/...`（NE 5.4 源码树内副本）已删除；当前基线为 `CoreELEC-cpm/`（内核4.9）。独立成果（皮肤/门禁/脚本/DTS）未受影响；NE 独占定制存档见 `backup/ne-custom-archive/`。

> **生成日期**：2026-12-05
> **定制目标**：CoreELEC 21.3-Omega / Kodi 21 / Kernel 5.4.210，仅 A4111 可用
> **本文定位**：用**系统架构视角**梳理"其他功能"（Phase 5 深度减肥与 Phase 3 设备绑定）的分层、模块划分、保留/裁剪边界，并修正上一轮"文档承诺但不生效"的死配置。
> **配套文档**：`DEVELOPMENT_PLAN.md`（主控）、`FUNCTION_COMPARISON.md`（三方功能对比）、`device-guard/README.md`（设备绑定）

---

## 一、架构总览（系统架构师视角）

### 1.1 架构模式

```
分层架构 + 启动链门禁 + 单一可信来源
```

| 维度 | 设计决策 |
|------|----------|
| **模式** | 五层纵向分层（引导层→内核层→驱动层→应用服务层→UI 层），每层只保留蓝光播放必需能力 |
| **设备绑定** | 四层门禁（L1~L4），**共用同一份 allowlist** 与同一套比对逻辑（单一可信来源） |
| **精简边界** | 驱动以腾讯原厂 `modules.load` 为白名单；功能以 Dune 蓝光机固件为对齐基准 |
| **数据模型** | 指纹 JSON（schema 约束）+ 白名单 JSON（编译进只读启动链） |
| **容量/体积** | 内核 config 精简约 67 项、附加驱动 15→2、Kodi 网络服务关 9 项、皮肤 12MB 内嵌 |

### 1.2 五层模块划分

```
┌─────────────────────────────────────────────┐
│ L5 UI 层        skin.dunehd（编译进镜像）+ 开机 logo      │  ← 1:1 仿 Dune
├─────────────────────────────────────────────┤
│ L4 应用服务层   Kodi 核心播放器 + libbluray + SMB/NFS + CEC │  ← 精简 addon
├─────────────────────────────────────────────┤
│ L3 驱动层       dovi.ko / dhdpci / amvdec_* / mali / vpu   │  ← 白名单 40 个
├─────────────────────────────────────────────┤
│ L2 内核层       5.4.210 精简 config（关 67 项）+ 内置解码    │  ← DTS/DTB 白名单
├─────────────────────────────────────────────┤
│ L1 引导层       U-Boot + 目标 DTB + 开机 logo + 设备绑定门禁 │  ← 只留 A4111
└─────────────────────────────────────────────┘
         ↕ 贯穿：device-guard 四层门禁（单一可信来源）
```

**依赖方向**：上层依赖下层，反向独立；设备绑定横切所有层。

---

## 二、本轮修复：死配置 → 真实生效（系统化定位结果）

上一轮文档承诺了多项精简，但系统化定位发现**三处补丁指向不存在的路径/变量**，实际不生效。本轮逐一修复：

| # | 现象（文档承诺） | 证据（根因） | 修复 |
|---|------------------|--------------|------|
| 1 | `01-slim-addons.patch` 移除流媒体/游戏 addon | 目标 `projects/Amlogic/kodi.mk` **不存在**；变量 `KODI_ADDITIONAL_DEPENDS` 全树不存在；且 CoreELEC 21.3 默认**不打包**这些 addon | 重写补丁，改为在设备级 `package.mk` 的 `post_makeinstall_target` 删除残留在线仓库/屏保/天气 addon 并同步清理 manifest |
| 2 | `02-default-skin.patch` 设默认皮肤 | 目标 `projects/Amlogic/image/.../guisettings.xml` **不存在**；真实机制是设备级 `.../devices/Amlogic-ne/packages/mediacenter/kodi/config/guisettings.xml` 经 `xml_merge.py` 合并 | 修改真实文件加入 `lookandfeel.skin=skin.dunehd`，补丁由 `diff` 重新生成 |
| 3 | `03-boot-logo.patch` 替换开机画面 | 补丁只创建 README，**不生效**；真实链路是 `splash/Amlogic-ne/${DEVICE_BOOT_LOGO}` → u-boot → mkimage | 部署 logo 到 `splash/Amlogic-ne/`，在 Generic 分支设 `DEVICE_BOOT_LOGO`，补丁重新生成 |
| 4 | extra/ 只留必需驱动 | 目录仍含 `8822cs.ko`（Dune SDIO WiFi，4Pro 不用）、`amvenc_multi/jpegenc/encoder.ko`（编码） | 移入 `extra/_removed/`，加白名单 README，deploy.sh 加校验 |
| 5 | skin.dunehd 进镜像 | 皮肤只靠部署脚本装 `/storage`，**无 package.mk**，不进编译链 | 新增 `package.mk` 编译进镜像，加入 `ADDITIONAL_PACKAGES` |
| 6 | device-guard Phase 1/3 产出 | 目录**完全不存在** | 建立 schema / allowlist 模板 / 采集脚本 / L2L4 门禁 / 测试骨架 |

> **验证**：三个 patch 均由 `diff` 从真实源码生成，`git apply --reverse --check` 全部通过（patch 与源码一致）；所有 shell `sh -n`、XML 解析、JSON 校验、门禁 mock 测试全部通过。

---

## 三、分层功能矩阵（保留 / 裁剪）

### 3.1 L1 引导层

| 功能 | 决策 | 依据 |
|------|------|------|
| 目标 DTB `sc2_s905x4_tencent_aurora4pro.dtb` | ✅ 保留（唯一内置） | 精确匹配 4Pro 硬件，兼作设备绑定第一道锁 |
| 其他机型 DTB / multidtb | ❌ 裁剪 | 设备绑定 + 节省空间 |
| 开机 logo（Dune 风格 1920×1080 8bit BMP.gz） | ✅ 保留 | 1:1 仿 Dune 开机画面 |
| L1 U-Boot + 镜像签名 | ✅ 启用（Phase 3） | 防替换 initramfs |

### 3.2 L2 内核层

| 功能 | 决策 | 依据 |
|------|------|------|
| 解码 `CONFIG_AMLOGIC_MEDIA_*`（内置） | ✅ 保留 | 蓝光/4K 硬解核心 |
| WiFi `BRCMFMAC` + `BRCMFMAC_PCIE` | ✅ 保留（PCIe 已开启） | 4Pro BCM43752 PCIe |
| 有线 `DWMAC_MESON` + `MESON_GXL_PHY` | ✅ 保留 | 内置 RGMII PHY 千兆 |
| DV 内核框架 + `libdovi` | ✅ 保留 | Kodi 21.3 原生 DV 支持 |
| DVB/tuner/CAM、摄像头、全家桶 WiFi、编码 | ❌ 裁剪（约 67 项） | 蓝光机无 tuner/摄像头/编码 |

### 3.3 L3 驱动层（extra/ 白名单 40 个）

| 分类 | 保留 | 裁剪 |
|------|------|------|
| 解码 | `amvdec_*` 全系 + 配套（32） | — |
| WiFi | `dhdpci.ko`（PCIe） | `8822cs.ko`（SDIO，物理不匹配） |
| GPU/显示 | `mali.ko`、`vpu.ko` | — |
| DV | `dovi.ko` + `dovi_fw.bin` | — |
| 系统 | `aml_aucpu`、`aml_chcon`、`firmware`、`stream_input` | — |
| 编码 | — | `amvenc_multi`、`jpegenc`、`encoder` |

### 3.4 L4 应用服务层

| 功能 | 决策 | 依据 |
|------|------|------|
| Kodi 播放器 + `libbluray` + BD-J | ✅ 保留 | 蓝光核心 |
| SMB/NFS（海报墙读 NAS） | ✅ 保留 | 片源入口 |
| HDMI-CEC | ✅ 保留 | 电视遥控联动 |
| 字幕（PGS/VOB/ASS/SRT）、章节/音轨切换 | ✅ 保留（Kodi 原生） | 播放必需 |
| AirPlay/AirTunes/UPnP/MySQL/Web/AVAHI/PulseAudio/Entware | ❌ 裁剪（9 项） | 蓝光机不需要 |
| 在线插件仓库、屏保、天气、可视化 | ❌ 裁剪（本轮修复） | 离线使用，避免误装 |

### 3.5 L5 UI 层

| 功能 | 决策 | 依据 |
|------|------|------|
| `skin.dunehd`（主界面 3×2 / 海报墙 / 播放页 / 详情页） | ✅ 保留（编译进镜像） | 1:1 仿 Dune |
| Estuary 内置皮肤 | ❌ 裁剪 | 减肥 |
| Dune 原生 `.aai` 图标转 PNG（824 个） | ✅ 保留 | 素材 1:1 |

---

## 四、设备绑定横切设计（单一可信来源）

```
                allowlist.json（编译进只读启动链）
                          │
        ┌─────────────────┼─────────────────┐
        ▼                 ▼                 ▼
   L2 initramfs      L3 内核层          L4 autostart
   device_guard.sh   dtb/cmdline       device_guard.sh
   （主力门禁）       （二次校验）        （兜底日志）
        └─────────────────┼─────────────────┘
                          ▼
              L1 U-Boot + 签名（最高强度）
```

- **可信根**：eMMC manfid/name（出厂固化）+ Broadcom PCIe VID:DID（硬件枚举）
- **不用 DTB**：dtb.img 可被覆盖，仅作辅助
- **失败策略**：静默阻断（非 A4111 停在授权提示）
- **本轮已建骨架**：`device-guard/`（schema / allowlist 模板 / 采集脚本 / 门禁逻辑 / 测试）
- **待实机**：指纹采集、L1/L2/L3 实机验证

> 本轮系统化定位发现并修复了门禁脚本中一处**"return 被覆盖导致失败放行"**的致命 bug，并加入 mock 回归测试。详见 `device-guard/README.md`。

---

## 五、容量 / 瘦身统计

| 指标 | 精简前 | 精简后 | 依据 |
|------|--------|--------|------|
| 内核 config 启用驱动 | 基线 | -67 项 | `amlogic-ne-slim.sh` |
| 附加驱动包 | 15 项 | 2 项 | `options`：`gpu-aml media_modules-aml` |
| extra/ .ko | 44 个 | 40 个 | 移出 4 个编码/SDIO WiFi |
| Kodi 网络服务 | 默认全开 | 关 9 项 | `options` 设备覆盖 |
| 在线仓库/屏保/天气 addon | 默认装 | 移除 | 本轮 01 patch |
| 皮肤 | Estuary | skin.dunehd（12MB 内嵌） | 本轮 package.mk |
| DTB | 多机型 | 仅 1 个目标 DTB | DTS 白名单 |

---

## 六、风险与未覆盖范围

| 风险 | 阶段 | 缓解 |
|------|------|------|
| brcmfmac 开源驱动能否驱动 BCM43752 PCIe | 4 | 实机验证，不行则外挂 `dhdpci.ko` |
| dovi.ko vermagic（5.4.61）vs 内核（5.4.210） | 4 | insmod 验证，不行则重编/换模块 |
| allowlist 字段待实机采集（现为 TODO 占位） | 1/3 | Phase 1 采集后填入，禁止推测 |
| L1 U-Boot + 签名工程量 | 3 | 已决策启用，预留 1~2 天 |
| BD-J 菜单依赖外部 JRE | 4 | Dune bluco.jar 无法复用，Kodi libbluray 受限 |

**未覆盖**（无法在沙箱验证）：所有实机启动、驱动 insmod、设备绑定门禁、网口千兆、DV FEL 播放。

---

## 七、改动文件索引（本轮）

| 文件 | 改动 |
|------|------|
| `build-custom/patches/01-slim-addons.patch` | 重写：真实生效的 addon 精简 |
| `build-custom/patches/02-default-skin.patch` | 重写：指向设备级 guisettings.xml |
| `build-custom/patches/03-boot-logo.patch` | 重写：指向真实 splash 链路 |
| `CoreELEC-src/.../kodi/package.mk`（+ `.aurora-orig`） | 设备级 addon 精简 |
| `CoreELEC-src/.../kodi/config/guisettings.xml`（+ `.aurora-orig`） | 默认皮肤 |
| `CoreELEC-src/.../bootloader/subdevice_config.sh`（+ `.aurora-orig`） | DEVICE_BOOT_LOGO |
| `CoreELEC-src/distributions/CoreELEC/splash/Amlogic-ne/` | Dune logo + splash |
| `CoreELEC-src/.../packages/mediacenter/skin.dunehd/` | 新增皮肤 package + files |
| `CoreELEC-src/.../Amlogic-ne/options` | 加 `skin.dunehd` 到 ADDITIONAL_PACKAGES |
| `extra/` + `extra/_removed/` + `extra/README.md` | 驱动白名单 |
| `scripts/deploy.sh` | 白名单校验 |
| `device-guard/`（全套） | 设备绑定骨架 |

---

*本文为功能架构与精简主控文档，随阶段推进更新。所有实机相关值以 Phase 1 采集为准。*
*创建时间: 2026-12-05*
