# R75 · Android super 分区读取、特性提取与蓝光机固件可移植功能

日期：2026-12-16
范围：Amlogic-ng / CoreELEC 21.3（`coreelec-21-cpm`）

## 一、目标

1. 在 CoreELEC 只读解析并访问 4 Pro eMMC 上保留的 Android `super` 动态分区。
2. 从 `super` 内的 Android 系统（`system` / `vendor` / `product` / `system_ext` / `odm`）
   提取 Android 系统特性与固件差异，输出可读报告 / JSON，并逐项对照本机 CoreELEC 能力。
3. 根据 4 Pro Android 固件与 Dune 蓝光机 APK/固件的逆向对比，选取**在本机内核真实存在、
   可离线验证**的功能做针对性移植。

## 二、逆向证据与对比结论

### 2.1 4 Pro Android 属性（`vendor_build.prop`）与 CoreELEC 对照

| Android 能力/属性 | 4 Pro 值 | CoreELEC 现状 | 处理 |
|---|---|---|---|
| 系统版本 | Android 11 / SDK 30 | — | 仅扫描记录 |
| 动态分区 / A/B / Virtual A/B | 均 `true` | 无 liblp、无 dm 工具 | 新增只读 super 解析器 |
| AV1 硬解 `support.av1` | `true` | `media_modules-aml` 已加载 `amvdec_av1` | 特性扫描标注已具备 |
| Dolby Vision / Dolby / DTS | `true` | `amdolby_vision` + VS10/DV 引擎已有 | 特性扫描标注已具备 |
| SDR2HDR `sdr2hdr.enable` | `true` | `vs10-engine.sh` 已有 HDR10 决策写入 | 特性扫描映射已有引擎 |
| AFBC `vendor.afbcd.enable` | `1` | GPU/显示由内核处理，无独立开关 | 仅记录 |
| 双 SPDIF `is.dualspdif` | `true` | 音频热插拔脚本已覆盖常见输出 | 仅记录 |
| HDMI CEC | `need.display.hdmicec=true` | `CONFIG_AMLOGIC_CEC=y` | 特性扫描标注内核具备 |
| PPPoE `has.pppoe` | `true` | 内核 `CONFIG_PPPOE=m`，但无 `pppd` 用户态 | 记录缺口，不伪造 |
| Tuner / TV | 均为 0 | 无 | 忽略 |
| AI PQ | Dune APK 有 `ro.vendor.platform.has.aipq` / `persist.vendor.sys.aipq.info` | 已移植 `aipq-engine.sh`（R68/上一阶段） | 特性扫描映射已有 |

### 2.2 Dune 蓝光机 APK 对比（`dune-aurora-final.apk` 反编译字符串）

- 画质路径：
  - `/sys/module/di/parameters/bypass_all` —— 4.9-20 内核
    `drivers/amlogic/media/deinterlace/deinterlace.c:9850` 实锤存在
    `module_param_named(bypass_all, bypass_all, int, 0664)`，`is_bypass()` 直接返回 1。
    当前 `vxp-engine.sh` 对 `deinterlace=off` 只记录偏好不写节点 → **本阶段移植**。
  - `/sys/class/video/{brightness,contrast,saturation,sharp}`、`/sys/class/tsync/*`、
    `/sys/class/amhdmitx/amhdmitx0/config`、`/sys/module/aml_media/parameters/dolby_vision_mode`、
    `/sys/class/amdolby_vision/src_format` 等：前者已在 VXP/VS10 探测候选中；
    4.9-20 内核 `video.c` 无 `sharp` class attr，`aml_media` 模块 4 Pro 内核不存在
    （VS10 已以 `amdolby_vision` 为首选、`aml_media` 仅 fallback），不误写。
  - `persist.vendor.sys.aipq.info` / `persist.vendor.sys.aisr.info`：Dune 的 AI SR
    在 4.9-20 4 Pro 内核无独立 `aisr` 节点，不伪造。
- 其他可移植点评估：
  - Dune APK 的 `/sys/class/video/sharp` 无对应内核节点（同前，不新增伪功能）；
  - `/sys/class/amdolby_vision/*` 高级节点已在 VS10 探测中如实输出 `<absent>`；
  - VFD 灯控/亮度已由既有 `usb_vfd`/tm1628 路径覆盖。

## 三、实施清单

- [x] 1. 引入 R69 只读 `android-super.py`（`info/list/mount/dump`），并补：
      - 元数据槽位选择：`--slot N` / `ANDROID_SUPER_SLOT` / `/proc/cmdline`
        `androidboot.slot_suffix`（`_a`→0，`_b`→1），无依据时回退首个有效槽位；
      - 不写 super、不修改分区表，挂载 `ro,noload`。
- [x] 2. 新增 `android-super.py features` 子命令：
      - 自动扫描已挂载的 `/storage/super/<part>`（或 `--root <dir>` 离线扫描目录）；
      - 支持 `--dest` 挂载目录、`--json`、`--mount`（先尝试挂载可用单段 ext4 再扫描）；
      - 提取 `build.prop` / `*.prop`（build、vendor、product、system_ext、odm），
        归纳 Android 版本、SDK、安全补丁、动态分区、A/B/Virtual A/B、AV1、Dolby/DTS/DV、
        SDR2HDR、AFBC、CEC、双 SPDIF、PPPoE、AI PQ 等能力；
      - 提取 APK 清单（`app`/`priv-app`/`vendor/app`/`product/app` 等，标注 Dune/Dolby/AIPQ 等关键字）、
        `init*.rc` 引用的 `/sys`、`/proc` 路径与 `setprop` 属性、权限 XML 中的特性名；
      - 对照本机（`/proc/modules`、`/sys`、`/usr/lib/coreelec` 脚本、`/proc/config.gz` 等）
        输出「已有 / 缺失 / 仅记录」结论，不伪造未验证能力；
      - 纯离线 `--root` 模式无需 loop/root，便于 VM 单测。
- [x] 3. `vxp-engine.sh` 接入 Dune/Android 实锤节点 `/sys/module/di/parameters/bypass_all`：
      - 加入 `--probe` 候选与只读诊断；
      - `--apply` 时 `deinterlace=off` 写 `1`，`auto` 写 `0`（节点存在且可写才写，
        不存在仍保留偏好并明确日志，不误报成功）。
- [x] 4. `dune-control` 插件：系统菜单新增「安卓分区特性」入口，调用
      `android-super.py features`（脚本缺失/无 super 时给出可读提示），补中英字符串。
- [x] 5. `smoke-test-dune` 增加 super 与特性提取、VXP bypass_all 断言（实机运行期 `dune-selftest.sh` 不塞入依赖真机 super 的恒失败项）；
      同步 `scripts/lint-scope.txt`（若未包含）。
- [x] 6. 全家桶复测并二次复测：`lint.sh`、`ant validate audit kdk lint`、
      `skin_audit.py`、`verify-kdk`、`smoke-test-dune`、shellcheck（dune-features）、
      python compileall/pyflakes/unittest、`bash -n`；复测报告与清单打钩。

## 四、验收与诚实边界

- VM 无真实 4 Pro `super` 镜像与 `/dev/loop-control`，无法执行真机 loop 挂载；
  用合成 LP super 镜像验证 `info/list/dump`、无 loop 时优雅降级，用合成目录树验证
  `features` 提取/对照/JSON 输出；真机挂载与真实 Android 特性清单需在盒子上跑一次确认。
- 不修改 `super` 分区内容，不擦除/重建分区表；所有扫描/挂载均为只读。
- 不在 4.9-20 内核不存在的节点上伪造效果（如 `sharp`、`aml_media`、独立 `aisr`）。
- 不主动升级版本号（皮肤 `2.0.0~rc129`、固件 `1.0.1R1beta53`、dune-control `1.0.2`）。

## 五、实现记录（R75）

- 新增 `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/android-super.py`：
  - 保留 `info/list/mount/dump` 只读能力；`parse_meta` 支持槽位选择
    （`--slot N` > `ANDROID_SUPER_SLOT` > `/proc/cmdline androidboot.slot_suffix` > 首个有效槽位），
    主元数据损坏时可在同 slot 内回退备份元数据。
  - 新增 `features [--root DIR] [--dest DIR] [--local-root DIR] [--json]`：
    - 默认从 super 只读自动挂载单段 ext4 分区（多段 linear ext4 先导出临时 img 再 loop 挂载，
      空间不足明确 SKIP；扫描后自动 umount + 清理 loop / 临时文件）；已挂载的 `/storage/super/<part>` 直接复用；
    - `--root` 可对已挂载/已导出的 Android 目录树离线扫描（VM 单测使用，不依赖 loop/root）；
    - 提取 `build.prop/default.prop/*.prop`、APK 列表（关注 Dune/Dolby/AIPQ/VFD 等关键字）、
      init rc 中 `/sys` `/proc` 路径、`setprop` 属性、`modprobe/insmod` 模块、权限 XML feature；
    - 将 Android 声明能力（AV1 / Dolby Vision / Dolby / DTS / SDR2HDR / AFBC / CEC /
      双 SPDIF / PPPoE / AI PQ / 动态分区 A/B 等）逐项对照本机内核节点与
      `/usr/lib/coreelec` 脚本，输出 `present/missing/record/n/a` 与 `gaps`，不伪造缺失能力。
- `vxp-engine.sh`：
  - 探测候选新增 `/sys/module/di/parameters/bypass_all`；
  - `--preset <p> --apply`：`deinterlace=off`（game）写 `1`，其余 `auto` 写 `0`；
    节点缺失时保留偏好并日志说明，全部节点不可写时仍返回非 0。
- `dune-control/default.py`：
  - 系统菜单新增 `#30309`「安卓分区特性 / Android partition features」，
    通过 `/usr/bin/python3 /usr/lib/libreelec/android-super.py features` 只读扫描并 textviewer 展示；
  - 中英 `strings.po` 补齐 `#30309`。
- `scripts/lint-scope.txt` 补登 `android-super.py`；`scripts/smoke-test-dune` 新增第 26 节 13 条断言。

## 六、复测记录

环境：VM / CoreELEC 源码树（未构建镜像，104 条镜像级断言 SKIP；无真实 super 与 `/dev/loop-control`）。

| 检查 | 结果 |
|---|---|
| 合成 LP super（2 slot × 主/备，system/vendor/product）`list` | 识别 3 个逻辑分区、vendor 2 段、fs=ext4 |
| `--slot 1 info` | `active: slot1`，槽位选择生效 |
| 多段 `dump vendor` | 输出 131072 字节（256 扇区 × 512B） |
| 无 loop 环境 `features` 自动扫描 | 正常输出报告、SKIP 说明，无 traceback |
| `features --root --local-root --json` | 提取 release/sdk/AV1/AIPQ/APK/init sysfs/权限 feature，对照 av1/aipq=present、pppoe=missing |
| VXP mock | game/off → `bypass_all=1`；standard/auto → `bypass_all=0`；probe 显示节点 |
| `bash scripts/lint.sh` | FAIL=0 SKIP=0（py_compile/pyflakes/flake8/pylint/black/mypy、shellcheck、cppcheck/clang-tidy/ASan、kdk 全通过） |
| `ant validate audit kdk lint` | BUILD SUCCESSFUL（内层 lint SKIP=1 为既有项） |
| `skin_audit.py` | 8 项全 PASS |
| `verify-kdk` | errors=0 warnings=0 muted=517 |
| shellcheck `-s busybox -S style`（dune-features） | 0 发现 |
| `bash scripts/smoke-test-dune` | PASS=183 FAIL=0 SKIP=104 |

诚实边界：本机无 4 Pro 真机、真实 super 镜像、root 与 loop 设备，loop 挂载与真实 Android
分区内属性/APK 清单需在盒子上运行 `python3 /usr/lib/libreelec/android-super.py features` 最终确认；
`pppoe` 因无 `pppd` 用户态记为缺口未实现；erofs/f2fs 分区当前内核不支持挂载扫描（会 SKIP 并提示）。
