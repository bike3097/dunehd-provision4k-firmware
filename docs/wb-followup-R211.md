# WB 交接与构建回执：beta74 合入 R211（FastVFS ISO 直取 / 内置 ISO 缓存旁路 / R192 合入）

日期：2026-12-22  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉工具链、无完整 CoreELEC 构建树、无真机、无 Kodi 进程）  
源码提交：`cce937e4f5`（R211 源码；docs 提交在其后，以 `git log --oneline` 最新两笔为准；前置 beta73 发布提交 `78f3e0ae9b`）  
目标版本：`1.0.1R1beta74`（由 beta73 升版；皮肤 `2.0.0~rc166` 不变；`script.dune-control 1.0.14` 不变；`plugin.video.filteredmovies 1.6.7 + 0007` 不变；dune-selftest `v5.2` 不变；**Kodi 补丁 `101.50 → 109` + dovi，新增 `kodi-109-r211-fastvfs-iso-stream.patch`**）  
关联：`docs/fix/R211_fastvfs_iso_stream.md`、`docs/fix/BETA73_WB_BUILD_RECEIPT.md`、`docs/wb-followup-R210.md`、`docs/fix/patches/R192-iso-playback.patch`

## 一、WB 需要做的事

1. 拉取 `coreelec-21-cpm` 最新 HEAD（包含 R211 源码 `cce937e4f5` 及其后 docs 提交；以 `git log --oneline` 最新两笔为准）。
2. **打包 `1.0.1R1beta74`（目标皮肤 `2.0.0~rc166`，Kodi 补丁到 109）**：
   - **Kodi clean 重建（必须）**：在干净 Kodi 21.3-Omega 基线（`e0614d7a6713369bbcfe42152223f1cdaec3dbf1`）上按序应用
     `kodi-101.50-builtin-fastvfs.patch → 102-native-emby → 103-dv-l5-subtitle-signal-mode → 104-fix-dovi-rpu-writen-uint64 → 105-video-nav-info-click → 106-r203-concert-musicvideo → 107-r207-concert-rules → 108-r209-volume-percent → 109-r211-fastvfs-iso-stream → kodi-dovi-cmv40-compat.patch`
     （全部 `patch -p1 --fuzz=0 --batch`，不得有 `.rej/.orig`），然后 **clean 重编 `kodi.bin`**（补丁改到 `DVDInputStreamFile/Bluray`、`ActiveAreaDetector`、`RenderManager`、`StreamFast/CurlBuffer` 等二进制代码；禁止复用 beta73 的 `kodi.bin`）。
   - **⚠️ 不要重复应用 R192 补丁**：`kodi-109-r211-fastvfs-iso-stream.patch` 已包含 `docs/fix/patches/R192-iso-playback.patch` 的全部 Kodi C++ 修复（PSR15 全解码集、跳过 ISO/UDF ActiveArea 扫描、`RenderManager` discSource 包含 iso/img）。R192 旧补丁不在官方补丁序列中，若额外再 patch 会导致冲突/重复；请只按上面 101.50→109→dovi 的序列执行。
   - 皮肤 `skin.bluray`：版本 `2.0.0~rc166` 与 beta73 相同，本轮未改皮肤文件，可直接复用 beta73 产物（若流水线要求统一 clean 重建也可以，但不要改版本号）。
   - `script.dune-control 1.0.14`、`plugin.video.filteredmovies 1.6.7 + 0007`、DuneRemote 本轮未改动，可复用 beta73 产物。
   - 版本标签：`projects/Amlogic-ce/devices/Amlogic-ng/options` 已改为 `DUNE_RELEASE_TAG="1.0.1R1beta74"`；新增 `release-notes-1.0.1R1beta74`（含 R209/R210 保留项 + R211 说明）；镜像 tag、`/etc/os-release`、`/etc/release-notes` 必须一致且为 beta74。beta73 已构建发布，beta74 作为新版本单独出镜像并更新站点/更新日志，不覆盖 beta73 归档。
   - 确认构建日志中 `kodi-109-r211-fastvfs-iso-stream.patch` 在 108 之后应用成功，无 fuzz、无 reject。
3. **安装树/镜像校验**（`<root>` 为安装树或镜像挂载根，Kodi 二进制路径按镜像实际调整，通常 `<root>/usr/lib/libreelec/kodi.bin`）：
   ```bash
   # 版本/发布说明/options 一致
   grep -n 'DUNE_RELEASE_TAG="1.0.1R1beta74"' <repo>/projects/Amlogic-ce/devices/Amlogic-ng/options
   grep -n '1.0.1R1beta74' <root>/etc/os-release <root>/etc/release-notes
   grep -n 'R211' <root>/etc/release-notes
   grep -n 'version="2.0.0~rc166"' <root>/usr/share/kodi/addons/skin.bluray/addon.xml
   # 109 补丁确实进入构建源码/二进制：检查关键新增日志字符串
   for s in "skip Bluray ISO cache: FastVFS already buffers source" \
            "ISO direct-range mode active (tail prefetch skipped, lazy sequential worker)" \
            "skipping ISO/UDF active-area scan" \
            "full decoder set; HDMI sink aud_cap valid=" \
            "direct=%llu direct_fail=%llu"; do
     strings <root>/usr/lib/libreelec/kodi.bin | grep -F "$s" || { echo "MISSING: $s"; exit 1; }
   done
   # 若保留构建源码树，检查实际补丁结果（路径按 build 树调整）
   grep -n 'skip Bluray ISO cache' <build>/xbmc/cores/VideoPlayer/DVDInputStreams/DVDInputStreamBluray.cpp
   grep -n 'unsupported-iso' <build>/xbmc/cores/VideoPlayer/VideoRenderers/ActiveAreaDetector.cpp
   grep -n 'FetchBlockDirect' <build>/xbmc/filesystem/StreamFast/CurlBuffer.cpp
   # 既有 beta73 能力不回退
   grep -n 'Player.VolumePercent' <root>/usr/share/kodi/addons/skin.bluray/1080p/DialogVolumeBar.xml
   strings <root>/usr/lib/libreelec/kodi.bin | grep -x 'volumepercent'
   ```
4. **构建后门禁**（任一 FAIL 阻断发布；建议保存日志回传）：
   ```bash
   bash tools/emby-r146/compile_check_all.sh
   bash scripts/lint.sh -v
   bash scripts/verify-kdk --strict
   python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray
   python3 scripts/verify-skin-clean.py
   python3 scripts/skin_button_contract.py
   bash scripts/smoke-test-dune
   # 可选（有 libcurl >= 7.83 头/库时；仅改 VFS 引擎时）：内置与独立 harness 回归
   bash tools/fastvfs-harness/build_and_run_builtin.sh   # 预期 PASS=68 FAIL=0
   bash tools/fastvfs-harness/build_and_run.sh             # 预期 PASS=42 FAIL=0
   ```
   预期基线（开发机已实测）：
   - `compile_check_all.sh`：在 WB 构建机（有权威 Kodi 基线 tar + `compile_commands.json`）**必须真实执行并 PASS**，七补丁（101.50/102/105/106/107/108/109）零 fuzz，受检 cpp 全过；开发机因无 tar/构建目录为 SKIP 退出 3；
   - `lint.sh -v`：FAIL=0（开发机 SKIP=1 为缺 aarch64 交叉 ASan；WB 工具齐全时应 SKIP=0）；
   - `verify-kdk --strict`：errors=0 / warnings=0 / muted=0；
   - `skin_audit.py`：全部通过（po 260 / xml 81 / info 129 / var 92 / include 568 / texture 485 / localize 352(94) / version 1 / focus 203）；
   - `verify-skin-clean.py`：PASS，含「字符串无死项」；
   - `skin_button_contract.py`：PASS 78 checks；
   - `smoke-test-dune`：**PASS=318 FAIL=0 SKIP=113**（开发机无镜像产物；WB 有构建产物/镜像后 SKIP 应减少或清零，PASS 数会相应增加）。
   - 若构建机系统 libcurl 低于 7.83（缺 `curl_easy_header`），harness 会 SKIP 退出 3；这属于本地工具依赖，不是构建失败——必须保证 `compile_check_all.sh` 已真实通过，或自行用 libcurl 8.x 静态库重跑 harness。
5. **真机升级（保留 `/storage/.kodi/userdata` 与 `/storage/.config/dune-settings/`）后抓取**：
   - `/storage/.kodi/temp/kodi.log`（播放前先清空旧日志或记录起点行号，便于对应本次播放）
   - `/storage/.kodi/temp/log/dune-control.log`
   - 版本核对：`grep LIBREELEC_VERSION /etc/os-release; cat /etc/release-notes | head -3; grep -n 'version=' /storage/.kodi/addons/skin.bluray/addon.xml`
   - 用于复测的影片（与 2026-12-21 日志一致）：39GB ISO（`阿凡达：火与烬 (2025) DISC1.bluray.iso`）、59GB ISO（`阿凡达：水之道 (2022) 1080p TrueHD Atmos.bluray.iso`）、91GB ISO（`emby://play/15037.iso`）；MKV 至少测一条 44.7GB/90GB 大文件与一条 12.7GB 文件。
   - 界面/日志截图或关键日志片段，记录起播耗时（从打开 ISO 到出现音频解码/首帧）与播放中是否卡顿/无声。

## 二、真机验收

1. **版本基础**：`/etc/os-release` 与 `/etc/release-notes` 为 `1.0.1R1beta74`；`skin.bluray` 为 `2.0.0~rc166`；`dune-control 1.0.14`、FilteredMovies `1.6.7 + 0007` 无回退；`kodi.bin` 含 109 关键字符串（上面的 `strings` 校验）；Kodi 启动无补丁/XML/字体/未知 label 报错。
2. **ISO 双层缓存消除（核心）**：播放 Emby/HTTP ISO 时，`kodi.log` 必须出现
   `CDVDInputStreamBluray::OpenStream - skip Bluray ISO cache: FastVFS already buffers source (... bytes)`，
   且**同一 ISO 会话不再出现** `enable Bluray ISO cache` / `CBlurayIsoCache::Start` / `CBlurayIsoCache::Stop` 统计（搜索 `CBlurayIsoCache` 应无本次 ISO 记录）；非 FastVFS 源（如本地 USB / SMB 的 ISO）仍应正常播放并保留内置缓存路径（如可测）。
3. **ISO 起播加速**：39GB/59GB/91GB ISO 从打开到音频解码/首帧时间明显短于旧日志的 4.5–7.8 秒（以真机主观与日志时间戳为准）；日志出现 `FastVFS: ISO direct-range mode active (tail prefetch skipped, lazy sequential worker)`、`LRU direct fetch ok` 与 close summary `direct=<非0> direct_fail=0`；ISO **不再**出现 `tail prefetch ok mode=iso`（MKV 仍应出现 `tail prefetch ok mode=mkv/video`）。
4. **ISO 播放卡顿消除**：播放 ISO 过程中不再周期性卡顿/卡死、OSD 操作流畅；日志中不再出现播放期间每隔数秒的批量 `FastVFS: worker reset`（初始化阶段应显著减少，理想个位数/0；summary `resets` 明显下降）；不再出现 `udf://.../BDMV/STREAM` 的 ActiveArea 第二路 `FastVFS: opened`、`GetDirectory - Error getting udf://...`、`ScanFileForActiveArea ... no scannable .m2ts` 刷屏，且出现 `skipping ISO/UDF active-area scan`。
5. **ISO 有声（PSR15）**：蓝光 ISO（含 TrueHD Atmos / TrueHD 7.1 等音轨）正常出声，音轨切换/直通正常；日志出现 `audio capability PSR15 0x.... (full decoder set; HDMI sink aud_cap valid=...)`，不再固定输出 0x0001。
6. **MKV 回归**：44.7GB/90GB/12.7GB MKV 起播、拖动、播放正常；保持 `tail prefetch ok mode=mkv/video` 与既有 FastVFS 行为，不出现倒退。
7. **R209/R210 与 beta72 回归**：音量 OSD 静音 `0%`、中档线性整数、满音量 `100%`（无负号/dB）；主界面/设置/OSD/详情页/搜索/Emby 增量同步/音乐会归类/直播电视入口/设置备份恢复/系统运维与主题扩展正常；R198–R210 无回退。
8. **发布一致性**：站点/更新日志新增 beta74 段（含 R211 ISO/MKV 缓存与起播/卡顿修复说明，保留 beta73 音量 OSD/皮肤说明）；beta73 归档；下载链接、镜像 SHA、`selftest v5.2` SHA 同步；`/etc/release-notes` 为 beta74。

## 三、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | `cce937e4f5`（R211 源码；docs 提交在其后）；前置 beta73 发布提交 `78f3e0ae9b` |
| 目标版本 / 皮肤 / 插件（开发侧已填） | 固件 `1.0.1R1beta74`；皮肤 `2.0.0~rc166`（不变）；`script.dune-control 1.0.14`（不变）；FilteredMovies `1.6.7 + 0007`（不变）；**Kodi 补丁 `101.50→109` + dovi（新增 109）** |
| 本轮源文件变更（开发侧已填） | 新增 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-109-r211-fastvfs-iso-stream.patch`（7 文件：DVDInputStreamFile.h/.cpp、DVDInputStreamBluray.cpp、ActiveAreaDetector.cpp、RenderManager.cpp、StreamFast/CurlBuffer.h/.cpp）；修改 `tools/fastvfs-harness/builtin/main.cpp`、`gen_builtin_test_tree.py`、`build_and_run_builtin.sh`、`test_server.py`；修改 `tools/emby-r146/compile_check_all.sh`（七补丁含 109）；修改 `scripts/smoke-test-dune`（beta74 + 33d/30u 门禁）；修改 `projects/Amlogic-ce/devices/Amlogic-ng/options`（beta73→beta74）；新增 `release-notes-1.0.1R1beta74`；文档 R211 报告与本交接单 |
| 审计结论（开发侧已填） | 两日志（beta71）确认 ISO 同时走 FastVFS 与内置 `CBlurayIsoCache` 双层缓存；ISO 首读阻塞尾预取 479–553ms + libbluray 初始化多次 `worker reset` 致起播 4.5–7.8s；ActiveAreaDetector 对 ISO 开第二路 FastVFS + ffmpeg seek 扫描致播放卡顿；R192 的 PSR15/ActiveArea/RenderManager 修复从未进官方补丁序列；MKV 仅 FastVFS 一层，保持原样 |
| P0–P3 审计（开发侧已填） | P1：ISO 双层缓存、阻塞尾预取+worker reset、ActiveArea 第二路扫描、PSR15 音频能力/RenderManager discSource 已全部由 109 修复（并合入 R192）；P2：compile_check_all/smoke 六补丁与 beta73 硬编码已更新为七补丁/beta74，harness 新增 32MB ISO 随机直取不重置 Worker 回归；P3：明确禁止重复应用 R192、pylint W1510 修复 |
| 开发侧本地门禁（已填） | 干净基线 101.50→109→dovi 零 fuzz 应用成功、0 reject；内置 harness PASS=68 FAIL=0、独立引擎 harness PASS=42 FAIL=0（静态 libcurl 8.6.0）；`lint.sh -v` FAIL=0 SKIP=1；`verify-kdk --strict` 0/0/0；`skin_audit.py` 全过（po260）；`verify-skin-clean.py` PASS；`skin_button_contract.py` PASS 78；`smoke-test-dune` PASS=318 FAIL=0 SKIP=113；本机无基线 tar/构建目录，`compile_check_all.sh` SKIP 退出 3（**未执行实际交叉编译**） |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| 是否 clean 重编 Kodi（101.50→109 + dovi）与是否确认 109 在 108 后零 fuzz 应用、无 `.rej/.orig`（WB 填） | |
| 是否确认未重复应用 R192 旧补丁、无补丁冲突（WB 填） | |
| 构建日志：109 在 108 之后应用成功 / `kodi.bin` 编译成功 / 皮肤 rc166 安装成功（WB 填） | |
| 安装树校验：options+os-release+release-notes=beta74；skin rc166；`kodi.bin` 含 109 五个关键字符串（`skip Bluray ISO cache` / `ISO direct-range mode active` / `skipping ISO/UDF active-area scan` / `full decoder set; HDMI sink aud_cap valid=` / `direct=%llu direct_fail=%llu`）；无回退（WB 填） | |
| `compile_check_all.sh`（七补丁，真实执行 PASS，记录受检文件数）/ `lint.sh -v` / `verify-kdk --strict` / `skin_audit.py` / `verify-skin-clean.py` / `skin_button_contract.py` / `smoke-test-dune FAIL=0`（WB 填） | |
| 可选 FastVFS harness：内置 PASS=68 / 独立 PASS=42（若构建机 libcurl 版本不足 SKIP，注明）（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| 真机版本：beta74 / skin rc166 / dune-control 1.0.14 / FilteredMovies 1.6.7+0007 无回退（WB/用户填） | |
| 真机 ISO 验收 39GB/59GB/91GB：起播耗时（对比旧 4.5–7.8s）、播放不卡顿、有声（PSR15 full decoder set）、日志出现 `skip Bluray ISO cache`/`ISO direct-range mode active`/`skipping ISO/UDF active-area scan`、无 `CBlurayIsoCache` 统计/第二路 ActiveArea FastVFS/批量 ISO worker reset（WB/用户填） | |
| 真机 MKV 验收 90GB/44.7GB/12.7GB：起播/拖动/播放正常，保留 `tail prefetch ok mode=mkv/video`（WB/用户填） | |
| 真机回归 beta73 音量 OSD（0%=0%、线性整数、满=100%）、皮肤及 beta72 真机矩阵（ISO/MKV、OSD 导航、详情页/搜索、Emby 增量、音乐会归类、直播入口、备份恢复、运维/主题）（WB/用户填） | |
| 站点/更新日志 beta74 段（R211 缓存/起播/卡顿内容）、beta73 归档、镜像 SHA 与下载链接、selftest v5.2 SHA 同步（WB 填） | |
| 真机 R211+R209+R210 验收结论与日志/截图回传路径（WB/用户填） | |

## 四、限制说明（不虚报）

- 本机 VM 无 CoreELEC 交叉工具链、无完整 Kodi 构建树、无真机：**未交叉编译 `kodi.bin`/镜像、未运行 Kodi、未做真机起播耗时与卡顿/声音验收**；`compile_check_all.sh` 在开发机 SKIP（退出码 3），实际编译由 WB 构建机执行并在回执中填真实结果。
- 本机内置 harness 使用静态编译的 libcurl 8.6.0（7.81 缺 `curl_easy_header`）；仓库脚本不写死路径。harness 验证的是 FastVFS 引擎/日志/直取逻辑，不等价于真机 libbluray/网络/音频链路验证。
- 补丁 109 对 ISO 的直取模式仅在 `m_is_iso && m_support_range` 的 FastVFS 源生效；非 HTTP/Emby（如本地/SMB）或服务器不支持 Range 的 ISO 会回退 Worker/内置缓存原路径，需在真机保持兼容（可抽测）。
- `docs/fix/patches/R192-iso-playback.patch` 保留为历史记录，不再纳入构建；其内容已全部并入 109。若 WB 现有脚本曾单独应用 R192，必须在 beta74 流水线中移除，否则可能与 109 冲突或重复修改。
- beta73 已由 WB 于 2026-12-22 构建完成（`docs/fix/BETA73_WB_BUILD_RECEIPT.md`）；beta74 为新的构建与发布版本，需重新出镜像并更新站点，不复用 beta73 镜像。
- 前期已交付的 beta72 回执 §八 后期项（DuneRemote APK、OTA 更新说明、保留影库恢复出厂、HDMI-CEC/休眠定时/家长锁、FilteredMovies 海报墙密度、DuneRemote 字幕推送/全键盘、站点整目录归档）不在 R211 范围；DuneRemote APK 按用户红线「只搞固件、不搞 APK」未处理。
## 五、WB 构建回填（2026-12-22，beta74 增量编译完成）

> 对应 §三 表格 WB 栏；完整构建事实见 `docs/fix/BETA74_WB_BUILD_RECEIPT.md`，日志在 `cache/incremental-beta74-20261222/`。本轮为**增量编译**（只重编 kodi 主包，其余复用），非全量 clean build。

| §三 项 | WB 回填 |
|---|---|
| 构建机 / 时间 | WB 构建机，2026-12-22 17:06–17:30 |
| 拉取的 commit | `ee99d36b24`（R211 源码 `cce937e4f5`；前置 beta73 发布 `78f3e0ae9b`） |
| 是否 clean 重编 Kodi（101.50→109+dovi） | 是（增量方式）：只删 kodi 旧解压树 446M + stamp，从干净基线 `e0614...` 重新解包并应用 101.50→109→dovi；其余 233 包 stamp 复用 |
| 109 在 108 后零 fuzz 应用、无 `.rej/.orig` | 是。补丁序列日志确认 108→109→dovi 顺序正确，`.rej/.orig`=0；未重复应用 R192 |
| 构建日志：109 应用 / kodi.bin 编译 / 皮肤 rc166 安装 | 全部通过。kodi.bin SHA `3e8b39d7...51cc8`（beta73 `dc759789...651b`，确认重编）；皮肤 rc166 复用 beta73 产物 |
| 安装树校验（beta74 / rc166 / 109 五字符串 / 无回退） | 全部通过：release-notes 首行 beta74 + R211 段；skin rc166；`$INFO[Player.VolumePercent]%` 保留；`strings kodi.bin` 命中 5 项 109 字符串；ABI `PersistSettings=0x12887d8` |
| compile_check_all（七补丁真实 PASS）/ lint / verify-kdk / skin_audit / verify-skin-clean / skin_button_contract / smoke FAIL=0 | rc=0（七补丁零 fuzz）；FAIL=0 SKIP=0 ×2；0/0/0 PASS；全通过 focus 203/0；PASS（字符串无死项/版本一致）；PASS 78；**PASS=436 FAIL=0 SKIP=29** |
| FastVFS harness 内置 PASS=68 / 独立 PASS=42 | 内置 PASS=68 FAIL=0；独立 PASS=42 FAIL=0（构建机 libcurl 满足要求，真实执行） |
| scripts/image release RC / mkimage RC | 0（增量 15m24s）/ 0（1m20s） |
| 镜像 tar / img.gz 大小与 SHA-256 | tar 258M `6d5af90c...612c`；img.gz 236M `b154e3ac...6ac8` |
| 站点/更新日志 beta74 段 / selftest SHA 同步 | 已同步：站点下载链接/SHA/标题/徽章/日期/日志路径 beta74，beta73 旧链接与旧 SHA 归零，index.html/log-paths.html 重生成，镜像包入下载区 SHA 三方一致；更新日志新增 beta74 段（用户视角/去 AI 味）、beta73 归档；真机矩阵扩到 22 条（第 22 条 R211）；selftest v5.2 SHA 保持 |
| 真机 ISO/MKV/回归验收结论 | 待用户真机执行（交接单 §二）；矩阵与真机验收项见 §一/§二 |
