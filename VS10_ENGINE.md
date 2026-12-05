# VS10 引擎移植与转换决策架构

> 目标：DV 转 SDR/HDR10、DV 直通、按片源与电视机能力自动转换或 bypass。
> 方法：多引擎搜索（xbmc/cpm 仓库）+ 系统化问题定位 + 系统架构师 + 编程专家。
> 日期：2026-12-05 · 目标机：腾讯极光4 Pro（A4111 / S905X4-J / 内核 5.4.210 / CoreELEC NE21）

---

## 1. 搜索取证：VS10 是什么、在哪实现

多引擎（Google/Bing/DuckDuckGo/CoreELEC 论坛）搜索确认，来源逐条可核：

| 来源 | 关键结论 |
|------|---------|
| `github.com/cpm-code-2025/xbmc` | cpm 的 Kodi fork，分支 `aml-4.9-21.3-cpm`，专门做 DV/VS10 控制 UI |
| `github.com/cpm-code/xbmc/wiki/Dolby-Vision-UI-User-Manual` | DV 设置项：VS10 for SDR/HDR10/HDR10+/DV、Display LED/Player Led、Level 5、Colorimetry、VSVDB 注入 |
| `deepwiki.com/simonhust/cpm-a14-xbmc/5.6-hdr-and-color-management` | **VS10 是 Amlogic 硬件引擎，Kodi 通过 sysfs + codec 参数控制**；列出 AMLUtils.cpp 全部函数与节点 |
| `discourse.coreelec.org/t/.../51323` | VS10 实测可触发 SDR8/SDR10/HDR10→DV；非 DV 内容走 VS10 引擎 |
| `discourse.coreelec.org/t/.../52459` | VS10 能力清单：SDR/HDR↔DV 升降、FEL LLDV on 非DV屏、HDR10+→P8、EDID 定制；cpm 已停止独立开发，寻求并入主线 CE |

**核心源码文件（cpm）**：
- `xbmc/utils/AMLUtils.cpp` — DV/VS10 控制函数（`aml_display_support_dv`、`aml_set_dv_policy`、`aml_vs10_by_hdrtype`、`aml_dv_on`、`aml_dv_set_vs10_mode`）
- `xbmc/cores/VideoPlayer/DVDCodecs/Video/AMLCodec.cpp`、`DVDVideoCodecAmlogic.cpp` — 解码器侧 VS10 模式应用
- `xbmc/utils/StreamDetails.h` — `StreamHdrType` 枚举（NONE/HDR10/HDR10PLUS/HLG/DOLBYVISION）

---

## 2. 底层控制机制（第一手：cpm AMLUtils.cpp 源码）

### 2.1 电视能力探测（sysfs）

| 函数 | sysfs 节点 | 判据 |
|------|-----------|------|
| `aml_display_support_hdr_pq()` | `/sys/class/amhdmitx/amhdmitx0/hdr_cap` | 含 `SMPTE ST 2084: 1` |
| `aml_display_support_hdr_hlg()` | 同上 | 含 `Hybrid Log-Gamma: 1` |
| `aml_display_support_dv()` | `/sys/devices/virtual/amhdmitx/amhdmitx0/dv_cap` | **不含** `The Rx don't support DolbyVision` |
| `aml_display_support_dv_std()` | 同上 | 含 `DV_RGB_444_8BIT`（Display LED） |
| `aml_display_support_dv_ll()` | 同上 | 含 `YCbCr_422_12BIT`（Player LED LLDV） |

### 2.2 VS10 输出模式常量（以 cpm 源码 `aml_dv_output_mode_to_string` 为准）

| 模式 | 值 | 含义 |
|------|----|------|
| IPT | 0 | DV 基础处理 |
| IPT_TUNNEL | 1 | Display LED 隧道 |
| HDR10 | 2 | 转换为 HDR10 输出 |
| SDR10 | 3 | 10-bit SDR 输出 |
| BYPASS | 5 | 直通（不转换）|

> 注：deepwiki 概览页曾写 BYPASS=0/SDR8=5，与源码函数不一致；**以源码为准**，实机再核。

### 2.3 控制节点（写入）

- `/sys/module/amdolby_vision/parameters/dolby_vision_mode` — 主输出模式
- `/sys/module/amdolby_vision/parameters/dolby_vision_flags` — 位标志（含 `FLAG_FORCE_DOVI_LL`、`FLAG_TOGGLE_FRAME`）
- `/sys/module/amdolby_vision/parameters/dolby_vision_ll_policy` — LLDV 策略（DISABLE / YUV422）
- `/sys/module/amdolby_vision/parameters/dolby_vision_dolby_vsvdb_inject` / `_payload` — VSVDB 注入
- `/sys/module/amdolby_vision/parameters/dolby_vision_keep_source_meta_level_5/6` — 源元数据保留
- `/sys/module/hdmitx20/parameters/dovi_tv_led_bt2020` / `dovi_tv_led_no_colorimetry` — 色度学

### 2.4 cpm 决策链（复刻目标）

```
aml_display_support_dv()      # 电视支持 DV?
  → aml_set_dv_policy()       # 写 dv_policy（follow sink/source/force）
  → aml_vs10_by_hdrtype()     # 按片源 HDR 类型选模式
  → aml_dv_on(mode)          # 应用模式并启用
```

`aml_vs10_by_hdrtype()` 按 `StreamHdrType` 分支：SDR8/SDR10/HDR10/HDR10+/HLG/DV 各读一个独立设置项（`SETTING_COREELEC_AMLOGIC_DV_VS10_*`）。

---

## 3. 可行性边界（系统化问题定位结论）

| 维度 | cpm 实现 | 本项目（NE 5.4 / S905X4） | 结论 |
|------|---------|--------------------------|------|
| Kodi 分支 | `aml-4.9-21.3-cpm`（内核 4.9 / ng） | Amlogic-ne 内核 5.4 | 🔴 cpm 全部 release 均无 NE/5.4 版本 |
| 内核侧 | cpm 增强的 `amdolby_vision` 补丁提供 VS10 节点 | 上游 NE 仅有 `CONFIG_AMLOGIC_MEDIA_ENHANCEMENT_DOLBYVISION=y` + `CONFIG_DOLBY_FW=y`；本地无驱动源码 | 🟡 需实机确认 `/sys/module/amdolby_vision/parameters/*` 是否存在 |
| Kodi C++ | AMLUtils.cpp/AMLCodec.cpp 改动 | 本地浅克隆构建框架，编译期才拉 Kodi 源码 | 🟡 需单独工程移植 C++ 补丁 |
| 决策逻辑 | 硬编码在 C++ 设置项里 | 与本轮目标解耦 | 🟢 可复刻为独立脚本，沙箱可测 |

**诚实结论**：完整 VS10（含 HDR10+→P8、VSVDB 注入、FEL LLDV）依赖 cpm 的**内核 4.9 + Kodi 补丁组合**，直接移植到 NE 5.4 是跨内核大工程，本轮不做假承诺。但**用户核心目标（DV↔SDR/HDR10 转换 + DV 直通 + 按片源/电视自动决策）可通过独立决策引擎实现**，其决策逻辑与 cpm 一致，且节点存在性实机可验。

---

## 4. 架构设计（系统架构师）

```
┌─────────────────────────────────────────────────────┐
│ 输入层                                               │
│  片源 HDR 类型 ← Kodi/ffprobe/用户指定               │
│  电视能力      ← dv_cap / hdr_cap (sysfs)            │
└──────────────────────┬──────────────────────────────┘
                       ↓
┌─────────────────────────────────────────────────────┐
│ 决策层（vs10-engine.sh，本轮落地，与内核版本解耦）    │
│  决策矩阵：片源 × 电视能力 → 输出模式                 │
│  策略：auto / force-dv / force-hdr10 / force-sdr /   │
│        bypass（DV 直通）                             │
└──────────────────────┬──────────────────────────────┘
                       ↓
┌─────────────────────────────────────────────────────┐
│ 执行层（写 sysfs，节点存在性实机确认）                │
│  dolby_vision_mode / flags / ll_policy              │
│  节点不存在 → 降级 bypass + 日志（不崩溃）           │
└─────────────────────────────────────────────────────┘
```

### 4.1 决策矩阵（对齐用户目标）

| 片源 \ 电视 | 支持 DV | 仅 HDR10 | 仅 SDR |
|------------|---------|----------|--------|
| **DV（P5/P7/P8）** | BYPASS（DV 直通，最佳）| 转 HDR10 | 转 SDR8/10 |
| **HDR10/HDR10+** | bypass（原生 HDR10）或按需升 DV | bypass | 转 SDR |
| **HLG** | bypass | bypass | 转 SDR |
| **SDR** | bypass（保持原生，避免错误升格）| bypass | BYPASS |

> 原则：**电视支持什么就直出什么**（最小转换、最佳质量）；仅在电视不支持片源格式时才用 VS10 转换。

---

## 5. 产物

- `scripts/vs10-engine.sh` — 决策引擎（探测 + 决策 + 写节点，支持 `--dry-run` 与 mock 测试）
- `scripts/tests/test_vs10-engine.sh` — 沙箱单测（mock sysfs，覆盖决策矩阵）
- 本文档 `VS10_ENGINE.md`

---

## 6. 实机待验证（无法沙箱完成）

- `/sys/module/amdolby_vision/parameters/*` 在 NE 5.4 是否存在（决定执行层可用性）
- `dv_cap`/`hdr_cap` 节点路径（NE 4.9→5.4 可能变化）
- 转换画质（VS10 vs Kodi 原生 tone mapping）
- FEL/LLDV、HDR10+→P8（依赖 cpm 内核补丁，本轮不含）

---

## 7. CE-NO 5.15.196 / 第三方 cpm 向下兼容评估（2026-12-05 追加）

> 用户问题：能否用 Amlogic-NO 上内核 5.15.196 的第三方 cpm，向下兼容到本项目 NE 5.4？
> 结论：**不能向下兼容**（三层硬边界），且更关键的是——**对腾讯4Pro（S905X4-J）而言，NO 5.15 并不是正确的升级方向，NG 4.9 才是**。

### 7.1 搜索取证（多引擎，逐条可核）

| 来源 | 关键事实 |
|------|---------|
| `CoreELEC/xbmc` 分支 `aml-5.15.196-22.0` | CE22 Amlogic-NO 的 Kodi 分支，内核号正是 **5.15.196**（即用户所说"no 内核"）|
| `cpm-code-2025/xbmc` branches | cpm **本体只有一个分支 `aml-4.9-21.3-cpm`**，内核 4.9，**没有 no/5.15 版本** |
| `SamuriHL/CoreELEC` releases | 第三方 fork（用户所说"第三方 cpm"），基于 CE22 Amlogic-no 5.15.196，实现 DV→HDR10(stays HDR10)、FEL profile-7 重建、VS10 on non-DV display、HDR10+→DV、VSVDB override |
| 同上 release 原文 | **"Tested on the Ugoos AM6B+ (S922X) only. On other chips the new code is switched off"** → S905X4 不在验证范围，代码默认关闭 |
| 同上 release 原文 | **"Dolby Vision still requires dovi.ko (the CE22 5.15 build)... not bundled"** → 仍依赖 5.15 专用 dovi.ko |
| `discourse.../t/fel-amlogic-no-support/58631` | CE-NO 官方 FEL：需 `5.15_2.6_dovi_patched_fix_fel.ko`；**明确不支持 FEL：S5-S928X**；成功案例 AM9 Pro(S905X5-J)、Homatics R Plus |
| 同帖 dmesg 实证 | `dovi_gen_5_15_stb26: disagrees about version of symbol module_layout / please rebuild ko` → **dovi.ko 与内核版本强绑定** |
| `discourse.../t/.../50953`（CE-NG FEL 总帖）| **"DV FEL is NOT supported in CE-NE"**（本项目正是 NE 5.4）；CE-NG 20.5+/21+ 支持 S905X4-J；**Tencent Aurora 4 Pro(s905x4-j) 用 sc2_s905x4_4g_1gbit.dtb，DV FEL + Ethernet 均 Working** |

### 7.2 三层向下兼容判定（系统化问题定位）

| 层 | 5.15.196 产物 | 目标 NE 5.4.210 | 判定 |
|----|--------------|----------------|------|
| **L1 dovi.ko 二进制** | `5.15_2.6_dovi_patched_fix_fel.ko`（`dovi_gen_5_15_stb26`）| vermagic + `module_layout` CRC 校验 | 🔴 **绝对不可**：5.15 编译的 ko 在 5.4 上 insmod 必失败（论坛 dmesg 实证）；同上轮 B2（5.4.61 都不能用于 5.4.210，何况 5.15）|
| **L2 内核驱动** | CE-NO `amdolby_vision` 5.15 补丁（提供 VS10/FEL 节点）| NE 5.4 无此驱动补丁、本地无源码 | 🔴 **不可**：节点不存在，决策引擎执行层落空 |
| **L3 Kodi C++** | SamuriHL fork 基于 CE22 / Kodi 22 新 API | 本项目 CE21 / Kodi 21.2 | 🔴 **不可直接 cherry-pick**：跨 Kodi 大版本 C++ 无法平移 |
| **L4 决策逻辑** | 按片源/电视的矩阵逻辑（脚本化）| 与内核解耦 | 🟢 **唯一可迁移**：即本轮 `vs10-engine.sh`，已实现 |

**根因**：cpm/SamuriHL 的 VS10 能力是「特定内核(4.9 或 5.15) + 特定 dovi.ko + 特定 Kodi 分支」三位一体的**硬件引擎绑定组合**，不是可跨内核搬运的纯软件。所谓"向下兼容"在这三层上均不成立。

### 7.3 反直觉结论：正确方向是 NG 4.9，不是 NO 5.15

| 候选基线 | 内核 | cpm / 第三方 | 腾讯4Pro(S905X4-J) 实证 | 适配度 |
|---------|------|-------------|------------------------|--------|
| 当前 NE | 5.4.210 | 无 cpm | **官方明确：CE-NE 不支持 DV FEL** | 🔴 现状，DV 能力缺失 |
| **NO 5.15（本轮评估）** | 5.15.196 | SamuriHL 第三方 fork（仅 S922X 验证）| S928X 明确不支持；成功案例非 S905X4；S905X4 状态存疑 | 🟡 芯片不匹配 + 需换基线 + dovi.ko 重取 |
| **NG 4.9（推荐）** | 4.9 | **cpm 本体 `aml-4.9-21.3-cpm` 原生匹配** | **官方确认 Aurora 4 Pro(s905x4-j) DV FEL + 以太网 Working** | 🟢 三方对齐，代价是重做基线 |

**给用户的判断**：如果目标是"用 cpm + 让腾讯4Pro 的 DV 转换/FEL 真正可用"，那么应当把基线从 **NE 5.4 迁到 NG 4.9**（cpm 与腾讯4Pro 验证都在这个分支），而不是升到 NO 5.15（既无 S905X4 验证、又要换 dovi.ko、还是第三方 fork）。NO 路线的"向下兼容"问题不成立，因为**根本不该往 NO 走**。

### 7.4 代价与决策点

- **迁 NG 4.9**：cpm 源码/DTS/驱动需重做（本轮已产出的 NE 版 DTS/patch/精简不能直接用），但换来官方验证的 DV FEL + 以太网 + VS10 控制 UI。
- **守 NE 5.4**：保留现有全部成果，DV 转换靠 `vs10-engine.sh` 决策层 + 实机确认节点，FEL 无解（官方不支持）。
- **两者都属重大方向变更/保留**，需用户决策后再动源码基线；本节仅完成取证与可行性评估，不擅自改基线。

---

*本文档随实机验证更新。搜索证据链接见 §1 与 §7.1；源码节点见 §2（来自 cpm AMLUtils.cpp 公开源码）。*
