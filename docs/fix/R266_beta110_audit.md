# beta110（R265/R266）独立代码审计与镜像核对

日期：2026-12-27
范围：`coreelec-21-cpm` `358e894afe`、`docs/fix/BETA110_WB_BUILD_RECEIPT.md` 与官网 `1.0.1R1beta110` tar 包。

## 一、结论

- **原 beta109「启动约 9 秒无限重启 / 回退安卓」的直接根因已从 beta110 的 `dhdpci.ko` 中移除**：新模块为 4.9.269 同树 101.10.591.33.20，`DHD_FW_COREDUMP` 的 panic 路径（`scheduling mem dump` / `Force BUG_ON` / `BUG_ON for pcie link down`）在三类字符串与符号表中均不存在；模块 `module_layout` CRC `0x95a37546` 与镜像内其它模块一致、vermagic 为 `4.9.269 SMP preempt mod_unload modversions aarch64`。
- **静态审计未发现 beta110 必然触发重启进安卓的新缺陷**；但不能替代真机验证：回执明确 beta110 尚未真机刷入，仍需首次启动观察是否进桌面及 `boot-trace` 的 M1/M2/M3。
- **R266 无 `index.bdmv` 蓝光 ISO 修复真实编入 beta110 镜像**：`kodi.bin` 含两条新日志串；`libudfread.so.3.0.0` 含 ASCII 大小写不敏感回退机器码；`boot-trace.sh` 的 pstore 抓取、`dune-selftest.sh` v6.9 与 DTB 哈希均核对一致。

## 二、beta110 镜像核对

| 项目 | 实测值 / 结论 |
|---|---|
| tar SHA256 | `699f6ed831bc14235c1d5a27ff7e46a64821be211be9a4f7fdd0bfacc5af27f8`（与回执一致） |
| SYSTEM MD5 | `2009bf8ca70a554e377aed8837e2adb4` |
| KERNEL MD5 | `b7a048134ad6ec16886fd108dae4db15` |
| DTB | `dtb.img` 与 `sc2_s905x4_tencent_aurora4pro.dtb` 均为 `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`（87972 B，未变） |
| `dhdpci.ko` | 仅此一份 overlay：`/usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko`，SHA256 `06bc220258b74b317a1bf2c470fcff3ceb90844d1e1ee6f8d30fdf8ebe6ffbae`（4,401,968 B） |
| `kodi.bin` | SHA256 `0b1e1a920e4029a8abc552b092cf8c5b9281592e610825ca6e3587ca7ae74e56`，含 `DVDFactoryInputStream: BDMV/index.bdmv missing, using BDMV/PLAYLIST layout` 与 `falling back to largest BDMV/STREAM m2ts` |
| `libudfread.so.3.0.0` | SHA256 `da329291d3733e026d8ea4b51045abfa1ba76d38828ec7ec5e1b7da70f33204f`，ARM32 反汇编含大小写折叠比较（`sub #0x41` / `add #0x20`） |
| `boot-trace.sh` | SHA256 `bd93049e41ae7674c86199f8bcf52547a542bade4afff5e581b3150d949ce63a`，含 `capture_pstore` 调用（`/sys/fs/pstore`、`/var/lib/systemd/pstore`），`sh -n` 通过 |
| `dune-selftest.sh` | SHA256 `1550e78c32091af9083c7bc0fcee4452f28f20b6324fe274b012666ea948a927`，`SELFTEST_VER="6.9"`，`sh -n` 通过；DHD overlay 用 `modinfo -F version` 判 103.*，R262 续播显隐用精确 XML `<visible>` 行匹配 |
| `os-release` / `release-notes` | `VERSION="1.0.1R1beta110"`；release-notes 首行 beta110 |

## 三、重启进安卓风险复核（dhdpci.ko）

- `strings` 检索 `scheduling mem dump`、`Force BUG_ON`、`BUG_ON for pcie link down`、`Consecutive hang`、`Invalid AXI version`、`assertion "` 均为 0 条；符号表不存在 `dhd_axi_error_dump`、`dhd_schedule_memdump`。
- 对应源码路径：R265 在 `ap6xxx-aml` Makefile 对 `CONFIG_BCMDHD_PCIE` 过滤 `-DDHD_FW_COREDUMP`；`DUMP_MEMFILE_BUGON` / `memdump` / debug-UART / AXI-error 的 `BUG_ON(1)` 均未编入。
- 剩余可定位的 `BUG_ON(1)`：仅 `dhd_cto_recovery_handler()` 的 `if (!dhd)` 防御分支（`BCMPCIE` CTO 恢复工作项，调度时 handle 恒为有效 dhd 指针，正常与挂死路径均不可达）；`osl_assert()` 的 `BUG()` 因 `BCMDBG_ASSERT` 未启用未编入。未发现新的必触发 panic 路径。
- 模块 ABI：vermagic `4.9.269 SMP preempt mod_unload modversions aarch64`，`module_layout` CRC `0x95a37546`，与镜像内 `mali_kbase.ko`、`842.ko` 一致；不是 103 预编译模块。
- 其他可能回退安卓的因素：KERNEL/DTB 与之前可用版本一致且 MD5/SHA256 对上；`boot-trace.sh` 在 M1 前抓 pstore，若再硬复位可在 `/flash/boot-trace/pstore-*` 留下上一轮现场。

**判定**：按镜像与源码静态证据，beta110 不会因原来的 `DHD_FW_COREDUMP`/`DUMP_MEMFILE_BUGON` 路径约 9 秒重启进安卓；最终以真机首次刷入验证为准。

## 四、R266 补丁审计与本次修复

1. **发现并修复补丁 134 头部重复**：`kodi-134-r266-bluray-iso-without-index.patch` 在 `+++ b/...` 后重复了一组 `---`/`+++` 头；GNU patch 容忍但补丁格式不规范。已清理为单组头，并在 `tools/emby-r146/compile_check_all.sh` 增加「`+++` 后紧跟重复 `---` 头」门禁。
2. **修复标准 DVD ISO 探测时的误报 ERROR 日志**：原补丁用 `XFILE::CDirectory::GetDirectory()` 探测 `BDMV/PLAYLIST/` 与 `BDMV/STREAM/`，目录不存在时 `CDirectory` 会打 `LOGERROR`；标准 DVD ISO（无 BDMV）播放会额外产生两条 ERROR 噪声。改为直接调用 Kodi 21.3 已有的 `XFILE::CUDFDirectory::GetDirectory()`（UDF 实现在内部静默返回 false），不再污染 `kodi.log`。
   - 说明：beta110 已发布镜像内仍是 `CDirectory` 版本（功能可播放，仅 DVD 探测有 ERROR 噪声）；本节改动为源码修复，需下次 WB 构建才进入镜像。
3. **验证补丁运行时假设**：Kodi 21.3 `CUDFDirectory::GetDirectory()` 用 `CFileItem(filename)` 构造，`GetLabel()` 即文件名；`m_dwSize` 在该函数内由 `udfread_file_size()` 填入。故 `FindLargestUdfFile()` 的后缀匹配与最大 m2ts 选择成立。
4. **文档与门禁同步**：README Kodi 补丁序列补上 `134`（共 33 个）；`compile_check_all.sh` 的「三十二」文案与 smoke 断言同步为「三十三」；smoke 新增 P134 直读 `CUDFDirectory`、补丁头无重复断言。

## 五、本轮本地验证

- 在干净 Kodi 权威基线 tar 上按顺序 `patch -p1 --fuzz=0 --batch` 应用 33 个内置补丁：`applied=33 fail=0 rej=0`。
- `scripts/smoke-test-dune`（无构建镜像环境）：`PASS=372 FAIL=0 SKIP=113`（113 条镜像级判据因本机无 build 产物跳过）。
- `scripts/lint.sh -v`：`FAIL=0 SKIP=1`（仅 aarch64 交叉 ASan 工具链未安装跳过）；Python/Shell/C/ASan+UBSan/kdk 均通过，kdk `errors=0 warnings=0 muted=0`。
- `tools/kodi-r243/test_volume_curve.py`：通过。
- 未能本地执行：WB 的完整 aarch64/armhf 交叉编译与真机播放（本机无 build 目录/工具链，且无 4Pro 真机）；需 WB 重建与真机回填。
## 六、WiFi 专项复核（BCM43752A2 / AP6275P，PCIe 14e4:449d）

### 6.1 beta110 镜像内核驱动与配置链路

- `dhdpci.ko`：仍为 101 源码 c952e407 与 4.9.269 同树构建，模块版本 `101.10.591.33.20 (20230725-3)(gdbe2bd9)`；PCIE alias `pci:v000014E4d*sv*sd*bc02sc80i*` 保留，可由 udev 按设备匹配加载。
- R251 防锁死三项均已在镜像中：
  1. `dhdpci.conf` 唯一 options 行：`firmware_path=/usr/lib/firmware/brcm/pcie/ nvram_path=/usr/lib/firmware/brcm/pcie/ allow_delay_fwdl=1 dhd_dpc_prio=0`；模块 `.modinfo` 含 `parmtype=allow_delay_fwdl:int`、`parmtype=dhd_dpc_prio:int`，符号表含 `dhd_dpc_thread`、`dhd_dpc_kill`，确认编译进 kthread 分支。
  2. `pcie/config.txt`：`ccode=CN`、`regrev=0`、`country_list=CN:CN/0`、`43752 2 nvram_ap6275p.txt`，末尾为 `dpc_cpucore=1`、`l1ss=0`、`aspm=0`。101 源码 `dhd_config.c` 能解析这三项，`dhd_set_bus_params()` 调用 `dhd_bus_aspm_enable_rc_ep(FALSE)` / `dhd_bus_l1ss_enable_rc_ep(FALSE)`；`dhd_dpc_thread` 用 `dpc_cpucore=1` 绑定 CPU1；`DHD_CONTROL_PCIE_ASPM_WIFI_TURNON` 未在 Makefile 定义，不存在 `dhd_open` 再把 ASPM 打开的问题。
  3. `smp-affinity.sh`：`dhdpcie:*` → CPU1，`hdmi_aocec*/eth0/ir-meson/vdec-0` → CPU2，`vdec-1/pre_di/xhci-hcd:usb1/afifo0` → CPU3；`smp-affinity.service` 在 `kodi.service` 之前执行，镜像脚本与仓库一致。
- 固件与 NVRAM：`kernel-overlays-setup` 挂载 `/usr/lib/kernel-overlays/base/lib/firmware` 到 `/usr/lib/firmware`；`fw_bcm43752a2_pcie_ag.bin`（980757 B）、`clm_bcm43752a2_pcie_ag.blob`（32053 B）、`nvram_ap6275p.txt`（7458 B）、`config.txt`（498 B）均在位。101 源码按 chip name 组装 `fw_bcm43752a2_pcie_ag.bin` / `clm_bcm43752a2_pcie_ag.blob`，按 `nv_by_chip` 选择 `nvram_ap6275p.txt`（`chip=0xaae8, chiprev=2`）。
- 自愈：`wifi-selfheal.service` 已启用，脚本先做一次 `/dev/wifi_power` 预防性硬复位（需 `/dev/wifi_power` 存在），再等待 15s 检查 `wlan0`；假 MAC（`00:90:4c:*`）落入 5 级复位阶梯，真 MAC 走 `ip link set wlan0 up` 触发延迟固件加载。

### 6.2 对照 hotfix2 日志（v6.8，仅作过渡态参考）

- hotfix2 的 `dhdpci.ko` 是 103 预编译模块，dmesg 有 272 行 `disagrees about version of symbol`、`KERNEL_VERSION = 4.9.255` 和 1 次 `__local_bh_enable_ip` WARNING；最终 `Firmware up: MAC=10:2c:6b:fd:fa:0e`、`Register interface [wlan0]`、`wl_run_escan` 扫描均正常。`lsmod` 有 `dhdpci` 驻留。
- `wlan0` 当时 `operstate=dormant`、无 IPv4；新镜像 `/storage` 尚未配置/连接 AP，没有发现驱动侧关联失败证据。换言之，hotfix2 的 WiFi 问题是 **103 模块符号不匹配 + 未连接 AP**，不是固件/NVRAM 缺失。
- beta110 已改为同树 101 模块；上述 272 行版本不匹配与 `KERNEL_VERSION=4.9.255` 在镜像/源码层面都不会再出现（101 模块 vermagic 与 `module_layout` CRC 已对齐）。

### 6.3 本次查到并修掉的小问题（源码，待下次 WB 重编进入镜像）

- `wifi-power-cycle.py` 在等待 `BCM 14e4:449d` 重新枚举超时时原来打印 `WARN` 仍返回 0，调用方会误记为 OK；已改为返回 3，与文件头退出码说明一致。
- `wifi-selfheal.sh` 两处日志降噪/纠偏：`allow_delay_fwdl=NA` 注明模块参数权限为 0 不可读、不代表失败；`ip link up` 后已注册但无新增 `Firmware up` 行时改为说明接口已注册、无需额外日志，不再让日志看起来像失败。
- 未改动任何 WiFi 驱动/固件/配置行为；beta110 已发布镜像仍是旧脚本，需 WB 重编才带入日志/返回码修正。

### 6.4 WiFi 结论与未验证边界

- **静态结论**：beta110 的 WiFi 驱动、固件、NVRAM、国家码、DPC 线程化、L1SS/ASPM 关闭、CPU1 亲和性、自愈服务链路完整，没有发现会让 WiFi 起不来或必然触发此前 soft lockup 的硬缺陷。
- **仍未验证**：beta110 尚未真机复测；无法从镜像静态确认 AP 连接、WPA 认证、DHCP 获取 IPv4、吞吐与长播稳定性。真机复测时请保存 `dmesg | grep -i dhd`、`wifi-selfheal.log`，并确认：
  - `dmesg | grep -c 'disagrees about version of symbol'` = 0，`WARNING: CPU` / `__local_bh_enable_ip` / `Call trace` = 0；
  - `wlan0` 为真实 MAC `10:2c:6b:*`；`dmesg` 出现 `Firmware up`、`Register interface [wlan0]`、`Country code: CN`；
  - `dmesg` 出现 `dhd_dpc_thread: set dpc_cpucore 1` / `EP already disabled`（或等价 L1SS/ASPM disabled 日志）；
  - `ip addr show wlan0` 获取到 IPv4、可访问网关，再长播高码率片源验证 SSH/CEC/解码不卡死。
