# R273：beta116 仍启动循环（回退 Android）——smp-affinity 生效点排查与取证补强

## 1. 用户反馈与真机证据（新 boot-trace.zip）

用户刷入 beta116 后反馈“问题依旧，直接进安卓系统”，回传 `/flash/boot-trace/` 解包结果：

- `boot-count=3`，三次均硬复位后回退 Android，启动头全部为：
  - 内核 `4.9.269 #1 SMP PREEMPT Sat Dec 26 23:32:59 CST 2026`（beta107 起同一 Image）；
  - `dtb_model=Tencent Aurora Box 4pro (CoreELEC NG)`；
  - `hdmichecksum=0x85f30000`（HDMI EDID 有效，三次一致）；
  - `boot_status=` 空、`kodi_FAILED=no`、`reset_hard=no`、`reset_soft=no`、`early_pstore=none`；
  - `/storage` 从 boot-1 的 12 files 增到 boot-2 116 / boot-3 124，说明不是旧存储的 tar 升级现场，而是新 `Generic.img.gz` 首启后连续复位。
- 各次日志最后位置：
  - boot-1：头写到 `up=9.58s`，无 M1；`dmesg-1.log` 尾部是 DHD `dhd_bus_register failed err=-1` 重试；
  - boot-2：头 `up=9.36s`，M1 `up=11.92s`，仅一条 `kodi_alive=0 crashes=0 memfree=3424`（11.95s），随后无日志；
  - boot-3：头写到 `up=8.55s`，无 M1；`dmesg-3.log` 尾部是 DHD 开始读 `/usr/lib/firmware/brcm/pcie/config.txt`。
- 三次 `dmesg-N.log` 都是 boot-trace 启动时抓的 **tail 300 行早期快照**，不是复位前实时尾部；因此只能说明复位/重启窗口落在 8.5~12s 附近，不能据此把根因锁定到 DHD。
- `early_pstore=none` **不可作为“无 panic”结论**：CoreELEC 不会自动挂载 pstore 文件系统，旧 `capture_pstore` 读取的 `/sys/fs/pstore` 只是空目录；即使内核 panic 已写入 ramoops，也看不到。
- 内核配置 `CONFIG_PANIC_TIMEOUT=5`：若在 9~12s 发生 panic，5 秒后自动硬复位，与“最后一条日志后 5 秒左右重启”的时间窗吻合，但不能仅凭时间认定是 panic。

## 2. 时间线对比：beta105 可启动，beta107 起持续失败

- beta105（内核 `Dec 26 19:01`）在 R265 的旧 boot-trace 中连续 4 次到达 M1/M2/M3，且 `hdmichecksum=0x85f30000` 有效，证明该机在有效 HDMI EDID 下可以正常进桌面。
- beta107（R261/R262）首次出现约 9s 启动循环；beta109 定位到 DHD 101 源码默认 `-DDHD_FW_COREDUMP` → `DUMP_MEMFILE_BUGON` → `BUG_ON(1)`，R265 已在 `ap6xxx-aml` 的 PCIe 构建中 filter-out `-DDHD_FW_COREDUMP`；beta110 起 `dhdpci.ko` 三危险字符串为 0，beta110~116 同一哈希 `06bc2202…6ffbae`。
- beta113 已回退 ALSA 用户态到 1.2.11；beta114~116 只改虚拟环绕插件/菜单/自检，未改内核、DTB、`dhdpci.ko`、Kodi、libasound 版本。
- 因此 beta116 的失败与虚拟环绕无关；且 R265 的 DHD BUG_ON 修复后，beta110~116 在现有 trace 中仍没有一次明确到达桌面的记录（beta112 唯一 `vout=576cvbs`/无 EDID 的 boot-2 不是当前带 EDID 的启动路径）。

### beta107 相对 beta105 还有一个被忽略的内核态行为改动：R261 修好了 smp-affinity

`projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/coreelec/smp-affinity.sh`：

- beta105 及以前脚本的路径是 `/proc/irq/N/<action>/smp_affinity`（$SMP 变量甚至未定义），`[ -f ... ]` 永远不成立，**实际没有写入任何 IRQ 亲和性**，等价 no-op；所以 beta105 的启动良好记录是在没有 IRQ 亲和改写的前提下取得的。
- R261（beta106/beta107 生效）把遍历改为 `dirname "$action"` 取 `/proc/irq/N/smp_affinity`，脚本**第一次真正生效**，会写 `dhdpcie:*`→CPU1、`hdmi_aocec*`/`eth0`/`ir-meson`/`vdec-0`→CPU2、`vdec-1`/`pre_di`/`xhci-hcd:usb1`/`afifo0`→CPU3。
- 该服务单元 `smp-affinity.service` 的依赖是 `After=graphical.target`、`Before=kodi.service`，`WantedBy=kodi.service`：即 **boot-trace 的 multi-user.target 即将完成 → graphical.target → smp-affinity.service → kodi.service** 的启动顺序点，正好落在 M1 之后 / Kodi 拉起前的约 9~13s 窗口。
- 因缺 pstore/实时尾部日志，目前不能断言 smp-affinity 就是唯一根因；但它是 beta107 与“唯一已知可启动基线 beta105”之间唯一仍在生效的内核态行为差异，且当前所有失败窗口都经过它，优先级高于已剔除了 `DHD_FW_COREDUMP` 的 DHD 路径。

## 3. R273 代码改动

1. **默认关闭 smp-affinity 的 IRQ 亲和改写**（恢复 beta105 实际行为，风险最低）
   - `smp-affinity.sh` 保留 R261 的路径修复与全部 IRQ 映射，但新增配置闸门：
     - 默认 `SMP_AFFINITY_ENABLE=no`，脚本直接 `exit 0`，不写任何 `smp_affinity`；
     - 需受控 A/B 时：`echo 'SMP_AFFINITY_ENABLE=yes' > /storage/.config/smp-affinity.conf` 后重启或 `systemctl restart smp-affinity.service`。
   - 影响：仅撤销“CPU1 专供 WiFi”隔离优化，不改变 WiFi 驱动/固件/NVRAM/DPC 参数/其他任何启动服务；如恢复进桌面，即可确认根因并再决定是否改成只绑安全 IRQ 或永不启用。
2. **修复 pstore 取证**：`boot-trace.sh` 在复制前判断并执行 `mount -t pstore pstore /sys/fs/pstore`，把挂载状态/空目录结果写入 `early_pstore=`；同时保留 `/proc/last_kmsg` 非空时复制。下一次真机 trace 的 `pstore-<n>/` 才可能包含上一轮 panic 的 `dmesg-ramoops-*` / `console-ramoops-*`。
3. **实时尾部日志**：启动前 60 秒循环检测 `dmesg` 新增行，追加写入 `/flash/boot-trace/live-<n>.log` 并对单文件 fsync（不每秒全局 sync，避免压 U 盘 I/O）；这样复位前最后几行内核日志不再随内存丢失。
4. **早抓上一轮日志**：在本次 Kodi 拉起前把 `/storage/.kodi/temp/kodi.log`、`kodi_crash.log`、`wifi-selfheal.log` 尾 2000 行复制为 `prev-kodi-<n>.log` 等，避免 Kodi 覆盖日志后丢失上一轮启动现场。
5. **启动头/M1 先落盘**：把 `MILESTONE M1` 与首次 `initial kodi_alive=...` 移到全局 `sync` 之前，避免 sync 慢时复位吞掉 M1；前 30 秒采样间隔改为 1 秒（后恢复 3 秒），保持 180 秒有界取证与进桌面收尾不变。
6. **门禁**：`scripts/smoke-test-dune` 新增 R273 断言（smp-affinity 默认关闭闸门在第一条 assign_irq 前、boot-trace 挂载 pstore/prev/live/fsync/1s 采样存在）。

## 4. 验证记录

- `sh -n`：`smp-affinity.sh`、`boot-trace.sh` 通过。
- 本机全量门禁结果见 `docs/fix/R273_checks_push_log.md`。
- 真机预期（待 WB 构建 beta117 回执后回填）：
  - 若启动恢复：beta117 能进 Kodi 主界面，`/flash/boot-trace/boot-N.log` 出现 M1/M2/M3，`/storage/.config/smp-affinity.conf` 不存在即默认未改写 IRQ；
  - 若仍失败：把新的 `/flash/boot-trace/` 全量回传，重点看 `early_pstore=` 是否出现 `mounted-now` 与 `pstore-<n>/` 内容、`live-<n>.log` 最后新增行、`prev-kodi-<n>.log` 是否有 Kodi 启动记录，据此再锁定 DHD/HDMI/其它驱动。

## 5. 边界

- 本机无真机、无 aarch64 构建树、无串口，上述根因判断中 smp-affinity 为最高优先级嫌疑，尚未经真机证实；本轮修复与取证已同时落地，不依赖单一假设。
- 默认关闭 smp-affinity 后 WiFi 仍由 `dhdpci.conf`（`allow_delay_fwdl=1 dhd_dpc_prio=0`）+ `wifi-selfheal` 维持；CPU 隔离优化失效可能导致此前 R251 的 WiFi soft lockup 风险回归（该风险只在长时间高码率播放/WiFi 高负载出现），如真机确认启动恢复，后续再评估改为安全的按 IRQ 逐个验签或延迟到桌面后再绑定。
