# R165 收敛执行回执（beta68 合并 R165 Emby 修复后重编）

日期：2026-12-19
分支：`coreelec-21-cpm`
执行：WB（构建机）

## 一、背景：远端 R165 分叉

推送 beta68 时发现远端 GitHub 有本地未包含的 R165 提交 `97fd136472`（由真机侧无交叉工具链的机器推送），修复用户真机反馈的独立问题：Emby 视频库同步极慢（单次启动 108 次 `resolved playback`、同步近 10 分钟）+ 蓝光 ISO 播放 ICF 崩溃。该提交基于分叉点 `ca346784b4`，未包含本地 beta68 的 echo/uint64 修复与版本升级。

经用户授权（完整收敛后推送），采用合并源码 → 重新 clean build 的策略，确保源码与产物一致、Emby 修复真正进入 kodi.bin。

## 二、合并（零冲突）

- 合并前 HEAD：`4dad045dac`；合并后 HEAD：`96a55a4ba4`（merge commit）。
- `git merge --no-edit github/coreelec-21-cpm`，`ort` 策略，零冲突。
- 合入内容：R165 文档 2 份、`kodi-102-native-emby.patch` 的 EmbyFile.cpp 332 行 hunk（`ClassifyEmbyPath` / `Exists` / `Stat` 本地化）、`scripts/smoke-test-dune` 的 R165 断言（6 处）。
- 保留本地成果：版本 beta68、`echo >&2` 修复、`kodi-104` uint64 显式实例化补丁、R164 回执与日志、beta68 release-notes。

合并后关键点逐项校验：版本 beta68 ✓ / echo>&2 ✓ / kodi-104 ✓ / ClassifyEmbyPath ✓ / smoke R165 断言 ✓ / R165 文档 ✓。

## 三、合并后门禁

| 门禁 | 结果 | 日志 |
|---|---|---|
| `scripts/lint.sh -v` | FAIL=0 SKIP=0 | `docs/fix/logs/R165/lint.log` |
| `scripts/smoke-test-dune` | PASS=399 FAIL=0 SKIP=29 | `docs/fix/logs/R165/smoke.log` |
| R165 Emby 断言 | 原生 Emby 补丁断言全通过（smoke #34）；独立提取补丁自检 Exists/Stat 通过 | 同上 |

SKIP=29 为无镜像构建树阶段的镜像级项，编译后复跑消除。

## 四、clean build（含 R165 Emby 修复）

- 清理：kodi build 目录 / `.stamps/kodi` / `install_pkg/kodi-e0614*` / sysroot 与 image 内 kodi.bin（清理后 kodi.bin 计数 4→0）。
- 命令：`runuser -u builder -- env CCACHE_DISABLE=1 PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release` + `scripts/image mkimage`。
- 原始日志：`/workspace/cache/r164-evidence/r165-release.log`。

终态：
- `release RC=0`、`mkimage RC=0`，327/327 DONE、0 FAILED、零真实错误。
- 5 个补丁全部应用：kodi-101.50 / 102（含 EmbyFile.cpp 332 行新 hunk，`[192/1686] Building ... Emby/EmbyFile.cpp.o` 实际编译）/ 103 / 104（uint64）/ 项目级 fontmanager。
- `[R164] kodi.bin ABI 门禁 PASS: PersistSettings=0x1285818 size=2576, D2=0x1288730 size=1328`。
- 编译日志 1405 个 warning 均为第三方上游库历史警告（configure.ac/libtool/audiodecoder.sacd 等，历次全量编译均如此）；6 个 "error:" 均为 `libgpg-error` 包名的一部分，非错误。
- 本轮由 R165 源码引入 1 个无害警告 `EmbyFile.cpp:24 ToLower defined but not used`（该函数在文件内未使用，编译器优化掉，不影响功能/ABI）。为保持源码-产物一致、不偏离合入的 R165 源码，未额外改补丁重编，如实记录。

## 五、产物验证（含 R165 Emby 修复）

- 新 SHA256：tar `5fef3dc12c43e87dffb5ebab2323f4852e7bdfc80dae7dc3fc24708596ae5e3b`（270540800 字节），img.gz `d62870617d215e4e979e30270c862a364e8d70853d701bbfd4f861460188166e`（247107053 字节）。与合并前 beta68（tar `977ced78…` / img.gz `ac89a851…`）不同，证明 Emby 修复进入产物。
- 产物 SYSTEM 提取验证：`os-release VERSION="1.0.1R1beta68"` ✓；ABI 门禁 PASS ✓；`CEmbyFile::Stat @0x15c73b0` / `CEmbyFile::Exists @0x15c7398` 新符号存在 ✓；kodi.bin MD5 `6f9b4e0b…`（合并前 `2e20f44d…`）。
- 站点已重新上线：build.py 的 tar/img.gz SHA 更新、selftest v5.0 SHA 不变（`859fe998…`）、更新日志补 R165 Emby 段、重新生成 index.html/log-paths.html；线上 tar 流式 SHA 与本地一致、selftest SHA 一致、HTTP 200、beta67 下载链接 0 个。

## 六、编译后全量门禁（归档）

| 门禁 | 结果 |
|---|---|
| `scripts/lint.sh` | FAIL=0 SKIP=0 |
| `scripts/smoke-test-dune` | PASS=399 FAIL=0 SKIP=29 |
| `compile_check_all.sh` | 16/16 |
| `compile_check_dvl5.sh` | 2/2 |
| `run_tests.sh`（Emby） | 54/54 |
| `fastvfs-harness/build_and_run.sh` | 36/36 |

日志：`docs/fix/logs/R165/`（lint/smoke 前后各一份）、`/workspace/cache/r164-evidence/r165-*.log`。

## 七、待用户侧

- 真机验收（构建机无法覆盖）：Emby 230 部库同步耗时与 `resolved playback` 刷屏、蓝光 ISO 播放/续播、首次向导焦点、快速按键 5 分钟、关机/重启不卡 90 秒。详见 `docs/R165_WB_NEXT_ROUND.md` 的 P1 清单。
