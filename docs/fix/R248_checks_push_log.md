# R248 复测与推送记录

- 日期：2026-12-25
- 版本：`1.0.1R1beta96`
- 补丁：Kodi 126/127、FilteredMovies 0010

## 1. 两轮全量门禁

最终代码/文档冻结后连续执行两轮（2026-12-25）：

| 门禁 | 第 1 轮 | 第 2 轮 |
| --- | --- | --- |
| `bash scripts/smoke-test-dune` | `PASS=357 FAIL=0 SKIP=113`，RC=0 | `PASS=357 FAIL=0 SKIP=113`，RC=0 |
| `bash scripts/lint.sh -v` | `FAIL=0 SKIP=1`，RC=0 | `FAIL=0 SKIP=1`，RC=0 |
| `bash scripts/verify-kdk --strict` | PASS（errors=0 warnings=0 muted=0） | PASS（errors=0 warnings=0 muted=0） |
| `scripts/verify-addon-filteredmovies --tarball sources/kodi-addon-filteredmovies/fm.tar.gz` | 全 PASS | 全 PASS |
| `scripts/verify-skin-clean.py` | PASS（media 158） | PASS（media 158） |
| `scripts/skin_button_contract.py` | PASS(78) | PASS(78) |
| `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py` | 通过 | 通过 |
| `bash tools/emby-r146/compile_check_all.sh` | SKIP（缺 Kodi 基线 tar/构建目录，rc=3） | 同左 |

## 2. 门禁兼容修正

- `tools/dune-control-r242/test_emby_switch.py`：剧库回退 `videodb://tvshows/titles/` 在 Home.xml 计数由 7 更新为 14（7 个剧库槽位 + 7 个普通剧集槽位）。
- `tools/dune-r244/test_audit_today.py`、`tools/kodi-r243/test_volume_curve.py`：更新 28 补丁/beta96/R248 README 口径，并由前者调用后者恢复通过。
- `scripts/smoke-test-dune`：更新皮肤 rc172、selftest v6.4/dune-features 1.0.12、28 补丁、beta96 release-notes 断言；R230 停播 timeout 断言改 `_cnt_timeout_effective`；R247 harness 令牌同步 `/large.mkv`；README 保留历史组件口径（`2.0.0~rc170`、`1.6.7 + 0009` 等）兼容审计追溯。
- `scripts/verify-addon-filteredmovies`：版本期望 1.6.8、补丁应用数 >=10，新增 R248 搜索/淡出断言。

## 3. 静态检查回填

- `scripts/lint.sh -v`：Python 51 个文件（py_compile/pyflakes/flake8/pylint/black/mypy）全过、Shell（bash -n/dash -n/shellcheck）全过、C（cppcheck/clang-tidy/ASan+UBSan 8 组参数）全过、kdk 3.4.0 errors=0 warnings=0 muted=0；SKIP=1 为本机未安装 aarch64-linux-gnu-gcc/qemu-aarch64（交叉 ASan 待 WB）。
- `scripts/verify-kdk --strict`：PASS（errors=0 warnings=0 muted=0）。
- `git diff --check`：0 条空白/冲突告警。

## 4. 未能在本机完成的验证

- `tools/emby-r146/compile_check_all.sh`：本机缺权威 Kodi 基线 tar 与含 `compile_commands.json` 的构建目录，SKIP 退出 3；补丁 126/127 的真实基线 `--fuzz=0` 应用与全量 aarch64 交叉编译须 WB 构建机完成。
- `tools/fastvfs-harness/build_and_run_builtin.sh`：本机系统 libcurl 7.81 < 7.83 且无离线 curl 8.6 源码/静态库，未能在本机跑通；补丁 127 逻辑已通过补丁静态检查与新增断言同步，需 WB 构建机复跑 harness。

## 5. 提交与推送

- 主提交：`8b2915fef4` `R248: beta95 日志复查一次性修复（补丁126/127、FilteredMovies 1.6.8、皮肤rc172、selftest v6.4、beta96）`（父提交 `4647548837`）。
- 推送：`git push origin coreelec-21-cpm` 成功，`github-dune:bike3097/dunehd-provision4k-firmware.git` 分支 `coreelec-21-cpm` 更新 `4647548837..8b2915fef4`，`PUSH_RC=0`。
- 本记录第 5 节由随后 docs 提交回填并推送同一分支，不改动代码与门禁文件。
