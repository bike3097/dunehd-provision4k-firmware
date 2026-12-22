# R208 P2 系统运维 / 主题扩展 / DuneRemote 配套 修复报告

日期：2026-12-22  
源码提交：`eca73a4e23`（R208 源码；docs 提交在其后）  
目标版本：固件 `1.0.1R1beta72`、皮肤 `2.0.0~rc164`、`script.dune-control 1.0.14`、DuneRemote `1.3.8 (20)`  
关联：`docs/fix/R207_p1_live_emby_writeback_ui.md`、`docs/wb-followup-R207.md`、`docs/wb-followup-R208.md`

## 一、结论

P2 阶段“本机可离线验证子集”已全部实现并通过 P0–P3 审计与全量门禁复测；依赖 CoreELEC 交叉编译、真机环境或 WB 构建树的能力已列成可执行交接项写入 `docs/wb-followup-R208.md`。本轮不虚报编译与真机结果。

| P2 范围 | 交付结果 |
|---|---|
| 系统运维与诊断 | `dune-control 1.0.14` 新增 `ops_tools.py` 与「系统运维与诊断」菜单：脱敏诊断包导出（日志/自检/系统/FastVFS/存储摘要，明确排除 `emby_session.json`、备份、凭据）、FastVFS 命中率统计与重启 Kodi 释放内存 LRU、存储/USB SMART 概览、直播录像空间查看与受控删除、SMB/NFS systemd 挂载向导与读写测速、仅清皮肤设置（`dune-skin-reset.service` 在 Kodi 启动前消费 pending 标记） |
| 可观测与设置入口 | 皮肤设置 → 系统新增「系统运维与诊断」#31871；插件未启用时通知兜底 #31631 |
| 主题扩展 | 新增「典雅银」「中国红」主题包及 6 张配套纹理，覆盖 31 个主题变量；默认 OPPO 布局与黑金/蓝光主题保持不变 |
| DuneRemote 配套（1.3.8/20） | 新增远程截屏（`Input.ExecuteAction: screenshot`）、应用内日志查看（`LogReader` 每次最多读取 128KB）、直播 EPG 预约/取消录制（PVR 频道/节目单/定时器，独立 `PvrGuideDialog`），补全中英文字符串与单元测试 |
| 门禁与文档 | 版本号统一到 `1.0.14`/`rc164`；`smoke-test-dune` 增补 R208 断言段并修正 R206 版本/菜单末尾断言；`lint-scope.txt` 登记新模块与测试；新增 `tools/dune-control-r208/test_p2.py`；完成 R208 报告与 WB 回执 |

## 二、P0–P3 代码审计（含前几轮改动回归）

| 级别 | 审计范围 | 发现与处理 | 状态 |
|---|---|---|---|
| P0 安全/数据损坏 | `ops_tools.py` 路径与权限边界：诊断包、挂载凭据、录像删除、皮肤重置、脱敏 | 确认 `delete_recording` 拒绝符号链接、目录外路径和非录像后缀；诊断包不打包 `emby_session.json`/备份/凭据并对日志脱敏；挂载名称/主机/共享/凭据做控制字符与格式校验，凭据文件 0600、诊断包 0600、原子替换；皮肤重置先备份再写 pending，且拒绝删除符号链接 settings | 未发现 P0，通过 |
| P1 功能缺陷 | `apply_mount` 失败路径；`ops_tools` 自检超时；DuneRemote 截屏/PVR/日志查看 | 审计发现 `apply_mount` 在 `systemctl enable/restart` 失败时会遗留半成品 unit 与明文凭据（且可能覆盖原有有效 unit）；已改为保存旧内容、失败时 `disable --now` + `daemon-reload` 并恢复旧 unit/凭据或删除新建文件，`test_p2.py` 增加“失败必须回滚 unit 与凭据”断言。DuneRemote 7 项新增单测与既有单测全过 | 已修复并复测 |
| P2 可靠性/门禁 | 固件冒烟测试、皮肤/插件门禁、DuneRemote detekt/lint | 修复追加 ops 菜单后 R206 冒烟断言“备份入口必须在最后一项”导致的误报（改为校验最后一项为 #30758 且列表包含 #30660）；R208 断言 `addon.xml` script 扩展点与皮肤主题设置语法修正；小纹理文件大小阈值按实际 310–1886 字节修正；测试文件 `test_p2.py` 纳入 flake8/pylint/black 范围 | 已修复并复测 |
| P3 清理/规范 | Python 静态检查、未使用常量、脚本版本硬编码 | `default.py` `_ops_mounts_report` 删除未使用的 `ops` 参数；`test_p2.py` 修复 E402/E731/pylint 未使用 `kwargs` 并 black 格式化；`SELFTEST_TIMEOUT=30` 从死常量改为真正传入 `_run_selftest_if_present` 的 `_run(timeout=...)`，与 `_run` 默认 45s 区分 | 已修复并通过 lint |

历史回归说明：R198–R207 的 FilteredMovies、Emby 归类、直播助手、Emby 回写、播放器记忆、界面一致性门禁在本轮 `smoke-test-dune`、`lint.sh`、皮肤审计与按钮契约中全部复跑通过；本轮未改动 R207 的 Kodi C++ 补丁与 FilteredMovies 补丁，无需重编 C++ 验证。

## 三、改动明细

### 1. `script.dune-control 1.0.14`

- 新增 `ops_tools.py`（纯标准库）：
  - 诊断：`redact_text`、`export_diagnostics`（`/storage/dune-diagnostics/dune-diagnostics-YYYYmmdd-HHMMSS.zip`，0600 原子写入；包含 `kodi.log`/`kodi.old.log`、`dune-control.log(.1-.3)`、最新或新跑自检、`system-info.txt`、`fastvfs-report.txt`、`manifest.json`；排除 `emby_session.json`、设置备份、凭据）。
  - FastVFS：`parse_fastvfs_config`、`parse_fastvfs_summaries`、`fastvfs_stats`、`format_fastvfs_report`；`kodi_restart_argv`/`restart_kodi` 延迟 1 秒 `systemctl restart kodi`。
  - 存储：`disk_snapshot`/`format_disk_report`（warn 80%/5GiB、critical 90%/2GiB）；`usb_storage_snapshot`（`/sys/block` `sd*`/`mmcblk*`、容量/型号/挂载点/`smartctl -H` 健康，测试可注入 `smart_runner`）；`recordings_snapshot`/`format_recordings_report`/`delete_recording`（仅录像目录内普通录像后缀）。
  - 网络挂载：`MountSpec`、`validate_mount_spec`、`render_mount_unit`、`apply_mount`、`list_mounts`、`remove_mount`、`speed_test`；生成 `/storage/.config/system.d/storage-mounts-<name>.mount`，SMB 凭据 0600；失败自动回滚。
  - 仅清皮肤设置：`schedule_skin_reset`（备份到 `/storage/backups/dune-settings/skin-settings-<ts>.xml` 0600 并写 `/storage/.dune-skin-reset.pending`）、`apply_pending_skin_reset`、CLI `--apply-skin-reset [--storage-root DIR]`。
- 新增 `system.d/dune-skin-reset.service`：`Before=kodi.service`、`ConditionPathExists=/storage/.dune-skin-reset.pending`、`ExecStart=-/usr/bin/python3 .../ops_tools.py --apply-skin-reset --storage-root /storage`、`WantedBy=kodi.service`。
- `default.py`：新增 `OPS_COMMAND = "ops"`、`menu_ops()` 及诊断导出/FastVFS/存储/USB/录像/挂载/仅清皮肤子菜单；`menu_system()` 追加 #30758；`main()` 分派 `ops`。
- `package.mk`：版本 `1.0.14`，安装 `ops_tools.py` 与 `dune-skin-reset.service`，`post_install` 启用 `dune-skin-reset.service`。
- `addon.xml`：版本 `1.0.14`，双语 changelog 增加 1.0.14。
- 双语 `strings.po`：新增 #30758–#30803 使用到的条目；`msgfmt --check` 通过。

### 2. 皮肤 `skin.bluray 2.0.0~rc164`

- `Settings.xml`：系统分类 list 53 追加 `$LOCALIZE[31871]` → `RunScript(script.dune-control,ops)`，带插件未启用兜底通知。
- `SkinSettings.xml`：主题列表新增「典雅银」(`ui.theme=2,bg_style=1,menu.bg_theme=none,nav.style=2`) 与「中国红」(`ui.theme=3,bg_style=3,menu.bg_theme=none,nav.style=3`)。
- `Variables.xml`：31 个 Theme/Nav/Backdrop 等变量增加 `ui.theme=2/3` 分支，新增分支均位于无条件默认 `<value>` 之前；更新主题名称、菜单背景、遮罩、导航焦点颜色/文字变量。
- 新增纹理：`setup_bg_silver.png`、`menu_silver.png`、`nav_bar_bg_silver.png`、`setup_bg_red.png`、`menu_red.png`、`nav_bar_bg_red.png`。
- 双语 `strings.po`：新增 #31871；`files/addon.xml` 版本 `2.0.0~rc164` 且 news ≤1500；`changelog.txt`、`package.mk` 同步 rc164。

### 3. DuneRemote `1.3.8 (20)`

- 截屏：`KodiJsonRpcClient.takeScreenshot`、`RemoteRepository`/`KodiRemoteRepository` 转发、`RemoteViewModel.takeScreenshot`（受 `actionMutex` 串行保护）、`MonitorPage.ScreenshotCard`、`RemoteScreen`/`MainActivity` 绑定、双语字符串。
- 日志查看：新增 `core/LogReader.kt`（合并 `dune.old.log`/`dune.log` 等末尾，最多 128KB，避免整文件读入）；新增 `ui/remote/LogViewerDialog.kt`；`SettingsPage` 新增「查看运行日志」行（先 flush 再读取）。
- PVR 预约：新增 `data/model/PvrModels.kt`（频道/节目/定时器解析、`formatTime`、`PvrUiAction`）；JSON-RPC 增加 `fetchPvrChannels`/`fetchPvrBroadcasts`/`fetchPvrTimers`/`addPvrTimer`/`deletePvrTimer`；`RemoteViewModel` 新增 PVR 状态与动作（共用 `actionMutex`，变更后刷新）；新增 `ui/remote/PvrGuideDialog.kt`（频道 chips、节目单预约/已预约、已预约录制取消、刷新/关闭/错误态）；`SettingsPage`/`RemoteScreen`/`MainActivity` 接入；中英文案与 `build.gradle.kts` 版本 `1.3.8/20`。
- 测试：新增 `LogReaderTest`（3 项）与 `PvrAndScreenshotTest`（4 项）；`FakeDependencies` 增加截屏/失败 PVR 模拟。

### 4. 门禁与发布说明

- `tools/dune-control-r208/test_p2.py`（11 项）：脱敏、FastVFS 解析/报告/重启 dry-run、磁盘/USB/SMART mock、录像删除边界、挂载校验/渲染/应用/列表/删除/失败回滚、测速清理、皮肤重置备份与 pending、诊断包脱敏与排除项。
- `scripts/smoke-test-dune`：全量版本字符串升至 `1.0.14`/`rc164`；新增 30r R208 段，校验 ops 单测、插件文件/服务/PO、主题条目/变量/纹理、设置入口与发布说明；修正 R206/R208 自身的旧断言。
- `scripts/lint-scope.txt`：登记 `ops_tools.py`、`tools/dune-control-r208/test_p2.py`。
- `release-notes-1.0.1R1beta72`：追加 R208 说明。
- DuneRemote `README.md` 等说明如仍标注旧版本号，需后续同步（本轮已完成代码与构建产物验证，不含文档站发布）。

## 四、本机审计与门禁结果（提交前实际复跑）

| 门禁 | 结果 |
|---|---|
| `python3 tools/dune-control-r208/test_p2.py` | PASS：11 tests OK（含失败回滚断言） |
| `bash scripts/lint.sh -v` | PASS：FAIL=0 SKIP=1（Python py_compile/pyflakes/flake8/pylint/black/mypy、Shell、C、kdk 全过；aarch64 交叉 ASan 未装 SKIP） |
| `bash scripts/verify-kdk --strict` | PASS：errors=0 warnings=0 muted=0 |
| `skin_audit.py` | 全部通过：xml 81 / info 129 / var 92 / include 568 / texture 485 / po 282 / localize 352(94) / version 1 / focus 203 |
| `python3 scripts/verify-skin-clean.py` | PASS：include 58/variable 无死项/media 117/透明误用 0/公用类收口/版本一致等 |
| `python3 scripts/skin_button_contract.py` | PASS：78 checks |
| `bash scripts/smoke-test-dune` | PASS=316 FAIL=0 SKIP=113（113 条镜像级判据因无构建产物/工具链 SKIP） |
| DuneRemote `./gradlew --offline --no-daemon :app:testDebugUnitTest` | BUILD SUCCESSFUL（新增/既有全部单测通过） |
| DuneRemote `./gradlew --offline --no-daemon :app:detekt --rerun-tasks :app:lintDebug` | BUILD SUCCESSFUL |
| DuneRemote `:app:assembleDebug` / `:app:assembleRelease` | BUILD SUCCESSFUL；`app/build/outputs/apk/debug/app-debug.apk`（15,958,987 字节）、`app/build/outputs/apk/release/app-release.apk`（2,287,436 字节，SHA-256 `639c92488153ff1bda53dfe5f7dd3b55b2a69c53710ee58f48dc391dae6174db`，并已复制为 `DuneRemote/apk/DuneRemote-v1.3.8.apk`）；单元测试 70/70 PASS |

## 五、文件清单

- 新增：`packages/addons/script/dune-control/ops_tools.py`、`system.d/dune-skin-reset.service`
- 修改：`packages/addons/script/dune-control/{default.py,addon.xml,package.mk}`、双语 `resources/language/.../strings.po`
- 修改：`packages/mediacenter/kodi-theme-bluray/files/1080p/{Settings.xml,SkinSettings.xml,Variables.xml}`、`files/{addon.xml,changelog.txt}`、双语 `files/language/.../strings.po`、`package.mk`
- 新增：皮肤 `files/media/{setup_bg_silver,menu_silver,nav_bar_bg_silver,setup_bg_red,menu_red,nav_bar_bg_red}.png`
- 修改：`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`、`scripts/{lint-scope.txt,smoke-test-dune}`
- 新增：`tools/dune-control-r208/test_p2.py`
- 文档：`docs/fix/R208_p2_ops_theme_duneremote.md`、`docs/wb-followup-R208.md`
- DuneRemote（独立工作目录、非 git 仓库）：`app/build.gradle.kts`、`MainActivity.kt`、`core/LogReader.kt`、`data/model/PvrModels.kt`、`data/remote/{KodiJsonRpcClient.kt,KodiRemoteRepository.kt}`、`domain/repository/RemoteRepository.kt`、`ui/remote/{LogViewerDialog.kt,PvrGuideDialog.kt,MonitorPage.kt,RemoteScreen.kt,RemoteUiState.kt,RemoteViewModel.kt,SettingsPage.kt}`、双语 `res/values*/strings.xml`、新增测试与 `FakeDependencies.kt`

## 六、仍需 WB / 真机闭环

1. WB 拉取 `coreelec-21-cpm` 最新 HEAD（R208 源码提交及随后 docs 提交），clean 重编 `script.dune-control 1.0.14`、`skin.bluray rc164`，打包 `beta72`；确认 `dune-skin-reset.service` 在镜像中安装并被 `enable_service` 启用。
2. 真机验证诊断包导出/脱敏与排除项、FastVFS 统计与重启清缓存、SMB/NFS 挂载（需 `mount.cifs`/`mount.nfs`）与测速、USB SMART（需 `smartctl`）、录像删除边界、仅清皮肤设置 pending 生效与备份恢复。
3. 真机验证「典雅银」「中国红」主题在各窗口的配色、焦点可读性、海报墙/设置/OSD 对比度与性能（新纹理为离线生成，未在真机目视确认）。
4. DuneRemote 1.3.8 真机验证：Kodi 需开启 JSON-RPC HTTP 与 PVR；验证截屏、日志查看文件路径、PVR 频道组 `alltv`、预约/取消录制、错误态与权限；APK 签名与发布渠道由 WB/发布侧完成。
5. 剩余 P2 差异化项需 WB 源码/平台确认后实施：OTA/更新说明（CoreELEC-settings 模块边界）、保留影库配置的恢复出厂、HDMI-CEC、休眠定时、家长锁/儿童模式、FilteredMovies 海报墙密度、DuneRemote 字幕文件推送与全键盘输入。
6. 本机无交叉工具链、完整 Kodi 构建树与真机：未执行镜像构建/真机运行；113 条镜像级 smoke 判据为 SKIP。