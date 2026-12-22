# WB 交接与构建回执：beta72 合入 R208（P2 系统运维 / 主题扩展 / DuneRemote 1.3.8）

日期：2026-12-22  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉工具链、无完整 CoreELEC 构建树、无真机、无 Kodi 进程）  
源码提交：`eca73a4e23`（R208 源码；docs 提交在其后，以 `git log` 为准；上一笔 R207 docs `0d1377003a`）  
目标版本：`1.0.1R1beta72`（皮肤 `2.0.0~rc164`；`script.dune-control 1.0.14`；DuneRemote `1.3.8 (20)`）  
前置：R207 源码提交（`b1e5f268fc`）与 docs 提交已在 `origin/coreelec-21-cpm`；R207 的 Kodi 补丁 `101.50 → 107`、FilteredMovies 补丁 `0007` 继续有效，R208 未新增 Kodi C++ 补丁，也未改 FilteredMovies。  
关联：`docs/fix/R208_p2_ops_theme_duneremote.md`、`docs/wb-followup-R207.md`、`docs/fix/R207_p1_live_emby_writeback_ui.md`  
说明：本单为最新交接单。**皮肤 rc163 → rc164、dune-control 1.0.13 → 1.0.14、DuneRemote 1.3.7/19 → 1.3.8/20**。R198–R207 的验收项继续有效（尤其 R207 的 Kodi 107、FilteredMovies 0007、`dune-emby-writeback.timer`、R206 `dune-settings-restore.service`）。本轮新增 `dune-skin-reset.service`，必须在镜像中安装并被 `enable_service` 启用；DuneRemote APK 需按发布流程签名/分发。

## 一、WB 需要做的事

1. 拉取 `coreelec-21-cpm` 最新 HEAD（含 R208 源码提交 `eca73a4e23` 及随后的 docs 提交；以 `git log --oneline` 前两笔为准）。
2. **clean 重编 `script.dune-control 1.0.14` 与 `skin.bluray 2.0.0~rc164`**：
   - dune-control 新增 `ops_tools.py` 与 `system.d/dune-skin-reset.service`，`package.mk` 的 `post_install` 会 `enable_service dune-skin-reset.service`；若 WB 的 CoreELEC 缓存按版本号复用旧 build，请清理两包 build/unpack 缓存后重编。
   - R207 的 `kodi.bin` 与 `plugin.video.filteredmovies` 若已按 R207 单证完成，可复用（R208 不改 C++/FilteredMovies）；未完成 R207 的，按 `docs/wb-followup-R207.md` 一起执行 `101.50→107` 与 FilteredMovies `0007` clean 重编。
   - 重新打包/重编 `beta72`（此前 rc163/1.0.13 的 beta72 产物必须重做）。
3. **安装树/镜像校验**（`<root>` 为安装树或镜像挂载根，按构建机实际路径替换）：
   ```bash
   grep -n 'version="2.0.0~rc164"' <root>/usr/share/kodi/addons/skin.bluray/addon.xml
   grep -n 'version="1.0.14"' <root>/usr/share/kodi/addons/script.dune-control/addon.xml
   test -f <root>/usr/share/kodi/addons/script.dune-control/ops_tools.py
   test -f <root>/usr/lib/systemd/system/dune-skin-reset.service
   grep -n 'ExecStart=-/usr/bin/python3 /usr/share/kodi/addons/script.dune-control/ops_tools.py --apply-skin-reset --storage-root /storage' <root>/usr/lib/systemd/system/dune-skin-reset.service
   grep -n 'Before=kodi.service\|ConditionPathExists=/storage/.dune-skin-reset.pending' <root>/usr/lib/systemd/system/dune-skin-reset.service
   ls -l <root>/etc/systemd/system/kodi.service.wants/ 2>/dev/null | grep dune-skin-reset.service   # 或构建期 enable_service 实际落地位置
   grep -n 'RunScript(script.dune-control,ops)\|LOCALIZE\[31871\]' <root>/usr/share/kodi/addons/skin.bluray/1080p/Settings.xml
   grep -n 'Skin.SetString(ui.theme,2)\|Skin.SetString(ui.theme,3)' <root>/usr/share/kodi/addons/skin.bluray/1080p/SkinSettings.xml
   grep -n 'ui.theme),2)\|ui.theme),3)' <root>/usr/share/kodi/addons/skin.bluray/1080p/Variables.xml
   for f in setup_bg_silver.png menu_silver.png nav_bar_bg_silver.png setup_bg_red.png menu_red.png nav_bar_bg_red.png; do
     test -f <root>/usr/share/kodi/addons/skin.bluray/media/$f || echo "MISSING $f"
   done
   grep -n 'msgctxt "#31871"' <root>/usr/share/kodi/addons/skin.bluray/language/resource.language.zh_cn/strings.po
   grep -n 'msgctxt "#30758"\|msgctxt "#30803"' <root>/usr/share/kodi/addons/script.dune-control/resources/language/resource.language.zh_cn/strings.po
   test -f <root>/usr/lib/systemd/system/dune-emby-writeback.timer   # R207 未回归
   test ! -e <root>/usr/share/kodi/addons/script.dune-control/__pycache__
   ```
   关键：`dune-skin-reset.service` 必须能通过 `enable_service` 出现在 `kodi.service.wants` 或等效启用位置；同时确认 `dune-emby-writeback.timer`、`dune-settings-restore.service` 未被覆盖/停用。
4. **构建后门禁**（任一 FAIL 阻断发布）：
   ```bash
   python3 tools/dune-control-r208/test_p2.py
   bash scripts/lint.sh -v
   bash scripts/verify-kdk --strict
   python3 scripts/verify-skin-clean.py
   python3 scripts/skin_button_contract.py
   python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray
   bash scripts/smoke-test-dune
   ```
   预期（开发侧复跑）：`test_p2` 11/11 OK；`lint.sh` FAIL=0 SKIP=1；`verify-kdk` 0/0/0；`skin_audit` 全部通过；`smoke-test-dune` PASS=316 FAIL=0 SKIP=113（WB 有完整镜像后 SKIP 应减少/清零）。DuneRemote 如由 WB 构建，额外运行 `./gradlew --offline :app:testDebugUnitTest :app:detekt :app:lintDebug :app:assembleRelease`。
5. **DuneRemote 1.3.8 (20) 交付**：开发侧离线构建产物位于 `DuneRemote/app/build/outputs/apk/{debug/app-debug.apk,release/app-release.apk}`（Release 2,287,436 字节，SHA-256 `639c92488153ff1bda53dfe5f7dd3b55b2a69c53710ee58f48dc391dae6174db`，已复制到 `DuneRemote/apk/DuneRemote-v1.3.8.apk`；Debug 15,958,987 字节）。该目录不是 git 仓库，源码与 APK 需由 WB/发布流程纳入版本库或制品库；Release 签名沿用 `keystore/` 与 `keystore.properties`，不要在外部传输敏感密钥。升级前保留旧版配置。
6. **真机升级（保留 `/storage/.kodi/userdata` 与 `/storage/.config/dune-settings/`）后抓取**：
   - `/storage/.kodi/temp/kodi.log`、`/storage/.kodi/temp/log/dune-control.log`
   - `journalctl -b -u dune-skin-reset.service -u kodi.service -u dune-emby-writeback.timer`
   - `systemctl status dune-skin-reset.service kodi.service`、`systemctl is-enabled dune-skin-reset.service dune-emby-writeback.timer dune-settings-restore.service`
   - 诊断包导出后的 `/storage/dune-diagnostics/dune-diagnostics-*.zip`（确认已脱敏，不要上传 `emby_session.json`）
   - 如发现挂载/主题/皮肤异常：`ls -la /storage/.config/system.d /storage/mounts /storage/.config/dune-settings /storage/backups/dune-settings`（脱敏）

## 二、真机验收

1. **版本/服务基础**：皮肤 `2.0.0~rc164`、`script.dune-control 1.0.14`、DuneRemote `1.3.8 (20)`；`systemctl is-enabled dune-skin-reset.service` 为 `enabled`；`dune-emby-writeback.timer`、`dune-settings-restore.service` 状态正常；Kodi 启动无皮肤 XML/PO/纹理警告，`dune-control.log` 无导入错误。
2. **系统 → 系统运维与诊断**：
   - 入口可见可点；禁用 `script.dune-control` 时点击弹「插件未启用」提示，无死键。
   - 导出诊断包：生成 `/storage/dune-diagnostics/dune-diagnostics-*.zip`，权限 600；`unzip -l` 含 `logs/kodi.log`、`logs/kodi.old.log`、`logs/dune-control.log*`、`selftest/*`（或缺失记录）、`system-info.txt`、`fastvfs-report.txt`、`manifest.json`；**不得**含 `emby_session.json`、设置备份、挂载凭据或登录 token/password；用 `grep -Ei 'password|token|Authorization|api_key'` 抽查日志无明文。
   - FastVFS 状态：有播放日志时显示 block/total/max_blocks、命中率、reads/bytes/errors、URL 已脱敏；无日志时显示“未找到”不崩溃；执行“重启清缓存”后约 1 秒 Kodi 重启，重启后 FastVFS 会话计数重置。
   - 存储/录像：磁盘显示总量/已用/可用与阈值级别（warn ≥80% 或可用 <5GiB，critical ≥90% 或可用 <2GiB）；USB 显示设备/容量/挂载点/SMART（无 `smartctl` 显示“不可用”而非误报）；录像目录显示文件数/总大小/最大文件；删除仅能删录像目录内受支持后缀的普通文件，手工测试目录外文件/符号链接/非录像文件被拒绝。
   - SMB/NFS 挂载：添加 SMB（必填用户名，生成 `/storage/.config/system.d/storage-mounts-<name>.mount` 与 0600 凭据）/NFS（禁用户名密码），`systemctl restart` 后 `/storage/mounts/<name>` 可读写；故意填错共享或密码导致挂载失败时，界面提示错误且不会遗留半成品 unit/凭据；测速显示读写 MB/s 且临时文件清理；删除挂载后 unit/凭据删除、挂载点卸载，不影响非 dune-control 创建的挂载单元。
   - 仅清皮肤设置：确认后“皮肤设置已备份并将在重启 Kodi 后生效”，`/storage/backups/dune-settings/skin-settings-*.xml` 权限 600 且内容为旧皮肤设置；重启后 `/storage/.kodi/userdata/addon_data/skin.bluray/settings.xml` 被清除、皮肤恢复默认（OPPO 主题），备份仍在。
3. **主题扩展**：
   - 设置 → 界面 → 皮肤 → 主题出现 OPPO 蓝（默认）、黑金、典雅银、中国红；切换后菜单背景、底栏、焦点块、设置面板、海报墙/OSD/弹窗配色整体跟随且文字可读（重点检查银/红主题下白字与浅底对比、焦点文字深色/白色切换）。
   - 切换主题不会修改底部导航槽位/壁纸自定义设置；重启后主题保持；切回 OPPO 蓝布局与 R207 一致。
   - 新增 6 张纹理加载无破图，设置/列表滚动无明显卡顿。
4. **DuneRemote 1.3.8**：
   - 连接 Kodi（需开启 JSON-RPC HTTP 与 PVR）；播放监控页出现“截屏”按钮，点击后 Kodi 端生成截图或按 Kodi 行为返回成功提示；失败时提示发送失败不崩溃。
   - 设置页“查看运行日志”弹窗显示 `dune.old.log` + `dune.log` 末尾内容（≤128KB），长日志可滚动、空日志显示空态、关闭正常；“导出运行日志”仍可用。
   - 设置页“直播电视”组打开 PVR 指南：频道 chips 可切换，节目单显示标题/时间/预约状态；点“预约”后节目变为“已预约”并出现在已预约录制列表；点“取消预约”后移除；刷新/关闭/错误态正常；连续快速点击不并发错乱（`actionMutex` 串行）。
   - 断开网络/关闭 Kodi 时截屏、PVR 操作显示错误提示不崩溃；中英文文案无缺失。
5. **回归 R198–R207**：
   - R207：Emby 归类规则/音乐视频归类、FilteredMovies 无 T9 筛选方案/搜索/排序、直播助手、Emby 回写定时器、播放器记忆、Large 字体与空态界面。
   - R206：设置备份/恢复与 `dune-settings-restore.service` pending 生效；R205 直播电视 9 入口/槽位选择；R203/R204 音乐会归类与电视直播入口；R197 开机无变化不全量扫描；ISO 播放有声不卡顿。
   - R208 改动后主界面 OPPO 字标/电源按钮/底部导航不退化。

## 三、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | `eca73a4e23`（R208 源码；docs 提交在其后；上一笔 R207 docs `0d1377003a` / 源码 `b1e5f268fc`） |
| 目标版本 / 皮肤 / 插件（开发侧已填） | 固件 `1.0.1R1beta72`；皮肤 `2.0.0~rc164`；`script.dune-control 1.0.14`；DuneRemote `1.3.8 (20)`；Kodi 补丁沿用 `101.50→107`；FilteredMovies `1.6.7` + `0007`（R208 未改） |
| 本轮源文件变更（开发侧已填） | dune-control：新增 `ops_tools.py`、`system.d/dune-skin-reset.service`；`default.py` 新增 `ops` 命令与运维菜单；`addon.xml`/`package.mk` 升 1.0.14 并启用 `dune-skin-reset.service`；双语 PO 新增 #30758–#30803 相关条目。皮肤：`Settings.xml` 新增系统运维入口 #31871；`SkinSettings.xml` 新增典雅银/中国红；`Variables.xml` 31 个变量增加 `ui.theme=2/3` 分支；新增 6 张主题纹理；双语 PO 新增 #31871；版本升 rc164。门禁：`tools/dune-control-r208/test_p2.py`、`scripts/lint-scope.txt`、`scripts/smoke-test-dune`（版本 1.0.14/rc164 + R208 段 + R206 断言修正）、`release-notes-1.0.1R1beta72`。DuneRemote：截屏、日志查看、PVR 预约与测试、版本 1.3.8/20。文档：R208 报告与 WB 回执 |
| P0–P3 审计（开发侧已填） | P0 安全边界未发现阻断项（脱敏/排除 session、凭据 0600、路径穿越/符号链接拒绝、日志诊断包 0600）；P1 修复 `apply_mount` 失败遗留半成品 unit/凭据（增加回滚与单测断言）；P2 修复 R206/R208 冒烟断言、主题语法、测试静态检查；P3 清理未使用参数/常量并 black 格式化 |
| 开发侧本地门禁（已填） | `test_p2.py` 11/11 OK；`lint.sh -v` FAIL=0 SKIP=1；`verify-kdk --strict` errors=0 warnings=0；`skin_audit.py` 全部通过（xml 81/info 129/var 92/include 568/texture 485/po 282/localize 352[94]/version 1/focus 203）；`verify-skin-clean.py` PASS；`skin_button_contract.py` PASS 78；`smoke-test-dune` PASS=316 FAIL=0 SKIP=113；DuneRemote `testDebugUnitTest` PASS、`detekt` PASS、`lintDebug` PASS、`assembleDebug`/`assembleRelease` BUILD SUCCESSFUL；本机无 CoreELEC 交叉工具链/完整构建树/真机，未执行镜像构建/真机测试 |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| 是否 clean 重编 `script.dune-control 1.0.14`、`skin.bluray rc164`、beta72（WB 填） | |
| 安装树校验：dune-control 1.0.14 / skin rc164 / `ops_tools.py` / `dune-skin-reset.service` / `kodi.service.wants` 启用 / 6 张主题纹理 / Settings+SkinSettings+Variables+PO / 无 `__pycache__`（WB 填） | |
| 安装树校验：`dune-skin-reset.service` 启用、`dune-emby-writeback.timer`、`dune-settings-restore.service` 未受影响（WB 填） | |
| `test_p2.py` / `lint.sh -v` / `verify-kdk --strict` / `verify-skin-clean.py` / `skin_button_contract.py` / `skin_audit.py` / `smoke-test-dune`（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| DuneRemote 1.3.8 APK 构建/签名/分发结果（WB 填） | |
| 真机：版本 rc164/1.0.14/DuneRemote 1.3.8、`dune-skin-reset.service` enabled、R207 服务未回归（WB/用户填） | |
| 真机运维：诊断包导出/权限 600/脱敏/不含 session 与凭据、FastVFS 状态与重启清缓存、存储/USB/录像删除边界、SMB/NFS 挂载与失败回滚/测速/删除、仅清皮肤设置备份与 pending 生效（WB/用户填） | |
| 真机主题：典雅银/中国红切换、各窗口配色/焦点可读性/无破图/性能、切回 OPPO 不退化（WB/用户填） | |
| DuneRemote：截屏、日志查看、PVR 频道/EPG 预约/取消、错误态、中英文案、连续点击串行（WB/用户填） | |
| 真机回归：R198–R207（R207 Emby/FilteredMovies/直播助手/Emby 回写/播放器记忆/Large 字体、R206 备份恢复与 pending、R205 设置与槽位、R203/R204 音乐会与直播入口、R197 增量扫描、ISO 播放）（WB/用户填） | |
| 真机日志/产物：kodi.log、dune-control.log、journalctl、诊断包脱敏回传（WB/用户填） | |
| 站点/更新日志/selftest.txt SHA 同步结果（WB 填） | |
| 真机 R208 验收结论（WB/用户填） | |

## 四、限制说明（不虚报）

- 本机 VM 无 CoreELEC 交叉工具链、无完整 Kodi 构建树、无真机：**未编译打包固件、未运行 systemd 服务、未验证真实 SMB/NFS 挂载/`mount.cifs`/`mount.nfs`/`smartctl`、未目视验证银/红主题真机观感**；上述均交 WB 与真机执行。
- `ops_tools.py` 仅标准库离线验证：诊断包按 UTF-8 文本脱敏（二进制/截断多字节可能替换为 U+FFFD，不影响脱敏模式）；自检脚本调用超时 30s、`_run` 默认 45s；诊断包总量上限 12MB、单文件上限 1.5MB；测速 1–64MB 且要求至少 2 倍可用空间；SMB 选项固定 `vers=3.0`，老 NAS 若仅支持 SMB1/2 需 WB/真机确认后扩展参数；NFS 固定 `nfsvers=4`；挂载失败回滚会尽力执行 `systemctl disable --now` 并恢复旧 unit/凭据。
- `dune-skin-reset.service` 为 oneshot、`ExecStart` 前缀 `-`、`ConditionPathExists` 依赖 pending 标记；未在真机验证与 Kodi 启动/退出写入的竞态，WB 需确认 `enable_service` 与 `kodi.service.wants` 实际落地。
- 新主题纹理为离线纯 Python 生成的 PNG（未用设计软件/真机校准），真机亮度/对比度/焦点文字可读性需目视确认；`Variables.xml` 中用户显式选择菜单背景时按设计覆盖主题默认背景。
- DuneRemote 只在本机 JVM/Compose 离线构建与单测验证，未连接真实 Kodi JSON-RPC/PVR 服务；`PVR.GetChannels` 使用 `channelgroupid:"alltv"`，截屏使用 `Input.ExecuteAction {"action":"screenshot"}`，真实 Kodi 版本行为与 PVR 配置需真机确认；DuneRemote 目录非 git 仓库，APK/源码交付流程由 WB/发布侧接管。
- 剩余 P2 差异化项未在本轮实现：OTA/更新说明（CoreELEC-settings 模块边界需 WB 源码确认）、保留影库配置的恢复出厂、HDMI-CEC、休眠定时、家长锁/儿童模式、FilteredMovies 海报墙密度、DuneRemote 字幕文件推送与全键盘输入；已作为后续 P2 路线项保留，不虚报完成。
- 请勿将 `emby_session.json`、挂载凭据、诊断包原文、签名密钥或未脱敏日志发到公开位置。
---

## 五、WB 构建回填（2026-12-22，构建完成）

> 对应 §三 表格 WB 栏；逐格回填，完整构建事实见 `docs/fix/BETA72_WB_BUILD_RECEIPT.md`，日志在 `docs/fix/logs/beta72/`。

| §三 项 | WB 回填 |
|---|---|
| 构建机 / 时间 | 本机构建机；clean build 2026-12-22 11:40–11:54，最终 mkimage 12:02 |
| 拉取的 coreelec-21-cpm commit | `beb493d50c`（R208 docs；源码 `eca73a4e23`，R207 源码 `b1e5f268fc`） |
| 是否 clean 重编 dune-control 1.0.14 / skin rc164 / beta72 | 是。三包 + Kodi + FilteredMovies 全清后 clean build；kodi.bin 11:54 新编（ABI `0x1287a28`→`0x1288cc0`），rc164/1.0.14 入镜像 |
| 安装树校验（dune-control/skin/ops_tools/服务/纹理/PO/无 pycache） | 全部通过；6 张主题纹理、Settings/SkinSettings/Variables/PO、ops_tools.py 均在；无 `__pycache__` |
| 安装树校验（skin-reset 启用、emby-writeback、settings-restore 未受影响） | 通过。`kodi.service.wants/dune-skin-reset.service`、`kodi.service.wants/dune-settings-restore.service`、`timers.target.wants/dune-emby-writeback.timer` 三个软链均在 `/usr/lib/systemd/system/` |
| test_p2 / lint / verify-kdk --strict / verify-skin-clean / skin_button_contract / skin_audit / smoke | 11/11；FAIL=0 SKIP=0；0/0/0 PASS；PASS(include 58/media 117)；PASS 78；全通过( focus 203/0)；PASS=434 FAIL=0 SKIP=29 |
| scripts/image release RC / mkimage RC | 0 / 0（clean build release 13m45s；增量 release + 最终 mkimage 均 rc=0） |
| 镜像 tar / img.gz 大小与 SHA-256 | tar 258M `9f1f0fc4...6302`；img.gz 236M `0ae97700...6016` |
| DuneRemote 1.3.8 APK 构建/签名/分发 | 未处理（用户红线：只搞固件、不搞 APK）；仅记录开发侧离线产物 SHA `639c9248...` |
| 真机版本/服务/运维/主题/DuneRemote/回归/日志/结论 | 待用户真机执行；矩阵已扩到 20 条，重点第 20 条；日志脱敏回传 |
| 站点/更新日志/selftest.txt SHA 同步结果 | 已同步：站点下载区/SHA/标题/徽章/日期/日志路径、selftest v5.2 `fa2d0ae5...893d`；更新日志新增 beta72 段、beta71 归档；真机矩阵新增第 20 条；index.html/log-paths.html 重生成，beta71 旧链接 0 |

补充：修正 `release-notes-1.0.1R1beta72` 首行 R207 遗留的 rc163/1.0.13 口径为 rc164/1.0.14，并增量重编进镜像（正文 R208 段本已正确）。
