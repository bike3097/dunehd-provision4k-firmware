# 社区 DTB 取证与部署报告 — 腾讯极光4 Pro NG 修复版

> 生成日期：2026-12-05
> 来源：用户提供，WorkBuddy 资料库节点 `RkKnRJDEFn1smVos6SYASM`（我的资料空间）
> 原标题：`4pro_NG_修复wif蓝牙_蓝灯dtb`

## 1. 文件真实性验证

| 项 | 值 |
|----|----|
| 资料库节点 | `kind=drive`, `ext=img`, 节点 size=87302 |
| 下载后实际大小 | 87302 字节 ✅ 与节点一致 |
| 文件类型 | `Device Tree Blob version 17, size=87302, boot CPU=0` ✅ 真 DTB，非套壳 |
| DTB 头 | `magic=0xd00dfeed`, `total=87302`（与实际大小一致）, struct@56, str@77912, ver=17 |
| MD5 | `d59d067ba4fe1de52c391828cfd5c8b0` |
| 反编译 | `dtc -q -I dtb -O dts` 成功，4427 行（仅 unit_address 警告，无害） |

> 注：用户最初在聊天里 `@` 的本地路径是**资料库链接页 HTML**（13KB），非 DTB 本体；真实 DTB 通过资料库 drive 下载链接取得，已交叉验证大小一致。

## 2. 型号与平台匹配（关键）

反编译 DTS 头部原文：

```
model = "Tencent Aurora Box 4pro (CoreELEC NG)";
compatible = "amlogic, sc2";
```

- **model 明确写 Tencent Aurora Box 4pro** —— 正是本项目目标机（腾讯极光4 Pro，A4111）
- **compatible = amlogic, sc2** —— SC2 即 S905X4，与目标机芯片一致
- 平台节点齐全：`amlogic, dolby_vision_sc2`、`amlogic, amhdmitx`、`amlogic, dolby_fw`、`amlogic, meson-mmc-sc2`、`amlogic, aml_wifi` — 与 CE-NG 4.9 内核的 SC2 驱动完全对应

**结论：这是社区为腾讯极光4 Pro 定制的 CoreELEC-NG 专用 DTB，型号与芯片双重匹配，不是通用版。**

## 3. 三项修复内容核验

### 3.1 WiFi（无线）

```
wifi {
    compatible = "amlogic, aml_wifi";
    status = "okay";                    ← 已启用
    irq_trigger_type = "GPIO_IRQ_LOW";
    power_on_pin = <gpio 0x38 0x00>;   ← 电源/GPIO 配置
    pinctrl-0 = <0x47>;
    pwm_config = <0x48>;
    dhd_static_buf;                     ← Broadcom DHD 静态缓冲
};
```

- `sdio@fe088000`（SDIO WiFi 总线）与 `sd_emmc_a` 存在，pinctrl 组 `sdio_all_pins`/`sdio_clk_cmd_pins` 齐备
- 这正面解决了此前 **B4 边界**（CE-NG 官方对腾讯4Pro 标注"WiFi/BT 不行"）——社区通过补 WiFi 节点让无线可用

### 3.2 蓝牙

```
gpio_keypad {
    compatible = "amlogic, gpio_keypad";
    status = "okay";
    key_name = "bluetooth";            ← 蓝牙按键
    key-gpios = <gpio 0x20 0x00>;
};
```

- `bt_path = "gpio"`、`bt_path_count = <1>` 存在
- 配合 `rfkill`/`bt_path` 与 WiFi SDIO 共用蓝牙模块路径

### 3.3 蓝灯（LED）

```
led-blue@2 {
    label = "strip-blue";              ← 蓝灯
};
```

- `sys_led` 相关 `linux,default-trigger`（default-on/heartbeat/rc-feedback）配置完整
- 修复"蓝灯"显示问题（开机/心跳灯）

### 3.4 附带确认：DV FEL + 以太网

| 节点 | 状态 |
|------|------|
| `amdolby_vision`（`dolby_vision_sc2`） | 存在 ✅ DV 驱动节点 |
| `amhdmitx` + `dolby_fw` | 存在 ✅ FEL 输出链 |
| `ethernet@ff3f0000` (ethmac) | 存在 ✅ 千兆网口 |

## 4. 部署路径

### 4.1 CoreELEC-NG 启动机制（已验证）

cpm 源码 `projects/Amlogic-ce/devices/Amlogic-ng/bootloader/mkimage`：

```sh
for dtb in $RELEASE_DIR/3rdparty/bootloader/device_trees \
           $RELEASE_DIR/3rdparty/bootloader/*.dtb \
           $RELEASE_DIR/3rdparty/bootloader/dtb.img ; do
  [ -e "$dtb" ] && mcopy -s "$dtb" ::
done
# subdevice 覆盖：${SUBDEVICE}_dtb.img → ::/dtb.img
```

即 CoreELEC-NG 从 `3rdparty/bootloader/dtb.img` 读取 DTB 打包进启动分区。

### 4.2 本项目落地

| 位置 | 用途 |
|------|------|
| `backup/community_dtb/4pro_NG_修复wifi蓝牙_蓝灯.dtb.img` | 原件存档（MD5 见 §1）|
| `backup/community_dtb/4pro_NG_fixed.decompiled.dts` | 反编译 DTS（取证/可审计）|
| **`CoreELEC-cpm/3rdparty/bootloader/dtb.img`** | ⭐ 已部署到 cpm 源码打包路径，构建即写入启动分区 |

## 5. 与现有资产的关系

- **dovi.ko**：`kernel/vendors/dovi.ko`（4.9.y / SC2）+ 部署到 `/storage/dovi.ko` —— 与 DTB 的 `dolby_vision_sc2` 节点配套，DV FEL 双保险。
- **Android 原厂 dt.img**：`backup/tencent_firmware/dts/aurora4pro_original.dtb`（NE 线，保留作历史取证，不用于 NG）。
- **旧 NE DTS**：`sc2_s905x4_tencent_aurora4pro.fixed.dtb`（NE 5.4 自研），已被社区 NG 版取代。

## 6. 仍待实机

- WiFi 真正扫描/连接（社区 DTB 已启用节点，但 Broadcom 固件需实机确认加载）。
- 蓝牙配对、蓝灯颜色随状态变化。
- DV FEL 播放测试片（80s camera woman）+ VS10 节点（`/sys/module/amdolby_vision/parameters/*`）确认。

> 以上都已在 `BOUNDARY_RESOLUTION.md` 的 B4/B2 预案中给出判定命令；社区 DTB 把 B4 从"可能不行"推进到"节点已就绪、待实机确认"。
