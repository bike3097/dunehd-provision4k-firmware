# BETA120 WB 专属处理回执（R277 蓝光播放后 Kodi 退出死锁 + R278 全量日志复查 + R279 虚拟环绕听感强化 + 增量编译发布）

> 版本：`1.0.1R1beta120`（分支 `coreelec-21-cpm`，远端合并 HEAD `c8318893c0`，WB 提交后 HEAD 见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2027-01-01
> 对应交接：`docs/wb-followup-R277.md`、`docs/wb-followup-R279.md`、`docs/fix/R277_beta119_bdclose_worker_exit_hang.md`、`docs/fix/R278_beta119_full_log_audit.md`、`docs/fix/R279_virtual_surround_effect_stronger.md`、`docs/fix/BETA119_WB_BUILD_RECEIPT.md`

## 一、本轮范围（R277 + R278 + R279，相对 beta119）

拉取远端最新提交 `c8318893c0`（含 `b0bf63c6a9` R277、`43ed7cec28` R278、`c8318893c0` R279），按交接单升版 `1.0.1R1beta120` 做增量编译并发布。R277 与 R279 同包，不拆分。

| 项 | 内容 |
|---|---|
| 真机依据（beta119） | ① beta119 真机 SSH 动态复核：播放《双子杀手》2160p TrueHD UHD ISO ≥10 秒后切换虚拟环绕，`Exiting the application...` 后卡住至 `TimeoutStopSec=15` SIGKILL、黑屏约 17 秒；空闲与 MKV 重启干净（5–6.5s）；gdb 线程栈定位 `DVDInputStreamBluray.cpp` 的 `BdCloseWorker` 函数局部静态单例析构 `m_cv`（仍有 detached worker 在 `m_cv.wait()`）导致主线程 `pthread_cond_destroy` 死锁。② 虚拟环绕 `standard` 已开启且插件加载进 Kodi（maps 3 段、PCM `S16_LE 2ch 48000 RUNNING`），但 `width=1.45 ambience=0.30 decor_delay_ms=0.35ms`（≈17 采样）导致听感不明显。③ `dune-selftest v6.12` `PASS=206 WARN=0 FAIL=0`，启动 `M1=8.73s / M2=16.57s / M3=21.28s / DESKTOP REACHED`，FastVFS `errors=0`，无 `kodi_crash.log`、无 failed systemd 单元、pstore 为空。 |
| R277 Kodi 退出死锁修复 | 新增第 34 个内置补丁 `kodi-135-r277-bdclose-worker-exit-hang.patch`：`BdCloseWorker::Instance()` 改为 `static BdCloseWorker* instance = new BdCloseWorker(); return *instance;`（进程级堆分配、有意不析构），避免退出时析构等待中条件变量；重编 `kodi.bin`，保留 R276 `kodi.service TimeoutStopSec=15` 兜底。 |
| R278 全量日志复查 | 逐项审计 beta119 真机 `dune-selftest v6.12`、`dmesg`/`journalctl`、`kodi.log`/`kodi.old.log`、`dune-control.log`、`wifi-selfheal.log`、`/flash/boot-trace/`、gdb 线程栈与 22:15–22:21 五轮重启对照实验。除 R277 已修复的阻塞项外无新阻塞故障；gdb 残留 TID 11830 为 FastVFS `DeferredSessions::CleanupLoop()` 正常可回收线程；其余告警归类为 103 DHD 基线、上游 systemd/CoreELEC 启动噪声、测试脚本参数误写或 info 正常日志，无需追加固件改动。 |
| R279 虚拟环绕强化与迁移 | `vsurround_core.c/.h`：`VSURROUND_DELAY_MAX` 512→6144（30.0 ms@192k）、侧声道双抽头早期反射（全长 65% + 半延迟 35%）、新默认 standard `width=2.00 ambience=0.70 bass_mono_hz=180 decor_delay_ms=14.0 gain=0.90`、`upgrade_legacy_preset()` 加载时自动迁移旧预设精确元组（自定义不改）；`vsurround-ctl.sh` 新三档 light `1.50/0.35/8.0/0.95`、standard `2.00/0.70/14.0/0.90`、strong `2.00/1.00/18.0/0.86`，新增 `migrate_legacy_preset()` 落盘迁移 `/storage/.config/vsurround.conf`；`vsurround.conf.sample` 同步新默认且仍 `enable=0`。重编 `libasound_module_pcm_vsurround.so` 与 `dune-features` 脚本。 |
| 门禁同步 | `tools/emby-r146/compile_check_all.sh` 新增 `P_R277`，补丁总数 33→34；`scripts/smoke-test-dune` 同步补丁计数 34、新增 R277/R279 门禁；`tools/kodi-r243/test_volume_curve.py` 计数文案 33→34。 |
| 范围约束 | 仅更新 `kodi.bin`（R277）、`alsa-plugins-vsurround`（R279）、`vsurround-ctl.sh` 与 `vsurround.conf.sample`（R279）、补丁序列表与文档/门禁；`dune-control/default.py`、`kodi.service`、`dune-selftest v6.12`、内核 4.9.269、Image.lzo、DTB、103 `dhdpci.ko` overlay、ALSA 1.2.11、AML-AUGESOUND.conf stock 隔离与默认 stock 音频链路均不变。 |
| 版本同步 | `options` 升 `DUNE_RELEASE_TAG=1.0.1R1beta120`；新增 `release-notes-1.0.1R1beta120`（R277+R278+R279 段 + beta119 及以下历史归档）；`scripts/smoke-test-dune` 当前版本断言同步（`DUNE_RELEASE_TAG`、`REL` 文件名断言、README 版本断言、fake `os-release`）；保留 beta119 历史发布说明断言、R277/R279 历史注释与文档名；README 当前版本、补丁序列（134→135，共 34 个）与回执指向更新。 |

## 二、重要口径

- 内核仍为 Amlogic **4.9.269**；Kodi 内置补丁 **34 个**（101.50 → … → 134 → 135 → dovi），设备内核补丁 13 个、media_modules-aml 2 个；`CONFIG_DEBUG_ATOMIC_SLEEP=y`、`CONFIG_PANIC_TIMEOUT=5` 保留。
- 103 `dhdpci.ko` 是 R261 前的已知可启动配置（beta105/beta109-hotfix2 及 beta118/beta119 真机实测进桌面）：4.9.269 上约 133 行版本符号告警与 1 次 `__local_bh_enable_ip` WARNING（含 `end trace` 后第二段 `Call trace:` / `Exception stack`），非致命；selftest v6.12 仅在运行态确认 103 时做有界 info 归类，不掩盖其它崩溃信号。
- `kodi.bin` 相对 beta119 SHA256 由 `8c15eabd…` 变为 `44268084…`（R277 真实 C++ 源码改动，大小仍 29,535,504 B）；`libasound_module_pcm_vsurround.so` 由 `247888bf…` 变为 `d9bd88a0…`（R279 真实 DSP 改动，仍为 ELF 32-bit ARM EABI5，14,256 B）。
- `Image.lzo` `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985`、`dtb.img` `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`、`libasound.so.2.0.0` `473f5dda53bea1956b4327a801f8ec702b0a8ef4fb0d1ab81868466e0d4c0a47`、`dune-selftest.sh` v6.12 `d46501544f3cd262e7df598bda998e6df9a860906dbdc98e6df44b64667d6472`、`dune-control/default.py` `d0ce3962ea572afc248415cd48ff3b8977bb86dc10b6515b09babd5e9a8ed91c`、`kodi.service` `bab2103928071599f881bcd51de69bcbd6db806555ef30f316213132fb4eaa40` 均与 beta119 完全一致；`smp-affinity.sh` 默认关闭与 `boot-trace.sh` 取证脚本保留。
- 对外更新日志用户视角，不写编译/测试/补丁内部词；beta120 真机验收未执行，不冒充完成。

## 三、主机验证与 WB 增量编译执行记录

- 日志目录（WB 工作区相对路径）：`cache/beta120-build-20270101/`（`smoke_pre.log`、`compile_check_pre.log`、`release.log`、`mkimage.log`、`image_checks.log`、`gates_summary.log`、构建后 16 项门禁日志）。
- 构建前门禁：`smoke` `PASS=500 FAIL=0 SKIP=29`（远端已含 R277/R279 门禁，镜像级判据指向 beta119）；`compile_check` 34 补丁零 fuzz、48/48。
- 版本同步后：`smoke` `PASS=492 FAIL=0 SKIP=33`（beta120 产物未生成，8 项镜像级判据合理 SKIP）。
- `scripts/image release`：exit 0（13m26s；R277/R279 为 C 源码改动，触发 kodi 与 alsa-plugins-vsurround 重编）；`scripts/image mkimage`：exit 0（1m24s）。
- **镜像内必检（`image_checks.log`，61 项 ALL PASS）**：
  - `/etc/os-release` `VERSION="1.0.1R1beta120"`、`/etc/release-notes` 首行为 beta120，含 R277/R278/R279 与 v6.12 口径。
  - 构建树 `DVDInputStreamBluray.cpp` 含 `static BdCloseWorker* instance = new BdCloseWorker();` 且不含旧 `static BdCloseWorker instance;`；`compile_check_pre.log` 含「三十四个内置补丁」零 fuzz 与「三十四补丁全量编译检查」。
  - `kodi.bin` 相对 beta119 SHA256 变化且与构建产物一致；`libasound_module_pcm_vsurround.so` 相对 beta119 SHA256 变化、与构建产物一致且为 ELF 32-bit ARM EABI5。
  - `/usr/config/vsurround.conf.sample` 含 `enable=0`、`width=2.00`、`ambience=0.70`、`decor_delay_ms=14.0`、`gain=0.90`、`[R279]`；`/usr/lib/coreelec/vsurround-ctl.sh` 可执行（0755），含 `migrate_legacy_preset`、`P_WIDTH="1.50"`、`P_WIDTH="2.00"`、`P_AMB="1.00"`、`P_DELAY="14.0"`、`P_GAIN="0.90"` 与 R276 独立定时器。
  - `dune-selftest.sh` `SELFTEST_VER="6.12"` 且 SHA256 与 beta119 一致；`kodi.service` `TimeoutStopSec=15` 与 `[R276]` 保留；`dune-control/default.py` 含 `_finish_deferred_restart` 且不含内联 `--restart`。
  - **整个 SYSTEM 仅 1 份 `dhdpci.ko`**，路径 `usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko`，3,009,968 B，SHA256 `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`，版本串 `103.20.56.42(20260506-3)(ab62e2f)`；tar 内 `target/SYSTEM`（SquashFS）解包核验一致。
  - `smp-affinity.sh`、`boot-trace.sh`、ALSA 1.2.11、dtb.img、Image.lzo 与 beta119 一致；`AML-AUGESOUND.conf` 0 处 `vsurround`；`tar` 内 `target/SYSTEM.md5`（`7e463eb6b694294ce4911e04443e5bca`）、`target/KERNEL.md5`（`b7a048134ad6ec16886fd108dae4db15`）流式 md5 全量校验一致。
  - 说明：首次必检脚本的 `SELFTEST_SHA` 常量抄漏 16 位十六进制导致 1 项 FAIL，核对源码/镜像哈希一致后修正常量重跑，61 项全 PASS，非产物问题。

## 四、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/compile_check_all.sh` | 34 内置补丁零 fuzz、48/48 通过（rc=0，含 R277 对 `DVDInputStreamBluray.cpp` 真实交叉编译） |
| `python3 -m py_compile` / `python3 tools/dune-control-r272/test_vsurround_menu.py` | 通过 / 通过 |
| `packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` | `vsurround host tests: all PASS`（含新默认值、30ms 缓冲、旧预设迁移、自定义不迁移） |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0（以 `bash` 执行） |
| `scripts/smoke-test-dune` | PASS=500 FAIL=0 SKIP=29（含 R277/R279 门禁与 34 补丁计数） |
| `scripts/lint.sh -v` / `scripts/verify-kdk --strict` | FAIL=0 SKIP=0；errors=0 warnings=0 muted=0 |
| `scripts/verify-skin-clean.py` / `scripts/skin_button_contract.py` | PASS / PASS（78 checks） |
| `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过 |
| `scripts/ci-local.sh` / `scripts/audit-extra-scope.sh` | FAIL=0 SKIP=0 |
| `scripts/check-r219-dtb.py --selftest` | OK（dtc 1.4.5 / 1.7.0） |
| `git diff --check` / 仓库 `.orig/.rej` 扫描（排除 `build.*`） | rc=0 / 0 项 |

## 五、发布产物与站点上线回填（2027-01-01）

| 文件 | 大小（B） | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta120.tar` | 274,329,600 | `e5f6c4d1ff81a423e746a5bf1b57ab092171a0ad3f6de795f56d62833b8e153c` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta120-Generic.img.gz` | 250,561,090 | `97e123f2ad3105ffb5dac54ff8c5803e53a9c8c5e1be4c2be71ca84414428c43` |
| 镜像内 `dhdpci.ko`（103.20.56.42，唯一） | 3,009,968 | `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67` |
| 镜像内 `dune-selftest.sh` / 站点 `dune-selftest.txt`（v6.12） | 211,129 | `d46501544f3cd262e7df598bda998e6df9a860906dbdc98e6df44b64667d6472` |
| 镜像内 `kodi.bin`（R277 真实源码改动） | 29,535,504 | `44268084b35d8d4e67752451f7fee9c341468585fad5a081a5608e60232453b2` |
| 镜像内 `libasound_module_pcm_vsurround.so`（R279 真实 DSP 改动） | 14,256 | `d9bd88a06dcf94f6c336a2bf8d434df8918f090ee1cd666e647fd8776b1c37c8` |
| 镜像内 `vsurround-ctl.sh` | 15,072 | `8b6b438b62a2302471fa73bf248b2a57d0bfa82e7bc321e77f2bfb741ef52089` |
| 镜像内 `vsurround.conf.sample` | 1,751 | `85924c6deca39bbbd73226b97cb86012dcb313e32b9fca0cc4e196bdc6c0bda8` |
| 镜像内 `dune-control/default.py` | 91,615 | `d0ce3962ea572afc248415cd48ff3b8977bb86dc10b6515b09babd5e9a8ed91c` |
| 镜像内 `kodi.service` | 1,089 | `bab2103928071599f881bcd51de69bcbd6db806555ef30f316213132fb4eaa40` |

- 站点（WB 工作区相对路径）`firmware-site`：发布页、对外更新日志 `DuneHD-ProVision4K-更新日志.md`（新增 beta120 用户视角章节、beta119 标历史版本）、真机回归矩阵（新增第 44 条 R277+R278+R279 验收）、`log-paths.html`、独立自检脚本 `dune-selftest.txt` 同步 beta120 / v6.12；beta119 旧包撤下（404），beta112 仍标注已撤下勿用。
- 线上校验：发布页、日志路径页、`dune-selftest.txt` 与 beta120 双包 HTTP 200，beta119 旧包 HTTP 404；线上首页显示 `1.0.1R1beta120`、`dune-selftest.txt` 为 `SELFTEST_VER="6.12"`。

## 六、当前遇到的问题与后续如何处理（延续 R277 / R278 / R279）

1. **beta120 真机验收未执行（最高优先级）**：beta119 真机已确认进桌面、播放正常，但 beta120 的 R277 退出死锁修复与 R279 虚拟环绕新预设/迁移尚未在真机刷入后复验，不得冒充完成。按回归矩阵第 44 条与 `docs/wb-followup-R277.md`、`docs/wb-followup-R279.md` 优先验证：播放 UHD 蓝光 ISO ≥10 秒后切换虚拟环绕或 `systemctl restart kodi.service`，`journalctl -u kodi.service` 4–8 秒完成 `Deactivated successfully` → `Started kodi.service`，无 `stop-sigterm timed out` / `SIGKILL` / `Failed with result 'timeout'`；空闲/MKV/UHD ISO 连续 3 次循环全部通过。
2. **虚拟环绕旧配置迁移与新听感**：升级后检查 `/usr/lib/coreelec/vsurround-ctl.sh status` 为 `standard width=2.00 ambience=0.70 bass_mono_hz=180 decor_delay_ms=14.0 gain=0.90`，`/storage/.config/vsurround.conf` 旧 `1.45/0.30/0.35/0.95` 已迁移且 `enable` 保持原值；自定义配置不变。若当前真机仍为 `enable=0/override absent`，执行 `vsurround-ctl.sh on --restart` 后 A/B 切换 开/关/轻/标准/强，确认标准明显宽于 beta119、对白居中、无爆音削波，PCM `S16_LE 2ch 48000 RUNNING` 且 maps 含插件。
3. **若 R277 后仍出现退出超时**：回传完整 `journalctl -u kodi.service`、`kodi.old.log`、`kodi.log`、`gdb` 线程栈（如有）及 `/flash/boot-trace/`，确认是否为新的独立退出卡点；R278 已确认 `FastVFS DeferredSessions` 清理线程在正常路径可 join 回收，不应再作为死锁处理。
4. **103 模块已知副作用与 WiFi 长播风险（有意取舍）**：133 行版本符号告警 + 1 次 `__local_bh_enable_ip` WARNING 及其后 `Call trace:`/`Exception stack` 属已知基线，selftest v6.12 仅在确认运行态 103 时归类 info；`smp-affinity.sh` 默认关闭保留，需观察长播/高负载下 R251 WiFi soft lockup 风险是否回归。
5. **beta119 已知非阻塞项（R278 归类，无需本轮修改）**：首载重试自愈链、103 模块 `dhd_tcpack_suppress_set 397: already set to 0` 重复打印、`KODI_AE_SINK env variable is deprecated`、systemd/udevd BPF 与 credstore 启动噪声、一次 `udevadm Unknown device "/sys/bus/sdio/devices/*"` 空 glob、Samba 首次创建 `smbpasswd`、`CServiceAddonManager failed to stop inputstream.ffmpegdirect` info 提示、测试脚本 `Player.GetProperties` 参数误写。均不影响功能与自检 `FAIL=0 WARN=0`。
6. **异常回退**：虚拟环绕异常菜单关闭或 SSH `vsurround-ctl.sh off --restart`，或删除 `/storage/.config/vsurround-asound.conf` 后重启；默认启动异常按 R268/R273/R274 回传 `dmesg`/`kodi.log`/`/flash/boot-trace/`。beta112 已撤下勿用，beta113 为稳定回退版。

## 七、真机验收清单（刷入 beta120 后逐项回填）

1. **蓝光 ISO 后干净退出（R277 核心）**：播放《双子杀手》2160p TrueHD UHD ISO ≥10 秒后，通过 DuneHD 增强功能切换虚拟环绕开/关（或直接 `systemctl restart kodi.service`）；`journalctl -u kodi.service` 出现 `Stopping kodi.service...` → `Deactivated successfully` → `Started kodi.service`，全程约 4–8 秒；不得出现 `State 'stop-sigterm' timed out. Killing.`、`Killing process ... SIGKILL`、`Failed with result 'timeout'`；`kodi.old.log` 无 `script didn't stop in 5 seconds`；空闲/MKV/UHD ISO 各重启一次，连续 3 次循环全部通过。
2. **旧预设迁移与新默认值（R279 核心）**：升级后 `vsurround-ctl.sh status` → `vsurround-preset: standard width=2.00 ambience=0.70 bass_mono_hz=180 decor_delay_ms=14.0 gain=0.90`；`/storage/.config/vsurround.conf` 旧 `1.45/0.30/0.35/0.95` 已迁移为新 `2.00/0.70/14.0/0.90`，`enable` 保持原值；自定义配置保持不变；菜单显示与实际 status 一致。
3. **听感与播放链路**：`vsurround-ctl.sh on --restart`，A/B 切换 开/关/轻/标准/强，标准明显宽于 beta119、对白居中、无爆音削波；`/proc/asound/card0/pcm0p/sub0/hw_params` 为 `S16_LE / channels: 2 / 48000 / RUNNING`，`/proc/$(pidof kodi.bin)/maps` 含 `libasound_module_pcm_vsurround.so`，`kodi.log` 无 ALSA 报错/decoder timeout。
4. **启动与 DHD/WiFi**：连续冷启动/重启 3 次进入主界面，`/flash/boot-trace/boot-<n>.log` 有 M1/M2/M3 与 `DESKTOP REACHED`；`dmesg | grep 'Dongle Host Driver, version' | tail -1` 为 `103.20.56.42`；`lsmod | grep dhdpci` 驻留；`wlan0` 存在且 WiFi 可扫描/连接；`wifi-selfheal.log` 无 FAIL。
5. **自检与健康**：`sh /usr/lib/coreelec/dune-selftest.sh --no-bundle` → `FAIL=0 WARN=0`；`[PASS] 内核日志错误扫描`、`[PASS] R274 DHD 启动优先回退`；`R261 DHD 驱动匹配` 为 info（已知 103 基线）；无 `kodi_crash.log`，`systemctl --failed` 为空。
6. **边界**：回归矩阵第 44、43、42、41、40、39、38、37、36、35、34、33 条逐项通过，未测项标明未执行；103 已知基线不得当成新故障。
