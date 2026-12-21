# beta71 构建日志说明（R191 整理）

本目录含初始归档 18 个日志 + WB 于 R191 补齐的 7 个 `*-raw.log`（共 25 个门禁日志），以及 `site-verify.log`、`site-beta71-diff.txt`/`.gz` 和本说明，来自 `docs/fix/BETA71_WB_BUILD_RECEIPT.md` 所述 beta71 构建流程。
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

## R191 补齐的原始日志（WB 已补，2026-12-21）

远端 `docs/wb-followup-beta71-R191.md` 指出上表 7 组日志为摘要/人工汇总，无法独立复核。WB 已在构建机按方案 A 对当前 beta71 源码与产物重跑，完整 stdout+stderr 落盘为下列 `*-raw.log`，每份头部含 `cmd / exit / time(本地+UTC) / head / kodi.bin SHA / 镜像 tar+img.gz SHA`，原有摘要文件保留不覆盖：

| 原始日志 | 对应摘要 | 命令 | 退出码/结果 |
|---|---|---|---|
| `asan-r1-raw.log` | `asan-r1.log` | `bash scripts/asan-aarch64.sh` | 0 / PASS 8 组参数 |
| `asan-r2-raw.log` | `asan-r2.log` | `bash scripts/asan-aarch64.sh` | 0 / PASS 8 组参数 |
| `lint-r1-raw.log` | `lint-r1.log` | `bash scripts/lint.sh -v` | 0 / FAIL=0 SKIP=0 |
| `lint-r2-raw.log` | `lint-r2.log` | `bash scripts/lint.sh -v` | 0 / FAIL=0 SKIP=0 |
| `abi-gate-raw.log` | `abi-gate.log` | `verify-kodi-bin.py kodi.bin` | 0 / ABI PASS（PersistSettings=0x1287a28） |
| `skin-contract-raw.log` | `skin-contract.log` | `skin_button_contract.py` | 0 / PASS 78 checks |
| `verify-skin-clean-raw.log` | `verify-skin-clean.log` | `verify-skin-clean.py` | 0 / PASS（include 55 / media 110） |

被测基线：`head=fb1172e457`（R191 文档提交；与 beta71 发布提交 `f9d0bb71d6` 之间仅改动 docs 日志/文档，无固件代码差异）、`kodi.bin SHA=076ecb3323762a252c9627ae08eb9e3eed9bcf05ab60657ea2305c9cfb569af3`、镜像 tar `29961637...e479e` / img.gz `8682182e...db90`。

## 站点发布校验证据（WB 已补，2026-12-21）

- `site-verify.log`：站点关键文件 SHA-256、build.py beta71 引用行、index.html beta71 计数 9 / beta70 旧下载链接 0、新 selftest SHA 位置、旧 SHA 残留 0、版本徽章/日志段。
- `site-beta71-diff.txt` 及 `.gz`：build.py beta71 相关行、index.html/log-paths.html beta71 片段、页面 HTML 快照 SHA-256。站点目录位于 `/workspace` 仓库（0 提交、无独立提交号），按 `wb-followup-beta71-R191.md` §二 第二项以快照+SHA 归档。

站点实测：`build.py` SHA `61c5c3b5...23fb7`、`index.html` SHA `86996db8...9863f`、`log-paths.html` SHA `58e15d56...5032a`、`dune-selftest.txt` SHA `e6497994...0760a`；beta71 产物 tar `29961637...e479e` / img.gz `8682182e...db90`，与固件仓库一致。

至此 `docs/wb-followup-beta71-R191.md` §一、§二 的 WB 补齐项均已关闭；§三无需修改项已由远端完成。真机 19 条验收仍由用户侧执行。
