# 1.0.1R1 稳定版检查与推送记录

- 日期：2027-01-02
- 基线：`007c034a62`（R295 修复/检查日志已推送；`1.0.1R1beta127` 线）
- 分支：`coreelec-21-cpm`
- 版本切换：`DUNE_RELEASE_TAG="1.0.1R1"`（稳定版），新增 `release-notes-1.0.1R1`，同步 README 与 smoke 门禁，新增 WB 稳定版回执 `docs/fix/STABLE_1.0.1R1_WB_BUILD_RECEIPT.md`。

## 检查结果（最终复测）

- `bash scripts/smoke-test-dune`：**PASS=397 FAIL=0 SKIP=113**（SKIP 为无镜像构建产物时的镜像级判据）；R295 门禁与 `1.0.1R1 stable release assertions OK` 均通过。
- `bash scripts/lint.sh -v`：**FAIL=0 SKIP=1**（唯一 SKIP 为本机未安装 `aarch64-linux-gnu-gcc/qemu-aarch64`）；Python / Shell / C cppcheck/clang-tidy/ASan+UBSan / vsurround / kdk 3.4.0（errors=0 warnings=0 muted=0）全部通过。
- `bash scripts/verify-kdk --strict`：PASS，`errors=0 warnings=0 muted=0`。
- `bash scripts/audit-extra-scope.sh`：**FAIL=0 SKIP=3**（filteredmovies-source、python-ruff-FE9、xml-scope 通过；ant-full、dtb-consistency、aarch64-asan 因本机依赖缺失 SKIP）。
- `git diff --check`：通过。
- 版本切换兼容性：smoke 中稳定版 `1.0.1R1` 无 beta 号时视同满足 R50/R52 beta10+/11+ 下限；历史 beta127 发布说明文件保留，`release-notes-1.0.1R1` 包含 beta127 完整历史与稳定版 R295 说明。
- 未运行完整 Kodi 交叉编译（本 VM 无权威 Kodi 基线 tar/构建目录）；`kodi.bin` 重编、39 补丁零 fuzz/交叉编译、镜像必检与真机稳定版验收由 WB 按 `docs/fix/STABLE_1.0.1R1_WB_BUILD_RECEIPT.md` 执行并回填。

## 推送记录

- 主提交：`2c145ea894`（稳定版版本切换、`release-notes-1.0.1R1`、README、smoke 门禁、WB 构建回执模板与检查日志，6 文件）。
- 已推送 `origin/coreelec-21-cpm`：`007c034a62..2c145ea894`；`git ls-remote --heads origin coreelec-21-cpm` 返回 `2c145ea894a388eaf6bb3c9cc66a3ac495e8df45 refs/heads/coreelec-21-cpm`。
- 本检查日志回填提交后再次推送；远端最终 HEAD 与远端树中的 `release-notes-1.0.1R1`、`STABLE_1.0.1R1_WB_BUILD_RECEIPT.md` 以最终核验为准。
