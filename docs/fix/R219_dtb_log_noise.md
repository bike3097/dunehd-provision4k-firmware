# R219 DTB 启动日志降噪（beta80）

日期：2026-12-23
范围：固件 R219（目标版本 `1.0.1R1beta80`），只修改 `3rdparty/bootloader/dts-source/sc2_s905x4_tencent_aurora_4pro.dts` 并重编 DTB；不改内核/驱动代码。

## 1. 输入与核对依据

- 真机日志：`log-audit-r217/dmesg.txt`（beta75），用于确认每条内核噪声的打印点与条数。
- 当前 DTS：`beta23-src/3rdparty/bootloader/dts-source/sc2_s905x4_tencent_aurora_4pro.dts`（R218 后基线 md5 `a6f693827b223efd47ed6658412864c1`）。
- 安卓原厂参考：`blu-ray-player-system-backup/firmware-analysis/4pro_dt.dts`（腾讯极光 4 Pro 安卓原厂 DTB 反编译；杜恩原厂 boot 分区加密，无官方 DTB 可直接提取）。
- CoreELEC 上游参考：`/tmp/linux-r219`（从 `.audit-upstream-r159/linux.tar.gz` 解压）中的 `arch/arm64/boot/dts/amlogic/mesonsc2.dtsi`、`sc2_s905x4_ah212.dts` 及 Amlogic 官方 G12A 参考 DTS。
- 蓝光机/CoreELEC 备份仓库中的 DTB/DTS 仅作对照，本轮没有改动备份仓库，只改当前发布仓库 `beta23-src`。

## 2. 修改清单（最小风险集合，共 6 处）

| # | 节点/属性 | 修改前 | 修改后 | 依据（安卓原厂 / 上游 / 驱动） | 目标消除噪声 |
|---|---|---|---|---|---|
| 1 | `aucpu/status` | `"okay"` | `"disabled"` | 安卓原厂 DTB 没有 `aucpu` 节点；上游 `mesonsc2.dtsi` 默认 `disabled`，仅 `sc2_s905x4_ah212.dts` 的 `&dmx_aucpu` 置 okay；`aml_aucpu.c` 在 probe 固定 `request_firmware("aucpu_fw.bin")`，4Pro 无 tuner、CoreELEC 不使用 AUCPU | 3 条：`Direct firmware load ... -2`、`load aucpu_fw.bin fail`、`load start_aucpu_fw fail` |
| 2 | `serial@7a000` `clocks` / `clock-names` | `<0x19>` / `"clk_uart"` | `<0x19 0x02 0xe0>` / `"clk_uart\0clk_gate"` | 其它 UART 节点（`fe078000` 等）均为两路 clock；`include/dt-bindings/clock/amlogic,sc2-clkc.h`：`CLKID_UART_A=0xdf`、`CLKID_UART_B=0xe0`；`0x02` 为 `amlogic,sc2-clkc` phandle；`0x19` 为 xtal | 1 条：`fe07a000.serial: clock gate not found` |
| 3 | `vad/wakeup_sample_rate` | 缺失 | `<0x3e80>`（16000） | 安卓原厂 DTB 同样缺失该属性，但 Linux 驱动 `vad.c` 缺失时打印 `pr_err` 后回退 `DEFAULT_WAKEUP_SAMPLERATE=16000`；写入同值不改变行为 | 1 条：`vad_platform_probe, failed to get vad wakeup sample rate` |
| 4 | `auge_sound/aml-audio-card,effect` | 缺失 | `<0x118>`（指 `eqdrc` phandle） | 安卓原厂在音频总线上用独立 `effect` 节点（`snd-effect-v3`，`eqdrc_module=1/lane_mask=1/channel_mask=3`）；Amlogic 官方 Linux 参考 DTS 用 `aml-audio-card,effect = <&audio_effect>` 指向同样三项参数的 `eqdrc` 节点；本机 `eqdrc` 节点内容完全一致 | 1 条：`Failed to add audio effects v1 controls`（`effects.c` 因缺 phandle 返回 `-EINVAL`） |
| 5 | `cpu_iomap/io_hiu_base/reg` | `<0 0 0 0>` | `<0 0xfe000000 0 0x4a0>` | 安卓原厂无 `cpu_iomap`，其 `codec_io` 的 `hiubus` 段同样为 0；上游 `mesonsc2.dtsi` 的 `io_hiu_base` 也为 0。SC2 `clock-controller` 的 HHI 窗口为 `0xfe000000..+0x49c`（`0x49c`），日志中 HHI 偏移 0x80/0x84/0x344/0x3c8 均在 0x4a0 内；`iomap_probe` 按子节点顺序映射到 `IO_HIUBUS_BASE` | 6 条：`aml_iomap: read/write cbus reg ... error -1`（实际来自 `aml_read/write_hiubus` 的 HHI 访问；`aml_iomap.c` 日志文案沿用 cbus） |
| 6 | `amlvecm/tv_mode,lut3d_en,bs_en` | 缺失 | 均为 `<0x00>` | 安卓原厂 DTB 也缺这三项；`amvecm.c` 缺失时打印 `pr_info("Can't find ...")` 后保持全局默认 0；显式写 0 与当前默认一致 | 3 条：`Can't find tv_mode`、`Can't find lut3d_en`、`Can't find blue stretch en` |

合计目标消除约 15 条内核启动日志行。没有动 `cvbsout`、`ppmgr`、`t9015`、TDM、ion、USB、WiFi/PCIe、amlvecm `vlock clk` 等有功能风险或无法安全由 DTB 解决的项。

## 3. 重编与二进制核对（2026-12-23）

使用与仓库一致的 DTC：

```
/home/user/.build/dtc -I dts -O dtb \
  -o 3rdparty/bootloader/sc2_s905x4_tencent_aurora4pro.dtb \
  3rdparty/bootloader/dts-source/sc2_s905x4_tencent_aurora_4pro.dts
```

| 项 | 结果 |
|---|---|
| 修改前 DTS 重编 | exit 0，87206 B，sha256 `ec3af44350c55d485c1566cacc9fd219d09b986594f87f9facbb02b7d5abffe6`，与旧仓库 DTB 字节一致（证明编译参数/基线一致） |
| 修改后 DTS 重编 | exit 0，87362 B，sha256 `a269f5ad57d5d381148b657a95b866f10f6ba39f46adf4db9239000468350553` |
| 默认 dtc 告警 | 98 条全部为原有 `unit_address_vs_reg/simple_bus_reg/unit_address_format/pci_bridge/gpios_property` 命名风格告警，新旧条数相同，无新增告警，无 error |
| `dtb.img` 与单板 DTB | 均写入新产物，`cmp` 一致 |
| 反编译旧/新 DTB diff | 仅上述 6 处属性/值变化，无其它节点、phandle、属性顺序漂移 |

## 4. 风险与真机验收

- `io_hiu_base` 从 0 改为真实 HHI 窗口后，`amvecm/vlock` 原先失败的 HHI 读写会真正执行；`aml-audio-card,effect` 生效后 `card_add_effects_init()` 会执行 `init_EQ_DRC_module()` / `set_internal_EQ_volume()` 并注册 EQ/DRC kcontrols。二者是根因修复，但本机无法替代真机验证。
- 真机验收项见 `docs/wb-followup-R219.md`：重点回归 HDMI 输出、HDR/DV、PCM/直通音频、模拟音频、CVBS（如有）、遥控/USB/WiFi/网口与开关机；若异常先回退 `io_hiu_base` 或 `aml-audio-card,effect` 单属性，或恢复 `/flash/dtb.img` 备份。
- 仍保留的已知噪声：T9015 DAPM route 8 条（驱动 V2 bug）、TDM `I2SIn CLK` 重复注册、film grain 编译分支打印、ion fb/secure 缺失、USB port2 重试、DHD/Pcie 首轮加载失败、systemd/udev/NFS 用户态噪声；这些不能靠删 DTB 节点安全消除。

## 5. 门禁

- 更新 `scripts/smoke-test-dune`：发布版本 beta80、R215/R217/R218 发布说明基准切到 beta80、新增 R219 DTS/DTB 断言与文档断言。
- 本机结果（2026-12-23）：
  - `scripts/smoke-test-dune`：`PASS=325 FAIL=0 SKIP=113`；
  - `scripts/lint.sh -v`：`FAIL=0 SKIP=1`；
  - `scripts/verify-kdk --strict`：`errors=0 warnings=0`。
- 本地日志：`/home/user/Doubao/chats/38459604496519170/smoke-r219.log`、`lint-r219.log`、`verify-kdk-r219.log`。