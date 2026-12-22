# R212：v5.2 真机日志包全量复查、问题分类与修复报告

日期：2026-12-22  
分析对象：用户 2026-12-22 19:05 上传的 `dune-logs-v5.2-20261222_190544.tar.gz`（真机 `1.0.1R1beta74`，内核 `4.9.269`，Kodi 21.3）  
关联：`docs/wb-followup-R212.md`、`docs/fix/R211_fastvfs_iso_stream.md`、`docs/fix/R196`（rc156 DefaultBackground 修复记录见皮肤 changelog）、`projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/patches/0001-filteredmovies-sqlite-lock-resilience.patch`

## 一、结论摘要

1. **本轮没有发现新的固件功能性故障**；当前启动（boot #6，beta74）处于“电视未接/无 HDMI EDID”状态：`disp_cap` 为空，R164 `aml-wait-for-dispcap.sh` 按设计最多等待约 91 秒，自检在 uptime 83 秒时运行，所以 `kodi.service=activating`、尚无 `kodi.bin` 是正常等待期，不是 Kodi 启动失败。
2. **v5.2 自检的 1 个 FAIL、2 个 WARN 均为误判**（Kodi 进程、`/flash` rw、旧日志 `ProbeResolutions`/0 TTF）；另有 WiFi 运行时国家码 `iw reg get=country 00` 误报（dmesg 已显示 dhd 驱动设置 CN）。
3. **日志包内 `kodi.log`/`kodi.old.log` 都是升级前 beta71 的旧日志**（19:00 启动后收到 POSIX signal 退出，随后升级 beta74；beta74 的 Kodi 尚未启动，未产生新日志）。旧日志里的 `DefaultBackground`、FilteredMovies `database is locked`、R211 之前的 ISO 卡顿/双层缓存报错均已由 rc156 / FilteredMovies 补丁 0001–0007 / 补丁 109 修复，**但不能用这两份旧日志验证 beta74 修复效果**。
4. **当前源码确实还存在 3 个脚本级问题并已修复**：
   - `device-guard.sh` 在启动早期 `/flash` 仍只读时写状态报 `Read-only file system`，且状态文件实际丢失；
   - `dovi-loader.sh` 无条件 `mount /dev/vendor`，CoreELEC 无该设备，journal 每次开机报错；
   - `dune-selftest.sh v5.2` 将 EDID 等待期判 FAIL、将 boot-trace 有界取证期 `/flash` rw 判 WARN、将 dhd CN 误判为 WiFi 国家码异常、不会识别升级前旧 `kodi.log`、MyVideos 查询失败不输出异常类型。
5. 以上已在 R212 修复，`dune-selftest` 升至 **v5.3**；源码目标版本升为 **1.0.1R1beta75（待 WB 构建）**，完整镜像与真机复测由 WB/用户侧完成。

## 二、日志包覆盖范围（全部 17 个成功采集文件 + 9 个 MISS 项）

| 文件 | 内容/结论 |
|---|---|
| `00_MANIFEST.txt` | 采集成功 17 / 缺失 9；缺失项为未启用/未产生（crash、dune-control、aipq、dovi5.1、dovi5.conf、device-guard.status/model、skin/ wifi .old），非错误 |
| `dune-selftest-v5.2-20261222_190544.txt` | `PASS=113 WARN=3 FAIL=1`；FAIL/2 WARN 已确认误判，见下表 |
| `journalctl.txt` | 1548 行；除 systemd 基线 ro 提示外，仅 `device-guard` 2 行 ro 写失败与 `dovi-loader` mount 1 行属本固件脚本问题（已修）；其余为正常启动服务/内核日志 |
| `dmesg.txt` | 1189 行；44 行白名单内核噪声 + 8 行 WiFi 首载失败已由 step0 向上电复位自愈；Mali/dovi5/dhd CN/声卡均正常 |
| `kodi.log` | 292 行，**beta71 旧日志**（19:00:56–19:01:33，POSIX signal 退出）；为升级 beta74 前最后一次旧启动，无播放记录 |
| `kodi.old.log` | 754 行，**beta71 旧日志**（2026-12-21 19:57–21:36）；包含旧版 ISO 播放、DefaultBackground、FilteredMovies 锁库日志（见 §三 已修复项） |
| `boot-1.log`（boot-6） | 当前 beta74 启动；`boot_status=OK`，uptime 83s 时 `kodi_alive=0 crashes=0`，因无 EDID 处于 R164 等待期，非崩溃 |
| `boot-2.log`（boot-5） | 上一启动（kernel Dec 19 / beta71）`boot_status=OK`，M2 kodi_first_alive=113.63s，最终正常进入 Kodi |
| `boot-3.log`（boot-4） | 更早启动 `boot_status=OK`，M3 desktop=26.43s，boot-trace 正常停止 |
| `dovi5.log` | `dovi5.ko` 已加载并准备完成，正常 |
| `audio-passthrough-policy.log` | `aud_cap=PCM 2ch`（当前为 PCM-only 电视/无 EDID），`applied ok=5 skip=3 fail=0`；3 个 `-32602` 为 eac3/dtshd/truehd 在隐藏/不支持状态下的预期 skip（R164 已定义） |
| `wifi-selfheal.log` | 最新段 `OK: wlan0 present ... MAC=10:2c:6b:fd:fa:0e`，`operstate=up`，正常 |
| `skin-selfheal.log` | `skin=skin.bluray`、webserver/cn-defaults heal 完成，正常 |
| `fw_printenv.txt` / `lsmod.txt` | U-Boot 环境与模块清单完整；`dovi5`/`dv_compat_shim`/`btbcm`/`hci_uart` 已加载，正常 |
| `guisettings.xml` / `skin_settings.xml` | runtime 配置与主题设置，正常；不涉及本次问题 |
| `ce-debug_info.txt` | 证明 beta71→beta74 升级成功（`Found new .tar archive / Checking SYSTEM.md5 OK / Updating dtb.img`）；含 boot-trace/init 日志，无升级失败 |

## 三、分类表：正常 / 已修复 / 既有已修 / 未修复项

### A. 正常（无需处理）

| 项 | 证据 | 判定 |
|---|---|---|
| beta71→beta74 升级 | `ce-debug_info.txt` init-previous：tar 校验 OK、dtb 更新；`/etc/os-release` beta74；selftest 读到 rc166 / dune-control 1.0.14 | 正常 |
| 内核/设备树/引导 | `boot-1.log` dmesg：kernel 4.9.269 Dec22、dtb 型号正确、boot_status=OK | 正常 |
| WiFi/蓝牙/网卡 | MAC、固件、nvram、hci0、wlan0 up、dhd CN | 正常 |
| dovi5 | `dovi5.log`、lsmod | 正常（仅 mount 报错需降噪，见 B） |
| 音频直通 | PCM 2ch 下 `ok=5 skip=3 fail=0`，skip 为隐藏项预期行为 | 正常 |
| 皮肤/自愈 | `skin-selfheal.log` 全 ok；skin rc166 安装 | 正常 |
| boot-trace #4/#5 启动 | 最终 Kodi alive、desktop reached、boot_status=OK | 正常 |
| 缺失 9 个日志 | MANIFEST 标明“未启用/未产生”；`device-guard.status/model` 缺失是 B1 写失败所致，已修 | 正常/已修 |

### B. 本次发现并已修复（源码改动）

| 序号 | 问题（日志证据） | 根因 | 修复 |
|---|---|---|---|
| B1 | `journalctl.txt:844/846` `device-guard.sh: line 112/67: /flash/device-guard.status|model: Read-only file system`；MANIFEST 缺这两个文件 | 启动早期 `/flash` 仍 ro，脚本重定向写入直接失败 | `device-guard.sh`：写前探测 `/flash` 可写，不可写写 `/run/device-guard.status|model` 兜底；`--status/--reset` 与 selftest 打包同时兼容 `/flash` 和 `/run` |
| B2 | `journalctl.txt:1384` `dovi-loader: mount: /android/vendor: special device /dev/vendor does not exist` | CoreELEC 无 Android vendor 分区，`load_dovi_ng()` 无条件 mount | `dovi-loader.sh`：仅在 `[ -b /dev/vendor ]` 时挂载；dovi5.ko 加载逻辑不变 |
| B3 | v5.2 FAIL `Kodi 进程`（`kodi.service=activating`、无 kodi.bin） | 无 EDID → `disp_cap` 空 → R164 最多等 91s；自检 uptime 83s 时仍在等待 | v5.3：Kodi 未运行且 disp_cap 空/服务 activating 时降为 WARN 并说明等待 EDID；8080 探测跳过；uptime/服务状态判断 |
| B4 | v5.2 WARN `/flash 挂载状态 rw` | boot-trace 最长 180s 有界取证，自检在 83s 时仍处于取证期 | v5.3：boot-trace active 或 uptime<190 时记 info（180s 后自动回 ro），否则才 WARN |
| B5 | v5.2 WARN `ProbeResolutions failed` / 0 TTF | 来源为升级前 beta71 旧 kodi.log | v5.3：识别 kodi.log 的 `Running on ...: <版本>` 与当前 `FW_VERSION` 不一致→标“升级前旧日志”并跳过旧日志判定；新增 `fzltdhk.ttf` 大小/可读与 `arial.ttf` 检查 |
| B6 | selftest `WiFi 国家码(运行时)` 显示非 CN | `iw reg get` 为 cfg80211 全局 `country 00`，而 dmesg 已 `dhd_conf_set_country: CN` | v5.3：优先从 dmesg `dhd_conf_(set|read)_country` 判 CN → PASS；否则再回退 `iw reg get`；均无仅提示人工核对 |
| B7 | selftest `MyVideos DB 读取失败/被占用` 无具体原因 | Python 异常被统一吞成同一提示；只读 WAL 库可能因缺 -shm 写权限失败 | v5.3：输出 `ERR:<异常类型>`；`mode=ro` 失败时用 `mode=ro&immutable=1` 只读回退 |
| B8 | selftest 打包缺 device-guard 状态 | 只找 `/flash` | v5.3：优先 `/flash`，缺失时采集 `/run` 兜底文件 |

### C. 旧日志中存在、当前源码已修复（既有修复，需 beta74 真机新日志复核）

| 旧日志问题 | 来源版本 | 当前源码状态 | 证据 |
|---|---|---|---|
| `Skin has invalid include: DefaultBackground inside <controls type="" id=""> at line 14`（kodi.old.log 3 次） | beta71（rc153 之前） | **已修复**（R196 / rc156）：`Includes.xml` 真正定义 `DefaultBackground`，`verify-skin-clean.py` 登记为外部插件依赖 include | 当前皮肤为 rc166；`Includes.xml:1524 <include name="DefaultBackground">`；changelog rc156 记录 |
| `[plugin.video.filteredmovies] SQLite video library: database is locked`（kodi.old.log 2 次） | beta71（1.6.3） | **已修复**：补丁 0001 重试 + JSON-RPC 回退；0003/0004/0006/0007 后续审计优化；当前 1.6.7 + 0007 | `0001-filteredmovies-sqlite-lock-resilience.patch`：1.5s timeout、5 次退避重试、locked 时 JSON-RPC fallback |
| `FastVFS: open failed` / `GetDirectory - Error getting udf://...` / `no scannable .m2ts` / `enable Bluray ISO cache` / `CBlurayIsoCache stop` 等 ISO 播放报错 | beta71 | **已修复**：补丁 109（R211）在 FastVFS 上跳过 `CBlurayIsoCache`、跳过 ISO ActiveArea 扫描、ISO 直取、PSR15 全解码集 | `kodi-109-r211-fastvfs-iso-stream.patch`；beta74 已构建并含五条关键字符串（见 BETA74 回执） |
| `ProbeResolutions failed` / 0 TTF | beta71 无 EDID 启动 | 旧日志已过时；当前 beta74 在 EDID 接入后由 R164 自动重启 Kodi 重载字体 | selftest v5.3 会跳过旧日志误判，并在新日志中核对字体/分辨率 |

### D. 仍需真机/后续验证（未能在本机闭环）

| 项 | 状态/说明 | 下一步 |
|---|---|---|
| beta74 下 ISO/MKV 真机播放新日志 | 日志包没有 beta74 Kodi 启动后的 kodi.log（Kodi 未启动），无法确认 R211 实际生效日志 | 接好 HDMI/电视，待 Kodi 启动，复测 39/59/91GB ISO 与 MKV，抓新日志核对 §C R211 五项日志 |
| `DefaultBackground` / FilteredMovies 锁库在 rc166/1.6.7 真机是否复现 | 源码已修，但需新 kodi.log 确认 | 上述新日志中搜索 `DefaultBackground`、`database is locked`、`SQLite video library busy` |
| `device-guard` / `dovi-loader` 真机效果 | 已改源码，尚未随镜像下发（当前用户仍是 beta74 镜像） | WB 构建 beta75 后升级抓 journal，确认 0 条 ro/mount 报错 |
| HDMI EDID 未接入 | 环境问题（电视未开/未接），非固件缺陷 | 保持电视开机/接好 HDMI；R164 自动重启 Kodi |
| `systemd-tmpfiles /etc/credstore` ro 提示 | 上游 CoreELEC 基础镜像行为，无用户可见影响 | 不修改上游基础行为（可归为已知基线噪声） |

## 四、R212 源码修改清单

1. `packages/addons/script/dune-features/scripts/device-guard.sh`
   - `/flash` 可写探测 + `/run/device-guard.status` / `.model` 兜底；`--status`、`--reset`、日志打包兼容双路径。
2. `projects/Amlogic-ce/packages/linux-drivers/amlogic/opentee_linuxdriver/scripts/dovi-loader.sh`
   - `if [ -b /dev/vendor ]; then mount ... fi` 守卫。
3. `packages/addons/script/dune-features/scripts/dune-selftest.sh`（**v5.2 → v5.3**）
   - EDID/等待期、boot-trace 有界取证、dhd 国家码、旧 kodi.log 版本识别、字体资源检查、8080 未运行跳过、MyVideos 异常类型 + immutable 回退、device-guard `/run` 打包。
4. `projects/Amlogic-ce/devices/Amlogic-ng/options`：`DUNE_RELEASE_TAG` → `1.0.1R1beta75`。
5. 新增 `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta75`。
6. `scripts/smoke-test-dune`：30t/30u 对齐 beta75，新增 30v R212 门禁。
7. `README.md`：当前版本/自检版本/文档导航更新；历史 beta74 回执不改写。

## 五、验证与门禁（提交前实际执行）

| 门禁 | 结果 |
|---|---|
| `sh -n device-guard.sh dovi-loader.sh dune-selftest.sh` | 通过 |
| 基于 v5.2 日志重建 sysroot 跑 v5.3 | 旧 kodi.log 版本（beta71≠beta74）被识别并跳过；`/flash` 83s/uptime<190 记“启动收尾中”info；`PASS=12 WARN=27 FAIL=0`（WARN 为最小 mock 缺少硬件/服务文件）；dhd CN 逻辑已由静态断言覆盖 |
| `bash scripts/smoke-test-dune` | **PASS=319 FAIL=0 SKIP=113**（开发机无镜像产物，镜像级判据 SKIP；30v R212 通过） |
| `bash scripts/lint.sh -v` | **FAIL=0 SKIP=1**（Python/pyflakes/flake8/pylint/black/mypy、Shell/bash/dash/shellcheck、C/cppcheck/clang-tidy/ASan+UBSan、kdk 全过；仅缺 aarch64 交叉 ASan 工具） |
| `bash scripts/verify-kdk --strict` / 皮肤门禁 | `verify-kdk --strict` errors=0/warnings=0/muted=0；`skin_audit.py` 全部通过（focus 203）；`verify-skin-clean.py` PASS（字符串无死项等）；`skin_button_contract.py` PASS 78 checks |
| `compile_check_all.sh` | 本机无 Kodi tar/构建树，SKIP 退出 3；beta75 未改 Kodi 补丁，WB 按原有 101.50→109+dovi 序列构建，仍需真实执行 |

## 六、结论

- 本次日志包暴露的**当前源码未修复问题只有 3 个脚本级问题（B1/B2/B3–B8 自检误报）**，已全部源代码修复并通过离线门禁；没有发现需要改 Kodi/皮肤的新的功能缺陷。
- 旧 beta71 日志里的皮肤 include、FilteredMovies 锁库、ISO 缓存/扫描报错均已在既有版本修复，需用 beta74/75 真机新 `kodi.log` 做最终确认。
- 完整镜像构建、`dune-selftest v5.3` 随镜像下发与真机复测由 WB 按 `docs/wb-followup-R212.md` 闭环；独立使用 v5.3 脚本可在 beta74 上先复测自检降噪。
