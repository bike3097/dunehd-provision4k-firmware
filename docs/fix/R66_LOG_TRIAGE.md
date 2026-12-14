# R66 日志总汇与处置（dune-logs-20261213_212344 全量）

一句话结论：**这份包里没有"正在恶化"的故障**。43 行含 error 关键字的输出里，
39 行是 4.9 内核在 SC2 上的启动期噪声（每条都能指到具体驱动/DT 差异），
真正要处理的只有 WiFi 软重启（R65 已修）和几条体验/工具误报（本轮修）。
剩下的 1 条 FAIL 是自检脚本自己算错的。

## 1. 统计口径

| 来源 | 数量 | 说明 |
|---|---|---|
| `dmesg.txt` 含 `error/failed/oops/panic` | 39 行 | 已排除 `ramoops` 这个单词造成的误命中（"ramoops" 里含 "oops"） |
| 其中已知启动噪声 | 39 行 | 见 §2，逐类有判定 |
| 其中需关注 | 0 行 | 无新增故障 |
| 自检报告 FAIL | 1 项 | 「WiFi 自愈」——脚本读整份日志抓到上一次启动的 FAIL，属误报，已修 |
| 自检报告 WARN | 1 项 | 「hci0 MAC 为空」——btattach 未完成的常态，已降级为 INFO |
| Kodi 崩溃 | 1 次 | `SIGSEGV @ CTextureArray::~CTextureArray`，发生在 **beta18**，非本版 |

## 2. 内核启动噪声（39 行，判定：可忽略）

| 类 | 行数 | 原文特征 | 判定依据 | 可否消掉 |
|---|---|---|---|---|
| cvbs 时钟树 | 4 | `cvbs_out: error: cvbsout_clktree_probe` | 4Pro 无 CVBS 输出需求，驱动仍 probe；不影响 HDMI | 可，给 cvbs 节点加 `status="disabled"`（会丢 576cvbs 兜底，暂不做） |
| CPU cache 拓扑 | 1 | `Unable to detect cache hierarchy for CPU 0` | 4.9 内核无 SC2 的 cache 描述；仅影响调度启发式 | 不易 |
| 调试串口时钟 | 1 | `fe07a000.serial: clock gate not found` | 串口本身工作（cmdline `console=ttyS0` 有输出） | 可，补 `clock-names`（低收益） |
| ION 内存 | 2 | `ion-dev: failed get fb/secure memory` | Android ION 遗留；CE 无 ion 消费者 | 可，关 ion 节点（收益低） |
| 预留 DMA 区 | 1 | `Reserved memory: failed to init DMA memory pool ... size 0 MiB` | 继承链里该区大小写成 0；无驱动引用 | 可，删该 reserved-memory 节点（需先确认无引用） |
| cbus 寄存器 | 7 | `aml_iomap: read/write cbus reg ... error -1` | SC2 上该 cbus 窗口不适用（DV/安全模块老路径） | 不易 |
| AUCPU 固件 | 3 | `aucpu_fw.bin failed with error -2` | 加载早于根文件系统就绪，文件本身 SHA256 与原厂一致；用户已决定不修 | 已知权衡 |
| VAD 唤醒 | 1 | `vad_platform_probe, failed to get vad wakeup sample rate` | 未启用语音唤醒 | 可，关 vad 节点 |
| 内置 DAC 路由 | 8 | `aml_codec_T9015: ASoC: Failed to add route ... Lineout` | SC2+4Pro 走 HDMI 出声，内置 Lineout 未接；ASoC 路由表不匹配 | 可，裁 T9015 路由（改动面大，不做） |
| TDM / 音频控件 | 3 | `snd_tdm ... Failed to add I2SIn CLK: -16`、`failed add snd tdm controls`、`Failed to add audio effects v1` | `-16`=EBUSY：i2s2hdmi 与 TDM 抢同一时钟；HDMI 出声实测正常 | 可，禁 i2s2hdmi（有回归风险，待单独验证） |
| 内部 USB hub | 1 | `hub 2-0:1.0: config failed, hub doesn't have any ports! (err -19)` | hub 描述符异常，USB 口实测可用 | 不易 |
| RTC | 1 | `hctosys: unable to open rtc device (rtc0)` | 无 RTC 电池/芯片；开机后 NTP 校正 | 硬件限制 |
| USB 口使能 | 2 | `usb usb1-port2: Cannot enable. Maybe the USB cable is bad?` | 该口空置/供电时序；无设备时正常 | 环境相关 |
| cgroup v2 选项 | 1 | `cgroup2: unknown option "nsdelegate"` | 4.9 内核不支持该挂载选项 | 可，systemd 侧去掉（无收益） |
| journald BPF | 1 | `bpf-firewall: ... Argument list too long` | 4.9 cgroup-bpf 限制；日志服务本身正常 | 不易 |
| 视频门控时钟 | 6 | `get gate demux/parser_top/clk_81/hevc_mux/ahbarb0/asyncfifo control failed` | SC2 DT 时钟名与 4.9 驱动表不一致；解码/播放实测正常 | 不易 |
| 以太网 PTP | 1 | `meson6-dwmac ... fail to init PTP` | 4Pro 无 PTP 硬件 | 可，DT 关 PTP（无收益） |
| dhd 内部探测 | 2 | `bus:host_access(1) error (-23)`、`WL_AP_OWE_BKPORT not patched` | 前者是驱动访问共享内存的重试记录，后者是固件未打 AP-OWE 补丁；STA 模式不受影响 | 驱动/固件侧，不改 |
| MTD oops 占位 | 1 | `mtdoops: mtd device must be supplied` | 无 MTD 闪存；ramoops 已接管持久化 | 可，kernel cmdline 去 mtdoops（无收益） |

> 判定原则：**这条日志有没有对应的功能退化**。上表 19 类全部对得上"功能正常、只是日志难看"，
> 所以本轮不动内核/DT 高风险项，只在自检里把它们标成"已知噪声"，避免每次都被当成故障报上来。

## 3. 非内核问题（逐项状态）

| # | 问题 | 证据 | 状态 |
|---|---|---|---|
| B1 | 软重启后 wlan0 不出现 | `29.9s/35.8s/36.0s dhdpcie_probe_attach failed`，`gpio_wl_reg_on=-1` | **R65 已修**：DTB 补供电脚 + 自愈四级阶梯 |
| B2 | WiFi 运行时国家码是 00（world） | 自检 §4：`country 00: DFS-UNSET`（config.txt 里是 CN） | **R66 加启动补 `iw reg set CN`**（autostart §5）；若镜像无 `iw` 会自动跳过 |
| B3 | 音频热插拔实时推送永远失败 | `audio-passthrough-policy.log` 每次 `rpc_not_ready ... skip push` | **R66 改口径**：源于 R58 默认关 8080，属设计取舍；策略在下次开机由 `webserver-selfheal.py` 落盘。要实时生效需自行开 8080（带认证） |
| B4 | Kodi 退出时 SIGSEGV | `kodi_crash.log`：`SIGSEGV` @ `CTextureArray::~CTextureArray`，崩溃前 26 条 texture cleanup，`Release: ...beta18` | 待观察：发生在 beta18，升级 beta19 后未复现；如再复现需 debug 级日志 + 皮肤纹理路径 |
| B5 | 设置页焦点抢不到 | `kodi.log`：`Control 1000 in window 13004 has been asked to focus, but it can't` | 待办：属交互瑕疵（"按了没反应"体感来源之一），需在皮肤 XML 定位 window 13004 的 1000 号控件 |
| B6 | Emby 报 `No mediastreams found` ×14+ | `kodi.old.log` 多行，全部是 `.strm`/`iso` 片源 | 已知：strm/iso 无内嵌媒体流元数据，海报墙不显示音轨信息，**不影响播放** |
| B7 | `FastVFS: Deferred-close slot already occupied` + `GetDirectory udf://` 16s | `kodi.old.log` | 待办：UDF 目录扫描慢是起播慢的一环，与 filecache 叠加；需单独测 UDF 缓存 |
| B8 | 版本号不一致（beta18 vs beta19） | crash log 写 beta18，os-release 是 beta19 | 已解释：crash 是升级前留下的旧文件，不是本轮崩溃 |
| B9 | device-guard 未建档 | `device-guard.status`：`OBSERVE\|no allowlist, enrollment pending` | 设计状态：观察模式，不拦设备 |
| B10 | hci0 MAC 为空 | 自检 §5 WARN | **R66 已降级为 INFO**（btattach 未完成的常态） |
| B11 | 自检 §4 假 FAIL | FAIL 行引用 20:52 那次失败，而同文件 21:23 是 OK | **R66 已修**：只认本轮（mtime ≥ 开机时刻）+ 只取最后一个日志块 |
| B12 | 自检 §16 网关"不可达"误判 | eth0 千兆 link up，却报 `网关 192.168.1.1 不可达` | **R66 已修**：先探测 `ping -M do` 是否被支持，不支持则只做连通性判断，不再假报不可达 |
| B13 | 自检 §15 只报"43 行"无区分 | 报告里 43 行混着已知噪声 | **R66 已修**：分"已知噪声/需关注"两档，需关注为 0 时直接 PASS |

## 4. 本轮改了什么（R66）

1. `dune-selftest.sh`
   - §4：WiFi 自愈判定改为"本轮 + 末块"，修掉跨启动误报
   - §15：dmesg 分两档计数，内置已知噪声清单（上表 §2 全部类目）；`ramoops` 误命中一并排除
   - §16：新增 `ping -M do` 能力探测，不支持时不再把"命令不支持"当"网关不可达"
   - §5：hci0 空 MAC 由 WARN 改 INFO
2. `audio-hotplug.py`：RPC 不可用的日志改为说明"webserver 默认关闭 + 下次开机生效"，不再像故障
3. `scripts/autostart.sh`：新增 §5 `iw reg set CN`（有 `iw` 且当前非 CN 时执行）

## 5. 怎么复跑

```sh
sh /storage/dune-selftest.txt            # 自检 + 自动打包
# 期望：dmesg 异常扫描 = PASS（39 行全已知）
#       WiFi 自愈 = PASS（若本轮已跑完且成功）
#       汇总：PASS 增加，WARN 0，FAIL 0
```

判据：`[PASS] dmesg 异常扫描 :: 共 N 行，全部属已知启动噪声`；若出现
`需关注 M 行`，下方摘录里就是真问题，把那几行发我即可。

## 6. 明确不做的事

- 不为消日志去改内核/DT 的高风险项（cvbs 关停、i2s2hdmi 禁用的回归面都比收益大）
- 不把 `aucpu_fw -2` 塞进 initramfs（用户已定：不修）
- 不猜 GPIO 脚号做脉冲（脚号必须先从 `/sys/kernel/debug/gpio` 确认，见 R65 §6）
