# R257 WB 构建与真机验收交接单（beta104）

版本：`1.0.1R1beta104`（源码修复，未 WB 构建）
基线：`1.0.1R1beta103`（WB 已构建发布，提交 `a0bc1ae41e`）
分支：`coreelec-21-cpm`
编译方法：WB 干净解包全量构建（不要沿用旧 build 树缓存）。

## 1. 本轮改动清单

| 路径 | 说明 |
| --- | --- |
| `projects/Amlogic-ce/devices/Amlogic-ng/patches/linux/linux-14-r257-kernel-log-noise.patch` | 新增内核设备补丁（14 文件，+61/-35 行；应用顺序在 linux-13 之后） |
| `projects/Amlogic-ce/packages/linux-drivers/amlogic/media_modules-aml/patches/004-r257-media-clock-log-noise.patch` | 新增 media_modules 补丁（2 文件，+4/-7 行；在 003 之后应用） |
| `3rdparty/bootloader/dts-source/sc2_s905x4_tencent_aurora_4pro.dts` | `dwc3@fde00000` 新增 `dr_mode = "host";` |
| `3rdparty/bootloader/sc2_s905x4_tencent_aurora4pro.dtb`、`3rdparty/bootloader/dtb.img` | 重编 DTB 87390 B，SHA256 `749912c18816469b587ca6d4c6e9c932cdd764d3bc4c8e0c1d2084fca94e4624`，两者字节一致 |
| `packages/addons/script/dune-features/package.mk`、`packages/addons/script/dune-features/scripts/dune-selftest.sh` | dune-features 1.0.13 / dune-selftest v6.5：KNOWN_NOISE 移除 18 类已修复模式，新增 `R257_FIXED_NOISE` 零命中校验 |
| `projects/Amlogic-ce/devices/Amlogic-ng/options`、`release-notes-1.0.1R1beta104` | `DUNE_RELEASE_TAG=1.0.1R1beta104`、内置发布说明 |
| `scripts/smoke-test-dune`、`README.md`、`docs/fix/R257_*` | 门禁断言与文档 |

未改：Kodi 补丁仍 30 个；皮肤 `2.0.0~rc175`；内核配置 `linux.aarch64.conf` 未改；WiFi 预编译模块 `dhdpci.ko` 未改；DuneRemote 未改。

## 2. WB 构建检查

1. 干净解包后确认新补丁被 CoreELEC 自动应用：内核 10 个设备补丁（含 `linux-14-r257-kernel-log-noise.patch`）、media_modules 2 个补丁（003/004）；零 `.rej/.orig`。
2. 内核全量 `Image modules` 应 exit 0、无未知符号（重点留意 `drivers/usb/core/hub.c`、`sound/soc/amlogic/auge/tdm.c`、`sound/soc/codecs/amlogic/aml_codec_t9015.c`、`fs/proc/root.c`、`kernel/cgroup.c` 的新符号引用；本机已用交叉 gcc 11.4 编过 14 个对象与 `media_clock.ko`，全量链接由 WB 复核）。
3. 确认镜像 `dtb.img` 与单板 DTB SHA256 为 `749912c18816469b587ca6d4c6e9c932cdd764d3bc4c8e0c1d2084fca94e4624`，`/etc/release-notes` 首行为 beta104、`/etc/os-release` 含 `1.0.1R1beta104`、`dune-features` 1.0.13、`dune-selftest.sh` v6.5。
4. 跑 `compile_check_all.sh`（应仍 30 补丁零 fuzz / 46 项）、FastVFS harness、`smoke-test-dune`、`lint.sh -v`、`kdk`、`ci-local.sh`，按既有回执模板回填结果。

## 3. 真机验收（刷入 beta104 后执行）

1. 运行 `sh /usr/lib/coreelec/dune-selftest.sh`（v6.5）：要求 `FAIL=0`，且新增项“R257 内核噪声源头治理”PASS；如为 WARN 请回传报告与 dmesg。
2. `dmesg | grep -iE 'error|failed|call trace|oops|panic|BUG:'` 检查：
   - 不再出现：`cvbs_out: error: cvbsout_clktree_probe`、`ion-dev: failed get`、`warning: film grain not support`、`Reserved memory: failed to init DMA memory pool`、`ASoC: Failed to add route`、`ASoC: mux Lineout ... has no paths`、`Failed to add I2SIn CLK` / `failed add snd tdm controls`、`hub 2-0 ... config failed` / `Unsupported the hub`、`dwc3 ... dr_mode forced to host`、`hctosys: unable to open rtc`、`fail to init PTP`、`Unable to detect cache hierarchy`、`asoc debug:`、`get gate ... control failed`、`get mux clk err.`。
   - 不再出现：`proc: unrecognized mount option "hidepid=invisible"`、`cgroup2: unknown option "nsdelegate"`；可用 `mount | grep ' /proc '` 确认 proc 挂载带 `hidepid=invisible`（或等价 hidepid=2）且无失败重启。
   - 仍允许：`dhdpci` 首载失败已自愈记录（2 条已自愈）、`bus:host_access`/`WL_AP_OWE_BKPORT` 预编译 WiFi CFG 提示、systemd 4.15 基线警告/`bpf-firewall`；如出现其它未知 error 或 Call Trace/Oops/soft lockup 仍按真故障处理并回传完整日志包。
3. USB：插 USB 键鼠/遥控接收器验证枚举与操作；`lsusb` 应仍显示 USB2 root hub 与原有设备，不再有零端口 usb2 报错刷屏。
4. 音频：HDMI/TV 扬声器与 AV 功放分别播放 PCM 2.0、Dolby Digital Plus/Atmos、DTS/TrueHD 片段 2–3 分钟，确认 T9015/TDM-B/TDM-C 声音、声道、无声画不同步（对应 T9015 V2 DAPM 与 TDM 控制去重改动）。
5. WiFi/网络：Wi-Fi 5G 播放高码率影片 5–10 分钟、SSH 保持连接，检查无 `soft lockup`/RCU stall、无断开重连失败。
6. 其他回归：`wc -l /etc/release-notes` 与版本号、`/storage/.kodi/temp/kodi.log` 无新增异常；power/关机重启后上述 1–2 项复验一次。

## 4. 回滚

- 删除 `linux-14-r257-kernel-log-noise.patch` 与 `media_modules-aml/patches/004-r257-media-clock-log-noise.patch`；
- DTS 删除 `dwc3@fde00000` 的 `dr_mode = "host";` 并用旧 DTB（SHA256 `a269f5ad57d5d381148b657a95b866f10f6ba39f46adf4db9239000468350553`）覆盖 `sc2_s905x4_tencent_aurora4pro.dtb` 与 `dtb.img`；
- 还原 `dune-selftest.sh` 至 v6.4、`dune-features` 1.0.12、options beta103；重新全量构建即可。