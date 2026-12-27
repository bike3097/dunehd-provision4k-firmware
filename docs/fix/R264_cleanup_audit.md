# R264 / beta109：死代码、死文件与绝对路径清理审计

- 日期：2026-12-27
- 基线：`1a6bfbd114`（R263 / beta108 记录回填后）
- 分支：`coreelec-21-cpm`
- 目标版本：`1.0.1R1beta109`（源码整理，未 WB 构建）
- 范围：自研插件/脚本/皮肤/系统工具、文档与门禁脚本；第三方上游源码保持只做边界检查。

## 一、清理原则

1. 仓库内引用统一为相对路径：仓库内部用 `.` 或仓库相对路径，主目录下的外部工具用 `~/...`，WB 构建机工作区用工作区相对路径；不再保留构建机主目录、工作区或 root 主目录的绝对路径。
2. 设备运行时路径保留绝对路径：`/storage`、`/sys`、`/proc`、`/dev`、`/usr`、`/etc`、`/tmp` 等是 Kodi/CoreELEC/Linux 运行时契约（如日志写白名单、锁文件、sysfs 节点），不能改成相对路径；可在业务模块内不再写死 `/tmp` 字面量，改用系统临时目录 API。
3. 第三方上游源码（如 nextpvr 的 Windows 脚本、snapserver 的 `/home/web_user`）不属于本项目硬编码清理范围，不改产品语义。

## 二、本轮修改

1. **临时路径公共化（dune-control）**
   - `state_store.py` 新增 `temp_dir()` 与 `temp_path(filename)`，统一从 `tempfile.gettempdir()` 取系统临时目录。
   - `emby_writeback.py` 默认锁路径由写死 `/tmp/dune-emby-writeback.lock` 改为 `state_store.temp_path("dune-emby-writeback.lock")`，仍支持 `DUNE_EMBY_LOCK_PATH` 覆盖。
   - `default.py` 播放控制锁目录由写死 `/tmp` 改为 `state_store.temp_dir()`，仍支持 `DUNE_CONTROL_LOCK_DIR` 覆盖；公共模块调用替代两处各自 import `tempfile`。
2. **绝对路径文档清理**
   - README、`docs/` 审计/交接文档、历史发布说明中的构建机绝对路径统一为仓库相对路径、`~/...` 或 WB 工作区相对路径（共规范化 69 个文档文件，另补齐 PATH 中冒号后的主目录路径）。
   - `docs/fix/R263_checks_push_log.md` 的临时审计工具路径改为临时目录相对表述。
3. **脚本临时文件清理**
   - `scripts/verify-addon-filteredmovies` 的 R199 审计日志由写死 `/tmp/fm-r199-audit.log` 改为使用脚本已创建的 `mktemp -d` 目录（`$TMPD/fm-r199-audit.log`），随 EXIT trap 自动清理。
4. **死代码与缓存清理**
   - `scripts/strm-probe.py` 的 `NoRedirect.redirect_request()` 未使用回调参数统一加 `_` 前缀，vulture 100% 未使用变量告警清零；行为不变。
   - 清理工作区 `.mypy_cache/`、`.ruff_cache/` 与全部 `__pycache__/` 目录；`.gitignore` 增加 `.mypy_cache/`、`.ruff_cache/` 忽略项，避免再次污染工作树。
   - 复扫确认无 `.orig/.rej/.bak` 残留；`sources/kodi-addon-filteredmovies/fm.tar.gz` 为测试输入保留；`tools/fixlecode.py`、`tools/mtstats.py`、`tools/RPi/*` 为上游构建工具保留；vulture 对 `scripts/pkgbuilder.py` 的 2 个未使用参数告警属于上游构建工具，不在本项目自研代码范围。
5. **版本与文档**：版本升至 `1.0.1R1beta109`，新增 `release-notes-1.0.1R1beta109`；`dune-control 1.0.17`、皮肤 `2.0.0~rc175`、`dune-features 1.0.14`、`dune-selftest v6.8` 版本不变。

## 三、发现与结论

- 自研 Python 代码经 vulture 100% 置信度复扫无未使用函数/类/变量告警（修复 strm-probe 后仅剩上游 `scripts/pkgbuilder.py` 参数）；pyflakes/pylint/mypy/ruff 门禁见 `docs/fix/R264_checks_push_log.md`。
- 自研源码与仓库文档中已无构建机主目录/工作区/root 绝对路径；`special://home/addons/...` 为 Kodi 专有 URI，不是主机路径。
- 设备运行时绝对路径未改动，`dune-selftest.sh` 白名单契约 `/storage /tmp /flash` 保持有效。
- 本轮为整理与路径规范化，不新增 UI/功能行为；beta108 与 beta109 均待 WB 合并构建并真机回归。
