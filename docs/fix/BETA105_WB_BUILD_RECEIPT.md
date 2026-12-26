# BETA105 WB 专属处理回执（beta104–beta105 累计增量构建与真机验收）

> **状态：WB 已增量构建、全量门禁通过、发布上线；真机验收待用户执行。**
> 上一份已完成的 WB 构建回执是 `docs/fix/BETA103_WB_BUILD_RECEIPT.md`（beta103，30 个 Kodi 补丁 / 13 个设备内核补丁 / `dune-selftest v6.4`）。beta104（R257）、beta105（R258）源码已入库但未 WB 构建；本次由 beta105 一次性累计并入并增量构建发布；R259 为 Dune r24 内核/DTB/配置逆向对照，结论为当前固件无代码缺口，不产生构建改动。

- 目标版本：`1.0.1R1beta105`（`DUNE_RELEASE_TAG` 单点）
- 源码分支/仓库：`coreelec-21-cpm` / `github-dune:bike3097/dunehd-provision4k-firmware.git`
- 拉取基线提交：`6d416b9f6c9c6010164512ee2fddde0ac33871ac`（`docs: R259 Dune r24 内核/DTB/配置逆向对照`），快进合并，工作树干净
- 镜像内组件目标口径：皮肤 `2.0.0~rc175`、`script.dune-control 1.0.17`、`dune-features 1.0.14`、`dune-selftest v6.6`、TinyPPI `2.13.0`（0001+0002）、`plugin.video.filteredmovies 1.6.8 + 0001–0010`、Kodi 内置补丁 **30 个**、Amlogic 内核设备补丁 **13 个**、media_modules 补丁 **2 个**、系统包 **zram**（默认启用 1GiB lz4）；内核仍为 **Amlogic 4.9.269**，非 4.9.337 整包升级
- 配套 App：DuneRemote `v1.5.0 (versionCode 29)` 未改，APK 不打包进镜像、由 `duneremote-app` 分支独立分发

## 一、beta104–beta105 累计改动（相对 beta103）

| 版本/轮次 | 源码提交 | 改动摘要 | 必读文档 |
|---|---|---|---|
| beta104 / R257 | `e762d13c12` | 内核/媒体启动 error 噪声源头治理：新增 `linux-14-r257-kernel-log-noise.patch`（14 文件，+61/-35）与 `004-r257-media-clock-log-noise.patch`（2 文件）；DTS `dwc3@fde00000` 加 `dr_mode = "host"`（DTB 87390 B，SHA256 `749912c18816469b587ca6d4c6e9c932cdd764d3bc4c8e0c1d2084fca94e4624`）；`dune-features 1.0.13` / `dune-selftest v6.5` 收窄 KNOWN_NOISE 并新增 `R257_FIXED_NOISE` 零命中校验 | `docs/wb-followup-R257.md`、`docs/fix/R257_kernel_log_noise.md`、`docs/fix/R257_checks_push_log.md` |
| beta105 / R258 | `9f527efedd` | 原厂 4Pro 固件内核与 DTS 对齐：新增 `linux-15-r258-vrtc-probe-fix.patch`（`aml_vrtc` probe/remove 错误处理与回滚、空指针防护）、`linux-16-r258-tca6507-ctl-gpio.patch`（按 DTB `ctl_gpio` 拉高灯条使能脚）、`linux-17-r258-adc-keypad-remove-fix.patch`（remove 删除 unregister 后重复 `input_free_device()`）；DTS 补 `rtc`、`adc_keypad`、`dwc3` high-speed/`dis_u2_susphy_quirk`、`tca6507@45 ctl_gpio`；重编 DTB 87972 B，SHA256 `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`；`dune-features 1.0.14` / `dune-selftest v6.6` 新增 20r 只读核验 | `docs/wb-followup-R258.md`、`docs/fix/R258_kernel_firmware_sync.md`、`docs/fix/R258_checks_push_log.md` |
| R259 | `6d416b9f6c` | Dune 官方 r24（5.4.125）内核/DTB/配置/模块完整逆向对照：Dune 硬件支路为 FD650 前面板 + `ledlight` + `pwmleds`，与腾讯极光 4 Pro 的 TCA6507 灯条 + GPIO LED 属不同 SKU；结论为**无需改动当前腾讯极光 4 Pro 固件**，纠正 R219 时期「Dune DTB 无法提取」旧判断 | `docs/fix/R259_dune_kernel_reverse.md`、`docs/fix/R259_dune_r24_kernel_config.txt`、`docs/fix/R259_dune_r24_dtb.dts`、`docs/fix/R259_dune_r24_modules.tsv` |

## 二、重要口径（延续 beta103）

- 内核仍为 **Amlogic 厂商 Linux 4.9.269**，R254 的 304 个 4.9 LTS 回填 + R257/R258 设备补丁均在此基础上，不是 4.9.337 整包升级；真机 `uname -r` 预期仍为 `4.9.269`。
- `CONFIG_DEBUG_ATOMIC_SLEEP=y` 保留，导出 `__might_sleep` 供预编译 WiFi `dhdpci.ko` 使用；R257/R258 未改内核配置与 WiFi 模块，无新增未知符号。
- R259 逆向资料仅作对照归档，不改变本轮 4Pro SKU 的 DTS/DTB 与驱动选择。

## 三、WB 增量编译执行记录

1. 拉取并快进合并 `6d416b9f6c`，工作树干净；复用 beta103 构建树 `build.DuneHD-Amlogic-ng.arm-21`，不做干净解包全量重建。
2. 新增设备内核补丁 4 个（`linux-14`～`linux-17`）、media_modules 补丁 1 个（`004-r257`）、`dune-features package.mk` 变更均被 CoreELEC `calculate_stamp` 深哈希自动识别，触发 `linux`、`media_modules-aml`、`dune-features` 重编；Kodi 30 补丁、皮肤 rc175、zram 等其余 320+ 包 stamp 复用。
3. 命令（`runuser -u builder`，`CCACHE_DISABLE=1`）：
   - `PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release` → exit 0，约 9m19s（构建计时 8m55s），日志 `/workspace/cache/beta105-build-20261226/release.log`
   - `PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image mkimage` → exit 0，约 1m16s，日志 `/workspace/cache/beta105-build-20261226/mkimage.log`
4. 补丁应用核对：`release.log` 中 `linux-14-r257-kernel-log-noise.patch`（14 文件）、`linux-15-r258-vrtc-probe-fix.patch`、`linux-16-r258-tca6507-ctl-gpio.patch`、`linux-17-r258-adc-keypad-remove-fix.patch` 与 `004-r257-media-clock-log-noise.patch` 全部零 fuzz 应用，零 `.rej/.orig`；无未知符号告警（仅既有 `modules.builtin.modinfo` 提示）。
5. 内核源码痕迹核对：`aml_vrtc.c` 含 `if (!vinput_dev)`、`IS_ERR(vrtc)`、`rtc_device_unregister(vrtc)`；`leds-tca6507.c` 含 `tca6507_probe_ctl_gpio`、`GPIOF_OUT_INIT_HIGH`；`adc_keypad.c` remove 中仅保留 `input_unregister_device(kp->input);`，无紧随的重复 `input_free_device()`。
6. 镜像内核对：`/etc/os-release` `VERSION="1.0.1R1beta105"`；`/etc/release-notes` 首行 `DuneHD / Tencent Aurora 4Pro 固件 1.0.1R1beta105（皮肤 2.0.0~rc175，dune-control 1.0.17，dune-features 1.0.14，dune-selftest v6.6）`（508 行）；`dune-selftest.sh` `SELFTEST_VER="6.6"` SHA256 `0af075c186608f166669755d44de08ae422a2d7020fa95113a061f5bbd2c7278`；`dtb.img` 与 `sc2_s905x4_tencent_aurora4pro.dtb` 字节一致且 SHA256 `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`（87972 B）；`kodi.bin` SHA256 `458db626260075b4e0e053e2caa8a6d75556e1fb97b6ffad3a19adab17c6796c`（与 beta103 一致）；`zram-swap`、`/etc/zram.conf`、`vm.conf`/`network.conf`、`40-r256-io-tuning.rules`、`dhdpci.conf` 均在镜像内；内核配置含 `CONFIG_DEBUG_ATOMIC_SLEEP=y`、`BPF_UNPRIV_DEFAULT_OFF=y`、`SLAB_FREELIST_RANDOM=y`、`STRICT_DEVMEM=y`、`DEFAULT_BBR=y`、`DEFAULT_TCP_CONG="bbr"`。

## 四、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 期望 | WB 实测 | 日志 |
|---|---|---|---|
| `bash tools/emby-r146/compile_check_all.sh` | 30 补丁零 fuzz / 46/46 | exit 0，30 补丁零 fuzz、46/46 通过 | `compile_check.log` |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | RESULT PASS | `RESULT PASS=68 FAIL=0` | `harness.log` |
| `bash scripts/smoke-test-dune` | exit 0，FAIL=0 | `PASS=482 FAIL=0 SKIP=29`（含 R257/R258 新增断言块全过；29 项为 bluray 皮肤合理跳过与未传 `DUNE_FM_TARBALL`） | `smoke.log` |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=0 | `FAIL=0 SKIP=0` | `lint.log` |
| `bash scripts/verify-kdk --strict` | 0/0/0 | `errors=0 warnings=0 muted=0` | `verify-kdk.log` |
| `python3 scripts/verify-skin-clean.py --root packages/mediacenter/kodi-theme-bluray` | PASS | PASS（include 58 / media 158） | `verify-skin-clean.log` |
| `python3 scripts/skin_button_contract.py` | PASS (78 checks) | PASS (78 checks) | `skin-button.log` |
| 皮肤包内 `python3 verify/skin_audit.py` | 全部通过 | 全部通过（focus 203 失败 0） | `skin-audit.log` |
| `bash scripts/ci-local.sh` | FAIL=0 | `FAIL=0 SKIP=0` | `ci-local.log` |
| `bash scripts/audit-extra-scope.sh` | FAIL=0 | `FAIL=0 SKIP=0` | `audit-extra.log` |
| `python3 -B scripts/check-r219-dtb.py --selftest` | OK | `R219 DTB 门禁自检 OK（dtc 1.4.5 / 1.7.0）` | `check-r219-dtb.log` |
| 内核全量 `Image modules` / depmod | exit 0、无未知符号 | 901 模块，`Image.lzo` 19,884,032 B SHA256 `ee5fc9a8c3fa1caffcb03612ac8108054ef65171b7d6fec2fc6ffa45a42dbe2d`，无未知符号 | `release.log` |

## 五、发布产物与站点上线回填（2026-12-26）

| 项目 | WB 回填 |
|---|---|
| 构建主机/操作人/日期 | WB 构建机 / builder / 2026-12-26 |
| 拉取提交/工作树状态 | `6d416b9f6c`（含 R257/R258/R259 及 beta104/beta105 发布说明），快进合并、工作树干净 |
| release / mkimage 日志、耗时、exit code | `/workspace/cache/beta105-build-20261226/release.log`（exit 0，9m19s）；`mkimage.log`（exit 0，1m16s） |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta105.tar` 大小/SHA256 | 273,479,680 字节 / `bf8e8e9e8fa6489cee3b9c5dabf608a0c2ef4294af485be94fe46a71a25ce816` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta105-Generic.img.gz` 大小/SHA256 | 249,744,519 字节 / `51c7db8d531713913a6847a1be4b929eaeb1616a6f0643c0763209fdc60a0e49` |
| tar 内 DTB 校验 | `3rdparty/bootloader/dtb.img` 与 `sc2_s905x4_tencent_aurora4pro.dtb` 均为 87972 B，SHA256 `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8` |
| 站点发布与线上校验 | `/workspace/firmware-site` 更新为 beta105 双包与 SHA256、独立分发 `dune-selftest.txt` v6.6（SHA256 `0af075c186608f166669755d44de08ae422a2d7020fa95113a061f5bbd2c7278`）、`index.html`、`DuneHD-真机回归矩阵.md`（新增第 33 条，共 33 条）、`/workspace/DuneHD-ProVision4K-更新日志.md`；beta103 旧包从站点移除；线上 HTTP/HTTPS 实测全部 200、字节数一致 |
| 真机验收（第六节 #1–#14 与回归矩阵第 33 条） | 未执行（WB 无真机，须用户刷机后逐项回填；异常连同 `dune-logs-v6.6-*.tar.gz`、`dmesg`、`journalctl -b`、`kodi.log` 回传） |
| WB 最终结论 | **可发布 beta105**（增量构建、全量门禁与产物核对全绿）；真机验收待用户执行；顾全之（Gu）· 研究主编 / WB 构建编排 |

## 六、真机验收清单（刷入 beta105 后逐项回填）

### 6.1 启动、升级与基础健康

| # | 操作 | 通过标准 | 结果/证据 |
|---|---|---|---|
| 1 | beta103 覆盖升级（保留 `/storage`）或全新刷机 beta105 | 正常到桌面，版本 beta105、`dune-features 1.0.14`、自检 v6.6，无 bootloop/黑屏/无限重启；`systemctl --failed` 为空 |  |
| 2 | `dmesg \| grep -iE 'error\|failed\|call trace\|oops\|panic\|BUG:'` | R257 已修复噪声零命中；无新增 oops/panic/RCU stall/soft lockup；仍允许 `dhdpci` 首载失败自愈、预编译 WiFi CFG 提示、systemd 4.15 基线警告 |  |
| 3 | 基础功能回归 | HDMI/DV/音频直通、Emby 登录/播放、FastVFS、遥控器/Keymap、SSH/8080 正常；beta103 的 WiFi 长播、截屏、片尾、续播、zram 无退化 |  |

### 6.2 R257（启动噪声源头治理）

| # | 操作 | 通过标准 | 结果/证据 |
|---|---|---|---|
| 4 | 运行 `sh /usr/lib/coreelec/dune-selftest.sh`（v6.5+） | `FAIL=0`，新增「R257 内核噪声源头治理」PASS，R257_FIXED_NOISE 零命中 |  |
| 5 | USB 键鼠/遥控接收器插拔；`lsusb` | 正常枚举，无零端口 usb2 报错刷屏，无 `dr_mode forced to host` / `Unsupported the hub` |  |
| 6 | HDMI/TV 扬声器与 AV 功放播 PCM 2.0、DD+/Atmos、DTS/TrueHD 各 2–3 分钟 | T9015/TDM-B/TDM-C 声音、声道、无声画不同步；无 `ASoC: Failed to add route` / `mux Lineout ... has no paths` / `failed add snd tdm controls` |  |

### 6.3 R258（原厂 4Pro 内核与 DTS 对齐）

| # | 操作 | 通过标准 | 结果/证据 |
|---|---|---|---|
| 7 | `ls /proc/device-tree/rtc; cat /sys/class/rtc/rtc0/name`；`dmesg \| grep -iE 'hctosys\|rtc0\|aml_vrtc'` | 存在 `rtc` 节点，`rtc0/name` 为 `aml_vrtc`；无 `hctosys: unable to open rtc device`、无 `failed to register rtc device` |  |
| 8 | 设置一次闹钟/关机再上电 | 时间可由 VRTC 恢复（无网也可观察），重启后时间不回 2020 |  |
| 9 | `cat /proc/bus/input/devices`，按机身 vol-/vol+/power | 出现 `Name="adc_keypad"`，按键触发 keycode 114/115/116；个别键不识别按 `dmesg`/sysfs 读数校准 |  |
| 10 | `ls /sys/class/leds/`，调 `strip-blue/brightness`、trigger；`dmesg \| grep -i tca6507` | `strip-blue`（及 red/green）存在，亮度/触发生效、灯条有输出；无 tca6507 probe 失败 |  |
| 11 | 插 U 盘/键鼠，`dmesg \| grep -i dwc3` | 正常枚举 USB 设备，无 `dr_mode forced to host` 或新 probe 错误 |  |
| 12 | 运行 `sh /usr/lib/coreelec/dune-selftest.sh`（v6.6） | 20r 四项 PASS；20n/20q、R257 KNOWN_NOISE 零命中/无回归，`FAIL=0` |  |
| 13 | 系统与播放回归 | 启动、海报墙、Emby/剧库播放、截屏、WiFi 5G 高码率播放与 SSH 保持连接，与 beta103 基线一致，无新增 kernel error/warning |  |
| 14 | 关机/重启后复验 #2、#7、#12 | 复验一致，无累计噪声回归 |  |

## 七、回滚与边界

- 代码回滚：beta105 之前已发布可用版本为 beta103（`docs/fix/BETA103_WB_BUILD_RECEIPT.md` 对应提交与产物）；源码侧按各轮文档回滚 R257/R258。
- 单轮回滚：删除 `linux-14`～`linux-17` 与 `004-r257` 补丁；DTS 删除 R257/R258 全部属性并恢复 beta103 DTB（SHA256 `a269f5ad57d5d381148b657a95b866f10f6ba39f46adf4db9239000468350553`，87362 B）；`options` 回 `1.0.1R1beta103`、`dune-features` 1.0.12、`dune-selftest` v6.4；重新构建即可。
- 已知限制（延续 R258）：原厂 Android 私有 `/sys/class/tca6507_led/*` 未移植，CoreELEC 用标准 `/sys/class/leds/strip-*`；`adc_keypad` 是否触发取决于 SARADC 通道 0 电压是否落在 `key_val ± tolerance`（630/910/20 ± 40）；`snps,quirk-frame-length-adjustment` 空属性未照搬（4.9 驱动按 u32 读）。
- 明确不在本轮范围：Linux 4.9.337 整包内核合并、arm64 Spectre-BHB 系列、厂商显示/HDMI/DV/启动链路的专项卡屏/不开机修复、Dune r24（FD650 前面板/ledlight/pwmleds）不同 SKU 的适配。
