# R183 beta70 发布回执审计与最终深度检查

日期：2026-12-21  
基线：`ce53e4e203`（`1.0.1R1beta70`，工作分支 `coreelec-21-cpm`）  
范围：`docs/fix/BETA70_WB_BUILD_RECEIPT.md`、Emby 补丁、FastVFS 补丁、AI PQ 脚本、皮肤与仓库自研脚本/配置

## 1. 结论

beta70 发布回执**没有阻断发布的问题**：版本、产物 SHA、皮肤 `2.0.0~rc148` / dune-control `1.0.9`、selftest SHA 与归档产物一致；release 日志有 327 个 `[DONE]`，没有真实失败。

回执有两处**遗漏说明**（均不影响产物）：

1. 构建日志里有两条被回执省略的无害警告：
   - `depmod: WARNING: could not open modules.builtin.modinfo at .../lib/modules/4.9.269`（release/mkimage 日志均出现）；
   - `libtool: warning: 'libaacs.la' has not been installed in '/usr/lib'` / `remember to run 'libtool --finish /usr/lib'`（release/mkimage 日志均出现）。
2. release.log:1565 的状态统计行 `FAILED : :00.000 (00.0%) 0` 是构建状态表的 `Count=0` 行，不是失败任务；回执已写“零真实 FAIL”，但容易被误读为存在 FAILED。

本轮已确认上述两点属构建环境/上游打包警告与日志格式现象，不改历史回执原文，保留构建现场记录。

## 2. 深度检查中修复的问题

**Emby 库清理对剧集覆盖不完整**：`EmbyLibrary.cpp::CleanupStale()` 原逻辑只对电影和分集去重；对重复/失效的 TV show 行仅静默删除失效行、没有逐条日志、没有清理计数，也未处理重复剧集行。若视频库中存在重复剧集行（例如历史同步残留），海报墙会继续显示重复剧集且日志无法确认清理结果。

修复（`kodi-102-native-emby.patch`）：

- 新增 `seenShowPaths` 对剧集路径去重，重复或失效的 `emby://series/...` 行在枚举分集前删除；
- 每条删除输出 INFO：`EmbyLibrary: removing stale/duplicate TV show row <path> (idShow=N)`；
- 新增剧集扫描/清理汇总 INFO：`EmbyLibrary: cleanup scanned N TV show rows, removed M stale/duplicate TV show rows`；保留 R175 原电影/分集汇总日志格式不变，避免破坏既有日志验收关键字；
- `scripts/smoke-test-dune` 增加 R183 补丁结构与删除顺序断言（先判定/删除重复剧集行，再枚举该剧集分集）。

## 3. 全家桶检查结果

| 检查 | 结果 | 说明 |
|---|---|---|
| Shell 全家桶 | FAIL=0 SKIP=0 | `scripts/lint.sh`：bash -n / dash -n / shellcheck 全部通过；`check-logging-convention.sh` 仅提示本机无 `/home/user/linux-amlogic`、`/home/user/xbmc` 两个外部树，非仓库问题 |
| Python 全家桶 | 通过 | lint：py_compile 31 个、pyflakes、flake8、pylint、black、mypy 全过；全仓 323 个 `.py` 语法编译通过；`audit-aipq-probe.py` PASS（fixture 准确率 10/10）；`skin_button_contract.py` PASS 78 项；`verify-skin-clean.py` PASS |
| XML 全家桶 | 通过 | ant/Xerces 校验皮肤 81 个 XML PASS；skin_audit 81 XML / 129 INFO / 89 VAR / 537 include / 468 texture / 262 po / 337 localize / 202 focus 全通过；全仓 213 个有效 XML 良构（`config/addon/dummy.xml` 为上游提交 `a64fa13868` 的 0 字节占位文件，不参与解析） |
| kdk | PASS（0/0/0） | kdk 3.4.0 · Kodi omega · skin.bluray：errors=0 warnings=0 muted=0；`ant -f verify/build.xml validate audit kdk` BUILD SUCCESSFUL |
| cppcheck | 无自研告警 | Emby 5 个 cpp 无告警；FastVFS 仅上游 tinyxml2.h 的 `_pool` 未初始化与 printf 格式 portability 提示；独立文件检查无 ODR 误报（混检 harness+内置实现时才会出现同名变体 ODR 提示） |
| clang-tidy | Emby 5 cpp 无实质告警 | 仅 `-*,clang-analyzer-*,bugprone-*,performance-*,portability-*` 检查 Emby 5 cpp 通过（无 clang-analyzer/bugprone 实质问题）；FastCurlFile 仅 padding/安全乘法 widening 性能提示；内置 `CurlBuffer.cpp` 受本机 libcurl 7.81 缺 `CURLH_HEADER/curl_easy_header`（需 >=7.83）限制未能完整分析，已由 cppcheck + 预编译 harness 覆盖 |
| ASan 全家桶 | PASS | `scripts/asan-aarch64.sh`：PASS 8 组参数；lint 内 host ASan+UBSan 8 组通过、aarch64 cross+qemu 8 组通过，零 sanitizer 报错 |
| Emby 编译/单测 | 通过 | 修复后 5/5 cpp 编译检查通过；`tools/emby-r146/run_tests.sh` PASS=78 FAIL=0；补丁对干净基线 `patch -p1 --dry-run` rc=0 |
| FastVFS harness | PASS | 预编译 harness + `test_server.py`：PASS=36 FAIL=0（当前 VM 系统 libcurl 7.81 无法按 `build_and_run*.sh` 重编 >=7.83 依赖，沿用已验证预编译二进制） |
| smoke-test-dune | PASS=293 FAIL=0 SKIP=112 | 本机无 `build.DuneHD-Amlogic-ng.arm-21/image` 与 target 包，112 条镜像级判据 SKIP；源码级/R183 新断言全过 |

## 4. 未在本机完成 / 需真机确认

- 本机为 x86_64 VM，aarch64 交叉工具链为 gcc 11.4.0 + qemu 6.2.0（WB 构建机为 13.3.0/8.2.2），ASan 参数矩阵两套均通过，但真实 ARM 镜像重编仍需 WB 执行；
- 无完整 Kodi 构建树，`compile_check_all.sh` 全量无法在本机展开；本轮用干净 Kodi 源码打补丁 + 5 个 Emby cpp 局部编译检查覆盖；
- beta70 `smoke-test-dune` 在 WB 构建机（有镜像）为 PASS=410 SKIP=29，本机无镜像为 PASS=293 SKIP=112，差异来自镜像级判据缺失，不是新增失败；
- beta70 真机 18 条验收仍需用户侧完成（重点是 IT/ISO 播放、Emby 海报墙重复清理与新剧集清理日志）。

## 5. 日志与产物

- 本轮日志：`/home/user/Doubao/chats/38459604496519170/r183-baseline/`（lint-final、asan-aarch64-final、aipq-final、fastvfs-harness-final、emby-compile5-after、emby-tests-after、cppcheck-emby-after、clang-tidy-emby-library-after、smoke-after、ant-skin、xml-all、python-all、patch-dryrun 等）；
- 修复文件：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`、`scripts/smoke-test-dune`。