# R234：全量源码与插件全家桶审计修复（beta89）

## 审计范围与方法

本轮按 R233 同样口径，对当前分支 `coreelec-21-cpm`（基线 `0ebd07f083`，beta88/R233）做全量源码与插件审计，覆盖自研代码、自研插件、原生 Emby/FastVFS 与上游修改代码；发现问题后按最小改动修复，并连续全量复测两轮。

- **自研 C/C++（原生 Emby）**：`EmbyClient`、`EmbyLibrary`、`EmbyFile`、`EmbyService`、`GUIDialogEmby`，使用 `tools/emby-r146/stubs` + rapidjson 头文件做宿主编译/单测，并核对 cppcheck/clang-tidy 诊断。
- **自研 C/C++（FastVFS）**：独立 `tools/fastvfs-harness` 与补丁内置 `StreamFast/CurlBuffer`、`FastCurlFile`、`FastVFSCompat`，使用静态 libcurl 8.11.1（提供 `curl_easy_header`，系统 7.81 过旧）编译 normal、ASan+UBSan、TSan 三种构建并跑完整 harness（42/68 项断言）。
- **上游修改的 C/C++**：干净 Kodi 基线 `e0614d7a6713369bbcfe42152223f1cdaec3dbf1` 按 `101.50 → 102 → … → 120 → dovi-cmv40-compat` 顺序应用全部 21 个补丁（`--fuzz=0 --batch`），核对改动文件；`wait-time-sync.c` 等进入 `scripts/lint.sh` 的 C 门禁；受补丁影响的 C/C++ 逐文件做 cppcheck/clang-tidy 可用性检查（受限项见下文）。
- **自研 Python / Shell / XML**：`scripts/lint-scope.txt` 内 48 个 Python（py_compile、pyflakes、flake8、pylint、black、mypy、ruff F,E9）、64 个 Shell（`bash -n`、`dash -n`、shellcheck）、88 个自研 XML（ElementTree 良构）。
- **自研插件 FilteredMovies**：上游源码（`plugin.video.filteredmovies-e1f368af...`）精确应用 8 个官方补丁（`git apply` 零 fuzz），15 个 Python/8 个 XML 进入 `audit-extra-scope.sh` 的 py_compile/XML/pyflakes/ruff F,E9 门禁；另补手工 flake8（忽略行宽 E501）、black --check、mypy 均通过，pylint 仅报 `xbmc/xbmcgui/xbmcvfs/xbmcaddon/xbmcplugin` 运行环境模块 import-error（E0401）。
- **皮肤与构建材料**：`skin.bluray 2.0.0~rc169` 走 kdk 3.4.0（errors=0 warnings=0 muted=0）、`verify-kdk --strict`、skin_audit/verify-skin-clean/button contract；Apache Ant 1.10.15 `validate audit kdk lint`；DTS/DTB 一致性及 R219 六属性反编译核验。
- **工具链环境**：本机无系统 aarch64 工具链 PATH，使用 `/home/user/.local/crossroot` 的 aarch64 gcc/g++/qemu 与 `/tmp/r234/aarch64-gcc` 包装（`AARCH64_SYSROOT=/home/user/.local/crossroot`）；Ant 1.10.15 解压至 `/tmp/r234/ant`；aarch64 ASan+UBSan 8 组参数在 `scripts/asan-aarch64.sh` 与 `scripts/lint.sh` 双路径通过。本机缺 `python3 -m ruff` 模块与 PATH 中的 `dtc`，`audit-extra-scope.sh` 通过临时 `PYTHONPATH` shim 指向 `/home/user/.local/bin/ruff`、并把 `/home/user/.build` 加入 PATH（仅本地审计环境，不改仓库脚本）；FilteredMovies 源码包临时放入被 `.gitignore` 忽略的 `sources/kodi-addon-filteredmovies/`。Ant 构建文件内嵌 lint 步骤未继承外层交叉编译环境变量时记 SKIP=1，独立 `lint.sh -v` 为 SKIP=0，Ant 各 step 本身 BUILD SUCCESSFUL。

## 发现并修复的问题

### 1. 自研 Python 门禁覆盖缺口（R228 新增脚本）

- 问题：`projects/Amlogic-ce/packages/mediacenter/CoreELEC-settings/scripts/patch-r228-wizard-installaddon.py` 为 R228 新增自研脚本，但未登记到 `scripts/lint-scope.txt`，`flake8` 报 `W292 no newline at end of file`，black 也判定需格式化，导致该文件未进入全家桶检查。
- 修复：补入 `scripts/lint-scope.txt` 的 `py:` 列表；补文件末尾换行并按项目 black（line-length=100）格式校验。文件逻辑无改动。
- 验证：`lint.sh -v` 的 py_compile 数量由 47 变为 48，pyflakes/flake8/pylint/black/mypy/ruff 全部通过；自研 Python ruff F,E9 仍输出 `All checks passed!`。

### 2. Emby WebSocket 分片重组 `accessMoved`（cppcheck inconclusive）

- 问题：`EmbyClient.cpp:1443-1444` 原代码：
  `outMessage = std::move(m_fragments); m_fragments.clear();`
  cppcheck 2.13 报 `inconclusive: Access of moved variable 'm_fragments' [accessMoved]`。对 moved-from `std::string` 调用 `clear()` 在标准上合法，但依赖 moved-from 的未指定状态；改为显式交换可消除歧义与静态告警。
- 修复：改为 `outMessage.swap(m_fragments); m_fragments.clear();`，不新增头文件；语义保持分片最终消息交给 `outMessage`、清空缓冲以备下一次重组，且不读取 moved-from 对象。
- 同类低风险清理：`EmbyClient.cpp` 的 `mask[4]` 改为 `const unsigned char mask[4]`；`EmbyLibrary.cpp:842-843` 的局部 `duplicate/stale` 改名 `duplicateEpisode/staleEpisode`，消除对外层 `duplicate/stale` 变量的遮蔽（cppcheck `shadowVariable`）。
- 验证：Emby mock 单测 normal / ASan+UBSan / TSan 均 `PASS=99 FAIL=0`；cppcheck 专项不再报 `accessMoved`/`shadowVariable`。

### 3. 内置 FastVFS 冗余条件、变量遮蔽与重复分支

- `FastCurlFile.cpp:68`：`if (m_cache.size() >= kMaxDeferredSessions && !m_cache.empty())` 在 `size() >= 4` 时第二个条件恒真（cppcheck `knownConditionTrueFalse`）；删除 `&& !m_cache.empty()`，边界语义不变（`kMaxDeferredSessions=4`）。
- `FastVFSCompat.h` 的 `CFastVFSUrl::GetRedacted()`：局部变量 `base` 遮蔽同名符号；改名 `redacted`，脱敏逻辑逐行等价（仍截断 `?`/`|` 并替换 `user:pass@` 为 `***@`）。
- 补丁 109 的 ISO 直读判定：`if (...) in_or_near_ring = true; else if (...) in_or_near_ring = true;` 被 clang-tidy `bugprone-branch-clone` 命中；合并为 `exact_ring_hit || near_ring` 两个显式布尔量，减少重复分支且保留原短路/比较逻辑。同步更新补丁 109 的 hunk 行数（+2）与后续 hunk 起始行，以及补丁 113 对 `CurlBuffer.cpp` 的 hunk 偏移（3621→3623），使 21 补丁在干净基线仍零偏移、零 fuzz 应用。
- 验证：FastVFS 内置 harness normal/ASan+UBSan/TSan 均 `PASS=68 FAIL=0`；独立 harness 均 `PASS=42 FAIL=0`；g++ `-Wall -Wextra -Wpedantic` 对上述自研文件无新增告警。

### 4. 补丁与文档版本口径

- 本轮不新增 Kodi 补丁，内置补丁总数保持 21 个；修改仅落在补丁 101.50/102/109/113 的自研代码细节与对应 hunk 行号。
- 版本号按发布轮次推进：`1.0.1R1beta88` → `1.0.1R1beta89`；`dune-features` 保持 `1.0.8`，`dune-selftest` 保持 `v6.0`，皮肤保持 `2.0.0~rc169`。
- 更新 `README.md`、`release-notes-1.0.1R1beta89`、`docs/wb-followup-R234.md`、`scripts/smoke-test-dune` 当前版本口径，并新增 R234 静态回归断言（lint scope 覆盖、补丁关键修复文本、21 补丁零 fuzz 语义、文档存在性）。

## 误报、第三方噪声与非缺陷项

- **TSan 与 `pthread_cond_clockwait`**：LLVM 14 的 TSan 未拦截 glibc 2.34 新增的 `pthread_cond_clockwait`，而本机 libstdc++ 的 `std::condition_variable::wait_for` 走该符号；未处理时 TSan 会误报 FastVFS ring mutex “double lock of a mutex”及随后的条件变量保护字段 data race。仅在临时测试二进制链接转发到已拦截 `pthread_cond_timedwait` 的兼容 shim 后，三个测试族均全绿（FastVFS 42/68、Emby 99，0 warning）；**生产源码不为 TSan 兼容写 hack**，该 shim 不进入仓库与镜像。
- **ASan LSan 报告**：`detect_leaks=1` 下所有泄漏栈均落在 `CCurlBuffer` 进程级 CURL* 句柄池（最多缓存 5 个已关闭 easy handle 及其 libcurl 连接分配），由静态容器析构时未显式 `curl_easy_cleanup` 引起；属有界进程级缓存，不是每次播放/打开的泄漏。Kodi 的 `DllLibCurl` 全局析构会执行 `curl_global_cleanup`，给静态池增加析构函数存在跨 TU 析构顺序风险，本轮不修改；以 `detect_leaks=0` 执行 ASan+UBSan 全部通过，且所有泄漏栈均无 FastVFS 业务对象。
- **cppcheck 风格建议**：`EmbyClient::ReadHandshake` 等函数的 `useStlAlgorithm`、`EmbyLibrary` 的 `variableScope`、`EmbyLibrary.cpp:585` 的 `stlFindInsert`（可改 `try_emplace`）均为非功能性建议；`EmbyClient` 的 `SendText` 为 `CEmbyWebSocket` 公开 API，当前无调用方但保留接口；`tinyxml2`、`rapidjson` 的 `uninitMemberVar`/`invalidPrintfArgType_sint`/`missingReturn` 等为第三方源码既有告警，不计入自研修复范围。
- **`CurlBuffer.cpp` 写回调暂停条件**：`while (m_write_still_running && !m_write_paused)` 被 cppcheck 判恒真/已知条件，是回调线程异步修改 `m_write_paused` 的真实状态，已有 `cppcheck-suppress` 注释说明，不是冗余条件。
- **g++ `-Wclass-memaccess`（FastCurlFile.cpp:363/380）**：仅在本机 stub `IFile.h` 给 `__stat64` 加了默认成员初始化器时触发；真实 Kodi 的 `__stat64` 为 C POD 结构，原 `std::memset(buffer, 0, sizeof(*buffer))` 是 Kodi 惯例，不为 stub 警告改动生产代码。

## 连续两轮全量复测结果

修复完成后按相同环境连续执行两轮，命令与结果如下（日志分别保留在开发机 `/tmp/r234/round1`、`/tmp/r234/round2`）：

| 检查项 | 第 1 轮 | 第 2 轮 | 说明 |
|---|---|---|---|
| `scripts/lint.sh -v` | FAIL=0 SKIP=0 | FAIL=0 SKIP=0 | Python 48；pyflakes/flake8/pylint/black/mypy；Shell；C cppcheck/clang-tidy；host + aarch64 ASan+UBSan 各 8 组；kdk errors=0 warnings=0 |
| `scripts/audit-extra-scope.sh` | FAIL=0 SKIP=0 | FAIL=0 SKIP=0 | FilteredMovies 8 补丁零 fuzz、15 py/8 xml 全过；自研 ruff F,E9；88 XML；Ant validate/audit/kdk/lint BUILD SUCCESSFUL；DTB；aarch64 ASan |
| `scripts/ci-local.sh` | FAIL=0 SKIP=4 | FAIL=0 SKIP=4 | SKIP 为缺 `sources/kodi` 基线 tar/compile_commands 的 `compile-check-all`、`compile-check-dvl5`，以及依赖系统 libcurl≥7.83 的 `fastvfs-harness`/`fastvfs-builtin`（已用静态 curl 8.11.1 手动全量替代） |
| `scripts/smoke-test-dune` | PASS=341 FAIL=0 SKIP=112 | PASS=341 FAIL=0 SKIP=112 | 新增 R234 门禁；SKIP 为无 WB 构建产物镜像级判据。两轮在带 `EMBY_SRC_DIR` 的统一复测环境下运行；干净环境（未设 `EMBY_SRC_DIR`）为 PASS=340 FAIL=0 SKIP=113，差异为 1 条 Emby 相关断言由 SKIP 转 PASS |
| FastVFS 独立 harness (normal / ASan+UBSan / TSan) | 42/42/42 PASS，FAIL=0 | 42/42/42 PASS，FAIL=0 | ASan+UBSan 无运行时错误；TSan 用兼容 shim 0 告警 |
| FastVFS 内置 harness (normal / ASan+UBSan / TSan) | 68/68/68 PASS，FAIL=0 | 68/68/68 PASS，FAIL=0 | 补丁 101.50+109 提取树编译，同上 |
| Emby mock client_test (normal / ASan+UBSan / TSan) | 99/99/99 PASS，FAIL=0 | 99/99/99 PASS，FAIL=0 | 真实 `EmbyClient.cpp` + stub；无 sanitizer 告警 |
| 干净基线 21 补丁 `--fuzz=0` 应用 | 21/21，0 `.rej/.orig` | 21/21，0 `.rej/.orig` | 基线 `e0614d7a6713369bbcfe42152223f1cdaec3dbf1` |
| `compile_check_all.sh` | SKIP exit 3 | SKIP exit 3 | 本机缺权威 Kodi 基线 tar 与含 `compile_commands.json` 的构建目录；真实交叉编译待 WB |

## 覆盖边界与待办

- 本机无 WB 构建产物，**未执行真实 aarch64 交叉编译、未做镜像构建、未做真机验收**；`compile_check_all.sh`/`compile_check_dvl5.sh` 按设计 SKIP exit 3，需 WB 在完整构建树复核 21 个补丁与全部修改文件的真实编译。
- clang-tidy 默认检查在可独立编译的自研模块（FastVFS 独立+内置、EmbyClient、C 门禁 `wait-time-sync.c`）全部 0 告警；其余 Emby 文件与受补丁修改的 Kodi 源文件依赖 Kodi 生成配置（`kodi-config.h` 等）无法在本机构建完整 compilation database，改由 cppcheck 专项 + 干净补丁树逐 hunk 审查 + WB 真实编译覆盖。
- 安全口径：本轮未改动 Emby 登录/令牌存储、FastVFS URL 脱敏、日志脱敏逻辑；FastVFS 句柄池上限保持 5，未扩大缓存规模。
- 交付：`docs/wb-followup-R234.md` 提供 WB 构建前检查、真机验收清单与回滚边界；`release-notes-1.0.1R1beta89` 记录本版修复与历史累计。

## 结论

R234 全量审计未发现新的功能性阻断缺陷；已修复 1 个 lint 门禁缺口、1 个 `accessMoved` 静态告警、1 处名称遮蔽、1 处冗余条件与 1 处重复分支，并保持 21 补丁零 fuzz/零偏移。修复后连续两轮 lint、额外范围检查与 C/C++/Python/Shell/XML/Ant/DTB/ASan/UBSan/TSan 复测全绿；剩余工作仅为 WB 真实构建与真机验收。
