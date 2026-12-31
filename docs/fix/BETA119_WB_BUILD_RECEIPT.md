# BETA119 WB 专属处理回执（R275 自检 v6.12 误报修复 + R276 虚拟环绕重启黑屏修复 + 增量编译发布）

> 版本：`1.0.1R1beta119`（分支 `coreelec-21-cpm`，远端合并 HEAD `b63f7ae0c5`，WB 提交后 HEAD 见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2026-12-31
> 对应交接：`docs/wb-followup-R275.md`、`docs/wb-followup-R276.md`、`docs/fix/R275_beta118_ssh_dynamic_review_selftest_v612.md`、`docs/fix/R276_beta118_vsurround_restart_black_screen.md`、`docs/fix/BETA118_WB_BUILD_RECEIPT.md`

## 一、本轮范围（R275 + R276，相对 beta118）

拉取远端最新提交 `b63f7ae0c5`（R275 + R276），按交接单升版 `1.0.1R1beta119` 做增量编译并发布。

| 项 | 内容 |
|---|---|
| 真机依据（beta118） | ① beta118 真机 SSH 动态复核通过：M1=9.12s、M2=16.32s、M3=21.07s（`DESKTOP REACHED`）、`systemctl --failed` 为空、DHD 运行态 `103.20.56.42`、Emby/FastVFS 播放 UHD 蓝光 ISO 与 TrueHD 正常、默认 stock 音频隔离；`dune-selftest v6.11` 唯一 FAIL 为 `[FAIL] 内核崩溃信号` 命中 `[ 10.147528@0]h Call trace:`。② beta118 真机音频菜单开启虚拟环绕后自动重启 Kodi 黑屏约 34 秒：`--restart` 在 dune-control 模态菜单未关闭时发起，Kodi 5 秒强杀 Python 解释器，systemd 等满 `TimeoutStopSec=30` 后 SIGKILL |
| R275 自检 v6.12 | `dune-selftest.sh` 升 `SELFTEST_VER="6.12"`：命中 DHD 103 已知 WARNING 后按 Amlogic printk 硬中断前缀 `]h` 跳过整段硬中断日志（上限 600 行，含 `---[ end trace ]---` 后第二段 `Call trace:` / `Exception stack`）直到下一条正常内核日志；无 `]h` 旧格式仍回退到 `end trace` 结束；其它独立 WARNING/Oops/panic/BUG 仍 FAIL。真机 `/tmp` 临时副本 `--no-bundle` 复测 `PASS=205 WARN=0 FAIL=0` |
| R276 虚拟环绕延迟重启 | `dune-control/default.py` 新增 `_DEFERRED_RESTART`、`_defer_kodi_restart()`、`_finish_deferred_restart()`：开关与预设只改配置，菜单关闭/脚本退出后再执行 `vsurround-ctl.sh restart`，复用 `#30766` 提示；`vsurround-ctl.sh restart` 优先 `systemd-run --quiet --collect --unit=vsurround-restart-$$ --on-active=2s --timer-property=AccuracySec=100ms /usr/bin/systemctl restart kodi.service`（独立 cgroup、显式 100ms 计时精度），失败回退旧后台方式；`kodi.service` `TimeoutStopSec=30` → `15` |
| 门禁同步 | `scripts/smoke-test-dune` 同步 selftest 6.12、R275 真机 `]h` 格式正负 mock（含负向 1b：已知 WARNING 后出现独立硬中断 Call trace 仍 FAIL）、R276 延迟重启/定时器/超时断言；主机 `test_vsurround_menu.py` 与 `run_host_tests.sh` 补 mock `systemd-run` 正负用例 |
| 范围约束 | 仅更新 `dune-selftest.sh`、`dune-control/default.py`、`vsurround-ctl.sh`、`kodi.service` 与文档/门禁；内核 4.9.269、Image.lzo、DTB、103 `dhdpci.ko` overlay 与 R274 剔除 101 逻辑、ALSA 1.2.11、虚拟环绕插件/默认 stock 配置、Kodi 源码与皮肤均不变 |
| 版本同步 | `options` 升 `DUNE_RELEASE_TAG=1.0.1R1beta119`；新增 `release-notes-1.0.1R1beta119`（R275+R276 段 + beta118 及以下历史归档）；`scripts/smoke-test-dune` 当前版本断言同步（保留 R275/R276 历史文档名与 `R275 beta118` 注释）；README 当前版本、自检版本（v6.12）与回执指向更新 |

## 二、重要口径

- 内核仍为 Amlogic **4.9.269**；Kodi 内置补丁 33 个、设备内核补丁 13 个、media_modules-aml 2 个；`CONFIG_DEBUG_ATOMIC_SLEEP=y`、`CONFIG_PANIC_TIMEOUT=5` 保留。
- 103 `dhdpci.ko` 是 R261 前的已知可启动配置（`beta105`/`beta109-hotfix2` 及 beta118 真机实测进桌面）：4.9.269 上约 133 行版本符号告警与 1 次 `__local_bh_enable_ip` WARNING（含 `end trace` 后第二段 `Call trace:` / `Exception stack`），非致命；selftest v6.12 仅在运行态确认 103 时做有界 info 归类，不掩盖其它崩溃信号。
- `kodi.service` 归属 `kodi` 包，R276 修改该文件触发 Kodi 完整重编。`kodi.bin` 大小与 beta118 一致（29,535,504 B），全文件仅 **7 个字节**不同且全部落在内嵌 14 位构建时间戳（`20261228044455` → `20261231213437`），其余字节完全一致，Kodi 版本仍为 21.3.0；SHA256 由 `231f2bf3…` 变为 `8c15eabd…`，属时间戳差异而非代码变化。
- `Image.lzo` `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985`、`dtb.img` `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`、`libasound.so.2.0.0` `473f5dda53bea1956b4327a801f8ec702b0a8ef4fb0d1ab81868466e0d4c0a47`、`libasound_module_pcm_vsurround.so` `247888bf9e624b013f79d7447fcbd37c60f38656497fafc657d5de3aa20bf7b5`，均与 beta118 一致；`smp-affinity.sh` 默认关闭与 `boot-trace.sh` 取证脚本保留。
- 对外更新日志用户视角，不写编译/测试/补丁内部词；beta119 真机验收未执行，不冒充完成。

## 三、主机验证与 WB 增量编译执行记录

- 日志目录（WB 工作区相对路径）：`cache/beta119-build-20261231/`（`smoke_pre.log`、`compile_check_pre.log`、`release.log`、`mkimage.log`、`image_checks.log`、`gates_summary.log`、构建后 16 项门禁日志）。
- 构建前门禁：`smoke` `PASS=490 FAIL=0 SKIP=33`（镜像级判据待产物），`compile_check` 33 补丁零 fuzz、48/48。
- `scripts/image release`：exit 0（13m22s；因 `kodi.service` 改动触发 kodi 包重编，非异常）；`scripts/image mkimage`：exit 0（1m12s）。
- **镜像内必检（`image_checks.log`，45 项 ALL PASS）**：
  - `/etc/os-release` `VERSION="1.0.1R1beta119"`、`/etc/release-notes` 首行为 beta119；`dune-selftest.sh` `SELFTEST_VER="6.12"`，含 `hardirq = ($0 ~ /\]h[ \t]/)`、`left=600`、`R275 beta118`、`DHD_FALLBACK_103`、20t 虚拟环绕核验。
  - `/usr/lib/systemd/system/kodi.service` 含 `TimeoutStopSec=15` 与 `[R276]`，不含 `TimeoutStopSec=30`；`/usr/share/kodi/addons/script.dune-control/default.py` 含 `_finish_deferred_restart`、`_run("vsurround", ["restart"], timeout=5)`，不含 `args.append("--restart")` / `[target, "--restart"]`；`/usr/lib/coreelec/vsurround-ctl.sh` 可执行，含 `restart)`、`--timer-property=AccuracySec=100ms`、`/usr/bin/systemctl restart kodi.service`。
  - **整个 SYSTEM 仅 1 份 `dhdpci.ko`**，路径 `usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko`，3,009,968 B，SHA256 `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`，版本串 `103.20.56.42(20260506-3)(ab62e2f)`；tar 内 `target/SYSTEM`（SquashFS）解包核验一致。
  - `smp-affinity.sh`、`boot-trace.sh`、ALSA/vsurround.so/dtb.img/Image.lzo 与 beta118 完全一致；`kodi.bin` 仅 7 字节内嵌构建时间戳差异（见第二节）；`AML-AUGESOUND.conf` 0 处 `vsurround`。
  - `tar` 内 `target/SYSTEM.md5`（`d6038326df72d6f883bd7bd9816e7618`）、`target/KERNEL.md5`（`b7a048134ad6ec16886fd108dae4db15`）流式 md5 全量校验一致。
  - 说明：首次必检脚本沿用 beta118 的 `kodi.bin` 全哈希断言报 1 项 FAIL，经 `cmp -l` 证实仅内嵌构建时间戳 7 字节差异后改为精确字节比对，45 项全 PASS，非产物问题。

## 四、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/compile_check_all.sh` | 33 内置补丁零 fuzz、48/48 通过（rc=0） |
| `python3 -m py_compile` / `python3 tools/dune-control-r272/test_vsurround_menu.py` | 通过 / 通过 |
| `packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` | `vsurround host tests: all PASS` |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0（以 `bash` 执行） |
| `scripts/smoke-test-dune` | PASS=498 FAIL=0 SKIP=29（含 R275/R276 正负 mock 门禁） |
| `scripts/lint.sh -v` / `scripts/verify-kdk --strict` | FAIL=0 SKIP=0；errors=0 warnings=0 muted=0 |
| `scripts/verify-skin-clean.py` / `scripts/skin_button_contract.py` | PASS / PASS（78 checks） |
| `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过 |
| `scripts/ci-local.sh` / `scripts/audit-extra-scope.sh` | FAIL=0 SKIP=0 |
| `scripts/check-r219-dtb.py --selftest` | OK（dtc 1.4.5 / 1.7.0） |
| `git diff --check` / 仓库 `.orig/.rej` 扫描（排除 `build.*`） | rc=0 / 0 项 |

## 五、发布产物与站点上线回填（2026-12-31）

| 文件 | 大小（B） | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta119.tar` | 274,319,360 | `945ef920480e04f3471b3ccb54bb70c4a041505df329022a014f1f116c818ec1` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta119-Generic.img.gz` | 250,562,564 | `fe1550e2018423d3bcb8b38ab4c7786568ad6ecc307f0a0dd2da346ffef0231e` |
| 镜像内 `dhdpci.ko`（103.20.56.42，唯一） | 3,009,968 | `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67` |
| 镜像内 `dune-selftest.sh` / 站点 `dune-selftest.txt`（v6.12） | 211,129 | `d46501544f3cd262e7df598bda998e6df9a860906dbdc98e6df44b64667d6472` |
| 镜像内 `dune-control/default.py` | 91,615 | `d0ce3962ea572afc248415cd48ff3b8977bb86dc10b6515b09babd5e9a8ed91c` |
| 镜像内 `vsurround-ctl.sh` | 13,532 | `de3260e3bc05269b87d5949b9a0e85f913c629d50fb3464f2c62d7930522af6d` |
| 镜像内 `kodi.service` | 1,089 | `bab2103928071599f881bcd51de69bcbd6db806555ef30f316213132fb4eaa40` |
| 镜像内 `kodi.bin`（仅内嵌构建时间戳变化） | 29,535,504 | `8c15eabdcad548a806e2972a2446652f2872d0249c5a4f890ee588bdfafad8b7` |

- 站点（WB 工作区相对路径）`firmware-site`：发布页、对外更新日志 `DuneHD-ProVision4K-更新日志.md`（新增 beta119 章节、beta118 标历史版本）、真机回归矩阵（第 42 条自检口径升 v6.12、新增第 43 条 R275+R276 验收）、`log-paths.html`、独立自检脚本 `dune-selftest.txt` 同步 beta119 / v6.12；beta118 旧包撤下（404），beta112 仍标注已撤下勿用。
- 线上校验：发布页、日志路径页、`dune-selftest.txt` 与 beta119 双包 HTTP 200，beta118 旧包 HTTP 404；线上首页显示 `1.0.1R1beta119`、`dune-selftest.txt` 为 `SELFTEST_VER="6.12"`。

## 六、当前遇到的问题与后续如何处理（延续 R274 / R275 / R276）

1. **beta119 真机验收未执行（最高优先级）**：beta118 真机已确认可进桌面、播放正常，但 beta119 的 selftest v6.12 与虚拟环绕延迟重启尚未在真机刷入后复验，不得冒充完成。按回归矩阵第 43 条与两交接单先验证：连续冷启动/重启 3 次进桌面、`dune-selftest.sh --no-bundle` `FAIL=0 WARN=0`、音频菜单开关与预设切换约 2–6 秒回桌面且无 `stop-sigterm timed out` / `SIGKILL` / `script didn't stop in 5 seconds`。
2. **若自检仍报 `[FAIL] 内核崩溃信号`**：回传完整 `dune-selftest` 报告、`dmesg | grep -iE 'WARNING|Call trace|Oops|panic|BUG'` 与 `/flash/boot-trace/`，并确认运行态 DHD 是否为 `103.20.56.42`；若出现新的独立硬中断 WARNING/Call trace，v6.12 仍会判 FAIL，需按新故障定位。
3. **若虚拟环绕重启仍超时**：回传 `journalctl -u kodi.service`、`kodi.old.log`、`kodi.log` 与 `vsurround-ctl.sh status`；确认 `systemd-run --on-active=2s --timer-property=AccuracySec=100ms` 是否在真机可用（beta118 上该定时器已单独实测 3 秒内触发），必要时复核回退分支与 `TimeoutStopSec=15` 兜底表现。
4. **103 模块已知副作用与 WiFi 长播风险（有意取舍）**：133 行版本符号告警 + 1 次 `__local_bh_enable_ip` WARNING + 其后 `Call trace:`/`Exception stack` 属已知基线，selftest v6.12 仅在确认 103 时归类 info；`smp-affinity.sh` 默认关闭保留，需观察长播/高负载下 R251 WiFi soft lockup 风险是否回归，以及是否评估受控 A/B（`/storage/.config/smp-affinity.conf` 写 `SMP_AFFINITY_ENABLE=yes`）。
5. **beta118 已知非阻塞项（无需本轮修改）**：播放期间偶发 1 次 `FastVFS: Worker Low Speed/Timeout. Retry... (1/5)`（21:06:33，NAS 读慢瞬态、无后续重试）；Kodi 播放 TrueHD 时 `Creating audio stream ... channels: 8` 是解码器输出声道数，硬件实际输出为 2 声道 S16_LE 且 vsurround 插件已加载生效。
6. **异常回退**：虚拟环绕异常菜单关闭或 SSH `vsurround-ctl.sh off --restart`，或删除 `/storage/.config/vsurround-asound.conf` 后重启；默认启动异常按 R268/R273/R274 回传 `dmesg`/`kodi.log`/`/flash/boot-trace/`。beta112 已撤下勿用，beta113 为稳定回退版。

## 七、真机验收清单（刷入 beta119 后逐项回填）

1. **启动恢复**：连续冷启动/重启 3 次均进入 CoreELEC 主界面，不再 10~13s 回退 Android；`/flash/boot-trace/boot-<n>.log` 有 M1/M2/M3 与 `DESKTOP REACHED`；`systemctl --failed` 为空。
2. **DHD 与 WiFi**：`dmesg | grep 'Dongle Host Driver, version' | tail -1` 为 `103.20.56.42`；`lsmod | grep dhdpci` 驻留；`wlan0` 存在且 WiFi 可扫描/连接；`wifi-selfheal.log` 无 FAIL。
3. **自检 v6.12**：`sh /usr/lib/coreelec/dune-selftest.sh --no-bundle` → `FAIL=0`、`WARN=0`；`[PASS] 内核日志错误扫描`、`[PASS] R274 DHD 启动优先回退`；`R261 DHD 驱动匹配` 为 info（133 行版本符号告警 + 1 次已知 `__local_bh_enable_ip` WARNING 及其 `end trace` 后 `Call trace:`/`Exception stack`）；不再出现 `[FAIL] 内核崩溃信号`。
4. **虚拟环绕延迟重启**：主界面 → 插件 → 我的插件 → 程序插件 → DuneHD 增强功能 → 音频 → TV 立体声虚拟环绕（PCM 2.0）→ 关闭/开启，菜单自动关闭后约 2–6 秒 Kodi 重启回桌面；`journalctl -u kodi.service` 无 `State 'stop-sigterm' timed out` / `Killing process ... SIGKILL`；`kodi.old.log` 无 `script didn't stop in 5 seconds - let's kill it`，应出现 `[dune-control][AUDIO] Kodi 重启调度 -> 成功` 与 `vsurround: Kodi restart scheduled (about 2s, detached)`；开启状态下切换 light/standard/strong 同样自动重启成功。
5. **重启后播放与插件状态**：`vsurround-ctl.sh status` 为 `on ... covered=yes`；`/proc/asound/card0/pcm0p/sub0/hw_params` 为 `S16_LE / channels: 2 / 48000`；`/proc/$(pidof kodi.bin)/maps` 含 `libasound_module_pcm_vsurround.so`；`kodi.log` 无 crash/decoder timeout/ALSA 报错；蓝光/DVD/ISO 播放正常。
6. **边界**：回归矩阵第 43、42、41、40、39、38、37、36、35、34、33 条全项通过，未测项标明未执行；103 已知基线不得当成新故障。
