# R164 下一轮执行文档（beta68 clean 重编、发布与真机验收）

日期：2026-12-19
分支：`coreelec-21-cpm`
基线：`8b64ff4818` + R164 修复提交（见 `docs/fix/R164_BETA67_BOOT_CRASH_FIX.md`）
当前线上问题版本：`1.0.1R1beta67`（**有致命 `kodi.bin` ABI 缺陷，应立即撤下/停止分发**）
目标：WB 在构建机 **clean build** 出 `1.0.1R1beta68`，完成本文件全部 P0 门禁与真机验收后再上线。

> 本文件只列 WB 必须执行的动作、命令和验收标准；不再复述全部根因，根因与证据见 `docs/fix/R164_BETA67_BOOT_CRASH_FIX.md`。

---

## 一、P0（阻塞发布，全部完成才可上线 beta68）

### P0-01 撤下 beta67、冻结基线

1. 站点下线/替换 `1.0.1R1beta67` 下载与发布说明，公告“beta67 存在启动后遥控/按键崩溃与向导无焦点问题，请勿刷入；已刷用户按下方应急或等待 beta68”。
2. 构建机拉取最新：
   ```bash
   git fetch origin coreelec-21-cpm
   git checkout coreelec-21-cpm && git pull --ff-only
   git log --oneline -5   # 必须包含 R164 修复提交
   bash scripts/lint.sh -v   # 期望 FAIL=0 SKIP=0（构建机工具齐全时）
   bash scripts/smoke-test-dune  # 期望 FAIL=0，34i R164 全 PASS；SKIP 逐条说明
   ```
3. 归档本机 `lint.sh` / `smoke-test-dune` 原始输出；本机 `SKIP=1`（缺 aarch64 ASan 交叉工具链）需在构建机清零。

### P0-02 Kodi clean build（禁止增量/缓存复用旧目标文件）

beta67 事故直接由删除 Kodi stamp/source 后增量复用旧目标文件 + LTO 触发，**beta68 的 Kodi 必须 clean build**：

```bash
# 1) 确认工作区已包含 R164 package.mk（PKG_KODI_USE_LTO=""、-fno-lto -fno-ipa-icf）
grep -nF 'PKG_KODI_USE_LTO=""' projects/Amlogic-ce/packages/mediacenter/kodi/package.mk
grep -nF -- '-fno-lto -fno-ipa-icf' projects/Amlogic-ce/packages/mediacenter/kodi/package.mk

# 2) 彻底清理 Kodi 包构建目录、解包源码、stamp 与旧产物（按构建机实际 build 路径）
#    示例（PROJECT/DEVICE 以构建机实际为准）：
rm -rf build.*/build/kodi-e0614* build.*/sources/kodi/kodi-e0614* \
       build.*/stamps/kodi/* build.*/packages/mediacenter/kodi/*
# 建议本次关闭 ccache，避免复用任何旧 Kodi 目标文件：
export CCACHE_DISABLE=1

# 3) 全量 release + mkimage（不要只跑增量编译）
env PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release 2>&1 | tee /tmp/r164-release.log
env PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image mkimage 2>&1 | tee /tmp/r164-mkimage.log
```

构建日志必须出现/满足：
- `[R164] Kodi: disable LTO + IPA-ICF (avoid GCC ICF mis-merge; see verify-kodi-bin.py)`；
- `[R164] kodi.bin ABI 门禁 PASS: PersistSettings=0x... size=..., D2=0x... size=...`（由 `post_makeinstall_target` 强制输出，失败会中止构建）；
- 无 `[R164][FAIL] kodi.bin ABI 门禁未通过`、无 `[R164][WARN] wizard focus patch failed`、无 `[R158][WARN] wizard ui patch failed`；
- 构建 RC=0，无编译 error；`kodi.bin` 必须来自本次 clean build（记录其 MD5、大小、`readelf -sW` 中 `CPeripheral::PersistSettings(bool)` 的 `st_size > 0` 且与 `~CPeripheral` 不同址）。

**构建机自检命令（不依赖本机脚本）**：
```bash
KODI_BIN=<本次构建树/镜像内的 usr/lib/kodi/kodi.bin>
python3 projects/Amlogic-ce/packages/mediacenter/kodi/scripts/verify-kodi-bin.py "$KODI_BIN"
# 期望 exit 0 且打印 [R164] kodi.bin ABI 门禁 PASS
readelf -sW "$KODI_BIN" | grep -E 'PersistSettingsEb|CPeripheralD[12]Ev'
# 期望 PersistSettings size > 0，且 value 与 D1/D2 不同
```
> 不允许把 FAIL 当 WARN 跳过，不允许 `|| true` 掩盖门禁失败。

### P0-03 其他 R164 修复项构建/产物确认

1. **CoreELEC-settings 向导焦点补丁**：构建日志出现 `[R164] service-CoreELEC-Settings-wizard.xml: 向导 1500/1501 焦点可见性补丁成功`（或幂等跳过），且镜像内 `usr/share/kodi/addons/service.coreelec.settings/resources/skins/Default/1080i/service-CoreELEC-Settings-wizard.xml` 的 `button 1500/1501` 只保留静态 `<visible>true</visible>`，无 `Control.GetLabel(1500/1501)`。
2. **kodi.sh / dispcap**：镜像内 `/usr/lib/kodi/kodi.sh` 含 `run_limited()` 与 `kodi-dispcap-pending` 监听；`/usr/lib/kodi/aml-wait-for-dispcap.sh` 含 `TIMEOUT=90`、`PENDING_MARKER`；`/usr/lib/kodi/verify-kodi-bin.py` 已安装且可执行。
3. **boot-trace**：镜像内 `/usr/lib/systemd/system/boot-trace.service` 含 `Conflicts=shutdown.target`、`Before=shutdown.target`、`TimeoutStopSec=5`；`boot-trace.sh` 含 `MAX_TRACE_SECONDS=180` 与 `TRACE TIMEOUT`。
4. **audio-hotplug**：镜像内 `/usr/share/kodi/addons/script.dune-features/resources/scripts/audio-hotplug.py`（按实际安装路径）含 `skips`/`is_ignored_setting_error`/`apply_policy`；`--self-test` 应 PASS。
5. **selftest**：镜像内 `dune-selftest.sh` 版本为 `5.0`，含 `20h. R164` 检查项。
6. 全语言门禁：`bash scripts/lint.sh`（目标 `FAIL=0 SKIP=0`）、`tools/emby-r146/compile_check_all.sh`（16/16）、`compile_check_dvl5.sh`（2/2）、Emby 54/54、FastVFS 36/36 全部归档原始输出；任一 SKIP 必须写明原因与补装计划，不得算 PASS。

### P0-04 真机验收矩阵（beta68 必须逐项打勾，记录日志）

前置：分别覆盖**全新刷机**和**从 beta66/beta67 OTA** 两条路径；测试前备份数据；准备 beta66 镜像作回滚。

| 编号 | 场景 | 操作 | 通过标准 |
|---|---|---|---|
| T1 | 首次刷机向导 | 全新刷机进入向导，遥控上下左右/OK 操作 SSH/SMB、时区、完成页 | 首屏即有焦点；可移动/选择/完成向导；`kodi.log` 无 `Control 1500 ... has been asked to focus`；向导项文字位置正常。 |
| T2 | 遥控/按键稳定性 | 向导完成后，连续按遥控方向/OK/返回 100 次以上；快速左右切主页 30 秒；播放中快速切集/返回/停止 10 分钟 | 不崩溃、不卡顿、不重启、不黑屏；`kodi_crashlog*` 无新文件；`ps` 中 kodi.bin PID 不反复变化。 |
| T3 | 二进制门禁运行态 | 真机执行 `python3 /usr/lib/kodi/verify-kodi-bin.py /usr/lib/kodi/kodi.bin` | exit 0，PASS；`dune-selftest.sh` v5.0 的 `Kodi ABI 门禁` 为 PASS。 |
| T4 | 冷启动无 EDID | 电视关闭/拔 HDMI 冷启动设备，待 Kodi 兜底启动（约 90s 后）再开电视/接 HDMI | 不出现永久无字；`disp_cap` 恢复后 Kodi 自动重启（kodi.log 新实例 `Loaded 12 TTF`，无 `ProbeResolutions failed`/`Loaded 0 TTF`）；`dune-selftest.sh` 无对应 FAIL。 |
| T5 | 崩溃处理不卡死 | 模拟/触发一次 Kodi 崩溃（或在测试镜像用 debug 方式验证 gdb 超时逻辑；不破坏用户数据） | `kodi.service` 在 gdb 看门狗（25s/45s）后继续走崩溃处理并自动重启，不再 100% CPU 无限卡死；`/storage/.kodi/temp` 无残留 gdb 进程。 |
| T6 | 关机和重启 | 正常关机、重启、播放中退出/待机各 3 次；记录耗时 | 关机能正常停止 boot-trace（5s 内），`/flash` 不被长期 remount,rw；无 FAT dirty/异常断电提示；重启后可进入桌面且无新 core。 |
| T7 | 音频热插拔日志 | PCM-only 电视下播放本地/Emby 视频并切换音轨 | `audio-passthrough-policy.log` 出现 `applied ok=... skip=3 fail=0`，`audio-last-cap` 正常更新，不反复刷屏失败；有音频输出。 |
| T8 | 自检 v5.0 | 真机运行 `dune-selftest.sh`，保存完整报告 | `dune-selftest v5.0`；ABI 门禁/字体/分辨率/向导焦点/gdb 进程项 PASS；FAIL=0（WiFi country 等已知 WARN 如实记录）。 |
| T9 | 原 R163 DV L5 回归 | 4K DV + SRT 字幕，mode=1 / mode=0 / mode=2 切换，台词间隙轮询 `/sys/module/amdolby_vision/parameters/dolby_vision_subtitles` | beta67 已上线的 DV L5 修复不回退：mode=1 字幕轨开启期间保持 Y，关闭字幕回 N。 |
| T10 | 原 Emby/FastVFS/本地 NAS 回归 | 按 `docs/wb-handoff-consolidated-R159.md` P0-06/P0-07 抽测：Emby 登录/播放/续播/切集、本地 NAS SMB/NFS 4K 播放与暂停快进、缓存策略 `filecache.buffermode=4` | 无崩溃/卡死/OOM；FastVFS 日志与缓存日志符合 R151/R163 口径；Emby 密码 OTA 清理正常。 |

人工真实播放测试必须保留：测试时间、片源类型（本地 NAS / Emby / 4K HDR/DV / SRT/PGS）、操作步骤、耗时、是否复现、`kodi.log`/`dune-selftest` 输出与 `dmesg`（如有异常）。

### P0-05 构建产物归档与上线检查

归档以下文件到发布记录：
- `1.0.1R1beta68` tar/img.gz SHA256、大小、构建时间、commit hash；
- 构建日志片段：`[R164]` 标记、`[R164] kodi.bin ABI 门禁 PASS`、CoreELEC-settings `[R164]` 向导补丁成功；
- `verify-kodi-bin.py` 对 beta68 `kodi.bin` 的原始输出（exit 0）；
- `scripts/lint.sh -v`、`smoke-test-dune`、`compile_check_all.sh`、`compile_check_dvl5.sh`、Emby/FastVFS 原始输出；
- 真机 T1–T10 记录与自检 v5.0 报告；
- 站点上线后回读一致（文件 SHA256 与发布记录一致），发布说明写明“修复 beta67 的 LTO/ICF 按键崩溃、向导焦点、无 EDID 字体、gdb 卡死、boot-trace 关机与 audio-hotplug -32602”。

---

## 二、已刷 beta67 设备的临时处理

1. 已打本轮现场应急补丁的设备（`/storage/.r164` + `/storage/.config/autostart.sh`）当前可临时使用，但**不是发布级修复**：
   - 刷入 beta68/OTA 后，`autostart.sh` 的 MD5 守卫会因 `kodi.bin` 变化自动 skip，不会覆盖新固件；
   - 升级后请清理：`rm -f /storage/.config/autostart.sh; rm -rf /storage/.r164`；确认 `/usr/lib/kodi/kodi.bin` MD5 与 beta68 发布记录一致。
2. 未打补丁且无法操作的 beta67 设备：建议直接刷回 beta66 或等待/刷入 beta68；若必须临时进入，可由支持人员按 `docs/fix/R164_BETA67_BOOT_CRASH_FIX.md` 第五节执行 bind-mount 应急方案（保留原文件与 MD5 校验）。
3. 后续如需通过 OTA 修 beta67，请 WB 评估在 OTA 脚本中清理 beta67 应急文件（可选，非阻塞；MD5 守卫已避免误覆盖）。

---

## 三、遗留项（非本轮阻塞，但需登记）

- **WiFi 运行时 country**：`iw reg get` 仍显示 `country 00: DFS-UNSET`（配置层 CN），受 regdb/驱动限制，selftest v5.0 仅作信息/WARN，不影响本轮发布；后续单独评估。
- **`kodi.sh` gdb 超时**：25s/45s 可能截断超大 core 的完整栈，属稳定性优先的取舍；如需完整分析，由开发手动用保留的 core 离线分析，避免在真机阻塞 systemd。
- **第三方/上游既有告警**：按 R159 遗留 P1/P2 清单继续排期，不与 R164 发布混在一起。
- **Gitee 同步**：本仓库仅配置 GitHub `origin`；如需要同步 Gitee，按实际授权另行执行。

---

## 四、回执要求（WB 完成后回传）

请按以下格式回执，缺证据项不得写 PASS：
1. commit hash 与构建开始/结束时间；
2. beta68 构建命令、清理步骤、`CCACHE_DISABLE` 是否启用；
3. `[R164]` 构建日志、ABI 门禁 PASS 原始输出、产物 SHA256/大小；
4. `lint.sh` / `smoke-test-dune` / `compile_check_all.sh` / `compile_check_dvl5.sh` / Emby / FastVFS 原始结果（FAIL/SKIP 明细及原因）；
5. T1–T10 真机逐项结果 + 自检 v5.0 报告 + 人工播放记录；
6. 站点 beta67 下架/beta68 上线回读结果。
