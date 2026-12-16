# AI PQ 插件探测脚本核对、准确率评估与蓝光机固件深挖移植（rc129）

> 日期：2026-12-16
> 基线：`7dfddc204a`（coreelec-21-cpm），不升版本（皮肤 2.0.0~rc129 / 固件 beta53 / 插件 1.0.2）
> 对象：`packages/addons/script/dune-features/scripts/{aipq-engine.sh,vxp-engine.sh,vs10-engine.sh}`
> 取证对照：CoreELEC `linux-amlogic` 分支 `amlogic-4.9-20` 内核源码（video_sink / amvecm / amdolby_vision）

---

## 1. 探测脚本核对结论（改造前）

### 1.1 AI PQ（`aipq-engine.sh`）
对照 `drivers/amlogic/media/video_sink/{video.c,vpp_pq_process.c,vpp_pq.h}`：

| 项 | 旧脚本 | 内核实锤 | 结论 |
|---|---|---|---|
| 策略节点 | `/sys/module/amvideo/parameters/aipq_set_policy` | `vpp_pq_process.c` `module_param(aipq_set_policy, uint, 0664)`，内联进 `amvideo` | 路径正确 |
| 默认场景节点 | `/sys/class/video/pq_default` | `video.c` class 名 `"video"`，`__ATTR(pq_default, 0664)` | 路径正确 |
| 场景诊断节点 | `/sys/class/video/cur_ai_scenes` | `__ATTR(cur_ai_scenes, 0444)` | 路径正确 |
| 默认回退基准 | `0 0 50 20 20 0 0 0 0 0`（faceskin 场景0行） | `vpp_pq_data[24]`（DEFAUT_SETTING）为 `0 0 0 100 30 0 0 0 0 0` | **错误**，回退基准用错行 |
| 场景表写入 | 只写 `pq_default`（scene24 默认场景） | 正常识别场景为 0..23，逐场景需用 `pq_data` 写 `1 <scene> <idx> <val>` | **作用范围不全**，24/25 场景行不会随档位缩放 |
| 探测量 | 3 个节点仅 `[ -e ]` 存在性检查，`found>0` 即报“AI PQ 引擎可用” | 存在只读诊断节点不代表可写可应用 | **判定过宽**（如仅 `cur_ai_scenes` 存在也报可用） |
| 未接入节点 | — | `pq_data`、`cur_aipq_sp`、`/sys/module/am_vecm/parameters/aipq_en`（amvecm/ai_pq.c，7-bit 场景增强位图，默认 127） | 漏探/未利用 |

**准确率评估（改造前）**
- 路径名准确率：已检 3 个节点对照 4.9-20 源码 **3/3 = 100%**（但少检 3 个关键节点）。
- 功能判定准确率：**不成立/偏乐观**——只读节点也会被报“可用”；`--apply` 只改 scene24，对 AI 识别出的 0..23 场景不生效；默认回退基准错误。

### 1.2 VXP（`vxp-engine.sh`）
- 旧候选/写入路径 `/sys/class/amvideo/{sharpness,contrast,saturation,brightness}`：4.9-20 内核 class 名为 `"video"`（`AMVIDEO_CLASS_NAME "video"`），**这 4 个路径在 4Pro 均不存在（源码级命中 0/4）**。
- 真实节点：`/sys/class/video/{brightness,contrast,saturation,vpp_brightness,vpp_contrast}`（`video.c` 0644），`/sys/class/amvecm/{brightness,contrast,saturation_hue}`（`amvecm.c` 0644，注意 `saturation_hue` 为十六进制格式，不适合直接写十进制 0-100）。
- 结论：旧探测在 4Pro 上会把画质节点全部报 MISS；且即使报 found>0（如只命中 `dolby_vision_mode`）也不能用于画质档位应用。

### 1.3 VS10（`vs10-engine.sh`，顺带核对）
- APK 引用的 `/sys/class/amdolby_vision/src_format` 在 4.9-20 内核 **无此 class attr**；实际片源格式参数是 `/sys/module/amdolby_vision/parameters/dolby_vision_src_format`（amdolby_vision.c module_param，0664）。
- `/sys/class/amdolby_vision/amdv_tmin_lum|amdv_tmin_pq|force_priority` 同属 APK 其它平台节点，4.9-20 源码中不存在；真实 class attrs 为 `dv_mode`、`dv_pq_info`、`force_disable_dv_backlight` 等。
- 结论：VS10 探测应优先真实内核参数，APK 节点保留为 `<absent>` 诊断，不伪造。

---

## 2. 已落盘修复/移植

- [x] `aipq-engine.sh`：`KERNEL_DEFAULT_PQ` 修正为 `0 0 0 100 30 0 0 0 0 0`（scene24 DEFAUT_SETTING）。
- [x] `aipq-engine.sh`：内置 4.9-20 内核 `vpp_pq_data[25][10]` 完整默认表 `KERNEL_PQ_TABLE`（25 行 x 10 维，53 个非零单元）。
- [x] `aipq-engine.sh`：`--apply` 优先用 `/sys/class/video/pq_data` 写 25 场景完整表（low 50% / middle 75% / high 100%，off 还原默认表）；`pq_data` 不可写时回退 `pq_default` 并保存/恢复 `pq_base`，避免二次缩放。
- [x] `aipq-engine.sh`：接管 4Pro 内核 `am_vecm/ai_pq.c` 的 `aipq_en`（7-bit：蓝/绿/肤色/peaking/饱和/动态对比/噪声场景增强）：enabled 写 127、off 写 0。
- [x] `aipq-engine.sh`：`--probe` 探测 5 个核心节点（`aipq_set_policy`/`pq_default`/`pq_data`/`cur_ai_scenes`/`cur_aipq_sp`）+ 可选 `aipq_en`，显示 rw/wo/ro/miss 状态与可读值；结论分为 完整可用 / 仅默认场景部分可用 / 仅只读诊断 / 无节点 四档。
- [x] `vxp-engine.sh`：候选与写入路径切到 `/sys/class/video/{brightness,contrast,saturation}` 等真实节点，保留 `amvecm` 诊断与旧 `amvideo` fallback；`--probe` 显示读写状态与可写计数并分级结论；`apply_dim` 按候选顺序自动选取首个存在节点。
- [x] `vs10-engine.sh`：`SRC_FORMAT` 优先真实内核参数 `dolby_vision_src_format`；探测新增 `dv_mode`、`force_disable_dv_backlight` 真实 class attrs，APK 其它平台节点如实报 `<absent>`。
- [x] `scripts/smoke-test-dune`：新增 8 条覆盖（AI PQ 表/基准/节点/分级/首次应用 mock 5/5 + low apply 写策略+位图+pq_data、VXP 路径、VS10 src_format）。

### 蓝光机固件深挖结论（4Pro 蓝光机/原厂资料 ↔ CoreELEC 4.9-20）
| 发现 | 来源 | 处置 |
|---|---|---|
| `am_vecm` 经典 AI PQ 7-bit 场景增强位图 `aipq_en`（默认 127） | 4.9-20 `amvecm/ai_pq/ai_pq.c` + `ai_pq.h` | **已移植**：AI PQ 启用写 127，off 写 0，并纳入探测 |
| `vpp_pq_data[25][10]` 全量场景表（`pq_data` write-only） | `vpp_pq_process.c` / `video.c` | **已移植**：25 场景按档位缩放，不再是仅改 scene24 |
| Dune APK 的 `src_format`/`tmin_lum`/`tmin_pq`/`force_priority` | Dune APK 实锤（其它平台节点） | 4.9-20 无对应 class attr；**不伪造**，VS10 探测改到真实 `dolby_vision_src_format` |
| `sr1_reg` / `write_sr1_reg_val` 原始 Super Resolution 寄存器接口 | `amvecm.c` class attrs | 仅原始寄存器读写，无安全产品级 AISR 节点，**不暴露**（避免误写寄存器） |
| `prime_sl`（Prime SL 显示亮度） | `amprime_sl.c` | 目标配置 `CONFIG_AMLOGIC_MEDIA_ENHANCEMENT_PRIME_SL is not set`，不启用 |

---

## 3. 改造后准确率结论

- **AI PQ 路径准确率**：5/5 核心节点与 4.9-20 内核源码逐项一致（100%）；另加 `aipq_en` 可选节点。
- **AI PQ 功能判定**：按可写性判定，不再把只读 `cur_ai_scenes` 当可用；mock 只读场景 1/5 → 正确报告“仅只读诊断，无法应用”，`--apply` 返回 1；完整 mock 5/5 → 报告可用并成功写入。
- **场景覆盖**：由原 1/25 场景行（4%）提升到 25/25 场景行（100%）。
- **VXP 路径准确率**：从 0/4（错误 amvideo class）修正到 `/sys/class/video/{brightness,contrast,saturation}` 3/3 源码命中（100%）；数值范围对照 store 校验：brightness -255..255、contrast -127..127、saturation -127..127，0-100 写入合法。
- **VS10 路径准确率**：`dolby_vision_src_format` 1/1 源码命中；APK 独有节点如实 `<absent>`。
- **诚实边界**：以上为 4.9-20 内核源码静态核对 + mock 行为验证；云主机无 4Pro 真机，未做真机运行态读写/画面效果验证。

---

## 4. 复测记录

- [x] `dash -n` / `bash -n` / `shellcheck -s busybox -S style`：aipq/vxp/vs10 三脚本 0 告警
- [x] `bash scripts/lint.sh`：`FAIL=0 SKIP=0`（Python/Shell/C/Skin kdk 全过）
- [x] Ant `validate audit kdk lint`：`BUILD SUCCESSFUL`（ant lint 内 `SKIP=1` 为既有 `LINT_NO_KDK=1` 设计）
- [x] `skin_audit.py`：8 项全 PASS；`scripts/verify-kdk`：errors=0 warnings=0 muted=517
- [x] `bash scripts/smoke-test-dune`：`PASS=170 FAIL=0 SKIP=104`（新增 8 条全过；104 条为无镜像产物常量 SKIP）
