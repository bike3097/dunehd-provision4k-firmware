# R265：beta109 启动约 9 秒无限重启 / 回退安卓根因与修复

## 1. 真机证据（boot-trace.zip）

- `boot-count=9`：
  - boot-1～4：内核 `4.9.269 #1 SMP PREEMPT Sat Dec 26 19:01:00 CST 2026`（beta105 构建），均到达 MILESTONE M1/M2/M3，boot-3/4 `boot_status=OK`。
  - boot-5～9：内核 `4.9.269 #1 SMP PREEMPT Sat Dec 26 23:32:59 CST 2026`（beta107/beta109 构建），每份只写完启动头 9 行，约 `up=9.0~10.1s` 停止；无 M1、无 `kodi_alive`。boot-6～9 时间戳重置为 `2024-02-27T17:26:09Z`，属硬复位而非 userspace 退出。
- beta105 头到 M1 约 0.18s；DHD 驱动在 9.86s 开始加载。beta109 崩溃窗口落在 DHD 初始化阶段。
- beta109 镜像内 `boot-trace.sh`、`wifi-selfheal.sh`、`smp-affinity.sh`、`dhdpci.conf`、`config.txt` 与源码一致；内核/DTB initramfs cmdline 与 beta105 无实质差异。
- 首个差异出现在 beta107/R261：删除 103.20.56.42 预编译 `dhdpci.ko`，改用 CoreELEC `ap6xxx-aml` c952e407 源码同树构建 `101.10.591.33.20`。

## 2. 根因：c952e407 源码默认开启 `DHD_FW_COREDUMP`，把 WiFi 异常变成内核 `BUG_ON(1)`

1. `bcmdhd.101.10.591.x/Makefile` 在 `CONFIG_CFG80211` 非空时无条件追加：

   ```make
   DHDCFLAGS += -DDHD_LOG_DUMP -DDHD_FW_COREDUMP
   ```

   但并未追加 `-DDHD_COREDUMP`。
2. `dhd_linux.c` 据此把 `memdump_enabled` 初始化为 `DUMP_MEMFILE_BUGON`：

   ```c
   #ifdef DHD_FW_COREDUMP
   #ifdef DHD_COREDUMP
       dhd->pub.memdump_enabled = DUMP_MEMFILE;
   #else
       dhd->pub.memdump_enabled = DUMP_MEMFILE_BUGON;
   #endif
   #endif
   ```

3. `DUMP_MEMFILE_BUGON` 下的 PCIe 链路/FW hang 路径直接执行 `BUG_ON(1)`：

   ```c
   #ifdef DHD_FW_COREDUMP
   if (dhdp->memdump_enabled == DUMP_MEMFILE_BUGON &&
       (dhdp->hang_reason == HANG_REASON_PCIE_LINK_DOWN_RC_DETECT ||
        dhdp->hang_reason == HANG_REASON_PCIE_LINK_DOWN_EP_DETECT)) {
       DHD_ERROR(("BUG_ON for pcie link down memdump_enabled:%d\n", ...));
       BUG_ON(1);
   }
   #endif
   ```

   同一源码还有 firmware trap / sysdump 的 `BUG_ON(1)` 路径。
4. 二进制核对：
   - beta109 实际 `dhdpci.ko`（SHA256 `408e6532790cfaae20dfe2e6c0144f4a586dab90a97cde569ff7f737970c7ba9`，4,432,432 B）版本串 `101.10.591.33.20 (20230725-3)(gdbe2bd9)`，含未裁剪符号与 `%s[dhd] %s: scheduling mem dump..`、`Force BUG_ON` 等 `DHD_FW_COREDUMP` 专有字符串。
   - beta105 的 103.20.56.42 预编译模块（SHA256 `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`）与 101.10.591.118.81 预编译模块均**不含** `scheduling mem dump` 字符串，未编译 `DHD_FW_COREDUMP`，不会走上述 panic 路径。
5. 其他已知 101 源码差异（`osl_spin_unlock` 调 `_raw_spin_unlock_irqrestore`，不再触发 103 的 `__local_bh_enable_ip` WARNING）是降噪改进，应保留；新增的 panic 化路径才是 beta107+ 独有启动回归。

## 3. 源码修复（beta110 / R265）

1. `projects/Amlogic-ce/packages/linux-drivers/amlogic/ap6xxx-aml/patches/001-R265-disable-dhd-fw-coredump-bugon.patch`
   - 在 PCIe 构建中过滤 `-DDHD_FW_COREDUMP`：`DHDCFLAGS := $(filter-out -DDHD_FW_COREDUMP,$(DHDCFLAGS))`。
   - 保留 `-DDHD_LOG_DUMP` 与 `DHD_LOG_DUMP` 日志，WiFi 初始化失败只记录错误，不再 `BUG_ON` / panic / 重启。
   - 补丁已对 c952e407 源码 `patch -p1 --dry-run` 通过（零 fuzz）。
2. `boot-trace.sh` 增加 pstore 早抓取：
   - 启动头写入后立即把 `/sys/fs/pstore`（ramoops）与 `/var/lib/systemd/pstore` 复制到 `/flash/boot-trace/pstore-<boot#>/` 与 `pstore-systemd-<boot#>/`。
   - beta109 在 M1 前硬复位导致普通 dmesg 全丢；后续任意内核 panic/硬复位可在下一次启动直接取到上一轮 `console-ramoops`/`dmesg-ramoops`，不再依赖串口。
3. `dune-selftest.sh` v6.9：
   - 修正 R261 overlay 检查：不再以“文件存在”为 FAIL（`ap6xxx-aml` 本就安装到 kernel overlay 路径），改为 `modinfo -F version` 读取版本，仅 `103.*` 判 FAIL，源码构建 101 判 PASS；mock 根缺模块时跳过运行时项。
4. 版本升至 `1.0.1R1beta110`，新增 `release-notes-1.0.1R1beta110`。

## 4. 应急恢复包（已离线生成，用于当前已刷 beta109 无法进系统的设备）

- 文件：`Dune-HD-Pro-Vision-4K_1.0.1R1beta109-hotfix1.tar`（246 MB 级；具体大小与 SHA256 见交付记录）。
- 基于官网 beta109 tar 原样重打包，仅替换 `target/SYSTEM` 与 `SYSTEM.md5`，其余文件逐项不变：
  - `/usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko` 换回 beta105 已知可启动的 `103.20.56.42` 预编译模块（SHA256 `d18b81e6...`），确保先恢复进系统。
  - `boot-trace.sh` 合入 R265 pstore 早抓取。
  - SYSTEM squashfs 由 LZO 改为 gzip（内核 `CONFIG_SQUASHFS_ZLIB=y`），block size 512K，文件内容/权限/符号链接/属主逐项核对。
- 该恢复包会重新出现 103 模块的版本符号提醒与 `__local_bh_enable_ip` WARNING，仅用于救砖恢复；最终 0 警告版本以 WB 构建的 beta110 为准。

## 5. 验收分层

- 已完成（本机）：
  - 补丁对 c952e407 源码 dry-run 通过。
  - 恢复包 squashfs 回读校验：boot-trace 含 3 处 `capture_pstore`，模块 SHA256 为 103，`/etc/release` 为 beta109；tar 文件清单与 beta109 逐项一致，SYSTEM.md5 已更新。
  - Shell 语法、仓库 smoke/lint 门禁（见 `R265_checks_push_log.md`）。
- 待完成（WB / 真机）：
  - WB 重编 `ap6xxx-aml` 并确认新 `dhdpci.ko` 不再含 `scheduling mem dump` / `Force BUG_ON` 字符串、版本仍为 101.10.591.33.20。
  - 真机验证 beta110 进桌面、WiFi 是否正常、`/flash/boot-trace/pstore-*/` 是否在异常时生成有效 ramoops 日志。