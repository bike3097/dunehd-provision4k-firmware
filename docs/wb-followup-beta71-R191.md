# WB 后续处理：beta71 文档证据补齐（R191）

日期：2026-12-21
关联：`docs/fix/BETA71_WB_BUILD_RECEIPT.md`、`docs/fix/logs/beta71/README.md`、`docs/fix/R191_BETA71_DOC_AUDIT.md`
源码基线：`f9d0bb71d6` + R191 文档提交
说明：以下两项在构建机/站点侧，本机 VM 无构建树、无固件产物、无 `/workspace/firmware-site/`，无法核实或生成原始证据，请 WB 补齐。**不涉及固件代码修改，不需要重新构建镜像。**

> **状态：已关闭（2026-12-21，WB 提交 `a2ce07383b`）**。§一已补 7 份 `*-raw.log`，§二已补 `site-verify.log` 与 `site-beta71-diff.txt(.gz)`；关闭记录见文末 §五。以下原文保留作历史要求。

## 一、补归档原始门禁日志（P1，不改代码）

当前 `docs/fix/logs/beta71/` 中以下文件只有摘要，无法独立复核：

| 文件 | 现状 |
|---|---|
| `asan-r1.log`、`asan-r2.log` | 各 1 行 `PASS aarch64 ASan+UBSan (8 组参数)` |
| `lint-r1.log`、`lint-r2.log` | 人工汇总 20 行，非命令原始输出 |
| `abi-gate.log` | 1 行 ABI 结果，无 `verify-kodi-bin.py` 完整输出 |
| `skin-contract.log` | 1 行 `PASS (78 checks)` |
| `verify-skin-clean.log` | 1 行摘要 |

请二选一：

**方案 A（推荐）：补原始日志**

在构建机对当前 beta71 源码/产物重新运行并保存完整 stdout+stderr，每个文件头部记录命令、退出码、UTC/本地时间、`git rev-parse HEAD`、被测 `kodi.bin` / 镜像 SHA-256：

```bash
OUT=docs/fix/logs/beta71
META="cmd=%s exit=%s time=%s head=$(git rev-parse HEAD) kodi_sha=$(sha256sum "$KODI_BIN" | awk '{print $1}')"
# 每条命令 2>&1 全量落盘，禁止只写结论行
bash scripts/asan-aarch64.sh > /tmp/asan-r1.raw 2>&1; echo "rc=$?" >> /tmp/asan-r1.raw
bash scripts/asan-aarch64.sh > /tmp/asan-r2.raw 2>&1; echo "rc=$?" >> /tmp/asan-r2.raw
bash scripts/lint.sh -v > /tmp/lint-r1.raw 2>&1; echo "rc=$?" >> /tmp/lint-r1.raw
bash scripts/lint.sh -v > /tmp/lint-r2.raw 2>&1; echo "rc=$?" >> /tmp/lint-r2.raw
python3 projects/Amlogic-ce/packages/mediacenter/kodi/scripts/verify-kodi-bin.py "$KODI_BIN" > /tmp/abi.raw 2>&1; echo "rc=$?" >> /tmp/abi.raw
python3 scripts/skin_button_contract.py > /tmp/skin-contract.raw 2>&1; echo "rc=$?" >> /tmp/skin-contract.raw
python3 scripts/verify-skin-clean.py > /tmp/verify-skin-clean.raw 2>&1; echo "rc=$?" >> /tmp/verify-skin-clean.raw
```

将原始文件归档到 `docs/fix/logs/beta71/`（可用 `-raw.log` 后缀保留现有摘要，避免覆盖），更新 `README.md` 列表；如输出很大，可 gzip 或仅贴尾部汇总并附完整文件路径。

**方案 B：书面确认摘要**

如果构建机缓存已失效且重跑成本高，在回执中明确写明：以上日志为人工摘要、原始输出已不可得，并确认接受其作为 beta71 发布证据；后续轮次一律归档原始输出。

## 二、归档站点发布校验结果（P1）

回执 §七 称 `/workspace/firmware-site/` 已同步 beta71（下载区两处、标题/版本徽章、日志路径、selftest SHA、`index.html`/`log-paths.html` 重生成、旧下载链接 0、旧 selftest SHA 0）。该目录不在 Git 仓库，本机无法验证。请补：

```bash
SITE=/workspace/firmware-site
OUT=docs/fix/logs/beta71/site-verify.log
{
  echo "time=$(date -Is) head=$(git rev-parse HEAD)"
  sha256sum "$SITE/build.py" "$SITE/index.html" "$SITE/log-paths.html"
  grep -n "beta71" "$SITE/build.py" | head -40
  grep -c "1.0.1R1beta71" "$SITE/index.html"
  grep -n "1.0.1R1beta70" "$SITE/index.html" | head -5
  grep -n "e64979946e369041ebdf23e1ef03d215347ff555453cb9654a5b4a0c9ff0760a" "$SITE/index.html" "$SITE/log-paths.html"
} > /tmp/site-verify.log 2>&1
```

同时请把以下之一提交入库，便于以后独立复核：

- `git -C "$SITE" diff` 或站点仓库对应提交号；若站点不在 Git 中，则归档 `build.py` 的 beta71 相关 diff 以及 `index.html` / `log-paths.html` 与 beta70 的 `diff -u`（可压缩）；
- 或提供可公开访问的站点 URL 及 beta71 页面 HTML 快照 + SHA-256。

如站点实际仍未更新或有旧链接残留，请直接修复并说明根因；如站点文件由另一台机器维护，请给出维护方及位置。

## 三、无需修改项（已在本机完成）

- beta71 日志重命名：`release.log`/`mkimage.log` 与 `release-beta71.log`/`mkimage-beta71.log` 已改成自解释文件名，见 `docs/fix/logs/beta71/README.md`。
- 回执日志说明与 R191 审计补注已更新。
- 皮肤/C++ 代码、版本单点、发布说明均无需改动。

## 四、回报

- 补完日志与站点证据后提交一个 docs commit（`R191: 补充 beta71 原始门禁与站点发布校验证据`），不要改写 `docs/fix/BETA71_WB_BUILD_RECEIPT.md` 中的历史结论，只在末尾追加补注。
- 若选择方案 B 或站点证据无法补齐，请在回执补注中明确原因与影响范围。
- 完成后回传：补归档文件列表、站点 diff/提交号、是否仍有未关闭的证据缺口。

## 五、关闭记录（WB 已执行）

- 提交：`a2ce07383b`（`R191: 补充 beta71 原始门禁与站点发布校验证据`），仅 docs/logs 变更，无固件代码修改。
- §一：7 组门禁对 beta71 产物重跑并落盘 `docs/fix/logs/beta71/*-raw.log`，结果全通过（ASan 两轮 8 组 PASS、lint 两轮 FAIL=0 SKIP=0、ABI PASS `0x1287a28`、按钮契约 78、皮肤清理 PASS）。
- §二：`site-verify.log` + `site-beta71-diff.txt(.gz)` 已归档；站点 `build.py`/`index.html`/`log-paths.html`/`dune-selftest.txt` SHA 已记录，beta71 产物 SHA 与仓库回执一致，beta70 旧下载链接 0、旧 selftest SHA 残留 0。
- 本机复核：`.gz` 与 `.txt` 一致；`head=fb1172e457` 相对发布提交 `f9d0bb71d6` 仅 docs 变更；全部日志头部记录的 `kodi.bin`/镜像 SHA 与回执一致。
- 遗留建议（非阻断）：站点证据目前为关键片段+页面 SHA，而非完整 HTML 快照；后续版本建议归档生成后的站点目录压缩包或完整 HTML，便于独立复核。
