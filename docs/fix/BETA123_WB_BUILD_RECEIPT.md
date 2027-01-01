# BETA123 WB 专属处理回执（R282 AVChange job 退出卡死修复 + 增量编译发布）

> 版本：`1.0.1R1beta123`（分支 `coreelec-21-cpm`，远端合并 HEAD `d21741eaa2`，WB 提交后 HEAD 见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2027-01-01
> 对应交接：`docs/wb-followup-R282.md`、`docs/fix/R282_avchange_job_exit_hang.md`、`docs/fix/BETA122_WB_BUILD_RECEIPT.md`

## 一、本轮范围（R282，相对 beta122）

拉取 GitHub 远端新增提交 `d21741eaa2`（fix(R282)），按交接单升版 `1.0.1R1beta123` 做增量编译并发布。

| 项 | 内容 |
|---|---|
| 真机依据（beta122） | beta122 真机动态复测确认 R281、R279 通过，但 R277 复测仍失败：播放《双子杀手》2160p TrueHD UHD ISO（`emby://play/15044.iso`）约 8–9 秒后执行 `systemctl restart kodi.service`，systemd 仍等满 15 秒 `State 'stop-sigterm' timed out. Killing.` 后 SIGKILL，`Failed with result 'timeout'`。gdb 栈显示主线程停在 `CJobManager::CancelJobs()`，JobWorker 停在 `CVideoPlayer::SetAVChange()` 提交的 `CLambdaJob` 内 `sleep_for(timeout)`（默认 15 秒），该 lambda 不可取消。 |
| R282 补丁（远端已提交） | 新增第 35 个 Kodi 补丁 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-136-r282-avchange-job-exit-hang.patch`：`xbmc/utils/JobManager.h/.cpp` 新增 `m_cancelRequested` 原子标志与 `IsCancelling()`（构造/`Restart()` 清零，`CancelJobs()` 入口置 true）；`xbmc/cores/VideoPlayer/VideoPlayer.cpp` 将 `SetAVChange` 定时任务的单次 `sleep_for(timeout)` / `sleep_for(2s)` 改为 100ms 分片等待 `waitFor()`，发现 `IsCancelling()` 或 AVChange generation 变化立即返回。C++ 源码改动，重编 `kodi.bin`。 |
| 门禁同步（远端已提交） | `tools/emby-r146/compile_check_all.sh` 新增 `P_R282`、补丁总数 34→35、零 fuzz 应用与 `--patch "$P_R282"` 真实交叉编译检查（当前序列 `101.50→…→134→135→136→dovi-cmv40`）；`scripts/smoke-test-dune` 全部补丁计数断言 34→35 并新增 R282 专项门禁；`tools/kodi-r243/test_volume_curve.py` 计数文案 34→35；README 补丁序列表已同步为 136 R282 共 35 个。 |
| 范围约束 | 不改 R277 `BdCloseWorker` 补丁、`kodi.service`（保留 `TimeoutStopSec=15` 兜底）、`kodi-waitonnetwork.service`（R281）、`dune-control/default.py`、`vsurround-ctl.sh`、R280 两项启动日志清理、103 `dhdpci.ko` overlay、内核 4.9.269、Image.lzo、DTB、ALSA 1.2.11、虚拟环绕插件与默认 stock 配置、`dune-selftest.sh`（保持 v6.12）。 |
| 版本同步（WB） | `options` 升 `DUNE_RELEASE_TAG=1.0.1R1beta123`；新增 `release-notes-1.0.1R1beta123`（R282 段 + beta122 及以下历史归档）；`scripts/smoke-test-dune` 当前版本断言同步，保留历史 release-notes 引用与历史文档名；README 当前版本行与回执指向更新。 |

## 二、重要口径

- 内核仍为 Amlogic **4.9.269**；Kodi 内置补丁 **35 个**（新增 R282 第 136 号）；设备内核补丁 13 个、media_modules-aml 2 个；`CONFIG_DEBUG_ATOMIC_SLEEP=y`、`CONFIG_PANIC_TIMEOUT=5` 保留。
- 镜像内 `kodi.bin` 29,535,504 B，SHA256 `e74dc357509320345241079bc855cecb017a2645d56ba6dd36bf06025eaaf227`（相对 beta122 `6e51ae35…` 已真实重编，含 R282 可取消等待逻辑）。
- `kodi-waitonnetwork.service` `611828cf…`、`vsurround.so` `d9bd88a0…`、`vsurround-ctl.sh` `8b6b438b…`、`vsurround.conf.sample` `85924c6d…`、`dune-control/default.py` `d0ce3962…`、`kodi.service` `bab21039…`、`dune-selftest.sh` v6.12 `d4650154…`、`90-alsa-restore.rules` `79febb58…`、`kodi.conf` `a59af3b7…`、`kodi.sh` `1f7c5370…`、`libasound.so.2.0.0` `473f5dda…`、`Image.lzo` `bfd1bc46…`、`dtb.img` `6dd0e3a0…` 与 beta122 完全一致；唯一 103 `dhdpci.ko`（`d18b81e6…`）不变；`smp-affinity.sh` 默认关闭与 `boot-trace.sh` 取证脚本保留。
- 对外更新日志为用户视角，不写编译/测试/补丁内部词；beta123 真机验收未执行，不冒充完成。

## 三、主机验证与 WB 增量编译执行记录

- 日志目录（WB 工作区相对路径）：`cache/beta123-build-20270101/`（`smoke_pre.log`、`smoke_sync.log`、`compile_check_pre.log`、`release.log`、`mkimage.log`、`image_checks.log`、`gates_summary.log`、构建后 16 项门禁日志）。
- 构建前门禁：`smoke` `PASS=502 FAIL=0 SKIP=29`（远端已含 R282 门禁）；`compile_check` 35 补丁零 fuzz、含 `VideoPlayer.cpp`/`JobManager.cpp` 真实交叉编译。
- 版本同步后：`smoke` `PASS=494 FAIL=0 SKIP=33`（beta123 产物未生成，镜像级判据合理 SKIP）。
- `scripts/image release`：exit 0（12m45s；第 35 个 Kodi C++ 补丁触发 Kodi 完整重编）；`scripts/image mkimage`：exit 0（1m27s）。
- **镜像内必检（`image_checks.log`，38 项 ALL PASS）**：
  - `/etc/os-release` `VERSION="1.0.1R1beta123"`、`/etc/release-notes` 首行为 beta123，含 R282、R281、R280 与 R277+R278+R279、v6.12 口径。
  - Kodi 内置补丁 35 个且 `kodi-136-r282-avchange-job-exit-hang.patch` 在 `kodi-135-r277-...` 之后、`kodi-dovi-cmv40-compat.patch` 之前；构建树 `VideoPlayer.cpp` 含 `[R282]`、`IsCancelling()`、`std::min(remaining, 100ms)` 且无单次 `sleep_for(std::chrono::seconds(timeout));` / `sleep_for(2s);`；`JobManager.h/.cpp` 含 `m_cancelRequested` 与 `IsCancelling()` 置位/清零；`compile_check_all.sh` 含 `P_R282`、`三十五个内置补丁`、`三十五补丁全量编译检查` 与 `--patch "$P_R282"`。
  - `kodi.bin` 相对 beta122 已重编（SHA256 变化、大小不变），与构建产物及 tar 内 `target/SYSTEM` 解包一致。
  - R281 `kodi-waitonnetwork.service` 唯一有效 `SuccessExitStatus=1 110`、R280 两项清理、R277/R279、selftest v6.12、`kodi.service`、`dune-control/default.py` 全部防回归通过。
  - **整个 SYSTEM 仅 1 份 `dhdpci.ko`**，路径 `usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko`，3,009,968 B，SHA256 `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`，版本串 `103.20.56.42`；tar 内解包核验一致。
  - `AML-AUGESOUND.conf` 0 处 `vsurround`；`tar` 内 `target/SYSTEM.md5`（`0f3cbd04aadfbc2d8821237a48a54b7d`）、`target/KERNEL.md5`（`b7a048134ad6ec16886fd108dae4db15`）流式 md5 校验一致。

## 四、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/compile_check_all.sh` | 35 内置补丁零 fuzz、真交叉编译检查通过（含 R282 `VideoPlayer.cpp`/`JobManager.cpp`，rc=0） |
| `python3 -m py_compile` / `python3 tools/dune-control-r272/test_vsurround_menu.py` | 通过 / 通过 |
| `packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` | `vsurround host tests: all PASS` |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0 |
| `scripts/smoke-test-dune` | PASS=502 FAIL=0 SKIP=29（含 R282 专项门禁与 35 补丁计数） |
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
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta123.tar` | 274,329,600 | `c64293b99c0a22b31be28cc018bceb030e9ea43e57467c73c320e5bcbb2451eb` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta123-Generic.img.gz` | 250,564,457 | `4f03e6d846d6b16544c1be01c2e33dde31a3d1884eef4cb17fd6f6e328d4dbe1` |
| 镜像内 `kodi.bin`（R282 重编） | 29,535,504 | `e74dc357509320345241079bc855cecb017a2645d56ba6dd36bf06025eaaf227` |
| 镜像内 `kodi-waitonnetwork.service`（R281，不变） | 1,184 | `611828cf89f22427fd1e3ef4a42cb7d404baf9a0cb23c21a42892739447aa9a0` |
| 镜像内 `dhdpci.ko`（103.20.56.42，唯一） | 3,009,968 | `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67` |
| 镜像内 `dune-selftest.sh` / 站点 `dune-selftest.txt`（v6.12） | 211,129 | `d46501544f3cd262e7df598bda998e6df44b64667d6472` |

- 站点（WB 工作区相对路径）`firmware-site`：发布页、对外更新日志 `DuneHD-ProVision4K-更新日志.md`（新增 beta123 用户视角章节、beta122 标历史版本）、真机回归矩阵（新增第 47 条 R282 验收）、`log-paths.html`、独立自检脚本 `dune-selftest.txt` 同步 beta123 / v6.12；beta122 旧包撤下（404），beta112 仍标注已撤下勿用。
- 线上校验：发布页、日志路径页、`dune-selftest.txt` 与 beta123 双包 HTTP 200，beta122 旧包 HTTP 404；线上首页显示 `1.0.1R1beta123`。

## 六、当前遇到的问题与后续如何处理（延续 R280 / R281 / R282）

1. **beta123 真机验收未执行（最高优先级）**：beta122 真机已确认 R281、R279 通过，但 R282 的 AVChange job 可取消等待修复尚未在真机复验，不得冒充完成。按回归矩阵第 47 条与 `docs/wb-followup-R282.md` 验证：播放《双子杀手》2160p TrueHD UHD ISO（15044）≥8 秒后，经虚拟环绕菜单或 `systemctl restart kodi.service` 重启 Kodi，`journalctl -u kodi.service` 为 `Stopping kodi.service...` → `Deactivated successfully` → `Started kodi.service`，全程约 4–8 秒；不得出现 `State 'stop-sigterm' timed out. Killing.`、`Killing process ... SIGKILL`、`Failed with result 'timeout'`；并做空闲、普通 MKV（14605）、UHD ISO（15044）与虚拟环绕开启态 UHD ISO 共四种对照，复验第 46–33 条。
2. **R281 失败单元与 R277/R279 动态项一并复验**：冷启动后 `systemctl --failed --no-pager` 为空、`kodi-waitonnetwork.service` 非 failed；`vsurround-ctl.sh status` 为 `standard width=2.00 ambience=0.70 bass_mono_hz=180 decor_delay_ms=14.0 gain=0.90`，PCM `S16_LE 2ch 48000 RUNNING` 且 maps 含插件（测试后按需恢复 `enable=0`）。
3. **beta121 启动 M1→M2 偏慢待归因**：beta121 真机 `M1=23.38s / M2=25.34s` 较 beta119（16.57s）偏慢，尚未归因。后续若复测仍偏慢，先取启动 journal 时间线再定改动，不盲改 unit。
4. **103 模块已知副作用与 WiFi 长播风险（有意取舍）**：首载重试自愈链、133 行版本符号告警 + 1 次 `__local_bh_enable_ip` WARNING、`dhd_tcpack_suppress_set` 重复打印属无源码的 103 基线，selftest v6.12 仅在确认运行态 103 时有界 info 归类；`smp-affinity.sh` 默认关闭保留，需观察长播/高负载下 R251 WiFi soft lockup 风险是否回归。根治路径为独立驱动移植课题（以 101 同树源码修复 `dhdpcie_download_code_file` 后硬复位），非本轮范围。
5. **异常回退**：默认启动异常按 R268/R273/R274 回传 `dmesg`/`kodi.log`/`/flash/boot-trace/`；虚拟环绕异常菜单关闭或 SSH `vsurround-ctl.sh off --restart`。beta112 已撤下勿用，beta113 为稳定回退版。

## 七、真机验收清单（刷入 beta123 后逐项回填）

1. **R282 播放后重启干净退出（第 47 条主项）**：UHD ISO（15044）播放 ≥8 秒后重启 Kodi，4–8 秒完成 `Deactivated successfully` 并重新拉起；无 `stop-sigterm timed out`、`SIGKILL`、`Failed with result 'timeout'`；空闲、普通 MKV（14605）、UHD ISO、虚拟环绕开启态 UHD ISO 四种对照均干净退出。
2. **R281 失败单元清零**：冷启动后 `systemctl --failed --no-pager` 为空；`systemctl status kodi-waitonnetwork.service --no-pager` 非 failed；`journalctl -b -u kodi-waitonnetwork.service --no-pager` 无参数/路径错误，`WAIT_NETWORK_TIME` 仍来自 `/storage/.cache/coreelec/network_wait`（默认 10）。
3. **自检与健康**：`sh /usr/lib/coreelec/dune-selftest.sh --no-bundle` 无 `systemd failed 单元` 告警，`FAIL=0 WARN=0`；`[PASS] 内核日志错误扫描`、`[PASS] R274 DHD 启动优先回退`；无 `kodi_crash.log`，`systemctl --failed` 为空。
4. **R280 启动提示无退化**：`ls -l /dev/snd/controlC*` 正常且开机音量恢复生效；`/proc/$(pidof kodi.bin)/cmdline` 含 `--audio-backend=alsa`，journal 无 `KODI_AE_SINK env variable is deprecated` 与 `90-alsa-restore.rules NAME=` 告警。
5. **R279 虚拟环绕与桌面**：`vsurround-ctl.sh status` 为 `standard width=2.00 ambience=0.70 bass_mono_hz=180 decor_delay_ms=14.0 gain=0.90`，PCM `S16_LE 2ch 48000 RUNNING` 且 maps 含插件；重启后回桌面正常、虚拟环绕状态与菜单一致、蓝光/TrueHD 播放正常；测试后按需恢复 `enable=0`。
6. **启动与 DHD/WiFi**：连续冷启动/重启 3 次进入主界面，`/flash/boot-trace/boot-<n>.log` 有 M1/M2/M3 与 `DESKTOP REACHED`；`dmesg | grep 'Dongle Host Driver, version' | tail -1` 为 `103.20.56.42`；`lsmod | grep dhdpci` 驻留；`wlan0` 可扫描/连接；`wifi-selfheal.log` 无 FAIL。
7. **边界**：回归矩阵第 47、46、45、44、43、42、41、40、39、38、37、36、35、34、33 条逐项通过，未测项标明未执行；103 已知基线不得当成新故障。
