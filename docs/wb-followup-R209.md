> 注（R210 更新）：`skin.bluray` 已完成清理并升至 `2.0.0~rc166`，beta73 最终构建以皮肤 rc166 + 本文 R209 的 Kodi 补丁 108 为准；请同时遵循 `docs/fix/R210_skin_cleanup.md` 与 `docs/wb-followup-R210.md`，本文件保留 R209 原始记录。

# WB 交接与构建回执：beta73 合入 R209（音量 OSD 0–100 线性百分比）

日期：2026-12-22  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉工具链、无完整 CoreELEC 构建树、无真机、无 Kodi 进程）  
源码提交：`596f8acb5b`（R209 源码；docs 提交在其后，以 `git log` 为准；上一笔 WB beta72 docs `749b7259df`）  
目标版本：`1.0.1R1beta73`（皮肤 `2.0.0~rc165`；`script.dune-control 1.0.14` 不变；`plugin.video.filteredmovies 1.6.7 + 0007` 不变）  
前置：WB 已发布 beta72（Kodi 补丁 101.50→107、FilteredMovies 0007、skin rc164、dune-control 1.0.14）；本轮在 `origin/coreelec-21-cpm` 基础上新增 R209。  
关联：`docs/fix/R209_volume_osd_percent.md`、`docs/fix/BETA72_WB_BUILD_RECEIPT.md` §八 8.1、`docs/wb-followup-R208.md`

## 一、WB 需要做的事

1. 拉取 `coreelec-21-cpm` 最新 HEAD（含 R209 源码提交 `596f8acb5b` 及随后 docs 提交；以 `git log --oneline` 前两笔为准）。
2. **clean 重编 Kodi 与皮肤，打包 `beta73`**：
   - Kodi `sources/kodi/kodi-e0614...` 解包后由构建链按序应用全部补丁：`101.50 → 102 → 103 → 104 → 105 → 106 → 107 → 108 → kodi-dovi-cmv40-compat.patch`。补丁 108 新增 `kodi-108-r209-volume-percent.patch`（改 `GUIInfoLabels.h` / `GUIInfoManager.cpp` / `PlayerGUIInfo.cpp`，新增 `volumepercent` infolabel）；**必须 clean 重编 `kodi.bin`**，旧 beta72 `kodi.bin` 不含该标签，不能复用。
   - 皮肤 `skin.bluray` clean 重编到 `2.0.0~rc165`（`DialogVolumeBar.xml` 改为 `$INFO[Player.VolumePercent]%`）；Kodi 108 与皮肤 rc165 必须成对升级，否则音量标签会取不到值。
   - `script.dune-control 1.0.14`、`plugin.video.filteredmovies 1.6.7 + 0007`、DuneRemote 本轮未改动，可复用 beta72 产物（按既有流程无需重编）。
   - 版本标签：`projects/Amlogic-ce/devices/Amlogic-ng/options` 已改为 `DUNE_RELEASE_TAG="1.0.1R1beta73"`，新增 `release-notes-1.0.1R1beta73`；镜像 tag、`/etc/os-release`、发布说明必须一致。
3. **安装树/镜像校验**（`<root>` 为安装树或镜像挂载根，按构建机实际路径替换）：
   ```bash
   grep -n 'version="2.0.0~rc165"' <root>/usr/share/kodi/addons/skin.bluray/addon.xml
   grep -n 'PKG_VERSION="2.0.0~rc165"' <repo>/packages/mediacenter/kodi-theme-bluray/package.mk
   grep -n 'Player.VolumePercent' <root>/usr/share/kodi/addons/skin.bluray/1080p/DialogVolumeBar.xml
   ! grep -n '$INFO\[Player.Volume\]' <root>/usr/share/kodi/addons/skin.bluray/1080p/DialogVolumeBar.xml
   grep -n 'v2.0.0~rc165' <root>/usr/share/kodi/addons/skin.bluray/addon.xml \
     <root>/usr/share/kodi/addons/skin.bluray/changelog.txt
   grep -n '1.0.1R1beta73' <repo>/projects/Amlogic-ce/devices/Amlogic-ng/options \
     <root>/etc/os-release <root>/etc/release-notes
   strings <root>/usr/lib/libreelec/kodi.bin | grep -x 'volumepercent'   # 若二进制路径不同按镜像实际调整
   grep -n 'APPLY PATCH.*kodi-108-r209-volume-percent.patch' <构建日志>
   ```
   关键：确认构建日志中 108 在 107 之后、`kodi-dovi-cmv40-compat.patch` 之前/按既有顺序应用；`skin.bluray` 安装目录内 `DialogVolumeBar.xml` 已使用 `Player.VolumePercent`；不得残留 rc164 皮肤或 beta72 release-notes 作为当前版本。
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
   预期：`compile_check_all.sh` 六补丁零 fuzz、46 个受检 C/C++ 文件全过（原 44 + 108 的 `GUIInfoManager.cpp`、`PlayerGUIInfo.cpp`）；`verify-kdk --strict` errors=0/warnings=0/muted=0；skin_audit 全部通过（xml 81/info 129/var 92/include 568/texture 485/po 282/localize 352[94]/version 1/focus 203）；`verify-skin-clean` PASS；`skin_button_contract` 78 checks PASS；`smoke-test-dune` FAIL=0（开发机 PASS=317 SKIP=113；WB 有完整镜像/构建产物后 SKIP 应减少/清零）；`lint.sh -v` FAIL=0（WB 有交叉 ASan 工具时应 SKIP=0）。
5. **真机升级（保留 `/storage/.kodi/userdata` 与 `/storage/.config/dune-settings/`）后抓取**：
   - `/storage/.kodi/temp/kodi.log`、`/storage/.kodi/temp/log/dune-control.log`
   - `journalctl -b -u kodi.service`（如出现皮肤/标签异常）
   - 音量 OSD 实拍/截图：静音、约 50%、满音量三档；确认 OSD 不再出现负号或 dB。

## 二、真机验收

1. **版本基础**：`/etc/os-release` 与 `/etc/release-notes` 为 `1.0.1R1beta73`；皮肤 `2.0.0~rc165`；`dune-control 1.0.14`、FilteredMovies `1.6.7 + 0007` 未回退；Kodi 启动日志无皮肤 XML/标签/纹理告警，`Player.VolumePercent` 不再报未知 infolabel。
2. **音量 OSD（R209 核心）**：按遥控音量键：
   - 静音（Mute）时 OSD 显示 `0%`，无负号、无 `dB`。
   - 从静音向上调，显示 0–100 线性递增整数（如约一半显示 `50%` 附近），不是 `-x.x dB`，无跳变/空标签。
   - 满音量显示 `100%`；快速连按/按住音量键时数字刷新正常，不卡死、不闪退。
   - 切换电影/音乐/ISO 播放及暂停状态下均正常；退出播放后调音量也显示百分比。
3. **回归 beta72 真机矩阵（20 条）**：重点 ISO 播放有声不卡顿、OSD 导航、详情页/海报墙/搜索、Emby 增量同步、音乐会归类、直播电视入口、设置备份恢复、系统运维与主题扩展；R198–R208 无回退。
4. **发布一致性**：站点/更新日志新增 beta73 段（用户视角），selftest v5.2 SHA 保持；beta72 归档；下载链接与镜像 SHA 同步；真机矩阵新增/更新 R209 音量 OSD 条目。

## 三、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | `596f8acb5b`（R209 源码；docs 提交在其后；上一笔 beta72 docs `749b7259df`） |
| 目标版本 / 皮肤 / 插件（开发侧已填） | 固件 `1.0.1R1beta73`；皮肤 `2.0.0~rc165`；`script.dune-control 1.0.14`（不变）；FilteredMovies `1.6.7 + 0007`（不变）；Kodi 补丁 `101.50→108`（新增 108 音量百分比） |
| 本轮源文件变更（开发侧已填） | 新增 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-108-r209-volume-percent.patch`；修改皮肤 `DialogVolumeBar.xml`（`$INFO[Player.VolumePercent]%`）、`files/addon.xml`/`changelog.txt`/`package.mk` 升 rc165、`verify/infolabels.txt` 登记 `volumepercent`；修改 `projects/Amlogic-ce/devices/Amlogic-ng/options`（beta73）并新增 `release-notes-1.0.1R1beta73`；修改 `tools/emby-r146/compile_check_all.sh`（六补丁）、`scripts/smoke-test-dune`（rc165/beta73 + R209 段）、`scripts/verify-kdk`（仅精确放行 `Player.VolumePercent`）；文档 R209 报告与本交接单 |
| P0–P3 审计（开发侧已填） | P1：初版补丁按上游 21.3-Omega 生成，实际 fork 基线 `PlayerGUIInfo.cpp` 上下文不匹配；已基于 `kodi-dune.tar.gz`（`e0614...`）+ 101–107 重新生成并零 fuzz 验证。P2：皮肤审计/kdk 不认识自定义 infolabel，已登记白名单并仅放行该标签；`compile_check_all`/smoke 纳入 108 与 rc165/beta73。P3：保留旧 `Player.Volume` dB 语义，静音 0、线性取整 clamp 0–100，无其他逻辑改动 |
| 开发侧本地门禁（已填） | 干净基线 101.50→108 + dovi 补丁零 fuzz、`.rej/.orig=0`；皮肤 `skin_audit.py` 全部通过（xml81/info129/var92/include568/texture485/po282/localize352[94]/version1/focus203）；`verify-kdk --strict` 0/0/0；`verify-skin-clean.py` PASS（include58/media117/透明误用0/kdk-ignore0）；`skin_button_contract.py` PASS 78；`lint.sh -v` FAIL=0 SKIP=1；`smoke-test-dune` PASS=317 FAIL=0 SKIP=113。本机无基线 tar/构建目录：`compile_check_all.sh` SKIP 退出 3，**未执行实际交叉编译** |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| 是否 clean 重编 Kodi（101.50→108 + dovi）、skin.bluray rc165 与 beta73（WB 填） | |
| 构建日志补丁序列：108 在 107 之后应用成功（WB 填） | |
| 安装树校验：skin rc165 / `DialogVolumeBar.xml` 使用 `Player.VolumePercent` 且无旧 `Player.Volume` / `kodi.bin` 含 `volumepercent` / os-release+release-notes beta73（WB 填） | |
| `compile_check_all.sh`（六补丁、46 文件） / `lint.sh -v` / `verify-kdk --strict` / `skin_audit.py` / `verify-skin-clean.py` / `skin_button_contract.py` / `smoke-test-dune`（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| 真机版本：beta73 / skin rc165 / dune-control 1.0.14 / FilteredMovies 1.6.7+0007 无回退（WB/用户填） | |
| 真机音量 OSD：静音 0%、中档线性整数无负号/无 dB、满音量 100%、快速连按与多场景正常（WB/用户填） | |
| 真机回归 beta72 20 条矩阵与 R198–R208（ISO 有声不卡顿、OSD 导航、详情页/搜索、Emby 增量、音乐会归类、直播入口、备份恢复、运维/主题）（WB/用户填） | |
| 站点/更新日志/selftest.txt SHA 同步、beta72 归档、镜像 SHA 与下载链接（WB 填） | |
| 真机 R209 验收结论与日志/实拍回传（WB/用户填） | |

## 四、限制说明（不虚报）

- 本机 VM 无 CoreELEC 交叉工具链、无完整 Kodi 构建树、无真机：**未交叉编译 `kodi.bin`/镜像、未运行 Kodi、未做真机音量 OSD 目视验证**；`compile_check_all.sh` 在开发机 SKIP（退出码 3）。实际编译与真机验证由 WB 执行。
- 已在本地用权威基线 `kodi-dune.tar.gz` 模拟 WB 补丁序列并零 fuzz 应用 101.50→108 + dovi，确认 108 的 hunk 行号/上下文对齐；实际交叉编译仍以 WB 构建机 compile_commands 为准（预期 46 个受检 C/C++ 文件：原 44 + 108 的 `GUIInfoManager.cpp`、`PlayerGUIInfo.cpp`）。
- `Player.VolumePercent` 为项目 Kodi 补丁新增标签，第三方 infolabel 校验器 kdk 3.4.0 的 Kodi Omega 快照不认识它；仓库包装脚本仅精确放行该标签，未屏蔽其他 unknown-infolabel；`verify-skin-clean.py` 仍要求 kdk-ignore=0。若后续升级 kdk 或 Kodi 上游已内置同名标签，应移除该放行并改用官方实现核对。
- 皮肤 `DialogVolumeBar.xml` 显示带 `%` 的整数（如 `50%`）；若真机设计要求无 `%` 符号，只改皮肤该标签为 `$INFO[Player.VolumePercent]` 即可，仍保持 0–100 整数与无负号。需真机按验收口径确认。
- beta72 回执 §八 8.2 其余后期项（DuneRemote APK、OTA/更新说明、保留影库恢复出厂、HDMI-CEC/休眠定时/家长锁、FilteredMovies 海报墙密度、DuneRemote 字幕推送/全键盘、站点整目录归档）本轮未实现，仍按后续版本排期；DuneRemote APK 按用户红线「只搞固件、不搞 APK」未处理。

## 五、WB 构建回填（2026-12-22，构建完成）

> 对应 §三 表格 WB 栏；完整构建事实见 `docs/fix/BETA73_WB_BUILD_RECEIPT.md`，日志在 `cache/cleanbuild-beta73-20261222/`。

| §三 项 | WB 回填 |
|---|---|
| 拉取的 commit | `9365dcb0f0`（R209 源码 `596f8acb5b` + R210 源码 `7fd6ba286a` 及 docs） |
| 拉取/清树 | 删除 27G 构建目录 `build.DuneHD-Amlogic-ng.arm-21` + 老 `kodi-21.3-Omega.tar.gz`；ccache/sources 保留；从零 clean build |
| 是否 clean 重编 Kodi（101.50→108+dovi）与皮肤 | 是。kodi.bin 从零新编，含 `volumepercent`；补丁 108 在 107 之后应用成功、零 fuzz；皮肤 rc166 |
| 构建日志补丁序列 | 101.50→102→103→104→105→106→107→108→dovi-cmv40-compat 全序应用成功 |
| 安装树校验（rc166 / VolumePercent / 无旧 Player.Volume / kodi.bin 含 volumepercent / beta73 一致） | 全部通过：addon.xml=rc166、DialogVolumeBar 用 `$INFO[Player.VolumePercent]%`、双语 PO 各 260、kodi.bin 含 `volumepercent`、release-notes 首行 beta73/rc166 |
| compile_check_all / lint / verify-kdk / skin_audit / verify-skin-clean / skin_button_contract / smoke | 0 FAIL；FAIL=0 SKIP=0×2；0/0/0 PASS；全通过(focus 203/0)；PASS(字符串无死项)；PASS 78；PASS=434 FAIL=0 SKIP=29 |
| scripts/image release RC / mkimage RC | 0 / 0（release 1h35m clean build；mkimage 2m8s） |
| 镜像 tar / img.gz SHA-256 | tar 258M `112bc6a9...8935`；img.gz 236M `b18f554e...5ca7` |
| 真机版本/音量 OSD/回归/日志/结论 | 待用户真机执行；矩阵扩到 21 条，重点第 21 条；日志脱敏回传 |
| 站点/更新日志/selftest SHA 同步 | 已同步：站点下载区/SHA/标题/徽章/日期/日志路径 beta73；beta73 包入下载区、SHA 三方一致；更新日志新增 beta73 段、beta72 归档；矩阵第 21 条；index.html/log-paths.html 重生成，beta72 旧链接 0；selftest v5.2 SHA 保持 |
