# R76 Android super 固件深挖与差异分析（Dune r24 / 腾讯极光 4 Pro）

> 目标：离线解包腾讯极光 4 Pro 与 Dune HD Pro Vision 4K 官方固件，读取 Android
> `super` 分区内容并提取真实系统特性，对比两套固件差异；据此修复 `android-super.py`
> 特性提取器并补齐可验证的移植/缺口结论。

## 一、方案与执行清单

- [x] 1. 下载两套官方固件并校验 SHA256，确认可离线研究。
- [x] 2. 用 `payload_dumper` 解开 OTA payload，得到全部逻辑分区镜像（两套各 13 个）。
- [x] 3. 用 `debugfs` 只读递归提取 `system/vendor/product/system_ext/odm/odm_ext/oem` 到
       `/home/user/fw_research/{dune,tencent}/`，不挂载、不修改镜像。
- [x] 4. 对比真实分区树：build.prop、APK、init rc、权限 XML、内核模块、HAL 符号与
       Dune 自带 `system/dunehd/firmware` 配置/脚本。
- [x] 5. 修复 `android-super.py features` 离线扫描缺陷：system-as-root 合并树路径、
       多个 `--root [LABEL=]DIR`、`.ko/modules.load` 与 HAL 符号取证、BOM 兼容。
- [x] 6. 新增真实固件特性规则：`eac3_convert`、`vfd`、`miracast_hdcp2`、
       `ffmpeg_adec`、`hdr10_tmo`，并给出本机 CoreELEC 对照结论。
- [x] 7. 扩展 `scripts/smoke-test-dune` 第 26 节：模块/HAL/新特性断言、离线合并树
       与多 root 扫描断言。
- [x] 8. 全家桶复测与二次复测；提交并推送 `coreelec-21-cpm`。

## 二、固件来源与解包结果

| 项目 | Dune HD Pro Vision 4K | 腾讯极光 4 Pro |
|---|---|---|
| 固件文件 | `dune_firmware_tv184a_260724_0207_r24.dff` | `202107141618488034_update.zip` |
| 来源 | `https://files8.dune-hd.com/firmware/tv184a/dune_firmware_tv184a_260724_0207_r24.dff` | `https://vmat.gtimg.com/kt2/rom/202107141618488034_update.zip` |
| 大小 | 582 MB | 496 MB |
| SHA256 | `fd725449a4d7ce1f29022fde0b6d240418118be46ced650bd351a10cbffbdb7e` | `e082616ce407a2c784f886aed3a80d9210643d51de323e6ff90918045e442606` |
| 系统指纹 | `Google/ohm/ohm:11/RD2A.211001.002/R3.20260724:userdebug/test-keys` | `TencentBox/ohm/ohm:11/RQ2A.210305.007/autobuildpublish07101727:userdebug/dev-keys` |
| 系统构建日期 | 2026-07-24 | 2021-07-10 |
| 分区镜像 | 13 个（system 982M、vendor 224M、product 107M、system_ext 59M 等） | 13 个（system 853M、vendor 87M、product 63M、system_ext 68M 等） |
| 提取树大小 | 1.4 GB / 5675 个 system 文件 | 1.1 GB / 1932 个 system 文件 |

两套镜像的 `system/vendor/product/system_ext` 均为 ext2/ext4，均可被 `debugfs` 只读读取；
未发现 erofs/f2fs 分区。

## 三、真实固件特性对比

### 3.1 共同能力（两套固件均实锤）

- 平台代号 `ohm` / `sc2`，Android 11（API 30），动态分区（`ro.boot.dynamic_partitions=true`）、
  A/B 与 virtual A/B（`ro.build.ab_update=true`、`ro.virtual_ab.enabled=true`）。
- 视频/音频属性：AV1、Dolby Vision、Dolby Audio、DTS、SDR2HDR、AFBC、
  HDMI CEC、双 SPDIF、omx2、`ro.vendor.media.support.ffmpeg.adec=true`。
- 内核模块：`amvdec_av1.ko`、`dovi.ko`、`amlogic_fbc_lib.ko`、`hdr10_tmo_alg.ko`、
  `amvdec_h265.ko` 等；`vendor/etc/init/hdr10_tmo.rc` 在 early-init 加载
  `hdr10_tmo_alg.ko`。
- 两套 `vendor/lib/libpqcontrol.so` 都导出 `CPQControl::GetAipqEnable` /
  `SetAipqEnable`；Dune 与腾讯的 `vendor/bin/systemcontrol` 均引用这两个符号。
  这说明 AIPQ HAL 能力存在，但两套 build.prop 都**没有**设置
  `ro.vendor.platform.has.aipq`，运行时是否开放取决于上层设置/机型开关。

### 3.2 差异项（固件实锤）

| 特性/文件 | Dune r24 | 腾讯 4 Pro 2021 | 说明 |
|---|---|---|---|
| `ro.dunehd.eac3_convert=1` | 有 | 无 | Dune 专属 EAC3/AC3 转换属性 |
| `persist.vendor.openvfd=1` | 有 | 无 | Dune OpenVFD/前面板支持；其 `firmware/scripts/vfd_blink_loop.sh` 直接写 `/sys/class/tm1628_leds/write`（TM1628） |
| `persist.vendor.miracast.hdcp2=true` + `vendor.amlogic.hardware.miracast_hdcp2` | 有 | 无 | Dune 固件含 `miracast_hdcp2` 服务与 rc，腾讯未启用 |
| `ro.vendor.platform.has.pppoe=true` | 无 | 有 | 腾讯固件带 PPPoE 属性；Dune 无 |
| DVB/CI 模块 | 无 `ci.ko`/`dvb_demux.ko` | 有 `ci.ko`、`dvb_demux.ko`、`aml_hardware_dmx.ko` | 腾讯 4 Pro 固件保留数字电视/CI 模块 |
| `leds-tca6507.ko` | 无 | 有 | 腾讯固件 TCA6507 LED 驱动 |
| Dune APK | `dune.apk` `1.0.1-13-260724_0207_r24`，含 AI PQ/AI SR/Sharpen 设置类与 `persist.vendor.sys.aipq.info` / `aisr.info` | 无 Dune APK | Dune 的 AI PQ 模式语义仍为 low/middle/high/off，已由现有 `aipq-engine.sh` 对齐 |
| Dune 自带 Linux 固件目录 | `system/dunehd/firmware` 3010 个文件，含 `config/firmware_features.txt`（`newgui2021`、`apk`、`fw_apk` 等）、`controls_osd_config.json`、`vfd_blink_loop.sh`、`led_set.sh` | 无 | 可继续作为后续 UI/外设特性参考；OSD 原版配色（`#FF2A5CC0` 进度条、`#FFAFAFA0` 非激活文本）已记录 |
| 内核模块 vermagic | `hdr10_tmo_alg.ko` 5.4.125-android11 aarch64；`dovi.ko` 5.4.61-android11 aarch64 | `hdr10_tmo_alg.ko` 5.4.61-android11 aarch64；`dovi.ko` 5.4.61-android11 aarch64 | 均为 Android 5.4 aarch64，不能直接加载到 CoreELEC 4.9 内核 |

### 3.3 移植/不移植结论（诚实边界）

- **可记录并对照**：`eac3_convert`、`vfd`、`miracast_hdcp2`、`ffmpeg_adec`、`hdr10_tmo`、
  `aipq_hal` 全部纳入特性扫描器，自动给出 CoreELEC 本机状态。
- **不移植 `hdr10_tmo_alg.ko`**：Android 5.4 aarch64 模块与 CoreELEC 4.9 内核 ABI
  不兼容，强行 `insmod` 必失败；扫描器标记 `hdr10_tmo`，本机结论为 `n/a`。
- **不移植 `miracast_hdcp2`**：CoreELEC 无 Miracast/HDCP2 RX 用户态栈，结论 `n/a`。
- **不移植 AISR**：Dune APK 虽定义 AI SR 设置类并通过反射调用 HAL，但
  `systemcontrol`/`libpqcontrol.so` 未导出 AISR 符号，且 4.9-20 内核无独立 aisr 节点；
  不伪造功能。
- **`/sys/class/video/sharp`**：Dune APK 的 Sharpen 设置写此节点，但 4.9-20 内核的
  `video` class 无该属性；现有 `vxp-engine.sh` 已把 `sharp`/`sharpness` 作为可选探测项，
  无节点时如实跳过，不新增伪写入。
- **VFD**：Dune 固件脚本证实 TM1628 写入路径；CoreELEC 当前无 tm1628 内核驱动，
  现有 `ess-hw-detect.sh` 的 `usb_vfd`（FD650/TM1628）探测保持可用，扫描器只做记录。
- **EAC3 转换**：Dune 专属属性在 CoreELEC 侧对应 Kodi 音频转码/透传能力；
  已有 `audio-hotplug.py` 时扫描器判定 `present`，否则记为 `record`（Kodi 设置控制）。

## 四、代码修复清单（已提交）

1. **修复离线合并树漏扫**（真实固件暴露）：
   - 原 `APK_DIRS/INIT_DIRS/PERM_DIRS` 仅覆盖挂载后的扁平布局；把真实提取树
     `<root>/system/system/...` 当 root 扫描时，系统 APK（如 `DuneHDSystemUI.apk`）、
     `system/etc/init`、权限 XML 会全部漏掉。
   - 新增 `system/system/{app,priv-app}`、`system/system/etc/{init,permissions}`、
     `system/system_ext/...`、`system/product/...`、`odm_ext`、`oem` 等路径变体。
2. **多 root 扫描**：`features` 支持重复 `--root [LABEL=]DIR`，可一次合并扫描
   system/vendor/product 多分区树；JSON `roots` 保留标签，文本输出逐 root 展示。
3. **完整取证**：
   - 新增 `.ko` 文件 + `modules.load/modules.load.recovery` 扫描，输出
     `modules.files/loaded`。
   - 新增 `HAL_MARKERS` 扫描 `vendor/lib/libpqcontrol.so` 的
     `GetAipqEnable+SetAipqEnable`，输出 `hal.aipq.present/evidence`。
   - `read_props` 去掉 UTF-8 BOM，避免腾讯 vendor `build.prop` 首行注释 BOM 干扰。
4. **真实特性规则**：新增 `eac3_convert`、`vfd`、`miracast_hdcp2`、`ffmpeg_adec`、
   `hdr10_tmo` 能力项及对应 `local_check` 结论（present/record/n/a）。
5. **测试**：`scripts/smoke-test-dune` 第 26 节增加模块/HAL/新特性断言、离线合并树
   `system/system` 布局断言、多 `--root LABEL=DIR` 断言。

## 五、真实固件扫描验证结果

对 `/home/user/fw_research/{dune,tencent}` 合并树运行：

```sh
python3 projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/android-super.py \
  features --root dune=/home/user/fw_research/dune --json
python3 projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/android-super.py \
  features --root tencent=/home/user/fw_research/tencent --json
```

| 指标 | Dune r24 | 腾讯 4 Pro |
|---|---|---|
| APK 去重总数 | 99 | 74 |
| init rc 文件数 | 114 | 109 |
| init 提取 sysfs 路径数 | 357 | 352 |
| 权限 XML / feature 数 | 56 / 44 | 49 / 42 |
| `.ko` 文件 / modules.load 条目 | 72 / 71 | 50 / 49 |
| Dune 专属特性 | `eac3_convert=true`、`vfd=true`、`miracast_hdcp2=true` | 均为 false |
| 共有特性 | `av1/dolbyvision/dolby/dts/sdr2hdr/afbc/cec/dualspdif/omx2/ffmpeg_adec/hdr10_tmo`、`hal.aipq=true` | 同左（另 `pppoe=true`） |

## 六、复测记录

环境：VM / CoreELEC 源码树；离线固件树只读分析，未把任何固件镜像/专有二进制提交进 git。

| 检查 | 结果 |
|---|---|
| `bash scripts/lint.sh` | FAIL=0 SKIP=0（py_compile/pyflakes/flake8/pylint/black/mypy、shellcheck、cppcheck/clang-tidy/ASan、kdk 全通过） |
| `ant -f verify/build.xml validate audit kdk lint` | BUILD SUCCESSFUL（validate/audit/kdk 通过；内层 lint SKIP=1 为既有项） |
| `scripts/verify-kdk` | errors=0 warnings=0 muted=517 |
| `skin_audit.py --root .` | 8 项全 PASS |
| shellcheck `-s busybox -S style`（dune-features） | 0 发现 |
| `python3 -m compileall` / `pyflakes` | 通过 |
| `bash scripts/smoke-test-dune` | PASS=185 FAIL=0 SKIP=104（新增 3 条 super/合并树/多 root 判据） |
| 二次复测 | `lint.sh` FAIL=0 SKIP=0；`ant validate audit kdk lint` BUILD SUCCESSFUL；`smoke-test-dune` PASS=185 FAIL=0 SKIP=104 |

诚实边界：本机无 4 Pro 真机、无真实 super 块设备与 loop 挂载权限；离线树来自官方固件
`payload.bin` + `debugfs` 提取，挂载用户态行为需在盒子上再跑 `android-super.py features`
确认。HAL 符号扫描只证明导出符号存在，不等同于运行时 AIPQ 算法已启用；所有固件镜像与
解包文件仅留存在本机 `/tmp/fw_research`、`/home/user/fw_research`，未进入仓库。