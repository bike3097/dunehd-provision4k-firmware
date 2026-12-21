# R206 设置备份与恢复 修复报告

日期：2026-12-22  
目标版本：固件 `1.0.1R1beta72`、皮肤 `2.0.0~rc162`、`script.dune-control 1.0.12`、`plugin.video.filteredmovies 1.6.7`（不变）、dune-selftest `v5.2`  
关联：`docs/fix/R205_live_tv_settings_slot_picker.md`、`docs/wb-followup-R205.md`、`docs/wb-followup-R206.md`

## 一、结论

按上一轮建议完成 P0 #4「设置备份/恢复」，入口放在 **设置 → 系统 → 备份与恢复**，也可从 `DuneHD 增强功能 → 系统 → 设置备份与恢复` 打开。功能覆盖：

| 能力 | 实现 |
|---|---|
| 一键备份 | 备份到 `/storage/backups/dune-settings/dune-settings-YYYYMMDD-HHMMSS.zip`；备份前确认提示包含敏感信息与保存路径；完成后弹窗显示文件名、文件数、大小、保存路径 |
| 选择恢复 | 列出备份目录中常规备份与恢复前自动快照（倒序，带时间/大小/「恢复前自动快照」标记）；选择并二次确认后恢复；恢复完成提示重启设备 |
| 备份范围 | Kodi 顶层配置（`guisettings.xml`/`sources.xml`/`favourites.xml`/`advancedsettings.xml`/`playercorefactory.xml`/`profiles.xml`）；`keymaps/**`；`addon_data/*/settings.xml`；`/storage/.config/{pppoe/pppoe.conf,aipq/preset,vxp/preset,dovi5.conf,dune-settings/**}` |
| 明确不备份 | `Database/`（媒体库）、`Thumbnails/`、`emby_session.json`、日志/缓存、演示/媒体文件；恢复不删除备份外的现有文件（只覆盖备份中列出的设置文件） |
| 安全与一致性 | 备份目录 `0700`、zip `0600`；zip 内含 `manifest.json`（format/version/created/app_version/kodi_version/文件 size+sha256+mode）；恢复前校验格式版本、清单完整性、sha256、大小上限（400 文件 / 单文件 4MB / 总 16MB / manifest 1MB）、拒绝加密 zip/符号链接条目/重复条目/未列入文件/路径穿越/白名单外目标/目标符号链接 |
| 恢复安全 | 恢复前自动生成 `pre-restore-YYYYMMDD-HHMMSS.zip` 快照；写入用临时文件 + fsync + `os.replace`，中途失败回滚已写文件；跨进程 `flock` 防并发；常规备份保留最新 10 份、自动快照保留最新 5 份 |
| 防 Kodi 退出覆盖 | 恢复时除立即写入外，同时把已校验恢复包写入 `/storage/.dune-settings-restore/pending.zip`（`0600`）与 `pending.json`；新增 systemd 单元 `dune-settings-restore.service`（`After=local-fs.target`、`Before=kodi.service`、`WantedBy=kodi.service`），有 pending 时在 Kodi 启动/自愈前再次原子应用并消费 pending；无 pending 由 `ConditionPathExists` 跳过；无效 pending 隔离为 `pending.failed.zip` 并写启动日志 `/storage/.kodi/temp/log/dune-settings-restore.log`，不阻断 Kodi 启动 |
| 插件未启用兜底 | 设置 → 系统「备份与恢复」在 `script.dune-control` 禁用时弹出 `Notification(设置菜单, DuneHD 增强功能插件未启用, 5000)`，确认键不会死键 |

## 二、改动明细

### 皮肤 `skin.bluray`（`2.0.0~rc161` → `2.0.0~rc162`）

- `packages/mediacenter/kodi-theme-bluray/files/1080p/Settings.xml`
  - 「系统」右列 `list id=53` 新增第 6 项「备份与恢复」（`$LOCALIZE[31630]`）：
    - `System.AddonIsEnabled(script.dune-control)` → `RunScript(script.dune-control,backup)`；
    - 未启用 → `Notification($LOCALIZE[31047],$LOCALIZE[31631],5000)`。
  - 列表高度 760px，6 项 × 88px 可完整显示，不改现有布局/焦点/返回链。
- 双语 `strings.po` 新增 `#31630 备份与恢复 / Backup & restore`、`#31631 DuneHD 增强功能插件未启用 / DuneHD Enhancements add-on is not enabled`。
- `files/addon.xml`、`files/changelog.txt`、`package.mk`：皮肤升 `2.0.0~rc162`，news 顶部追加 rc162 条目（news 总长 1494 ≤1500）。

### 插件 `script.dune-control`（`1.0.11` → `1.0.12`）

- 新增 `packages/addons/script/dune-control/settings_backup.py`（纯标准库，无 Kodi 依赖）：
  - `SettingsBackup` 类：`create_backup()`、`list_backups()`、`restore_backup()`、`apply_pending_restore()`。
  - 备份收集跳过符号链接与非普通文件；按原始权限写入 manifest（`mode`）。
  - 恢复校验按白名单映射目标：
    - `files/userdata/<顶层配置>` 或 `files/userdata/keymaps/**` 或 `files/userdata/addon_data/<id>/settings.xml` → `userdata/`；
    - `files/config/{pppoe/pppoe.conf,aipq/preset,vxp/preset,dovi5.conf}` 或 `files/config/dune-settings/**` → `.config/`；
    - 其它路径/含 `..`/绝对路径/反斜杠/符号链接目标一律拒绝。
  - 备份 zip 原子落盘（临时文件 + fsync + chmod 0600 + `os.replace` + 目录 fsync）；`list_backups()` 兼容常规备份与预恢复快照。
  - 恢复写入：先创建 `pre-restore` 快照 → 写入 pending → 捕获原内容并逐项原子写入，任意失败回滚并清理 pending。
  - `apply_pending_restore()`：启动前校验并应用 `pending.zip`，成功后清理 `pending.zip`/`pending.json`；失败隔离为 `pending.failed.zip` 并清理标记。
  - 命令行入口：`/usr/bin/python3 .../settings_backup.py --apply-pending [--storage-root DIR] [--pending-dir DIR]`，写恢复日志（只记文件数/错误码，不记配置内容），异常返回码仍为 0，保证不阻断 Kodi 启动。
- `default.py`
  - 新增 `BACKUP_COMMAND = "backup"`；`main()` 在非交互命令分发处处理 `backup`，弹出备份/恢复菜单。
  - 新增 `menu_backup()`、`_backup_now()`、`_restore_from_backup()`、`_backup_manager()`、`_backup_versions()`、`_format_size()`、`_backup_err_text()`。
  - 备份流程：确认对话框 → `create_backup(app_version, kodi_version)` → 摘要 textviewer + 通知；恢复流程：备份列表 select → 确认 → `restore_backup()` → 完成 textviewer + 通知；取消不修改；错误按错误码映射多语言提示。
  - `menu_system()` 末尾新增「设置备份与恢复」，index 6 路由到 `menu_backup()`（PPPoE 仍为 index 5，兼容旧路径/旧测试）。
  - 仅记录 `BACKUP` 日志事件（文件名/数量/大小/错误码），不输出配置内容/密码。
- 双语 `resources/language/.../strings.po` 新增 `#30660–#30678` 与 `#30680`（共 20 条）。
- `system.d/dune-settings-restore.service`：新 systemd 单元，`ConditionPathExists=/storage/.dune-settings-restore/pending.zip`，`ExecStart=-/usr/bin/python3 /usr/share/kodi/addons/script.dune-control/settings_backup.py --apply-pending`，`TimeoutStartSec=60`，`WantedBy=kodi.service`。
- `package.mk`：`PKG_VERSION=1.0.12`；安装 `settings_backup.py` 与 systemd 单元；新增 `post_install() { enable_service dune-settings-restore.service; }`。
- `addon.xml`：版本/changelog 升 1.0.12（中英 changelog 顶部新增 R206 说明，含 `&amp;` XML 转义）。

### 门禁、发布说明与文档

- `scripts/smoke-test-dune`
  - 版本期望/负向夹具更新：皮肤 `2.0.0~rc162`、`script.dune-control 1.0.12`；旧 R78/R124/R132/R156/R186/R205 mock 兼容（lazy import 避免旧 mock 不受影响）。
  - 新增 30p R206：静态校验设置入口/条件兜底/皮肤与 dune-control 新字符串占位符/版本/`package.mk`/systemd 单元；模块级测试覆盖备份收集/排除项/权限/恢复/预恢复快照/篡改 sha256/格式版本/额外条目/路径穿越/目标符号链接/跨进程锁/保留策略/写失败回滚/pending 重放/CLI 启动路径/无效 pending 隔离；UI mock 覆盖系统菜单 index 6、`main backup` 命令、确认取消、备份摘要、恢复列表/确认/取消、无备份、无文件错误提示、pending 落盘。
- `scripts/lint-scope.txt`：新增 `py: packages/addons/script/dune-control/settings_backup.py`，纳入 Python 全量静态检查。
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`：版本标题更新 rc162/1.0.12；周期 R192–R206；新增 R206 说明；WB 清单补 `docs/wb-followup-R206.md`；重编对象更新。
- `docs/fix/R205_live_tv_settings_slot_picker.md`、`docs/wb-followup-R205.md`：顶部加 R206 取代说明。
- 新增：`docs/fix/R206_settings_backup_restore.md`、`docs/wb-followup-R206.md`。

## 三、本机门禁结果（实际复跑）

| 门禁 | 结果 |
|---|---|
| XML 解析 | PASS：`Settings.xml`、皮肤 `addon.xml`、dune-control `addon.xml` 全部良构；systemd unit 为 INI 文本 |
| `bash scripts/smoke-test-dune` | PASS=314 FAIL=0 SKIP=113（含新增 30p R206 静态 + 模块 + UI mock 全部通过；113 条镜像级判据因无构建镜像 SKIP） |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1（Python 36 文件 py_compile/pyflakes/flake8/pylint/black/mypy 全过；Shell/C/kdk 全过；aarch64 交叉 ASan 未装 SKIP） |
| `bash scripts/verify-kdk --strict` | PASS：errors=0 warnings=0 muted=0 |
| `python3 scripts/verify-skin-clean.py` | PASS（include 56、variable 无死项、media 111、透明误用 0、版本一致） |
| `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过：xml 81 / info 129 / var 92 / include 547 / texture 468 / po 273 / localize 344（94 条已确认提示）/ version 1 / focus 203 |
| PO 校验 | PASS：皮肤与 dune-control 四个 `.po` `msgfmt --check` 通过（皮肤 273 条、dune-control 100 条，ID 无重复） |

## 四、文件清单

- `packages/addons/script/dune-control/settings_backup.py`（新增）
- `packages/addons/script/dune-control/system.d/dune-settings-restore.service`（新增）
- `packages/addons/script/dune-control/default.py`
- `packages/addons/script/dune-control/addon.xml`
- `packages/addons/script/dune-control/package.mk`
- `packages/addons/script/dune-control/resources/language/resource.language.zh_cn/strings.po`
- `packages/addons/script/dune-control/resources/language/resource.language.en_gb/strings.po`
- `packages/mediacenter/kodi-theme-bluray/files/1080p/Settings.xml`
- `packages/mediacenter/kodi-theme-bluray/files/language/resource.language.zh_cn/strings.po`
- `packages/mediacenter/kodi-theme-bluray/files/language/resource.language.en_gb/strings.po`
- `packages/mediacenter/kodi-theme-bluray/files/addon.xml`
- `packages/mediacenter/kodi-theme-bluray/files/changelog.txt`
- `packages/mediacenter/kodi-theme-bluray/package.mk`
- `scripts/smoke-test-dune`
- `scripts/lint-scope.txt`
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`
- `docs/fix/R205_live_tv_settings_slot_picker.md`、`docs/wb-followup-R205.md`（仅加取代说明）
- 文档：`docs/fix/R206_settings_backup_restore.md`、`docs/wb-followup-R206.md`

## 五、操作路径与安全提醒

- 入口：**设置 → 系统 → 备份与恢复**；或 **插件 → 我的插件 → 程序插件 → DuneHD 增强功能 → 系统 → 设置备份与恢复**。
- 备份目录：`/storage/backups/dune-settings/`；恢复前快照同目录 `pre-restore-*.zip`；启动前待应用包：`/storage/.dune-settings-restore/`；启动恢复日志：`/storage/.kodi/temp/log/dune-settings-restore.log`。
- 备份包含 `guisettings.xml`（含 Web 服务账号密码、Emby 配置等）、`pppoe/pppoe.conf`（宽带账号密码）、插件设置等敏感信息：目录 0700、zip 0600，**不要把备份 zip 发给他人或放到公共目录**。
- 恢复会覆盖配置但不动媒体库/缩略图/播放历史；恢复后请**重启设备**，启动前 `dune-settings-restore.service` 会在 `kodi-config` 之前再次应用 pending，避免 Kodi 退出时把运行期旧设置写回覆盖恢复结果；该服务由 `WantedBy=kodi.service` 启用，无 pending 时立刻跳过。
- 限制：本机无 CoreELEC 交叉工具链/构建树/真机，**未实际编译打包、未执行 systemd 服务开机/重启流程、未真机验证遥控焦点与原生对话框外观**；service 安装/启用、`kodi.service` 下的执行顺序、`/storage/.dune-settings-restore` 和 `/storage/backups/dune-settings` 权限需 WB 与真机按 `docs/wb-followup-R206.md` 验证。若 `dune-settings-restore.service` 因镜像构建方式未启用，运行期立即恢复仍生效，但重启后可能被 Kodi 退出写回覆盖，因此该项为必验项。