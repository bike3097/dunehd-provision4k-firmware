# R251 / beta98 WB 构建与真机验收交接单

日期：2026-12-26
基线：`beta97`（已发布，HEAD `985cfbdd59`）→ 本轮 `1.0.1R1beta98`
仓库：`/home/user/Doubao/chats/38459604496519170/beta23-src`，分支 `coreelec-21-cpm`

## 一、本轮改动（源码已提交，未构建镜像）

1. **Kodi 补丁 129**：`kodi-129-r251-fix-eof-render-drain-loop.patch`，修复双轨 DV FEL ISO 片尾 `EOF render-drain wait` 5 秒超时循环 4 次（约 20 秒）才退出；补丁放在 27 个既有补丁之后，`compile_check_all.sh` 已登记为第 28 个（P_R251）。
2. **WiFi 稳定化三件套**：
   - `dhdpci.conf` 唯一 `options dhdpci ... allow_delay_fwdl=1 dhd_dpc_prio=0`：DHD DPC 从 tasklet/softirq 切为普通优先级 `[dhd_dpc]` kthread；
   - `brcmfmac_sdio-firmware-aml/package.mk` 在打包时向 `pcie/config.txt` 追加 `dpc_cpucore=1`、`l1ss=0`、`aspm=0`；
   - `smp-affinity.sh` 显式分配 IRQ：`dhdpcie:*`→CPU1，`hdmi_aocec*`/`vdec-0`/`eth0`/`ir-meson`→CPU2，`vdec-1`/`pre_di`/`xhci-hcd:usb1`/`afifo0`→CPU3。
3. 版本 `1.0.1R1beta98`、`release-notes-1.0.1R1beta98`、README、R251 报告、smoke 门禁同步；皮肤/插件/selftest 未改。

## 二、WB 构建机必须执行

1. `git fetch && git reset --hard origin/coreelec-21-cpm`（或干净解包最新提交），确认 HEAD 为 R251 提交、工作树干净；检查 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/` 共 28 个 `.patch`。
2. 干净解包构建（沿用 beta97 流程）：
   - 先跑 `bash tools/emby-r146/compile_check_all.sh`：必须真实编译通过，输出“二十八个内置补丁”“二十八补丁全量编译检查”，零 fuzz、0 `.rej/.orig`；
   - 全量构建镜像 `Dune-HD-Pro-Vision-4K_1.0.1R1beta98`（tar + img.gz），生成 SHA256，发布站点并回执；
   - 同步跑 FastVFS harness、`scripts/smoke-test-dune`、`scripts/lint.sh -v`、`kdk`、`verify-skin-clean.py`、`skin_button_contract.py`，结果写回 `docs/fix/R251_checks_push_log.md` 或新回执 `docs/fix/BETA98_WB_BUILD_RECEIPT.md`。
3. 若 `brcmfmac_sdio-firmware-aml` 包缓存未刷新，请强制重打该包确保 `pcie/config.txt` 进镜像（package.mk 的 makeinstall_target 追加了 3 行）；`ap6xxx-aml` 的 modprobe conf 已包含在 `filesystem` 包。

## 三、镜像静态验收（刷机前可解包确认）

- `/usr/lib/modprobe.d/dhdpci.conf`（或镜像实际 modprobe.d 路径）存在且仅 1 行 `options dhdpci`，包含 `dhd_dpc_prio=0`、`allow_delay_fwdl=1`。
- 固件 overlay 的 `brcm/pcie/config.txt` 同时包含 `ccode=CN`、`dpc_cpucore=1`、`l1ss=0`、`aspm=0`。
- 根文件系统 `/usr/lib/coreelec/smp-affinity.sh` 含 `assign_irq 'dhdpcie:*' 1`、`assign_irq 'vdec-0' 2`、`assign_irq 'vdec-1' 3`、`assign_irq 'pre_di' 3`。
- Kodi 源码树 `VideoPlayer.cpp` 的 `IsWaitingForVideoDrainAtEof()` 超时分支为 `return false;`（`git grep -n 'R251'` 可见）。

## 四、真机验收步骤（刷入 beta98 后）

### A. 启动与 WiFi 参数生效

刷机后开机，SSH 执行并留存日志到 `dune-logs`：

```sh
cat /proc/cmdline
grep -n '^options dhdpci' /usr/lib/modprobe.d/dhdpci.conf
cat /usr/lib/kernel-overlays/base/lib/firmware/brcm/pcie/config.txt | grep -E '^(ccode|dpc_cpucore|l1ss|aspm)='
ps | grep -E 'dhd_dpc|kworker' | grep dhd_dpc
for f in /proc/irq/*/dhdpcie* /proc/irq/*/vdec-0 /proc/irq/*/vdec-1 /proc/irq/*/pre_di /proc/irq/*/hdmi_aocec*; do [ -f "$f/smp_affinity" ] && echo "$f: $(cat $f/smp_affinity)"; done
dmesg | grep -iE 'dhd|dpc|l1ss|aspm' | tail -80
```

验收口径：
- `ps` 中可见 `[dhd_dpc]` 内核线程（线程名 dhd_dpc；若无说明 `dhd_dpc_prio=0` 未生效，需回传完整 `dmesg | grep dhd` 与 modprobe 配置）；
- `dhdpcie` MSI 的 `smp_affinity` = `2`（CPU1），`vdec-0`/`hdmi_aocec*` = `4`（CPU2），`vdec-1`/`pre_di` = `8`（CPU3）；
- `config.txt` 含 `dpc_cpucore=1/l1ss=0/aspm=0`；dmesg 中应出现 `dpc_cpucore 1` 或 L1SS disable 日志，不再出现实际启用 L1SS 后的异常；`dhd_bus_handle_mb_data: Do not send DS-ACK` 偶发属正常流控。

### B. 双轨 DV FEL ISO 片尾

播放《双层杜比视界FEL RPU_EL测试.iso》到片尾（或 2–3 分钟测试片段末尾），观察：
- 片尾最多一次 `EOF render-drain wait exceeded 5s, proceeding with exit`，**不得**连续 4 次 `EOF render-drain wait begins` / 5 秒重试；从片尾到回主界面约 5 秒内（不含正常收尾缓冲），日志正常出现 `demuxer ran dry before input stream reported EOF`（若 EOF 正常上报则不打印也可）；
- 普通 MKV/MP4 与单轨 DV 播放/退出/快进无回归。

### C. WiFi 长播 + SSH 稳定性

1. WiFi 5G 连接 `501-5G`，连续播放 1080p/4K 连续剧 2–3 集（≥30 分钟，4K 优先），期间同时开 SSH 交互（`top`/`ping` 或 `iostat`）。
2. 判据：
   - `dmesg` 无 `soft lockup`、`BUG: soft lockup`、`rcu_sched stalls`、`IRQRatio___ERR`、`CAMLCodec::GetPicture decoder timeout` 集中爆发；
   - SSH 不中断（不出现之前 21:29:18 的 Read error/Connection reset 后等 20+ 秒重连）；
   - `kodi.log` FastVFS 单块耗时无 3–5 秒断档，播放器无 SetCaching 数百次抖动；
   - 如果有旧症状复现，请连同 `dmesg`、`journalctl -k`、`kodi.log`、`cat /proc/interrupts`、`cat /sys/kernel/debug/sched_debug`（若可读）一并导出 `dune-logs` 回传。注意不再会有 CPU1 soft lockup（若还有别的 CPU 或别的调用栈，按新日志另开轮次）。

## 五、回滚与风险

- 补丁 129 只改 EOF 超时分支，风险极低；回滚即删 patch 129 并恢复 27 补丁口径。
- WiFi：`dhd_dpc_prio=0` 为普通调度优先级线程，CPU1 已隔离给 WiFi；若真机发现 DPC 线程异常占满 CPU1，可先删 `dpc_cpucore=1` 允许调度器迁移，再保留线程模式（仍可避免 softirq 锁死）。
- `l1ss=0/aspm=0` 关闭 PCIe 省电可能使待机功耗略升，但家用盒子稳定优先；如遇无法连接 5G，先回滚这两行对比（`ccode=CN` 保留）。
