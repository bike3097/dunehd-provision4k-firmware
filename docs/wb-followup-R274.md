# R274 beta117 仍启动循环（DHD 101 固件下载阶段硬复位）WB 构建交接

- 目标版本：建议 `1.0.1R1beta118`（beta117 已发布；本轮为启动故障应急修复）
- 分支：`coreelec-21-cpm`；基线提交 `ddeb58dfbd`（beta117 release）
- 真机依据：beta117 新 `boot-trace.zip`（2 次启动）显示 `live-1.log` 停在 DHD 101 `dhdpcie_download_code_file Using SINGLE image (size 980757)`，`live-2.log` 停在 `config.txt (498 bytes) open success`；R273 关闭 smp-affinity 后仍复现。同一内核下 beta105/hotfix2 的 103.20.56.42 模块可进桌面（hotfix2 实测 M3=29.91s）。

## 1. 改动清单（本次提交）

1. 恢复 `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko`
   - 来自提交 `f9b5a252ff` 的 103.20.56.42 预编译模块；
   - 3,009,968 B，SHA256 `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`；
   - 版本串 `103.20.56.42(20260506-3)(ab62e2f)`，vermagic `4.9.269 SMP preempt mod_unload modversions aarch64`。
2. `projects/Amlogic-ce/packages/linux-drivers/amlogic/ap6xxx-aml/package.mk`
   - `makeinstall_target()` 对 `DEVICE=Amlogic-ng` 删除 `${INSTALL}/$(get_full_module_dir)/${PKG_NAME}/dhdpci.ko`，确保 101 源码模块不再装入镜像；Amlogic-ne 用独立的 `devices/Amlogic-ne/.../ap6xxx-aml/package.mk`，不受影响。
3. `packages/addons/script/dune-features/scripts/dune-selftest.sh`
   - `SELFTEST_VER="6.11"`；运行态识别 DHD 版本；对 `103.20.56.42` 的已知版本符号告警（<=400 行）与单个 `__local_bh_enable_ip` WARNING 做有界归类（info，不计 FAIL），其它 WARNING/Oops/panic/BUG 仍 FAIL；20s 节要求 overlay 为 `103.20.56.42`。
4. `scripts/smoke-test-dune`
   - 更新 selftest 版本断言到 6.11；R261 门禁改为 103 overlay 存在且 SHA256 匹配、package.mk 剔除 101 模块；新增 R274 正负 mock 门禁。
5. 未改：内核 4.9.269、Image.lzo、DTB、Kodi、libasound/alsa-utils 1.2.11、vsurround 插件/菜单、`smp-affinity.sh`、`boot-trace.sh`。
6. 新增文档：`docs/fix/R274_beta117_bootloop_dhd101_firmware_download.md`、`docs/fix/R274_checks_push_log.md`、本交接单。

## 2. 构建前核对

1. 拉取 `coreelec-21-cpm` 最新提交。
2. 确认源码树中：
   - 上述 `dhdpci.ko` 存在且 `sha256sum` = `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`；
   - `ap6xxx-aml/package.mk` 含 R274 剔除段；
   - `dune-selftest.sh` 含 `SELFTEST_VER="6.11"` 与 `DHD_FALLBACK_103`。
3. 若 WB 采用增量构建：**必须同步该二进制到 `filesystem` 并重新打包 SYSTEM/tar/img.gz**；如果构建脚本只重编 `dune-features` 而不刷新设备 filesystem 中的 `dhdpci.ko`，需强制重新打包镜像。
4. 若 WB 全量/清理重建 `ap6xxx-aml`：确认其安装阶段按 R274 删除 101 `dhdpci.ko`，并且设备 filesystem 的 103 overlay 在最终 SYSTEM 中生效（见下节必检项）。

## 3. 构建产物必检项（beta118 回执逐项记录）

1. 解包 `target/SYSTEM`，确认 **整个镜像只有一份** `/usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko`：
   - 大小 `3009968` B，SHA256 `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`；
   - `modinfo -F version`（或 `strings`）为 `103.20.56.42`；
   - 不得出现 `101.10.591.33.20` 版本的 `dhdpci.ko`，不得再有第二份 `dhdpci.ko` 覆盖路径。
2. `/etc/os-release` 为 `1.0.1R1beta118`、`/etc/release-notes` 首行为 beta118；`/usr/lib/coreelec/dune-selftest.sh` 为 `SELFTEST_VER="6.11"`；记录 `dune-selftest.sh` SHA256。
3. 与 beta117 保持一致：`Image.lzo` `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985`、`dtb.img` `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`、`kodi.bin` `231f2bf322d29f8bfca5b9dd589c80076e687d5104b4ae08854b342cc9ca26d4`、`libasound.so.2.0.0` `473f5dda53bea1956b4327a801f8ec702b0a8ef4fb0d1ab81868466e0d4c0a47`、`libasound_module_pcm_vsurround.so` `247888bf9e624b013f79d7447fcbd37c60f38656497fafc657d5de3aa20bf7b5`（允许仅版本号/发布说明变化）。
4. 源码门禁：`sh scripts/smoke-test-dune`、`bash scripts/lint.sh -v` 全绿（记录 PASS/FAIL/SKIP 数值）；回执中记录 tar / img.gz / dhdpci.ko / dune-selftest.sh 的 SHA256。

## 4. 真机验收清单（beta118 刷入后回填）

1. 连续冷启动/重启 3 次：均进入 CoreELEC 主界面，不再 10~13s 回退 Android；`/flash/boot-trace/boot-<n>.log` 有 M1/M2/M3 与 `DESKTOP REACHED`。
2. `dmesg | grep 'Dongle Host Driver, version' | tail -1` 为 `103.20.56.42`；`lsmod | grep dhdpci`；`wlan0` 存在且 WiFi 列表可扫描/可连接；`wifi-selfheal.log` 无 FAIL。
3. 运行 `sh /usr/lib/coreelec/dune-selftest.sh`：`FAIL=0`；`R274 DHD 启动优先回退` PASS；`R261 DHD 驱动匹配` 提示 103 已知版本符号告警（info）/单个 `__local_bh_enable_ip` WARNING；无其它 WARNING/Oops/Call trace/panic。
4. 若仍然重启：回传完整 `/flash/boot-trace/`（含 `live-*.log`、`boot-*.log`、`dmesg-*.log`、`pstore-*`）与 `dmesg | grep -iE 'dhdpci|dhd|WARNING|Call trace|panic'` 输出，并注明镜像内 `dhdpci.ko` 的 SHA256。

## 5. 回执表格（WB 构建后填写）

| 文件 | 大小 | SHA256 |
| --- | --- | --- |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta118.tar` | 待填 | 待填 |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta118-Generic.img.gz` | 待填 | 待填 |
| 镜像内 `dhdpci.ko` | 3009968 | `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`（待构建复核） |
| 镜像内 `dune-selftest.sh`（v6.11） | 待填 | 待填 |

## 6. 回滚与边界

- 103 模块是 R261 前的已知可启动配置，会带来约 133~272 行符号版本告警与 1 次 `__local_bh_enable_ip` WARNING（非致命，beta105/hotfix2 已真机验证不重启）；这是为了先恢复进桌面的有意取舍。
- 不要在本版把 101 源码 `dhdpci.ko` 重新放入 `kernel-overlays` 或恢复 `package.mk` 安装；否则 beta117 固件下载阶段硬复位会复现。
- 本轮没有修改 `smp-affinity.sh` 的默认关闭状态和 `boot-trace.sh` 取证脚本，若 beta118 仍异常，继续用当前 `live-*.log`/`pstore-*` 取证。
