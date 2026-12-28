# BETA114 WB 专属处理回执（R269 TV 立体声虚拟环绕原型 + 增量编译发布）

> 版本：`1.0.1R1beta114`（分支 `coreelec-21-cpm`，合并 HEAD `807c8ab4ca`，WB 提交后 HEAD 见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2026-12-29
> 对应交接：`docs/fix/R269_virtual_surround_dso.md`、`docs/wb-followup-R269.md`、`docs/fix/BETA113_WB_BUILD_RECEIPT.md`

## 一、本轮范围（R269，相对 beta113）

拉取远端最新 3 个提交（`4b6b0ed5a7` 新增轻量 TV 立体声虚拟环绕 ALSA 插件与音频菜单、`e07de29d10` opt-in ALSA 覆盖与格式协商加固、`807c8ab4ca` 控制脚本状态转换加固与端到端主机回归）。按交接单第 2 节升版 `1.0.1R1beta114` 做增量编译并发布。

| 项 | 内容 |
|---|---|
| 新增用户态插件包 | `packages/audio/alsa-plugins-vsurround`（本地源码 `PKG_URL=""`，`-DPIC -fPIC -shared`），安装 `/usr/lib/alsa/libasound_module_pcm_vsurround.so`、`/usr/share/vsurround/vsurround-asound.conf`、`/usr/config/vsurround.conf.sample`；支持 S16_LE/S32_LE/FLOAT_LE、2 声道处理、3..8 声道直通，enable=0/异常配置/未知格式一律 fail-safe 直通 |
| ALSA 配置补丁 | `alsa-lib 1.2.11` 的 `alsa-lib-asound.conf_configdir.patch` 追加可选文件 `/storage/.config/vsurround-asound.conf` 到顶层加载列表（`errors false`，文件不存在时忽略），**必须重编 alsa-lib 1.2.11** |
| 按需开关与菜单 | `dune-features` 安装 `/usr/lib/coreelec/vsurround-ctl.sh`；`dune-control` 音频菜单新增「TV 立体声虚拟环绕（PCM 2.0）」开关（中英字符串 30520–30523，调用带 `--restart`） |
| 刷入安全设计 | `AML-AUGESOUND.conf` 保持 stock（0 处 vsurround）；默认启动无 `/storage/.config/vsurround-asound.conf`，不加载插件、不改 Kodi 设备名/提示/透传；`/usr/config` 下仅放 `.sample` 不放 `.conf`，避免 userconfig-setup 自动复制导致默认启用 |
| 范围约束 | 仅用户态 ALSA 配置补丁 + 新插件包 + 两个 addon；内核 4.9.269、`Image.lzo`、DTB、`dhdpci.ko`、Kodi 与 `libasound`/`aplay` 1.2.11 均不变 |
| 版本同步与口径修正 | `options` 升 `DUNE_RELEASE_TAG=1.0.1R1beta114`；新增 `release-notes-1.0.1R1beta114`；按交接单第 2 节顺手修正 `release-notes-1.0.1R1beta113` 第 4 条「beta112 已发布包不变」与 beta112 已撤下 404 的冲突，改为「beta112 已撤下勿用 / beta113 为当前稳定回退版」；`smoke-test-dune` 31 处当前版本断言同步为 beta114；README 当前版本与回执指向更新 |

## 二、重要口径（延续 beta103 / beta107 / beta109 / beta110 / beta111 / beta112 / beta113）

- 内核仍为 Amlogic **4.9.269**（非 4.9.337 整包升级）；设备内核补丁 13 个、media_modules-aml 2 个、Kodi 内置补丁 **33 个**、901 个 `.ko` 模块；`CONFIG_DEBUG_ATOMIC_SLEEP=y` 保留；DTB 仍为 `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`（87972 B）未变。
- `ap6xxx-aml/dhdpci.ko` 仍为 101 源码 4.9.269 同树构建，版本串 `101.10.591.33.20 (20230725-3)(gdbe2bd9)`，vermagic `4.9.269 SMP preempt mod_unload modversions aarch64`，SHA256 `06bc220258b74b317a1bf2c470fcff3ceb90844d1e1ee6f8d30fdf8ebe6ffbae`，与 beta110～beta113 完全一致；三类危险字符串（`scheduling mem dump` / `Force BUG_ON` / `BUG_ON for pcie link down`）均为 0。
- `Image.lzo` SHA256 `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985`、`kodi.bin` SHA256 `231f2bf322d29f8bfca5b9dd589c80076e687d5104b4ae08854b342cc9ca26d4`，均与 beta113 完全一致。
- 截屏定案不变：仅输出干净 GL GUI/字幕覆盖层+黑底（不含影片画面），不恢复 amvideocap/GE2D 视频层回退。
- 对外更新日志用户视角，不写编译/测试/补丁内部词；真机验收未执行，不冒充完成。

## 三、主机单测与 WB 增量编译执行记录

- 日志目录（WB 工作区相对路径）：`cache/beta114-build-20261229/`（`host_tests.log`、`clean_b114.log`、`release.log`、`mkimage.log`、构建前门禁与 11 项构建后门禁日志）。
- **主机单测**：`sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` rc=0，全部 PASS：core 单测（ASan/UBSan，含默认旁路、中置 L=R 居中 0dB、2kHz 侧扩展、60Hz 侧高通抑制、满幅软限幅）、插件编译与 ALSA null 从设备加载（`enable=0/1` × S16_LE/S32_LE/FLOAT_LE × 2 声道与 S16_LE × 6 声道）、覆盖配置加载（`pcm.hdmi`/`pcm.surround71=vsurround`、`pcm.iec958` 未包装）、`vsurround-ctl.sh` 状态转换。
- 构建前门禁：`compile_check` 48/48、`smoke` PASS=483 FAIL=0 SKIP=33。
- **清理旧包**：`scripts/clean alsa-lib`、`alsa-plugins-vsurround`、`dune-features`、`dune-control`（rc=0），清除 `alsa-lib-1.2.11`、`dune-features-1.0.14`、`dune-control-1.0.17` 的 `build/`、`install_pkg/`、`qa_checks/` 与插件包 qa_checks 残留。
- `scripts/image release`：exit 0（1m09s）；`scripts/image mkimage`：exit 0（1m08s）。
- **镜像内必检（按交接单第 4 节逐项核对）**：
  - `/etc/os-release` `VERSION="1.0.1R1beta114"`、`/etc/release-notes` 首行为 beta114；`/usr/lib/coreelec/dune-selftest.sh` `SELFTEST_VER="6.9"`。
  - `/usr/share/alsa/alsa.conf` 第 17 行含 `"/storage/.config/vsurround-asound.conf"`；`/usr/share/alsa/cards/AML-AUGESOUND.conf` 中 `vsurround` 命中 **0**（stock 未动）。
  - `/usr/lib/alsa/libasound_module_pcm_vsurround.so` 存在，ELF 32-bit ARM EABI5 shared object（与镜像内 ARM 用户态一致），`nm -D` 中 `U snd_dlsym_start` 命中 **0**，`strings` 含 `Virtual Surround (TV stereo)` 2 处。
  - `/usr/share/vsurround/vsurround-asound.conf` 存在，`pcm.!hdmi` 1 处、`pcm.!surround71` 1 处、`type vsurround` 2 处、`pcm.!iec958` 0 处；`/usr/config/vsurround.conf.sample` 含 `enable=0`；`/usr/config` 下**仅** `vsurround.conf.sample`，无 `vsurround-asound.conf`（不会随首次初始化自动启用）。
  - `/usr/lib/coreelec/vsurround-ctl.sh` 存在且可执行（755）；`/usr/share/kodi/addons/script.dune-control/default.py` 含 `_pick_vsurround` 与 `--restart`（3 处命中）；中英 `strings.po` 均含 30520–30523（各 4 处命中）。
  - `libasound.so.2.0.0`/`aplay` 仍为 1.2.11（`1.2.16` 命中均为 0），SHA256 与 beta113 完全一致。
  - SHA256：`libasound_module_pcm_vsurround.so` `cb21e7efc17fbb27a49fa7a2588e68cf46d876711a4403b499febcccfd6920fe`；`vsurround-ctl.sh` `247654d80b79e46b8c9ca23cfa1f468209ec2045e8c726b6c481cde6f7308483`；`vsurround-asound.conf` `5c2ff850923db7212dda531bb635e02ecd290e0ce31a6b5c1277d08433074a48`；`alsa.conf` `2b6ba28646615647c38829d5c4de47a33a75853b4a63ff82122e557b4576b8f0`。
  - tar 内 `target/SYSTEM.md5`、`target/KERNEL.md5` 全量 `md5sum -c` 均 rc=0（`target/SYSTEM: OK`、`target/KERNEL: OK`）。

## 四、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/compile_check_all.sh` | 33 内置补丁零 fuzz、48/48 通过（rc=0） |
| `packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` | 全部 PASS（core/plugin/override/control） |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0 |
| `scripts/smoke-test-dune` | PASS=491 FAIL=0 SKIP=29 |
| `scripts/lint.sh -v` / `scripts/verify-kdk --strict` | FAIL=0 SKIP=0；errors=0 warnings=0 muted=0 |
| `scripts/verify-skin-clean.py` / `scripts/skin_button_contract.py` | PASS / PASS |
| `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过 |
| `scripts/ci-local.sh` / `scripts/audit-extra-scope.sh` | FAIL=0 SKIP=0（含 Ant） |
| `scripts/check-r219-dtb.py --selftest` | OK（dtc 1.4.5 / 1.7.0） |
| `git diff --check` / 仓库 `.orig/.rej` 扫描（排除 `build.*`） | rc=0 / 0 项 |

## 五、发布产物与站点上线回填（2026-12-29）

| 文件 | 字节 | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta114.tar` | 274,647,040 | `8f559d41874c2a378d87194caced708f7cff2feb9f31821d9f479a90423d6b66` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta114-Generic.img.gz` | 250,800,041 | `e221ed3de13332444a94c027e5d7f31c04a17aff76e3343fb6fed1df77c29ab9` |
| 镜像内 `dhdpci.ko`（101.10.591.33.20 同树，不变） | 4,401,968 | `06bc220258b74b317a1bf2c470fcff3ceb90844d1e1ee6f8d30fdf8ebe6ffbae` |
| 镜像内 `kodi.bin`（不变） | — | `231f2bf322d29f8bfca5b9dd589c80076e687d5104b4ae08854b342cc9ca26d4` |
| `dune-selftest.sh` / `dune-selftest.txt`（v6.9，不变） | 200,183 | `1550e78c32091af9083c7bc0fcee4452f28f20b6324fe274b012666ea948a927` |
| `Image.lzo`（不变） | — | `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985` |
| `dtb.img` / 单板 DTB（不变） | 87,972 | `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8` |

- 站点（WB 工作区相对路径）`firmware-site`：发布页、对外更新日志、真机回归矩阵（新增第 40 条）、`log-paths.html`（补充 `vsurround-ctl.sh`、`/storage/.config/vsurround-asound.conf`、`/storage/.config/vsurround.conf` 路径说明）同步 beta114 / v6.9；beta113 旧包撤下（404），beta113 章节标注为「历史版本（当前为 beta114，beta113 为稳定回退版）」，beta112 仍标注已撤下勿用。
- 线上校验：发布页、日志路径页、回归矩阵、自检脚本与 beta114 双包 HTTP 200，beta113 旧包 HTTP 404。

## 六、当前遇到的问题与后续如何处理（延续 R268 与 R269）

1. **beta112 真机启动循环（已撤回）**：见 `docs/fix/R268_beta112_bootloop_hotfix.md` 与 `docs/fix/BETA113_WB_BUILD_RECEIPT.md` 第六节；beta113 回退 ALSA 1.2.11 后的真机启动稳定性验收（回归矩阵第 39 条）仍未回填，beta114 完全沿用 beta113 的内核/驱动/ALSA 1.2.11 基线，须一并复验第 39 条。
2. **R269 默认启动安全（最高优先级）**：beta114 默认不创建 `/storage/.config/vsurround-asound.conf`、不加载插件，即使插件或覆盖模板异常也不影响开机与主界面。刷入后先按回归矩阵第 40 条做冷启动 + 重启 3 次，确认 `vsurround-ctl.sh status` 为 `off ... override absent`、`aplay --version` 为 1.2.11、无新增 ALSA 报错。
3. **开关与听感验收**：菜单开启/关闭都会自动重启 Kodi（约 1s）使 ALSA 配置生效；开启后仅处理 PCM 2.0，源码透传与多声道 PCM 不受影响。按交接单第 6 节先用默认参数（`width=1.45, ambience=0.30, bass_mono_hz=180, decor_delay_ms=0.35, gain=0.95`）验收，听感反馈后再调预设，不建议 `width>1.8`/`ambience>0.5`。
4. **异常回退**：若开启后异常，菜单关闭或 SSH `vsurround-ctl.sh off --restart`；若无法操作，删除 `/storage/.config/vsurround-asound.conf` 并重启即恢复 stock，无需刷机；若默认启动也异常，按 R268 方式全量回传 `dmesg`/`kodi.log`/`/flash/boot-trace/`。
5. **后续 ALSA 计划（不在本轮范围）**：若后续重试 ALSA 1.2.16.x，须先单独隔离 `soundconfig`，再重测虚拟环绕；当前保持 1.2.11。

## 七、真机验收清单（刷入 beta114 后逐项回填）

1. 版本与自检：确认 `1.0.1R1beta114`、自检 `dune-selftest v6.9`；`sh /usr/lib/coreelec/dune-selftest.sh` → `FAIL=0`，20s 全 PASS。
2. **默认启动安全（本轮最高优先级）**：不创建 `/storage/.config/vsurround-asound.conf`，冷启动 + 重启 3 次能进 Kodi 主界面；`aplay --version` 为 `1.2.11`；`vsurround-ctl.sh status` 为 `off ... override absent`；`dmesg`/`kodi.log` 无新增 ALSA 报错。
3. **虚拟环绕开关**：菜单 `插件/程序 → DuneHD 增强功能 → 音频 → TV 立体声虚拟环绕（PCM 2.0）` 开→Kodi 自动重启→`status` 为 `on ... override present`，立体声对白片段声场更宽、人声居中、低音不轰、无破音卡顿；关→Kodi 自动重启→`status` 为 `off ... override absent`、覆盖文件已删除、听感恢复原样。
4. **透传/多声道/稳定性**：AC3/DTS/TrueHD 源码透传正常；多声道 PCM 不被降为 2 声道；开启状态连续播放 10 分钟、暂停/恢复、切音轨、切分辨率、重启 3 次，`dmesg`/`kodi.log` 无 ALSA 插件报错、无 `snd_pcm_writei` 持续错误、无重启。
5. **启动稳定性（R268 延续）**：电视开启且 HDMI 正常连接下冷启动与连续 5 次重启，无约 9～10 秒硬复位；`/flash/boot-trace/boot-<n>.log` 出现 M1/M2/M3 与 `early_pstore=...`。
6. DHD 归零（有线网络下亦核对）：`dmesg | grep -c 'disagrees about version of symbol'` = 0、`WARNING: CPU` / `__local_bh_enable_ip` / `BUG_ON` = 0。
7. 蓝光 / DVD ISO：Emby 15045 无 index 蓝光 ISO 正常起播；15088 标准蓝光 ISO 与一部标准 DVD ISO 正常，DVD 无多余 BDMV 探测 ERROR。
8. 回归矩阵第 40、39、38、37、36、35、34、33 条全项通过；`systemctl --failed` 为空。
9. 异常回传：`dune-logs-v6.9-*.tar.gz`、`dmesg`、`kodi.log`、`aplay --version`/`aplay -l`、`vsurround-ctl.sh status` 输出、`/flash/boot-trace/` 全量、问题截图。
