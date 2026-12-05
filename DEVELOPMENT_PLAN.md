# 腾讯极光4 Pro (A4111) 精简蓝光固件 — 分阶段开发计划

> ⚠️ **基线变更注记（2026-12-05）**：本文写的 `CoreELEC-src/`（NE 5.4）源码已删除，当前基线为第三方 `CoreELEC-cpm/`（cpm-code/CoreELEC master，内核4.9 + xbmc DV/VS10 fork）。NE 独占定制存档见 `backup/ne-custom-archive/options.ne.custom`；迁移状态见 `NG_MIGRATION.md`。本文 NE 时期记录保留作历史取证。

> **主控文档**。本项目的所有开发按本文阶段顺序推进，每阶段有明确产出与验收标准，最终交付一套**完整、可刷机、深度精简**的固件。
>
> **两条硬约束**（贯穿全部阶段）：
> 1. **功能精简**：以 CoreELEC 21.3-Omega / Kodi 21（Linux 5.4）为基础，移除一切非蓝光播放功能，1:1 还原 Dune HD Pro Vision 4K 界面（素材用蓝光机内置资源）。
> 2. **设备绑定**：最终固件**只能在腾讯极光4 Pro (A4111) 上运行，其余盒子无法使用**。

---

## 0. 本轮范围与文档状态

| 项 | 说明 |
|----|------|
| **本轮（当前）** | **只完善开发文档**：确立阶段路线、设备绑定方案、验收口径。不修改任何代码/脚本/补丁。 |
| **后续阶段** | 按本文 Phase 1 → Phase 8 逐阶段实施，每阶段开始前须确认上一阶段验收通过。 |
| **实施环境** | 完整镜像编译在 x86_64 Linux（Ubuntu 22.04+，~50GB 磁盘、8GB+ 内存）上进行；沙箱只负责文档、素材处理与验证。 |
| **实机依赖** | 设备指纹采集（Phase 1）、启动验证（Phase 2/3/8）必须在目标 A4111 真机上操作，无法在沙箱完成。 |

### 术语

| 简称 | 含义 |
|------|------|
| **A4111 / 极光4 Pro / 目标机** | 腾讯极光盒子 4 Pro，创维小湃代工，S905X4-J / Meson SC2 / ohm |
| **Golden fingerprint** | 在目标机上采集、作为绑定基准的硬件指纹（白名单） |
| **型号级绑定** | 只允许 A4111 型号运行，同型号任意个体均可（**默认推荐**） |
| **个体级绑定** | 一机一码，只允许采集过指纹的具体那一台运行 |
| **门禁 / Guard** | 启动过程中校验硬件指纹、不匹配则阻断启动的机制 |

---

## 1. 设备绑定专项设计（本轮确立，后续实施）

### 1.1 需求边界 — 先明确"其余盒子"指什么

设备绑定有两个粒度，**必须先定清楚**，否则方案会做偏：

| 粒度 | 含义 | 符合"其余盒子无法使用"？ | 副作用 | 建议 |
|------|------|--------------------------|--------|------|
| **型号级**（默认） | 只有 A4111 能启动；Dune、Ugoos、Homatics、通用 S905X4 盒子全部拒绝 | ✅ 符合（"其余盒子"= 其他型号） | 同型号的另一台 A4111 也能用 | **推荐** |
| **个体级** | 只有采集过指纹的那一台 A4111 能启动 | ✅ 更强 | 同型号换机、换主板、刷机后需重新授权 | 仅在需要"一机一码"时启用 |

> **决策（2026-12-05 已拍板）**：采用**型号级绑定**（默认），**并启用 L1 U-Boot 绑定 + 镜像签名**（最高强度，防替换 initramfs）。若后续要求"一机一码"，在 Phase 1 把白名单从型号字段升级到个体唯一 ID 即可，架构不变。

### 1.2 硬件指纹源清单（基于固件实锤，实施时实机核对）

指纹选取原则：**优先只读、出厂固化、不受刷机/DTB 覆盖影响**的标识。

| 指纹项 | 读取路径（Linux 5.4 / CoreELEC） | 唯一性 | 层级 | 可被覆盖？ | 用途 |
|--------|-----------------------------------|--------|------|-----------|------|
| **eMMC CID** | `/sys/block/mmcblk0/device/cid` | 个体唯一（前段型号、后段序列号） | 个体 | 否（出厂固化） | 个体级绑定核心 |
| **eMMC 厂商/型号** | `device/manfid`、`device/name` | 型号级 | 型号 | 否 | 型号级绑定 |
| **SoC eFuse Chip ID** | `/sys/class/misc/amlcpuinfo/*`（具体节点实机确认） | 个体唯一 | 个体 | 否（eFuse 熔断） | 最强个体绑定 |
| **烧录 MAC** | `/sys/class/net/eth0/address` | 个体唯一 | 个体 | 否（eFuse） | 个体级辅助 |
| **DTB model** | `/proc/device-tree/model` | 型号级 | 型号 | ⚠️ 可被 U 盘 dtb 覆盖 | 型号级辅助，不单独依赖 |
| **DTB compatible** | `/proc/device-tree/compatible` | 平台/型号级 | 型号 | ⚠️ 可覆盖 | 内核层校验 |
| **WiFi PCIe 设备** | `lspci -nn`（BCM43752，VID `0x14E4`） | 型号特征 | 型号 | 否（硬件枚举） | 型号级特征（其他盒子是 SDIO RTL，物理不同） |
| **以太网 PHY** | DTB `internal_phy=<0x02>`（内置 RGMII） | 型号特征 | 型号 | ⚠️ 可覆盖 | 型号级特征（Dune 是外置 PHY） |

> **关键结论**：
> - 型号级指纹用 **eMMC 厂商/型号 + BCM43752 PCIe 枚举 + 内置 RGMII PHY** 三者组合——其他 S905X4 盒子至少有一项不符（它们的 WiFi 多为 SDIO RTL、PHY 多为外置）。
> - 个体级指纹用 **eMMC CID 完整值 / eFuse Chip ID / 烧录 MAC**，出厂固化、无法伪造。
> - **不能只依赖 DTB**：dtb.img 可被启动盘根目录覆盖。因此绑定的"可信根"必须落在 eMMC/eFuse 这类硬件级只读 ID 上，并要求 U-Boot / initramfs 参与校验。

### 1.3 分层校验架构（四层门禁，按强度递增）

| 层 | 位置 | 校验时机 | 强度 | 绕过难度 | 是否必做 |
|----|------|----------|------|----------|----------|
| **L1** | U-Boot / bootloader | 加载内核之前 | ★★★★★ | 需重编译 bootloader，但无法从系统内绕过 | 可选增强（最高强度） |
| **L2** | initramfs 早期脚本 | 挂载 rootfs 之前 | ★★★★☆ | 需替换 ramdisk 才能绕过 | **必做（主力）** |
| **L3** | 内核层 | 内核 init / 驱动探测 | ★★★☆☆ | 需改内核 cmdline 或 dtb | 建议 |
| **L4** | 应用层守护 | Kodi 启动后（autostart.sh） | ★★☆☆☆ | 易绕过 | 辅助（提示/日志） |

**推荐组合**：**L2 为主力门禁 + L3 内核校验 + L4 应用兜底**；若要求"绝对无法绕过"，再加 **L1 U-Boot**。四层共用同一份 Golden fingerprint 与同一套比对逻辑（保持单一可信来源）。

### 1.4 Golden fingerprint 采集与固化流程

```
目标机 A4111（首次，一次性）
  ① 运行指纹采集 → 读取 1.2 节各指纹项 → 生成 fingerprint.json
  ② 按绑定粒度抽取字段：
       型号级 → {eMMC manfid/name, PCIe VID:DID, PHY 特征}
       个体级 → + {eMMC CID, eFuse chip id, MAC} 的 SHA256
  ③ 生成 allowlist（白名单），写入固件源码树：
       packages/device-guard/files/allowlist.json
  ④ 将 allowlist 编译进 initramfs / U-Boot 环境变量（随固件走，不落在可写的 /storage）

固件启动（每次）
  ⑤ Guard 读取当前硬件指纹 → 按同样规则计算 → 与 allowlist 比对
  ⑥ 全部匹配 → 放行启动；任一项不匹配 → 按 1.5 节策略处理
```

> **注意**：白名单必须编译进**只读的启动链路**（initramfs / bootloader 环境），不能放在 `/storage` 等可写分区，否则可被篡改绕过。

### 1.5 校验失败处理策略

| 策略 | 行为 | 适用场景 | 用户体验 |
|------|------|----------|----------|
| **静默阻断（默认）** | 停在早期启动，屏幕显示"设备未授权"，不进入 Kodi | 防止固件被刷到其他盒子 | 其他盒子无法使用 ✅ |
| 重启循环 | 匹配失败即 reboot | 更强阻断 | 可能造成重启风暴，慎用 |
| 降级只读模式 | 进入受限恢复环境，仅允许回退 | 便于合法持有者恢复 | 复杂 |

> **默认采用"静默阻断"**：非 A4111 盒子启动时停在授权提示，无法进入系统；目标机正常启动。

### 1.6 反绕过与强度边界（诚实说明）

| 攻击方式 | 防护层 | 有效性 |
|----------|--------|--------|
| 换 DTB / 改 dtb.img | L2/L3 用 eMMC/eFuse 可信根 | ✅ 无效 |
| 改 /storage 里的配置 | 白名单编译进只读启动链 | ✅ 无效 |
| 替换 initramfs | L1 U-Boot 校验（若启用） | ⚠️ 未启用 L1 时存在风险 |
| 直接刷写 eMMC 克隆 | 个体级 CID/eFuse 不匹配 | ✅ 需 L1 才能完全防 |
| 硬件级 eFuse 重熔 | — | ❌ 无法防（需物理改写硬件，成本极高） |

> **结论**：**无 Secure Boot 签名链就无法做到绝对防刷**。L2+L3+L4 已能挡住"把固件 U 盘插到别的盒子直接用"这一绝大多数场景；要对抗"故意替换 initramfs/ramdisk"的攻击者，必须启用 **L1 U-Boot + 镜像签名**。是否启用 L1 在 Phase 3 开始时决策（见该阶段决策点）。

---

## 2. 分阶段开发路线总览

| 阶段 | 名称 | 核心产出 | 终点标志 |
|------|------|----------|----------|
| Phase 0 | 基线与素材固化 | 解包资源、dovi.ko、UI 素材、皮肤原型 | ✅ 已完成 |
| Phase 1 | 设备指纹采集与绑定策略定案 | Golden fingerprint、allowlist 规格、绑定粒度决策 | 白名单确定 |
| Phase 2 | 构建环境与基线编译 | 可启动的未定制 CoreELEC 镜像 | 目标机基线启动成功 |
| Phase 3 | 设备绑定植入 | L2/L3/L4 门禁（+可选 L1） | 换盒子被拒、目标机正常 |
| Phase 4 | 硬件驱动集成 | 原厂 DTB + dovi.ko + WiFi/解码驱动 | DV FEL / WiFi / 4K 正常 |
| Phase 5 | 深度减肥 | 精简后的组件清单与配置 | 无流媒体/游戏/PVR/天气 |
| Phase 6 | 皮肤与开机画面集成 | 1:1 DuneHD UI + 开机 logo | UI 与蓝光机一致 |
| Phase 7 | 完整固件编译与打包 | 可刷机 img.gz（含设备绑定） | 镜像编译产出 |
| Phase 8 | 实机验证与固化 | 验收报告、回退包、最终交付 | 全部验收通过 |

**依赖顺序**：`0 → 1 → 2 → 3 → 4 → 5 → 6 → 7 → 8`（Phase 1 与 Phase 2 可并行；Phase 3 依赖 1 和 2）。

---

## 3. 各阶段详细任务

### Phase 0 — 基线与素材固化 ✅ 已完成

**产出**（均已就位，见 `README.md`）：
- `backup/`：Dune 官方固件解包资源与清单
- `backup/extracted/dovi/dovi.ko`：DV FEL 驱动（vermagic `5.4.61-android11`）
- `scripts/aai2png.py`：824 个 `.aai` 图标无损转 PNG
- `skin.dunehd/`：Kodi 21 皮肤框架（主界面/海报墙/播放页/详情页）
- `boot_assets/`：Dune 风格开机画面
- `extra/`：45 个驱动、`scripts/`：减肥/部署/autostart、`CORELEC_BUILD.md`/`DEPLOY.md`

**验收**：已通过（XML 语法、素材引用、脚本语法检查）。

---

### Phase 1 — 设备指纹采集与绑定策略定案

**目标**：在目标机实机采集指纹，确定"型号级/个体级"，产出可信的 allowlist。

**前置**：一台可正常启动的 A4111 目标机；能进入 Linux shell（可临时用 CoreELEC U 盘启动，无需定制固件）。

**任务**：
1. **确认绑定粒度**：与需求方确认采用型号级（默认）还是个体级（1.6 节决策点）。
2. **采集指纹**：在目标机逐项读取 1.2 节指纹项，记录 `fingerprint.json`。
   - 重点核对 eFuse Chip ID 的实际读取节点（不同内核版本路径不同）。
   - 核对 BCM43752 的 PCIe VID:DID 与 eMMC manfid/name。
3. **生成 allowlist**：按粒度抽取字段，个体级对唯一 ID 取 SHA256（不明文存储）。
4. **定案失败策略**：确认默认"静默阻断"。

**产出物**：
- `device-guard/fingerprint.schema.json`（指纹字段规范）
- `device-guard/allowlist.json`（目标机白名单，个体级仅存哈希）
- `device-guard/README.md`（采集步骤与重新授权流程）

**验收标准**：
- [ ] 白名单字段均来自目标机实测，非推测
- [ ] 个体级白名单不含明文唯一 ID
- [ ] 已书面确认绑定粒度与失败策略

**风险**：eFuse 节点不可读 → 退回 eMMC CID 作为个体唯一 ID。

---

### Phase 2 — 构建环境与基线编译

**目标**：搭建 CoreELEC 源码构建环境，编译出**未经定制**但能在目标机启动的基线镜像，验证工具链与启动链路。

**任务**：
1. 按 `CORELEC_BUILD.md` 第二章拉取 `coreelec-21` 源码。
2. 安装工具链，确认磁盘/内存/网络满足。
3. 基线编译：`PROJECT=Amlogic DEVICE=Generic ARCH=aarch64 make image`。
4. 目标机 U 盘启动基线镜像，确认内核版本（`uname -r`）、eMMC/PCIe 枚举正常。

**产出物**：基线镜像 + 构建环境 + 内核版本记录（用于 Phase 4 驱动对齐）。

**验收标准**：
- [ ] 基线镜像在目标机启动，HDMI 4K@60 输出
- [ ] `uname -r` 记录归档（驱动对齐依据）
- [ ] `lspci` 能看到 BCM43752

**风险**：内核版本与 Dune `dovi.ko`（5.4.61）不一致 → 在 Phase 4 处理（重编或换模块）。

---

### Phase 3 — 设备绑定植入（硬约束落地）

**目标**：把 Phase 1 的 allowlist 植入启动链路，实现"非 A4111 无法启动"。

**前置**：Phase 1 白名单确定 + Phase 2 基线可启动。

**决策点（阶段开始时必须拍板）**：是否启用 **L1 U-Boot 绑定 + 镜像签名**？
- 启用 → 强度最高、能防替换 initramfs，但需重编译 bootloader（工作量大）
- 不启用 → L2+L3+L4 已覆盖日常场景，无法防蓄意替换 ramdisk

**任务**：
1. **L2（必做）**：在 initramfs 增加 `device_guard` 脚本，挂载 rootfs 前比对指纹，失败显示授权提示并阻断。
2. **L3（建议）**：内核层按 dtb compatible / cmdline 二次校验。
3. **L4（辅助）**：`autostart.sh` 增加校验与日志（不单独依赖）。
4. **L1（可选）**：U-Boot 阶段读取硬件 ID 比对，或镜像签名。
5. 将 allowlist 编译进只读启动链（非 `/storage`）。

**产出物**：`packages/device-guard/`（package.mk + 校验逻辑规格 + allowlist）、initramfs 集成补丁、U-Boot 补丁（若启用 L1）。

**验收标准**：
- [ ] 目标机 A4111：正常进入 Kodi
- [ ] 另一台**不同型号** S905X4 盒子：启动被阻断（停在授权提示）
- [ ] 替换 dtb.img 后：绑定依然有效（证明可信根在 eMMC/eFuse）
- [ ] 篡改 `/storage` 配置：绑定依然有效
- [ ] （个体级）另一台 A4111：被拒绝

**风险**：校验过早导致必要驱动未加载 → 调整 Guard 到合适时机。

---

### Phase 4 — 硬件驱动集成

**目标**：让精简固件完整发挥目标机硬件能力。

**任务**：
1. **DTB**：用腾讯原厂 `dt.img`（PCIe WiFi + 内置 RGMII PHY 已配好），放入镜像。
2. **dovi.ko DV FEL**：核对 vermagic 与 Phase 2 内核版本；不一致则重编或换 CoreELEC DV 专题模块。
3. **WiFi**：`dhdpci.ko`（BCM43752 PCIe）+ brcmfmac firmware。
4. **解码/GPU**：amvdec_*、mali、vpu 等按需集成。
5. autostart 固化 insmod 顺序（dovi 最先）。

**产出物**：`packages/driver/aurora-drivers/`、DTB 配置补丁、autostart.sh。

**验收标准**：
- [ ] DV FEL 双层测试片正常（dmesg 有 dovi 加载记录）
- [ ] WiFi 扫描/连接正常，千兆有线 link 1000M
- [ ] AV1 / HEVC 4K@60 硬解正常
- [ ] DTS-HD / TrueHD 直通正常

**风险**：见 `CORELEC_BUILD.md` 第六节内核版本风险。

---

### Phase 5 — 深度减肥

**目标**：移除所有非蓝光播放功能，只留核心。

**任务**：
1. 应用 `build-custom/patches/01-slim-addons.patch`（移除流媒体/游戏/天气/PVR/屏保）。
2. 内核选项裁剪（`DISABLE_VULKAN`、`DISABLE_OPENCV` 等，保留 CEC）。
3. 移除编码类驱动、DVB tuner 驱动、Dune 全家桶 WiFi 驱动。
4. 服务裁剪（按需 SSH、保留网络文件系统 SMB/NFS）。

**产出物**：减肥补丁集 + 精简组件清单。

**验收标准**：
- [ ] 无流媒体/游戏/PVR/天气插件
- [ ] 保留：Kodi 播放器、libbluray+BD-J、SMB/NFS、DV 引擎、字幕、章节/音轨切换、CEC
- [ ] 镜像体积明显下降（记录前后对比）

---

### Phase 6 — 皮肤与开机画面集成

**目标**：1:1 还原 Dune HD Pro Vision 4K 界面。

**任务**：
1. 集成 `build-custom/packages/skin.dunehd`（Phase 0 已完成皮肤主体）。
2. 设默认皮肤为 `skin.dunehd`（`02-default-skin.patch`）。
3. 替换开机 logo（`03-boot-logo.patch`：`boot-logo-1080.bmp.gz` + `oemsplash.png`）。
4. 精修各窗口（主界面/海报墙/播放页/详情页），对齐 Dune 布局与图标。

**产出物**：皮肤 package + 默认皮肤/开机画面补丁。

**验收标准**：
- [ ] 开机显示 Dune 风格 logo
- [ ] 主界面 3×2 大图标、海报墙、播放页 OSD、影片详情页与蓝光机视觉一致
- [ ] 图标为 Dune 原生素材（PNG 转换）

---

### Phase 7 — 完整固件编译与打包

**目标**：产出**完整、含设备绑定、可刷机**的精简固件镜像。

**任务**：
1. 汇总 Phase 3~6 所有补丁与 package。
2. 完整编译：`PROJECT=Amlogic DEVICE=Generic ARCH=aarch64 make image`。
3. 确认设备绑定逻辑、皮肤、驱动、减肥配置均已进入镜像。
4. 生成刷机包与校验值（MD5/SHA256）、版本说明。

**产出物**：`CoreELEC-Amlogic-ne.aarch64-21.3-Omega-A4111-slim.img.gz` + 校验清单 + 刷机说明。

**验收标准**：
- [ ] 镜像包含设备绑定（L2/L3/L4，+可选 L1）
- [ ] 镜像包含 DuneHD 皮肤与开机 logo
- [ ] 镜像体积、组件符合减肥清单
- [ ] 校验值记录完整

---

### Phase 8 — 实机验证与固化

**目标**：在目标机完成端到端验收，确认设备绑定有效且功能完整。

**任务**：
1. 刷入最终镜像（U 盘启动 → 可选 `ceemmc` 写 eMMC）。
2. **设备绑定验证**（关键）：目标机正常；其他型号盒子被拒；换 dtb 无效；改 `/storage` 无效。
3. 功能验收：DV FEL、4K 硬解、蓝光导航/BD-J、海报墙、WiFi/千兆、HDMI eARC。
4. 稳定性测试（长时间播放、休眠唤醒）。
5. 制作回退包（原厂/基线镜像），归档 Golden fingerprint 与授权流程。

**产出物**：`VALIDATION_REPORT.md`（验收报告）、回退镜像、最终交付清单。

**验收标准**：
- [ ] 目标机全部功能验收通过
- [ ] **任意其他盒子无法启动该固件**（设备绑定达标）
- [ ] 回退方案可用
- [ ] 交付清单完整（镜像 + 校验 + 文档 + 白名单）

---

## 4. 最终交付物清单（Phase 8 完成时）

| 类别 | 交付物 | 说明 |
|------|--------|------|
| 固件 | `*-A4111-slim.img.gz` | 完整精简固件，含设备绑定 |
| 绑定 | `device-guard/allowlist.json` + 校验逻辑 | 白名单与门禁（个体级仅哈希） |
| 授权 | 指纹采集/重新授权流程 | 换机时重新授权的操作说明 |
| 皮肤 | `skin.dunehd/` | 1:1 DuneHD UI |
| 驱动 | `extra/` + 集成 package | dovi.ko 等 |
| 开机 | `boot_assets/` | 开机 logo |
| 文档 | 本计划 + `CORELEC_BUILD.md` + `DEPLOY.md` + `VALIDATION_REPORT.md` | 全套说明 |
| 回退 | 原厂/基线镜像 | 恢复用 |

---

## 5. 风险登记册

| 风险 | 影响 | 阶段 | 缓解 |
|------|------|------|------|
| dovi.ko 内核版本不匹配 | DV FEL 失效 | 4 | 记录 `uname -r`，重编或换模块 |
| eFuse 节点不可读 | 个体绑定无唯一 ID | 1 | 退回 eMMC CID |
| 未启用 L1，initramfs 可被替换 | 绑定可被蓄意绕过 | 3 | 评估启用 U-Boot + 签名 |
| 设备绑定过严 | 同型号换机需重新授权 | 1/3 | 默认型号级，放宽粒度 |
| 完整编译耗时长/依赖多 | 构建受阻 | 2/7 | 预留时间，增量编译 |
| 原厂 dt.img 未入库 | DTB 缺失 | 4 | 从固件重新提取，纳入本地备份 |

---

## 6. 里程碑时间线（参考）

| 阶段 | 预估 | 备注 |
|------|------|------|
| Phase 1 | 0.5 天 | 依赖实机 |
| Phase 2 | 1 天 | 首编译较慢 |
| Phase 3 | 1~2 天 | L1 启用则 +1~2 天 |
| Phase 4 | 2 天 | 驱动调试 |
| Phase 5 | 0.5 天 | 补丁为主 |
| Phase 6 | 1~2 天 | UI 精修 |
| Phase 7 | 0.5 天 | 完整编译 |
| Phase 8 | 1 天 | 实机验收 |

> 时间为单人开发估算，不含等待编译/采购硬件的时间。

---

## 7. 进度更新

### 2026-12-05 — 准备阶段（Phase 2/5/6 部分前置工作完成）

**决策**：
- ✅ 绑定粒度：**型号级**（默认）
- ✅ L1 U-Boot 绑定 + 镜像签名：**启用**（最高强度）

**已完成**：
| 工作 | 对应阶段 | 产出 |
|------|----------|------|
| 浅克隆/下载 CoreELEC NE 最新稳定版 | Phase 2 | `CoreELEC-src/`（coreelec-21 分支，CoreELEC 21.3-Omega / Kodi 21.2-Omega，源码 51M）|
| 下载并解压腾讯4 Pro 固件备用 | Phase 1/4 | `backup/tencent_firmware/`：原厂 OTA（495MB，MD5 `014de8fd...`）+ 14 个分区 + 原厂 `dt.img`（252K）+ 反编译 DTS |
| 完善皮肤 | Phase 6 | `skin.dunehd/`：修复硬编码 content、焦点逻辑、INFO 表达式；升级 xbmc.gui 5.18.0；新增中英语言文件（12 条 LOCALIZE）|
| 精简 CoreELEC 源码 | Phase 4/5 | `build-custom/slim/` + `CoreELEC-src/` 内改动：DTS 白名单（12 文件）、只编译/安装目标 DTB、清空 multidtb、Generic 默认 DTB、驱动精简；详见 `build-custom/slim/README.md` |

**验证**：所有 shell 脚本 `sh -n` 通过；精简脚本模拟测试（20→9 文件，dtb-y 只留目标）；皮肤 15 个 XML 全部合法、素材零缺失；dtb.conf XML 合法。

**仍待实机（无法在沙箱完成）**：Phase 1 指纹采集、Phase 2/3/8 启动与设备绑定验证、Phase 4 驱动 insmod 验证（dovi.ko 版本差异）。

### 2026-12-05（续）— 驱动/功能对照精简（Phase 4/5 深化）

**精简基准变更**：驱动白名单改为**腾讯原厂 `modules.load` 实际加载清单**（比旧文档推测更精确）；功能对齐 **Dune 蓝光机固件功能集**。

**已完成**：
| 工作 | 依据 | 产出 |
|------|------|------|
| 提取腾讯原厂 48 个开机加载模块 + modules.alias | vendor/modules.load（实机白名单） | 驱动分类：解码32/编码3/WiFi1/蓝牙4/GPU2/DVB3/系统4 + dovi.ko |
| 内核 config 精简 67 项 | 关闭 DVB/摄像头/全家桶 WiFi/多余蓝牙/USB外设 | `build-custom/slim/amlogic-ne-slim.sh`（含开启 `BRCMFMAC_PCIE=y`）|
| 附加驱动包 15→2 项 | 只留 gpu-aml + media_modules-aml | `options`：`ADDITIONAL_DRIVERS` 覆盖 |
| Firmware 去掉 dvb/qca | 无 tuner / 无高通芯片 | `options`：`FIRMWARE` 覆盖 |
| Kodi 功能精简 17 项 | 关投屏/DLNA/Web/DB/Entware，留蓝光/NAS/CEC | `options` 设备覆盖段 |
| 清空其他机型 subdevice | 设备绑定 | `options`：`SUBDEVICES=""` |
| 功能对比文档 | 三方对照 | `FUNCTION_COMPARISON.md`（143 行）|

**关键新发现**：
1. 腾讯原厂**自带 dovi.ko**（在 `odm.img`），无需从 Dune 移植 —— 纠正旧文档"dovi 还没搜"的记录。
2. 4 Pro WiFi 是 **Broadcom PCIe**（dhdpci，PCI ID 14e4），而 CoreELEC 默认 `CONFIG_BRCMFMAC_PCIE` 关闭 —— 本轮已打开，但能否驱动需实机验证。
3. CoreELEC 解码是**内核内置**（`AMLOGIC_MEDIA_*`），与安卓 `.ko` 体系不同 —— 解码 config 必须保留，不能按安卓清单删除。

**验证**：脚本模拟测试——67 项无用驱动全部关闭、9 项 4Pro 必需核心全部保留、PCIe WiFi 成功开启；options 覆盖后最终值全部正确（保留项 yes / 关闭项 no）；所有 shell 语法 `sh -n` 通过。改动全部保留 `.aurora-orig` 备份可回退。

### 2026-12-05（续 2）— 其他功能架构与死配置修复（Phase 5/3 深化）

**方法**：调用系统化问题定位 + 系统架构师技能。先定位"文档承诺但不生效"的死配置，再按五层架构逐层补齐。

**系统化定位发现并修复的死配置**：
| 项 | 根因 | 修复 |
|----|------|------|
| `01-slim-addons.patch` 空转 | 目标 `projects/Amlogic/kodi.mk` + 变量 `KODI_ADDITIONAL_DEPENDS` 全树不存在；且 CoreELEC 默认不打包那些 addon | 重写为设备级 `package.mk` 的 addon 精简（删除在线仓库/屏保/天气 + 清 manifest） |
| `02-default-skin.patch` 空转 | 目标 `projects/Amlogic/image/.../guisettings.xml` 不存在 | 改设备级 `.../devices/Amlogic-ne/packages/.../config/guisettings.xml`（参与 xml_merge） |
| `03-boot-logo.patch` 空转 | 只建 README | 部署 logo 到 `splash/Amlogic-ne/`，Generic 分支设 `DEVICE_BOOT_LOGO` |
| extra/ 残留无用驱动 | 文档说裁剪，目录仍有 8822cs/编码类 | 移入 `extra/_removed/`（4 个），加白名单 README + deploy 校验 |
| skin 不进镜像 | 无 package.mk，只靠 /storage 部署 | 新增 `package.mk` 编译进镜像 + 加入 `ADDITIONAL_PACKAGES` |
| device-guard 缺失 | Phase 1/3 产出物完全没建 | 建立 schema/allowlist/采集脚本/L2L4 门禁/测试骨架 |

**架构产出**：新增 `OTHER_FUNCTIONS.md` — 五层模块划分、保留/裁剪矩阵、设备绑定横切设计、瘦身统计。

**关键 bug 修复**：device-guard 门禁脚本一处 `dg_fail && return 1` 因 `dg_fail` 返回 1 导致 `return` 被短路、失败被结尾 `return 0` 覆盖 → 设备绑定形同虚设。改为独立 `return 1` 语句，并加入 mock 回归测试（已验证正确/错误 manfid 分别放行/阻断）。

**验证**：3 个 patch `git apply --reverse --check` 全通过（与源码一致）；所有 shell `sh -n`、15 个皮肤 XML、2 个 JSON、门禁 6 项测试全部通过。所有改动保留 `.aurora-orig` 备份可回退。

**仍待实机**：指纹采集、L1/L2/L3 门禁、驱动 insmod（dovi.ko 版本）、网口千兆、DV FEL 播放。

---

## 进度更新：腾讯原厂 DTB 对照与 DTS 修复（2026-12-05）

**方法**：调用系统化问题定位 + 编程专家技能。反编译腾讯原厂 `dt.img` 为第一手硬件真相，逐节点对照 CoreELEC 继承链，定位"编译失败 + 配置不符"并修复。

**系统化定位发现**：
| 项 | 现象/证据 | 根因 | 修复 |
|----|----------|------|------|
| 编译致命错误 | `GPIOX_21` 在 SC2 内核头文件只到 GPIOX_19；实测 dtc `FATAL syntax error` | 自研 DTS 重复定义 `external_phy` 用了不存在的符号 | 删重复块，继承基类 am7 的 `GPIOZ_15`（=原厂 `0x55`） |
| PCIe WiFi reset 不符 | 原厂 `0x35`=53=GPIOX_3；自研沿用了 ah212 基类 GPIOX_7=57 | 基线值未对齐原厂 | `&pcie` reset 改 `GPIOX_3`，status 显式 `okay` |
| ethmac 冗余冲突 | 自研重复定义 `internal_phy`/`cali_val` 与基类 external_phy 模式冲突 | 重复定义 | 删 `&ethmac` 块，继承 am7 的 rgmii+external_phy |
| 原厂 dt-id 印证 | 原厂 `amlogic-dt-id=sc2_s905x4_ah212` | — | 印证 ah212 基线正确，无需换基线 |

**验证证据**：完整 include 链（11 个内核 DTS/DTSI + 16 个 dt-bindings 头文件）真实编译 —— cpp 预处理 exit 0（9632 行）、dtc 编译 exit 0（72447 字节）；反编译验证 PCIe reset `<0x35>`、PHY reset `<0x55 0x07>`、phy-mode `rgmii`、sd_emmc_a/b disabled 全部与原厂一致；三份 DTS 副本 md5 一致。

**关键认知纠正**：原厂 `internal_phy=<2>` 与 `phy-handle` 共存是原厂设计（非 bug）；两处 reset GPIO 用原厂 PHY reset=85=GPIOZ_15 与基类 am7 相互印证，证明 GPIO 编号体系一致，故 PCIe reset=53 可靠。

**产物**：新增 `DTS_ANALYSIS.md`（完整报告）、`backup/tencent_firmware/dts/`（原厂反编译 + 修复后 DTB）、DTS `.bak` 回滚备份。

**仍待实机**：PCIe BCM43752 WiFi 枚举、千兆网口链路、CoreELEC 5.4 驱动下 `internal_phy` 语义差异。

---

## 进度更新：品牌改名与菜单 1:1 还原（2026-12-05）

**方法**：调用逆向技能，挂载原厂 system.img 提取完整官方翻译表（3917 行），不臆测品牌与菜单文本。

**逆向取证**：品牌从 `persist.sys.bt_auto_name2=Dune`、`product_name=Dune HD`、APK `DUNE` 三处交叉确认；菜单文本从 `system/dunehd/firmware/translations/dune_language_{english,chinese_simplified}.txt` 提取（此前提取的版本被截断为 1 行，本次拿到完整版并归档）。

**改名落地**：
- 皮肤 addon.xml：`Dune HD Pro Vision 4K` / provider `Dune HD`，补英中双语 description；
- 系统层：设备 options 设 `DISTRONAME="Dune HD"`，使 Kodi 设置入口 `@DISTRONAME@ Configuration` → "Dune HD Configuration"（模拟加载验证生效）；
- 皮肤内所有 CoreELEC 字样与硬编码中文清零，启动页/includes/对话框全部改名或双语化。

**菜单 1:1**：按 Dune 官方 `navigator_section_*` 重排主界面 8 项，新建英/中 strings.po（83 条，30100-30132 固定双语字符串恒显示），Home.xml 全部走 `$LOCALIZE`。

**验证**：15 个 XML 零错误、po 格式 msgid=msgstr=84、0 重复 ID、LOCALIZE 引用无缺失、皮肤内 CoreELEC 0 处、源码树/构建副本 md5 一致。

**产物**：`BRAND_MENU_RESTORE.md`、`backup/extracted/dune_ui/translations_full/`（完整翻译表 + `dune_menu_map.json`）、`skin.dunehd/files/language/`（英中双语）。

**边界**：Kodi 原生设置窗口内部仍为 Kodi 结构（入口已改名）；中英双语用固定字符串实现恒显示；实机字体渲染/折行待确认。

---

## 进度更新：功能差距审计（2026-12-05）

**方法**：双向取证（Dune 官方翻译表 3917 行逆向功能/74 个设置分类/插件清单 ↔ 当前 options/皮肤/脚本盘点）+ 逐项比对，产出 `FUNCTION_GAP_ANALYSIS.md`。

**核心发现（仅审计，未改动）**：
| 级别 | 出入 |
|------|------|
| 🔴 致命 | 皮肤未进构建链（`SKINS=Estuary`、`ADDITIONAL_PACKAGES` 空、package.mk 未入 CoreELEC-cpm）；默认皮肤/开机 logo 两个 patch 指向已删的 NE 路径（死补丁）；皮肤源树(1.0.0/13条)与构建树(1.1.0/84条)8 文件不同步 |
| 🟡 中 | Dune 74 个设置分类当前覆盖约 16 类；HDR/DV、SDR/HDR 转换、自动帧率无 Dune 样式 UI 入口（VS10 引擎已实现但无 UI）；BD-J JRE 未打包；首页缺 Explorer/File Manager 入口 |
| ⚪ 预期 | 在线服务插件（Netflix/YouTube/社交/torrent/IPTV）、DVB、SIP 等按减肥约束刻意裁剪 |

**一致项**：9 项主导航双语 1:1、824 个 `.aai` 图标转换、核心播放功能（蓝光/BD-J 库/DV FEL/VS10/硬解/字幕）、设备绑定、驱动精简。

**下一步**：P0-P3 均已完成（详见下方各续记）；当前仅剩实机验证（无线/蓝牙/有线/FEL 测试片/VS10 节点/BD-J 菜单/logo/字体）。

### 2026-12-05（续）— P0-P1 已执行完成 ✅

| 优先级 | 修复 | 产出 |
|--------|------|------|
| P0/G1 | 皮肤进构建链 | `CoreELEC-cpm/packages/mediacenter/kodi-theme-dunehd/`（410 文件，遵循 kodi-theme-<name> 真实机制）+ options `SKIN_DEFAULT=dunehd`/`SKINS=""` + 设备级 `kodi/guisettings.xml`。取证纠正：皮肤走 mediacenter virtual 包依赖，非 ADDITIONAL_PACKAGES |
| P0/G4 | 统一双树 | 源树/build树/theme包三处 md5 一致；修 deploy.sh guisettings bug（text→value 属性）|
| P1/G2/G3 | 重写死补丁 | 两个 patch 指向 NG 真实路径（设备级 guisettings + u-boot/package.mk boot-logo 复制段）；logo 素材部署到 splash/Amlogic-ng/；03 patch `git apply --check` 通过 |

**验证**：SKIN 覆盖生效、theme 包 410 文件、xml_merge 默认皮肤=skin.dunehd、三树一致、U-Boot BMP.gz + Kodi splash、shell/XML 语法、03 patch 可应用、device-guard 9/9 + VS10 9/9 全通过。

### 2026-12-05（续）— P2-P3 已执行完成 ✅

| 优先级 | 修复 | 产出 |
|--------|------|------|
| P2/G5 | HDR/DV 设置 UI | 新建本地 script addon `CoreELEC-cpm/packages/addons/script/dune-settings/`（Kodi 21 / xbmc.python 3.0.0）：Dune 样式菜单调 `vs10-engine.sh`（转换策略/片源/探测/应用）+ 自动帧率经 JSON-RPC 透传 Kodi `video.adjustframerate`；Home 右侧面板加 `RunAddon(script.dune-settings)` 入口（#30133 双语）。取证：皮肤不能执行 shell，须走 addon；ADDITIONAL_PACKAGES 经 misc-packages 进镜像 |
| P2/G6 | BD-J JRE | 用户决策打包：`jre.zulu` 加入 ADDITIONAL_PACKAGES，依赖链 8/8 齐全（jdk-aarch64-zulu 等），DISPLAYSERVER=no 匹配其非 X11 分支；代价 +30~50MB，换取原盘交互菜单 |
| P3/G7 | File Manager 入口 | Home.xml id56 Apps（Programs，无意义）→ File Manager（folder.png/#30112/ActivateWindow(FileManager)）；修正 id57 Setup 错位 label（#30112→#30111）；三树 md5 一致 |

**新增文件**：`scripts/patch-home-filemanager.py`、`scripts/patch-settings-entry.py`（幂等 patch，可重放）；备份在 `backup/home-xml-bak/`、`backup/settings-entry-bak/`。

**验证**：addon Python/patch 脚本语法、addon.xml + 14 skin XML 合法、三树 Home+po md5 一致、ADDITIONAL_PACKAGES 消费链、addon 完整流程桩测试（apply 节点写入）、VS10 脚本副本 md5 一致、JRE 依赖 8/8、device-guard 9/9 + VS10 9/9 全通过。

**仍待实机**：HDR/DV 设置 addon 的 TV 交互、BD-J 原盘交互菜单、VS10 节点实际写入、logo 显示/字体渲染。

### 2026-12-05（续）— P4 遥控器交互功能开发完成 ✅

方法：系统化问题定位（取证根因→最小修复→可证伪验证）+ 编程专家七步闭环。详见 `SKIN_REMOTE_FUNCTIONS.md`。

| 项 | 根因（取证） | 修复 | 验证 |
|----|-------------|------|------|
| 虚拟键盘空壳 | 原仅 1 edit/0 字母按钮 | `gen_dialog_keyboard.py` 生成 44 按钮 QWERTY+数字+功能键，带 id/4 向导航 | 按钮 44/44 导航完整，id 唯一 |
| Home 导航/确认失效 | 8 group 有 id，但真正接收焦点的 button 无 id，`Control.HasFocus(group_id)` 指向 group 永不亮 | `patch-home-focus.py`：button 用 50-57 + 4 向环绕导航 | 左右环绕、上下贯通模拟通过 |
| 播放页左右/按键 | 4 按钮无导航、无快进快退 | `gen_videofullscreen.py`：6 按钮(含快进/快退)+导航，PlayerControl action 已取证合法 | 6 按钮导航完整，XML 合法 |
| 对话框按钮 | Confirm/VideoInfo 2 按钮无导航 | `patch-dialog-focus.py` 补互环绕 | 2/2 导航完整 |

**关键教训**：静态门禁 `check-skin-focus.py` 检出 P2-G5 引入的"视频设置入口按钮"无 id/导航（遗漏），已由 `patch-settings-btn-focus.py` 补 id=58 + 导航。门禁现三树全 PASS。

**新增脚本**（幂等可重放）：`gen_dialog_keyboard.py`、`gen_videofullscreen.py`、`patch-home-focus.py`、`patch-dialog-focus.py`、`patch-settings-btn-focus.py`、`check-skin-focus.py`（回归门禁）。备份在 `backup/skin-*-bak/`。

**验证**：焦点链门禁三树 PASS、6 脚本语法、14 XML 合法、遥控器模拟（Home 环绕/键盘移动）、三树 410 文件一致、device-guard 9/9 + VS10 9/9。

**仍待实机**：遥控器物理键值映射、键盘字符实际输入、播放页 OSD 唤出手感、确认键触发。

---

## 进度更新：Phase E 驱动源码物理移除（2026-12-05）

**方法**：系统化取证引用链（谁依赖谁 / options 实际编译链 / 包发现机制），再脚本化删除 + 删除后精确复扫 + 双保险回滚（git + 目录备份）。

**本轮成果**（迁移到 NG 4.9 后，驱动层从"config 关闭"深化到"源码移除"）：
| 工作 | 产出 | 验证 |
|------|------|------|
| 驱动源码白名单 | `DRIVER_SOURCE_PRUNE.md`：保留 4Pro 必需的无线(brcmfmac-aml)/蓝牙(rtkbt+bl301)/GPU(gpu-aml)/媒体(media_modules-aml)/DV(opentee+dovi-loader)/构建链(kernel-firmware+intel-ucode) | 7/7 必需包存在 |
| 无关驱动源码移除 | `scripts/prune-drivers.sh`（dry-run/apply/restore）；删除 52 个 RTL/QCA/ATH/DVB/mesa-mali/其他平台固件源码目录 | 通用驱动包 6→0、Amlogic WiFi 20+→2 |
| 误删修正 | 首轮误删 kernel-firmware/intel-ucode（linux PKG_DEPENDS_UNPACK 真实依赖），删除后复扫发现并立即从备份恢复 | 依赖复扫无断裂 |
| 可回滚 | `backup/driver-prune-backup/`（2.4M，52 manifest）| `--restore` 可恢复 |

**关键认知**：`opentee_linuxdriver`（dovi-loader.sh 所在）被 `opengl-meson` 依赖，是 DV FEL 命脉，**绝不可删**；`kernel-firmware`/`intel-ucode` 虽是 x86/固件包，但被 `linux/package.mk` 的 `PKG_DEPENDS_UNPACK` 无条件依赖，属构建链必需。

**验证**：device-guard 9/9 + VS10 9/9；脚本 shell 语法通过；目标 options 实际赋值行无已删包引用；libmali 的 mali-* 条件依赖不激活（Amlogic-ng 用 opengl-meson）。

**仍待实机**：无线 `ip link`/`nmcli`、蓝牙 `bluetoothctl`、有线 `ethtool eth0`（`BOUNDARY_RESOLUTION.md` B4/B5）。

---

*本文为开发主控文档，随阶段推进更新勾选状态。所有硬件指纹读取节点以 Phase 1 实机核对为准，本文所列路径为固件分析得出的预期值。*
*创建时间: 2026-12-05 · 最近更新: 2026-12-05*
