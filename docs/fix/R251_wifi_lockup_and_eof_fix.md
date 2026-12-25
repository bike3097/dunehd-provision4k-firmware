# R251（beta98）：FEL ISO 片尾 20 秒卡顿修复 + WiFi 软中断锁死根因治理

日期：2026-12-26
范围：Kodi 补丁 129、DHD WiFi 加载配置、WiFi 固件配置、IRQ CPU 亲和性、门禁与版本文档
未改：皮肤 2.0.0~rc174、dune-control 1.0.17、dune-features 1.0.12、TinyPPI 2.13.0、FilteredMovies 1.6.8+0010、dune-selftest v6.4；不恢复任何剧库入口。

## 一、双层杜比视界 FEL ISO 播到片尾约 20 秒才退出

### 日志证据（beta96，dune-logs-v6.4-20261225_212949.tar.gz）

`kodi.log` 21:21:03–21:21:24 播放《双层杜比视界FEL RPU_EL测试.iso》（171,638,784 字节）到片尾：

- 21:21:03/08/13/19 连续 4 次出现 `EOF render-drain wait begins` / `future frame queued in renderer`，间隔均 5 秒；
- 21:21:24 才输出 `demuxer ran dry before input stream reported EOF`，21:21:26 回到主界面；总耗时约 20 秒；
- 其余播放退出无此现象，仅双轨 DV FEL ISO 的 `HasFutureFrame` / `IsOutputPictureInFlight` 在片尾未清零。

### 根因

`xbmc/cores/VideoPlayer/VideoPlayer.cpp` 的 `CVideoPlayer::IsWaitingForVideoDrainAtEof()`：

```cpp
else if ((now - m_eofRenderWaitStart) > kEofRenderWaitMax)
{
  logM(LOGINFO, "EOF render-drain wait exceeded {}s, proceeding with exit", ...);
  m_eofRenderWaitStart = {};
  return m_VideoPlayerVideo->HasData() || waitingForVideoEof;  // R251 前
}
```

`kEofRenderWaitMax = 5s`。超时后虽然清空了 `m_eofRenderWaitStart`，但只要 `waitingForVideoEof` 为真（FEL ISO 解码器已无数据但未置 EOS）就仍返回 `true`；调用方 `HandleReadPacketEndOfStream()` 见 true 后 sleep 100ms 再调，于是重新开始下一个 5 秒计时，循环 4 次后被别的条件打破（实际约 20 秒）。

### 修复

新增 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-129-r251-fix-eof-render-drain-loop.patch`（仅改 `VideoPlayer.cpp` 超时分支）：

```cpp
m_eofRenderWaitStart = {};
return false;
```

未超时路径、5 秒上限、日志文案、音频 drain 与 EOF 判定均不变；`HandleReadPacketEndOfStream()` 收到 false 后立即结束 drain，若音频仍有数据只等音频（既有逻辑）。补丁已放入 `compile_check_all.sh` P_CMV40 → P_R249 → **P_R251** 顺序，内置补丁 27→28。

## 二、WiFi 播连续剧卡顿 + SSH 暂时失联

### 日志结论：不是 AP 掉线，也不是 sshd 故障

- beta96 全日志无 `wlan0` deauth / disassoc / 重关联 / DHCP 变化；SSID `501-5G`（BSSID 18:2a:57:35:a8:c8，5G ch36/80MHz，RSSI -57dBm）链路层一直在线；`sshd` 开机监听 0.0.0.0:22 与 ::22 无崩溃、无认证失败。
- 时间线：
  - 21:28:07–21:28:29：FastVFS 单块（2MB）读取由正常骤慢到 3–5 秒；播放器缓存尚有余量；
  - 21:28:30 起：`IRQRatio___ERR.irq:6 ratio:25` + `meson_timer_interrupt` 刷屏；
  - 21:28:33：`CAMLCodec::GetPicture decoder timeout 5028ms` → `CAMLCodec::Reset #1`；
  - 21:28:49 / 21:28:53：CPU1 RCU stall；
  - 21:29:15：`NMI watchdog: BUG: soft lockup - CPU#1 stuck for 22s! [swapper/1:0]`，`PC is at __do_softirq+0xc0/0x41c`；RCU stall 栈为 CPU1 空闲退出中断时在 `irq_exit → __do_softirq` 卡住；
  - 21:29:18：`vfm_map_store` 解码器复位，同时 sshd-session reset；21:29:20 后网络与播放逐步恢复，21:29:42 SSH 重连成功；
  - CEC `TX FAIL_OTHER` 20 次全部集中在 21:28:31–21:29:18，证明是整个 CPU1 不可调度，而非 WiFi/SSH 单点问题。

### 根因链（DHD 驱动 + CPU1 争抢 + PCIe L1SS）

1. **DHD PCIe 默认把 DPC 建成 tasklet**：`ap6xxx-aml` bcmdhd Makefile `-DCUSTOM_DPC_PRIO_SETTING=-1` → `dhd_dpc_prio=-1`。`dhd_attach()` 走 `tasklet_init(&dhd->tasklet, dhd_dpc, ...)`；`dhd_dpc()` 调 `dhd_bus_dpc()`，返回 true 就 `tasklet_schedule(&dhd->tasklet)` 在 softirq 内自调度，直到把 mailbox 清空；`dhd_bus_dpc()` 读 flow ring / DS-ACK（日志有 `Do not send DS-ACK, host_active_cnt is 1`）可长时间不让出。tasklet 在 `__do_softirq` 中执行且不响应调度，连续处理 22 秒即触发 soft lockup/RCU stall，CPU1 上的网络、SSH、CEC、解码全部停摆。
2. **CPU1 过载**：DHD 编译参数 `DHD_LB_PRIMARY_CPUS=0xF0`（4 核上无效）、`DHD_LB_SECONDARY_CPUS=0x0E`，`dhd_linux_lb.c` 初始化 `rx_napi_cpu=1`，WiFi RX NAPI 固定在 CPU1；`smp-affinity.sh` 又把 `hdmi_aocecb`、`vdec-0`、`pre_di` 全部绑到 CPU1（日志 `/proc/irq/39,43,56 → 0x2`），CPU1 成为 WiFi + 解码 + HDMI 热点。
3. **PCIe L1SS 默认开启**：启动日志 `dhdpcie_init: rc_ep_aspm_cap: 1 rc_ep_l1ss_cap: 1`、`dhd_bus_start: Enable L1ss EP side`；BCM43752 在 L1SS 下存在链路退出延迟/异常风险，高码率串流时放大抖动。

### 修复（三层同时落地）

| 文件 | 改动 | 作用 |
|---|---|---|
| `projects/Amlogic-ce/packages/linux-drivers/amlogic/ap6xxx-aml/modprobe.d/dhdpci.conf` | `options dhdpci ... allow_delay_fwdl=1 dhd_dpc_prio=0` | `dhd_attach()` 在 `dhd_dpc_prio >= 0` 时走 `PROC_START(dhd_dpc_thread, ..., "dhd_dpc")`；0 为普通调度优先级（正数才会 SCHED_FIFO）；`dhd_sched_dpc()` 改信号量唤醒，彻底退出 tasklet/softirq 路径。镜像预编译 103.20.56.42 `dhdpci.ko` 已确认含 `parmtype=dhd_dpc_prio:int` 与 `dhd_dpc_thread` 符号，加载期 option 生效。 |
| `projects/Amlogic-ce/packages/linux-firmware/brcmfmac_sdio-firmware-aml/package.mk` | 在 CN 国家码 sed 后向 `pcie/config.txt` 追加 `dpc_cpucore=1`、`l1ss=0`、`aspm=0`（幂等 grep 写入） | `dpc_cpucore=1`：`dhd_dpc_thread` 启动后 `set_cpus_allowed_ptr` 固定 CPU1；`l1ss=0`/`aspm=0`：`dhd_set_bus_params()` 调 `dhd_bus_l1ss_enable_rc_ep(FALSE)`/`dhd_bus_aspm_enable_rc_ep(FALSE)` 关闭 PCIe L1SS/ASPM。`dhd_dpc_prio` 不能写这里（attach 早于 config.txt 解析，必须走 modprobe option）。 |
| `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/coreelec/smp-affinity.sh` | 重写为显式 `assign_irq`：`dhdpcie:*`→CPU1(0x2)；`hdmi_aocec*`/`vdec-0`/`eth0`/`ir-meson`→CPU2(0x4)；`vdec-1`/`pre_di`/`xhci-hcd:usb1`/`afifo0`→CPU3(0x8)；无对应 CPU 时回退 CPU1 | CPU1 专供 WiFi（MSI + DPC 线程 + RX NAPI），解码/HDMI/CEC 不再与 WiFi 争抢；即使 DHD 线程被大量 completion 占用，因是普通 kthread（内核 `CONFIG_PREEMPT=y`）可被抢占且只占 CPU1，系统/SSH/解码由 CPU0/2/3 继续运行。 |

说明：DHD 的 `dhd_dpc_thread` 内层 `while (dhd_bus_dpc())` 没有显式 `cond_resched`，所以**必须**保证内核可抢占（本机 config `CONFIG_PREEMPT=y`）且 CPU1 已隔离，不能给它正数 RT 优先级；这也是选择 `dhd_dpc_prio=0` 而不是 1/98 的原因。`l1ss=0/aspm=0` 生效后 dmesg 可能出现 `dhd_bus_l1ss_enable_dev: ... already disabled` 或 `DISABLE ... l1ssctrl_after` 日志，属正常。

### 回滚

- EOF：删除补丁 129，`compile_check_all.sh` 去掉 P_R251、smoke 的 28 改回 27；仅影响片尾退出等待，不影响正常播放。
- WiFi：`dhdpci.conf` 删除 `dhd_dpc_prio=0` 即回 tasklet；`config.txt` 追加的三行由 package.mk 幂等生成，删除对应 for 循环即可；`smp-affinity.sh` 可用 `git checkout <old>` 恢复轮询分配。三项可独立回滚。

## 三、改动文件清单

- 新增 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-129-r251-fix-eof-render-drain-loop.patch`
- 改 `projects/Amlogic-ce/packages/linux-drivers/amlogic/ap6xxx-aml/modprobe.d/dhdpci.conf`
- 改 `projects/Amlogic-ce/packages/linux-firmware/brcmfmac_sdio-firmware-aml/package.mk`
- 改 `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/coreelec/smp-affinity.sh`
- 改 `tools/emby-r146/compile_check_all.sh`（28 补丁 / P_R251）
- 改 `scripts/smoke-test-dune`（28 补丁 / beta98 / R251 断言）
- 改 `projects/Amlogic-ce/devices/Amlogic-ng/options`（`1.0.1R1beta98`）、新增 `release-notes-1.0.1R1beta98`、`README.md`
- 新增本文件、`docs/wb-followup-R251.md`、`docs/fix/R251_checks_push_log.md`

## 四、本地验证与未验证边界

本地已做：`sh -n smp-affinity.sh`、YAML/XML/Python/Shell 静态检查（lint.sh 两轮）、`smoke-test-dune` 两轮（含 R251 新块）、补丁 129 在已叠加 27 补丁的 Kodi 源树上 `patch -p1 --fuzz=0 --dry-run` 通过、`dhdpci.conf` 唯一 options 行/模块参数校验、`compile_check_all.sh` shell 语法与 28 补丁序列检查通过（本机无 Kodi 基线 tar/build 目录，compile_check 真实编译按既有约定 SKIP；由 WB 构建机实跑）。

未验证/需 WB 真机闭环：真实 aarch64 编译链接、镜像构建（含 firmware package 重打 `config.txt`）、真机启动确认 `[dhd_dpc]` kthread 与 IRQ 亲和性生效、FEL ISO 片尾单次超时退出、WiFi 长播无 soft lockup/SSH 稳定；详见 `docs/wb-followup-R251.md`。
