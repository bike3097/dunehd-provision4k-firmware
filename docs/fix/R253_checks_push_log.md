# R253 两轮门禁与推送记录

日期：2026-12-26
分支：`coreelec-21-cpm`；基线 HEAD：`9a6fb7ce87`（R252 回填）
版本：`1.0.1R1beta100`（源码修改，未 WB 构建）

## 一、代码冻结后的两轮本地门禁

| 门禁 | 第 1 轮 | 第 2 轮 |
|---|---|---|
| `bash scripts/lint.sh -v` | rc=0，FAIL=0 SKIP=1（本机无 aarch64 交叉 ASan 工具链，既有 SKIP） | rc=0，FAIL=0 SKIP=1 |
| `bash scripts/smoke-test-dune` | rc=0，PASS=359 FAIL=0 SKIP=113（无镜像产物，既有 113 条 SKIP） | rc=0，PASS=359 FAIL=0 SKIP=113 |
| `bash scripts/verify-kdk --strict` | rc=0，errors=0 warnings=0 muted=0，结论 PASS | 单次执行 |
| `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | rc=0，focus 203 项失败 0，结论全部通过 | 单次执行 |
| `python3 scripts/verify-skin-clean.py` | rc=0，皮肤清理门禁 PASS | 单次执行 |
| `python3 scripts/skin_button_contract.py` | rc=0，PASS (78 checks) | 单次执行 |
| `python3 -B scripts/check-r219-dtb.py --selftest` | rc=0，dtc 1.4.5 / 1.7.0 自检 OK | 单次执行 |
| `python3 tools/kodi-r243/test_volume_curve.py` | rc=0，音量曲线与 30 补丁/compile_check 口径断言 OK | 单次执行 |
| `bash tools/emby-r146/compile_check_all.sh` | rc=3 SKIP（本机缺 `sources/kodi` 基线 tar 与含 compile_commands.json 的构建目录；补丁登记与语法由 smoke R253 校验） | 单次执行 |
| `bash tools/fastvfs-harness/build_and_run_builtin.sh` | rc=3（本机 libcurl 7.81.0 < 7.83 缺 `curl_easy_header`，按脚本既有版本检查跳过；完整编译/运行由 WB 执行） | 单次执行 |

对比基线（R252 后）：smoke 为 PASS=358 FAIL=0 SKIP=113；本轮新增 R253 门禁断言 1 条，PASS=359；FAIL 持续为 0。R238 历史块中对 harness 旧调用字面量的断言因 R253 改为 `EXTRA_PATCHES` 动态叠加而同步更新（仍校验 PATCH_R238/EXTRA_PATCHES）。首次 lint/smoke 已通过后未再改代码，仅回填本记录与提交信息，最终两轮 lint/smoke 均全绿。

## 二、专项静态验证

1. **30 补丁权威基线零 fuzz 应用**：从本机缓存 `kodi-e0614.tar.gz`（CoreELEC/xbmc `e0614d7a6713369bbcfe42152223f1cdaec3dbf1`）解包到 `/tmp/kodi-patchtest`，按 `compile_check_all.sh` 顺序（101.50、102~124、126、dovi-cmv40-compat、128、129、130、131）执行 `patch -p1 --fuzz=0 --batch --no-backup-if-mismatch`：30 个补丁全部成功，`find . \( -name '*.rej' -o -name '*.orig' \)` 计数 0；补丁 131 涉及 6 个文件与工作树副本 `cmp` 逐字节一致。
2. **补丁 131 内容**：新增行包含 `IsLoggingUp()/IsLogLevelLogged(log_level)`、`char stack_buf[512]`、`X-Emby-Token`/`X-MediaBrowser-Token`、`std::unique_ptr<CCurlBuffer> buffer`、`retired.clear()/leftover.clear()/expired.clear()`、`m_url == url.Get()`、`m_manualAspectX1000`、`Dolby Vision L5 metadata` 稳定跳过条件、`waitingForDrain = waitingForRender || waitingForVideoEof`；删除行包含 `FastVFS: Read() requested`、`FastVFS: LRU hit Block#`、`FastVFS: Seek() requested`、`FastVFS: RingBuffer -> LRU` 以及 `std::string m_manualAspect`/每次加锁解析。仅改 6 个目标文件，未改前序补丁。
3. **C++ 语法/桩测试**：
   - `FastVFSCompat.cpp` 用 `builtin/ServiceBroker.h` + `utils/log.h` 桩执行 `g++ -std=c++17 -Wall -Wextra -Werror` 并跑 3 条用例（URL userinfo/query/协议选项脱敏、Authorization/Cookie/X-Emby-Token 脱敏、>512 字节长消息堆路径），退出 0；
   - 用 `gen_builtin_test_tree.py` 叠加 P_ISO/P_R222/P_R237/P_R238/P_R253 后，对 `CurlBuffer.cpp`、`FastCurlFile.cpp` 使用声明 `curl_easy_header`/`CURLH_HEADER`/`CURLHE_OK` 的临时 libcurl 头执行 `g++ -std=c++17 -Wall -Wextra -fsyntax-only` 通过（仅 fake curl 枚举比较/桩 `memset` 既有告警）；
   - `ActiveAreaDetector.cpp/.h`、`VideoPlayer.cpp` 通过补丁 131 在干净基线上零 fuzz 应用与 smoke 静态断言核对；本机缺完整 Kodi spdlog/fmt/交叉工具链，未做完整编译链接。
4. **日志量测算**：按 beta96 真机 `kodi.log` 逐行统计：`FastVFS` 共 31,603 行；删除的 4 类热路径 DEBUG 合计 14,061 + 13,964 + 1,530 + 1,557 = 31,112 行（约占整份 44,611 行日志的 69.7%）；保留 `opened size`（20 次）、`LRU first hit`（18 次）、`summary`、warning/error 等正常级别日志。
5. **版本/门禁口径**：`options`=`1.0.1R1beta100`；`release-notes-1.0.1R1beta100` 首行 beta100、含 R253 段与 beta99 及更早归档；Kodi patches 目录 30 个 `.patch`；`compile_check_all.sh`、`smoke-test-dune`、`tools/kodi-r243/test_volume_curve.py`、README 全部同步 30 补丁/beta100；R238/R249/R251/R252 历史门禁块更新为 30 补丁/beta100 口径后继续 PASS。

## 三、本地未执行项（按既有约定由 WB 闭环）

- 真实 aarch64 交叉编译、Kodi 全量编译链接、FastVFS 原生 harness 完整运行（需 libcurl >=7.83）、固件镜像打包、发布站点同步：本机缺 `sources/kodi` 基线 tar / 含 `compile_commands.json` 的构建目录 / 新 libcurl，`compile_check_all.sh` rc=3 SKIP、harness rc=3 版本跳过；临时基线仅用于 30 补丁零 fuzz 验证，未写入仓库。
- 真机验收（日志线数下降、无热路径刷屏、切换影片无长卡顿、关闭 debug 性能、L5 黑边扫描停止、片尾 watchdog、截屏/WiFi 回归）见 `docs/wb-followup-R253.md` 第四节。

## 四、提交与推送

- `5b2bc29044`（`R253: 播放热路径系统性审计优化（beta100）`），已推送 `github-dune:bike3097/dunehd-provision4k-firmware.git` `9a6fb7ce87..5b2bc29044`（`coreelec-21-cpm`）。
- 本记录哈希回填提交随后推送，工作树干净。
## WB 实跑回填（beta103 已发布，2026-12-26）

R253 播放热路径补丁 131 已并入 beta103 由 WB 干净解包全量构建上线；compile_check 30 补丁零 fuzz/46/46、harness 68/0、smoke 480/0/29、lint 0/0、kdk 0/0。
