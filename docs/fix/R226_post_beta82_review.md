# R226：beta82 WB 回执、验收表与修复源码复核

日期：2026-12-23
复核基线：`1b0f2e36fa`（WB：beta82 增量构建发布回执、六项真机验收表、`audit-extra-scope.sh` dtc 1.7 兼容）
目标版本：仍为 `1.0.1R1beta82`（本轮只改文档、门禁脚本与测试，不改固件运行时代码，不需要重编镜像）

## 一、复核结论

WB beta82 回执中的构建事实、安装树核对与产物 SHA256 自洽；自研旧插件清理脚本的运行逻辑未发现新缺陷。复核发现 3 处文档/门禁遗留问题并已修复，无新增固件运行时问题。

## 二、发现与修复

| 项 | 发现 | 修复 |
|---|---|---|
| README 状态过期 | 仍写「`1.0.1R1beta82` 待 WB 构建」「当前已发布镜像为 beta74」「最新构建事实见 BETA81 回执」，与 WB 已构建并更新站点、六项真机验收待执行的现状不符；文档导航未收录 beta82 回执、验收表与 R226。 | 更新当前版本、构建事实、基线计数与文档导航；明确区分「WB 构建/站点已就绪」与「六项真机验收待执行」。 |
| DTB 门禁缺少跨 dtc 版本回归 | WB 在构建机 dtc 1.7.0 下发现 R225 的 DTB 正则边界错误并已修复，但 R225 冒烟只检查脚本里存在 `re.search(pat, text)` 字符串，本机 dtc 1.4.5 无法复现 1.7.0 输出，后续仍可能回归。 | 将 R219 DTB 属性校验抽为 `scripts/check-r219-dtb.py`，集中维护 8 条语义正则；提供 `--selftest`，对 dtc 1.4.5 / 1.7.0 两套合成输出格式做正/负样本断言；`audit-extra-scope.sh` 改为调用该脚本；纳入 `lint-scope.txt`；`smoke-test-dune` 新增 R226 门禁直接运行自检并校验文档同步。 |
| 验收表自检路径不稳健 | 第 5 项证据命令只写 `sh /storage/dune-selftest.txt`，该路径是站点下载副本；beta82 镜像内置位置为 `/usr/lib/coreelec/dune-selftest.sh`，未下载副本的设备会报找不到文件。 | 验收表第 5 项改为内置路径，并注明站点下载副本的两个路径关系；站点侧的验收表副本需在下次发布同步时更新同一行。 |
| R225 交接单口径 | `docs/wb-followup-R225.md` §五仍写「6 项真机回归均依赖 WB/真机环境」，容易被误读为 WB 构建也未回填；实际 §四 已由 WB 回填完成。 | 在 §五补充 2026-12-23 状态说明：WB 构建已回填 §四，六项真机验收仍待执行。 |

## 三、复核通过项

- 回执与安装树：`legacy-addons-stale-cleanup` 5597B、`filteredmovies-stale-cleanup` 4984B 与仓库文件一致；`dune-control 1.0.15`、`skin.bluray 2.0.0~rc167`、`filteredmovies 1.6.7`、`dune-selftest v5.3` 与各版本单点一致。
- 旧插件清理逻辑：`legacy-addons-stale-cleanup` 对 5 个旧 addon ID 删除用户目录（符号链接跳过）、对 4 个仍预装 addon 仅在系统版 >= 用户版时删除旧副本、保留 `addon_data` 并清理旧包/备份残留；`filteredmovies-stale-cleanup` 仅删除低于系统预装版的副本与旧包缓存，符号链接与用户高版本保留。未发现误删路径或版本比较缺陷。
- DTB：本机 dtc 1.4.5 下 `audit-extra-scope.sh` 的 `dtb-consistency` PASS；新脚本 `--selftest` 覆盖 WB 构建机 dtc 1.7.0 的 `"clk_uart\0clk_gate"` 与 `<0x00 ...>` 输出格式，正/负样本均通过。
- 文档/脚本一致性：`docs/fix/BETA82_WB_BUILD_RECEIPT.md`、`docs/fix/BETA82_六项真机验收表.md`、`docs/wb-followup-R225.md` 与 WB 提交 `1b0f2e36fa` 一致；本轮仅追加 R226 复核结论与验收表路径说明，不改写 WB 历史事实。

## 四、本地复测结果

- `scripts/check-r219-dtb.py --selftest`：PASS（dtc 1.4.5 / 1.7.0）。
- `scripts/audit-extra-scope.sh`（完整环境）：FAIL=0 SKIP=1（`filteredmovies-source` 因本机无上游源码包跳过；`dtb-consistency` PASS）。
- `scripts/smoke-test-dune`：开发机 `PASS=332 FAIL=0 SKIP=113`（R226 门禁 1 条新增 PASS；SKIP 为无镜像构建产物时的镜像级判据）。
- `scripts/lint.sh -v`：FAIL=0 SKIP=0（含新增脚本的 Python 检查与 aarch64 ASan）。
- `scripts/verify-kdk --strict`：errors=0 warnings=0 PASS。
- `scripts/ci-local.sh`：FAIL=0 SKIP=5（SKIP 为开发机缺 libcurl>=7.83、Kodi 基线/构建树、Emby 源码，已由 WB 构建机真实跑通）。

## 五、未闭环项（仍待真机 / WB）

1. beta82 六项真机验收全部待执行：旧插件清理、首次点击插件、ISO/MKV 单层缓存、播放稳定性复测、R219 DTB 降噪、FilteredMovies；回传按 `docs/fix/BETA82_六项真机验收表.md`。
2. `CAMLCodec::GetPicture decoder timeout` 需 beta82 真机复测；如仍复现，附 `dmesg` / `kodi.log` / `kodi.old.log` 与操作时序转解码/显示链路定位。
3. 本地 USB / SMB ISO 在物理移除 `CBlurayIsoCache` 后走直读，需抽测可播性；卡顿时再单独评估仅用 Kodi 原生 `CFileCache`。
4. `android-super.py features` 首次导出约 1.2GB 多段 ext4 镜像、240s 上限的性能问题与 AC3 转码设置项根因仍待真机日志；本轮未改其运行逻辑。
5. DuneRemote APK 不在本仓库处理；站点验收表副本需同步本轮内置自检路径说明。