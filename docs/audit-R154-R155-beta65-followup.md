# R154 / beta65 源码与文档审计（R155 门禁补强）

日期：2026-12-19
审计对象：`coreelec-21-cpm` 上 WB 新增提交
- `8bd0cd2b75` `fix(ci): R154 构建后门禁纳入双补丁 fresh 源码编译检查(compile_check_all)`
- `dfd9fccba4` `release: beta65 升级版本标签并更新发布说明(R149-R154 首次入产物)`
基线：审计开始时 HEAD `49aa7e6cd8`，`git pull --ff-only` 后 `dfd9fccba4`。
技能：`dev-expert`（编程专家 2.1.0，六步闭环）＋ `dev-god`（编程大神 1.2.4，代码审查/实现核对）。本轮按用户“检查提交的源码和文档，完成相关内容”要求，对可独立验证部分直接修复并复测；构建机/真机无法在本机复现的部分保持未验证披露。

## 1. 审计范围与结论

| 检查对象 | 结论 |
|---|---|
| `tools/emby-r146/compile_check_all.sh`（R154 新增） | 逻辑与用法基本正确：权威 tar 定位 `sources/kodi/kodi-e0614*.tar.gz`、解包 `xbmc-*`、顺序 `patch -p1 --fuzz=0 --batch` 应用 FastVFS/Emby 两补丁、检查 `.rej/.orig`、传绝对 build dir 给 `compile_check.py`。发现两处可加固：依赖的 `compile_check.py` 会在 0/0 或跳过受检 C/C++ 时返回 0；产物默认写入仓库 `build/emby_r146_obj`。R155 已修。 |
| `tools/emby-r146/compile_check.py` | **真实门禁缺陷（已修）**：旧代码 `return 1 if failed else 0`，当补丁路径在受检树缺失、模板匹配失败或全部跳过时 `compiled+failed=0` 仍 exit 0（0/0 假通过），与 R154 注释声称“杜绝 0/0 假通过”不一致；`skipped` 中也未区分非 C/C++ 文件与受检 C/C++ 文件。R155 改为受检 C/C++ 被跳过或 `compiled==0` 均返回 1；仅 `.h/.xml/.po/.txt/CMakeLists` 允许跳过。已补 smoke 34b 回归（缺失源码拒绝 + 正常 1/1）。 |
| `tools/emby-r146/compile_check_all.sh` 产物卫生 | **已修**：增加 `--outdir "$TMP/obj"`，编译检查产物随 `$TMP` 清理，不再在仓库根创建 `build/emby_r146_obj`。 |
| `scripts/ci-local.sh` / `scripts/lint-scope.txt` / `scripts/smoke-test-dune` | 接入顺序、`exit 3` 记 SKIP、`shellcheck` 纳入正确；补充 smoke 33 断言（`compile_check_all.sh` 在 lint-scope、强制零 fuzz、校验 `.rej/.orig`、双补丁传参、临时 outdir），防止后续回退。 |
| `projects/Amlogic-ce/devices/Amlogic-ng/options` 与 `release-notes-1.0.1R1beta65` | 版本标签 `1.0.1R1beta65` 与 release-notes 文件名匹配；两补丁共 16 个唯一 cpp/c 文件，与发布说明 `16/16` 口径一致；beta65 说明的“R149–R154 首次入产物”与 git 历史顺序一致（beta64 只到 R148，R149–R152 代码在 beta64 后提交，R153 为交接文档，R154 为门禁）。未改动发布说明/版本号（修改会改变镜像内容并需重编，本轮仅门禁工具/测试/文档）。 |
| `boot-1.log` 与 R153 报告 P0-1 | 下载复核附件：仅含 `kernel=4.9.269 ... Thu Dec 17 17:51:46 CST 2026`、`kodi_alive=0 crashes=0 boot_status=OK`，无版本字段。该时间位于 beta58/R141（R142 SQLite SONAME 修复前）构建窗口，不能作为 beta64/beta65 回归证据；若当前 beta65 仍无法进桌面，必须重新采集 `journalctl -b -u kodi`/dmesg/串口日志。R153 报告已更新此口径。 |
| `docs/wb-handoff-R153-known-issues.md` | 原基线 `fa7ac6080d`、P0-1/P0-2/P1-5 状态已过时；已更新到 `dfd9fccba4` + R155，将 WB 自报 beta65 构建结果标注为“WB 自报、本机未独立复核”，保留未闭环项与阶段流程。 |
| beta65 发布说明自报构建结果 | 本机无权威 Kodi tar、`compile_commands.json`、镜像 `build.DuneHD-Amlogic-ng.arm-21/image` 与 target tar，无法独立复核 `16/16`、`smoke 366/0/30`、`lint SKIP=1` 与 `kodi.bin` 内容；保留为 P0-2 待 WB 归档日志/产物复核。 |

## 2. R155 修改清单

- `tools/emby-r146/compile_check.py`：区分非 C/C++ 跳过与受检 C/C++ 阻塞跳过；`compiled==0` 打印并拒绝 0/0；返回 `1 if (failed or blocking_skipped or compiled == 0) else 0`。
- `tools/emby-r146/compile_check_all.sh`：`--outdir "$TMP/obj"`。
- `scripts/smoke-test-dune`：第 33 节增加 compile_check_all 契约断言；新增 34b 节临时目录回归 `compile_check.py` 的 0/0 拒绝与 1/1 正常编译。
- `scripts/lint.sh`：修正早已过期的 lint-scope 文件计数注释（避免新增文件后继续误导）。
- `tools/emby-r146/README.md`：补充严格失败语义、`compile_check_all.sh` 用法与接入说明。
- `docs/wb-handoff-R153-known-issues.md`：更新 R154/beta65/R155 状态与 P0/P1 口径。
- `docs/audit-R154-R155-beta65-followup.md`：本文件。
- 未改：Kodi 补丁、`options` beta65 版本、beta65 发布说明、镜像打包内容、任何固件脚本。

## 3. 验证证据

| 检查 | 命令/环境 | 结果 |
|---|---|---|
| 静态全家桶 | `PATH=/home/user/.local/crossbin:$PATH AARCH64_SYSROOT=/home/user/.local/crossroot/usr/aarch64-linux-gnu bash scripts/lint.sh -v` | `FAIL=0 SKIP=0`；Python 23 文件 py_compile/pyflakes/flake8/pylint/black/mypy 全过；Shell bash -n/dash -n/shellcheck 全过；C cppcheck/clang-tidy/宿主+aarch64 ASan 16 组全过；kdk `errors=0 warnings=0 muted=513` |
| 冒烟（含 R155 新回归） | `bash scripts/smoke-test-dune` | `PASS=251 FAIL=0 SKIP=112`；新增 34b PASS；112 条镜像级 SKIP 因无构建产物 |
| 本地 CI 汇总（默认依赖） | `CI_LOG_DIR=/tmp/r155-ci PATH=... AARCH64_SYSROOT=... bash scripts/ci-local.sh` | `FAIL=0 SKIP=5`；lint/aipq-bench/skin-audit/asan-aarch64/smoke PASS；fastvfs-harness/fastvfs-builtin/emby/compile-check-all/ant SKIP（前三项另行手动补环境通过） |
| FastVFS 独立 harness | `CURL_CFLAGS="-I/tmp/curl86/include" CURL_LIBS="/tmp/curl86/lib/libcurl.a -lz -lssl -lcrypto" bash tools/fastvfs-harness/build_and_run.sh` | `PASS=36 FAIL=0` |
| FastVFS 内置层 harness | 同上 `build_and_run_builtin.sh` | `PASS=26 FAIL=0` |
| Emby 离线单测 | `EMBY_SRC_DIR=/home/user/audit-kodi/kodi-r148 EMBY_RAPIDJSON_INCLUDE=/home/user/audit-kodi/deps-headers/rapidjson/include bash tools/emby-r146/run_tests.sh` | `PASS=54 FAIL=0` |
| 构建后编译门禁 | `bash tools/emby-r146/compile_check_all.sh` | 本机 exit 3 SKIP（缺权威 Kodi tar / compile_commands.json，环境不可达）；未伪造 PASS |
| `compile_check.py --help` / shellcheck | `python3 -m py_compile ...`、`bash -n ...`、`shellcheck -S warning tools/emby-r146/compile_check_all.sh` | 全部通过（rc=0） |
| 补丁文件计数一致性 | `grep '^+++ b/'` 两补丁去重 `.cpp/.c` | 16 个，与 beta65 release-notes `16/16` 口径一致 |

## 4. dev-expert SELF-AUDIT / 未验证项披露

- **完成度**：本机可验证的门禁/工具/文档项全部完成并通过；不改镜像内容。
- **已实际验证**：lint 0/0、smoke 251/0/112（含 34b 正反用例）、FastVFS 36/36 & 26/26、Emby 54/54、ci-local FAIL=0 SKIP=5、补丁 cpp 16 个计数一致、R153 文档更新/语法。
- **未验证（缺口类型）**：
  - 真实 beta65 镜像/构建机编译 16/16、kodi.bin 符号与 smoke 366/0/30（外部环境不可达：本机无 Kodi 基线 tar、build 目录、镜像产物；仅有 WB 发布说明自报）。
  - 真机 P0-1~P0-5（无设备入口/无真机访问）：开机桌面、默认中文/按键音/C 区/8080、OTA/关机/待机、Emby 全链路、FastVFS 真实内容/HTTPS/ISO/弱网/长播、运行期日志脱敏扫描。
  - `compile_check_all.sh` 完整成功路径（需构建机权威 tar + build dir 才能执行 16 个 cpp 编译）。
- **防作弊核对**：未修改/放宽任何测试断言，未隐藏失败或 SKIP；新增断言只会更严格；仅修改自研测试工具与文档，不触碰固件补丁/版本/发布说明。
- **回归基线**：相对 R154 的离线基线与测试环境，无新增失败；新增 1 个 smoke 分组（34b）PASS。
- **结论**：R155 可提交；P0-1~P0-5 仍需 WB 构建机/真机闭环，不得以本报告替代真机签收。