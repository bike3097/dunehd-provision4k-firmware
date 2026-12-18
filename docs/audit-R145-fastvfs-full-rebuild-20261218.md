# R145 内置 FastVFS 2.2.0：源码审计修复与全量编译验证记录（2026-12-18）

> 本轮范围：拉取最新源码 → 按 `docs/wb-full-sweep-handoff.md` / `docs/wb-test-fix-R145-fastvfs.md` 构建机验收 → clean 全量重编同步产物。
> 结论先行：**未发现需代码修复的新问题**；新提交均为静态清理，已用真实交叉编译参数复验并通过 clean 全量重编，使 beta62 产物与最新源码一致。beta62 尚未发布。

## 1. 背景与源码同步

- 起始 HEAD `8c7d3a849d`（R145 2.2.0 三处交叉编译修复），构建机拉取后快进合并 GitHub 新增 3 提交，HEAD → `21f2dbd21a`：
  - `640eb40f87` style(fastvfs)：black 格式化生成器，修复 lint FAIL；
  - `e6c81e9096` chore(fastvfs)：清理硬编码绝对路径与重复端点，改用相对/环境配置；
  - `21f2dbd21a` fix：全量排查清理自研与第三方源码并补充 WB 交接。
- 这 3 提交均为纯逻辑等价的清理（black 格式化、去硬编码路径、第三方 addon Python2 残留修复、FastVFS C++ 的 explicit 构造 / replace 脱敏 / 去重条件 / const 指针），无功能变更。
- 交接文档明确要求：本轮只处理 R145 FastVFS 与 buffermode 相关问题，"不扩大范围"。

## 2. 审计要点与处理

| 检查维度 | 结论 |
|---|---|
| 变更是否引入功能回归 | 无。3 提交为静态清理，逐处核对逻辑等价 |
| 是否触碰设计红线 | 无。未改 dovi blob / dtb；8080 口径本轮未动（下一轮单独变更）；版本口径仍 beta62 |
| 是否扩大范围 | 否。aipq 既有偏差未修（见 §6） |
| 自研脚本可移植性 | 已改善。`compile_check.py` 去绝对路径，支持 `--build-dir/--kodi-src/--source-dir` 与环境变量 |

## 3. 基线门禁

| 检查项 | 结果 |
|---|---|
| `scripts/lint.sh -v` | PASS，FAIL=0，SKIP=2（black 未安装、交叉 ASan 工具链缺失） |
| `scripts/smoke-test-dune`（重编前） | PASS=351 / FAIL=0 / SKIP=30 |
| `scripts/smoke-test-dune`（重编后） | PASS=351 / FAIL=0 / SKIP=30 |
| `scripts/ci-local.sh` | FAIL=1 — `aipq diag_only_apply_high` 8/9 fixture 偏差（既有，3 提交未碰 aipq） |

SKIP=30 均为合理设计项（bluray 自带角标、ant 未装、未提供源码包归档），target 已有 beta61 镜像产物，镜像级检查实跑，非产物缺失。

## 4. 补丁与编译验证（P0-1）

审计与编译复验链路：

1. **补丁干净应用**：干净 Kodi 源码 `e0614d7a` 上 `git apply --check -p1` exit=0；`patch -p1 --dry-run --fuzz=0` 10 文件全部 `checking file`，零 fuzz / 零 FAIL / 零 malformed。
2. **compile_check**：
   - build 树旧源码：4/4 通过；
   - 新 patch 应用的临时源码：4/4 通过 → 证明新 C++ 清理改动可用真实 armv8a 交叉编译参数编译。
3. **clean 全量重编**：`scripts/clean kodi` → `scripts/image release` exit=0，327/327，无 Parallel build failure，无真实编译错误（日志中 "error" 命中均为 `libgpg-error` 包名假阳性）。
4. **产物核对**：
   - kodi.bin 12:53:59 重新生成，含 `CFastCurlFile::IsEligible`/`IsEligible`×1、`FastVFS:`×99、`curl_easy_header` 动态符号×1；新旧二进制不同 → 新改动确已编入。
   - `scripts/image mkimage` exit=0，img.gz 12:56:34 重生成。
   - `scripts/build-dune-dual --verify`：升级包 tar / 固件包 img.gz 均 PASS，sha256 OK，MBR=55aa，DTB 与源一致。
5. **缓存策略落点（P0-5 代码层）**：镜像 `image/system/usr/share/kodi/config/guisettings.xml` 含 `<setting id="filecache.buffermode" value="3"/>`。

## 5. FastVFS harness（P0-2）

- `tools/fastvfs-harness/build_and_run.sh`（系统 libcurl 8.5.0，满足 >=7.83）：PASS=14 FAIL=0。
- 覆盖：206 Range+Seek 数据校验、302 跟随、无 Range 降级、慢速响应。

## 6. 既有偏差与真机待验（未扩大范围）

- **aipq `diag_only_apply_high` 8/9 fixture 偏差**：本次 3 提交未改 aipq 相关文件，此前 beta62 证据已记录为既有偏差；按交接文档"不扩大范围"契约未修。
- 真机项（构建机无法完成，待刷机验证）：P0-3 内置接管、P0-4 STRM/302/ISO 播放 Seek、P0-5 双路径 buffermode，以及 P1 系列，见 `docs/wb-test-fix-R145-fastvfs.md` 第二、三节。

## 7. 产物与状态

- 本轮未产生源码改动（合并的 3 提交为上游拉取），工作树干净，HEAD 保持 `21f2dbd21a`（本轮结束时）。
- 旧产物已备份至 `cache/wb-sweep-20261218/old-beta62-artifacts/`。
- 全量重编后的 beta62 双包已重新生成并通过校验，**beta62 未发布**，发布/推送需另行授权。

## 关键证据文件（均在 `cache/wb-sweep-20261218/`，gitignore 不入库）

- `image-release.log` / `image-release.exit`（全量编译 327/327，exit=0）
- `mkimage.log` / `dual-verify.log`（双包 PASS）
- `compile_check_buildtree.log` / `compile_check_newpatch.log`（均 4/4）
- `harness.log`（PASS=14）
- `smoke.log` / `smoke-after.log`（均 PASS=351）
- `ci-local.log`（aipq 既有偏差）
