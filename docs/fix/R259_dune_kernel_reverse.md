# R259：Dune HD Pro Vision 4K（r24 / 2026-07-24）内核逆向核查

- 对象：Dune 官方固件 `dune_firmware_tv184a_260724_0207_r24.dff`（582 MB，SHA256 `fd725449a4d7ce1f29022fde0b6d240418118be46ced650bd351a10cbffbdb7e`）
- 对照：腾讯极光 4 Pro 官方 `202107141618488034_update.zip`（5.4.86）、本仓库 CoreELEC 21 / Amlogic 4.9.269（beta105，R258 之后）
- 方法：DFF 内 ZIP → `payload.bin` → `payload_dumper` 提取 `boot`/`vendor_boot`/`dtbo`/`bootloader`/`vbmeta`；解压 boot 内核、提取 `IKCFG_ST..IKCFG_ED` 内嵌配置；解包 vendor_boot ramdisk；用 `dtc` 反编译 vendor_boot 中的 DTB；只读分析，不刷机、不改动任何原厂文件。
- 结论：**Dune 内核/DTB/配置/模块均已完整逆向；未发现需要改动当前腾讯极光 4 Pro 固件（Tencent DTB + TCA6507）的代码缺口。** Dune 实际硬件支路是 FD650 前面板 + `ledlight` + `pwmleds`，与腾讯 4 Pro 的 TCA6507 灯条 + GPIO LED 是不同 SKU；Dune DTB 从 `vendor_boot.img` 明文提取成功，纠正了 R219 时期"杜恩 DTB 无法提取"的旧判断。

关联提取文件：
- `docs/fix/R259_dune_r24_kernel_config.txt`（Dune 5.4.125 内嵌配置，43,151 B）
- `docs/fix/R259_dune_r24_dtb.dts`（Dune DTB 反编译 4,111 行，85,837 B）
- `docs/fix/R259_dune_r24_modules.tsv`（134 个模块位置 / vermagic / 腾讯同名模块对照）

---

## 1. 固件与 boot 镜像结构

| 项目 | 提取结果 |
|---|---|
| DFF 外层 | 4,096 B 头 + ZIP（`META-INF/...`、`care_map.pb`、`payload.bin` 610,262,592 B、`payload_properties.txt`、`otacert`） |
| payload manifest | minor_version 0、block_size 4096；13 个分区：system / vendor / odm / product / odm_ext / oem / vbmeta_system / system_ext / vendor_boot / boot / vbmeta / dtbo / bootloader（**无 dtb 分区**） |
| boot.img | 67,108,864 B，Android boot v3 头，kernel_size 10,090,441、ramdisk_size 9,849,630、cmdline 空；SHA256 `ee86e7a90fee466a99d4759fd6352fd6619c5a4830db0304a517cdfbc11b7a59` |
| 内核载荷 | `kernel.gz` 10,090,441 B（gzip，SHA256 `755075710d9022d942251136e1d70107102434450c7c8874310bbebc2ba890df`）→ 解压 24,125,448 B ARM64 Image（4K 页，SHA256 `32d2de74103313c2cefe32eefa1450f25c169f43dd7775713f499aa3f9d4669d`） |
| boot ramdisk | 9,849,630 B gzip → 17,726,464 B newc cpio，414 个文件；含 `init`→`/system/bin/init`、`recovery.fstab`、`init.recovery.amlogic.rc`、`sbin/busybox` 等 Amlogic recovery/启动资源 |
| 内核版本 | `Linux version 5.4.125 (build@build3) (Android (6443078 based on r383902) clang version 11.0.1, LLD 11.0.1) #1 SMP PREEMPT Fri Jul 24 17:21:44 UTC 2026` |
| 内嵌配置 | `IKCFG_ST` 偏移 16,261,424，`IKCFG_ED` 偏移 16,272,702；解压 43,151 B / 2,114 行（**仅活动符号，无 `# CONFIG_... is not set` 行**；1503 个 `=y`、138 个 `=m`） |
| vendor_boot.img | 25,165,824 B，`VNDRBOOT` v3，page 2048、vendor_ramdisk_size 4,681,905；SHA256 `e948512cca07020dee787341f16df39837c74696a2e529981e8d685886411fce` |
| vendor_boot cmdline | `androidboot.dynamic_partitions=true androidboot.dtbo_idx=0 androidboot.boot_devices=soc/fe08c000.mmc use_uvm=1 audit=off buildvariant=userdebug` |
| vendor ramdisk | 4,681,905 B gzip（偏移 0x1000）→ 19,143,424 B cpio；**62 个 `.ko`** + 4 个 `modules.*` 元数据 + `first_stage_ramdisk/fstab.amlogic`（共 67 文件） |
| dtbo.img | 2,097,152 B，dt_table 1 项、374 B FDT fragment：仅 `dummy-battery` / `dummy-charger` 两个 overlay（均无实际硬件配置） |
| Dune DTB | 位于 **`vendor_boot.img` 偏移 0x478800**，FDT 71,598 B，SHA256 `9c381eeca19e1bd0c72080e750b927bfbcf84ae467718d7fd39443136702a2cb`；`dtc` 反编译 4,111 行 |
| bootloader.img | 3,248,128 B，`@ML` / `AMLBOOT` 封装（`SC2-202607241811BBST`，15 处 `DBLK_PAYLOAD_END`）；**不含明文 `d00dfeed` DTB**，Dune DTB 实际在 vendor_boot 中，旧 R219 备注需按此纠正 |


---

## 2. Dune 5.4.125 内核配置要点

Dune 的 IKCONFIG 是活动符号表（不是完整 `.config` 文本），因此"未出现"只能说明该构建未启用/未纳入该符号，不能都当作显式 `=n`。活动项中的关键事实：

- 架构/调度：ARM64 4K 页、VA_BITS=39、SMP 8 CPU、PREEMPT、HZ=250、NO_HZ_IDLE、HIGH_RES_TIMERS；默认 governor `performance`，`init.amlogic.board.rc` 在 `sys.boot_completed=1` 后把 cpu0 写为 `schedutil`；默认 TCP `cubic`。
- 编译器/加固：Clang 11.0.1 + LLD + `CONFIG_LTO=y`、`LTO_CLANG`、`CFI_CLANG`、`SHADOW_CALL_STACK`、`ARM64_PTR_AUTH`、`PANIC_ON_OOPS=y`（timeout 5）、`INIT_ON_ALLOC_DEFAULT_ON=y`、`FORTIFY_SOURCE`、`HARDENED_USERCOPY`、`STATIC_USERMODEHELPER=y`（path 空）、`DEBUG_LIST`、`DEBUG_ATOMIC_SLEEP`、`FTRACE/ FUNCTION_TRACER/ FTRACE_SYSCALLS`；`CONFIG_IKCONFIG=y`、`IKCONFIG_PROC=y`、`KALLSYMS_ALL=y`、`MODVERSIONS=y`、`DEBUG_INFO=y`。
- 存储/内存：`ZRAM=y`、`ZSMALLOC=y`、`F2FS_FS=y`（含 POSIX ACL/security/xattr）、`EXFAT_FS=m`、`BTRFS_FS=y`、`CIFS=y`（含 POSIX/XATTR/DFS/WEAK_PW_HASH）、`ISO9660/UDF/ZISOFS`；`IOSCHED_BFQ=y`；vendor_boot fstab 给 zram0 `zramsize=402653184`（384 MiB）。
- 安全/Android：`DM_VERITY`、`FS_VERITY`、`BLK_INLINE_ENCRYPTION`、`ANDROID_BINDERFS`、`AMLOGIC_TEE`、`AMLOGIC_SMARTCARD`、`AMLOGIC_EFUSE_BURN`、`AMLOGIC_SOC_INFO`；`BPF_JIT=y`、`BPF_JIT_ALWAYS_ON=y`、`BPF_JIT_ALWAYS_ON_AMLOGIC=y`（无 `BPF_UNPRIV_DEFAULT_OFF` 活动项）。
- Amlogic 外设/媒体：
  - `CONFIG_AM_FD650=y`、`CONFIG_AM_FD628=y`、`CONFIG_AMLOGIC_LEDLIGHT=y`、`CONFIG_AMLOGIC_LED=y` —— Dune 前面板 FD650/FD628 与电源灯 `ledlight` 驱动**内建**；
  - `CONFIG_RTC_DRV_MESON_VRTC=m`（5.4 主线风格 VRTC，对应 DT `amlogic,meson-vrtc`）；`CONFIG_MESON_SARADC=m`；
  - `CONFIG_USB_DWC3=y` + `USB_DWC3_DUAL_ROLE=y`（但板级 DTB 只启用 host/high-speed）；
  - `CONFIG_STMMAC_ETH=m`、`DWMAC_MESON=m`、`DWMAC_DWC_QOS_ETH=m`；
  - `CONFIG_AMLOGIC_MEDIA_MODULE=y`、`AMLOGIC_MEDIA_V4L_DEC=y`、`CONFIG_DOLBY_FW=m`、`CONFIG_AMLOGIC_IRBLASTER=m`、`CONFIG_AMLOGIC_DVB_DSM=m`；
  - `CONFIG_DEFAULT_TCP_CONG="cubic"`、`CPU_FREQ_DEFAULT_GOV_PERFORMANCE=y`、`CPU_FREQ_GOV_SCHEDUTIL=y`、`THERMAL_DEFAULT_GOV_POWER_ALLOCATOR=y`。
- 未进入内核 `.config` 但作为 5.4.125 外部模块随 vendor_boot/vendor 分发的驱动：`adc_keypad.ko`、`gpio_keypad.ko`、`rtc-meson-vrtc.ko`、`meson_saradc.ko`、`meson_ir.ko`、`leds_state.ko`、`leds-tlc59116.ko`、`exfat.ko`、`dolby_fw.ko`、`aml_media.ko`、`mali.ko` 等（因此不能用"配置里没有"判断它们不存在）。

---

## 3. Dune DTB（`sc2_ah212_4g`）关键节点

反编译见 `docs/fix/R259_dune_r24_dtb.dts`；与腾讯 `4pro_dt.dts` 及当前 `sc2_s905x4_tencent_aurora_4pro.dts` 对照后的关键事实：

| 节点 | Dune r24 DTB | 腾讯 4 Pro 参考 / 当前固件 |
|---|---|---|
| root | `amlogic-dt-id = "sc2_ah212_4g"`，model `Amlogic`，compatible `amlogic, sc2`；CPU `arm,cortex-a55`（4 核） | 腾讯 4.9 参考 CPU 为 `arm,cortex-a53`；当前 DTS 未改 CPU compatible |
| `rtc` | `rtc@0xfe010288`，`compatible = "amlogic,meson-vrtc"`，`reg=<0x0 0xfe010288 0x0 0x4>`，`status="okay"`，`mboxes=<0xd 0x3>` | 当前 4.9 DTS 为 `rtc { compatible="amlogic, aml_vrtc"; alarm_reg_addr=<0xfe010288>; timer_e_addr=<0xfe0100ec>; }`（R258 恢复，地址与 Dune 一致） |
| `saradc` | `saradc@fe026000`，`amlogic,meson-g12a-saradc`，`status="okay"`，phandle 0x88 | 当前 4.9 `saradc` 同 compatible、同地址 |
| `dwc3@fde00000` | `dr_mode="host"`、`maximum-speed="high-speed"`、`snps,dis_u2_susphy_quirk`、**空属性** `snps,quirk-frame-length-adjustment;` | R258 已加 `host` + `high-speed` + `dis_u2_susphy_quirk`；4.9 驱动按 u32 读 frame-length 属性，空属性无效，未照搬（与 Dune 一致） |
| `adc_keypad` | `status="disabled"`；仍保留 vol-/vol+/power、key_code 114/115/116、key_val 630/910/20、tolerance 40 | 腾讯 `4pro_dt.dts` 同一节点为 `status="okay"`（当前 R258 已启用，面向腾讯 4 Pro SKU） |
| `gpio_keypad` | `status="okay"`，key_name `menu`，key_code 139，`key-gpios=GPIOD_0`，`detect_mode=<1>` | 当前 DTS 为 Tencent 配置 `bluetooth` 键（`key_code=600`，`detect_mode=0`） |
| `ledlight` | `status="okay"`；`power_gpio_0=<phandle 0xa5>`；子节点 `power_led`：`led_gpio=GPIOD_11`（pin 40），`led_active=1`，`led_type="B"` | 当前 DTS **无** `ledlight` 节点，4.9 源码也**无** `amlogic, ledlight` 驱动 |
| `fd650_dev` | `status="okay"`；`brightness_level=1`，`is_rotation_display=1`；`fd650_gpio_clk=GPIOD_10`（pin 39），`fd650_gpio_dat=GPIOD_4`（pin 33） | 当前 DTS 无 `fd650_dev` 节点；4.9 源码无 FD650 驱动 |
| `tlc59116@60` | I2C3 `i2c@6c000` 下，`compatible="amlogic,tlc59116_led"`，**`status="disabled"`**；4 组 RGB map 仅为板级模板 | 当前 DTS 无该节点；4.9 源码有 `drivers/amlogic/led/leds-tlc59116.c` 但 `CONFIG_AMLOGIC_LEDS_TLC59116` 未启用 |
| `pwmleds` | `status="okay"`；`sys_led_pwm`，`brightness=0xff`，`pwms=<phandle 0x4e 1 0x9c40 0>` | 当前 DTS 无 `pwmleds` 节点（当前 4.9 的 `gpioleds` 为腾讯 `net_red`/`net_blue`） |
| 灯条 / LED | **无** `tca6507`，**无** `gpioleds`；Dune 用 fd650 + ledlight + pwmleds | 当前 DTS 有 `tca6507@45`（R258 加 `ctl_gpio=GPIOD_11`，pin 40）+ `gpioleds` net_red/net_blue；真机日志确认加载 `leds_tca6507` |
| `state_led` | Dune DTB 无该节点 | 当前 DTS 有 `state_led` 但 `status="disabled"`；4.9 源码有 `leds_state.c` 但未启用 |
| 网络/USB/蓝牙/Wi-Fi | `ethernet@fdc00000` 用 `amlogic,meson-axg-dwmac`，internal_phy=2，rgmii tx-delay 2；`dwc3` host；`aml_wifi` power_gpio=GPIOD_8（0x38）、irq=GPIOD_9（0x39）；`aml_bt` reset/bt_en=GPIOD_11（0x43）、wake=0x44/0x45 | 当前 4.9 用 legacy `amlogic,g12a-eth-dwmac`（实测 eth 正常）；Wi-Fi/蓝牙节点以当前 DTS 为准 |
| 其它 | `ir@8000`（meson-ir，`protocol=1`）与 `meson-irblaster@fe08410c` 均 okay；`aucpu` 为 okay；`tlc59116@60` 虽有驱动模块但 DTB 禁用 | 当前 DTS 的 IR 使用 mainline meson-ir，R219 将 aucpu 置 disabled；不随 Dune 改动 |

### 3.1 SKU 区分（重要）

Dune DTB 与腾讯 DTB 是**同一 SC2 参考板的不同整机 SKU**：

- **Dune Pro Vision 4K**：FD650 前面板（GPIOD_10 clk / GPIOD_4 dat）+ `ledlight` 电源灯（GPIOD_11）+ `pwmleds` 系统灯；`gpio_keypad` 单个 `menu` 键；`adc_keypad` 在 DTB 中明确 disabled；无 TCA6507、无 gpioleds；`tlc59116@60` 在 DTB 中 disabled。
- **腾讯极光 4 Pro**：TCA6507 三路灯条（I2C 0x45，ctl_gpio GPIOD_11）+ `gpioleds` net_red/net_blue；`gpio_keypad` 为蓝牙键；`adc_keypad` 在腾讯 5.4 参考 DTS 中 okay；无 fd650/ledlight/pwmleds。
- 当前固件与真机日志（`dune-logs-v6.4-20261225_212949.tar.gz`）显示：`dt-id = sc2_s905x4_tencent_aurora_4pro`、`leds_tca6507` 已加载、无 fd650/ledlight 驱动日志。**因此不能把 Dune 的 ledlight/fd650/pwmleds 节点直接合并进当前 Tencent DTS**：GPIOD_11（pin 40）在当前固件已被 TCA6507 `ctl_gpio` 使用，Dune `ledlight` 则把同一 pin 当电源灯；混用会资源冲突/行为不可控。若要同时支持 Dune SKU，应做独立 DTB 变体并配套驱动，而不是改现有 Tencent DTB。

### 3.2 对 R258 的交叉验证

- VRTC：Dune 5.4 DTB 的 `rtc@0xfe010288` 地址与 R258 恢复的 4.9 `rtc` 节点（`alarm_reg_addr=0xfe010288`、`timer_e_addr=0xfe0100ec`）一致，佐证 VRTC 节点是 SC2 原厂通用配置；
- DWC3：Dune DTB 确有 `dr_mode="host"`、`maximum-speed="high-speed"`、`snps,dis_u2_susphy_quirk`，与 R258 一致；空的 `snps,quirk-frame-length-adjustment` 同样证明 R258 对 4.9 驱动读取方式的判断；
- ADC keypad：Dune DTB 节点数值（114/115/116，630/910/20，40）与 R258 写入值完全一致；只是 Dune 把 status 置 disabled（腾讯参考为 okay）——R258 面向腾讯 4 Pro 启用是正确的，Dune SKU 下不应启用；
- TCA6507 `ctl_gpio`：Dune DTB 未使用 TCA6507；Tencent 参考的 GPIOD_11 引脚在 Dune 被 ledlight 用作 power_led，说明该 pin 复用取决于 SKU，R258 只适用于 Tencent DTB。

---

## 4. 模块与启动脚本对照

### 4.1 模块数量与差异

| 位置 | Dune r24 | 腾讯 4 Pro（5.4.86） | 差异 |
|---|---:|---:|---|
| vendor/lib/modules | 71 `.ko`（+ odm `dovi.ko` = 72） | 49 `.ko` | Dune 多 25 个 Wi-Fi/BT 厂商驱动（8189es/8723/8821/8852/88x2/9012p/bcmdhd/dhd/mlan/moal/ssv6x5x/uwe/vlsi/mt7663 等）；腾讯独有 `ci.ko`、`dvb_demux.ko`、`aml_hardware_dmx.ko`、`leds-tca6507.ko` |
| vendor_boot 第一阶段 | 62 `.ko` | 61 `.ko` | Dune 独有 `leds-tlc59116.ko`、`aml_dsm.ko`、`mac80211.ko`、`motorcomm.ko`；腾讯独有 `aml_dvb_extern.ko`、`aml_tee.ko`、`dvb_demux.ko`；共同含 `adc_keypad.ko`、`gpio_keypad.ko`、`meson_saradc.ko`、`meson_ir.ko`、`rtc-meson-vrtc.ko`、`leds_state.ko`、`dolby_fw.ko`、`exfat.ko`、`aml_media.ko` 等 |
| modules.load | 71 行 | 49 行 | Dune 把 `dhd.ko`/`dhdpci.ko` 等全部 Wi-Fi/BT 厂商模块纳入加载表；腾讯只保留实际 SKU 所需模块 |

逐模块位置/vermagic/腾讯是否有同名模块见 `docs/fix/R259_dune_r24_modules.tsv`。

### 4.2 vermagic 不一致

- Dune 内核 release：`5.4.125`；vendor_boot 62 个模块全部为精确 `5.4.125 SMP preempt mod_unload modversions aarch64`；
- Dune vendor/lib 71 个模块中 68 个精确匹配，3 个带 git describe 后缀：`9012p.ko`（`5.4.125-android11-2-ga66c0247d83e-dirty`）、`amlogic_fbc_lib.ko`（`5.4.125-android11-2-03999-g0925b8403df1`）、`hdr10_tmo_alg.ko`（`5.4.125-android11-2-03757-g69e3842c06b5-dirty`）；
- Dune `odm/lib/modules/dovi.ko` 为 `5.4.61-android11-2-01729-g196c0250be55`（其源码路径字符串显示 `/mnt/fileroot2/yuhui.zhang/android_r/out/android11-5.4/...`）；Dune `init.amlogic.board.rc` 在 `post-fs-data` 执行 `insmod /odm/lib/modules/dovi.ko` 与 `insmod /vendor/lib/sl_hdr.ko`，但 `sl_hdr.ko` 在该固件树中不存在。上述为 Dune r24 固件自身的模块版本/文件不一致现象，仅记录，不复制到本项目。
- 腾讯 5.4.86 也存在同类历史问题：49 个 vendor 模块中 47 个为 `5.4.86`，`amlogic_fbc_lib.ko` 带 `-android11-2-01751...`，`hdr10_tmo_alg.ko` 为 `5.4.61-android11-2-01738...`；两套 Android 固件都用外部模块/打包脚本处理，不能把 Android 5.4 `.ko` 直接搬到 CoreELEC 4.9。

### 4.3 启动脚本与用户态

- Dune `vendor/etc/init/hw/init.oranth.rc`：`persist.vendor.openvfd=1` 时启动 `FD628Service`、`FD650Service`；`persist.vendor.openvfd=0` 停止；`/sys/class/leds/fd628_dev/{led_on,led_off}`、`/sys/class/leds/sys_led/brightness`。
- Dune `system/system/etc/init/init.dunehd.rc`：通过 `dunehd.power_led` 写 `pwmleds/sys_led_pwm/brightness` 与 `/proc/ledlight/powerled/state`；`system/dunehd/firmware/scripts/led_set.sh` 也优先检测 `/proc/ledlight/powerled/state`。
- Dune `vendor/etc/init/lights.rc`：对 `/sys/class/leds/tlc59116_led/single_colors` chmod/chown（但本 DTB `tlc59116@60` 为 disabled，说明这是通用镜像脚本，不代表本 SKU 实际启用）。
- Dune `vendor_boot` fstab：zram 384MiB、`/dev/block/param`/`tee`/`factory`、vold 管理 loop/sdcard/usb；当前 CoreELEC 用自身 zram 1GiB 与挂载策略，无需跟随。

---

## 5. 与当前 CoreELEC 4.9.269 的差距评估与决策

| Dune 项 | 4.9.269 / 当前固件状态 | 决策 |
|---|---|---|
| VRTC `0xfe010288` | R258 已恢复 4.9 `rtc` 节点并修复 `aml_vrtc` probe | 保持；Dune DTB 佐证 |
| DWC3 high-speed + `dis_u2_susphy_quirk` | R258 已加；`dwc3` host-only | 保持；空 `quirk-frame-length-adjustment` 不加（4.9 按 u32 读） |
| `adc_keypad` | R258 按腾讯 4pro_dt.dts 启用；Dune DTB 同值但 disabled | 保持腾讯 SKU 启用；不做 Dune 合并 |
| FD650/FD628/ledlight | 4.9 源码无 FD650/FD628/ledlight 驱动；当前 DTS 无节点；当前真机无相关日志 | **不合并**：这是 Dune 前面板 SKU 专用，且 4.9 无源码；若未来支持 Dune 前面板，可选 OpenVFD 用户态（按 Dune DTB 的 GPIOD_10 clk/GPIOD_4 dat、rotation=1、brightness=1）或另行取得 GPL 驱动源码做 4.9 移植 |
| `tlc59116@60` / `leds-tlc59116.ko` | 4.9 有 `drivers/amlogic/led/leds-tlc59116.c`，但 `CONFIG_AMLOGIC_LEDS_TLC59116` 关闭；Dune DTB 本 SKU 也 disabled | 不启用；无 DTB 节点且 Dune 自己未启用 |
| `leds_state.ko` / `state_led` | 4.9 有 `leds_state.c`，当前 DTS `state_led` disabled；Dune DTB 无此节点 | 不启用 |
| `AMLOGIC_LEDLIGHT` | 4.9 只有 `led_sys.c`（`amlogic, sysled` / `/sys/class/leds/led-sys`），无 `amlogic, ledlight` | 不伪造同名驱动；Dune SKU 需要时另行移植 |
| CPU compatible | Dune 5.4 DTB 为 `arm,cortex-a55`；4.9 参考用 `arm,cortex-a53` | 不改（涉及 4.9 errata 匹配） |
| 以太网 | Dune 5.4 用 `amlogic,meson-axg-dwmac`；4.9 用 `amlogic,g12a-eth-dwmac`（实测正常） | 不改 |
| Clang LTO/CFI/SCS/PAC、`INIT_ON_ALLOC`、`STATIC_USERMODEHELPER`、`PANIC_ON_OOPS`、`FTRACE` 等 | 4.9 为 GCC 工具链；已有 R254 安全回填、BPF 加固、BBR+fq、zram 优化 | 不照搬 Android 调试/安全配置（会与 GCC/4.9、性能及日志策略冲突） |
| F2FS/exFAT/BTRFS | 4.9 源码有 `fs/f2fs`、`fs/exfat`、`fs/btrfs`（当前配置均未启用，CoreELEC 通过 fuse-exfat/现有方案处理 exFAT） | 不纳入本轮；无证据表明当前播放/挂载有缺口，且改动会扩大内核与挂载策略范围 |
| `BPF_JIT` / `SCHEDUTIL` / `BFQ` | 4.9 当前未启用对应选项；R254 已选 BBR+fq、performance governor、deadline 等策略 | 不因 Android 配置单方面改；如需可按实测基准单独立项 |
| 5.4.125 安全更新 | 4.9.269 + R254 已回填 304 个 4.9 LTS 安全提交 | 不把整包 5.4.125 当修复；不将 5.4 驱动二进制搬入 4.9 |

**R259 不新增内核补丁、不改 DTB/DTS、不升固件版本号**：Dune 逆向结果是分析资料和 SKU 对照依据；R258 的 beta105 仍是当前固件的功能基线。Dune 的 FD650/ledlight/front-panel 支持如需落地，属于独立的"多 SKU 支持"需求，应另开版本并准备独立 DTB + 驱动/用户态验证，不能在 Tencent DTS 上直接叠加。

---

## 6. 校验用哈希清单（本轮实际计算）

| 文件 | 大小 (B) | SHA256 |
|---|---:|---|
| `dune_firmware_tv184a_260724_0207_r24.dff` | 610,271,138 | `fd725449a4d7ce1f29022fde0b6d240418118be46ced650bd351a10cbffbdb7e` |
| DFF 内 `payload.bin` | 610,262,592 | `1956c588bdb88e3c7172fe1e4e2bcfbb0cbdfbfd8460b0d71bee2a50f003332f` |
| `boot.img` | 67,108,864 | `ee86e7a90fee466a99d4759fd6352fd6619c5a4830db0304a517cdfbc11b7a59` |
| `kernel.gz`（boot 内） | 10,090,441 | `755075710d9022d942251136e1d70107102434450c7c8874310bbebc2ba890df` |
| 解压 `Image` | 24,125,448 | `32d2de74103313c2cefe32eefa1450f25c169f43dd7775713f499aa3f9d4669d` |
| boot `ramdisk.img`（gzip） | 9,849,630 | `c4d1ca8babd5fdaf07a5bcf1b5d51c5a5d07089ff7ae6cc151088c26d470034a` |
| Dune `IKCONFIG` 解压配置 | 43,151 | `c99c5f479bf47d039f46d45f321a842465625d882082c9a4750c2be0bb3c54a8` |
| `vendor_boot.img` | 25,165,824 | `e948512cca07020dee787341f16df39837c74696a2e529981e8d685886411fce` |
| Dune DTB（vendor_boot 内） | 71,598 | `9c381eeca19e1bd0c72080e750b927bfbcf84ae467718d7fd39443136702a2cb` |
| `dtbo.img` | 2,097,152 | `399d63e75579d3aa8f336929ab7d019a2e48fd51b217e6ebe297e6aead893e19` |
| `bootloader.img` | 3,248,128 | `0687997c5b786c40b2fbc15787203ea94db56c110e32be1eaf88c188922a2943` |


### 6.1 复现命令摘要

```sh
curl -L -o dune_r24.dff https://files8.dune-hd.com/firmware/tv184a/dune_firmware_tv184a_260724_0207_r24.dff
sha256sum dune_r24.dff   # fd725449a4d7ce1f29022fde0b6d240418118be46ced650bd351a10cbffbdb7e
unzip -p dune_r24.dff payload.bin > payload.bin
payload_dumper payload.bin --out parts --partitions boot,dtbo,bootloader,vendor_boot,vbmeta,vbmeta_system
# boot.img: kernel.gz 在 +4096（kernel_size=10090441）；gzip 解压得到 Image
# IKCONFIG: 在 Image 内搜索 IKCFG_ST / IKCFG_ED，gzip 解压中间段
# vendor_boot: DTB 在 0x478800，读取 FDT 头总长 71598；dtc -I dtb -O dts 反编译
```

---

## 7. 结论

1. Dune r24 的 5.4.125 内核、内嵌配置、boot/vendor_boot ramdisk、DTB 与 134 个模块均已提取/核对，关键哈希留档。
2. Dune DTB 位于 `vendor_boot.img` 明文区（0x478800，71,598 B），此前"杜恩 DTB 无法提取"的旧备注应更新为"Dune DTB 不在 bootloader 而在 vendor_boot"。
3. Dune 与腾讯 4 Pro 是不同外设 SKU：Dune 使用 FD650 前面板 + `ledlight` + `pwmleds`，腾讯使用 TCA6507 灯条 + `gpioleds`；当前真机走腾讯 SKU，R258 的 VRTC/DWC3/ADC keypad/TCA6507 修复与真机匹配，不应切换为 Dune DTB。
4. 当前 4.9.269 固件无需为本轮 Dune 逆向新增代码；Dune 的 Clang LTO/CFI/SCS、Android FBE、FD650/ledlight 等属于 5.4/Android 或 Dune SKU 专用，已列明移植边界与未来独立立项建议。