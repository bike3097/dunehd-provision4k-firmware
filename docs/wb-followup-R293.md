# WB 交接单：R293 全量代码审计修复（源码提交，随下一版构建纳入）

- 基线：`coreelec-21-cpm` `7a5b7bef82`（`1.0.1R1beta126`）
- 日期：2027-01-01
- 说明：R293 为源码审计与门禁补洞，**不新增/修改 Kodi 补丁**（仍为 38 个，R292 为最新一个），不改变 beta126 已发布行为。

## 改动范围

1. `packages/audio/alsa-plugins-vsurround/src/{pcm_vsurround.c,vsurround_core.c,vsurround_core.h}`：修复 cppcheck/clang-tidy 告警（准确 `sizeof` 分配、失败路径清理、逐项复制替代 `memcpy`、有界路径复制拒绝截断、删除未使用 `vsurround_reset`）。
2. `packages/audio/alsa-plugins-vsurround/tests/`：插件/加载/效果测试全部纳入 ASan+UBSan，新增样本配置复制回归。
3. `packages/addons/script/dune-features/scripts/vsurround-ctl.sh`：默认配置写入、数值比较、启停流程去重收口（接口/状态输出不变，新增 `VSURROUND_SAMPLE` 覆盖）。
4. `scripts/lint-scope.txt`、`scripts/lint.sh`、`scripts/smoke-test-dune`、`tools/emby-r146/compile_check_all.sh`、`tools/kodi-r243/test_volume_curve.py`：vsurround 纳入全量 lint；compile_check 补齐 R291 两补丁逐文件编译检查与 38 补丁文案；新增 R293 smoke 门禁。
5. `tools/filteredmovies-r198/test_filter_window.py`、`tools/filteredmovies-r199/test_r199.py`：清理 vulture 100% 未使用参数告警。

## 下一版构建要求

- 拉取 `coreelec-21-cpm` 最新提交；增量构建需重编 `alsa-plugins-vsurround` 与 `dune-features` 包（`alsa-plugins-vsurround` 仍为 32-bit ARM ELF 共享库；Kodi 补丁无变更，不必重编 `kodi.bin`，全量构建照常）。
- 在 WB 构建机重跑 `bash tools/emby-r146/compile_check_all.sh`：本轮已把 R291 两补丁加入 `--patch` 列表，应覆盖 `DVDInputStreamBluray.cpp` 与 `StereoscopicsManager.cpp`，确认零 fuzz、编译 0 错误。
- 真机回归：原有虚拟环绕菜单开关/preset、IPTV 设置入口与直播播放不受影响；本轮不要求新增真机专项，但需在下一版构建回执记录门禁结果。
- 本地环境已通过：`lint.sh -v` FAIL=0 SKIP=0、`smoke-test-dune` 全部 PASS、vulture 0、kdk 0/0；详见 `docs/fix/R293_code_audit.md` 与 `docs/fix/R293_checks_push_log.md`。
