# R225 交接单：全量检查修复、文档清理与 beta82 WB 验收

目标版本：`1.0.1R1beta82`（累积包含 R217–R225，皮肤 `2.0.0~rc167`，`dune-control 1.0.15`，`dune-features 1.0.1`，`dune-selftest v5.3`）
开发侧报告：`docs/fix/R225_full_audit_cleanup.md`、`docs/fix/R224_vfs_emby_addon_audit.md`、`docs/fix/R223_plugin_first_click_fix.md`、`docs/fix/R222_remove_duplicate_cache.md`
Kodi 补丁：`kodi-101.50-builtin-fastvfs.patch` → `kodi-102` → `kodi-103` → `kodi-104` → `kodi-105` → `kodi-106` → `kodi-107` → `kodi-108` → `kodi-109` → `kodi-110` → `kodi-111` → `kodi-112` → `kodi-113-r222-remove-duplicate-cache.patch` → `kodi-dovi-cmv40-compat.patch`
基线：`e0614d7a6713369bbcfe42152223f1cdaec3dbf1`

## 一、R225 本轮改动

1. 修复 `scripts/audit-extra-scope.sh` 的 DTB 反编译断言：从固定字符串改为语义正则，兼容 dtc 1.4.5 输出 `"clk_uart", "clk_gate"` 与 `<0x0>`；`dtb.img` 与 `sc2_s905x4_tencent_aurora4pro.dtb` SHA256 均为 `a269f5ad57d5d381148b657a95b866f10f6ba39f46adf4db9239000468350553`。
2. 补齐 `scripts/lint-scope.txt`：加入 `kodi-config`、`pastekodi`、`legacy-addons-stale-cleanup`；修正 `pastekodi` 中 `h)` 与 `?)` 分支顺序（消除 SC2221/SC2222）。
3. `scripts/smoke-test-dune` 去掉当前 release tag / dune-control / 皮肤版本的字面量硬编码：分别从 `options` 与 addon.xml 动态读取；新增 R225 门禁（计数由 330 增至 331）。
4. 清理冗余文档/产物：删除 `docs/fix/logs/`（历史原始构建日志，约 9.5MB）、`docs/site/`（旧站点快照）、`Plan/` 与 4 份过期重复 `docs/plan-*.md`；同步更新 README 导航与历史口径说明，git 历史仍可追溯。
5. 无运行时逻辑改动，不需要回退代码；若需回退仅 revert 本提交即可。

## 二、WB 构建步骤

1. 拉取 `coreelec-21-cpm` 最新源码（当前 HEAD 见提交记录）；确认 `options` 的 `DUNE_RELEASE_TAG=1.0.1R1beta82`，`release-notes-1.0.1R1beta82` 存在。
2. 按既有完整构建流程执行（不要复用已打旧补丁的 Kodi 源目录）：
   - 删除旧 Kodi 解压/编译目录与 `image/.stamps/kodi`（R222 补丁 113 删除源文件和 CMake 条目，必须干净重编 Kodi）。
   - 应用全部 14 个补丁（含 103/104/dovi，`--fuzz=0 --batch`，无 `.rej/.orig`）。
   - 执行完整 release 构建与 `mkimage`（`PROJECT=Amlogic-ce DEVICE=Amlogic-ng ARCH=arm make image` 或 WB 既有流程）。
3. 构建后门禁（全部在仓库根目录执行）：
   - `bash tools/emby-r146/compile_check_all.sh`：本机缺基线 tar/build 为 SKIP；WB 必须真实 PASS（11 个核心补丁零 fuzz + 交叉 flags 编译检查）。
   - `bash tools/emby-r146/compile_check_dvl5.sh`：须 PASS（101/102/103 应用 + DV L5 编译）。
   - `bash tools/fastvfs-harness/build_and_run_builtin.sh` 与 `bash tools/fastvfs-harness/build_and_run.sh`：须真实 PASS（内置 68 / 独立 42；本机 libcurl 7.81 缺 `curl_easy_header` 为 SKIP）。
   - `./scripts/lint.sh -v`、`./scripts/verify-kdk --strict`、`./scripts/verify-addon-filteredmovies`（WB 有源码 tar 时不得 SKIP）、`./scripts/smoke-test-dune`（开发机基线 `PASS=331 FAIL=0 SKIP=113`；WB 有镜像后要求 `FAIL=0`，SKIP 仅允许既有构建机合理跳过项，需在回执逐项说明）、`./scripts/ci-local.sh`、`./scripts/audit-extra-scope.sh`（需要 PATH 中有 `ant`、`dtc`、`aarch64-linux-gnu-gcc`/`qemu-aarch64` 或 `AARCH64_SYSROOT`，期望 FAIL=0）。
4. 安装树/镜像快速核对：
   - `/usr/lib/coreelec/legacy-addons-stale-cleanup` 与 `filteredmovies-stale-cleanup` 存在且可执行（0755）。
   - `/usr/share/kodi/addons/script.dune-control/addon.xml` 版本 `1.0.15`；`/usr/share/kodi/addons/skin.bluray/addon.xml` 版本 `2.0.0~rc167`。
   - `/usr/share/kodi/addons/` 下不应存在 `plugin.video.emby`、`plugin.video.emby.vfs`、`vfs.stream.fast`、`script.dune-settings`、`script.dune-features` 目录。
   - Kodi 构建树无 `.rej/.orig`；`kodi.bin` 不再包含 `CBlurayIsoCache::` / `enable Bluray ISO cache`，保留 `ISO direct stream mode without separate ISO cache`。

## 三、真机验收（beta82 累积）

| 项目 | 操作 | 通过标准 |
|---|---|---|
| 升级/旧插件清理 | 在装有旧 `plugin.video.emby`、`vfs.stream.fast`、旧 `script.dune-control`/`skin.bluray` 用户目录的设备上升级 beta82 后启动 | `/storage/.kodi/temp/legacy-addons-cleanup.log` 有 removed/skip/keep 记录；`addon_data` 配置仍在；`kodi.log` 无旧 addon 并存/多版本 `CAddonMgr::FindAddons` warning |
| 首次点击插件 | 清空 `bluray.routed.home` 或新刷机/恢复皮肤设置后，从主界面点击「插件管理」 | 首次直接进入插件界面，不再退回主页；为空时显示空态与返回按钮 |
| ISO/MKV 单层缓存 | 播放 4K ISO（39–91GB 样本）与 4K MKV，拖动，抓 `kodi.log` | 仅一路 FastVFS；日志有 `ISO direct stream mode without separate ISO cache` 与 `ISO direct-range mode active`；无 `CBlurayIsoCache` / 外层 `CFileCache` / `using double memory cache` |
| 播放稳定性复测 | 播放此前 `CAMLCodec::GetPicture decoder timeout` 样本 2–3 分钟，记录起播/卡顿/花屏/关机截图/DV 显示 | 无 decoder timeout/花屏；如仍复现附 `dmesg`、`kodi.log`、`kodi.old.log` 与操作时序 |
| R219 DTB 日志降噪 | 启动后抓 `dmesg` | 无 aucpu / CLKID_UART_B / wakeup_sample_rate / aml-audio-card,effect / io_hiu_base / amlvecm 旧噪声；播放/音频/HDMI 功能正常 |
| FilteredMovies | 打开筛选、字幕/音轨选择器、OSD 与播放速度列表 | 正常进入，无 T9，UI 与其他页面一致；旧版插件残留清理日志正常 |

## 四、WB 构建回执（2026-12-23 完成）

- 14 补丁零 fuzz 应用（含 103/104/dovi）：PASS，无 `.rej/.orig`；干净重编 Kodi（补丁 113 删除源文件与 CMake 条目）。
- `compile_check_all.sh` / `compile_check_dvl5.sh`：35/35 PASS、2/2 PASS。
- `ci-local.sh` / `lint.sh -v` / `verify-kdk --strict` / `audit-extra-scope.sh`：11/11 PASS FAIL=0 SKIP=0；FAIL=0 SKIP=0；errors=0 warnings=0；6/6 PASS FAIL=0 SKIP=0（修复 `audit_dtb()` 在 dtc 1.7.0 下的 `clock-names` 同引号 `\0` 与 `reg` `0x00` 正则边界，兼容 dtc 1.4.5/1.7.0）。
- `smoke-test-dune`：PASS=449 FAIL=0 SKIP=29（SKIP 29 为无真机/外部依赖的既有构建机合理跳过项；R222/R223/R224/R225 判据全部 `[PASS]`）。
- FastVFS harness（内置/独立）+ Emby mock 单测：内置 68/0、独立 42/0、Emby 单测 99/0，全 PASS。
- `filteredmovies-source` 校验：PASS（上游源码 tar 已缓存）。
- 镜像文件名 / SHA256 / `kodi.bin` SHA256：`Dune-HD-Pro-Vision-4K_1.0.1R1beta82.tar` `b8034d982583552a8fb0d2687d16ca1b77f5fa3b2cf0da2e5dd2f7ad473fef02`；`-Generic.img.gz` `c819c391fddd8fa7caa4d8fbdc26b414ff68a62da5c44fb6077c11e333437f08`；`kodi.bin` `22030fb174b210e3f0e9b58ec2079b82bf695e05d97388621bf165dca60bc73f`；`dtb.img` `a269f5ad57d5d381148b657a95b866f10f6ba39f46adf4db9239000468350553`。
- 真机验收结果与日志包：待真机执行；六项验收表见 `docs/fix/BETA82_六项真机验收表.md`（含前置条件、操作步骤、证据抓取命令、通过判据与实测记录栏），站点同步提供 `BETA82_六项真机验收表.md` 下载。完整构建回执见 `docs/fix/BETA82_WB_BUILD_RECEIPT.md`。

## 五、未在开发机闭环

- 2026-12-23 复核状态：WB 构建与静态门禁已回填 §四（`docs/fix/BETA82_WB_BUILD_RECEIPT.md`）；六项真机验收仍未执行，验收步骤见 `docs/fix/BETA82_六项真机验收表.md`。R226 对回执/验收表/源码的复核见 `docs/fix/R226_post_beta82_review.md`。
- 原始范围说明：完整交叉构建、`compile_check_*`、fastvfs-harness 运行、filteredmovies 源码包校验在开发机为 SKIP，已由 WB 构建机构建与运行；真机回归仍依赖真机执行，开发机不将 SKIP 计为 PASS。
- DuneRemote APK 按约定不在本仓库处理。
