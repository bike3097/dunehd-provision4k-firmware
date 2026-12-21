# WB 交接与构建回执：beta72 合入 R196（后续测试日志复查补全）

日期：2026-12-21  
移交对象：WB（构建机 + 真机/发布侧）  
移交方：当前开发/审计环境（无交叉构建镜像、无真机）  
源码提交：`bb6ddd1d86`（R196，基于 `c57025463a` R195）  
目标版本：`1.0.1R1beta72`（皮肤 `2.0.0~rc156`、dune-control `1.0.10`、dune-selftest `v5.2`）  
关联文档：`docs/fix/R196_log_followup_fixes.md`、`docs/fix/R195_logv51_review_and_fixes.md`、`docs/wb-followup-R195.md`、`docs/wb-followup-R193.md`、`docs/wb-followup-R192-iso-playback.md`

## 一、WB 需要做的事（按顺序）

1. **拉取最新源码**：仓库 `dunehd-provision4k-firmware` 分支 `coreelec-21-cpm`，拉取到包含 R196 `bb6ddd1d86` 及其 docs 提交的最新 HEAD。
2. **确认 R192 Kodi C++ 补丁已合入构建树**：`docs/fix/patches/R192-iso-playback.patch`（3 处：`DVDInputStreamBluray.cpp` PSR15 全解码能力、`ActiveAreaDetector.cpp` 跳过 ISO/IMG/udf 并停周期扫描、`RenderManager.cpp` 把 `.iso|.img` 纳入 discSource）。未合入则 `patch -p1 --dry-run` 后合入；beta71 尚未包含 R192–R196，必须 clean 重编 Kodi，禁止复用旧 `kodi.bin`。
3. **clean 重编 beta72**，至少覆盖 `kodi`、`kodi-theme-bluray`、`kodi-addon-filteredmovies`、发布说明/镜像注入阶段（以及 R195 涉及的 `CoreELEC-settings`、`kodi-fs-maintain`）：
   - `kodi` 包自动应用 `kodi-101.50-builtin-fastvfs.patch`、`kodi-102-native-emby.patch`、`kodi-105-video-nav-info-click.patch`；必须日志确认 R196 两处改动落地：`EmbyLibrary.cpp` hunk 行数 825、`cleanup scanned {} episode rows`/`videodb://tvshows/titles/{}/-1/` 字符串，以及 `CurlBuffer.cpp` hunk 行数 3973、`last_received = ctx.offset`/`buffer.resize(last_received)` 字符串；
   - `kodi-addon-filteredmovies` 解包阶段应输出补丁自动应用（`patching file lib/library_access.py`、`patching file lib/sqlite_library.py`），镜像内 `lib/sqlite_library.py` 含 `_TRANSACTION_ATTEMPTS = 5`，`lib/library_access.py` 含 `fallback = jsonrpc_request(payload)`；若上游 tarball 无缓存请确保 `PKG_SHA256=d37a4f715873b111205b6d45c2540579e89979c88d13ecafa76a9bc56f99b04b` 一致；
   - 皮肤包必须重新打包为 `2.0.0~rc156`，镜像内 `1080p/Includes.xml` 存在 `<include name="DefaultBackground">` 与 `<texture colordiffuse="E6000000">solid.png</texture>`，`GlobalBackground` 内引用 `<include>DefaultBackground</include>`；
   - release notes 首行 `皮肤 2.0.0~rc156，dune-control 1.0.10，dune-selftest v5.2`，并包含 R196 条目与 `/storage/.kodi/addons/plugin.video.filteredmovies` 清理验收提示。
4. **构建后镜像核对（任一失败阻断发布）**：
   ```bash
   # 皮肤
   grep -n 'DefaultBackground\|E6000000' /usr/share/kodi/addons/skin.bluray/1080p/Includes.xml
   grep -n 'version="2.0.0~rc156"' /usr/share/kodi/addons/skin.bluray/addon.xml
   # FilteredMovies 打包期补丁
   grep -n '_TRANSACTION_ATTEMPTS\|_is_busy_error\|timeout=_SQLITE_TIMEOUT' \
     /usr/share/kodi/addons/plugin.video.filteredmovies/lib/sqlite_library.py
   grep -n 'fallback = jsonrpc_request(payload)' \
     /usr/share/kodi/addons/plugin.video.filteredmovies/lib/library_access.py
   # Kodi 产物字符串（若构建已 strip，构建日志与源码树校验也可；有符号/字符串则一并归档）
   strings kodi.bin | grep -F 'videodb://tvshows/titles/{}/-1/' || true
   strings kodi.bin | grep -F 'cleanup scanned {} episode rows' || true
   strings kodi.bin | grep -F 'buffer.resize(last_received)' || true
   # 版本/自检
   grep -n 'SELFTEST_VER=' /usr/lib/coreelec/dune-selftest.sh   # 5.2
   grep -n '1.0.1R1beta72' /etc/os-release
   ```
   运行 `bash scripts/smoke-test-dune`（期望在镜像环境尽量 PASS=全部，FAIL=0；归档完整 stdout 与退出码）；运行 `bash scripts/lint.sh -v`（构建机有交叉工具链时期望 FAIL=0 SKIP=0）；运行 `bash tools/emby-r146/compile_check_all.sh`（期望全部受检 cpp 编译通过，零 fuzz；归档原始日志）；运行 `bash scripts/verify-kdk --strict`（errors=0 warnings=0 muted=0）；`python3 scripts/verify-skin-clean.py`、`python3 scripts/skin_button_contract.py` PASS。
5. **镜像发布前**：归档 `*.tar` / `*.img.gz` 大小与 SHA-256、`kodi.bin` 构建时间/ABI 门禁结果（对照 beta71 确认是新编产物）；同步更新站点与更新日志中的 beta72 说明，保持 `dune-selftest.txt` v5.2 与 SHA 一致。

## 二、设备侧清理（真机验收前必做）

beta71 测试残留的 overlay 会遮蔽系统预装插件，导致 R193 ADDON_PATH 与 R196 SQLite 补丁都不生效：

```bash
rm -rf /storage/.kodi/addons/plugin.video.filteredmovies
rm -f /storage/screenshots/screenshot00000.png
systemctl restart kodi
```

确认日志加载路径为 `/usr/share/kodi/addons/plugin.video.filteredmovies/...`，不再出现 `/storage/.kodi/addons/plugin.video.filteredmovies/...`。

## 三、beta72 真机验收

### A. R196 新修项

1. **DefaultBackground 警告消失**：打开影片详情页 → 搜索/Filtered Movies 窗口（或任意触发 `Custom_5111_MovieFilter.xml` 的入口），`kodi.log` 不再出现 `Skin has invalid include: DefaultBackground ... at line 14`；窗口背景为 90% 黑深色底，文字可读，与 OSD 深色玻璃样式一致；无白底白字。
2. **Emby 分集不再每轮被误删**：保持 Emby 自动同步（或设置里手动同步）至少连续两轮，每轮结束后查看 `kodi.log`：
   - 应出现 `EmbyLibrary: cleanup scanned 192 episode rows, removed 0 stale/duplicate episode rows`（数量以实际库为准，关键是每轮 `removed 0` 且不再重复删除同一批 `idEpisode`）；
   - `EmbyLibrary: removing duplicate episode row` 不再每轮刷屏；
   - 海报墙剧集/分集可正常浏览、可播放；若首轮因历史被误删后重建出现 `removed 0`、总数为 192 即正常。
3. **FilteredMovies SQLite 锁**：Emby 同步进行中打开 Filtered Movies 海报墙/排序筛选列表，列表不闪空为 0 项；`kodi.log` 不再出现 `SQLite video library: database is locked` 或 `WARN ... database is locked` 高频告警；若偶发锁应看到 `SQLite video library busy (...); served request via JSON-RPC fallback`（INFO）且列表有内容，随后重试成功。检查 `Filtered list populated with 0 items` 不再成批出现。
4. **FastVFS 尾块预取日志**：若再触发 403/超时，`FastVFS: tail prefetch failed ... want=655360 got=` 的 `got` 应为实际收到字节数（403 时为 `0`），不再是 655360；播放/拖动/恢复仍正常（该改动仅影响失败路径日志与缓存失败处理，不影响成功路径）。

### B. R192/R193/R194/R195 回归（与 R195 文档一致）

5. Emby 直出 1917 ISO：有声音（音轨可选，默认 TrueHD Atmos 8ch）；播放中 OSD 可呼出并上下左右移动；91 GB ISO 不卡顿、不无限 `worker reset`；停止后重开不再 `FastVFS open failed` / `no scannable .m2ts`；FastVFS 403 刷新重试生效。
6. OSD 更多/画质浮层无白底白字；海报墙排序面板无白块；详情页长简介自动上滚；详情页搜索进检索页；监控页视频编码/分辨率/帧率有值。
7. 发布说明只弹一次；存量 `disc.playback=1` 升级后迁为 2；`kodi-fs-maintain-boot.service` 不再 failed/203/EXEC；selftest v5.2 停止键不误报、文件维护服务 PASS。

### C. 已知非阻断项 / 需服务端核查

- 旧日志 `kodi.old.log` 19:39:55 Emby item `1917` `PlaybackInfo failed ... HTTP 500`（同片 `15037` 正常播放）：请 WB/Emby 服务端核查该条目 MediaSources/旧数据；若只该条目失败，不阻断 beta72 发布，但需在回执记录结论。
- `unsupported protocol(emby)`、`unhandled libbluray event 34`、JSONRPC SettingList、UPower DBus 噪声保持上游/探测提示；本轮未改。
- T9 搜索入口沿用现有插件，不在本轮 R196 范围内；旧日志 T9 XML missing 主要来自 beta71 旧 overlay，清理 overlay 后由 R193 ADDON_PATH 修复验证。
- 日志含 guisettings 默认 Web 口令、Emby 用户名/内网地址及 fw_printenv 设备标识；对外转发前请脱敏。

## 四、WB 构建回执填写栏（源码侧已填，WB 编译/真机后回填）

| 项 | 内容 / WB 填写 |
|---|---|
| 源码提交（开发侧已填） | `bb6ddd1d86` — `R196: 修复后续测试日志未闭环问题（Emby分集误清/FilteredMovies锁/DefaultBackground/FastVFS日志）`（基于 `c57025463a` R195；docs 提交见其后提交） |
| 目标版本 / 皮肤 / selftest（开发侧已填） | 固件 `1.0.1R1beta72`；皮肤 `2.0.0~rc156`；dune-selftest `v5.2`；dune-control `1.0.10` |
| 本轮源文件变更（开发侧已填） | `packages/mediacenter/kodi-theme-bluray/files/1080p/Includes.xml`（DefaultBackground + GlobalBackground 引用）；皮肤 `addon.xml` / `changelog.txt` / `package.mk`（rc156）；`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`；`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-101.50-builtin-fastvfs.patch`（CurlBuffer 失败日志/缓冲缩容）；`.../kodi-102-native-emby.patch`（CleanupStale 分集路径与扫描日志）；新增 `.../kodi-addon-filteredmovies/patches/0001-filteredmovies-sqlite-lock-resilience.patch`；`scripts/smoke-test-dune`、`scripts/verify-addon-filteredmovies`、`scripts/verify-skin-clean.py`；文档 `docs/fix/R196_log_followup_fixes.md`、`docs/wb-followup-R196.md`、`docs/fix/R195_logv51_review_and_fixes.md`（R196 更正注） |
| 开发侧本地门禁（已填） | smoke PASS=306 FAIL=0 SKIP=113；verify-kdk --strict ×2 errors=0 warnings=0 muted=0；verify-skin-clean PASS（include 56 / media 111）；skin_button_contract PASS 78；lint.sh -v FAIL=0 SKIP=1（aarch64 ASan 工具缺）；kodi-101→kodi-102 补丁在权威基线 dry-run 零 fuzz；filteredmovies 补丁 apply + Python 3.11 语法 + verify 脚本 PASS；SQLite 真实锁等待/重试单测 PASS；`compile_check_all.sh` SKIP（本机无基线 tar/构建目录） |
| 构建机 / 时间（WB 填） | |
| 拉取的 `coreelec-21-cpm` commit（WB 填） | |
| R192 补丁是否已合入 / Kodi 补丁应用是否 0 fuzz（WB 填） | |
| `scripts/image release` RC / `mkimage` RC（WB 填） | |
| `kodi.bin` 是否重编 / 时间戳 / ABI 门禁（WB 填） | |
| `EmbyLibrary.cpp` / `CurlBuffer.cpp` 编译与产物字符串校验（WB 填） | |
| FilteredMovies 补丁应用日志 / 镜像内 `_TRANSACTION_ATTEMPTS` / `jsonrpc_request` 校验（WB 填） | |
| 皮肤镜像 `rc156` / `DefaultBackground` / `E6000000` 校验（WB 填） | |
| `compile_check_all.sh` 结果（WB 填） | |
| `lint.sh -v` FAIL/SKIP（WB 填） | |
| `smoke-test-dune`（镜像级）PASS/FAIL/SKIP（WB 填） | |
| `verify-kdk --strict` errors/warnings/muted（WB 填） | |
| 镜像 tar / img.gz 文件大小与 SHA-256（WB 填） | |
| 站点/更新日志/selftest.txt SHA 同步结果（WB 填） | |
| 真机清理旧 overlay 结果（路径确认）（WB/用户填） | |
| 真机 R196 验收结论与日志附件（WB/用户填） | |

## 五、限制说明（不虚报）

- 本机 VM 无 CoreELEC 交叉工具链、无 Kodi 基线 tar/含 `compile_commands.json` 的构建目录、无真机与 Android 设备；固件镜像未在本机编译，Kodi C++ 改动仅完成源码、补丁应用、静态/冒烟断言与 Python/Shell/皮肤门禁，最终以 WB 构建与真机日志为准。
- FilteredMovies 补丁运行时未在 Kodi 内实际加载（本机无 Kodi 运行时）；已用上游原始源码 apply、Python 3.11 编译、verify 脚本与 `SQLiteLibrary` 独立锁/重试单测验证，真机行为由 WB/用户按 §三验收。
- `compile_check_all.sh` 本机 rc=3 SKIP，不记为通过；WB 构建机须补跑并归档。
