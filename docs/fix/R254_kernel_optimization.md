# R254：Amlogic 4.9.269 内核稳定安全回填、热路径与网络默认参数优化（beta101）

## 1. 目标与基线

- 目标内核：Amlogic 4.9 `projects/Amlogic-ce/packages/linux/package.mk` 固定的 `avdvplus/linux-amlogic` commit `fb3ddc33631576a725322e2fd53aff03f4f626b8`（Makefile 4.9.269，源码包 SHA256 `9ebee293970dbfc02b3c0739ab343ffff51c98b5f698756d08e3cc15565c78fd`）。
- 上游维护基线：Linux 4.9 LTS 最终版本 4.9.337（2023-01 停止维护）。从 kernel.org 抓取 4.9.269→4.9.337 的 68 个增量补丁共 115,098 行 diff，并从 `gregkh/linux` 的 `linux-4.9.y` 取得 3,805 个稳定提交的完整元数据。
- 设备实际启用的安全相关配置：Bluetooth（含 BR/EDR/LE、L2CAP/SCO）、AF_UNIX/AF_PACKET/IPv4/IPv6/网络核心/netfilter conntrack/ipset、ext4（根分区）、UDF（蓝光/ISO 挂载）、CIFS（SMB 共享）、overlayfs、procfs、mm、BPF syscall、ALSA 核心/PCM OSS/seq/timer/line6/bcd2000、DVB core/dmxdev、USB xHCI/hub/gadget（f_fs/rndis/u_ether）、loop 等。
- 设备未启用、不纳入本次回填的子系统：NTFS_FS、F2FS_FS、nf_tables、nf_queue、tcindex 等；相关稳定提交不进入补丁，避免引入未编译验证的死代码。

## 2. 为什么不直接整包升级到 4.9.337

把 4.9.269→4.9.337 的全部 68 个增量补丁按顺序直接打到 vendor 树，除大量行号 offset 外，共有 47 个文件产生 `.rej`，集中在 vendor 已改写的 `arch/arm64/kernel/*`、`kernel/sched`、`fs/f2fs`、`drivers/android/binder`、`drivers/char/random`、`net/xfrm`、`include/net` 等。这些冲突需要逐文件做三方合并，且必须在板卡上回归启动、显示、解码、WiFi、Bluetooth、存储，在无法真机启动验证的前提下直接硬合并风险不可控。

因此本轮采用可审计的精挑回填：

- 只取设备实际编译/运行路径上的上游稳定修复；
- 先在干净 4.9.269 源码上串行 `git apply` 验证零 fuzz；与 4.9.269 基线上下文不一致但价值高的 7 个提交按 4.9.269 代码逐行适配，保留原有逻辑与注释；
- 回填集合保持自洽：例如 AF_UNIX `1f02ba8b5b4` 拆分 inflight 注册并导出 `unix_gc_lock` 作为 `a805a7bd946`（GC/MSG_PEEK）前置；`88c0f7f57db` 使 `get_cred/put_cred` 容忍 NULL 作为 `09818f629ba` 前置；`214c6842` 作为 ext4 xattr UAF 修复前置。

## 3. 回填内容

### 3.1 安全与稳定性补丁

新增 `projects/Amlogic-ce/devices/Amlogic-ng/patches/linux/linux-12-r254-stable-security-backports.patch`：

- 228 个文件，+2534/-1102 行；
- 304 个上游稳定提交：297 个零 fuzz 应用到 4.9.269 基线，7 个按 4.9.269 基线适配（`88c0f7f5`、`09818f62`、`a805a7bd`、`25eb77cc`、`b6ef4bc3`、`308c6d0e`、`0588b12c`）；
- 完整 SHA/标题/应用方式见 `docs/fix/R254_upstream_backports.tsv`。

按子系统文件统计：USB 24、ALSA 23、IPv4 22、头文件 18、ext4 16、IPv6 16、Bluetooth 13、netfilter 10、mm 9、CIFS 9、网络核心 9、UDF 7、其他 fs 7、内核通用 6、mac80211 6、AF_UNIX 6、其他 net 5、procfs 5、其他 drivers 5、DVB 3、BPF 3、其他 6。

重点问题域：

- **Bluetooth**：L2CAP/SCO/HCI 多项 UAF、u8 溢出、未初始化内存读取、超长名/信息泄露、mgmt 越界；
- **AF_UNIX / AF_PACKET / TCP/IP**：GC vs MSG_PEEK 竞态（CVE-2021-0920 同类）、SO_PEERCRED 竞态、AF_PACKET 越界读、IPv6 options 泄漏、netfilter conntrack IRC/SIP 校验、ipset 超大 kvmalloc、TCP 重传/cwnd/notsent_lowat 修复；
- **文件系统**：ext4 xattr/rename/内联数据 UAF、extent 信息泄露与错误恢复、UDF 越界写/预分配、CIFS 符号链接溢出/double-free/内存泄漏、overlayfs 负 dentry、procfs `/proc/$pid/attr` 写入校验、kernfs UAF；
- **内存管理**：`mm/rmap` anon_vma 双释放（CVE-2022-42703）、page_frag_alloc 内存破坏、PFNMAP TLB flush、zap_details swap 处理、slub 去激活 TID；
- **BPF / 内核核心**：BPF 程序计费溢出与 realloc 计费、unpriv BPF 默认关闭 Kconfig、ptrace/信号/工作队列/内核线程/性能事件修复；
- **ALSA / DVB**：PCM OSS 负数尺寸、seq/timer/mixer UAF、line6 栈溢出、bcd2000 UAF；dvb-core/dmxdev double-free/UAF、dvb_net 信息泄露；
- **USB**：xhci/hub/gadget 内存安全、rndis 尺寸校验与响应锁、端点 0 越界、u_ether 空指针；
- **loop / mac80211**：loop 配置溢出、mac80211 EAPOL/CCMP/扫描/信道切换 UAF。

未包含的已知缺口：arm64 Spectre-BHB 系列（需连带改写 `cpu_errata`/entry 汇编与 KVM 向量布局，vendor 树差异大，需单独排期）；4.9.337 之后（EOL 后）主线新 CVE 未回填。

### 3.2 热路径优化：debug_lockup 中断开关改 static key

新增 `projects/Amlogic-ce/devices/Amlogic-ng/patches/linux/linux-13-r254-irq-debug-static-key.patch`（4 个文件，+35/-6 行）：

- 现状：`CONFIG_AMLOGIC_DEBUG_LOCKUP=y` 时，`arch/arm64/include/asm/irqflags.h` 引入 `irqflags_debug_arm64.h`，每个 `arch_local_irq_save()`、`arch_local_irq_enable()`、`arch_local_irq_restore()` 都直接调用 `irq_trace_start()/irq_trace_stop()`。而 `irq_check_en` 是 `core_param`，默认 0；两个函数进入后才判断 `!irq_check_en` 返回，因此默认关闭调试时仍对所有自旋锁/关中断临界区付出 out-of-line 函数调用与内存加载。
- 改动：定义 `DEFINE_STATIC_KEY_FALSE(irq_check_enabled)`，新增 inline 包装 `aml_irq_trace_start/stop`，先 `static_branch_unlikely()`（默认编译为 NOP），仅在开启时调用原跟踪函数；arm64/arm 两个 irqflags 头文件统一替换；`debug_lockup_init()` 按 `irq_check_en` 初始值同步 key，debugfs 修改 `irq_check_en` 的 `*_write()` 也同步 `static_branch_enable/disable()`；`irq_check_enabled` 以 `EXPORT_SYMBOL_GPL` 导出，避免 inline 到可加载模块后出现未解析符号（本地 `make modules` 实跑捕获并修复）。
- 效果：默认启动下中断标志操作不再进入 `irq_trace_start/stop`；把 `irq_check_en` 通过 debugfs 或启动参数设为 1 时，原 `IRQ____ERR` 与中断禁用栈跟踪行为保持不变，不丢诊断能力。
- 行为边界：`isr_check_en`（默认 1，硬中断时长/占比统计）与 `sirq_in/out_hook` 未改，`IRQRatio___ERR`/`SIRQLong___ERR` 日志口径保持。

### 3.3 配置与默认网络参数

`projects/Amlogic-ce/devices/Amlogic-ng/linux/linux.aarch64.conf`：

| 配置 | 改前 | 改后 | 理由 |
| --- | --- | --- | --- |
| `CONFIG_BPF_UNPRIV_DEFAULT_OFF` | 未定义（默认 0） | `=y` | `unprivileged_bpf_disabled` 默认 2，减少 4.9 旧 eBPF 攻击面；root 仍可用 BPF 并可写 sysctl 调整 |
| `CONFIG_SLAB_FREELIST_RANDOM` | 未设置 | `=y` | SLUB freelist 随机化，提高堆利用难度 |
| `CONFIG_DEVKMEM` | `=y` | 禁用 | 删除废弃 `/dev/kmem` 内核内存读写入口 |
| `CONFIG_STRICT_DEVMEM` | 未设置 | `=y` | `/dev/mem` 限制为设备映射，不允许读写 RAM；`IO_STRICT_DEVMEM` 保持关闭以免影响设备寄存器访问 |
| `CONFIG_SCHEDSTATS` | `=y` | 禁用 | 去掉调度器统计计数热路径开销，生产不需要 |
| `CONFIG_DEBUG_ATOMIC_SLEEP` | `=y` | 禁用 | 去掉 `might_sleep` 等原子上下文调试检查开销（WB beta103 修正：实际回退为 `=y`，因 `dhdpci.ko` 需 `__might_sleep` 符号，见 `BETA103_WB_BUILD_RECEIPT.md`） |
| `CONFIG_DEFAULT_BBR` / `DEFAULT_TCP_CONG` | cubic | bbr | 默认 TCP 拥塞控制改为 BBR，配合 fq 队列改善高码率流媒体在丢包/抖动链路上的吞吐稳定性 |

`projects/Amlogic-ce/packages/linux/sysctl.d/`：

- `qdisc.conf`：`net.core.default_qdisc = fq`（原 `fq_codel`），满足 BBR pacing 要求；
- `network.conf`：保留 `net.ipv4.tcp_no_metrics_save=1`，新增 `net.ipv4.tcp_congestion_control=bbr`、`net.ipv4.tcp_slow_start_after_idle=0`（避免长连接空闲后慢启动拖慢起播）。

可逆性：配置项与 sysctl 文件均为独立小改动；若真机发现 BBR 与特定 5GHz 环境不匹配，可先执行 `sysctl -w net.ipv4.tcp_congestion_control=cubic` 并恢复 `qdisc.conf`/`network.conf` 两个文件验证，无需回退内核补丁。

## 4. 验证

- 补丁应用：`linux-12`、`linux-13` 在干净 4.9.269 源码上以 `patch -p1 --dry-run --fuzz=0 --batch` 独立验证均 rc=0、无 `.rej/.orig`；并在已按 CoreELEC 顺序套用现有设备/平台补丁（3 个历史补丁因 vendor 树上下文差异需默认 fuzz，属既有状态）的树上追加应用两补丁零 fuzz 通过并成功用于本地内核编译。
- 配置校验：将改后的 `linux.aarch64.conf` 拷贝到已打补丁的源码树执行 `make ARCH=arm64 oldconfig`，`CONFIG_BPF_UNPRIV_DEFAULT_OFF=y`、`CONFIG_SLAB_FREELIST_RANDOM=y`、`CONFIG_STRICT_DEVMEM=y`、`CONFIG_DEVKMEM`/`CONFIG_SCHEDSTATS` 关闭（`CONFIG_DEBUG_ATOMIC_SLEEP` 经 WB beta103 修正保留 `=y`，以导出 `__might_sleep` 供 `dhdpci.ko` 使用）、`CONFIG_DEFAULT_BBR=y` 与 `CONFIG_DEFAULT_TCP_CONG="bbr"` 均保留，无配置项被丢弃。
- 本地 aarch64 交叉编译：在已按 CoreELEC 顺序叠加现有补丁与 `linux-12`/`linux-13` 的 4.9.269 源码树上复制改后配置，执行 `make ARCH=arm64 oldconfig`（确认上述全部配置保留）与 `make ARCH=arm64 CROSS_COMPILE=/tmp/crossbin/aarch64-linux-gnu- -j4 Image modules`，rc=0（866 个 `.ko` 全部生成；首次 `make modules` 曾报 `irq_check_enabled` 未定义，补 `EXPORT_SYMBOL_GPL` 后第二轮全量 modules 通过）；产物 `arch/arm64/boot/Image` 30,863,368 字节，SHA256 `b57c76c60ee5ec114c5e44ef4c5255d3cfac6d0c87bf2f68e33a19a41254db6b`，`vmlinux` 37M（SHA256 `14b884ec6c3c6b44fbdc0ad8382277e17e395f12726f078b5c7420050bbd69a3`）。`mm/slub.o`、`kernel/bpf/core.o`、`kernel/bpf/syscall.o`、`kernel/sysctl.o`、`net/core/sock.o`、`net/unix/af_unix.o`、`net/unix/scm.o`、`drivers/amlogic/debug/debug_lockup.o`、`fs/ext4/xattr.o`、`fs/udf/namei.o`、`fs/cifs/link.o` 均编译通过；两段构建日志合计 47 条 warning 全部位于未改动的 Amlogic 厂商驱动（cpufreq/media/lcd/led/phy 等），改动文件无新增 warning/error；KASAN/UBSAN 未开启（遵循配置）。工具链版本为 `aarch64-linux-gnu-gcc (Ubuntu 11.4.0-1ubuntu1~22.04.4) 11.4.0`，与 WB 正式工具链不同，仅用于本地编译/链接验证；正式 WB 构建与真机验收见 `docs/wb-followup-R254.md`。

## 5. 风险与回滚

- BBR/fq 是默认策略变化，真机 Wi-Fi 5GHz 下需验证起播、长时间连续剧播放、SSH 交互与 Emby 扫描吞吐；异常时可用 sysctl 临时切回 cubic/fq_codel，确认后再决定是否回退默认配置。
- `CONFIG_STRICT_DEVMEM=y` 只限制 `/dev/mem` 对 RAM 的直接映射，保留设备 IO 映射；本仓库脚本未检索到 `/dev/mem`、`/dev/kmem` 用法，但若原厂闭源工具（如画质校准）依赖 `/dev/mem` 访问 RAM 会失败，真机验收需重点看 DV/AI PQ 配置是否正常。
- `unprivileged_bpf_disabled=2` 下普通用户直接调用 `bpf()` 返回 `-EPERM`；CoreELEC 服务以 root 运行具备 `CAP_SYS_ADMIN` 不受影响，如第三方工具以非 root 使用 BPF 可按需 `sysctl -w kernel.unprivileged_bpf_disabled=0` 并记录原因。
- 回滚到 beta100 内核：从 `projects/Amlogic-ce/devices/Amlogic-ng/patches/linux/` 删除 `linux-12-r254-stable-security-backports.patch` 与 `linux-13-r254-irq-debug-static-key.patch`，还原 `linux.aarch64.conf` 与 `projects/Amlogic-ce/packages/linux/sysctl.d/{network.conf,qdisc.conf}`；版本/文档/门禁按 R253 beta100 提交 `5b2bc29044`/`a6167ebb61` 恢复。
- 本地验证边界：本机 2 核 4GB 沙箱上使用 gcc 11.4 aarch64 交叉工具链编译验证（与 WB 生产工具链版本不同），没有真实板卡启动、WiFi 吞吐与 DV 播放验证；真机由 WB 构建后按交接单执行。