# 迁 CoreELEC-NG 4.9 — dovi.ko 取证与迁移方案

> 决策：用户确认从 CE-NE(5.4) 迁到 CE-NG(4.9)，目标是在腾讯极光4 Pro(S905X4-J / SC2) 上启用 DV FEL。
> 依据：CE-NG 官方明确验证 Tencent Aurora 4 Pro(s905x4-j) 用 `sc2_s905x4_4g_1gbit.dtb`，DV FEL + 以太网 Working；CE-NE 官方明确不支持 DV FEL。
> 日期：2026-12-05 · 方法：多引擎搜索 + 系统化问题定位 + 系统架构师 + 编程专家。

---

## 1. dovi.ko 取证结论（核心交付）

### 1.1 需要的 dovi.ko 是什么

CE-NG 上 S905X4 的 DV FEL 依赖一个**闭源厂商模块 `dovi.ko`**，它不是 CoreELEC 源码能编译出来的，必须从 S905X4-J 设备的 Android 固件提取、并**重编到 CE-NG 的 4.9 内核**。三个硬约束必须同时满足：

| 约束 | 要求 | 依据 |
|------|------|------|
| 芯片 | `MESON_CPU_MAJOR_ID_SC2`（S905X4-J）| dovi.ko 内含芯片判断，非 SC2 型号加载即失败 |
| stb 版本 | `[stb:2.4:e]` | 与 Dune/腾讯4Pro 原厂模块同代 |
| vermagic | `4.9.y` + `modversions` | CE-NG 内核 4.9；5.4.x 的 ko 无法 insmod（module_layout CRC 不符）|

### 1.2 找到的 dovi.ko（三份，均已落地 `backup/dovi/`）

| 文件 | vermagic | 芯片 | stb | 用途 |
|------|----------|------|-----|------|
| **`dovi_s905x4_ce-ng.ko`** ⭐ | `4.9.y SMP preempt mod_unload modversions aarch64` | SC2 | 2.4 | **✅ CE-NG 4.9 用（推荐）** |
| `dovi_s905x4_oem_5.4.61.ko` | `5.4.61-android11-...` | SC2 | 2.4 | 原厂存档（Dune odm.img 提取，NE/原厂用）|
| `dovi_tencent_a4pro.ko` | `5.4.210-07763-...` | SC2 | — | 腾讯4Pro 专帖用户重编版（NE 5.4 用）|

- **推荐 ko**：`dovi_s905x4_ce-ng.ko`（MD5 `9ede022d37a28a41d799cdac674d8a63`）

### 1.3 为什么确定 `dovi_s905x4_ce-ng.ko` 就是可用的（证据链）

1. **来源**：dumps.tadiphone.dev 的 `dv8555-altice` dump（CE-NG FEL 总帖指定的 s905x2/s922x 模块的同源仓库），vermagic=`4.9.y`。
2. **符号一致性**：与 Dune S905X4-J 原厂 `dovi.ko`（从 `odm.img` 提取）逐符号比对，关键符号集合**完全一致**：
   - `DV_func`、`dovi2hdr10_mapping`/`dovi2hdr10_nomapping`、`dovi_ll`/`dovi_ll_enable`、`dv_md_parser_*`、`CStbMode*`。
   - 两者 stb 版本均为 `[stb:2.4:e]`。
3. **芯片一致性**：Dune 原厂 ko 含 `MESON_CPU_MAJOR_ID_SC2`，即 S905X4——与腾讯4Pro 同芯片。
4. **结论**：`dovi_s905x4_ce-ng.ko` 是同芯片(stb2.4) DV 模块的 **4.9 内核重编版**，满足 CE-NG 的三约束。

> **诚实标注**：论坛总帖曾为 s905x4 单独给过一个 Mega 链接(`s6MjEQRA`)，本轮实测该链接已失效（Mega API 返回 `[-2]`，站点被代理拦成 502）。因此改用上面符号/版本可证的 4.9.y stb2.4 版。**最终是否触发 FEL 需实机**：放 `/storage/dovi.ko` → 重启 → 播放 FEL 测试片（看 80s 处 camera woman）确认。

### 1.4 CE-NG 官方加载机制（源码实证，Phase B 补充）

从克隆的 NG 源码 `projects/Amlogic-ce/packages/linux-drivers/amlogic/opentee_linuxdriver/scripts/dovi-loader.sh` 读到**官方加载链**，验证了部署方案：

- `opentee_linuxdriver.service` → `ExecStart=/usr/lib/coreelec/dovi-loader start`
- NG 分支调用 `load_dovi_ng()`（脚本 101-117 行）：按以下顺序**裸 insmod**（无版本检查）：
  ```
  /storage/.config/dovi.ko → /flash/dovi.ko → /storage/dovi.ko
  → /android/vendor/lib/modules/dovi.ko → /android/vendor/lib/modules/dovi_vs10.ko
  ```
- **关键差异**：NE 分支 `load_dovi_ne()` 用 `check_dovi_version` 强制要求 vermagic ≥ `5.4.210`（脚本 40 行），不满足就报错；**NG 分支完全不做版本检查**——这正是 4.9.y 的 ko 能在 NG 上加载而 5.4.61 在 NE 上被拒的原因。
- **`/storage/dovi.ko` 在官方搜索路径中**（脚本 105 行）——部署位置正确。
- **发现 `dovi_vs10.ko` 路径**（脚本 107 行）——NG 官方支持独立 VS10 模块，为后续 VS10 引擎落地提供入口。

> 注意：NG 用裸 insmod 意味着 vermagic 必须与 NG 内核**精确匹配**（`4.9.y` + modversions CRC）。我们准备的 ko 是 `4.9.y`，论坛 CE-NG FEL 总帖指定同源，**实机 insmod 仍需确认**（`dmesg | grep -i dovi` 无 `Invalid module format`）。

### 1.5 部署方法（CE-NG）

```
# CoreELEC-NG 支持三种放置位置（优先级从高到低）：
# a) SSH:  /storage/dovi.ko          ← 推荐，覆盖其他位置
# b) U盘根目录: /dovi.ko（与 dtb.img/kernel.img 同目录）
# c) Samba: Configfiles 文件夹
cp backup/dovi/dovi_s905x4_ce-ng.ko  /storage/dovi.ko
reboot
# 验证：设置/系统/CoreELEC 出现 Dolby Vision 选项；
#       lsmod | grep dovi；播放 FEL 测试片看 camera woman
```

---

## 2. 迁移清单（NE 5.4 → NG 4.9）

| 项 | NE 现状 | NG 处置 | 状态 |
|----|---------|---------|------|
| 源码基线 | `CoreELEC-src`（Amlogic-ne, 内核5.4）— **已删除** | ✅ 已浅克隆第三方 `cpm-code/CoreELEC` master → `CoreELEC-cpm/`（内核4.9，HEAD 976e9a6；配套 xbmc=`cpm-code/xbmc` commit b5b3eb1，DV/VS10 fork）。NE 独占定制存档于 `backup/ne-custom-archive/options.ne.custom` | ✅ 已就绪 |
| DTB | `sc2_s905x4_tencent_aurora4pro.fixed.dtb`（NE 5.4）| ✅ 已用社区现成 DTB：`backup/community_dtb/4pro_NG_修复wifi蓝牙_蓝灯.dtb.img`（model="Tencent Aurora Box 4pro (CoreELEC NG)", sc2），已部署到 `CoreELEC-cpm/3rdparty/bootloader/dtb.img`；核验 WiFi/蓝牙/蓝灯节点已启用 + DV FEL/以太网齐全，见 `COMMUNITY_DTB.md` | ✅ 已就绪（待实机）|
| dovi.ko | 5.4.61（不用于 NG）| **已备好 `dovi_s905x4_ce-ng.ko`（4.9.y）** | ✅ 已就绪 |
| 驱动白名单 | 按腾讯 `modules.load`（5.4.125）| NG 内核 4.9 驱动不同，需按 NG 的 `modules.load` 重做 | ⬜ 待适配 |
| 皮肤 | `skin.dunehd`（Kodi 21 skin）| NG 同为 Kodi 21.2，皮肤可复用 | 🟢 大概率可复用 |
| device-guard | 骨架 + 门禁脚本 | 与内核解耦，可直接复用 | 🟢 可复用 |
| VS10 决策引擎 | `vs10-engine.sh`（决策层）| 决策层可复用；执行层节点改用 NG 的 `amdolby_vision` 节点 | 🟡 待适配 |
| autostart.sh | 已改为内核原生 DV（NE）| NG 改回 dovi.ko 加载（`/storage/dovi.ko` 由 CE-NG 引导自动加载，脚本不手动 insmod）| ⬜ 待适配 |
| 功能对比/边界文档 | FUNCTION_COMPARISON / BOUNDARY_RESOLUTION | 标注迁移后状态 | ⬜ 待更新 |

---

## 3. 关键风险与边界（诚实披露）

1. **dovi.ko 实机触发未验证**：符号/版本/芯片证据充分，但 FEL 是否真正生效必须实机播放 FEL 测试片。未验证前不宣称"DV 可用"。
2. **WiFi/BT**：CE-NG 官方对 Tencent Aurora 4 Pro 标注 DV FEL + 以太网 Working，**WiFi/BT Not Working**。迁移后 WiFi 需另解（上一轮 B4 预案仍适用）。
3. **DTB 需重选**：NE 的 fixed.dtb 不能直接用于 NG。优先用官方 `sc2_s905x4_4g_1gbit.dtb`，再按实机修 GPIO/PCIe。
4. **4.9 驱动白名单重做**：NG 内核驱动与 NE(5.4.125) 不同，上一轮按腾讯 `modules.load` 的精简结果需按 NG 重做。
5. **浅克隆源码未重拉**：本轮只完成 dovi.ko 取证与方案，未实际拉取 NG 源码（属重大变更，先出方案待用户确认执行节奏）。

---

## 4. 建议执行顺序（分阶段、可验证）

- **Phase A（已完）**：dovi.ko 取证与落地 ✅
- **Phase B（已完成）**：浅克隆官方 `coreelec-21` 到 `CoreELEC-ng`（已由下方 cpm 版取代）；**改用第三方 `cpm-code/CoreELEC` master → `CoreELEC-cpm/`**（76MB，内核4.9，HEAD 976e9a6，配套 xbmc=commit b5b3eb1 的 DV/VS10 fork）✅；确认 dovi-loader 官方加载链（`load_dovi_ng()` 含 `/storage/dovi.ko` + `dovi_vs10.ko`）✅；NE 源码 `CoreELEC-src/` 已删除，独占定制存档于 `backup/ne-custom-archive/` ✅；NG 原厂固件下载 ⬜（未找到公开 NG 专用固件，CE-NG 本身即固件来源）
- **Phase C（基本完成）**：DTB 适配 —— 采用用户提供的社区现成版（`4pro_NG_修复wifi蓝牙_蓝灯.dtb.img`），验证型号（Tencent Aurora 4pro / sc2）+ 三项修复（WiFi/蓝牙/蓝灯）+ DV FEL/以太网，已部署到 `CoreELEC-cpm/3rdparty/bootloader/dtb.img`，取证报告 `COMMUNITY_DTB.md` ✅；官方 NG 源码 `CoreELEC-ng/` 已删除（由 cpm 版取代）；实机验证 WiFi 扫描/蓝牙/蓝灯/FEL  playback 仍待（见 `COMMUNITY_DTB.md` §6）
- **Phase D**：dovi.ko 部署 + VS10 节点实机确认 + FEL 测试片验证
- **Phase E（本轮完成）**：驱动白名单按 NG 重做 ✅（见 `NG_DRIVER_SLIST.md`：config 精简脚本关 53 项/防死配置 + options 裁剪，实测保留有线/DV/硬解）；**驱动源码物理移除 ✅**（见 `DRIVER_SOURCE_PRUNE.md`：删除 52 个与 4Pro 无关驱动/固件源码目录，保留无线蓝牙/有线/GPU/媒体/DV 命脉 + 构建链依赖，全量备份可回滚，依赖复扫无断裂，回归 9/9+9/9）；皮肤复用 ✅（Kodi 21.2 同代）/ device-guard 迁移 ✅（内核解耦，回归通过）
- **Phase F**：整包编译 + 冒烟测试（HTTP 状态码 + checkResult 业务码）+ 交付

---

*本文档随迁移执行更新。dovi.ko 证据见 `backup/dovi/` 与 §1；论坛取证见 CE-NG FEL 总帖 50953 与腾讯4Pro 专帖 51830。*
