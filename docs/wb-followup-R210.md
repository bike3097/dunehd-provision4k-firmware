# WB 交接与构建回执：beta73 合入 R210（`skin.bluray` 清理与死字符串门禁）

日期：2026-12-22  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉工具链、无完整 CoreELEC 构建树、无真机、无 Kodi 进程）  
源码提交：`7fd6ba286a`（R210 源码；docs 提交在其后，以 `git log` 前两笔为准；上一笔 R209 源码 `596f8acb5b`，beta72 docs `749b7259df`）  
目标版本：`1.0.1R1beta73`（**皮肤 `2.0.0~rc166`**，由 rc165 升版；`script.dune-control 1.0.14` 不变；`plugin.video.filteredmovies 1.6.7 + 0007` 不变；Kodi 补丁 `101.50 → 108` 为 R209 要求、本轮不变）  
前置：R209 已推送（Kodi 补丁 108 + 皮肤 rc165 + beta73 options/release-notes）；本轮 R210 仅动皮肤/文档/门禁，**未改 Kodi C/C++ 补丁、dune-control、FilteredMovies、DuneRemote**。  
关联：`docs/fix/R210_skin_cleanup.md`、`docs/wb-followup-R209.md`、`docs/fix/R209_volume_osd_percent.md`、`docs/fix/BETA72_WB_BUILD_RECEIPT.md` §八

## 一、WB 需要做的事

1. 拉取 `coreelec-21-cpm` 最新 HEAD（包含 R209 源码 `596f8acb5b` + R210 源码 `7fd6ba286a` 及后续 docs 提交；以 `git log --oneline` 前两笔为准）。
2. **打包 `1.0.1R1beta73`（目标皮肤 `2.0.0~rc166`）**：
   - Kodi：按 `docs/wb-followup-R209.md` 干净应用全部补丁 `101.50 → 102 → 103 → 104 → 105 → 106 → 107 → 108 → kodi-dovi-cmv40-compat.patch` 并 clean 重编 `kodi.bin`（必须含 `volumepercent` / `Player.VolumePercent`；R210 未改补丁，若 beta73 的 Kodi 已按 R209 编好可复用该 `kodi.bin`，否则必须 clean 重编）。
   - 皮肤 `skin.bluray`：**clean 重编到 `2.0.0~rc166`**。改动为双语 `strings.po` 清理 22×2 条未引用字符串（282→260）、`addon.xml`/`changelog.txt`/`package.mk` 升 rc166、`verify-skin-clean.py` 死字符串门禁、smoke R210 段、beta73 release-notes；窗口 XML 与交互布局未改。
   - **重要**：若此前已按 R209 产出过 `beta73`（皮肤 rc165）镜像，必须重打皮肤为 rc166 并重新生成镜像，禁止沿用 rc165；最终镜像内不得残留 `2.0.0~rc165` 皮肤版本。
   - `script.dune-control 1.0.14`、`plugin.video.filteredmovies 1.6.7 + 0007`、DuneRemote 本轮未改动，可复用 beta72 产物。
   - 版本标签：`projects/Amlogic-ce/devices/Amlogic-ng/options` 已为 `DUNE_RELEASE_TAG="1.0.1R1beta73"`；`release-notes-1.0.1R1beta73` 已更新为皮肤 rc166 并包含 R209+R210；镜像 tag、`/etc/os-release`、`/etc/release-notes` 必须一致。
3. **安装树/镜像校验**（`<root>` 为安装树或镜像挂载根，按构建机实际路径替换）：
   ```bash
   # 版本必须为 rc166
   grep -n 'version="2.0.0~rc166"' <root>/usr/share/kodi/addons/skin.bluray/addon.xml
   grep -n 'PKG_VERSION="2.0.0~rc166"' <repo>/packages/mediacenter/kodi-theme-bluray/package.mk
   grep -n '^2.0.0~rc166' <root>/usr/share/kodi/addons/skin.bluray/changelog.txt
   ! grep -n '2.0.0~rc165' <root>/usr/share/kodi/addons/skin.bluray/addon.xml
   # 双语 strings.po 各 260 条，且已删死字符串不再出现
   test "$(grep -c '^msgctxt "#[0-9]' <root>/usr/share/kodi/addons/skin.bluray/language/resource.language.zh_cn/strings.po)" = 260
   test "$(grep -c '^msgctxt "#[0-9]' <root>/usr/share/kodi/addons/skin.bluray/language/resource.language.en_gb/strings.po)" = 260
   for id in 31000 31197 31425 31426 31632 31652 31700 31713 31830 31851; do
     ! grep -q "#$id" <root>/usr/share/kodi/addons/skin.bluray/language/resource.language.zh_cn/strings.po
     ! grep -q "#$id" <root>/usr/share/kodi/addons/skin.bluray/language/resource.language.en_gb/strings.po
   done
   grep -q '#31644' <root>/usr/share/kodi/addons/skin.bluray/language/resource.language.zh_cn/strings.po
   grep -q '#31870' <root>/usr/share/kodi/addons/skin.bluray/language/resource.language.en_gb/strings.po
   # R209 音量 OSD 配套仍须在位
   grep -n 'Player.VolumePercent' <root>/usr/share/kodi/addons/skin.bluray/1080p/DialogVolumeBar.xml
   strings <root>/usr/lib/libreelec/kodi.bin | grep -x 'volumepercent'   # 二进制路径按镜像实际调整
   # beta73 标签一致
   grep -n '1.0.1R1beta73' <repo>/projects/Amlogic-ce/devices/Amlogic-ng/options \
     <root>/etc/os-release <root>/etc/release-notes
   ```
4. **构建后门禁**（任一 FAIL 阻断发布）：
   ```bash
   bash tools/emby-r146/compile_check_all.sh
   bash scripts/lint.sh -v
   bash scripts/verify-kdk --strict
   python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray
   python3 scripts/verify-skin-clean.py
   python3 scripts/skin_button_contract.py
   bash scripts/smoke-test-dune
   ```
   预期基线（开发机已实测）：
   - `skin_audit.py`：全部通过，**po 260**、xml 81 / info 129 / var 92 / include 568 / texture 485 / localize 352(94) / version 1 / focus 203；
   - `verify-kdk --strict`：errors=0 / warnings=0 / muted=0；
   - `verify-skin-clean.py`：PASS，含「字符串无死项」，include 58 / media 117 / 透明误用 0 / kdk-ignore 0；
   - `skin_button_contract.py`：PASS 78 checks；
   - `smoke-test-dune`：**PASS=316 FAIL=0 SKIP=113**（开发机无镜像产物时；WB 有构建产物/镜像后 SKIP 应减少或清零；较 R209 的 317 少 1 是移除 31000/31851 旧断言并新增 1 条 R210 段）；
   - `lint.sh -v`：FAIL=0（开发机 SKIP=1 为缺 aarch64 交叉 ASan；WB 工具齐全时应 SKIP=0）；
   - `compile_check_all.sh`：六补丁零 fuzz、46 个受检 C/C++ 文件全过（R209 已纳入 108；R210 未新增 C/C++ 改动，沿用 R209 口径）。
5. **真机升级（保留 `/storage/.kodi/userdata` 与 `/storage/.config/dune-settings/`）后抓取**：
   - `/storage/.kodi/temp/kodi.log`、`/storage/.kodi/temp/log/dune-control.log`
   - `journalctl -b -u kodi.service`（若出现皮肤/字符串/标签异常）
   - 版本核对命令输出：`grep LIBREELEC_VERSION /etc/os-release; cat /etc/release-notes | head -3; grep -n 'version=' /storage/.kodi/addons/skin.bluray/addon.xml`
   - 界面实拍或截图：主界面、设置/系统、播放 OSD、详情页各一张，确认清理后无空文案/黑块。

## 二、真机验收

1. **版本基础**：`/etc/os-release` 与 `/etc/release-notes` 为 `1.0.1R1beta73`；`skin.bluray` 为 `2.0.0~rc166`；`dune-control 1.0.14`、FilteredMovies `1.6.7 + 0007` 未回退；Kodi 启动日志无 skin XML/纹理/字体/未知 label 报错，无 `$LOCALIZE` 缺失告警。
2. **R210 皮肤清理回归**：主界面七项导航、电影/音乐/电视/设置/收藏/详情页/播放 OSD 文案正常，无因删除旧字符串导致的空标签、方块、错位或缺失按钮；FilteredMovies 插件内文字正常（`font13` 兼容字体保留）；切换 OPPO 蓝/黑金/银/红主题正常（`Colors.xml`/`defaults.xml` 未改）。
3. **R209 核心音量 OSD**：静音 `0%`、中间线性整数（无负号/dB）、满音量 `100%`；快速连按/多场景稳定。
4. **回归 beta72 真机矩阵与 R198–R208**：重点 ISO 播放有声不卡顿、OSD 导航、详情页/海报墙/搜索、Emby 增量同步、音乐会归类、直播电视入口、设置备份恢复、系统运维与主题扩展。
5. **发布一致性**：站点/更新日志 beta73 段包含 R210 皮肤清理说明与 R209 音量 OSD 说明；`selftest v5.2` SHA 保持；beta72 归档；下载链接与镜像 SHA 同步。

## 三、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | `7fd6ba286a`（R210 源码；docs 提交在其后）；前置 R209 源码 `596f8acb5b` |
| 目标版本 / 皮肤 / 插件（开发侧已填） | 固件 `1.0.1R1beta73`；皮肤 `2.0.0~rc166`；`script.dune-control 1.0.14`（不变）；FilteredMovies `1.6.7 + 0007`（不变）；Kodi 补丁 `101.50→108`（R209 新增 108 音量百分比，R210 未改） |
| 本轮源文件变更（开发侧已填） | 修改 `skin.bluray/files/language/resource.language.{zh_cn,en_gb}/strings.po`（各删 22 条死字符串，282→260）；修改 `files/addon.xml`（rc166 + R210 news，news 1461 字符）、`files/changelog.txt`、`package.mk`（rc166 + `PKG_LONGDESC`）；修改 `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta73`（rc166 + R210）；修改 `scripts/verify-skin-clean.py`（新增 `check_strings` 死字符串门禁）；修改 `scripts/smoke-test-dune`（rc166 断言、调整旧 31000/31851 断言、新增 R210 段）；文档 R210 报告与本交接单、R209 文档顶部加 R210 版本指引 |
| 审计结论（开发侧已填） | 无新增功能性缺陷；仅清理 22×2 条未引用 PO 字符串；include 58 全用、variable 无死项、media 117 全引用、43 色两表一致且全引用、14 字体名均被引用或插件/TinyPPI/CoreELEC-settings 兼容必需（`font13` 为 FilteredMovies 插件引用，保留）；keymaps/verify/addon 元数据图均保留 |
| P0–P3 审计（开发侧已填） | P1：双语 44 条死字符串清理并新增门禁；P2：旧 smoke 31000/31851 断言同步调整、addon news 超限通过移除最旧 rc153 行解决（changelog 保留完整历史）；P3：`PKG_LONGDESC` 同步当前四主题；无 C/C++ 改动 |
| 开发侧本地门禁（已填） | `skin_audit.py` 全过（xml81/info129/var92/include568/texture485/**po260**/localize352[94]/version1/focus203）；`verify-kdk --strict` 0/0/0；`verify-skin-clean.py` PASS（include58/media117/字符串无死项/透明误用0/kdk-ignore0/版本一致）；`skin_button_contract.py` PASS 78；`lint.sh -v` FAIL=0 SKIP=1；`smoke-test-dune` PASS=316 FAIL=0 SKIP=113；`msgfmt --check` 双语通过（仅既有 header 字段 warning）。本机无基线 tar/构建目录：`compile_check_all.sh` SKIP 退出 3，**未执行实际交叉编译** |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| 是否 clean 重编 Kodi（101.50→108 + dovi，或复用已含补丁 108 的 beta73 kodi.bin）与 skin.bluray rc166（WB 填） | |
| 构建日志：108 在 107 之后应用成功 / 皮肤 2.0.0~rc166 安装成功（WB 填） | |
| 安装树校验：addon.xml=rc166、changelog=rc166、无 rc165；双语 PO 各 260 条且无已删 ID；`DialogVolumeBar.xml` 用 `Player.VolumePercent`；`kodi.bin` 含 `volumepercent`；os-release+release-notes beta73（WB 填） | |
| `compile_check_all.sh`（六补丁、46 文件）/ `lint.sh -v` / `verify-kdk --strict` / `skin_audit.py`（po 260）/ `verify-skin-clean.py` / `skin_button_contract.py`（78）/ `smoke-test-dune`（预期 FAIL=0）（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| 真机版本：beta73 / skin rc166 / dune-control 1.0.14 / FilteredMovies 1.6.7+0007 无回退（WB/用户填） | |
| 真机 R210 回归：主界面/设置/OSD/详情页/FilteredMovies 插件无空文案空标签，四主题正常（WB/用户填） | |
| 真机 R209 音量 OSD：静音 0%、中档线性整数无负号/dB、满音量 100%（WB/用户填） | |
| 真机回归 beta72 20 条矩阵与 R198–R208（ISO 有声不卡顿、OSD 导航、详情页/搜索、Emby 增量、音乐会归类、直播入口、备份恢复、运维/主题）（WB/用户填） | |
| 站点/更新日志/selftest.txt SHA 同步、beta72 归档、镜像 SHA 与下载链接（WB 填） | |
| 真机 R210+R209 验收结论与日志/截图回传（WB/用户填） | |

## 四、限制说明（不虚报）

- 本机 VM 无 CoreELEC 交叉工具链、无完整 Kodi 构建树、无真机：**未交叉编译 `kodi.bin`/皮肤包/镜像、未运行 Kodi、未做真机界面与音量 OSD 目视验证**；`compile_check_all.sh` 在开发机 SKIP（退出码 3）。实际编译与真机验证由 WB 执行。
- 本轮 R210 为纯皮肤资源/字符串/门禁改动，无 C/C++ 补丁变更；R209 的 Kodi 补丁 108 仍需 WB 按 `docs/wb-followup-R209.md` 构建链应用并验证（若 beta73 尚未构建，必须将 Kodi 108 与皮肤 rc166 一起打包；若此前已构建过 beta73-rc165，需重打皮肤 rc166 并重新生成镜像）。
- `font13` 在皮肤 XML 无引用，但 FilteredMovies 插件窗口仍使用该字体名；Kodi 皮肤缺少插件引用字体时会导致插件文字显示空白，因此明确保留，未纳入清理。若后续 FilteredMovies 改成其他字体，再单独评估。
- beta72 回执 §八 8.2 其余后期项（DuneRemote APK、OTA/更新说明、保留影库恢复出厂、HDMI-CEC/休眠定时/家长锁、FilteredMovies 海报墙密度、DuneRemote 字幕推送/全键盘、站点整目录归档）本轮未实现，仍按后续版本排期；DuneRemote APK 按用户红线「只搞固件、不搞 APK」未处理。
## 五、WB 构建回填（2026-12-22，构建完成）

> 对应 §三 表格 WB 栏；完整构建事实见 `docs/fix/BETA73_WB_BUILD_RECEIPT.md`，日志在 `cache/cleanbuild-beta73-20261222/`。R210 与 R209 同批构建，Skin rc166 与 Kodi 补丁 108 一起打包为 beta73。

| §三 项 | WB 回填 |
|---|---|
| 拉取的 commit | `9365dcb0f0`（R210 源码 `7fd6ba286a`；前置 R209 `596f8acb5b`） |
| 是否 clean 重编皮肤 rc166（或复用 rc165） | 从零 clean build，皮肤 rc166 新编入镜像；无 rc165 残留（R209 未单独出过 rc165 镜像，直接以 rc166 打包） |
| 构建日志：皮肤 rc166 安装成功 | addon.xml=rc166、changelog=rc166、无 rc165 |
| 安装树校验（rc166/双语 PO 各 260/无已删 ID/VolumePercent/volumepercent/beta73） | 全部通过；双语 PO 各 260 条、死字符串 ID 已移除、DialogVolumeBar 用 `Player.VolumePercent`、kodi.bin 含 `volumepercent`、release-notes beta73 |
| compile_check_all / lint / verify-kdk / skin_audit(po260) / verify-skin-clean / skin_button_contract / smoke | 0 FAIL；FAIL=0 SKIP=0×2；0/0/0 PASS；全通过(po260)；PASS(字符串无死项/版本一致)；PASS 78；PASS=434 FAIL=0 SKIP=29 |
| scripts/image release RC / mkimage RC | 0 / 0 |
| 镜像 tar / img.gz SHA-256 | tar 258M `112bc6a9...8935`；img.gz 236M `b18f554e...5ca7` |
| 真机 R210 回归/音量 OSD/矩阵/结论 | 待用户真机执行；矩阵扩到 21 条，重点第 21 条（R209+R210 合并验收） |
| 站点/更新日志/selftest SHA 同步 | 已同步：beta73 段含 R210 皮肤清理说明与 R209 音量 OSD 说明（用户视角）；selftest v5.2 SHA 保持；beta72 归档；矩阵第 21 条 |
