# WB 交接单 R264 / beta109（死代码/死文件清理与绝对路径规范化）

- 固件：`1.0.1R1beta109`（源码已提交，未 WB 构建）
- 当前已发布镜像仍为 beta107；beta108（R263）与 beta109（R264）需由 WB 合并构建后一并真机验收。
- 本轮改动为代码整理、文档路径规范化与门禁同步，无新增 UI/功能行为；`dune-control` 仍为 1.0.17，皮肤 `2.0.0~rc175`，`dune-features 1.0.14`，`dune-selftest v6.8`。

## 需 WB 构建机执行

1. 拉取 `coreelec-21-cpm` 最新提交，确认 `projects/Amlogic-ce/devices/Amlogic-ng/options` 为 `DUNE_RELEASE_TAG="1.0.1R1beta109"`。
2. 执行：
   - `bash tools/emby-r146/compile_check_all.sh`：32 个 Kodi 补丁零 fuzz、47/47 真实交叉编译通过（含 R263 补丁 104 的 `BitstreamIoWriter.h` `<cstddef>` hunk）。
   - `bash scripts/lint.sh -v`：期望 FAIL=0 SKIP=0。
   - `bash scripts/audit-extra-scope.sh`：期望 FAIL=0，仅无 Ant 时 SKIP。
   - `bash scripts/smoke-test-dune`：期望 FAIL=0。
3. 重编受影响包：
   - `dune-control 1.0.17`：`state_store.py` 增加 `temp_dir()/temp_path()`，`default.py`/`emby_writeback.py` 锁路径改用公共临时路径（`package.mk` 安装清单无需新增文件）；
   - `kodi`：R263 补丁 104 头文件修复需在 beta108/beta109 合并构建时重编。
4. 核对镜像：`/etc/os-release` `VERSION="1.0.1R1beta109"`；`/etc/release-notes` 首行为 beta109；`/usr/share/kodi/addons/script.dune-control/state_store.py` 包含 `temp_dir`/`temp_path`；`/usr/lib/coreelec/smp-affinity.sh` 可执行且无 `SMP=` 死变量；`/usr/share/kodi/addons/script.dune-control/emby_writeback.py` 不写死 `/tmp` 锁路径。
5. 发布 beta109 产物并回填 WB 构建回执（参考 `BETA107_WB_BUILD_RECEIPT.md` 格式），更新 README 的“未 WB 构建”状态。

## 变更文件

- `packages/addons/script/dune-control/state_store.py`、`emby_writeback.py`、`default.py`
- `scripts/strm-probe.py`、`scripts/verify-addon-filteredmovies`、`scripts/smoke-test-dune`
- `.gitignore`、`README.md`、`docs/` 历史文档路径规范化、`docs/fix/R263_checks_push_log.md`
- 版本/文档：`options`、`release-notes-1.0.1R1beta109`、`docs/fix/R264_cleanup_audit.md`、`docs/wb-followup-R264.md`、`docs/fix/R264_checks_push_log.md`

## 真机验收

按 beta107 验收清单回归基础启动、WiFi/DHD（`dmesg` 无 `disagrees about version` / `WARNING: CPU`）、快进快退、截屏、续播按钮、DuneRemote 历史续播、硬件探测；`dune-selftest` v6.8 期望 `FAIL=0`、20s 全 PASS。本轮无新增用户可见行为，重点确认 `dune-control` 设置页播控命令、Emby 回写锁在系统临时目录（`/tmp`）正常创建和释放。

## 回滚

若 beta109 构建或真机回归异常，回滚到 `docs/fix/BETA107_WB_BUILD_RECEIPT.md` 对应提交并恢复 `DUNE_RELEASE_TAG="1.0.1R1beta107"`；用户数据目录 `/storage/.kodi/userdata`、`/storage/.config/dune-settings` 不清理、不迁移。
