# BETA122 WB 专属处理回执（R281 kodi-waitonnetwork 超时退出码修复 + 增量编译发布）

> 版本：`1.0.1R1beta122`（分支 `coreelec-21-cpm`，远端合并 HEAD `0c33da5f15`，WB 提交后 HEAD 见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2027-01-01
> 对应交接：`docs/wb-followup-R281.md`、`docs/fix/R281_kodi_waitonnetwork_timeout_failed.md`、`docs/fix/BETA121_WB_BUILD_RECEIPT.md`

## 一、本轮范围（R281，相对 beta121）

拉取 GitHub 远端新增提交 `0c33da5f15`（fix(R281)），按交接单升版 `1.0.1R1beta122` 做增量编译并发布。

| 项 | 内容 |
|---|---|
| 真机依据（beta121） | beta121 真机只读采集发现 `kodi-waitonnetwork.service loaded failed failed Wait on network`，为 `systemctl --failed` 唯一项，并触发 `dune-selftest` 的 failed unit 告警。上游 ConnMan 1.44 的 `connmand-wait-online` 超时返回 110（`-ETIMEDOUT`），而项目级 unit 只写 `SuccessExitStatus=1`，因此开机 10 秒内网络未就绪时该单元必被 systemd 标 failed。 |
| R281 单元修复 | `projects/Amlogic-ce/packages/mediacenter/kodi/system.d/kodi-waitonnetwork.service`：`SuccessExitStatus=1` → `SuccessExitStatus=1 110`（附 `[R281]` 注释）。110 属设计内超时兜底，按成功处理；D-Bus/参数错误等其它异常退出码仍保留失败状态便于定位。`Environment=WAIT_NETWORK_TIME=3` 兜底、`EnvironmentFile=/storage/.cache/coreelec/network_wait`、`ExecStart=/usr/sbin/connmand-wait-online --timeout=${WAIT_NETWORK_TIME}` 完全不变。由 `package.mk` 的 `enable_service kodi-waitonnetwork.service` 安装到镜像 `/usr/lib/systemd/system/`。 |
| 门禁同步（远端已提交） | `scripts/smoke-test-dune` R152 单元断言补 `SuccessExitStatus=1 110`，新增 R281 专项门禁（退出码列表同时含 1 与 110、ExecStart/WAIT_NETWORK_TIME、R281 文档存在）。 |
| 范围约束 | 不改 `kodi.service`、`kodi-autostart.service`、`kodi.target`、`kodi.sh`/`kodi.conf`、`90-alsa-restore.rules`、虚拟环绕插件/脚本、内核/DHD/DTB、`packages/` 通用副本与 Amlogic-ne 副本、`dune-selftest.sh`（保持 v6.12）。 |
| 版本同步 | `options` 升 `DUNE_RELEASE_TAG=1.0.1R1beta122`；新增 `release-notes-1.0.1R1beta122`（R281 段 + beta121 及以下历史归档）；`scripts/smoke-test-dune` 当前版本断言同步，保留历史 release-notes 引用与历史文档名；README 当前版本行与回执指向更新。 |

## 二、重要口径

- 内核仍为 Amlogic **4.9.269**；Kodi 内置补丁 **34 个**（无新增补丁）；设备内核补丁 13 个、media_modules-aml 2 个；`CONFIG_DEBUG_ATOMIC_SLEEP=y`、`CONFIG_PANIC_TIMEOUT=5` 保留。
- 镜像内 `kodi-waitonnetwork.service` 为 1,184 B，SHA256 `611828cf89f22427fd1e3ef4a42cb7d404baf9a0cb23c21a42892739447aa9a0`，唯一 `SuccessExitStatus=1 110`。
- `kodi.bin` 相对 beta121 大小仍为 29,535,504 B，全文件仅 **6 字节**差异且全部落在内嵌构建时间戳（beta121 `20270101090114` → beta122 新构建时间戳），功能字节完全一致，无 C/C++ 源码改动。
- `vsurround.so` `d9bd88a0…`、`vsurround-ctl.sh` `8b6b438b…`、`vsurround.conf.sample` `85924c6d…`、`dune-control/default.py` `d0ce3962…`、`kodi.service` `bab21039…`、`dune-selftest.sh` v6.12 `d4650154…`、`90-alsa-restore.rules` `79febb58…`、`kodi.conf` `a59af3b7…`、`kodi.sh` `1f7c5370…`、`libasound.so.2.0.0` `473f5dda…`、`Image.lzo` `bfd1bc46…`、`dtb.img` `6dd0e3a0…` 与 beta121 完全一致；唯一 103 `dhdpci.ko`（`d18b81e6…`）不变；`smp-affinity.sh` 默认关闭与 `boot-trace.sh` 取证脚本保留。
- 对外更新日志为用户视角，不写编译/测试/补丁内部词；beta122 真机验收未执行，不冒充完成。

## 三、主机验证与 WB 增量编译执行记录

- 日志目录（WB 工作区相对路径）：`cache/beta122-build-20270101/`（`smoke_pre.log`、`smoke_sync.log`、`compile_check_pre.log`、`release.log`、`mkimage.log`、`image_checks.log`、`gates_summary.log`、构建后 16 项门禁日志）。
- 构建前门禁：`smoke` `PASS=501 FAIL=0 SKIP=29`（远端已含 R281 门禁）；`compile_check` 34 补丁零 fuzz、48/48。
- 版本同步后：`smoke` `PASS=493 FAIL=0 SKIP=33`（beta122 产物未生成，8 项镜像级判据合理 SKIP）。
- `scripts/image release`：exit 0（13m34s；unit 归属 kodi 包触发 Kodi 重装，但无 C 源码改动）；`scripts/image mkimage`：exit 0（1m07s）。
- **镜像内必检（`image_checks.log`，34 项 ALL PASS）**：
  - `/etc/os-release` `VERSION="1.0.1R1beta122"`、`/etc/release-notes` 首行为 beta122，含 R281、R280 与 v6.12 口径。
  - 镜像 `/usr/lib/systemd/system/kodi-waitonnetwork.service` 含 `[R281]`，唯一有效 `SuccessExitStatus=1 110`，保留 `Environment=WAIT_NETWORK_TIME=3`、`EnvironmentFile=/storage/.cache/coreelec/network_wait` 与 `ExecStart=/usr/sbin/connmand-wait-online --timeout=${WAIT_NETWORK_TIME}`，无旧单行 `SuccessExitStatus=1`；tar 内 `target/SYSTEM`（SquashFS）解包核验该 unit 与构建树 SHA256 一致。
  - `kodi.bin` 仅内嵌构建时间戳 6 字节变化且与构建产物一致；`vsurround.so`、VS 脚本、样例、selftest v6.12、`kodi.service`、`dune-control/default.py`、R280 两项清理全部防回归通过。
  - **整个 SYSTEM 仅 1 份 `dhdpci.ko`**，路径 `usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko`，3,009,968 B，SHA256 `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`，版本串 `103.20.56.42`；tar 内解包核验一致。
  - `AML-AUGESOUND.conf` 0 处 `vsurround`；`tar` 内 `target/SYSTEM.md5`（`b7ca49ee3bc44d7aa53b16dbf97ab07b`）、`target/KERNEL.md5`（`b7a048134ad6ec16886fd108dae4db15`）流式 md5 校验一致。

## 四、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/compile_check_all.sh` | 34 内置补丁零 fuzz、48/48 通过（rc=0） |
| `python3 -m py_compile` / `python3 tools/dune-control-r272/test_vsurround_menu.py` | 通过 / 通过 |
| `packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` | `vsurround host tests: all PASS` |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0 |
| `scripts/smoke-test-dune` | PASS=501 FAIL=0 SKIP=29（含 R152 补强与 R281 专项门禁） |
| `scripts/lint.sh -v` / `scripts/verify-kdk --strict` | FAIL=0 SKIP=0；errors=0 warnings=0 muted=0 |
| `scripts/verify-skin-clean.py` / `scripts/skin_button_contract.py` | PASS / PASS（78 checks） |
| `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过 |
| `scripts/ci-local.sh` / `scripts/audit-extra-scope.sh` | FAIL=0 SKIP=0 |
| `scripts/check-r219-dtb.py --selftest` | OK（dtc 1.4.5 / 1.7.0） |
| `git diff --check` / 仓库 `.orig/.rej` 扫描（排除 `build.*`） | rc=0 / 0 项 |

`gates_summary.log` 汇总：`GATES FAILS=0`。

## 五、发布产物与站点上线回填（2027-01-01）

| 文件 | 大小（B） | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta122.tar` | 274,329,600 | `5d05c3b277678b3121893a6b42b6f97d2a61860849e9234ff9df6d22d1e64b42` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta122-Generic.img.gz` | 250,560,277 | `69fcd81bdfbcd9748d7e2ea8358c5f13340444ed0d64ab3525bea92da1e7a7b7` |
| 镜像内 `kodi-waitonnetwork.service`（R281） | 1,184 | `611828cf89f22427fd1e3ef4a42cb7d404baf9a0cb23c21a42892739447aa9a0` |
| 镜像内 `kodi.bin`（仅时间戳变化） | 29,535,504 | `6e51ae35d52559d073c0c4607faa1894133ae116099656d277451c0bc13df0c3` |
| 镜像内 `dhdpci.ko`（103.20.56.42，唯一） | 3,009,968 | `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67` |
| 镜像内 `dune-selftest.sh` / 站点 `dune-selftest.txt`（v6.12） | 211,129 | `d46501544f3cd262e7df598bda998e6df44b64667d6472` |

- 站点（WB 工作区相对路径）`firmware-site`：发布页、对外更新日志 `DuneHD-ProVision4K-更新日志.md`（新增 beta122 用户视角章节、beta121 标历史版本）、真机回归矩阵（新增第 46 条 R281 验收）、`log-paths.html`、独立自检脚本 `dune-selftest.txt` 同步 beta122 / v6.12；beta121 旧包撤下（404），beta112 仍标注已撤下勿用。
- 线上校验：发布页、日志路径页、`dune-selftest.txt` 与 beta122 双包 HTTP 200，beta121 旧包 HTTP 404；线上首页显示 `1.0.1R1beta122`。

## 六、当前遇到的问题与后续如何处理（延续 R280 / R281）

1. **beta122 真机验收未执行（最高优先级）**：beta121 真机已确认开机进桌面、启动提示清理生效，但 R281 的 `SuccessExitStatus=1 110` 修复尚未在真机冷启动后复验，不得冒充完成。按回归矩阵第 46 条与 `docs/wb-followup-R281.md` 验证：`systemctl --failed --no-pager` 为空；`systemctl status kodi-waitonnetwork.service --no-pager` 非 failed（超时 `status=110/ETIMEDOUT` 可接受，网络及时就绪 `status=0/SUCCESS`）；`journalctl -b -u kodi-waitonnetwork.service --no-pager` 无新参数/路径错误且 `WAIT_NETWORK_TIME` 仍来自 `/storage/.cache/coreelec/network_wait`（默认 10）；`dune-selftest.sh --no-bundle` 无 `systemd failed 单元` 告警、`FAIL=0 WARN=0`。
2. **顺带补测 beta120/beta121 未执行的动态项**：播放 `emby://play/15044.iso`（《双子杀手》UHD ISO）≥10 秒后切换虚拟环绕或 `systemctl restart kodi.service`，确认 4–8 秒完成无 `stop-sigterm timed out`/`SIGKILL`（R277）；开启虚拟环绕后 PCM `S16_LE 2ch 48000 RUNNING`、maps 含插件、standard 新预设生效（R279）；当前 beta121 真机 `vsurround: off (enable=0)`，测试后按需恢复 `enable=0`。
3. **beta121 启动 M1→M2 偏慢待归因**：beta121 真机 `M1=23.38s / M2=25.34s` 较 beta119（16.57s）偏慢，尚未归因。后续若复测仍偏慢，先取启动 journal 时间线再定改动，不要为此盲改 unit。
4. **103 模块已知副作用与 WiFi 长播风险（有意取舍）**：首载重试自愈链、133 行版本符号告警 + 1 次 `__local_bh_enable_ip` WARNING、`dhd_tcpack_suppress_set` 重复打印属无源码的 103 基线，selftest v6.12 仅在确认运行态 103 时有界 info 归类；`smp-affinity.sh` 默认关闭保留，需观察长播/高负载下 R251 WiFi soft lockup 风险是否回归。根治路径为独立驱动移植课题（以 101 同树源码修复 `dhdpcie_download_code_file` 后硬复位），非本轮范围。
5. **异常回退**：默认启动异常按 R268/R273/R274 回传 `dmesg`/`kodi.log`/`/flash/boot-trace/`；虚拟环绕异常菜单关闭或 SSH `vsurround-ctl.sh off --restart`。beta112 已撤下勿用，beta113 为稳定回退版。

## 七、真机验收清单（刷入 beta122 后逐项回填）

1. **R281 失败单元清零**：冷启动后 `systemctl --failed --no-pager` 为空；`systemctl status kodi-waitonnetwork.service --no-pager` 非 failed；`journalctl -b -u kodi-waitonnetwork.service --no-pager` 无参数/路径错误，`WAIT_NETWORK_TIME` 仍来自 `/storage/.cache/coreelec/network_wait`（默认 10）。
2. **自检与健康**：`sh /usr/lib/coreelec/dune-selftest.sh --no-bundle` 无 `systemd failed 单元` 告警，`FAIL=0 WARN=0`；`[PASS] 内核日志错误扫描`、`[PASS] R274 DHD 启动优先回退`；无 `kodi_crash.log`，`systemctl --failed` 为空。
3. **R280 启动提示无退化**：`ls -l /dev/snd/controlC*` 正常且开机音量恢复生效；`/proc/$(pidof kodi.bin)/cmdline` 含 `--audio-backend=alsa`，journal 无 `KODI_AE_SINK env variable is deprecated` 与 `90-alsa-restore.rules NAME=` 告警。
4. **R277/R279 动态补测**：UHD ISO 播放 ≥10 秒后切换虚拟环绕/重启 Kodi，4–8 秒完成无 SIGKILL；`vsurround-ctl.sh status` 为 `standard width=2.00 ambience=0.70 bass_mono_hz=180 decor_delay_ms=14.0 gain=0.90`，PCM `S16_LE 2ch 48000 RUNNING` 且 maps 含插件；测试后按需恢复 `enable=0`。
5. **启动与 DHD/WiFi**：连续冷启动/重启 3 次进入主界面，`/flash/boot-trace/boot-<n>.log` 有 M1/M2/M3 与 `DESKTOP REACHED`；`dmesg | grep 'Dongle Host Driver, version' | tail -1` 为 `103.20.56.42`；`lsmod | grep dhdpci` 驻留；`wlan0` 可扫描/连接；`wifi-selfheal.log` 无 FAIL。
6. **边界**：回归矩阵第 46、45、44、43、42、41、40、39、38、37、36、35、34、33 条逐项通过，未测项标明未执行；103 已知基线不得当成新故障。
