# R258：腾讯极光 4 Pro / Dune HD Pro Vision 4K 原厂固件内核与设备树对齐

- 固件版本：`1.0.1R1beta105`（源码修复，未 WB 构建）
- 内核：Amlogic vendor 4.9.269（不把整包升级到 4.9.337）
- 关联：`R257_kernel_log_noise.md`、`R236_aurora4pro_duneremote_compat.md`
- 变更文件：`3rdparty/bootloader/dts-source/sc2_s905x4_tencent_aurora_4pro.dts`、`3rdparty/bootloader/sc2_s905x4_tencent_aurora4pro.dtb`、`3rdparty/bootloader/dtb.img`、`projects/Amlogic-ce/devices/Amlogic-ng/patches/linux/linux-15-r258-vrtc-probe-fix.patch`、`projects/Amlogic-ce/devices/Amlogic-ng/patches/linux/linux-16-r258-tca6507-ctl-gpio.patch`

## 1. 证据来源与比对结论

本轮使用已经解包的原厂固件树与 4.9 官方参考 DTS 做交叉比对，而不是凭经验补节点：

- 原厂 4 Pro（Android 11 / 内核 5.4.86）DTS：`dunehd-provision4k-firmware/firmware-analysis/4pro_dt.dts`；解包树 `/home/user/fw_research/{dune,tencent}`。
- 原厂内核模块：`tencent/vendor/lib/modules/leds-tca6507.ko`（XiaopaiTech 私有 `tca6507_led` class），init 脚本 `vendor/etc/init/init.xiapaitech.tca6507.rc` 对 `/sys/class/tca6507_led/{led_light,led_state,led_bright,led_frequency}` 执行 chmod；另有 `hdr10_tmo.rc`、`lights.rc`、`power.rc`、`irblaster1.rc`。
- 4.9 官方参考：`/tmp/linux-r257/arch/arm64/boot/dts/amlogic/mesonsc2.dtsi`、`sc2_s905x4_ah212.dts`；当前内核配置 `.config`：`CONFIG_AMLOGIC_VRTC=y`、`CONFIG_AMLOGIC_ADC_KEYPADS=y`、`CONFIG_AMLOGIC_INPUT_KEYBOARD=y`、`CONFIG_LEDS_TCA6507=m`、`CONFIG_AMLOGIC_MESON_REMOTE=m`、`CONFIG_IR_MESON=m`。
- 关键结论：当前社区 DTB 唯一缺失的顶层节点是 `rtc`（VRTC）。R257 只是把 `hctosys: unable to open rtc device (rtc0)` 从 `pr_info` 降为 `pr_debug` 消噪；本轮追到根因：`CONFIG_AMLOGIC_VRTC=y` 没有设备可绑定，`rtc0` 从未存在，关机时间/闹钟唤醒无法经 SCPI 保存。原厂 5.4 DTS 保留 `rtc@0xfe010288` / `amlogic,meson-vrtc`，与 4.9 `mesonsc2.dtsi` 的 `rtc { compatible = "amlogic, aml_vrtc"; alarm_reg_addr = <0xfe010288>; timer_e_addr = <0xfe0100ec>; init_date = "2020/01/01"; }` 一一对应。

## 2. DTS/DTB 修复

### 2.1 VRTC（`rtc` 节点）

在 `xtal-clk` 后新增：

```dts
rtc {
	compatible = "amlogic, aml_vrtc";
	alarm_reg_addr = <0xfe010288>;
	timer_e_addr = <0xfe0100ec>;
	init_date = "2020/01/01";
	status = "okay";
};
```

`drivers/amlogic/vrtc/aml_vrtc.c` 的 `parse_init_date` 解析 `init_date` 得到 epoch，经 `scpi_get_vrtc/scpi_set_vrtc` 保存/读取关机时间，并注册名为 `aml_vrtc` 的 rtc 设备；`timer_e_addr=0xfe0100ec`、`alarm_reg_addr=0xfe010288`（与 `aml_pm` 的 `debug_reg=0xfe010288` 并存，4.9 参考 DTS 本身如此）。节点生效后 `/sys/class/rtc/rtc0/name` 应为 `aml_vrtc`，`hctosys` 能找到 rtc0。

### 2.2 SARADC 按键（`adc_keypad`）

在 `gpio_keypad` 后新增（`io-channels` 引用当前 DTB 的 saradc phandle `0xd3`，通道 0）：

```dts
adc_keypad {
	compatible = "amlogic, adc_keypad";
	status = "okay";
	key_name = "vol-", "vol+", "power";
	key_num = <0x03>;
	io-channels = <0xd3 0x00>;
	io-channel-names = "key-chan-0";
	key_chan = <0x00 0x00 0x00>;
	key_code = <0x72 0x73 0x74>;
	key_val = <0x276 0x38e 0x14>;
	key_tolerance = <0x28 0x28 0x28>;
};
```

原厂 5.4 DTS 的数值：key_code 114/115/116（`KEY_VOLUMEDOWN`/`KEY_VOLUMEUP`/`KEY_POWER`），key_val 630/910/20，tolerance 40；4.9 已内建 `aml_adc_keypad` 驱动，缺节点导致实体键没有 input 设备，节点恢复后 `/proc/bus/input/devices` 应出现 `Name="adc_keypad"`。

### 2.3 DWC3 USB2 限速与 PHY quirk

原厂 5.4 DTB 的 `dwc3@fde00000` 含 `maximum-speed = "high-speed"` 与 `snps,dis_u2_susphy_quirk`；4.9 `drivers/usb/dwc3/core.c` 支持这两项。R257 已有 `dr_mode = "host"`，本轮在同一节点补齐：

```dts
maximum-speed = "high-speed";
snps,dis_u2_susphy_quirk;
```

原厂另有空布尔 `snps,quirk-frame-length-adjustment`，但 4.9 驱动通过 `device_property_read_u32` 读取，空属性没有可读数值、不会生效，因此**未添加**，避免引入无效属性。

### 2.4 TCA6507 灯条电源/使能门控（`ctl_gpio`）

原厂 5.4 DTB 的 `tca6507@45` 用 `ctl_gpio = <0x19 0x28 0x00>`；`0x28=40` 按 `include/dt-bindings/gpio/meson-sc2-gpio.h` 是 **GPIOD_11**（不是 GPIOX；`GPIOX_0=50`）。社区 DTS 之前改成 mainline `ti,tca6507` + 三个 child LED 后丢了 `ctl_gpio`，mainline 驱动未拉高该供电/使能脚，灯条可能无输出。本轮在 `tca6507@45` 增加：

```dts
ctl_gpio = <0x16 0x28 0x00>;
```

（`0x16` 是当前 DTB 的 gpio phandle，pin 0x28=40，与 R236 已确认的 DTB 一致。）

原厂 `leds-tca6507.ko` 是 XiaopaiTech 私有驱动，额外导出 `/sys/class/tca6507_led/{led_light,led_state,led_bright,led_frequency,...}` 与 `led_commond`。**决策：不复制 Android 私有 class 的猜测语义**，只在 mainline `leds-tca6507` 补 `ctl_gpio` 供电门控；CoreELEC 用户态继续使用标准 `/sys/class/leds/strip-{red,green,blue}`，避免为了兼容私有接口堆叠非标准代码。

## 3. 内核补丁

### 3.1 `linux-15-r258-vrtc-probe-fix.patch`（1641 B）

修复 `drivers/amlogic/vrtc/aml_vrtc.c` 的 probe/remove 缺陷（节点恢复后驱动会真正被 probe，原先潜伏的错误处理会触发）：

- `send_power_btn_wakeup()` 增加 `if (!vinput_dev) return;`，避免 input 初始化失败后空指针；
- `vinput_dev_init()` 失败后把 `vinput_dev` 置 NULL；
- `aml_vrtc_set_alarm()` 删除未使用的 `vrtc` 变量（消除 `-Wunused-variable`）；
- probe：`rtc_device_register()` 改用 `IS_ERR(vrtc)` 检查并 `dev_err` 返回真实错误码（原实现 `if (!vrtc) return -1;` 无法识别 ERR_PTR，会把错误指针当 rtc 继续用）；先注册 RTC 再 `vinput_dev_init()`，若 input 初始化失败则 `rtc_device_unregister(vrtc)` 回滚；
- remove：只读判空后注销 vinput 与 rtc，并置 NULL，防止重复 remove 时 use-after-free。

### 3.2 `linux-16-r258-tca6507-ctl-gpio.patch`（1319 B）

修复 `drivers/leds/leds-tca6507.c`：

- 增加 `#include <linux/of_gpio.h>`；
- 新增 `tca6507_probe_ctl_gpio()`：无 `of_node` 返回 0；`of_get_named_gpio(..., "ctl_gpio", 0)` 对 `-ENOENT` 视为可选返回 0；`-EPROBE_DEFER` 原样透传；非法 gpio 输出 `dev_err` 并返回错误；`devm_gpio_request_one(..., GPIOF_OUT_INIT_HIGH, "tca6507-ctl")` 拉高使能脚，失败输出 `dev_err` 并返回错误；
- probe 在 `i2c_set_clientdata()` 后、LED 注册循环前调用；若 ctl gpio 获取失败，probe 失败，不影响已有标准 LED 注册逻辑。

### 3.3 `linux-17-r258-adc-keypad-remove-fix.patch`（455 B）

激活 `adc_keypad` 后复查驱动生命周期，发现 `drivers/amlogic/input/keyboard/adc_keypad.c` 的 `meson_adc_kp_remove()` 在 `input_unregister_device(kp->input)` 之后又调用 `input_free_device(kp->input)`。4.9 input core 文档与实现均表明：注册成功后 `input_unregister_device()` 会调用 `input_put_device()` 并在最后一个引用释放时回收对象，不能再 `input_free_device()`，否则在设备解绑/驱动重载时 double-put 崩溃。补丁删除这行重复释放，保留 `cancel_delayed_work_sync` 与 `meson_adc_kp_list_free`。该补丁在 pristine 4.9.269 零 fuzz 应用通过，改动对象交叉编译 0 warning / 0 error。

## 4. 明确不改的项（及依据）

| 项目 | 原厂 5.4 / 原厂树 | 当前 4.9 + 社区 DTB | 结论 |
|---|---|---|---|
| CPU OPP 电压表 | 数值更高 | 与 4.9 参考 `mesonsc2.dtsi`、`sc2_s905x4_ah212.dts` 一致 | 不照搬，避免超频/电压风险 |
| CPU compatible | — | 4.9 参考同为 `arm,cortex-a53` | 不改 |
| 以太网 | 原厂不同驱动 | 当前用 4.9 legacy `amlogic,g12a-eth-dwmac`，实测 eth 正常 | 不改 |
| 音频 `auge_sound` | 原厂自定义 | 4 个 dai-link 已映射 SPDIF-A/B、TDM-B/T9015、TDM-C dummy | 不改 |
| 热传感器 cal_* | 与原厂数值一致 | 已一致 | 不改 |
| 红外遥控 | 原厂 `meson-remote`/`custom_maps`（未加载） | mainline `meson-ir`（`rc-empty`），4Pro 原厂遥控走蓝牙 | 不纳入本轮（R236 已说明） |
| 私有 `tca6507_led` class | `/sys/class/tca6507_led/*` | 标准 `/sys/class/leds/strip-*` | 不复制私有接口，仅补 `ctl_gpio` |

## 5. 编译与 DTB 验证

- 三个补丁在 pristine Amlogic 4.9.269 树（`/tmp/linux-r257`）上 `patch -p1 --dry-run --fuzz=0 --batch` 通过（0 fuzz，各只改 1 个文件）。
- 工作树 `/tmp/linux-r257-work` 使用本地交叉工具链 `aarch64-linux-gnu-gcc 11.4.0`（`/tmp/crossbin`）编译：
  - `make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- drivers/amlogic/vrtc/aml_vrtc.o drivers/leds/leds-tca6507.o drivers/amlogic/input/keyboard/adc_keypad.o` → rc=0，三目标 0 warning / 0 error。
  - 全量 `make -j2 ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- Image modules`：rc=0；`Image` 30,994,440 字节（SHA256 `8cddda2b32b7d224f3977959de6aa21a78ce3adee5f3ebac59520045ea61c3c3`）、`vmlinux` 38,174,280 字节、866 个 `.ko`；全量告警 58 条均为 Amlogic 既有驱动，`aml_vrtc.c`/`leds-tca6507.c`/`adc_keypad.c` 0 告警，0 error。
- DTS 使用 `/home/user/.build/dtc`（DTC 1.4.5）`-I dts -O dtb` 重编：exit 0，仅既有 `simple_bus_reg`/`__symbols__` 类 warning；新 DTB **87972 B**，SHA256 `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`；已复制到 `sc2_s905x4_tencent_aurora4pro.dtb` 与 `dtb.img`，两者 SHA256 一致。
- `dtc -I dtb -O dts` 新旧 DTB 反编译 diff 仅四块预期变化：新增 `rtc`、`dwc3@fde00000` 两属性、`tca6507@45` 的 `ctl_gpio`、新增 `adc_keypad`；其余节点/phandle 无漂移；`io-channels = <0xd3 0x00>` 确认 phandle `0xd3` 指向 `saradc@fe026000`。

## 6. 版本、自检与门禁

- `projects/Amlogic-ce/devices/Amlogic-ng/options`：`DUNE_RELEASE_TAG="1.0.1R1beta105"`。
- `dune-features` 1.0.13 → 1.0.14；`dune-selftest` v6.5 → v6.6；20r 只读检查 VRTC/ADC keypad/TCA6507 ctl_gpio/DWC3 high-speed 以及 rtc0、input、LED 运行时节点。
- `scripts/smoke-test-dune` 新增 R258 门禁块；设备内核补丁数 10 → **13**（media_modules 2 个、Kodi 30 个不变）；旧 beta104/1.0.13/6.5/DTB SHA 断言全部同步到 beta105/1.0.14/6.6/新 DTB SHA（R257 历史文档断言保留旧 SHA 依据）。
- `scripts/check-r219-dtb.py --selftest` 与新 DTB 反编译核验继续通过（R219 六项属性未受影响）。

## 7. 真机验收重点（beta105 构建后）

1. `dmesg | grep -i 'rtc\|hctosys'`：无 `hctosys: unable to open rtc device (rtc0)`；`/sys/class/rtc/rtc0/name` 为 `aml_vrtc`；断电重启后系统时间从 VRTC 恢复（无网络时也可验证），关机时间与闹钟唤醒可经 SCPI 保存。
2. `cat /proc/bus/input/devices`：存在 `Name="adc_keypad"`，实体 vol-/vol+/power 可触发对应 keycode 114/115/116。
3. `ls /sys/class/leds/`：存在 `strip-red`/`strip-green`/`strip-blue`，灯条可亮、亮度/触发可调；`dmesg` 无 `tca6507` probe 失败。
4. `lsusb` / `dmesg | grep dwc3`：dwc3 以 host + high-speed 正常工作，无 `dr_mode forced to host` 回归。
5. `dune-selftest.sh` v6.6 的 20r 四项全 PASS，20n/20q/R257 噪声检查无回归。
6. 如真机日志仍有 `aml_vrtc`、`adc_keypad` 或 `tca6507` 异常，收集 dmesg 与 selftest 输出交 WB/下轮处理；本源码轮未真机验收，不能宣称真机已通过。

## 8. 回滚

回滚到 beta104 行为：删除 `linux-15-r258-vrtc-probe-fix.patch`、`linux-16-r258-tca6507-ctl-gpio.patch`、`linux-17-r258-adc-keypad-remove-fix.patch`；用 beta104 的 DTS/DTB（旧 SHA256 `749912c18816469b587ca6d4c6e9c932cdd764d3bc4c8e0c1d2084fca94e4624`）覆盖 `sc2_s905x4_tencent_aurora_4pro.dtb`/`dtb.img`；恢复 `options` 到 `1.0.1R1beta104`、`dune-features` 1.0.13、`dune-selftest` v6.5，并回退对应 smoke/README/release notes 改动。注意回滚后 R257 的 rtc 消噪只是隐藏日志，rtc0 仍不存在。