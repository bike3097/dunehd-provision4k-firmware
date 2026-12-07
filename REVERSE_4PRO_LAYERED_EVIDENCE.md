# 4Pro 固件分层取证报告（修正版）

> 日期：2026-12-07
> 目标机：腾讯极光 4 Pro（A4111 / Amlogic S905X4-J / sc2 / CoreELEC NG 4.9）
> 技能：reverse-engineer-anything（REA v7.0.0，Node 22.23.5）
> 更正对象：`REVERSE_4PRO_FEATURE_ADJUDICATION.md`（上一轮报告，存在方法论错误）

---

## 0. 上一轮错误纠正（用户指出，已核实）

**用户指正**：`dune-aurora-final.apk` 不是 4Pro 内置 APK，而是 **Dune HD Pro Vision 4K（Realtek RTD1619DR）原厂 APK**。

**核实证据（git + dex 双平台）**：
1. git 提交 `ec6a34c`：`feat: add Dune HD Pro Vision 4K bluray player APK (patched for Tencent Aurora 4 Pro)`，
   说明写明 `com.dunehd.app v1.0.1-13-250815`，patch 内容仅为：
   - 移除 `sharedUserId=android.uid.system`
   - `targetSdkVersion 31→30`
   - 移除签名级权限（DEVICE_POWER / READ_FRAME_BUFFER / RECEIVE_LAUNCH_BROADCASTS）
   - 重签名（v1+v2+v3 debug key）
   - **没有重写 dex 功能代码**。
2. dex 同时含 Realtek 与 Amlogic 双平台代码：
   - Realtek：`HD_ANDROID_PLATFORM_RTD1619`、`OMX.realtek.video.decoder`、`rtk.feature-tunneled-playback`
   - Amlogic：`FwAPKAmlogicDisplayManager`、`VideoControlImplAmlogic`、`aml_media`、`amhdmitx`、`fd650_dev`
   - 平台抽象层：`PlatformFactory` / `PlatformHolder` / `DisplayManager`（按硬件自动选分支）

**结论**：这是 Dune **全产品线通用包**（Realtek 原厂 + 官方 Amlogic 机型分支），community 只 patch 了 Manifest 让它能装到 4Pro。
上一轮把它当作"4Pro 专属 APK"、并用它推断 4Pro 硬件能力，是**方法论错误**。

---

## 1. 正确的分层取证原则

| 层次 | 证据源 | 能证明什么 | 不能证明什么 |
|------|--------|-----------|-------------|
| L1 硬件底座 | 4Pro 内核源码 / DTS / vendor.prop | 4Pro **真实存在**的节点与能力 | 用户交互逻辑 |
| L2 Dune 交互 | Dune APK（Realtek 原厂 + 官方 Amlogic 分支） | Dune 定义了哪些功能、如何映射档位 | 4Pro 是否具备该硬件 |
| L3 交集移植 | L1 ∩ L2 | 可移植到 4Pro 固件的功能 | — |

> 只有 L1∩L2 才可移植；L2 有而 L1 无 = 4Pro 不支持，裁剪；L1 有而 L2 无 = 4Pro 原生能力，Kodi 侧处理。

---

## 2. L1：4Pro 硬件底座能力（内核源码实锤）

| 能力 | 内核证据 | 节点/参数 | 结论 |
|------|---------|----------|------|
| Dolby Vision | `amdolby_vision.c` `module_param_cb(dolby_vision_mode)` + `.config` `CONFIG_AMLOGIC_MEDIA_ENHANCEMENT_DOLBYVISION=y` | `/sys/module/**amdolby_vision**/parameters/dolby_vision_mode` | ✅ 支持 |
| **AI PQ 画质增强** | `vpp_pq_process.c`（`aipq_set_policy`/`aipq_tiir_policy_proc`）+ `CONFIG_AMLOGIC_MEDIA_VIDEO_PROCESSOR=y` | `/sys/class/video/pq_default`、`pq_data`、`cur_ai_scenes` | ✅ **支持（重大新发现）** |
| 锐化/亮度/对比/饱和 | Dune APK 引用 `/sys/class/video/{sharp,brightness,contrast,saturation}` | 需实机确认节点 | 🟡 Dune 引用 |
| USB VFD | DTS `i2c@6c000/tca6507@45` 蓝灯；内核 tm1628 补丁 | `fd650_dev`/`tm1628_leds`（外置模块才出现） | 🟡 外接支持 |
| ESS DAC | DTS 音频仅 `sc2_codec_T9015` + `aml_dummy_codec` | 无 | ❌ 不支持 |
| Realtek VXP | 无（Amlogic 平台） | 无 | ❌ 不支持 |

### 2.1 关键更正：DV 参数模块
- 上一轮把 `/sys/module/**aml_media**/parameters/dolby_vision_mode` 设为首选（依据 Dune APK）。
- **4Pro 内核实际只有 `amdolby_vision` 模块**，`aml_media` 模块在内核中不存在。
- 必须把首选改回 `amdolby_vision`，`aml_media` 仅作其它 Amlogic 机型 fallback。

### 2.2 AI PQ 接口规格（内核源码逆向）
```
/sys/class/video/pq_default : 写 10 个整数（SCENES_VALUE=10）设置默认场景 PQ 值
/sys/class/video/pq_data     : "1 <scene 0~23> <idx 0~9> <val>=0" 写；"0 <scene> <idx>" 读
/sys/class/video/cur_ai_scenes : 只读，当前 AI 场景
/sys/module/.../aipq_set_policy : AI PQ 策略（模块参数）
```
> 这些是底层 PQ 寄存器值，需 Dune 的档位映射表才能转成直观档位（L2 提供）。

---

## 3. L2：Dune 交互逻辑（APK dex 静态取证，REA 引擎 + strings）

Dune 官方 Amlogic 分支（`FwAPKAmlogicDisplayManager`）实现的产品级画质功能：

| 功能 | 类/方法 | 取值 | 属性/接口 |
|------|--------|------|----------|
| AI PQ 模式 | `PictureQualityAiPqModeVideoSetting` / `getAipqEnable` / `SetAipqMode` | low/middle/high/no | `persist.vendor.sys.aipq.info` + vendor HAL |
| AI PQ 信息 | `PictureQualityAiPqInfoVideoSetting` / `getAisr` | yes/no | `persist.vendor.sys.aisr.info` |
| AI SR 超分 | `PictureQualityAiSrModeVideoSetting` / `SetAisrMode` | low/middle/high/no | AISR HAL |
| 锐化 | `PictureQualitySharpenVideoSetting` | — | `/sys/class/video/sharp` |
| DV 黑位 | `PictureQualityDvBlackLevelsVideoSetting` | yes/no | — |
| DV 输出模式 | `DoviOutputModeVideoSetting` | STD/LLDV/AUTO/DISABLE + 10b/12b RGB/YUV | `dolby_vision_mode` |
| DV CM v4.0 | `DoviStdCMV4ModeVideoSetting` | enabled/disabled | `dovi_std_cmv4_mode` |
| VS10 状态 | `Platform$DoviVS10Status` / `hasDoviVS10` | — | `src_format` / `dv_cap` |

**这些是产品级画质增强，远超上一轮那个"伪 VXP"（Amlogic amvideo 近似）。**

---

## 4. L1∩L2：可移植功能裁决

| 功能 | L1(4Pro内核) | L2(Dune) | 裁决 |
|------|:---:|:---:|------|
| Dolby Vision 输出模式 | ✅ amdolby_vision | ✅ STD/LLDV/CMv4 | ✅ **移植**：对齐 Dune DV 模式语义到 4Pro 节点 |
| AI PQ 画质增强 | ✅ vpp_pq_process + pq_default/pq_data | ✅ 低/中/高/关 | ✅ **移植**：把 Dune 档位映射到 4Pro PQ 节点 |
| 锐化/亮度/对比/饱和 | 🟡 节点待实机 | ✅ | 🟡 探测优先，存在才写 |
| 自动帧率 AFR | ✅ tsync 节点 | ✅ APKAfr 系列 | ✅ 已有 Kodi JSON-RPC 实现 |
| USB VFD | 🟡 外接模块 | ✅ FD650/TM1628 | 🟡 探测优先（已实现 usb_vfd） |
| ESS DAC | ❌ | ✅ | ❌ 裁剪 |
| Realtek VXP | ❌ | ✅（原厂 Realtek） | ❌ 裁剪（已移除入口） |

---

## 5. REA 引擎反编译实锤（jadx 0.8.0）

引擎就绪：Node v22.22.3 → **v22.23.5**（nvm + npmmirror 国内镜像），REA CLI v7.0.0，
jadx-headless-mcp 0.8.0（SHA256 `4b9a01c2...` 校验通过，ghfast.top 镜像下载）。
`rea doctor` Node/host/jadx 三项 healthy。

### 5.1 Dune AI PQ 档位语义（jadx Pseudocode，`PictureQualityAiPqModeVideoSetting.apply()`）
```java
if ("no".equals(value))       { setAipqEnable(false); mode = -1; }
else if ("middle".equals)     { setAipqEnable(true);  mode = 2;  }
else if ("high".equals)       { setAipqEnable(true);  mode = 3;  }
else /* low */                { setAipqEnable(true);  mode = 1;  }
SystemControlManager.SetAipqMode(mode, 1);
```
**档位语义确定：off=-1 / low=1 / middle=2 / high=3。**

### 5.2 Dune 底层写入方式（不可直接照搬）
`SystemControlManager.SetAipqMode/GetAipqMode/setAipqEnable/getAipqEnable`
全部是反射调用私有 `manager` 对象（`Method.invoke(this.manager, ...)`）——即 Dune 私有
Android vendor HAL，**CoreELEC 不存在**。因此只能移植档位语义，写入改用 4Pro 内核节点。

### 5.3 4Pro 内核 AI PQ 节点（L1，源码行号可回查）
- `vpp_pq_process.c:107` `module_param(aipq_set_policy, uint, 0664)` → `/sys/module/amvideo/parameters/aipq_set_policy`
- `vpp_pq_process.c:58` `vpp_pq_data[25][10]` 神经网络场景 PQ 强度表（0-100）
- `video.c:12862` `__ATTR(pq_default, 0664, ...)` → `/sys/class/video/pq_default`（写 10 维默认场景 PQ）
- `video.c:12882` `__ATTR_WO(pq_data)` → `"1 <scene 0~23> <idx 0~9> <val>"` 写
- `.config` `CONFIG_AMLOGIC_MEDIA_VIDEO_PROCESSOR=y`

---

## 6. 已实施移植

| 文件 | 改动 | 依据 |
|------|------|------|
| `vs10-engine.sh` | DV_MODE 首选改回 `amdolby_vision`（`aml_media` 降级为 fallback） | L1 内核无 aml_media 模块，`amdolby_vision.c` 实锤 |
| `aipq-engine.sh`（新增） | AI PQ 档位引擎：off/low/middle/high → Dune 语义 -1/1/2/3；映射到 `aipq_set_policy` 开关 + `pq_default` 10维强度按 0/50/75/100% 缩放 | L2 jadx 档位语义 + L1 内核节点，节点缺失优雅降级 |
| `default.py` | 视频菜单移除旧 VXP info，新增 AI PQ 档位 combo + 探测按钮；新增 `_aipq_get/_set/_probe` | L1∩L2 |
| `strings.po`（中英） | 新增 31520-31526（Off/Low/Middle/High + 说明 + 档位 + 探测） | — |

验证：全部脚本 `sh -n` 通过、default.py AST 通过、po 138 条 ID 无重复且 msgid/msgstr 配对。
mock 测试：无节点降级为仅保存偏好；有节点 apply high→policy=1+pq_default 原值，
apply low→policy=1+pq_default 缩放 50%（50→25/20→10），apply off→policy=0。全部符合预期。

---

## 7. 诚实边界（未验证）

- 4Pro 真机 `/sys/module/amvideo/parameters/aipq_set_policy` 与 `/sys/class/video/pq_default` 是否实际可写
  （内核源码确认节点定义，但真机内核版本/权限可能不同，脚本已做探测+降级）。
- Dune low/middle/high → 强度系数 50/75/100% 是**合理映射**而非原厂精确值
  （原厂精确 PQ 表在私有 HAL 内，无法从 APK 静态提取；本实现保留用户可调偏好且节点存在才写）。
- 需实机确认 AI PQ 场景分类效果（神经网络场景识别依赖 4Pro VPP 硬件）。
