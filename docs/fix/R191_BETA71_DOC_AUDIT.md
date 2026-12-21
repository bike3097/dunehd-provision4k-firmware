# R191：beta71 拉取后源码与文档复核

日期：2026-12-21
拉取提交：`f9d0bb71d6`（WB beta71 发布）
分支：`coreelec-21-cpm`

## 复核结论

源码侧未发现阻断问题：版本单点 `1.0.1R1beta71`、发布说明、皮肤 `2.0.0~rc153`、dune-control `1.0.10`、dune-selftest `5.1`（SHA `e6497994...`）均与回执一致。WB 提交只改版本、说明、回执与日志，未引入皮肤/C++ 功能代码变更。

构建证据核对：`kodi-102-native-emby.patch` 与 `kodi-105-video-nav-info-click.patch` 在 release 日志中均实际应用；Kodi 全量重编（1687 目标）；ABI 地址由 beta70 的 `0x1286c28` 变为 `0x1287a28`；`compile_check_all` 23/23（含 `GUIBaseContainer.cpp`）；smoke 414/0/29；run_tests 78/0；FastVFS 36/0；DV L5 2/2；kdk 0/0/0。

## 发现并已在本机修复的文档问题

1. **日志命名歧义**：`release.log`、`mkimage.log` 实为升级 beta71 版本号前的中间日志（镜像/包名仍显示 beta70）；已重命名：
   - `release.log` → `release-cleanbuild-before-beta71-tag.log`
   - `release-beta71.log` → `release-incremental-beta71.log`
   - `mkimage.log` → `mkimage-before-beta71-tag.log`
   - `mkimage-beta71.log` → `mkimage-final-beta71.log`
   并新增 `docs/fix/logs/beta71/README.md` 说明每个日志角色及 final 产物链路。
2. **回执日志归档说明补充**：`BETA71_WB_BUILD_RECEIPT.md` §九改为指向新 README 并说明区分升级前后日志；文末增加 R191 审计补注，指向待 WB 补齐项文档。

## 本机无法修复、已写入 WB 后续文档

见 `docs/wb-followup-beta71-R191.md`：

- 7 组 summary-only 日志（5 类：ASan 两轮、lint 两轮、ABI、skin contract、verify-skin-clean）需补原始 stdout/exit code/时间戳/提交号/产物 SHA，或由 WB 书面确认接受摘要。
- 站点 `/workspace/firmware-site/` 的 beta71 发布结果不在 Git 仓库，需归档站点 diff/校验清单与下载链接核对结果。
- 真机 19 条验收仍由用户侧执行（不属 WB 仓库修改项，继续跟踪）。

## 后续闭环（`a2ce07383b`）

- WB 已补齐 7 组原始 stdout 日志（`*-raw.log`，均带命令/退出码/时间/`head=fb1172e457`/`kodi.bin` 与镜像 SHA），并归档 `site-verify.log`、`site-beta71-diff.txt(.gz)`。
- 本机复核：`kodi.bin` 与镜像 SHA 与回执一致；7 组日志退出码 0；`.gz` 与 `.txt` 字节一致；`f9d0bb71d6..fb1172e457` 仅 docs 变更、`fb1172e457..a2ce07383b` 仅 docs/logs 变更，均无固件源码差异；站点证据中旧下载链接与旧 selftest SHA 均为 0。
- 结论：R191 提出的两项文档证据缺口已关闭；真机 19 条验收仍由用户侧执行。遗留建议（非阻断）：站点归档当前为关键片段 + SHA-256，不是完整 HTML 快照；后续版本可将生成后的站点目录整体打包归档，便于独立复跑校验。
