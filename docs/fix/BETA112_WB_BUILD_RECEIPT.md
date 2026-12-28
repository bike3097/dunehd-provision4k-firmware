# BETA112 WB 专属处理回执（R267 ALSA 用户态升级 + 增量编译发布）

> 版本：`1.0.1R1beta112`（分支 `coreelec-21-cpm`，合并 HEAD `076672785f`，WB 提交后 HEAD 见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2026-12-28
> 对应交接：`docs/fix/R267_alsa_userspace_upgrade.md`、`docs/wb-followup-R267.md`、`docs/fix/BETA111_WB_BUILD_RECEIPT.md`

## 一、本轮范围（R267 追加，相对 beta111）

拉取远端最新 4 个提交（`5b9275e40a` 日志表述修正、`049bd26bbe` ALSA 用户态升级、`fdc771adc4` 升级回执、`076672785f` WB 交接与 aloop CVE 适用性说明），其中 `049bd26bbe` 注明「需下次 WB 构建才进入镜像」，故按交接单第 3 节升版 `1.0.1R1beta112` 做增量编译并发布：

| 项 | 内容 |
|---|---|
| ALSA 用户态升级 | `alsa-lib` 1.2.11 → `1.2.16.1`（SHA256 `f740db7f488255944ffd4428416ee3390a96742856916433df468c281436480e`）；`alsa-utils` 1.2.11 → `1.2.16`（SHA256 `092399d5e8749a1d5e188e393157521cec4b75693b60ebb79bbce728cff2232c`）；删除已并入上游 1.2.16.1 的 `alsa-0001-topology--correct-version-script-path.patch`，保留 `alsa-lib-asound.conf_configdir.patch`（`--fuzz=0` 通过，配置搜索含 `/run/asound.conf` 与 `/storage/.config/asound.conf`） |
| 范围约束 | 仅用户态 ALSA；内核仍为 4.9.269，未改任何 `sound/` 驱动、T9015/TDM/HDMI/SPDIF 或 DTB；已核对 4.9.269 的 `snd-aloop` 不含 5.15+ shared sound-timer 实现，CVE-2026-139273 不适用，无需回填 |
| 旧目录清理 | 按交接单第 2 节，先 `scripts/clean alsa-lib`、`scripts/clean alsa-utils`，清除构建树内 1.2.11 的 `build/`、`install_pkg/`、`qa_checks/` 残留与 stamp，避免 `aplay` 仍停留在 1.2.11 |
| 版本同步 | `options` 的 `DUNE_RELEASE_TAG` 升为 `1.0.1R1beta112`；新增 `release-notes-1.0.1R1beta112`（含 R267 ALSA 段落）；`smoke-test-dune` 31 处当前版本断言同步为 beta112；README 当前版本与回执指向更新 |

## 二、重要口径（延续 beta103 / beta107 / beta109 / beta110 / beta111）

- 内核仍为 Amlogic **4.9.269**（非 4.9.337 整包升级）；设备内核补丁 13 个、media_modules-aml 2 个、Kodi 内置补丁 **33 个**、901 个 `.ko` 模块；`CONFIG_DEBUG_ATOMIC_SLEEP=y` 保留；DTB 仍为 `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`（87972 B）未变。
- `ap6xxx-aml/dhdpci.ko` 仍为 101 源码 4.9.269 同树构建，版本串 `101.10.591.33.20 (20230725-3)(gdbe2bd9)`，vermagic `4.9.269 SMP preempt mod_unload modversions aarch64`，SHA256 与 beta110/beta111 完全一致；三类危险字符串（`scheduling mem dump` / `Force BUG_ON` / `BUG_ON for pcie link down`）均为 0。
- 截屏定案不变：仅输出干净 GL GUI/字幕覆盖层+黑底（不含影片画面），不恢复 amvideocap/GE2D 视频层回退。
- `libasound.so.2` SONAME/ABI 未变，Kodi 等功能包不强制重编，运行时直接使用新库。
- 对外更新日志用户视角，不写编译/测试/补丁内部词；真机验收未执行，不冒充完成。

## 三、WB 增量编译执行记录与构建环境修复

- 日志目录（WB 工作区相对路径）：`cache/beta112-build-20261228/`（`release.log`、`mkimage.log`、`clean_alsa.log`、11 项门禁日志与 `host-os-release.bak`）。
- **构建环境修复（仅宿主机，未改动仓库源码）**：
  1. 宿主机 `/usr/lib/os-release` 为 12-20 遗留的 CoreELEC 模板（`ID=""`），覆盖了 `/etc/lsb-release` 的 Ubuntu 识别，使 `scripts/checkdeps` 落入 `unsupported distro` 默认分支要求 `xfonts-utils`；已恢复为与 `/etc/lsb-release` 一致的 Ubuntu 24.04 标准内容（原文件备份 `cache/beta112-build-20261228/host-os-release.bak`）。
  2. `xfonts-utils` 的 dpkg 文件清单损坏导致 `mkfontdir`/`mkfontscale`/`bdftopcf` 二进制缺失；已 `apt-get install --reinstall -y xfonts-utils` 恢复，`scripts/checkdeps` 通过。
  3. ALSA 1.2.16.1 的 `configure.ac` 要求 Autoconf ≥ 2.72，而构建工具链为 2.71；ALSA 1.2.16 的 `configure.ac` 要求 `AM_GNU_GETTEXT_VERSION([0.25.1])`，而工具链 `autopoint` 为 0.22.5。已在构建环境编译安装 Autoconf 2.72（`/opt/autoconf-2.72`）与 gettext 0.25.1（`/opt/gettext-0.25.1`），并将构建树 `toolchain/bin` 内 `autoconf`/`autoheader`/`autom4te`/`autoreconf`/`autopoint` 指向新版本，保留 `aclocal`/`automake` 1.16.5；两包 autoreconf 单独验证 rc=0。上述均为构建环境升级，仓库源码与提交内容不受影响。
- `scripts/image release`：exit 0（1m14s，源码包与 ALSA 包已在前序尝试中下载解压）；`scripts/image mkimage`：exit 0（1m24s）。
- **镜像内 ALSA 必检（按交接单第 3 节逐项核对）**：
  - `/etc/os-release` `VERSION="1.0.1R1beta112"`、`/etc/release-notes` 首行为 beta112；`/usr/lib/coreelec/dune-selftest.sh` `SELFTEST_VER="6.9"`。
  - `/usr/lib/libasound.so.2.0.0` 存在且含版本串 `1.2.16.1`；`/usr/lib/libatopology.so.2.0.0` 存在且含 `1.2.16.1`；`/usr/lib/alsa-topology/libalsatplg_module_nhlt.so` 保留。
  - `/usr/bin/aplay`、`/usr/bin/amixer` 存在；`aplay` 含 `%s: version 1.2.16 by Jaroslav Kysela`；上述 4 个二进制中 `1.2.11` 字符串命中均为 0。
  - `alsamixer` 已由新 `alsa-utils 1.2.16` 实际编出（ARM EABI5 可执行，`install_pkg/alsa-utils-1.2.16/.noinstall/alsamixer`，SHA256 `48085e861440c16ecfc0190ec2bae5e4b8564d07fb116feca567924383099113`），但按仓库既有的 `post_makeinstall_target` 策略转入 `.noinstall`，与 beta111 及更早版本一致，**未装入镜像**；因此对外日志与回归矩阵均按实际可用的 `aplay`/`amixer` 表述，不声称镜像内含 `alsamixer`。
  - `/usr/share/alsa/alsa.conf` 配置搜索含 `/run/asound.conf` 与 `/storage/.config/asound.conf`（`alsa-lib-asound.conf_configdir.patch` 生效）。
  - `libasound.so.2.0.0` SHA256 `b156b1249b4ef1ac8e5cfdf9ed02148efa2b106eb506e07712ef86dcf61bc364`；`aplay` SHA256 `a880af4e90957dcf1f28424e0397c4b9f3025654e72fc97629189948603ff9d7`。
  - tar 内 `target/SYSTEM.md5`、`target/KERNEL.md5` 全量 `md5sum -c` 均 rc=0。

## 四、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/compile_check_all.sh` | 33 内置补丁零 fuzz、48/48 通过（rc=0） |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0 |
| `scripts/smoke-test-dune` | PASS=490 FAIL=0 SKIP=29 |
| `scripts/lint.sh -v` / `scripts/verify-kdk --strict` | FAIL=0 SKIP=0；errors=0 warnings=0 muted=0 |
| `scripts/verify-skin-clean.py` / `scripts/skin_button_contract.py` | PASS / PASS |
| `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过 |
| `scripts/ci-local.sh` / `scripts/audit-extra-scope.sh` | FAIL=0 SKIP=0（含 Ant） |
| `scripts/check-r219-dtb.py --selftest` | OK（dtc 1.4.5 / 1.7.0） |
| `git diff --check` / 仓库 `.orig/.rej` 扫描（排除 `build.*`） | rc=0 / 0 项 |

## 五、发布产物与站点上线回填（2026-12-28）

| 文件 | 字节 | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta112.tar` | 274,677,760 | `d3c652c88ad6028b96daf775343c45e41f74946b9992473791e98ee2dc2e7168` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta112-Generic.img.gz` | 250,834,059 | `cf913e856093c38cf2db18de94efb7eaedb708eee9a387634d11b2550e9c12b3` |
| 镜像内 `dhdpci.ko`（101.10.591.33.20 同树，不变） | 4,401,968 | `06bc220258b74b317a1bf2c470fcff3ceb90844d1e1ee6f8d30fdf8ebe6ffbae` |
| 镜像内 `kodi.bin`（不变） | — | `231f2bf322d29f8bfca5b9dd589c80076e687d5104b4ae08854b342cc9ca26d4` |
| `dune-selftest.sh` / `dune-selftest.txt`（v6.9，不变） | 200,183 | `1550e78c32091af9083c7bc0fcee4452f28f20b6324fe274b012666ea948a927` |
| `Image.lzo`（不变） | — | `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985` |
| `dtb.img` / 单板 DTB（不变） | 87,972 | `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8` |

- 站点（WB 工作区相对路径）`firmware-site`：发布页、更新日志、真机回归矩阵（新增第 38 条）、`log-paths.html` 同步 beta112 / v6.9；beta111 旧包撤下（404）。
- 线上校验：发布页、日志路径页、回归矩阵、自检脚本与 beta112 双包 HTTP 200，beta111 旧包 HTTP 404。

## 六、当前遇到的问题与后续如何处理（延续 beta110/beta111 真机反馈）

beta110 回执第七节 #1–#6、beta111 回执第七节 #1–#6 与回归矩阵第 36、37、38 条仍待真机回填；本轮 beta112 未新增真机问题，仅完成 R267 ALSA 用户态升级进入镜像。

1. **真机优先**：如尚未刷入 beta110/beta111，可直接刷 beta112（覆盖 R265/R266/R267 全部修复）；如已刷 beta111 且运行正常，可按需 OTA 至 beta112 获取 ALSA 用户态 1.2.16.1/1.2.16。
2. **ALSA 真机验收**：按 `docs/wb-followup-R267.md` 第 4 节，确认 `aplay --version` 输出 `aplay: version 1.2.16`、`aplay -l` 列出 `AML-AUGESOUND`（HDMI / SPDIF）、`amixer` 可调音量；回归 HDMI PCM、SPDIF、Kodi 启停/切歌/拖动/音量 0–100/长播 5 分钟、休眠唤醒重启后声卡状态。注意 `alsamixer` 按仓库策略未装入镜像，真机验收以 `amixer` 为准。
3. **异常回退**：若出现无声、爆音、Kodi 启动失败或声卡丢失，保留 `kodi.log` 与 `dmesg`，回退方案为 revert `049bd26bbe` 后重编 ALSA 用户态包。
4. **构建环境可复现性**：本轮升级的 Autoconf 2.72 / gettext 0.25.1 位于构建机 `/opt` 与构建树 `toolchain/bin`，未写入仓库；若后续在干净构建机重编，需先准备同等版本工具链（ALSA 1.2.16.1/1.2.16 的 `configure.ac` 硬性要求）。

## 七、真机验收清单（刷入 beta112 后逐项回填）

1. 版本与自检：确认 `1.0.1R1beta112`、自检 `dune-selftest v6.9`；`sh /usr/lib/coreelec/dune-selftest.sh` → `FAIL=0`，20s 全 PASS。
2. ALSA 用户态：`aplay --version` → `1.2.16`；`aplay -l` 正常列出 `AML-AUGESOUND`；`amixer` 可读写音量；HDMI / SPDIF PCM 2.0 无爆音、断音；Kodi 启停/切歌/拖动/音量 0–100/长播 5 分钟、休眠/唤醒/重启后声卡状态保持。
3. 启动稳定性：升级后进 CoreELEC 桌面，无约 9s 反复硬复位、无首次升级回退安卓；`/flash/boot-trace/boot-N.log` 出现 `MILESTONE M1/M2/M3`。
4. DHD 归零（有线网络下亦核对）：`dmesg | grep -c 'disagrees about version of symbol'` = 0、`WARNING: CPU` / `__local_bh_enable_ip` / `BUG_ON` = 0；`modinfo /usr/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko` 版本 `101.10.591.33.20`、vermagic 4.9.269。
5. 蓝光 / DVD ISO：播放 Emby 15045 无 index 蓝光 ISO 正常起播；15088 标准蓝光 ISO 与一部标准 DVD ISO 正常，DVD 无多余 BDMV 探测 ERROR。
6. 回归矩阵第 38、37、36、35、34、33 条全项通过；`systemctl --failed` 为空。
7. 异常回传：`dune-logs-v6.9-*.tar.gz`、`dmesg`、`kodi.log`、`aplay --version`/`aplay -l` 输出、`/flash/boot-trace/`（含 `pstore-*` 若有）、问题截图。
