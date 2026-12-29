# BETA116 WB 专属处理回执（R271+R272 虚拟环绕声道兼容、覆盖检查、预设与自检 v6.10 + 增量编译发布）

> 版本：`1.0.1R1beta116`（分支 `coreelec-21-cpm`，远端合并 HEAD `c9e551d08a`，WB 提交后 HEAD 见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2026-12-29
> 对应交接：`docs/wb-followup-R271.md`、`docs/wb-followup-R272.md`、`docs/fix/R271_virtual_surround_compat_fixes.md`、`docs/fix/R272_virtual_surround_ux_selftest.md`、`docs/fix/R272_checks_push_log.md`、`docs/fix/BETA115_WB_BUILD_RECEIPT.md`

## 一、本轮范围（R271 + R272，相对 beta115）

拉取远端最新提交 `d0607e3c00`（R271）与 `c9e551d08a`（R272），按交接单升版 `1.0.1R1beta116` 做增量编译并发布。

| 项 | 内容 |
|---|---|
| R271 插件声道兼容 | `pcm_vsurround.c` 声道约束 2..8 → **1..8**，1 声道逐字节直通、3..8 声道直通不降声道，chmap 补 `SND_CHMAP_MONO`；`vsurround_core.c` 未改（保留 R270 NaN/Inf 防护） |
| R271 控制脚本修复 | `enable=1 #注释` 解析、`set key=value [--restart]` 真正支持、数值校验与 `set enable=1` 写失败回滚、`reset` 建目录与错误码、`status` 增加 `vsurround-kodi` 设备诊断 |
| R271 三格式效果回归 | `test_plugin_effect.c` 按参数生成 S16/S32/FLOAT 样本；`run_host_tests.sh` 三种格式均跑 ALSA `type file` 从设备对比（旁路逐字节一致 + 开启输出不同），`test_plugin_load.c` 补 1ch 用例 |
| R272 覆盖/声道检查 | `vsurround-ctl.sh` 新增 `kodi_audio_state()` / `check_can_enable()`，只读解析 `guisettings.xml`：仅 `ALSA:hdmi:*` / `ALSA:surround71:*` 且声道缺省或 `1`（2.0）允许开启；否则拒绝开启、打印中文原因与修复指引，不创建覆盖文件；`status` 增加 `vsurround-kodi`、`vsurround-hint`、`vsurround-preset` |
| R272 听感预设与菜单 | `preset light\|standard\|strong [--restart]`（默认 standard、`custom` 检测）；`dune-control/default.py` 新增 `_pick_vsurround_preset()` 与音频菜单入口，中英 `strings.po` 新增 30524–30529；离线桩测试 `tools/dune-control-r272/test_vsurround_menu.py` 覆盖开启/关闭/当前/失败四分支并修复关闭分支 30529 格式化崩溃；`vsurround.conf.sample` 补预设与试听说明 |
| R272 自检 v6.10 | `dune-selftest.sh` 升 `SELFTEST_VER="6.10"`，新增 20t 虚拟环绕只读核验（插件/模板/刷入安全/alsa hook/AML stock/运行态/Kodi 设备与 2.0 声道）；日志包补采 `vsurround.conf`、`vsurround-asound.conf`（可选）与 `vsurround-status.txt` |
| 范围约束 | 仅重编 `alsa-plugins-vsurround`、`dune-features`、`dune-control` 并增打包镜像；`alsa-lib` 配置补丁、可选覆盖模板、内核 4.9.269、Image.lzo、DTB、`dhdpci.ko`、Kodi 与 `libasound`/`aplay` 1.2.11 均不变 |
| 版本同步 | `options` 升 `DUNE_RELEASE_TAG=1.0.1R1beta116`；新增 `release-notes-1.0.1R1beta116`（R271+R272 段落 + beta115 及以下历史归档）；`scripts/smoke-test-dune` 31 处当前版本断言同步；README 当前版本与回执指向更新 |

## 二、重要口径（延续 beta103 / beta107 / beta109 / beta110 / beta111 / beta112 / beta113 / beta114 / beta115）

- 内核仍为 Amlogic **4.9.269**（非 4.9.337 整包升级）；设备内核补丁 13 个、media_modules-aml 2 个、Kodi 内置补丁 **33 个**、901 个 `.ko` 模块；`CONFIG_DEBUG_ATOMIC_SLEEP=y` 保留；DTB 仍为 `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`（87972 B）未变。
- `ap6xxx-aml/dhdpci.ko` 仍为 101 源码 4.9.269 同树构建，版本串 `101.10.591.33.20 (20230725-3)(gdbe2bd9)`，vermagic `4.9.269 SMP preempt mod_unload modversions aarch64`，SHA256 `06bc220258b74b317a1bf2c470fcff3ceb90844d1e1ee6f8d30fdf8ebe6ffbae`，与 beta110～beta115 完全一致；三类危险字符串（`scheduling mem dump` / `Force BUG_ON` / `BUG_ON for pcie link down`）均为 0。
- `Image.lzo` SHA256 `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985`、`kodi.bin` SHA256 `231f2bf322d29f8bfca5b9dd589c80076e687d5104b4ae08854b342cc9ca26d4`，均与 beta113～beta115 完全一致。
- 插件架构按 beta114 回执实测口径为 **ELF 32-bit ARM EABI5**（`ARCH=arm` 用户态），交接文档「ELF aarch64」为笔误，本轮按 32-bit ARM 核对通过。
- 截屏定案不变：仅输出干净 GL GUI/字幕覆盖层+黑底（不含影片画面），不恢复 amvideocap/GE2D 视频层回退。
- 对外更新日志用户视角，不写编译/测试/补丁内部词；真机验收未执行，不冒充完成。

## 三、主机单测与 WB 增量编译执行记录

- 日志目录（WB 工作区相对路径）：`cache/beta116-build-20261229/`（`host_tests_pre.log`、`compile_check_pre.log`、`smoke_pre.log`、`clean_b116.log`、`release.log`、`mkimage.log`、`image_checks.log`、`gates_summary.log`、构建后 11 项门禁日志）。
- **主机单测**：`sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` rc=0，全部 PASS：core ASan/UBSan、插件加载（S16/S32/FLOAT 2ch、1ch、6ch）、ALSA `type file` 三格式旁路/生效、覆盖配置加载、`vsurround-ctl.sh` 状态转换/拒绝/预设/重启调度、dune-control 预设菜单桩四分支。
- 构建前门禁：`compile_check` 48/48、`smoke` PASS=486 FAIL=0 SKIP=33。
- **清理旧包**：`scripts/clean alsa-plugins-vsurround`、`scripts/clean dune-features`、`scripts/clean dune-control`（rc=0），未重编 `alsa-lib`（补丁与模板未变）。
- `scripts/image release`：exit 0（59s）；`scripts/image mkimage`：exit 0（1m10s）。
- **镜像内必检（`cache/beta116-build-20261229/image_checks.log`，40 项 ALL PASS）**：
  - `/etc/os-release` `VERSION="1.0.1R1beta116"`、`/etc/release-notes` 首行为 beta116；`/usr/lib/coreelec/dune-selftest.sh` `SELFTEST_VER="6.10"`，含 `20t. R272 虚拟环绕配置与运行态只读核验` 与日志包 `vsurround-status.txt`。
  - `/usr/share/alsa/alsa.conf` 含 `"/storage/.config/vsurround-asound.conf"`；`/usr/share/alsa/cards/AML-AUGESOUND.conf` 中 `vsurround` 命中 **0**（stock 未动）。
  - `/usr/lib/alsa/libasound_module_pcm_vsurround.so` 存在，`file` 为 **ELF 32-bit LSB shared object, ARM, EABI5**，`nm -D` 中 `U snd_dlsym_start` 命中 **0**，`strings` 含 `Virtual Surround (TV stereo)` 2 处。
  - `/usr/share/vsurround/vsurround-asound.conf` 存在，`pcm.!hdmi` 1 处、`pcm.!surround71` 1 处、`type vsurround` 2 处、`pcm.!iec958` 0 处；`/usr/config/vsurround.conf.sample` 含 `enable=0`、`Presets`、`Listening tip`、`strong`；`/usr/config` 下**仅** `vsurround.conf.sample`，无覆盖模板。
  - `/usr/lib/coreelec/vsurround-ctl.sh` 存在且可执行（755），含 `pidof kodi.bin`、`check_can_enable`、`kodi_device_status`、`preset_values`、`vsurround-kodi: device=`、`vsurround-hint:`、`vsurround-preset:`、`无法开启虚拟环绕`，不含 `systemctl is-active --quiet kodi.service`。
  - `/usr/share/kodi/addons/script.dune-control/default.py` 含 `_pick_vsurround_preset` 与 `L(30524)` 且 `menu_audio` 含 `L(30524)`；中英 `strings.po` 均含 30520–30529（30524–30529 各 1 处）。
  - `libasound.so.2.0.0`/`aplay` 仍为 1.2.11（`1.2.16` 命中均为 0），与 beta113～beta115 一致；`dhdpci.ko`、`Image.lzo`、`dtb.img`/单板 DTB、`kodi.bin` SHA256 与 beta115 完全一致。
  - SHA256：`libasound_module_pcm_vsurround.so` `247888bf9e624b013f79d7447fcbd37c60f38656497fafc657d5de3aa20bf7b5`；`vsurround-ctl.sh` `79a10d0337e6c84290c3febd55d8682627da87d243162310b87e22e0b7ec00cf`；`dune-selftest.sh` `db0c615f3d0da941762f853b9d2dc61aace8e977ae4d484bd2920f1ae2fb0900`；`default.py` `c7b3f57ad1d331a7eb20c2128e748dc3d799d8265ba7464d5f3db1e7998ab181`；`strings.po` zh_cn `ab6e3268728260d260df6698914379ee252b8e97b4406e3b6f37b942445171ae`、en_gb `392c8ca7c9f8ab4dca2e9d7f33b03f232364925c46c54d8bc8eeff33ff228816`；`vsurround.conf.sample` `eb42cb95dbd54f9b278e5f260b5d8b1d5a035b6aedf67d325b0419fa4efb08a3`；`vsurround-asound.conf` `5c2ff850923db7212dda531bb635e02ecd290e0ce31a6b5c1277d08433074a48`、`alsa.conf` `2b6ba28646615647c38829d5c4de47a33a75853b4a63ff82122e557b4576b8f0`（与 beta115 一致）；`libasound.so.2.0.0` `473f5dda53bea1956b4327a801f8ec702b0a8ef4fb0d1ab81868466e0d4c0a47`、`aplay` `7ea9b7a2ce0d8cf612e970b0755f02c581c3c4440eaa1fcf15a2ccff8106742b`。
  - tar 内 `target/SYSTEM.md5`（`c0d3537719ce194d0b4af5b6d5049614`）、`target/KERNEL.md5`（`b7a048134ad6ec16886fd108dae4db15`）流式 md5 全量校验一致。
  - 说明：首次镜像必检因校验脚本误用中文关键词匹配英文样例配置而报 1 项 FAIL，修正校验断言后 40 项全 PASS，非产物问题。

## 四、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/compile_check_all.sh` | 33 内置补丁零 fuzz、48/48 通过（rc=0） |
| `packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` | 全部 PASS（含三格式 ALSA file 效果、覆盖拒绝、预设与菜单桩四分支） |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0（以 `bash` 执行） |
| `scripts/smoke-test-dune` | PASS=494 FAIL=0 SKIP=29（含 R269–R272 门禁、selftest v6.10 20t mock） |
| `scripts/lint.sh -v` / `scripts/verify-kdk --strict` | FAIL=0 SKIP=0；errors=0 warnings=0 muted=0 |
| `scripts/verify-skin-clean.py` / `scripts/skin_button_contract.py` | PASS / PASS（78 checks） |
| `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过 |
| `scripts/ci-local.sh` / `scripts/audit-extra-scope.sh` | FAIL=0 SKIP=0（含 Ant） |
| `scripts/check-r219-dtb.py --selftest` | OK（dtc 1.4.5 / 1.7.0） |
| `git diff --check` / 仓库 `.orig/.rej` 扫描（排除 `build.*`） | rc=0 / 0 项 |

## 五、发布产物与站点上线回填（2026-12-29）

| 文件 | 字节 | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta116.tar` | 274,657,280 | `b4d0492ad7e0e59c07498ebe178d6896061955ec98268298286fee79d065c085` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta116-Generic.img.gz` | 250,810,302 | `568ffbbfea1561cd7638e0c8baeba0ee5c8f6bedc31469c76d7bba5d56cefff9` |
| 镜像内 `dhdpci.ko`（101.10.591.33.20 同树，不变） | 4,401,968 | `06bc220258b74b317a1bf2c470fcff3ceb90844d1e1ee6f8d30fdf8ebe6ffbae` |
| 镜像内 `kodi.bin`（不变） | — | `231f2bf322d29f8bfca5b9dd589c80076e687d5104b4ae08854b342cc9ca26d4` |
| 镜像内 `dune-selftest.sh` / 站点 `dune-selftest.txt`（v6.10） | — | `db0c615f3d0da941762f853b9d2dc61aace8e977ae4d484bd2920f1ae2fb0900` |
| `Image.lzo`（不变） | — | `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985` |
| `dtb.img` / 单板 DTB（不变） | 87,972 | `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8` |

- 站点（WB 工作区相对路径）`firmware-site`：发布页、对外更新日志 `DuneHD-ProVision4K-更新日志.md`、真机回归矩阵（第 40 条更新为 R269–R272 beta114–beta116 累计验收，HTML 矩阵面板同步替换第 37–40 条）、`log-paths.html`、独立自检脚本 `dune-selftest.txt` 同步 beta116 / v6.10；beta115 旧包撤下（404），beta115 章节标注为历史版本，beta112 仍标注已撤下勿用。
- 线上校验：发布页、日志路径页、`dune-selftest.txt` 与 beta116 双包 HTTP 200，beta115 旧包 HTTP 404。

## 六、当前遇到的问题与后续如何处理（延续 R268 / R269 / R270 / R271 / R272）

1. **beta116（R271+R272）真机验收仍未执行（最高优先级）**：beta115 仅含 R270，不含 R271 的 1..8 声道兼容与 R272 的覆盖检查/预设/自检 v6.10。刷入 beta116 后优先按回归矩阵第 40 条验证：默认 stock 启动安全（`status` 为 `off ... override absent`、`vsurround-kodi` 显示 `covered=yes channels=2.0`、`aplay --version` 1.2.11、无新增 ALSA 报错），再验证覆盖拒绝与修正后开启、菜单开启后约 1 秒 Kodi 自动重启且立即生效、三档预设切换与关闭恢复。
2. **覆盖检查可能误拒绝（ADR 撤销条件）**：若真机 Kodi 实际输出 2.0，但 `guisettings.xml` 持久化为 `audiooutput.channels=2`（2.1）或缺失导致 R272 拒绝开启，按 `docs/fix/R272_virtual_surround_ux_selftest.md` 第 2 节撤销条件回传 `guisettings.xml` 的 `audiooutput.audiodevice`/`audiooutput.channels`、`kodi.log`、`vsurround-ctl.sh status` 输出，评估改为「警告但允许开启」或改读运行时 sink 实际声道；不得自行放宽检查而不留证据。
3. **听感与多声道/透传未验证**：light/standard/strong 与立体声/单声道/多声道/源码透传的真机听感与稳定性均未测，不得冒充完成；试听请用立体声音乐或有立体声效果的影片做 A/B 对比，中置对白按设计保留，纯单声道节目变化很小属正常。
4. **beta112 真机启动循环（已撤回）与第 39 条回填**：见 `docs/fix/R268_beta112_bootloop_hotfix.md` 与 `docs/fix/BETA113_WB_BUILD_RECEIPT.md` 第六节；beta113 回退 ALSA 1.2.11 后的真机启动稳定性验收（回归矩阵第 39 条）仍未回填，beta116 完全沿用 beta113 的内核/驱动/ALSA 1.2.11 基线，须一并复验第 39 条。
5. **异常回退**：若开启后异常，菜单关闭或 SSH `vsurround-ctl.sh off --restart`；若无法操作，删除 `/storage/.config/vsurround-asound.conf` 并重启即恢复 stock，无需刷机；若默认启动也异常，按 R268 方式全量回传 `dmesg`/`kodi.log`/`/flash/boot-trace/`。
6. **后续 ALSA 计划（不在本轮范围）**：若后续重试 ALSA 1.2.16.x，须先单独隔离 `soundconfig`，再重测虚拟环绕；当前保持 1.2.11。

## 七、真机验收清单（刷入 beta116 后逐项回填）

1. 版本与自检：确认 `1.0.1R1beta116`、`dune-selftest v6.10`；`sh /usr/lib/coreelec/dune-selftest.sh --no-bundle` → `FAIL=0`，20t 虚拟环绕项符合预期（默认应 PASS「运行态默认未启用 / stock 隔离」）。
2. **默认启动安全**：不创建 `/storage/.config/vsurround-asound.conf`，冷启动 + 重启 3 次正常进 Kodi 主界面；`aplay --version` 为 `1.2.11`；`vsurround-ctl.sh status` 为 `off ... override absent`，`vsurround-kodi` 显示设备/`covered=yes`/`channels=2.0`。
3. **覆盖检查**：`covered=no` 时菜单开启应失败并显示中文原因（设备不在覆盖范围 / 声道非 2.0），覆盖文件不得生成；按提示将 Kodi 输出设为 hdmi/surround71、声道 2.0（或恢复音频自愈）后 `covered=yes` 再开启。
4. **菜单开启与预设**：开启后约 1s Kodi 自动重启回主界面，`status` 为 `on`、`covered=yes`、`preset=standard`；播放立体声音乐 A/B 对比可辨声场变宽、人声居中、低音不轰、无破音；菜单切换 light/standard/strong 各自生效（开启状态自动重启），关闭后听感恢复、覆盖文件删除。
5. **多声道/透传**：1.0 单声道、5.1/7.1 PCM 开启后仍正常播放且不被降声道（3..8 声道逐字节直通）；AC3/DTS/TrueHD 源码透传正常；开启时 `selftest` 20t 与 `status` 的 `channels=2.0` 提示一致。
6. **稳定性与启动**：开启状态连续播放 10 分钟、暂停/恢复、切音轨、切分辨率、重启 3 次，无 ALSA 插件报错/`snd_pcm_writei` 持续错误/重启；冷启动 + 连续 5 次重启无约 9–10 秒硬复位，`/flash/boot-trace/boot-<n>.log` 有 M1/M2/M3 与早期 pstore。
7. **异常回退**：菜单关闭、SSH `vsurround-ctl.sh off --restart`，或删除 `/storage/.config/vsurround-asound.conf` 后重启即恢复 stock；默认启动异常按 R268 回传 `dmesg`/`kodi.log`/`/flash/boot-trace/`。
8. DHD 归零（有线网络下亦核对）：`dmesg | grep -c 'disagrees about version of symbol'` = 0、`WARNING: CPU` / `__local_bh_enable_ip` / `BUG_ON` = 0。
9. 蓝光 / DVD ISO：Emby 15045 无 index 蓝光 ISO 正常起播；15088 标准蓝光 ISO 与一部标准 DVD ISO 正常，DVD 无多余 BDMV 探测 ERROR。
10. 回归矩阵第 40、39、38、37、36、35、34、33 条全项通过；`systemctl --failed` 为空。
11. 异常回传：`dune-logs-v6.10-*.tar.gz`（含 `vsurround-status.txt`、`vsurround.conf`/覆盖文件（若存在）、`guisettings.xml`、boot-trace、dmesg、kodi.log）、`aplay --version`/`aplay -l`、`vsurround-ctl.sh status` 输出、问题截图；按实际结果回填回归矩阵第 39/40 条，未测项标明未执行。
