# BETA118 WB 专属处理回执（R274 beta117 启动循环应急修复：恢复 103 dhdpci.ko、剔除 101 模块、自检 v6.11 + 增量编译发布）

> 版本：`1.0.1R1beta118`（分支 `coreelec-21-cpm`，远端合并 HEAD `74ef4d41ad`，WB 提交后 HEAD 见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2026-12-31
> 对应交接：`docs/wb-followup-R274.md`、`docs/fix/R274_beta117_bootloop_dhd101_firmware_download.md`、`docs/fix/R274_checks_push_log.md`、`docs/fix/BETA117_WB_BUILD_RECEIPT.md`

## 一、本轮范围（R274，相对 beta117）

拉取远端最新提交 `74ef4d41ad`（R274），按交接单升版 `1.0.1R1beta118` 做增量编译并发布。

| 项 | 内容 |
|---|---|
| 真机依据 | beta117 新 `boot-trace.zip`：`live-1.log` 停在 DHD 101 `dhdpcie_download_code_file Using SINGLE image (size 980757)`，`live-2.log` 停在 `config.txt (498 bytes) open success`；`early_pstore=pstore_fs=mounted; /sys/fs/pstore empty`（R273 pstore 挂载生效但无 panic 记录）；R273 关闭 smp-affinity 后仍复现；同一内核下 beta105/hotfix2 的 103.20.56.42 模块可进桌面（hotfix2 实测 M3=29.91s） |
| R274 恢复 103 overlay | `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko` 恢复为提交 `f9b5a252ff` 的 103.20.56.42 预编译模块：3,009,968 B，SHA256 `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`，版本串 `103.20.56.42(20260506-3)(ab62e2f)`，vermagic `4.9.269 SMP preempt mod_unload modversions aarch64` |
| R274 剔除 101 模块 | `projects/Amlogic-ce/packages/linux-drivers/amlogic/ap6xxx-aml/package.mk` 的 `makeinstall_target()` 在 `DEVICE=Amlogic-ng` 时 `rm -f ${INSTALL}/$(get_full_module_dir)/${PKG_NAME}/dhdpci.ko`，防止 101 源码模块再装入镜像；Amlogic-ne 用独立 package.mk 不受影响 |
| R274 自检 v6.11 | `packages/addons/script/dune-features/scripts/dune-selftest.sh` 升 `SELFTEST_VER="6.11"`：运行态识别 DHD 版本；仅 `103.20.56.42*` 时允许已知版本符号告警（<=400 行）与单次 `__local_bh_enable_ip` WARNING 做有界 info 归类，其它 WARNING/Oops/Call trace/panic/BUG 仍 FAIL；20s 节改判 overlay 必须为 103.20.56.42 已知可启动模块 |
| R274 门禁 | `scripts/smoke-test-dune` selftest 6.11 断言同步、R261 门禁改为 103 overlay 存在且 SHA256 匹配 + package.mk 剔除 101 逻辑、新增 R274 正负 mock 门禁（103 已知告警 FAIL=0；额外真实 WARNING 判 FAIL；101 残留判 FAIL） |
| 范围约束 | 仅同步 103 `dhdpci.ko` overlay 与 selftest v6.11 并升版重打包；内核 4.9.269、Image.lzo、DTB、Kodi、alsa-lib/alsa-utils 1.2.11、虚拟环绕插件/菜单、`smp-affinity.sh`、`boot-trace.sh` 均不变 |
| 版本同步 | `options` 升 `DUNE_RELEASE_TAG=1.0.1R1beta118`；新增 `release-notes-1.0.1R1beta118`（R274 段落 + beta117 及以下历史归档）；`scripts/smoke-test-dune` 33 处当前版本断言同步（保留 R274 历史注释与 `docs/fix/R274_beta117_bootloop_dhd101_firmware_download.md` 文档名）；README 当前版本、回执指向、自检版本（v6.11）更新 |

## 二、重要口径

- 内核仍为 Amlogic **4.9.269**；设备内核补丁 13 个、media_modules-aml 2 个、Kodi 内置补丁 **33 个**、901 个 `.ko` 模块；`CONFIG_DEBUG_ATOMIC_SLEEP=y`、`CONFIG_PANIC_TIMEOUT=5` 保留。
- 103 `dhdpci.ko` 是 **R261 前的已知可启动配置**（beta105/beta109-hotfix2 真机实测进桌面）：在 4.9.269 上会打印约 133~272 行 `disagrees about version of symbol` 并在 ISR 首次触发 1 次 `WARNING: CPU ... at __local_bh_enable_ip`（非致命）。这是为恢复进桌面的有意取舍，selftest v6.11 仅在运行态确认 103 时做有界归类，不掩盖其它崩溃信号。
- `Image.lzo` `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985`、`dtb.img` `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`、`kodi.bin` `231f2bf322d29f8bfca5b9dd589c80076e687d5104b4ae08854b342cc9ca26d4`、`libasound.so.2.0.0` `473f5dda53bea1956b4327a801f8ec702b0a8ef4fb0d1ab81868466e0d4c0a47`、`libasound_module_pcm_vsurround.so` `247888bf9e624b013f79d7447fcbd37c60f38656497fafc657d5de3aa20bf7b5`，均与 beta117 一致；`smp-affinity.sh` 默认关闭与 `boot-trace.sh` 取证脚本保留。
- 对外更新日志用户视角，不写编译/测试/补丁内部词；真机验收未执行，不冒充完成。

## 三、主机验证与 WB 增量编译执行记录

- 日志目录（WB 工作区相对路径）：`cache/beta118-build-20261231/`（`smoke_pre.log`、`compile_check_pre.log`、`release.log`、`mkimage.log`、`image_checks.log`、`gates_summary.log`、构建后 11 项门禁日志）。
- 构建前门禁：`sh -n` 由 smoke 内执行；`smoke` 初次因升版脚本漏写回 R274 门禁被保留的两行（`# R274:` 注释与 `for rel in (...)` 行）报 IndentationError → 从 `74ef4d41ad` 精确恢复后重跑 `PASS=488 FAIL=0 SKIP=33`；`compile_check` 48/48。非产物问题。
- `scripts/image release`：exit 0（1m22s），`filesystem` 下 103 `dhdpci.ko` 以 `cp -PR --remove-destination` 覆盖镜像内 101 模块；`scripts/image mkimage`：exit 0（1m12s）。未重编任何包。
- **镜像内必检（`cache/beta118-build-20261231/image_checks.log`，25 项 ALL PASS）**：
  - **镜像内整个 SYSTEM 仅 1 份 `dhdpci.ko`**，路径仅 `usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko`；大小 **3,009,968 B**，SHA256 `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`；`strings` 版本串为 `Dongle Host Driver, version 103.20.56.42(20260506-3)(ab62e2f)`，无 `101.10.591.33.20`。
  - `tar` 内 `target/SYSTEM`（SquashFS）解包核验同样仅 1 份 `dhdpci.ko`，`unsquashfs -cat` SHA256 与镜像一致 `d18b81e6…`。
  - `/etc/os-release` `VERSION="1.0.1R1beta118"`、`/etc/release-notes` 首行为 beta118；`/usr/lib/coreelec/dune-selftest.sh` `SELFTEST_VER="6.11"`，含 `DHD_FALLBACK_103`、`R274 DHD 启动优先回退`、`103.20.56.42`、`DHD_RUNTIME_VER`、20t 虚拟环绕核验；SHA256 `3175c546caaefa80e0683f4c6e837f1bd5331e534f62fde460e6b200b705f6da`。
  - `smp-affinity.sh` SHA256 `80316c5c16848b2f9de511f71863fd02ef6c760ff6aed2a7b0a47603b0e57fee`（默认关闭闸门保留）；`boot-trace.sh` SHA256 `11e17da2b3835306b12ccf6f87132f704094e818576ba3670a5ef41e46604679`（pstore/live/prev 取证保留）。
  - `libasound.so.2.0.0`、`vsurround.so`、`dtb.img`、`Image.lzo`、`kodi.bin` 与 beta117 完全一致（见第二节哈希）；`AML-AUGESOUND.conf` 0 处 `vsurround`。
  - `tar` 内 `target/SYSTEM.md5`（`36b0b2eb722d79d9ca3a2551167a948f`）、`target/KERNEL.md5`（`b7a048134ad6ec16886fd108dae4db15`）流式 md5 全量校验一致。
  - 说明：首次必检脚本把 SYSTEM 内部路径当作 tar 直存路径导致 1 项 FAIL，改为解出 `target/SYSTEM` 用 `unsquashfs -ll/-cat` 校验后 25 项全 PASS，非产物问题。

## 四、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/compile_check_all.sh` | 33 内置补丁零 fuzz、48/48 通过（rc=0） |
| `packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` | 全部 PASS |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0（以 `bash` 执行） |
| `scripts/smoke-test-dune` | PASS=496 FAIL=0 SKIP=29（含 R274 正负 mock 门禁） |
| `scripts/lint.sh -v` / `scripts/verify-kdk --strict` | FAIL=0 SKIP=0；errors=0 warnings=0 muted=0 |
| `scripts/verify-skin-clean.py` / `scripts/skin_button_contract.py` | PASS / PASS（78 checks） |
| `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过 |
| `scripts/ci-local.sh` / `scripts/audit-extra-scope.sh` | FAIL=0 SKIP=0 |
| `scripts/check-r219-dtb.py --selftest` | OK（dtc 1.4.5 / 1.7.0） |
| `git diff --check` / 仓库 `.orig/.rej` 扫描（排除 `build.*`） | rc=0 / 0 项 |

## 五、发布产物与站点上线回填（2026-12-31）

| 文件 | 大小（B） | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta118.tar` | 274,319,360 | `888ff4db59490348c049e684eb0c24fdc55dbfe0fcfcdcedcc318dba97175a80` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta118-Generic.img.gz` | 250,559,828 | `54d3f750f612d7f2359ebd5fa4c15329c71dff6780c296d600a0998fa7586dbf` |
| 镜像内 `dhdpci.ko`（103.20.56.42，唯一） | 3,009,968 | `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67` |
| 镜像内 `dune-selftest.sh` / 站点 `dune-selftest.txt`（v6.11） | — | `3175c546caaefa80e0683f4c6e837f1bd5331e534f62fde460e6b200b705f6da` |
| 镜像内 `Image.lzo` / `dtb.img` / `kodi.bin` / `libasound` / `vsurround.so` | — | 与 beta117 完全一致（见第二节） |

- 站点（WB 工作区相对路径）`firmware-site`：发布页、对外更新日志 `DuneHD-ProVision4K-更新日志.md`（新增 beta118 章节、beta117 标历史版本）、真机回归矩阵（新增第 42 条 R274 验收、第 12 条自检说明升 v6.11 + 新 SHA，HTML 矩阵面板同步 37–42 行）、`log-paths.html`、独立自检脚本 `dune-selftest.txt` 同步 beta118 / v6.11；beta117 旧包撤下（404），beta112 仍标注已撤下勿用。
- 线上校验：发布页、日志路径页、`dune-selftest.txt` 与 beta118 双包 HTTP 200，beta117 旧包 HTTP 404。

## 六、当前遇到的问题与后续如何处理（延续 R268 / R272 / R273 / R274）

1. **beta118 真机验收未执行（最高优先级）**：beta117 实时日志已把失败点钉在 DHD 101 固件下载阶段；本轮换回 103.20.56.42 是唯一有真机成功证据（beta105/hotfix2）的路径，但 beta118 尚未真机验证，不得冒充完成。刷入后按交接单第 42–47 行与回归矩阵第 42 条先验证冷启动 3 次均进桌面。
2. **若 beta118 仍启动循环**：回传整份 `/flash/boot-trace/`（含 `live-*.log`、`boot-*.log`、`dmesg-*.log`、`pstore-*`）与 `dmesg | grep -iE 'dhdpci|dhd|WARNING|Call trace|panic'`，并注明镜像内 `dhdpci.ko` 的 SHA256（应为 `d18b81e6…`）；若镜像内已非 103，说明打包/升级链路有覆盖问题，需核对 `kernel-overlays-setup` 与升级后 `/usr/lib/kernel-overlays/...` 实际文件。
3. **103 模块已知副作用（有意取舍）**：版本符号告警 133~272 行 + 单次 `__local_bh_enable_ip` WARNING；beta105/hotfix2 真机不重启、WiFi/播放正常。自检 v6.11 只在运行态确认 103 时归类为 info；若告警超过已知基线（mismatch=0/超过 400、WARNING>1、DHD 相关行异常）仍判 FAIL。后续若要把告警清零，需在启动故障闭环后单独修 101 源码模块固件下载路径再做真机 A/B，**不要在本版把 101 源码 `dhdpci.ko` 放回 kernel-overlays 或恢复 package.mk 安装**。
4. **WiFi 长播风险与 smp-affinity**：beta117 的 `smp-affinity.sh` 默认关闭保留；103 模块为旧版 WiFi 驱动，需观察长播/高负载下 R251 WiFi soft lockup 风险是否回归，以及是否评估受控 A/B（`/storage/.config/smp-affinity.conf` 写 `SMP_AFFINITY_ENABLE=yes`）。
5. **beta116 虚拟环绕条目未回填**：若 beta118 恢复进桌面，按回归矩阵第 40 条复验虚拟环绕默认 stock 安全、覆盖拒绝、菜单开关与三档预设、1/3..8 声道与透传；若 Kodi 实际输出 2.0 但 `guisettings.xml` 持久化为 `channels=2` 导致 R272 误拒绝，按 `docs/fix/R272_virtual_surround_ux_selftest.md` 撤销条件回传证据评估。
6. **异常回退**：虚拟环绕异常菜单关闭或 SSH `vsurround-ctl.sh off --restart`，或删除 `/storage/.config/vsurround-asound.conf` 后重启；默认启动异常按 R268/R273/R274 回传 `dmesg`/`kodi.log`/`/flash/boot-trace/`。beta112 已撤下勿用，beta113 为稳定回退版。

## 七、真机验收清单（刷入 beta118 后逐项回填）

1. **启动恢复（最高优先级）**：连续冷启动/重启 3 次均进入 CoreELEC 主界面，不再 10~13s 回退 Android；`/flash/boot-trace/boot-<n>.log` 出现 M1/M2/M3 与 `DESKTOP REACHED`；`systemctl --failed` 为空。
2. **DHD 版本与 WiFi**：`dmesg | grep 'Dongle Host Driver, version' | tail -1` 为 `103.20.56.42`；`lsmod | grep dhdpci` 驻留；`wlan0` 存在且 WiFi 列表可扫描/连接；`wifi-selfheal.log` 无 FAIL。
3. **自检 v6.11**：`sh /usr/lib/coreelec/dune-selftest.sh` → `FAIL=0`；`[PASS] R274 DHD 启动优先回退`；`R261 DHD 驱动匹配` 为 info（103 已知版本符号告警 + 单个 `__local_bh_enable_ip` WARNING）；无其它 WARNING/Oops/Call trace/panic。
4. **若仍失败**：回传完整 `/flash/boot-trace/`（含 `live-*.log`、`boot-*.log`、`dmesg-*.log`、`pstore-*`）与 `dmesg | grep -iE 'dhdpci|dhd|WARNING|Call trace|panic'`，并注明镜像内 `dhdpci.ko` 的 SHA256；同时说明是否改用过旧版恢复包。
5. **恢复后功能复验**：Kodi 音频/播放正常；按第 41、40 条复验开机取证项与虚拟环绕（默认 stock、覆盖拒绝、开关与三档预设、1/3..8 声道与透传）；按第 39 条复验启动稳定性。
6. **边界**：DHD 归零类检查需按 103 已知基线核对（`disagrees about version of symbol` 133~272 行、`WARNING: CPU` 仅 1 次 `__local_bh_enable_ip`），不得把已知基线当成新故障；蓝光/DVD ISO 起播正常；回归矩阵第 42、41、40、39、38、37、36、35、34、33 条全项通过，未测项标明未执行。
