# Super / Android 特性闭环清单（rc129）

> 数据来源：对离线解包的 Dune HD Pro Vision 4K（r24）与腾讯极光 4 Pro（2021）真实固件树重新执行
> `android-super.py features --json`，并结合当前 `coreelec-21-cpm` 源码/打包定义逐项闭环。
> 说明：本机 VM 未安装镜像产物，表中“CoreELEC 实现状态”依据仓库源码与打包定义；标注“待真机”的项必须在盒子上确认。

## 1. 固件扫描基线（可复现）

```sh
python3 projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/android-super.py \
  features --root dune=/home/user/fw_research/dune --json
python3 projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/android-super.py \
  features --root tencent=/home/user/fw_research/tencent --json
```

| 指标 | Dune r24 | 腾讯 4 Pro |
| --- | --- | --- |
| 检出能力（capabilities=true） | 17 项 | 16 项 |
| 固件专属项 | `eac3_convert`、`vfd`、`miracast_hdcp2`、`hal.aipq` | `pppoe` |
| 共有项 | AV1、DV、Dolby/DTS、双 SPDIF、SDR2HDR、AFBC、CEC、ffmpeg_adec、hdr10_tmo、omx2、vulkan、动态分区/A-B/Virtual A-B | 同左 |
| HAL 取证 | `libpqcontrol.so` 导出 `GetAipqEnable+SetAipqEnable` | 同左 |

## 2. 逐项闭环矩阵

| 特性 | Dune | 4 Pro | CoreELEC 实现状态 | 闭环结论 | 验收条件 / 边界 |
| --- | --- | --- | --- | --- | --- |
| `dynamic_partitions` / `ab_update` / `virtual_ab` | true | true | `android-super.py info/list/dump/features` 只读解析 super 与槽位 | **仅记录（读取能力已做，不移植 Android 槽位机制）** | 真机只读运行 `features` 确认挂载/扫描 |
| `av1` | true | true | Amlogic 内核/`media_modules-aml` 具备 `amvdec_av1` | **已具备** | 真机播放 AV1 片源验证硬解 |
| `dolby_vision` | true | true | `dovi5` 原厂 blob + `vs10-engine.sh` + 可回滚配置 | **已移植** | 真机验证 DV/HDR10/SDR 策略与 FEL |
| `dolby_audio` / `dts` / `dualspdif` | true | true | `audio-hotplug.py` 按 `aud_cap` 切换直通；Kodi 音频设置 | **已具备（运行期自动配置）** | 真机 HDMI 热插拔与功放直通验证 |
| `sdr2hdr` | true | true | `vs10-engine.sh` HDR10 输出决策 | **已移植** | 真机 HDR 输出行为验收 |
| `hdmi_cec` | true | true | 内核 `CONFIG_AMLOGIC_CEC=y`，`/sys/class/cec` 运行期节点 | **已具备** | 真机 HDMI-CEC 联动验证 |
| `afbc` | true | true | 由 GPU/Mali 驱动处理，无独立开关 | **仅记录** | 不新增伪开关 |
| `eac3_convert` | true | false | `dune-control` AC3 转码开关（`audiooutput.ac3transcode`）+ `audio-hotplug.py` 不覆盖该设置 | **已移植** | 真机播放 EAC3/AC3 验证转码生效与关闭回退 |
| `vfd` | true | false | 无 `tm1628` 内核驱动；`ess-hw-detect.sh` 探测 USB VFD（FD650/TM1628） | **有条件（仅外接 USB VFD 探测，未移植内置 TM1628）** | 真机 USB VFD 节点验证；内置 VFD 需内核驱动，不伪造 |
| `miracast_hdcp2` | true | false | CoreELEC 无 Miracast/HDCP2 RX 用户态栈 | **不可移植** | 不立项，保持扫描记录 |
| `ffmpeg_adec` | true | true | Kodi 内置 FFmpeg 音频解码 | **已具备（能力等价）** | 常规播放验证 |
| `hdr10_tmo` | true | true | 固件模块为 Android 5.4 aarch64 `hdr10_tmo_alg.ko`，ABI 与 4.9 内核不兼容 | **不可移植** | 不强行 insmod |
| `omx2` | true | true | Kodi 走 `AMLCodec`/FFmpeg，不使用 Android OMX2 | **仅记录（无需移植）** | 不新增接口 |
| `vulkan` | amlogic | amlogic | GPU 驱动提供 Vulkan，运行期确认 | **仅记录** | 真机 `vulkaninfo`/libvulkan 验证 |
| `pppoe` | false | true | 已新增 `packages/network/ppp`（pppd 2.4.9 + `pppoe.so`）、`pppoe.service`、`pppoe-ctl.sh`、dune-control 菜单 | **已移植（待真机/交叉构建验收）** | aarch64 交叉构建 + 真机拨号/断线/DNS 恢复 |
| `hal.aipq` | true（HAL 符号） | true（HAL 符号） | `aipq-engine.sh` 映射 4.9-20 真实节点（25 场景表 + `am_vecm aipq_en`），只有可写节点才应用 | **已移植（软件语义映射）** | 真机节点权限/读写与画面效果验收；无节点时诚实报不可用 |
| `sharp` / `aisr` / `aml_media` | Dune APK 引用 | 无 | 4.9-20 内核无对应节点（`sharp`/`aisr`），`aml_media` 不存在 | **不可移植（不伪造）** | 探测候选保留只读诊断，无节点时 `<absent>` |

## 3. 代码侧对应位置

- Super/Android 特性扫描：`projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/android-super.py`
- AI PQ：`packages/addons/script/dune-features/scripts/aipq-engine.sh`
- VS10/SDR2HDR：`packages/addons/script/dune-features/scripts/vs10-engine.sh`
- 音频直通：`packages/addons/script/dune-features/scripts/audio-hotplug.py`
- AC3 转码开关：`packages/addons/script/dune-control/default.py`（`AUDIO_SETTING_AC3_TRANSCODE`）
- PPPoE：`packages/network/ppp/`、`packages/addons/script/dune-features/system.d/pppoe.service`、`packages/addons/script/dune-features/scripts/pppoe-*.sh`
- 扫描器本地对照规则：`android-super.py::local_check()`（`present/missing/record/n/a`）

## 4. 待真机确认的闭环动作

1. 在盒子上执行 `python3 /usr/lib/libreelec/android-super.py features`，保存 JSON 作为真机基线。
2. 逐项验证：AV1 硬解、DV/VS10、CEC、音频直通、AC3 转码、PPPoE、AI PQ 节点读写与画面效果。
3. 真机无权限/无节点的项（VFD 内置、AISR、HDR10 TMO）保持“不可移植/仅记录”，不添加假 UI。