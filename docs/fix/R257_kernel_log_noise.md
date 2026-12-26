# R257 内核/媒体启动错误日志源头治理（beta104）

日期：2026-12-26（Asia/Shanghai）
基线：`1.0.1R1beta103` / 提交 `a0bc1ae41e`（WB beta103 构建发布）
目标：用户要求“把内核 error 噪声处理下”。本轮从源码/DTB 源头修复或降级 Amlogic 4.9.269 与 media_modules 的启动期 probe 日志，不扩大白名单、不掩盖真实错误（soft lockup/oops/panic 仍判 FAIL）。

## 1. 证据（beta96 真机 dmesg，当前最新真机日志）

- `dmesg.txt` 1561 行；按 selftest 正则 `error|failed|call trace|oops|panic|BUG:` 命中 45 行：
  - 34 行命中旧 `KNOWN_NOISE`：CVBS 4、ION 2、film grain 2、DMA pool 1、T9015 routes 8、TDM 2、dwc3 1、hub 2、get gate failed 6、PTP 1、asoc debug? 另含少量。
  - 8 行 WiFi 首载失败（`dhdpcie`/dmesg 已有自愈，`wlan0` 真 MAC）。
  - 1 条真实 `NMI watchdog: BUG: soft lockup - CPU#1 stuck for 22s! [swapper/1:0]` + 相关 Call Trace（属 R251 已治理的 WiFi DPC/softirq 问题；本轮不白名单、不掩盖）。
- 另有不在 error 正则内但属于内核/用户态启动噪声的日志：`hub 2-0 ... config failed` 后的 `Unsupported the hub`、`Unable to detect cache hierarchy for CPU 0`、`hctosys: unable to open rtc device (rtc0)`、`proc: unrecognized mount option "hidepid=invisible"`、`cgroup2: unknown option "nsdelegate"`、media_modules 的 `get gate ... control ok`、T9015 4 条 `mux ... has no paths` 等。
- 用本轮 selftest 的 `R257_FIXED_NOISE` 回放 beta96 dmesg：命中 48 行（CVBS 4、ION 2、film grain 2、DMA 池 1、T9015 routes 8 + mux 4、TDM 2、dwc3 1、hub 2、get gate failed/ok 11、get mux clk 6、asoc debug 1、cacheinfo 1、rtc 1、PTP 1、hidepid 1、nsdelegate 1）；45 行 error 命中中 25 行由本轮修复、9 行为 ramoops/pstore/systemd/dhd 已知项、8 行为已自愈 WiFi 首载、3 行为 beta96 真实 soft lockup/Call Trace（不在白名单，仍由 R251 根因处理）。

## 2. 源码修复内容

### 2.1 内核设备补丁 `linux-14-r257-kernel-log-noise.patch`

位置：`projects/Amlogic-ce/devices/Amlogic-ng/patches/linux/linux-14-r257-kernel-log-noise.patch`
规模：14 个文件，+61/-35 行；设备内核补丁由 9 个增至 10 个。

| 噪声 | 根因 | 修复 | 行为影响 |
| --- | --- | --- | --- |
| `cvbs_out: error: cvbsout_clktree_probe: clk ...` ×4 | DTS 未提供 `clock-names`，4 个门控时钟为可选，probe 继续但用 `pr_err` | 4 处 `cvbs_log_err` 改 `dev_dbg` | 无（仍保留 IS_ERR 判定） |
| `ion-dev: failed get fb/secure memory` ×2 | 未预留 reserved-memory 时回退属正常，但原用 `ION_INFO`（pr_info）且措辞含 failed | 改 `ION_DEBUG`（pr_debug） | 无 |
| `warning: film grain not support!` ×2 | 未启用 FGRAIN 时 stub 每次 `pr_info` | `pr_debug` | 无 |
| `Reserved memory: failed to init DMA memory pool ... size 0 MiB` | DTS `linux,ppmgr` 预留节点 size=0 | `rmem_dma_device_init` 对 `rmem->size == 0` 直接返回 `-ENODEV`，不打印错误 | 等价（原来也是失败返回 -ENODEV） |
| `ASoC: Failed to add route Left/Right DAC -> ...` ×8 + `ASoC: mux Lineout ... has no paths` ×4 | T9015 V2 widgets 已注释 DAC，但继续复用含 8 条 DAC 路由的 V1 routes；4 个 mux 无 input path | 新增 `T9015_audio_dapm_routes_V2`（仅 output<-OUT_DRV），V2 widgets 去掉 4 个无源 mux，V2 driver 使用新 routes | DAPM 有效图等价（原 DAC 路由本就注册失败） |
| `control ... is already present` / `Failed to add I2SIn CLK: -16` / `failed add snd tdm controls` | TDM-B 与 i2s2hdmi(TDM-C) 两个 DAI 都添加同名 card 级控制 `I2SIn CLK` | `aml_dai_tdm_probe` 用 `snd_soc_card_get_kcontrol(card, "I2SIn CLK")` 判重后只添加一次 | 控制仍存在且仅一份；回调读全局时钟 |
| `hub 2-0:1.0: config failed, hub doesn't have any ports!` / `usb usb2: Unsupported the hub` | 4Pro dwc3 无 USB3 端口，xHCI 仍创建零端口 USB3 root hub；hub core 对 0 端口直接失败 | 仅 root hub（`hdev->parent == NULL`）允许 `bNbrPorts==0` 完成 probe；非 root hub 保持 -ENODEV | root hub 以 0 端口空 hub 注册（无下游端口）；USB2 root hub 不受影响 |
| `dwc3 ... Configuration mismatch. dr_mode forced to host` | DTS `dwc3@fde00000` 未声明 host-only 模式 | DTS 增加 `dr_mode = "host";`（见 2.3） | 无，驱动不再走 mismatch 告警 |
| `hctosys: unable to open rtc device (rtc0)` | 无 RTC 设备时内核 hctosys 用 `pr_info` | 改 `pr_debug` | 无 |
| `meson6-dwmac ... fail to init PTP.` | 网卡无硬件时间戳能力，`stmmac_init_ptp()` 返回 `-EOPNOTSUPP` 仍 `netdev_warn` | 仅 `-EOPNOTSUPP` 改 `netdev_dbg`；其他错误仍 `netdev_warn` | 无 |
| `Unable to detect cache hierarchy for CPU 0` | 厂商 DTS 无 cache 层级节点，cacheinfo 用 `pr_warn` | `pr_debug` | 无（缓存 sysfs 仍不创建，调度不受影响） |
| `asoc debug: ...` ×4 | `audio_controller.c`/`extn.c` 调试 `pr_info` | 改 `pr_debug` | 无 |
| `proc: unrecognized mount option "hidepid=invisible"` | systemd 255 挂 `/proc` 传 `hidepid=invisible`，4.9 只接受 `hidepid=%u` | 增加 `hidepid=invisible`（=2）、`hidepid=ptraceable`（=1）token，语义对齐现代内核 | 正向修复：mount 成功且 hidepid 生效；非法值仍报错 |
| `cgroup2: unknown option "nsdelegate"` | systemd 挂 cgroup2 传 `nsdelegate`，4.9 对任何 data 都报错 -EINVAL | 仅忽略精确字符串 `nsdelegate`（4.9 无该语义），其他 data 仍报错 | 正向修复：cgroup2 挂载成功，无误导性语义 |

### 2.2 media_modules 补丁 `004-r257-media-clock-log-noise.patch`

位置：`projects/Amlogic-ce/packages/linux-drivers/amlogic/media_modules-aml/patches/004-r257-media-clock-log-noise.patch`
规模：2 个文件，+4/-7 行；media_modules-aml 补丁 1→2 个。

- `amports_gate.c`：可选 gate 的 `get gate %s control failed/ok` 由 `pr_info` 降 `pr_debug`，缺失时仍置 NULL 并保持原行为。
- `clkg12.c`：`set_clock_gate()` 的可选 mux 缺失 `get mux clk err.` 降 `pr_debug`；实际使用时 `the mux clk err.` 保留。

### 2.3 DTS/DTB

- 源文件：`3rdparty/bootloader/dts-source/sc2_s905x4_tencent_aurora_4pro.dts`，`dwc3@fde00000` 新增 `dr_mode = "host";`。
- 使用 DTC 1.4.5 重编：`87390` 字节；SHA256 `749912c18816469b587ca6d4c6e9c932cdd764d3bc4c8e0c1d2084fca94e4624`。
- `3rdparty/bootloader/sc2_s905x4_tencent_aurora4pro.dtb` 与 `3rdparty/bootloader/dtb.img` 字节一致；旧/新 DTB 解编 diff 仅新增该属性（无节点/属性漂移）。

### 2.4 自检 v6.5（dune-features 1.0.13）

- `SELFTEST_VER` 6.4→6.5；`packages/addons/script/dune-features/package.mk` 1.0.12→1.0.13。
- `KNOWN_NOISE` 移除本轮已源头修复的 18 类模式（不再吞掉回归）。
- 新增 `R257_FIXED_NOISE` 零命中校验：0 命中 `pass`，>0 命中 `warn` 并输出摘录，提示检查 linux-14/media 004/DTB 是否随镜像生效。
- 保留真实崩溃硬信号 `CRASH_SIG`（Call Trace/Oops/Kernel panic/BUG:/OOM 等）直接 FAIL。
- 非本轮可改/预编译 WiFi `dhdpci.ko` 的 2 条非致命 CFG 提示与 2 条已自愈首载记录仍按 KNOWN_NOISE / HEALED_NOISE 归类；systemd 自身内核基线警告与 `bpf-firewall` 未在本轮改 systemd 包，仍保留旧白名单。

## 3. 验证结果

- 补丁应用（零 fuzz）：
  - 内核：在 `a0bc1ae41e` 对应的 4.9.269 源码上按 CoreELEC 顺序应用 9 个既有设备补丁后，`patch -p1 --dry-run --fuzz=0 --batch < linux-14-r257-kernel-log-noise.patch` 通过（14 文件，0 `.rej/.orig`）。
  - 媒体：在 media_modules-aml `097866c9a45f` 源码上应用 003 后，`patch -p1 --dry-run --fuzz=0 --batch < 004-r257-media-clock-log-noise.patch` 通过（2 文件）。
- aarch64 交叉编译（`aarch64-linux-gnu-gcc 11.4.0`，配置 `linux.aarch64.conf`）：
  - `make prepare` exit 0。
  - 14 个改动内核对象编译 exit 0（0 error）；仅 `sound/soc/amlogic/auge/tdm.c` 出 1 条原文件既有 `unused variable 'rtd'` 告警（非本轮新增）。
  - `media_clock.ko` 编译链接 exit 0（Kbuild 提示缺 Module.symvers 属外部单模块构建预期）。
- DTB：DTC 1.4.5 编译 exit 0（仅既有 unit_address 警告），旧/新解编 diff 仅 `dr_mode = "host";`；`dtb.img` 与单板 DTB 相同。
- 本地门禁：`lint.sh -v`、`smoke-test-dune` 两轮、DTB 审计、皮肤/kdk 检查结果见 `docs/fix/R257_checks_push_log.md`。
- 内核全量构建：`make -j2 ARCH=arm64 CROSS_COMPILE=... Image modules` exit 0；`Image` 30,994,440 字节（SHA256 `832fa58241241804fe53533c668564ee36c48ea1b69f985fb80351908c134fbc`）、`vmlinux` 38,174,360 字节、866 个 `.ko`；全量告警 58 条均为 Amlogic 原有驱动告警，改动文件仅 `tdm.c:1325` 原文件既有 unused variable 告警。
- 未验证：本机未执行 WB 干净解包全量镜像构建与真机；真机验证项见 `docs/wb-followup-R257.md`。

## 4. 风险与回滚

- 风险点：
  1. `hub.c` 仅对 root hub 放开 0 端口路径，理论上 xHCI zero-port root hub 会以空 hub 留在 sysfs；USB2 端口/键鼠/遥控接收器路径不变，需真机确认 `lsusb`、USB 键鼠/遥控与 WiFi 正常。
  2. `hidepid=invisible`/`nsdelegate` 为兼容 systemd 255 新增的内核解析；前者实际启用 /proc hidepid=2，可能影响非 root 进程查看其它用户 /proc（现代 systemd 期望行为），若影响调试可通过挂载选项或回滚补丁恢复。
  3. T9015 V2 移除无源 mux（原本注册失败无有效路径）；HDMI/TDM 数字音频路径不变，仍建议回归 TV 扬声器/功放 PCM/DD+/TrueHD。
  4. DTB 变更仅新增 dr_mode 属性，需确认 USB 主机模式与现有端口枚举不变。
- 回滚：删除 `linux-14-r257-kernel-log-noise.patch` 与 `media_modules-aml/patches/004-r257-media-clock-log-noise.patch`，将 DTS 的 `dr_mode` 行移除并用原 DTB（SHA256 `a269f5ad57d5d381148b657a95b866f10f6ba39f46adf4db9239000468350553`）覆盖两份 dtb，恢复 selftest 6.4/package 1.0.12 与 beta103 options 即可回到 beta103 行为。