# WB 交接与构建回执：beta72 合入 R206（设置备份与恢复 + 启动前 pending 重放）

日期：2026-12-22  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉工具链、无 Kodi 正式构建树、无真机）  
源码提交：R206 源码提交（docs 提交在其后，以 `git log` 为准；上一笔为 `cba67344d7`）  
目标版本：`1.0.1R1beta72`（皮肤 `2.0.0~rc162`；`script.dune-control 1.0.12`；插件 `plugin.video.filteredmovies 1.6.7`；dune-selftest `v5.2`）  
关联：`docs/wb-followup-R205.md`、`docs/fix/R206_settings_backup_restore.md`、`docs/wb-followup-R205.md`（R205 文档已加 R206 取代说明）  
说明：本单为最新交接单。**皮肤由 rc161 升 rc162、dune-control 由 1.0.11 升 1.0.12**；Kodi 106 补丁与 `plugin.video.filteredmovies 1.6.7` 要求沿用 R203/R202（本轮未改）。R198–R205 其余验收项继续有效（包括 R205 的设置「直播电视」分类与底部导航槽位选择面板、R204 电视直播入口、R203 音乐会归类）。R206 新增 `dune-settings-restore.service`，必须在镜像构建/打包中实际安装并启用。

## 一、WB 需要做的事

1. 拉取 `coreelec-21-cpm` 最新 HEAD（含 R206 源码与 docs 提交）。
2. 确认 Kodi 补丁仍按序到 106；**R206 不改 Kodi 补丁**；已按 R203 编好 106 的 `kodi.bin` 可复用，否则 clean 重编 Kodi。
3. clean 重编 `skin.bluray` rc162 **和** `script.dune-control` 1.0.12（含新文件 `settings_backup.py` 与 systemd 单元 `dune-settings-restore.service`；`post_install` 会 `enable_service dune-settings-restore.service`）；`plugin.video.filteredmovies 1.6.7` 若已按 R202 编好可复用，否则 clean 重编；重新打包/重编 beta72（此前按 R205/rc161/1.0.11 编出的 beta72 必须重做）。
4. 安装树/镜像校验（`<root>` 为安装树或镜像挂载根，按构建机实际路径替换）：
   ```bash
   grep -n 'version="2.0.0~rc162"' <root>/usr/share/kodi/addons/skin.bluray/addon.xml
   grep -n 'version="1.0.12"' <root>/usr/share/kodi/addons/script.dune-control/addon.xml
   test -f <root>/usr/share/kodi/addons/script.dune-control/settings_backup.py
   test -f <root>/usr/lib/systemd/system/dune-settings-restore.service
   grep -n 'Before=kodi.service\|After=local-fs.target\|WantedBy=kodi.service\|ConditionPathExists=/storage/.dune-settings-restore/pending.zip' <root>/usr/lib/systemd/system/dune-settings-restore.service
   grep -n 'ExecStart=-/usr/bin/python3 /usr/share/kodi/addons/script.dune-control/settings_backup.py --apply-pending' <root>/usr/lib/systemd/system/dune-settings-restore.service
   ls -l <root>/etc/systemd/system/kodi.service.wants/ | grep dune-settings-restore.service   # 若镜像 rootfs 使用 /usr/etc 或以构建期 enable_service 落地为准，按实际位置确认
   grep -n 'RunScript(script.dune-control,backup)' <root>/usr/share/kodi/addons/skin.bluray/1080p/Settings.xml
   grep -n '!System.AddonIsEnabled(script.dune-control)\|Notification($LOCALIZE\[31047\],$LOCALIZE\[31631\],5000)' <root>/usr/share/kodi/addons/skin.bluray/1080p/Settings.xml
   grep -n 'msgctxt "#31630"\|msgctxt "#31631"' <root>/usr/share/kodi/addons/skin.bluray/language/resource.language.zh_cn/strings.po
   grep -n 'msgctxt "#30660"\|msgctxt "#30680"' <root>/usr/share/kodi/addons/script.dune-control/resources/language/resource.language.zh_cn/strings.po
   test ! -e <root>/usr/share/kodi/addons/script.dune-control/__pycache__
   ```
   关键：`dune-settings-restore.service` 必须在构建产物中被 `post_install` 启用（`kodi.service.wants/` 存在软链或等效 enable 结果）；若未启用，**运行期恢复立即生效，但重启后可能被 Kodi 退出写回覆盖**，本单不通过。
5. 构建后门禁（任一 FAIL 阻断发布；本次 lint-scope 已纳入 `settings_backup.py`）：
   ```bash
   bash tools/emby-r146/compile_check_all.sh
   DUNE_FM_TARBALL=<kodi-addon-filteredmovies-源码包.tar.gz> bash scripts/verify-addon-filteredmovies
   DUNE_FM_TARBALL=<kodi-addon-filteredmovies-源码包.tar.gz> bash scripts/smoke-test-dune
   bash scripts/lint.sh -v
   bash scripts/verify-kdk --strict
   python3 scripts/verify-skin-clean.py
   python3 scripts/skin_button_contract.py
   python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray
   ```
6. 真机升级（保留 `/storage/.kodi/userdata` 与已有 `/storage/.config/pppoe/pppoe.conf`、`/storage/.config/aipq/preset`、`/storage/.config/vxp/preset`、`/storage/.config/dovi5.conf`、`/storage/.config/dune-settings/`），重启后抓取：
   - `/storage/.kodi/temp/kodi.log`、`/storage/.kodi/temp/log/dune-control.log`、`/storage/.kodi/temp/log/dune-settings-restore.log`（若存在）
   - `journalctl -b -u dune-settings-restore.service -u kodi.service`
   - 若发现报错，同时提供 `systemctl status dune-settings-restore.service`、`ls -lZ /storage/backups/dune-settings /storage/.dune-settings-restore`（脱敏后回传）

## 二、真机验收

1. 版本：皮肤 `2.0.0~rc162`、`script.dune-control 1.0.12`；`systemctl is-enabled dune-settings-restore.service` 为 `enabled`。
2. 设置 → 系统：右列 6 项可完整显示/上下选择/返回；点击「备份与恢复」弹出原生菜单（`立即备份设置` / `从备份恢复设置`）。
3. 立即备份：
   - 首次点击先弹确认框，正文包含保存位置 `/storage/backups/dune-settings` 和敏感信息提醒；选「否」不产生任何文件。
   - 选「是」后弹出摘要（文件名、文件数量、大小、保存路径）并收到通知；`/storage/backups/dune-settings/` 权限 700、`dune-settings-*.zip` 权限 600；目录内只有新 zip 与 `.backup.lock`。
   - 用解压工具/SSH 检查 zip：含 `manifest.json` 与预期 12 类左右配置文件（以设备实际存在为准）：`guisettings.xml`、`sources.xml`、`favourites.xml`、`advancedsettings.xml`、`playercorefactory.xml`、`profiles.xml`（存在才打包）、`keymaps/**`、`addon_data/*/settings.xml`、`.config/pppoe/pppoe.conf`、`.config/aipq/preset`、`.config/vxp/preset`、`.config/dovi5.conf`、`.config/dune-settings/**`；**不含** `Database/*`、`Thumbnails/*`、`emby_session.json`、日志/缓存；manifest 的 size/sha256 与实际一致。
   - 备份日志（`dune-control.log`）只出现文件名/数量/大小，不出现设置正文、Emby/Web/宽带密码。
4. 选择恢复 + 启动前重放（本单核心）：
   - 在皮肤设置修改一个明显项（如底部导航槽位/背景设置，或切换皮肤主题），确认写入生效。
   - 备份步骤 3 的备份应早于本次修改：设置 → 系统 → 备份与恢复 → 从备份恢复设置 → 列表显示备份时间/大小 → 选刚才的备份 → 确认恢复；完成后显示恢复文件数与「恢复前自动快照」文件名，提示重启设备。
   - 立即检查：`/storage/backups/dune-settings/pre-restore-*.zip` 生成（内容为恢复前被改过的设置）；`/storage/.dune-settings-restore/pending.zip`（600）与 `pending.json` 存在；恢复的配置已写入磁盘。
   - **重启设备**（不是仅关闭 Kodi 窗口）：启动后 `dune-settings-restore.log` 出现 `applied files=N`；`/storage/.dune-settings-restore/pending.zip` 已被消费消失；`journalctl -b -u dune-settings-restore.service` 显示服务成功退出，且在 `kodi.service`/`kodi-config` 之前执行；重启后刚才修改的皮肤项已回到备份时状态，没有被 Kodi 退出写回覆盖（如被覆盖则本单不通过）。
   - 再次重启：无 pending，`dune-settings-restore.service` 被 Condition 跳过/不运行，不增加启动耗时。
   - 可选回滚：从备份列表选 `pre-restore-*.zip` 恢复并重启设备，恢复前修改项应重新出现。
5. 恢复取消/错误分支：
   - 恢复确认框选「否」：配置不变，不产生新快照/pending。
   - 在 `/storage/backups/dune-settings/` 放一个损坏的 `dune-settings-20990101-000000.zip`（例如文本文件改后缀）：列表可选，确认后提示「备份文件无效或格式不支持」，当前配置不变、Kodi 不崩溃；恢复完成后删除该坏文件。
   - 无备份时（临时清空备份目录或新设备）点击「从备份恢复设置」提示「暂无可用备份」，不崩溃。
6. 插件未启用兜底：在插件管理禁用 `script.dune-control` -> 返回 设置 → 系统 → 「备份与恢复」 -> 弹出通知「DuneHD 增强功能插件未启用」，确认键无死键；重新启用插件后入口恢复正常。
7. 媒体库/播放记录保护：恢复前后对比电影/剧集数量、某影片海报缩略图与播放进度，确认未被修改/删除；恢复后 `Database/` 与 `Thumbnails/` 文件 mtime/大小不变（备份不包含）。
8. Dune 配置生效：若设备配置了 PPPoE 或 AI PQ/VXP 档位，恢复后重启设备确认对应配置/状态读取正常；`/storage/.config/pppoe/pppoe.conf` 恢复后权限仍为 600。
9. 并发/重复点击：快速连续点击「备份与恢复」入口/备份操作，不产生脚本堆积；如弹出「已有备份或恢复操作正在进行」属预期，随后恢复可用。
10. R198–R205 回归：设置 → 直播电视 8 入口、底部导航 7 槽位选择面板、Emby 音乐会不入连续剧、ISO 播放、OSD/简介滚动等按上一版清单抽测。

## 三、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | R206 源码提交（docs 提交在其后；上一笔 `cba67344d7`） |
| 目标版本 / 皮肤 / 插件（开发侧已填） | 固件 `1.0.1R1beta72`；皮肤 `2.0.0~rc162`；`script.dune-control 1.0.12`；`plugin.video.filteredmovies 1.6.7`；dune-selftest `v5.2` |
| 本轮源文件变更（开发侧已填） | 皮肤：`Settings.xml` 系统列表新增「备份与恢复」入口（含 `script.dune-control` 禁用兜底通知）、双语 `strings.po` 新增 `#31630/#31631`、`addon.xml`/`changelog.txt`/`package.mk` 升 rc162；dune-control：新增 `settings_backup.py`（备份/恢复/校验/快照/回滚/pending 重放 CLI）、`system.d/dune-settings-restore.service`、`default.py` 接入 `backup` 命令与备份/恢复菜单、`menu_system` 新增入口、双语 `strings.po` 新增 `#30660–#30678/#30680`、`addon.xml`/`package.mk` 升 1.0.12 并安装/启用 service；`scripts/lint-scope.txt` 纳入新 Python 文件；`scripts/smoke-test-dune` 升版本断言 + 新增 30p 静态/模块/UI mock；`release-notes-1.0.1R1beta72`；R205 两份文档加取代说明；新增 R206 两份文档 |
| 开发侧本地门禁（已填） | XML 良构 PASS（Settings/皮肤 addon/dune-control addon）；`smoke-test-dune` PASS=314 FAIL=0 SKIP=113（R206：静态入口/strings/service/package + 备份恢复模块测试［权限 700/600、排除项、恢复、快照、sha256/格式/额外条目/路径穿越/目标符号链接、并发锁、保留 10/5、写失败回滚、pending 重放、CLI 启动路径、无效 pending 隔离］+ UI mock［系统菜单路由、main backup 命令、确认/取消、摘要、失败提示］全过；113 条镜像级因无产物 SKIP）；`lint.sh -v` FAIL=0 SKIP=1（Python 36 文件 + Shell + C + kdk 全过；aarch64 交叉 ASan 未装 SKIP）；`verify-kdk --strict` 0/0/0 PASS；`verify-skin-clean.py` PASS；`skin_button_contract.py` PASS 78；`skin_audit.py` 全过（xml 81/info 129/var 92/include 547/texture 468/po 273/localize 344［94 提示］/version 1/focus 203）；四个 `.po` `msgfmt --check` 通过；`compile_check_all.sh` 与真实交叉编译/真机本机未执行（无工具链/构建树/真机，不虚报） |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| 本轮是否 clean 重编 `skin.bluray` rc162 + `script.dune-control` 1.0.12；Kodi 106 / 插件 1.6.7 是否复用（WB 填） | |
| 安装树/镜像校验 rc162 / 1.0.12 / `settings_backup.py` / service / `dune-settings-restore.service` 已启用（`kodi.service.wants`）（WB 填） | |
| 镜像内 `Settings.xml` 备份入口与禁用兜底通知、`#31630/#31631`、`#30660–#30678/#30680` 校验（WB 填） | |
| `compile_check_all.sh` 结果（若重编 Kodi，尤其 `EmbyLibrary.cpp`）（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| `kodi.bin` 是否含 106 重编产物 / 时间戳 / ABI 门禁（WB 填） | |
| `smoke-test-dune`（镜像级）PASS/FAIL/SKIP（WB 填） | |
| `lint.sh -v` FAIL/SKIP（WB 填） | |
| `verify-kdk --strict` / `verify-skin-clean.py` / `skin_button_contract.py` / `skin_audit.py`（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| 真机设置 → 系统「备份与恢复」入口、菜单显示、确认框与取消（WB/用户填） | |
| 真机立即备份：备份路径/权限 700/600、zip 清单、含/不含项、sha256、日志不泄密（WB/用户填） | |
| 真机恢复：选择备份、预恢复快照、pending 落盘、重启设备后 pending 被消费且设置保持恢复值（无 Kodi 写回覆盖）（WB/用户填） | |
| 真机 `dune-settings-restore.service` enabled/启动顺序/日志 `applied files=N`/第二次启动跳过（WB/用户填） | |
| 真机恢复取消、损坏备份提示、暂无备份提示（WB/用户填） | |
| 真机禁用 `script.dune-control` 入口提示与恢复启用（WB/用户填） | |
| 真机媒体库/缩略图/播放记录未受影响、PPPoE 配置 600 与生效（WB/用户填） | |
| 并发/连点/长时间待机后重启回归（WB/用户填） | |
| R198–R205 回归结论（R203 音乐页音乐会入口仍作废）（WB 填） | |
| 站点/更新日志/selftest.txt SHA 同步结果（WB 填） | |
| 真机 R206 验收结论（WB/用户填） | |

## 四、限制说明（不虚报）

- 本机 VM 无 CoreELEC 交叉工具链、无正式 Kodi 构建目录、无 Kodi 进程/真机；**未编译打包、未真机验证 Dialog/焦点、未实际执行 systemd service 的启用与开机顺序、未验证 `/storage` 在真实设备上的挂载/权限**。
- `dune-settings-restore.service` 以现有 `kodi-cleanlogs.service` 同款 `WantedBy=kodi.service` + `enable_service` 方式安装；本机只验证了 unit 文本、package.mk 安装/启用调用与脚本 CLI mock。**WB 必须确认镜像构建后 `dune-settings-restore.service` 在 `kodi.service.wants` 中已启用**；未启用会导致重启回写风险。
- 备份 zip 未加密，含 `guisettings.xml`（Web 账号密码、Emby 配置等）与 `pppoe/pppoe.conf`（宽带密码）等敏感信息；文件/目录已限制 0600/0700，但请勿把 zip 放到共享目录或发送给他人。
- 备份在 Kodi 运行中直接读取配置文件，若备份时正好修改设置/写入 `guisettings.xml` 可能捕获到更新前或短暂竞态内容；建议在设置关闭稳定后执行备份。恢复前快照保存的是当时已落盘的配置文件。
- 恢复后立即写盘并同时留下 pending；重启设备时 `dune-settings-restore.service` 会在 `kodi-config` 之前再次应用 pending 并消费它，从而避免 Kodi 退出保存旧内存设置覆盖恢复结果；重启设备前若继续改设置，下次启动仍会以恢复包为准。
- 恢复只覆盖备份中存在的配置文件，不删除额外文件、不清理数据库/缩略图/缓存；`emby_session.json` 故意不备份，恢复后可能需重新登录 Emby。
- `dune-settings-restore.service` 失败不会阻断 Kodi 启动（`ExecStart` 前缀 `-` + Python CLI 始终返回 0）；失败详情写入 `/storage/.kodi/temp/log/dune-settings-restore.log`，无效 pending 会隔离到 `pending.failed.zip`；真机仍应检查日志无异常。