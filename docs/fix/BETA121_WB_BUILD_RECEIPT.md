# BETA121 WB 专属处理回执（R280 两项低风险启动日志清理 + 增量编译发布）

> 版本：`1.0.1R1beta121`（分支 `coreelec-21-cpm`，基线 HEAD `940a696fab`，WB 提交后 HEAD 见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2027-01-01
> 对应交接：`docs/fix/R278_beta119_full_log_audit.md`、`docs/fix/R280_startup_log_low_risk_cleanup.md`、`docs/fix/BETA120_WB_BUILD_RECEIPT.md`

## 一、本轮范围（R280，相对 beta120）

按上一轮源码只读复查的结论落地：R278 归类项中仅 2 项在仓库源码内完全可控且低风险，本轮**单独执行**这两项清理，不与驱动或虚拟环绕功能改动混合。远端 `github/coreelec-21-cpm` 无新增提交，本地与 GitHub/Gitee 均从 beta120 起步。

| 项 | 内容 |
|---|---|
| 清理 1：ALSA udev 规则 | `packages/audio/alsa-utils/udev.d/90-alsa-restore.rules` 去掉 `NAME="snd/%k"`，保留 `KERNEL=="controlC[0-9]*", ACTION=="add", RUN+="soundconfig %k"`。内核 devtmpfs 已创建 `/dev/snd/controlC*`，udev 同路径重命名无必要；节点路径与音量恢复行为不变。`alsa-utils/package.mk` 删除上游默认规则并安装本文件的逻辑不动。 |
| 清理 2：KODI_AE_SINK 迁移 | 仅改 Amlogic-ce 设备项目副本（不动 `Amlogic-ne` 与 `packages/` 通用副本）：`config/kodi.conf.in` 删除 `KODI_AE_SINK=@KODI_AE_SINK@`；`package.mk` 删除按 `KODI_PIPEWIRE_SUPPORT`/`KODI_PULSEAUDIO_SUPPORT`/`KODI_ALSA_SUPPORT` 选择变量的条件块，改为直接 `cp` 安装 `kodi.conf`；`scripts/kodi.sh` 删除 deprecated 分支与两行 echo，固定 `ENV_ARGS="--audio-backend=alsa"`。与 beta120 真机实际解析结果（`KODI_AE_SINK=ALSA` → `--audio-backend=alsa`）完全等价，每次 Kodi 启动少两行过时提示。 |
| 明确保留不动 | 103 `dhdpci.ko` 已知基线（首载重试、`disagrees about version of symbol`、`__local_bh_enable_ip`、`dhd_tcpack_suppress_set`，无 103 源码，由 `dune-selftest v6.12` 有界 info 与 `HEALED_NOISE` 归类）；上游 systemd 255.4 的 `unset environment variable KODI_DEBUG`、`bpf-firewall`、`/etc/credstore`；无仓库来源的 `udevadm Unknown device "/sys/bus/sdio/devices/*"`；Samba 首次创建 `smbpasswd`；Kodi info 级 `inputstream.ffmpegdirect`；beta119 真机 SSH 临时验证脚本的 `Player.GetProperties` 参数误写（不在固件源码内）。 |
| 版本同步 | `options` 升 `DUNE_RELEASE_TAG=1.0.1R1beta121`；新增 `release-notes-1.0.1R1beta121`（R280 段 + beta120 及以下历史归档）；`scripts/smoke-test-dune` 当前版本断言同步，保留历史 release-notes 引用与历史文档名；README 当前版本行与回执指向更新。Kodi 内置补丁计数仍 34 个，不变。 |

## 二、重要口径

- 内核仍为 Amlogic **4.9.269**；Kodi 内置补丁 **34 个**（无新增补丁）；设备内核补丁 13 个、media_modules-aml 2 个；`CONFIG_DEBUG_ATOMIC_SLEEP=y`、`CONFIG_PANIC_TIMEOUT=5` 保留。
- `kodi.bin` 相对 beta120 大小仍为 29,535,504 B，全文件仅 **4 字节**差异且全部落在内嵌构建时间戳（`20270101081016` → `20270101090114`），SHA256 `44268084…` → `cb5108e3…`；功能字节完全一致，无 C/C++ 源码改动。
- `libasound_module_pcm_vsurround.so` `d9bd88a0…`、`vsurround-ctl.sh` `8b6b438b…`、`vsurround.conf.sample` `85924c6d…`、`dune-control/default.py` `d0ce3962…`、`kodi.service` `bab21039…`、`dune-selftest.sh` v6.12 `d4650154…`、`libasound.so.2.0.0` `473f5dda…`、`Image.lzo` `bfd1bc46…`、`dtb.img` `6dd0e3a0…` 与 beta120 完全一致；唯一 103 `dhdpci.ko`（`d18b81e6…`）不变；`smp-affinity.sh` 默认关闭与 `boot-trace.sh` 取证脚本保留。
- 对外更新日志为用户视角，不写编译/测试/补丁内部词；beta121 真机验收未执行，不冒充完成。

## 三、主机验证与 WB 增量编译执行记录

- 日志目录（WB 工作区相对路径）：`cache/beta121-build-20270101/`（`smoke_sync.log`、`compile_check_pre.log`、`release.log`、`mkimage.log`、`image_checks.log`、`gates_summary.log`、构建后 16 项门禁日志）。
- 构建前门禁：`smoke` `PASS=492 FAIL=0 SKIP=33`（beta121 产物未生成，8 项镜像级判据合理 SKIP）；`compile_check` 34 补丁零 fuzz、48/48。
- `scripts/image release`：exit 0（15m10s；`kodi` 包配置/脚本变动触发 Kodi 重装与重编）；`scripts/image mkimage`：exit 0（1m47s）。
- **镜像内必检（`image_checks.log`，47 项 ALL PASS）**：
  - `/etc/os-release` `VERSION="1.0.1R1beta121"`、`/etc/release-notes` 首行为 beta121，含 R280 与 v6.12 口径及 beta120 历史段。
  - `/usr/lib/udev/rules.d/90-alsa-restore.rules` 有效规则含 `RUN+="soundconfig %k"` 且不含 `NAME="snd/%k"`；`/usr/lib/udev/soundconfig` 与 beta120 一致。
  - `/usr/lib/kodi/kodi.conf` 无 `KODI_AE_SINK` 且保留 `HOME`/`KODI_TEMP`/`KODI_HOME`；`/usr/lib/kodi/kodi.sh` 有效代码固定 `ENV_ARGS="--audio-backend=alsa"`、无 `KODI_AE_SINK` 与 deprecated 提示；`package.mk` 有效代码无 `KODI_AE_SINK` 且直接 `cp` 安装。
  - `kodi.bin` 与 beta120 大小一致、仅内嵌构建时间戳 4 字节变化且与构建产物一致；`vsurround.so`、VS 脚本、样例、selftest v6.12、`kodi.service`、`dune-control/default.py` 全部防回归通过。
  - **整个 SYSTEM 仅 1 份 `dhdpci.ko`**，路径 `usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko`，3,009,968 B，SHA256 `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`，版本串 `103.20.56.42`；tar 内 `target/SYSTEM`（SquashFS）解包核验一致。
  - `AML-AUGESOUND.conf` 0 处 `vsurround`；`tar` 内 `target/SYSTEM.md5`（`6ab00d3e769f203c9e44c9b10c1eb918`）、`target/KERNEL.md5`（`b7a048134ad6ec16886fd108dae4db15`）流式 md5 校验一致。
  - 说明：首次必检脚本 4 项 FAIL 均为源码 `[R280]` 注释中保留的字面量触发的字面匹配假阳性，以及时间戳偏移 1 字节；改为仅校验非注释行并按字符串定位时间戳后 47 项全 PASS，非产物问题。

## 四、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/compile_check_all.sh` | 34 内置补丁零 fuzz、48/48 通过（rc=0） |
| `python3 -m py_compile` / `python3 tools/dune-control-r272/test_vsurround_menu.py` | 通过 / 通过 |
| `packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` | `vsurround host tests: all PASS` |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0 |
| `scripts/smoke-test-dune` | PASS=500 FAIL=0 SKIP=29 |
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
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta121.tar` | 274,329,600 | `ea89e61d7ea11884ee6252879defdab62839626245b3120ddc6d6703be6125da` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta121-Generic.img.gz` | 250,559,693 | `38dfefb3e4f2b4e002a3cde7b1c4631cd3e95ef7dac6b9e805347b7c6db4bf62` |
| 镜像内 `90-alsa-restore.rules` | 418 | `79febb5831186f8a84ae1ca426af833f8eced34c726ec081925f2eb6341bf43f` |
| 镜像内 `kodi.conf` | 71 | `a59af3b7798c07034e8c6e5ea26ef05b3c1baea4e1d0a62d35ba19cb1d237673` |
| 镜像内 `kodi.sh` | 7,929 | `1f7c5370190d54dd647af921c5e143d48e414a8565957e0d49485aefdfc367a5` |
| 镜像内 `kodi.bin`（仅时间戳变化） | 29,535,504 | `cb5108e38156df2401b4c0757219b8488714459499ba481fceb4230f9cb436a1` |
| 镜像内 `dhdpci.ko`（103.20.56.42，唯一） | 3,009,968 | `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67` |
| 镜像内 `dune-selftest.sh` / 站点 `dune-selftest.txt`（v6.12） | 211,129 | `d46501544f3cd262e7df598bda998e6df9a860906dbdc98e6df44b64667d6472` |

- 站点（WB 工作区相对路径）`firmware-site`：发布页、对外更新日志 `DuneHD-ProVision4K-更新日志.md`（新增 beta121 用户视角章节、beta120 标历史版本）、真机回归矩阵（新增第 45 条 R280 验收）、`log-paths.html`、独立自检脚本 `dune-selftest.txt` 同步 beta121 / v6.12；beta120 旧包撤下（404），beta112 仍标注已撤下勿用。
- 线上校验：发布页、日志路径页、`dune-selftest.txt` 与 beta121 双包 HTTP 200，beta120 旧包 HTTP 404；线上首页显示 `1.0.1R1beta121`。

## 六、当前遇到的问题与后续如何处理（延续 R277 / R278 / R279 / R280）

1. **beta120 与 beta121 真机验收均未执行（最高优先级）**：beta119 真机已确认进桌面、播放正常，但 beta120 的 R277 退出死锁修复与 R279 虚拟环绕新预设/迁移、以及 beta121 的 R280 启动提示清理尚未在真机刷入后复验，不得冒充完成。建议直接刷 beta121 后按回归矩阵第 45 条与第 44 条一次性验收，无需再单独刷 beta120。
2. **R280 两项清理的专项核对**：冷启动后 `ls -l /dev/snd/controlC*` 存在且权限正常，`journalctl -b` 无 `90-alsa-restore.rules NAME="snd/%k"` 告警，开机音量恢复生效；`tr '\0' ' ' < /proc/$(pidof kodi.bin)/cmdline` 含 `--audio-backend=alsa`，`journalctl -u kodi.service` 无 `KODI_AE_SINK env variable is deprecated`。若声卡节点或音量恢复异常，回退 `90-alsa-restore.rules` 第 7 行加回 `NAME="snd/%k"`；KODI_AE_SINK 迁移回退为恢复三处原文件。
3. **beta120 功能验收继续沿用**：播放 UHD 蓝光 ISO ≥10 秒后切换虚拟环绕或 `systemctl restart kodi.service`，`journalctl -u kodi.service` 4–8 秒完成 `Deactivated successfully` → `Started kodi.service`，无 `stop-sigterm timed out` / `SIGKILL` / `Failed with result 'timeout'`；虚拟环绕旧预设自动迁移、标准听感明显、自定义不变；`dune-selftest v6.12` `FAIL=0 WARN=0`。
4. **103 模块已知副作用与 WiFi 长播风险（有意取舍）**：首载重试自愈链、133 行版本符号告警 + 1 次 `__local_bh_enable_ip` WARNING、`dhd_tcpack_suppress_set` 重复打印属无源码的 103 基线，selftest v6.12 仅在确认运行态 103 时有界 info 归类；`smp-affinity.sh` 默认关闭保留，需观察长播/高负载下 R251 WiFi soft lockup 风险是否回归。根治路径为独立驱动移植课题（以 101 同树源码修复 `dhdpcie_download_code_file` 后硬复位），非本轮范围。
5. **其余 R278 归类项保留不动**：上游 systemd 255.4 的 `unset environment variable KODI_DEBUG`、`bpf-firewall`、`/etc/credstore`；`udevadm Unknown device "/sys/bus/sdio/devices/*"`（需先从真机 `journalctl -o verbose` 定位 PID 父进程）；Samba 首次创建 `smbpasswd`；Kodi info 级 `inputstream.ffmpegdirect`；`Player.GetProperties -32602` 属真机临时测试脚本参数误写，后续真机复测改脚本即可。
6. **异常回退**：虚拟环绕异常菜单关闭或 SSH `vsurround-ctl.sh off --restart`，或删除 `/storage/.config/vsurround-asound.conf` 后重启；默认启动异常按 R268/R273/R274 回传 `dmesg`/`kodi.log`/`/flash/boot-trace/`。beta112 已撤下勿用，beta113 为稳定回退版。

## 七、真机验收清单（刷入 beta121 后逐项回填）

1. **R280 声卡与音量**：冷启动后 `ls -l /dev/snd/controlC*` 节点存在、权限正常；`journalctl -b | grep -i '90-alsa-restore\|NAME='` 无对应告警；`alsactl` / `soundconfig` 无报错，开机音量恢复生效。
2. **R280 Kodi 音频后端**：`tr '\0' ' ' < /proc/$(pidof kodi.bin)/cmdline` 含 `--audio-backend=alsa`；`journalctl -u kodi.service` 无 `KODI_AE_SINK env variable is deprecated`；音频透传与虚拟环绕开关/预设切换正常。
3. **R277/R279 功能无退化**：播放《双子杀手》2160p TrueHD UHD ISO ≥10 秒后切换虚拟环绕或 `systemctl restart kodi.service`，4–8 秒完成 `Deactivated successfully` → `Started kodi.service`，无 `stop-sigterm timed out` / `SIGKILL`；`vsurround-ctl.sh status` 为 `standard width=2.00 ambience=0.70 bass_mono_hz=180 decor_delay_ms=14.0 gain=0.90`，旧预设已迁移且自定义不变；PCM `S16_LE 2ch 48000 RUNNING`。
4. **启动与 DHD/WiFi**：连续冷启动/重启 3 次进入主界面，`/flash/boot-trace/boot-<n>.log` 有 M1/M2/M3 与 `DESKTOP REACHED`；`dmesg | grep 'Dongle Host Driver, version' | tail -1` 为 `103.20.56.42`；`lsmod | grep dhdpci` 驻留；`wlan0` 存在且 WiFi 可扫描/连接；`wifi-selfheal.log` 无 FAIL。
5. **自检与健康**：`sh /usr/lib/coreelec/dune-selftest.sh --no-bundle` → `FAIL=0 WARN=0`；`[PASS] 内核日志错误扫描`、`[PASS] R274 DHD 启动优先回退`；`R261 DHD 驱动匹配` 为 info（已知 103 基线）；无 `kodi_crash.log`，`systemctl --failed` 为空。
6. **边界**：回归矩阵第 45、44、43、42、41、40、39、38、37、36、35、34、33 条逐项通过，未测项标明未执行；103 已知基线不得当成新故障。
