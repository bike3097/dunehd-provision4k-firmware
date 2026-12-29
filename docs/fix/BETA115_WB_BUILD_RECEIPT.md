# BETA115 WB 专属处理回执（R270 虚拟环绕运行时可靠性修复 + 增量编译发布）

> 版本：`1.0.1R1beta115`（分支 `coreelec-21-cpm`，远端合并 HEAD `134ffb1e81`，WB 提交后 HEAD 见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2026-12-29
> 对应交接：`docs/wb-followup-R270.md`、`docs/fix/R270_virtual_surround_runtime_fixes.md`、`docs/fix/BETA114_WB_BUILD_RECEIPT.md`

## 一、本轮范围（R270，相对 beta114）

拉取远端最新提交 `134ffb1e81`（R270：虚拟环绕运行时可靠性修复与 ALSA 文件效果回归），按交接单第 2 节升版 `1.0.1R1beta115` 做增量编译并发布。

| 项 | 内容 |
|---|---|
| 菜单开启后 Kodi 自动重启修复 | `vsurround-ctl.sh` 的 `restart_kodi()` 由 `systemctl is-active --quiet kodi.service` 改为 `pidof kodi.bin` 判断 Kodi 运行（与 boot-trace 一致），消除从 Kodi 插件内调用 systemd/D-Bus 假阴性导致「菜单已开但当前进程仍是 stock 链路」；`systemctl` 缺失时明确提示手动重启 |
| 配置解析加固 | `vsurround_core.c` 新增 `parse_float()`，校验完整字符串与 `isfinite()`，忽略 NaN/Inf/非法数字并保留默认值，防止 `width=nan`、`gain=inf`、`bass_mono_hz=abc` 传播致整段静音或异常 |
| 端到端效果回归 | 新增 `tests/test_plugin_effect.c`（ALSA `type file` 从设备）：`enable=0` 输出与输入逐字节一致（真旁路）、`enable=1` 输出与输入不同（证明 DSP 真实生效）；`run_host_tests.sh` 补 `--restart` 调度模拟，`test_vsurround.c` 补 NaN/Inf/尾随垃圾用例，`scripts/smoke-test-dune` 新增 R270 门禁 |
| 范围约束 | 仅重编 `alsa-plugins-vsurround`、`dune-features` 并增打包镜像；`alsa-lib` 配置补丁、覆盖模板、菜单与中英字符串 30520–30523 未变；内核 4.9.269、`Image.lzo`、DTB、`dhdpci.ko`、Kodi 与 `libasound`/`aplay` 1.2.11 均不变 |
| 版本同步 | `options` 升 `DUNE_RELEASE_TAG=1.0.1R1beta115`；新增 `release-notes-1.0.1R1beta115`（R270 段落 + beta114 及以下历史归档）；`scripts/smoke-test-dune` 31 处当前版本断言同步为 beta115；README 当前版本与回执指向更新 |

## 二、重要口径（延续 beta103 / beta107 / beta109 / beta110 / beta111 / beta112 / beta113 / beta114）

- 内核仍为 Amlogic **4.9.269**（非 4.9.337 整包升级）；设备内核补丁 13 个、media_modules-aml 2 个、Kodi 内置补丁 **33 个**、901 个 `.ko` 模块；`CONFIG_DEBUG_ATOMIC_SLEEP=y` 保留；DTB 仍为 `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`（87972 B）未变。
- `ap6xxx-aml/dhdpci.ko` 仍为 101 源码 4.9.269 同树构建，版本串 `101.10.591.33.20 (20230725-3)(gdbe2bd9)`，vermagic `4.9.269 SMP preempt mod_unload modversions aarch64`，SHA256 `06bc220258b74b317a1bf2c470fcff3ceb90844d1e1ee6f8d30fdf8ebe6ffbae`，与 beta110～beta114 完全一致；三类危险字符串（`scheduling mem dump` / `Force BUG_ON` / `BUG_ON for pcie link down`）均为 0。
- `Image.lzo` SHA256 `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985`、`kodi.bin` SHA256 `231f2bf322d29f8bfca5b9dd589c80076e687d5104b4ae08854b342cc9ca26d4`，均与 beta113/beta114 完全一致。
- 插件架构按 beta114 回执实测口径为 **ELF 32-bit ARM EABI5**（`ARCH=arm` 用户态），R269 交接文档「ELF aarch64」为笔误，本轮按 32-bit ARM 核对通过。
- 截屏定案不变：仅输出干净 GL GUI/字幕覆盖层+黑底（不含影片画面），不恢复 amvideocap/GE2D 视频层回退。
- 对外更新日志用户视角，不写编译/测试/补丁内部词；真机验收未执行，不冒充完成。

## 三、主机单测与 WB 增量编译执行记录

- 日志目录（WB 工作区相对路径）：`cache/beta115-build-20261229/`（`host_tests_pre.log`、`clean_b115.log`、`release.log`、`mkimage.log`、`image_checks.log`、`gates_summary.log`、构建前门禁与 11 项构建后门禁日志）。
- **主机单测**：`sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` rc=0，全部 PASS：core 单测（ASan/UBSan，含 NaN/Inf/非法数字用例）、插件编译与 ALSA null 从设备加载（`enable=0/1` × S16_LE/S32_LE/FLOAT_LE × 2 声道与 S16_LE × 6 声道）、**ALSA `type file` 从设备端到端效果**（旁路逐字节一致 + 开启输出与输入不同）、覆盖配置加载（`pcm.hdmi`/`pcm.surround71=vsurround`、`pcm.iec958` 未包装）、`vsurround-ctl.sh` 状态转换与 `--restart` 调度模拟。
- 构建前门禁：`compile_check` 48/48、`smoke` PASS=484 FAIL=0 SKIP=33。
- **清理旧包**：`scripts/clean alsa-plugins-vsurround`、`scripts/clean dune-features`（rc=0），清除 `alsa-plugins-vsurround-1.0`、`dune-features-1.0.14` 的 `build/`、`install_pkg/`、`qa_checks/` 残留；未重编 `alsa-lib`（补丁与模板未变）。
- `scripts/image release`：exit 0（1m38s）；`scripts/image mkimage`：exit 0（1m15s）。
- **镜像内必检（`cache/beta115-build-20261229/image_checks.log`，34 项 ALL PASS）**：
  - `/etc/os-release` `VERSION="1.0.1R1beta115"`、`/etc/release-notes` 首行为 beta115；`/usr/lib/coreelec/dune-selftest.sh` `SELFTEST_VER="6.9"`。
  - `/usr/share/alsa/alsa.conf` 含 `"/storage/.config/vsurround-asound.conf"`；`/usr/share/alsa/cards/AML-AUGESOUND.conf` 中 `vsurround` 命中 **0**（stock 未动）。
  - `/usr/lib/alsa/libasound_module_pcm_vsurround.so` 存在，`file` 为 **ELF 32-bit LSB shared object, ARM, EABI5**，`nm -D` 中 `U snd_dlsym_start` 命中 **0**，`strings` 含 `Virtual Surround (TV stereo)` 2 处。
  - `/usr/share/vsurround/vsurround-asound.conf` 存在，`pcm.!hdmi` 1 处、`pcm.!surround71` 1 处、`type vsurround` 2 处、`pcm.!iec958` 0 处；`/usr/config/vsurround.conf.sample` 含 `enable=0`；`/usr/config` 下**仅** `vsurround.conf.sample`，无覆盖模板。
  - `/usr/lib/coreelec/vsurround-ctl.sh` 存在且可执行（755），含 `pidof kodi.bin`、`systemctl restart kodi.service`、`systemctl missing; restart Kodi manually`，不含 `systemctl is-active --quiet kodi.service`。
  - `/usr/share/kodi/addons/script.dune-control/default.py` 含 `_pick_vsurround` 与 `--restart`；中英 `strings.po` 均含 30520–30523（各 4 处命中）。
  - `libasound.so.2.0.0`/`aplay` 仍为 1.2.11（`1.2.16` 命中均为 0），与 beta113/beta114 一致；`dhdpci.ko`、`Image.lzo`、`dtb.img`/单板 DTB、`kodi.bin` SHA256 与 beta114 完全一致。
  - SHA256：`libasound_module_pcm_vsurround.so` `15e041296d2296f0b5824c865706fa65c472569fbc9d8fe91c922f174091e361`（R270 core 修改后更新）；`vsurround-ctl.sh` `0b7b89cd8f9a647b01053c4fcefa8ff1680fecc773c44b12347574e14c874e8f`（R270 restart_kodi 修改后更新）；`vsurround-asound.conf` `5c2ff850923db7212dda531bb635e02ecd290e0ce31a6b5c1277d08433074a48`、`alsa.conf` `2b6ba28646615647c38829d5c4de47a33a75853b4a63ff82122e557b4576b8f0`（与 beta114 一致）；`libasound.so.2.0.0` `473f5dda53bea1956b4327a801f8ec702b0a8ef4fb0d1ab81868466e0d4c0a47`、`aplay` `7ea9b7a2ce0d8cf612e970b0755f02c581c3c4440eaa1fcf15a2ccff8106742b`。
  - tar 内 `target/SYSTEM.md5`（`9eb84fc3d97e4ed906e6eb7239cbbd6f`）、`target/KERNEL.md5`（`b7a048134ad6ec16886fd108dae4db15`）流式 md5 全量校验一致。

## 四、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/compile_check_all.sh` | 33 内置补丁零 fuzz、48/48 通过（rc=0） |
| `packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` | 全部 PASS（core/plugin/ALSA file 效果/覆盖/控制与重启调度） |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0（以 `bash` 执行；首次以 `sh` 调用触发脚本语法错，已用 bash 重跑通过，非产物问题） |
| `scripts/smoke-test-dune` | PASS=492 FAIL=0 SKIP=29（含 R270 门禁） |
| `scripts/lint.sh -v` / `scripts/verify-kdk --strict` | FAIL=0 SKIP=0；errors=0 warnings=0 muted=0 |
| `scripts/verify-skin-clean.py` / `scripts/skin_button_contract.py` | PASS / PASS（78 checks） |
| `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过 |
| `scripts/ci-local.sh` / `scripts/audit-extra-scope.sh` | FAIL=0 SKIP=0（含 Ant） |
| `scripts/check-r219-dtb.py --selftest` | OK（dtc 1.4.5 / 1.7.0） |
| `git diff --check` / 仓库 `.orig/.rej` 扫描（排除 `build.*`） | rc=0 / 0 项 |

## 五、发布产物与站点上线回填（2026-12-29）

| 文件 | 字节 | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta115.tar` | 274,647,040 | `3ca3b270e23bb98ea9b0301526c0bfa2b30d3b90fbf397e12e13ca84d85d280b` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta115-Generic.img.gz` | 250,802,177 | `34fd2c29eb52bc66c641a80fd9de034f330a3c807cc50db88588158c17d94e4d` |
| 镜像内 `dhdpci.ko`（101.10.591.33.20 同树，不变） | 4,401,968 | `06bc220258b74b317a1bf2c470fcff3ceb90844d1e1ee6f8d30fdf8ebe6ffbae` |
| 镜像内 `kodi.bin`（不变） | — | `231f2bf322d29f8bfca5b9dd589c80076e687d5104b4ae08854b342cc9ca26d4` |
| `dune-selftest.sh` / `dune-selftest.txt`（v6.9，不变） | 200,183 | `1550e78c32091af9083c7bc0fcee4452f28f20b6324fe274b012666ea948a927` |
| `Image.lzo`（不变） | — | `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985` |
| `dtb.img` / 单板 DTB（不变） | 87,972 | `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8` |

- 站点（WB 工作区相对路径）`firmware-site`：发布页、对外更新日志 `DuneHD-ProVision4K-更新日志.md`、真机回归矩阵（第 40 条更新为 R269/R270 beta114–beta115 累计验收，重点回归开启后立即生效；HTML 矩阵面板同步追加第 37–40 条）、`log-paths.html` 同步 beta115 / v6.9；beta114 旧包撤下（404），beta114 章节标注为「历史版本（当前为 beta115，beta113 为稳定回退版）」，beta112 仍标注已撤下勿用。
- 线上校验：发布页、日志路径页、自检脚本与 beta115 双包 HTTP 200，beta114 旧包 HTTP 404。

## 六、当前遇到的问题与后续如何处理（延续 R268 / R269 / R270）

1. **R270 修复点需真机确认（最高优先级）**：beta114 存在「菜单开启虚拟环绕后 Kodi 未重启导致看似没效果」的隐患，本轮已改为 `pidof kodi.bin` 判断并加了 `--restart` 调度回归。刷入 beta115 后优先按回归矩阵第 40 条确认：菜单开启后约 1 秒 Kodi 确实自动重启回主界面、`vsurround-ctl.sh status` 为 `on ... override present`，同一立体声片段开启前后声场可辨变宽；关闭后同样自动重启、`status` 为 `off ... override absent` 且覆盖文件已删除。
2. **默认启动安全**：beta115 默认不创建 `/storage/.config/vsurround-asound.conf`、不加载插件，即使插件或覆盖模板异常也不影响开机与主界面。冷启动 + 重启 3 次确认 `status` 为 `off ... override absent`、`aplay --version` 为 1.2.11、无新增 ALSA 报错。
3. **beta112 真机启动循环（已撤回）与第 39 条回填**：见 `docs/fix/R268_beta112_bootloop_hotfix.md` 与 `docs/fix/BETA113_WB_BUILD_RECEIPT.md` 第六节；beta113 回退 ALSA 1.2.11 后的真机启动稳定性验收（回归矩阵第 39 条）仍未回填，beta115 完全沿用 beta113 的内核/驱动/ALSA 1.2.11 基线，须一并复验第 39 条。
4. **异常回退**：若开启后异常，菜单关闭或 SSH `vsurround-ctl.sh off --restart`；若无法操作，删除 `/storage/.config/vsurround-asound.conf` 并重启即恢复 stock，无需刷机；若默认启动也异常，按 R268 方式全量回传 `dmesg`/`kodi.log`/`/flash/boot-trace/`。
5. **后续 ALSA 计划（不在本轮范围）**：若后续重试 ALSA 1.2.16.x，须先单独隔离 `soundconfig`，再重测虚拟环绕；当前保持 1.2.11。听感反馈后再调虚拟环绕预设，不建议 `width>1.8`/`ambience>0.5`。

## 七、真机验收清单（刷入 beta115 后逐项回填）

1. 版本与自检：确认 `1.0.1R1beta115`、自检 `dune-selftest v6.9`；`sh /usr/lib/coreelec/dune-selftest.sh` → `FAIL=0`，20s 全 PASS。
2. **默认启动安全**：不创建 `/storage/.config/vsurround-asound.conf`，冷启动 + 重启 3 次能进 Kodi 主界面；`aplay --version` 为 `1.2.11`；`vsurround-ctl.sh status` 为 `off ... override absent`；`dmesg`/`kodi.log` 无新增 ALSA 报错。
3. **虚拟环绕开关（beta115 重点）**：菜单 `插件/程序 → DuneHD 增强功能 → 音频 → TV 立体声虚拟环绕（PCM 2.0）` 选开启 → 约 1 秒后 Kodi 确实自动重启回主界面（不再只提示下次生效）→ `status` 为 `on ... override present`，同一立体声对白片段声场可辨变宽、人声居中、低音不轰、无破音卡顿；选关闭 → Kodi 确实自动重启 → `status` 为 `off ... override absent`、覆盖文件已删除、听感恢复原样。
4. **透传/多声道/稳定性**：AC3/DTS/TrueHD 源码透传正常；多声道 PCM 不被降为 2 声道；开启状态连续播放 10 分钟、暂停/恢复、切音轨、切分辨率、重启 3 次，`dmesg`/`kodi.log` 无 ALSA 插件报错、无 `snd_pcm_writei` 持续错误、无重启。
5. **启动稳定性（R268 延续）**：电视开启且 HDMI 正常连接下冷启动与连续 5 次重启，无约 9～10 秒硬复位；`/flash/boot-trace/boot-<n>.log` 出现 M1/M2/M3 与 `early_pstore=...`。
6. DHD 归零（有线网络下亦核对）：`dmesg | grep -c 'disagrees about version of symbol'` = 0、`WARNING: CPU` / `__local_bh_enable_ip` / `BUG_ON` = 0。
7. 蓝光 / DVD ISO：Emby 15045 无 index 蓝光 ISO 正常起播；15088 标准蓝光 ISO 与一部标准 DVD ISO 正常，DVD 无多余 BDMV 探测 ERROR。
8. 回归矩阵第 40、39、38、37、36、35、34、33 条全项通过；`systemctl --failed` 为空。
9. 异常回传：`dune-logs-v6.9-*.tar.gz`、`dmesg`、`kodi.log`、`aplay --version`/`aplay -l`、`vsurround-ctl.sh status` 输出、`/flash/boot-trace/` 全量、问题截图。
