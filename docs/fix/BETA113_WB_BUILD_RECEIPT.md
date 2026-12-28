# BETA113 WB 专属处理回执（R268 beta112 启动循环紧急恢复 + 增量编译发布）

> 版本：`1.0.1R1beta113`（分支 `coreelec-21-cpm`，合并 HEAD `0452d0ff48`，WB 提交后 HEAD 见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2026-12-28
> 对应交接：`docs/fix/R268_beta112_bootloop_hotfix.md`、`docs/wb-followup-R268.md`、`docs/fix/BETA112_WB_BUILD_RECEIPT.md`

## 一、本轮范围（R268，相对 beta112）

拉取远端最新 1 个提交 `0452d0ff48 fix(r268): beta112 bootloop hotfix - revert ALSA to 1.2.11 and capture pstore early`。该提交明确「需 WB 按交接单构建 beta113 后确认可进桌面」，且 beta112 已上线固定 SHA256，故按交接单第 1、2 节升版 `1.0.1R1beta113` 做增量编译并发布。

| 项 | 内容 |
|---|---|
| ALSA 用户态紧急回退 | `alsa-lib` 1.2.16.1 → `1.2.11`（SHA256 `9f3f2f69b995f9ad37359072fbc69a3a88bfba081fc83e9be30e14662795bb4d`）；`alsa-utils` 1.2.16 → `1.2.11`（SHA256 `9ac6ca3a883f151e568dcf979b8d2e5cbecc51b819bb0e6bb8a2e9b34cc428a7`）；恢复 `alsa-0001-topology--correct-version-script-path.patch`，仅保留该补丁与 `alsa-lib-asound.conf_configdir.patch` |
| boot-trace 取证前移 | 读 boot-count 后立刻复制 `/sys/fs/pstore` 与 `/var/lib/systemd/pstore` 到 `/flash/boot-trace/pstore-<n>/`、`pstore-systemd-<n>/`，立即保存早期 `dmesg` 尾 300 行到 `dmesg-<n>.log`，再写 boot-count、启动头（新增 `early_pstore=...`）并 `sync`；M1 仍在之后记录 |
| 范围约束 | 仅用户态 ALSA 回退 + `boot-trace.sh`；内核 4.9.269、`Image.lzo`、DTB、`dhdpci.ko`、Kodi 均不变；`soundconfig`/`90-alsa-restore.rules` 行为回到 beta111 稳定组合 |
| 旧目录清理 | 按交接单第 2 节，先 `scripts/clean alsa-lib`、`scripts/clean alsa-utils`，清除构建树内 1.2.16.1/1.2.16 的 `build/`、`install_pkg/`、`qa_checks/` 残留与 stamp，避免降级后残留 `libasound`/`aplay` 1.2.16 |
| 版本同步 | `options` 的 `DUNE_RELEASE_TAG` 升为 `1.0.1R1beta113`；新增 `release-notes-1.0.1R1beta113`（含 R268 段落）；`smoke-test-dune` 31 处当前版本断言同步为 beta113；README 当前版本与回执指向更新 |

## 二、重要口径（延续 beta103 / beta107 / beta109 / beta110 / beta111 / beta112）

- 内核仍为 Amlogic **4.9.269**（非 4.9.337 整包升级）；设备内核补丁 13 个、media_modules-aml 2 个、Kodi 内置补丁 **33 个**、901 个 `.ko` 模块；`CONFIG_DEBUG_ATOMIC_SLEEP=y` 保留；DTB 仍为 `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`（87972 B）未变。
- `ap6xxx-aml/dhdpci.ko` 仍为 101 源码 4.9.269 同树构建，版本串 `101.10.591.33.20 (20230725-3)(gdbe2bd9)`，vermagic `4.9.269 SMP preempt mod_unload modversions aarch64`，SHA256 `06bc220258b74b317a1bf2c470fcff3ceb90844d1e1ee6f8d30fdf8ebe6ffbae`，与 beta110/beta111/beta112 完全一致；三类危险字符串（`scheduling mem dump` / `Force BUG_ON` / `BUG_ON for pcie link down`）均为 0。
- `Image.lzo` SHA256 `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985`，与 beta112 完全一致；`kodi.bin` SHA256 与 beta112 完全一致。
- 截屏定案不变：仅输出干净 GL GUI/字幕覆盖层+黑底（不含影片画面），不恢复 amvideocap/GE2D 视频层回退。
- 对外更新日志用户视角，不写编译/测试/补丁内部词；明确标注 beta112 已撤下勿用；真机验收未执行，不冒充完成。

## 三、WB 增量编译执行记录

- 日志目录（WB 工作区相对路径）：`cache/beta113-build-20261228/`（`clean_alsa.log`、`release.log`、`mkimage.log`、构建前门禁与 11 项构建后门禁日志）。
- 构建前门禁：`compile_check` 48/48（rc=0）、`smoke` PASS=482 FAIL=0 SKIP=33、`lint` FAIL=0 SKIP=0。
- `scripts/clean alsa-lib` + `scripts/clean alsa-utils`：清除 `alsa-lib-1.2.16.1`、`alsa-utils-1.2.16` 的 `build/`、`install_pkg/`、`qa_checks/`（rc=0，清理后无残留目录）。
- `scripts/image release`：exit 0（1m24s）；`scripts/image mkimage`：exit 0（1m06s）。
- **镜像内必检（按交接单第 3 节逐项核对）**：
  - `/etc/os-release` `VERSION="1.0.1R1beta113"`、`/etc/release-notes` 首行为 beta113；`/usr/lib/coreelec/dune-selftest.sh` `SELFTEST_VER="6.9"`。
  - `/usr/lib/libasound.so.2.0.0` 存在且版本串 `1.2.11`，不含 `1.2.16.1`；`/usr/lib/libatopology.so.2.0.0` 存在且版本串 `1.2.11`；`/usr/bin/aplay` 含 `%s: version 1.2.11 by Jaroslav Kysela`；`/usr/bin/amixer` 含 `amixer version 1.2.11`；上述 4 个二进制中 `1.2.16` 字符串命中均为 0。
  - `/usr/lib/udev/rules.d/90-alsa-restore.rules` 仍含 `RUN+="soundconfig %k"`；`/usr/lib/udev/soundconfig` 存在；`/usr/share/alsa/alsa.conf` 配置搜索含 `/run/asound.conf` 与 `/storage/.config/asound.conf`。
  - `/usr/lib/libreelec/boot-trace.sh` 含 `R268`、`early_pstore`、`dmesg-$n.log`，且 `capture_pstore /sys/fs/pstore` 与 `capture_pstore /var/lib/systemd/pstore` 位于 `stamp "=== BOOT #$n ==="` 之前；`sh -n` 语法通过。
  - `libasound.so.2.0.0` SHA256 `473f5dda53bea1956b4327a801f8ec702b0a8ef4fb0d1ab81868466e0d4c0a47`；`aplay` `7ea9b7a2ce0d8cf612e970b0755f02c581c3c4440eaa1fcf15a2ccff8106742b`；`amixer` `743fb81fb4d2bb419b621544325ad3fe416d65bccda377acb59584644981a781`；`boot-trace.sh` `5fbf511d285b57c6eaefe2f06ea8b4c3a243eb73f9e0f0f1c4c64d8728885b6c`。
  - tar 内 `target/SYSTEM.md5`、`target/KERNEL.md5` 全量 `md5sum -c` 均 rc=0（`target/SYSTEM: OK`、`target/KERNEL: OK`）。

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
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta113.tar` | 274,636,800 | `6bb154e79cfa9e4b59b4a37055c81cfbb8ae43f14364f1d7389fe28b61c842cf` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta113-Generic.img.gz` | 250,793,514 | `c6242455339961d2671b1e0d8273add16587cc2aa470e2608e385a8450658c46` |
| 镜像内 `dhdpci.ko`（101.10.591.33.20 同树，不变） | 4,401,968 | `06bc220258b74b317a1bf2c470fcff3ceb90844d1e1ee6f8d30fdf8ebe6ffbae` |
| 镜像内 `kodi.bin`（不变） | — | `231f2bf322d29f8bfca5b9dd589c80076e687d5104b4ae08854b342cc9ca26d4` |
| `dune-selftest.sh` / `dune-selftest.txt`（v6.9，不变） | 200,183 | `1550e78c32091af9083c7bc0fcee4452f28f20b6324fe274b012666ea948a927` |
| `Image.lzo`（不变） | — | `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985` |
| `dtb.img` / 单板 DTB（不变） | 87,972 | `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8` |

- 站点（WB 工作区相对路径）`firmware-site`：发布页、对外更新日志、真机回归矩阵（新增第 39 条）、`log-paths.html`（补充 `pstore-*`、`pstore-systemd-*`、`dmesg-*.log` 与 `early_pstore` 说明）同步 beta113 / v6.9；beta112 旧包撤下（404），更新日志与发布页明确标注 beta112 已撤下勿用。
- 线上校验：发布页、日志路径页、回归矩阵、自检脚本与 beta113 双包 HTTP 200，beta112 旧包 HTTP 404。

## 六、当前遇到的问题与后续如何处理（R268 真机启动循环）

1. **beta112 真机故障（已撤回）**：用户上传 `boot-trace.zip` 显示 boot-2（beta112 首启，无 HDMI EDID，`vout=576cvbs`）成功，随后 boot-3～8（有 HDMI EDID，`hdmichecksum=0x85f30000`）每轮仅写完 9 行启动头、up=8.54～9.69s、无 M1、无 kodi、无 pstore；`reset_hard=no`、`reset_soft=no`。beta112 相对 beta111 仅改 ALSA 用户态，首要嫌疑是启动早期 `90-alsa-restore.rules` 触发 `soundconfig %k` 调用新 `amixer`/`libasound` 处理 HDMI 声卡控制项；未拿到 panic 现场，不能断言。次要嫌疑为 DHD/PCIe 热重启失败路径，已复核 `BCMDBG_ASSERT` 未启用、`dhdpci.ko` 与 beta111 完全相同。
2. **beta113 处置**：紧急回退 ALSA 用户态到 1.2.11（等价 revert `049bd26bbe`）+ 前移 pstore/早期 dmesg 取证，作为干净 A/B 与取证版本；内核/驱动/Kodi 不变。
3. **若 beta113 仍循环**：立即全量打包 `/flash/boot-trace/` 回传（必须含最新 `pstore-*`、`pstore-systemd-*`、`dmesg-*.log`、`boot-*.log`、`boot-count`），并说明失败前电视是否开启、HDMI 是否连接、是否刚做过 OTA 或断电；按 `docs/wb-followup-R268.md` 第 5 节，有 pstore 则按 panic 栈定位，无 pstore 但有 dmesg 则重点查最后加载的模块/HDMI 与看门狗复位源（`CONFIG_AMLOGIC_WDT`、PMIC、`reset_hard` 来源）。
4. **可选先行 A/B（不刷机，beta112 上亦可做）**：关闭电视或拔 HDMI 线后冷启动，若能进桌面则基本锁定 HDMI/EDID/音频链路；若拔 HDMI 仍循环则更偏向 DHD/电源/其他驱动。
5. **后续 ALSA 计划（不在本轮范围）**：若 beta113 回退后恢复稳定，暂保持 1.2.11；后续重试 1.2.16.x 时单独隔离 `soundconfig`/`amixer` 与 `libasound`（例如先禁用 udev `soundconfig` 观察），每次只改一个变量，并保留 R268 取证。
6. **构建环境说明**：beta112 阶段为构建 ALSA 1.2.16.x 在 `/opt/autoconf-2.72`、`/opt/gettext-0.25.1` 安装的工具链增强仍保留在构建机，不影响 1.2.11 回退编译，仓库源码未依赖这些环境改动。

## 七、真机验收清单（刷入 beta113 后逐项回填）

1. 版本与自检：确认 `1.0.1R1beta113`、自检 `dune-selftest v6.9`；`sh /usr/lib/coreelec/dune-selftest.sh` → `FAIL=0`，20s 全 PASS。
2. **启动稳定性（本轮最高优先级）**：电视开启且 HDMI 正常连接下冷启动，能进 CoreELEC 桌面；`/flash/boot-trace/boot-<n>.log` 出现 M1/M2/M3 与 `early_pstore=...`；连续重启 5 次（重启菜单/断电冷启各至少 2 次），无约 9～10 秒硬复位。
3. ALSA 回退确认：`aplay --version` 回到 `version 1.2.11`；`aplay -l` 正常列出 `AML-AUGESOUND`（HDMI / SPDIF）；`amixer` 可调音量；HDMI PCM 2.0 无爆音/断音；Kodi 启停/切歌/拖动/音量 0–100/长播 5 分钟、休眠/唤醒/重启后声卡状态保持。
4. DHD 归零（有线网络下亦核对）：`dmesg | grep -c 'disagrees about version of symbol'` = 0、`WARNING: CPU` / `__local_bh_enable_ip` / `BUG_ON` = 0；`modinfo /usr/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko` 版本 `101.10.591.33.20`、vermagic 4.9.269。
5. 蓝光 / DVD ISO：播放 Emby 15045 无 index 蓝光 ISO 正常起播；15088 标准蓝光 ISO 与一部标准 DVD ISO 正常，DVD 无多余 BDMV 探测 ERROR。
6. 回归矩阵第 39、38、37、36、35、34、33 条全项通过；`systemctl --failed` 为空。
7. 异常回传：`dune-logs-v6.9-*.tar.gz`、`dmesg`、`kodi.log`、`aplay --version`/`aplay -l` 输出、`/flash/boot-trace/` 全量（含 `pstore-*`、`pstore-systemd-*`、`dmesg-*.log`、`boot-*.log`、`boot-count`）、问题截图。
