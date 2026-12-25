# R248 复测与推送记录

- 日期：2026-12-25
- 版本：`1.0.1R1beta96`
- 补丁：Kodi 126/127、FilteredMovies 0010

## 1. 两轮全量门禁（开发机环境）

以下为开发机侧连续执行两轮的历史门禁结果（2026-12-25）；`PASS=357 FAIL=0 SKIP=113` 等数字属开发机环境，不代表 WB 构建机结果：

| 门禁 | 第 1 轮 | 第 2 轮 |
| --- | --- | --- |
| `bash scripts/smoke-test-dune` | `PASS=357 FAIL=0 SKIP=113`，RC=0 | `PASS=357 FAIL=0 SKIP=113`，RC=0 |
| `bash scripts/lint.sh -v` | `FAIL=0 SKIP=1`，RC=0 | `FAIL=0 SKIP=1`，RC=0 |
| `bash scripts/verify-kdk --strict` | PASS（errors=0 warnings=0 muted=0） | PASS（errors=0 warnings=0 muted=0） |
| `scripts/verify-addon-filteredmovies --tarball sources/kodi-addon-filteredmovies/fm.tar.gz` | 全 PASS | 全 PASS |
| `scripts/verify-skin-clean.py` | PASS（media 158） | PASS（media 158） |
| `scripts/skin_button_contract.py` | PASS(78) | PASS(78) |
| `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py` | 通过 | 通过 |
| `bash tools/emby-r146/compile_check_all.sh` | 开发机 SKIP（rc=3）；WB 构建机真实 PASS（28 补丁零 fuzz、46/46，见第 6 节） | 同左 |

## 2. 门禁兼容修正

- `tools/dune-control-r242/test_emby_switch.py`：剧库回退 `videodb://tvshows/titles/` 在 Home.xml 计数由 7 更新为 14（7 个剧库槽位 + 7 个普通剧集槽位）。
- `tools/dune-r244/test_audit_today.py`、`tools/kodi-r243/test_volume_curve.py`：更新 28 补丁/beta96/R248 README 口径，并由前者调用后者恢复通过。
- `scripts/smoke-test-dune`：更新皮肤 rc172、selftest v6.4/dune-features 1.0.12、28 补丁、beta96 release-notes 断言；R230 停播 timeout 断言改 `_cnt_timeout_effective`；R247 harness 令牌同步 `/large.mkv`；README 保留历史组件口径（`2.0.0~rc170`、`1.6.7 + 0009` 等）兼容审计追溯。
- `scripts/verify-addon-filteredmovies`：版本期望 1.6.8、补丁应用数 >=10，新增 R248 搜索/淡出断言。

## 3. 静态检查回填

- `scripts/lint.sh -v`：Python 51 个文件（py_compile/pyflakes/flake8/pylint/black/mypy）全过、Shell（bash -n/dash -n/shellcheck）全过、C（cppcheck/clang-tidy/ASan+UBSan 8 组参数）全过、kdk 3.4.0 errors=0 warnings=0 muted=0；SKIP=1 为本机未安装 aarch64-linux-gnu-gcc/qemu-aarch64（交叉 ASan 待 WB）。
- `scripts/verify-kdk --strict`：PASS（errors=0 warnings=0 muted=0）。
- `git diff --check`：0 条空白/冲突告警。

## 4. WB 构建机验证与回填项

- WB 构建机实际具备 `sources/kodi/kodi-e0614d7a6713369bbcfe42152223f1cdaec3dbf1.tar.gz`、`build.DuneHD-Amlogic-ng.arm-21` 构建树与 `compile_commands.json`、`aarch64-linux-gnu-gcc` / `qemu-aarch64`、libcurl 8.5.0；基线 `bash scripts/smoke-test-dune` 实跑 `PASS=467 FAIL=0 SKIP=33`。
- `tools/emby-r146/compile_check_all.sh`：须在 WB 构建机实跑 28 补丁零 fuzz 应用与 46/46 交叉 flags 编译检查，回填真实 PASS 数字（不得以 SKIP 替代）。
- `tools/fastvfs-harness/build_and_run_builtin.sh`：须在 WB 构建机实跑并回填真实 `RESULT PASS/FAIL` 数字；增量 aarch64 交叉编译与真机验收由用户按回归矩阵执行。

## 5. 提交与推送

- 主提交：`8b2915fef4` `R248: beta95 日志复查一次性修复（补丁126/127、FilteredMovies 1.6.8、皮肤rc172、selftest v6.4、beta96）`（父提交 `4647548837`）。
- 推送：`git push origin coreelec-21-cpm` 成功，`github-dune:bike3097/dunehd-provision4k-firmware.git` 分支 `coreelec-21-cpm` 更新 `4647548837..8b2915fef4`，`PUSH_RC=0`。
- 本记录第 5 节由随后 docs 提交回填并推送同一分支，不改动代码与门禁文件。

## 6. R248 WB 审计加固

按代码审计结论做最小精确修复（版本仍 `1.0.1R1beta96`、内置补丁仍 28 个、门禁脚本版本/补丁数断言未改）：

| 编号 | 级别 | 修复位置 | 内容 |
| --- | --- | --- | --- |
| B1 | 阻断 | `kodi-127-r248-fastvfs-video-parallel-prefetch.patch` | 两个 `--- a/...` 行前补标准 `diff --git` 头（CurlBuffer.cpp / CurlBuffer.h），使 `tools/fastvfs-harness/gen_builtin_test_tree.py:82` 的 `overlay_existing_files()` 正确加载补丁；原 `--- a/`/`+++ b/` 行不动 |
| B2 | 阻断 | `tools/emby-r146/compile_check_all.sh` | 28 处补丁应用追加 `--no-backup-if-mismatch`，合法偏移（126 +1、127 +7）不再生成 `.orig` 误判 FAIL；保留 `patch -p1 --fuzz=0 --batch` 与 `REJ` 统计行不动 |
| I1 | 重要 | `kodi-127-r248-fastvfs-video-parallel-prefetch.patch` | 新增 hunk 将 `iso_direct_mode` 判据由 `m_is_iso` 扩到 `m_is_video`（并保留 `m_is_iso \|\| IsParallelPrefetchEligible()` 以维持小视频尾块预取），同步注释为「R211/R248 视频直取模式」，保留两条 `ISO direct-range` 日志字符串不变 |
| 改进 | 改进级 | `kodi-126-r248-skip-emby-thumb-probe.patch` | `StringUtils::StartsWith` → `StringUtils::StartsWithNoCase`，与 Emby VFS 判据一致 |

WB 构建机实测回填：
- `bash tools/emby-r146/compile_check_all.sh`：exit 0，真实 PASS（非 SKIP），28 补丁零 `.rej/.orig`、交叉 flags **46/46 通过**；
- `bash tools/fastvfs-harness/build_and_run_builtin.sh`：`RESULT PASS=84 FAIL=0`（R248 large.mkv 80MB 启用 `video parallel prefetch active`、`prefetch_ok>0 prefetch_fail=0`，`max_active=9`）；
- 增量构建：`scripts/image release` exit 0（约 12m35s）、`scripts/image mkimage` exit 0（约 1m18s），重编 kodi.bin / FilteredMovies 1.6.8 / skin.bluray rc172 / dune-features 1.0.12（selftest v6.4）；
- 构建后全量门禁：`smoke-test-dune` `PASS=475 FAIL=0 SKIP=29`、`lint.sh -v` `FAIL=0 SKIP=0`、`verify-kdk --strict` `errors=0 warnings=0 muted=0`、皮肤清理 PASS（media 158）、`skin_button_contract.py` PASS(78)、`skin_audit.py` 全部通过；
- 产物：`.tar` SHA256 `d2beddb3d29d6f6696f64332a1e3da549e4d0f50efeee4ad000effbbb9839a16`（273,428,480 字节）、`-Generic.img.gz` SHA256 `1bbb9355577491b98e9cb083942791b5d8cd49bf7160489adf610954de6c758c`（249,717,873 字节）；站点与对外更新日志已同步 beta96 / 自检 v6.4，详见 `docs/fix/BETA96_WB_BUILD_RECEIPT.md`。真机 8 项验收待用户按回归矩阵第 30 条执行。
