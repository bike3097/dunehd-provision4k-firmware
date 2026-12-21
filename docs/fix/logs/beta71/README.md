# beta71 构建日志说明（R191 整理）

本目录共 18 个日志，来自 `docs/fix/BETA71_WB_BUILD_RECEIPT.md` 所述 beta71 构建流程。
R191 审计发现原文件名 `release.log` / `mkimage.log` 实际是**升级 beta71 版本号之前的中间构建**，镜像名仍为 `1.0.1R1beta70`，容易误判，已重命名并在此说明。

## 最终 beta71 产物链路

| 文件 | 说明 |
|---|---|
| `release-cleanbuild-before-beta71-tag.log` | 强制 clean build Kodi 的完整 release 日志（R190 源码、`DUNE_RELEASE_TAG` 仍为 beta70，故目标名显示 beta70）；确认 kodi-102 / kodi-105 补丁应用、Kodi 全量重编、ABI 门禁通过。 |
| `release-incremental-beta71.log` | 版本单点升 beta71 后的增量 release 日志（约 40 秒），复用刚编好的 kodi.bin。 |
| `mkimage-before-beta71-tag.log` | 升版本号前的 mkimage 日志，产物名 `...1.0.1R1beta71` 之前为 `...beta70`，非最终产物。 |
| `mkimage-final-beta71.log` | 最终 beta71 镜像打包日志，镜像名 `Dune-HD-Pro-Vision-4K_1.0.1R1beta71`。 |
| `abi-gate.log` | ABI 门禁摘要，1 行（summary-only）。 |
| `compile_check_all.log` | 三补丁零 fuzz 应用 + 23/23 编译检查完整输出。 |
| `compile_check_dvl5.log` | DV L5 编译检查输出（2/2）。 |
| `fastvfs.log` | FastVFS 夹具输出（PASS=36 FAIL=0）。 |
| `lint-r1.log` / `lint-r2.log` | 两轮 lint 汇总（FAIL=0 SKIP=0，summary-only）。 |
| `asan-r1.log` / `asan-r2.log` | 两轮 aarch64 ASan+UBSan 结果摘要，各 1 行（summary-only）。 |
| `run_tests.log` | dune-control / Emby 宿主单测输出（PASS=78 FAIL=0）。 |
| `skin-ant.log` | 皮肤 ant validate/audit/kdk 输出（BUILD SUCCESSFUL，focus 201 项失败 0）。 |
| `skin-contract.log` | 按钮契约摘要，1 行（summary-only）。 |
| `smoke.log` | 镜像级 smoke 输出（PASS=414 FAIL=0 SKIP=29）。 |
| `verify-kdk.log` | 独立 kdk 校验输出（kdk 3.4.0 errors=0 warnings=0 muted=0）。 |
| `verify-skin-clean.log` | 皮肤清理门禁摘要，1 行（summary-only）。 |

## 待 WB 补充

标注 **summary-only** 的日志缺少完整命令输出；站点发布结果不在仓库内。补归档要求见 `docs/wb-followup-beta71-R191.md`。
