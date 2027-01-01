# R293 检查与推送记录

- 日期：2027-01-01
- 基线：`7a5b7bef82`（beta126）
- 分支：`coreelec-21-cpm`

## 审计前发现（工具原始告警）

- `cppcheck --enable=all --inconclusive` 对 vsurround C：`constVariablePointer`、测试 `invalidPointerCast`、`unusedFunction`（`vsurround_reset`）。
- `clang-tidy` 对 vsurround C：`MallocSizeof`、`unused.Malloc`（失败路径）、`security.insecureAPI.DeprecatedOrUnsafeBufferHandling`（`memset`/`memcpy`/`snprintf`）。
- `vulture --min-confidence 100`：filteredmovies 两个测试文件共 4 个未使用变量。
- `compile_check_all.sh`：R291 两补丁未传入 `compile_check.py --patch`，文案仍为三十五补丁。

## 修复后结果（最终复测）

- `bash scripts/lint.sh -v`：**FAIL=0 SKIP=0**；含 Python py_compile/pyflakes/flake8/pylint/black/mypy、Shell bash/dash/shellcheck、C cppcheck/clang-tidy、vsurround cppcheck/clang-tidy、host ASan+UBSan、kdk 3.4.0（errors=0 warnings=0 muted=0）。
- `bash scripts/smoke-test-dune`：**PASS=395 FAIL=0 SKIP=112**（SKIP 为无镜像构建产物的镜像级判据）；R293 门禁通过。
- `bash scripts/audit-extra-scope.sh`：**FAIL=0 SKIP=0**，6 项全过（filteredmovies-source、python-ruff-FE9、xml-scope、ant-full、dtb-consistency、aarch64-asan）。
- `python3 -m vulture --min-confidence 100`：**0 告警**。
- `sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh`：全 PASS（core/plugin/load/effect/control，插件与效果测试均在 ASan+UBSan 下）。
- `bash scripts/verify-kdk --strict`：PASS，**errors=0 warnings=0 muted=0**；`skin_audit.py` 全部通过；`verify-skin-clean.py` 通过；`skin_button_contract.py` **PASS（78 checks）**。
- `bash scripts/ci-local.sh`（本机补静态 libcurl 8.11.1、从 `kodi-102` 提取 Emby 源码与 rapidjson 头文件供宿主测试）：**PASS=9 FAIL=0 SKIP=2**。通过项：lint、aipq-bench、skin-audit、asan-aarch64、fastvfs-harness（PASS=42 FAIL=0）、fastvfs-builtin（PASS=68 FAIL=0）、emby-r146-tests（PASS=99 FAIL=0）、smoke、ant。SKIP：`compile-check-all`、`compile-check-dvl5`（本 VM 缺权威 Kodi 基线 tar 与含 `compile_commands.json` 的构建目录；脚本已修好补丁参数，需 WB 构建机实跑）。

## 推送记录

- 主提交：`ece08b747e`（R293 代码/门禁/文档，16 文件）。
- 本文档回填提交 hash 的后续文档提交与主提交一并推送 `origin/coreelec-21-cpm`；远端核验以 `git ls-remote --heads origin coreelec-21-cpm` 与 `git fetch origin` 后的远端树包含 `docs/fix/R293_code_audit.md`、`ece08b747e` 为准（见最终回执）。
