# R247 复测与推送记录

- 日期：2026-12-25
- 版本：`1.0.1R1beta95`
- 补丁：`kodi-125-r247-fastvfs-iso-parallel-prefetch.patch`

## 1. FastVFS harness（静态/动态）

| 轮次 | 构建方式 | 结果 |
| --- | --- | --- |
| 开发树普通版 | 101.50+109+113+121+122 + 补丁 125，g++ C++17，libcurl 8.6.0 静态库 | `RESULT PASS=79 FAIL=0`（服务器观测 `max_active=9`） |
| 开发树 ASan+UBSan | 同上源码，`-fsanitize=address,undefined -fno-omit-frame-pointer`，`detect_leaks=0` | `RESULT PASS=79 FAIL=0`，0 条 ASan/UBSan 报错 |
| 仓库补丁链普通版 | `bash tools/fastvfs-harness/build_and_run_builtin.sh`（101.50+109+122+125），端口 18937 | `RESULT PASS=79 FAIL=0` |
| 仓库补丁链 ASan+UBSan | 独立构建 `/tmp/r247-asan-src`，同 4 个补丁，`-O1 -g -fsanitize=address,undefined`，端口 18938 | `RESULT PASS=79 FAIL=0`，ASAN_RC=0，0 条 ASan/UBSan 报错 |

新增断言覆盖：80MB `/large.iso` 打开长度、顺序读 24MB 内容校验、`Seek(64MB)` 触发 `RelocatePrefetch` 并校验、回退 `Seek(8MB)` 校验、并发峰值 `max_active>=2`（实测 9）、INFO 启用日志、summary `prefetch_ok>0/prefetch_fail=0`、`reseek>0`。

## 2. 补丁一致性

- 在 `101.50+109+113+121+122` 产物上执行 `patch -p1 --fuzz=0 --batch < kodi-125-r247-fastvfs-iso-parallel-prefetch.patch`：成功，0 `.orig/.rej`；
- `cmp` 对比 `.cpp/.h` 与应用后产物逐字节一致。

## 3. 静态检查

- `cppcheck 2.13.0 --enable=warning --inconclusive --std=c++17 --suppress=missingIncludeSystem`：`CurlBuffer.cpp` 0 条告警；仅上游 `tinyxml2.h:206 uninitMemberVar` 既有 3 条；
- `clang-tidy 14`：默认 check 0 条用户代码告警；扩展 `clang-analyzer-*,bugprone-*,cert-*,performance-*,concurrency-*` 共 36 条，其中新增代码仅 `RangeProgressCallback`/`WaitForPrefetchedBlock` 参数形状提示及日志 MB 换算的隐式整型提升提示，无内存错误、空指针、数据竞争或未初始化告警；其余为文件既有的 size_t→int64_t 收窄提示与头文件 padding 提示。

## 4. 全仓门禁两轮复测

最终代码/文档冻结后连续两轮执行（2026-12-25）：

| 门禁 | 第 1 轮 | 第 2 轮 |
| --- | --- | --- |
| `bash scripts/smoke-test-dune` | `PASS=356 FAIL=0 SKIP=113`，RC=0 | `PASS=356 FAIL=0 SKIP=113`，RC=0 |
| `bash scripts/lint.sh -v` | `FAIL=0 SKIP=1`，RC=0 | `FAIL=0 SKIP=1`，RC=0 |
| `bash tools/fastvfs-harness/build_and_run_builtin.sh`（静态 libcurl 8.6.0，端口 18941/18942） | `RESULT PASS=79 FAIL=0`，RC=0 | `RESULT PASS=79 FAIL=0`，RC=0 |
| ASan+UBSan 内置 harness（最终 `test_server.py`，端口 18943） | `RESULT PASS=79 FAIL=0`，ASan/UBSan 报错 0 条，RC=0 | 同左（同一最终源码与服务器） |

门禁范围说明：

- `smoke-test-dune` 覆盖 R1–R247 的补丁序列、皮肤 rc171、脚本、文档、自检、Python/Shell/XML/C 回归共 356 项，0 FAIL；SKIP=113 全部是缺少 WB 构建产物（`build.DuneHD-Amlogic-ng.arm-21/image` 与 `target/*.tar`）的镜像级判据。
- `lint.sh -v` 覆盖 Python 51 个文件（py_compile/pyflakes/flake8/pylint/black/mypy）、Shell（bash -n/dash -n/shellcheck）、C（cppcheck、clang-tidy、宿主 ASan+UBSan 8 组参数）、kdk 3.4.0（errors=0 warnings=0 muted=0）；SKIP=1 为本机未安装 `aarch64-linux-gnu-gcc/qemu-aarch64`，交叉 ASan 需 WB 机器。
- 本轮触发的门禁兼容修正：`tools/kodi-r243/test_volume_curve.py` 更新为 26 补丁/beta95 口径（含 `"$P_R247"` 与 README `→ 124 → 125 → dovi`/`共 26 个`）；`tools/dune-r244/test_audit_today.py` 因调用前者随之恢复通过；`test_server.py` 并发计数改为 `_LARGE_STATE` 字典消除 pylint `global-statement`；`release-notes-1.0.1R1beta95` 首行版本头置于最前。
- `bash tools/emby-r146/compile_check_all.sh`：`SKIP: 缺少权威 Kodi 基线 tar 或含 compile_commands.json 的构建目录`（退出码 3）。本机无 `sources/kodi/kodi-*.tar.gz`、无 `build.*`、无 aarch64 交叉工具链，真实全量交叉编译须由 WB 在 beta95 构建机完成，不能以本次 SKIP 视为通过。

## 5. 提交与推送

- 首轮修复提交：`559cbbd550` `R247: 修复蓝光原盘卡顿（补丁125 FastVFS ISO 多连接并行预取），升至 beta95`（父提交 `9dba14f0e6` beta94）。提交内容：补丁 125、`CurlBuffer` 源码改动、harness 服务端/内置用例/构建脚本、`compile_check_all.sh`（26 补丁）、`options`/beta95 发布说明、README、`smoke-test-dune` R247 门禁、R243/R244 测试计数兼容与三份文档。
- 推送：`git push origin coreelec-21-cpm` 成功，远端 `github-dune:bike3097/dunehd-provision4k-firmware.git` 分支 `coreelec-21-cpm` 更新 `9dba14f0e6..559cbbd550`，`PUSH_RC=0`。
- 本记录第 5 节由紧随其后的 docs 提交回填并推送同一分支，不改动任何代码与门禁文件；后续 beta95 的 WB 构建回执与真机日志待补。