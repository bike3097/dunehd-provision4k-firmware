# WB 交接单 R263 / beta108（全量代码审计与公共模块收口）

- 固件：`1.0.1R1beta108`（源码已提交，未 WB 构建）
- 当前已发布镜像仍为 beta107；beta108 改动均为代码审计修复与内部模块复用，无新功能、无版本号以外的用户可见行为变更。

## 需 WB 构建机执行

1. 拉取 `coreelec-21-cpm` 最新提交，确认 `projects/Amlogic-ce/devices/Amlogic-ng/options` 为 `DUNE_RELEASE_TAG="1.0.1R1beta108"`。
2. 干净解包/复用构建树，执行：
   - `bash tools/emby-r146/compile_check_all.sh`：32 个 Kodi 补丁零 fuzz、47/47 真实交叉编译通过（补丁 104 新增 `BitstreamIoWriter.h` 的 `<cstddef>` hunk，需重编 `kodi`）。
   - `bash scripts/lint.sh -v`：期望 FAIL=0 SKIP=0（含 aarch64 交叉 ASan+UBSan 8 组）。
   - `bash scripts/audit-extra-scope.sh`：期望 FAIL=0，仅 Ant 依赖缺失时 SKIP；WB 机器有 Ant 时执行 Ant `validate audit kdk lint`。
   - `bash scripts/smoke-test-dune`：期望 FAIL=0；构建产物存在后镜像级判据由 SKIP 转 PASS。
3. 重编受影响包：
   - `kodi`：补丁 104 头文件修复 + 其余 31 补丁保持；
   - `dune-control 1.0.17`：新增 `state_store.py`，`package.mk` 已加入安装清单；
   - 设备文件系统：`smp-affinity.sh` 清理死变量与管道遍历修复；
   - 皮肤 `skin.bluray 2.0.0~rc175`、`dune-features 1.0.14`、`dune-selftest v6.8` 无源码变化，按需增量复用。
4. 核对镜像：`/etc/os-release` `VERSION="1.0.1R1beta108"`；`/etc/release-notes` 首行为 beta108；`/usr/share/kodi/addons/script.dune-control/state_store.py` 存在；`/usr/lib/coreelec/smp-affinity.sh` 可执行且无 `SMP=` 死变量。
5. 发布 beta108 产物并回填 WB 构建回执（参考 `BETA107_WB_BUILD_RECEIPT.md` 格式），把 `README.md` 的“未 WB 构建”更新为“已 WB 增量编译构建发布”。

## 变更文件

- `packages/addons/script/dune-control/state_store.py`（新增公共状态存储模块）
- `packages/addons/script/dune-control/emby_rules.py`、`emby_writeback.py`、`live_assistant.py`、`player_memory.py`、`service.py`、`package.mk`
- `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/coreelec/smp-affinity.sh`
- `scripts/skin_button_contract.py`（复用 `scripts/skin_xml_expand.py`）
- `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-104-fix-dovi-rpu-writen-uint64.patch`
- `scripts/lint-scope.txt`、`scripts/smoke-test-dune`、`tools/dune-control-r207/test_p1.py`
- 版本/文档：`options`、`release-notes-1.0.1R1beta108`、`README.md`、`docs/fix/R263_code_audit.md`、`docs/wb-followup-R263.md`、`docs/fix/R263_checks_push_log.md`

## 真机验收

beta108 无新增真机行为，按 beta107 验收清单回归基础启动、WiFi/DHD（`dmesg` 无 `disagrees about version` / `WARNING: CPU`）、快进快退、截屏、续播按钮、DuneRemote 历史续播、硬件探测；`dune-selftest` v6.8 期望 `FAIL=0`、20s 全 PASS。

## 回滚

若 beta108 构建或真机回归异常，回滚本轮提交并恢复 `DUNE_RELEASE_TAG="1.0.1R1beta107"`；用户数据目录 `/storage/.kodi/userdata`、`/storage/.config/dune-settings` 不清理、不迁移。
