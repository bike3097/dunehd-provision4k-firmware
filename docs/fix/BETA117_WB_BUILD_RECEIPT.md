# BETA117 WB 专属处理回执（R273 beta116 启动循环应急修复与取证补强 + 增量编译发布）

> 版本：`1.0.1R1beta117`（分支 `coreelec-21-cpm`，远端合并 HEAD `dd215412e9`，WB 提交后 HEAD 见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2026-12-31
> 对应交接：`docs/wb-followup-R273.md`、`docs/fix/R273_beta116_bootloop_smp_affinity.md`、`docs/fix/R273_checks_push_log.md`、`docs/fix/BETA116_WB_BUILD_RECEIPT.md`

## 一、本轮范围（R273，相对 beta116）

拉取远端最新提交 `dd215412e9`（R273），按交接单升版 `1.0.1R1beta117` 做增量编译并发布。

| 项 | 内容 |
|---|---|
| 真机依据 | 用户回传新 `boot-trace.zip`：beta116 三次启动均约 8.5~12s 后中断并回退 Android；HDMI EDID 有效（`hdmichecksum=0x85f30000`）；`early_pstore=none` 系 CoreELEC 未挂载 pstore 的取证缺陷，不能据此排除 panic；beta105（R261 修复 smp-affinity 前）可正常进桌面，beta107 起连续失败 |
| R273 smp-affinity 默认关闭 | `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/coreelec/smp-affinity.sh` 新增 `SMP_AFFINITY_ENABLE=no`（默认）闸门，在第一条 `assign_irq` 之前直接 `exit 0`，不写任何 `smp_affinity`，恢复 beta105 实际 no-op 行为；原路径修复与全部 IRQ 映射保留，受控 A/B 可 `echo 'SMP_AFFINITY_ENABLE=yes' > /storage/.config/smp-affinity.conf` |
| R273 boot-trace 取证补强 | `/usr/lib/libreelec/boot-trace.sh` 复制前 `mount -t pstore pstore /sys/fs/pstore`，修复 `early_pstore=none` 假阴性并保留 `/proc/last_kmsg`；早抓上一轮 `kodi.log`/`kodi_crash.log`/`wifi-selfheal.log` 为 `prev-*-<n>.log`；启动前 60s 把 dmesg 新增行写入 `live-<n>.log` 并单文件 `fsync(fd)`；M1 与首次快照移到全局 `sync` 之前，前 30s 采样间隔 1s（之后 3s），仍 180s 有界收尾 |
| R273 门禁 | `scripts/smoke-test-dune` 新增 R273 断言（默认关闭闸门位于第一条 `assign_irq` 前、pstore 挂载/prev/live/fsync/1s 采样/M1 顺序） |
| 范围约束 | 仅同步 `filesystem` 下两脚本并升版重打包；内核 4.9.269、Image.lzo、DTB、`dhdpci.ko`、Kodi、alsa-lib/alsa-utils 1.2.11、虚拟环绕插件与菜单、`dune-selftest v6.10` 均不变 |
| 版本同步 | `options` 升 `DUNE_RELEASE_TAG=1.0.1R1beta117`；新增 `release-notes-1.0.1R1beta117`（R273 段落 + beta116 及以下历史归档）；`scripts/smoke-test-dune` 33 处当前版本断言同步、保留 R273 门禁中 `docs/fix/R273_beta116_bootloop_smp_affinity.md` 历史文件名（构建前自检曾发现误替换并已精确回退）；README 当前版本与回执指向更新 |

## 二、重要口径（延续 beta103 / beta110 / beta113 / beta114 / beta115 / beta116）

- 内核仍为 Amlogic **4.9.269**（非 4.9.337 整包升级）；设备内核补丁 13 个、media_modules-aml 2 个、Kodi 内置补丁 **33 个**、901 个 `.ko` 模块；`CONFIG_DEBUG_ATOMIC_SLEEP=y` 保留；`CONFIG_PANIC_TIMEOUT=5` 保留。
- `ap6xxx-aml/dhdpci.ko` 仍为 101 源码 4.9.269 同树构建，SHA256 `06bc220258b74b317a1bf2c470fcff3ceb90844d1e1ee6f8d30fdf8ebe6ffbae`，与 beta110～beta116 完全一致；三类危险字符串均为 0。
- `Image.lzo` SHA256 `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985`、`kodi.bin` SHA256 `231f2bf322d29f8bfca5b9dd589c80076e687d5104b4ae08854b342cc9ca26d4`、`dtb.img` SHA256 `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`，均与 beta116 完全一致。
- 虚拟环绕插件仍为 **ELF 32-bit ARM EABI5**（`ARCH=arm` 用户态），默认不加载、不改动 stock 音频链路；`libasound`/`aplay` 仍 1.2.11，`dune-selftest` 仍 v6.10。
- 对外更新日志用户视角，不写编译/测试/补丁内部词；真机验收未执行，不冒充完成。

## 三、主机单测与 WB 增量编译执行记录

- 日志目录（WB 工作区相对路径）：`cache/beta117-build-20261229/`（`smoke_pre.log`、`compile_check_pre.log`、`release.log`、`mkimage.log`、`image_checks.log`、`gates_summary.log`、构建后 11 项门禁日志）。
- 构建前门禁：`sh -n smp-affinity.sh` / `sh -n boot-trace.sh` PASS；`SMP_AFFINITY_CONF=/nonexistent sh smp-affinity.sh` → exit 0 且无输出；`compile_check` 48/48；`smoke` 初次因 beta117 发布说明头部提及 R261 触发 R262 历史章节顺序断言（并修正 R273 文档名误替换）→ 精确调整措辞与断言后重跑 `PASS=487 FAIL=0 SKIP=33`，非产物问题。
- `scripts/image release`：exit 0（1m51s），`filesystem/*` 经 `cp -PR --remove-destination` 覆盖镜像内两脚本；`scripts/image mkimage`：exit 0（1m46s）。未重编任何包。
- **镜像内必检（`cache/beta117-build-20261229/image_checks.log`，31 项 ALL PASS）**：
  - `/etc/os-release` `VERSION="1.0.1R1beta117"`、`/etc/release-notes` 首行为 beta117；`/usr/lib/coreelec/dune-selftest.sh` 仍 `SELFTEST_VER="6.10"`（SHA256 `db0c615f3d0da941762f853b9d2dc61aace8e977ae4d484bd2920f1ae2fb0900`）。
  - `/usr/lib/coreelec/smp-affinity.sh` 含 `R273`、`SMP_AFFINITY_ENABLE:-no`、`if [ "${SMP_AFFINITY_ENABLE:-no}" != "yes" ]; then ... exit 0`，闸门 `gate=1694` 位于第一条 `assign_irq 'dhdpcie:*' 1`（`irq=1752`）之前，原 IRQ 映射保留；SHA256 `80316c5c16848b2f9de511f71863fd02ef6c760ff6aed2a7b0a47603b0e57fee`。
  - `/usr/lib/libreelec/boot-trace.sh` 含 `mount -t pstore pstore /sys/fs/pstore`、`pstore_fs=`、`prev-kodi-`、`live-`、`fsync(fd)`、`sleep 1`、`MILESTONE M1 trace_start`、`/proc/last_kmsg`；SHA256 `11e17da2b3835306b12ccf6f87132f704094e818576ba3670a5ef41e46604679`。
  - 与 beta116 完全一致：`dhdpci.ko` `06bc220258b74b317a1bf2c470fcff3ceb90844d1e1ee6f8d30fdf8ebe6ffbae`；`dtb.img` / 单板 DTB `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`；`Image.lzo` `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985`；`kodi.bin` `231f2bf322d29f8bfca5b9dd589c80076e687d5104b4ae08854b342cc9ca26d4`；`libasound.so.2.0.0` `473f5dda53bea1956b4327a801f8ec702b0a8ef4fb0d1ab81868466e0d4c0a47`；`aplay` `7ea9b7a2ce0d8cf612e970b0755f02c581c3c4440eaa1fcf15a2ccff8106742b`；`libasound_module_pcm_vsurround.so` `247888bf9e624b013f79d7447fcbd37c60f38656497fafc657d5de3aa20bf7b5`（ELF 32-bit ARM EABI5）；`vsurround-ctl.sh` `79a10d0337e6c84290c3febd55d8682627da87d243162310b87e22e0b7ec00cf`；`alsa.conf` `2b6ba28646615647c38829d5c4de47a33a75853b4a63ff82122e557b4576b8f0`；`AML-AUGESOUND.conf` 0 处 `vsurround`。
  - tar 内 `target/SYSTEM.md5`（`f30b62b8cd5a065ce301e683f59edb3b`）、`target/KERNEL.md5`（`b7a048134ad6ec16886fd108dae4db15`）流式 md5 全量校验一致。

## 四、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/compile_check_all.sh` | 33 内置补丁零 fuzz、48/48 通过（rc=0） |
| `packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` | 全部 PASS |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0（以 `bash` 执行） |
| `scripts/smoke-test-dune` | PASS=495 FAIL=0 SKIP=29（含 R273 门禁） |
| `scripts/lint.sh -v` / `scripts/verify-kdk --strict` | FAIL=0 SKIP=0；errors=0 warnings=0 muted=0 |
| `scripts/verify-skin-clean.py` / `scripts/skin_button_contract.py` | PASS / PASS（78 checks） |
| `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过 |
| `scripts/ci-local.sh` / `scripts/audit-extra-scope.sh` | FAIL=0 SKIP=0 |
| `scripts/check-r219-dtb.py --selftest` | OK（dtc 1.4.5 / 1.7.0） |
| `git diff --check` / 仓库 `.orig/.rej` 扫描（排除 `build.*`） | rc=0 / 0 项 |

## 五、发布产物与站点上线回填（2026-12-31）

| 文件 | 字节 | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta117.tar` | 274,657,280 | `d7bf933be9156480d989c481724b07206b2514a6c013ecbfd7db2c329cbbe16b` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta117-Generic.img.gz` | 250,811,239 | `121a96375aa10082ca2ff52aa5ee42e9d8dfc857538bb7179ec2624e48702621` |
| 镜像内 `smp-affinity.sh`（R273 默认关闭） | — | `80316c5c16848b2f9de511f71863fd02ef6c760ff6aed2a7b0a47603b0e57fee` |
| 镜像内 `boot-trace.sh`（R273 取证补强） | — | `11e17da2b3835306b12ccf6f87132f704094e818576ba3670a5ef41e46604679` |
| 镜像内 `dune-selftest.sh` / 站点 `dune-selftest.txt`（v6.10，不变） | — | `db0c615f3d0da941762f853b9d2dc61aace8e977ae4d484bd2920f1ae2fb0900` |
| 镜像内 `dhdpci.ko`、`Image.lzo`、`dtb.img`、`kodi.bin` | — | 与 beta116 完全一致（见第三节） |

- 站点（WB 工作区相对路径）`firmware-site`：发布页、对外更新日志 `DuneHD-ProVision4K-更新日志.md`（新增 beta117 章节、beta116 标历史版本）、真机回归矩阵（新增第 41 条 R273 验收，HTML 矩阵面板同步插入）、`log-paths.html` 同步 beta117；自检脚本仍 v6.10；beta116 旧包撤下（404），beta112 仍标注已撤下勿用。
- 线上校验：发布页、日志路径页、`dune-selftest.txt` 与 beta117 双包 HTTP 200，beta116 旧包 HTTP 404。

## 六、当前遇到的问题与后续如何处理（延续 R268 / R272 / R273）

1. **beta117 真机验收未执行（最高优先级）**：beta116 真机三次启动均约 8.5~12s 回退 Android，本轮 R273 是最高优先级嫌疑（R261 起 smp-affinity 第一次真正写 IRQ 亲和性）的应急验证；须先按交接单第 33–38 行与回归矩阵第 41 条验证默认启动能否恢复进桌面，不得冒充完成。
2. **若 beta117 仍启动循环**：回传整份 `/flash/boot-trace/`（必须包含新出现的 `live-*.log`、`prev-kodi-*.log`、`pstore-*` 与 `early_pstore=` 行）；同时说明是否拔掉 HDMI 或关电视后冷启动能进桌面。R273 已补 `mount -t pstore pstore /sys/fs/pstore`，`early_pstore=` 应出现 `mounted-now` 或有效 pstore 结果，据此直接判断 panic / last dmesg，不再盲猜。
3. **WiFi 长播风险回归**：默认关闭 smp-affinity 只撤销「CPU1 专供 WiFi」隔离优化，不改变 WiFi 驱动/固件/NVRAM/DPC 参数；若真机确认启动恢复，需留意此前 R251 的 WiFi soft lockup 风险（长时间高码率播放/WiFi 高负载）是否回归，再评估改为安全的按 IRQ 逐个验签或延迟到桌面后再绑定；受控 A/B 时才创建 `/storage/.config/smp-affinity.conf` 写 `SMP_AFFINITY_ENABLE=yes`。
4. **beta116 虚拟环绕与启动稳定性条目未回填**：若 beta117 恢复进桌面，需一并复验回归矩阵第 40 条（R269–R272 虚拟环绕默认 stock 安全、覆盖拒绝、菜单开关与预设、透传/多声道）与第 39 条（beta113/beta117 启动稳定性）；若 Kodi 实际输出 2.0 但 `guisettings.xml` 持久化为 `channels=2` 导致 R272 误拒绝，按 `docs/fix/R272_virtual_surround_ux_selftest.md` 撤销条件回传证据评估。
5. **beta112 已撤下勿用**：beta112 的 ALSA 1.2.16.1/1.2.16 升级在真机 HDMI 连接下约 9～10 秒启动循环，beta113 起已回退到 1.2.11；当前 beta117 沿用 1.2.11。
6. **异常回退**：若虚拟环绕开启异常，菜单关闭或 SSH `vsurround-ctl.sh off --restart`，或删除 `/storage/.config/vsurround-asound.conf` 后重启恢复 stock；若默认启动异常按 R268/R273 回传 `dmesg`/`kodi.log`/`/flash/boot-trace/`。

## 七、真机验收清单（刷入 beta117 后逐项回填）

1. **启动恢复（最高优先级）**：刷入后首次启动能进 CoreELEC 主界面（不再约 10s 回退 Android）；连续冷启动/重启 3 次均可进桌面；`/flash/boot-trace/boot-<n>.log` 出现 M1/M2/M3 与 `DESKTOP REACHED`；`systemctl --failed` 为空。
2. **默认未启用 smp-affinity**：`/storage/.config/smp-affinity.conf` 不存在；`systemctl status smp-affinity.service` 为 active (exited) 但无亲和性改写（SSH 读 `/proc/irq/*/smp_affinity` 对照：dhdpcie IRQ 不再是脚本指定的 CPU1 独占）；WiFi 可连、可播放。
3. **取证补强生效**：`early_pstore=` 出现 `mounted-now` 或有效 pstore 结果；`/flash/boot-trace/` 含 `live-<n>.log`（前 60s 实时 dmesg）、`prev-kodi-<n>.log`、`pstore-<n>/`；若仍循环，全量回传并说明拔掉 HDMI 或关电视后冷启动能否进桌面。
4. **恢复后功能复验**：确认 WiFi 可用、Kodi 音频/播放正常；按第 40 条复验虚拟环绕默认安全、覆盖拒绝、开关与三档预设、1/3..8 声道与 AC3/DTS/TrueHD 透传；按第 39 条复验启动稳定性。
5. **保留默认配置**：保持不创建 `/storage/.config/smp-affinity.conf`，后续再决定是否做 `SMP_AFFINITY_ENABLE=yes` 的受控 A/B。
6. 覆盖/边界回归：版本 `1.0.1R1beta117`、自检 `dune-selftest v6.10` `FAIL=0`；DHD 归零（`dmesg | grep -c 'disagrees about version of symbol'` = 0、`WARNING: CPU` / `__local_bh_enable_ip` / `BUG_ON` = 0）；蓝光 / DVD ISO 正常起播；回归矩阵第 41、40、39、38、37、36、35、34、33 条全项通过，未测项标明未执行。
