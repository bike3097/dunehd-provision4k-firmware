# WB 交接：R234 / 1.0.1R1beta89 构建与真机验证

## 交付口径

- 目标版本：`1.0.1R1beta89`
- `dune-features`：`1.0.8`（`dune-selftest` v6.0，无改动）
- 皮肤：`skin.bluray 2.0.0~rc169`（无改动）
- Kodi 内置补丁：仍为 21 个（`kodi-101.50-...` 至 `kodi-120-...` + `kodi-dovi-cmv40-compat.patch`）；本轮无新增补丁，仅修改补丁 101.50/102/109/113 内自研代码与 hunk 行号
- 本轮为全量审计修复轮，**本机无 WB 构建环境：beta89 未构建、未真机验证**；beta83–beta88 未构建，需与 beta89 一并进入镜像验收。

## 本轮改动清单

1. `scripts/lint-scope.txt` 补入 `projects/Amlogic-ce/packages/mediacenter/CoreELEC-settings/scripts/patch-r228-wizard-installaddon.py`，并补该文件末尾换行。
2. `kodi-102-native-emby.patch`：
   - `EmbyClient.cpp` WebSocket 分片重组：`outMessage = std::move(m_fragments); m_fragments.clear();` → `outMessage.swap(m_fragments); m_fragments.clear();`；
   - `mask[4]` 加 `const`；
   - `EmbyLibrary.cpp` 内层 `duplicate/stale` → `duplicateEpisode/staleEpisode`。
3. `kodi-101.50-builtin-fastvfs.patch`：
   - `FastCurlFile.cpp` 删除 `m_cache.size() >= kMaxDeferredSessions` 后恒真的 `&& !m_cache.empty()`；
   - `FastVFSCompat.h` `GetRedacted()` 局部 `base` → `redacted`。
4. `kodi-109-r211-fastvfs-iso-stream.patch` + `kodi-113-r222-remove-duplicate-cache.patch`：
   - ISO 直读 `in_or_near_ring` 两个相同赋值分支合并为 `exact_ring_hit || near_ring`；
   - 校准 hunk 行号，确保 21 补丁在干净基线零偏移、零 fuzz 应用。
5. 版本/文档：`options` 升 `1.0.1R1beta89`；新增 `release-notes-1.0.1R1beta89`、`docs/fix/R234_audit_retest_fix.md`、`docs/wb-followup-R234.md`；更新 `README.md` 与 `scripts/smoke-test-dune`（当前版本断言 beta89 + R234 静态回归）。

## 构建前检查

1. 确认 Kodi 源码基线为 `e0614d7a6713369bbcfe42152223f1cdaec3dbf1`，按 `tools/emby-r146/compile_check_all.sh` 顺序应用 21 个补丁；要求 `patch -p1 --fuzz=0 --batch` 21/21 成功，且 `find . \( -name '*.rej' -o -name '*.orig' \)` 为 0。本机已按干净基线验证 21/21、0 `.rej/.orig`。
2. 确认 `projects/Amlogic-ce/devices/Amlogic-ng/options` 的 `DUNE_RELEASE_TAG="1.0.1R1beta89"`，`packages/addons/script/dune-features/package.mk` 为 `1.0.8`，`dune-selftest.sh` 为 `SELFTEST_VER="6.0"`，皮肤为 `2.0.0~rc169`。
3. CoreELEC 构建日志确认以下文件真实参与编译/打包且 0 error：
   - Kodi：`xbmc/filesystem/Emby/EmbyClient.cpp`、`EmbyLibrary.cpp`、`xbmc/filesystem/StreamFast/CurlBuffer.cpp`、`FastCurlFile.cpp`、`FastVFSCompat.h`；
   - 插件脚本：`patch-r228-wizard-installaddon.py`（自研脚本仓库文件，构建前 lint 门禁纳入）；
   - 镜像内 `/etc/release-notes` 为 beta89 版说明。
4. 建议 WB 在完整构建树运行 `tools/emby-r146/compile_check_all.sh`（本机缺基线 tar/compile_commands 按设计 SKIP），对受补丁修改的全部 C/C++ 做真实交叉编译；并复跑 `bash scripts/lint.sh -v`、`bash scripts/smoke-test-dune`（应无新增 FAIL）。
5. 构建后校验 `/usr/share/kodi/addons/script.dune-features/`、`dune-selftest.sh`、`skin.bluray` 与 `release-notes-1.0.1R1beta89` 随镜像生效。

## 真机验收清单（在 beta88 清单基础上重点复核）

### 本轮直接相关

1. **Emby WebSocket 增量同步**：登录 Emby 后播放/暂停、在服务端修改观看状态/新增条目/删除条目，确认 WebSocket 分片消息重组正常（不崩溃、不丢更新），`kodi.log` 无 `Emby` 相关 error；增量同步与全量重建各验证一次。
2. **Emby 媒体库清理**：触发一次同步/清理，确认不会误删正常剧集/单集（关注 `EmbyLibrary: removing ... episode row` 日志中不应出现正常条目）；`duplicateEpisode/staleEpisode` 仅影响日志变量名，行为应与 R233 一致。
3. **FastVFS 播放与 ISO 直读**：Emby 播放普通 MKV/MP4（拖动进度条、暂停恢复）与蓝光 ISO（起播、章节切换、随机跳转）各 2 次；确认起播/续播无长时间卡顿、无花屏、无 `FastVFS` error/warning；关注日志中 ISO direct-range mode 与 LRU 加载正常。
4. **日志脱敏**：FastVFS 日志含 `user:pass@` / `?query` / `|protocol-options` 的 URL 不出现明文凭据/令牌；`kodi.log` 检索 `fastvfs`、`emby` 确认无敏感信息。

### 继承必测（beta83–beta88 累计，仍需在 beta89 镜像确认）

5. **关机/重启**（R230 补丁 115/116）：主界面关机、重启各 3 次，正常退出无 SIGSEGV、无卡死；`kodi.log` 有 `Application stopped`；无 `_ctypes.so`/Python 段错误。
6. **截屏/花屏**（R230 补丁 114 + R233 补丁 120）：播放 HDR/DV 时暂停截屏、切 OSD、多次截图，无黑屏/花屏/彩条噪点；无 `new[]/delete` 不匹配异常。
7. **影片根页/分类点击**（R231 补丁 117 + R233 补丁 119）：根页“文件/播放列表/视频插件”逐项可进；类型/地区/年份/演员/导演/专辑/艺术家/标签分类目录按 OK 正常进入；电影集详情、视频版本条目正常；不再出现空详情或点击无反应。
8. **观看标签/默认图标**（R231 皮肤 rc169）：根页右侧无裸 `%`/空“已观看”；无 150 次 `Default*.png` missing texture 日志。
9. **TinyPPI 8099 / selftest v6.0**：全新 profile 默认监听；旧 profile 迁移标记；用户手动关闭后 20j-6 记 INFO 不 FAIL。
10. **日志降噪**：无 `Player.GetItem failed: Invalid params`、无 JSONRPC 枚举刷屏、无 `CLibInputKeyboard::GetRepeat` ENOSYS、无 `sources.xml` 空标签 debug、无字幕目录 404 噪声、无 `installaddon` 空参报错。

### 日志采集与脱敏

- 采集 `kodi.log`、`kodi.old.log`、`kodi_crashlog_*.log`、`dune-control.log`、`dune-selftest` 输出、`dmesg`；如 WB 构建允许，保留一次 `dune-selftest` 完整结果。
- 对外转发前脱敏序列号、MAC、令牌/签名 URL、默认 Web 口令。

## 回滚与风险边界

- 本轮无数据库 schema 与配置文件格式改动，无新增插件/补丁；最小回滚为回退本提交（恢复 beta88 口径）并重建，或仅回退补丁 102/101.50/109/113 的对应 hunk（注意 21 补丁应用顺序与 hunk 行号需一并恢复）。
- Emby WebSocket `swap` 与 FastVFS 条件简化均不改变对外行为；若真机出现同步异常，优先采集完整 `kodi.log` 与 Emby 服务端请求日志定位，不要直接回退 `outMessage.swap` 后再保留 moved-from `clear()` 旧代码。
- 本机 TSan 结果受 LLVM 14 缺 `pthread_cond_clockwait` 拦截影响，已用临时兼容 shim 验证；该 shim 不进入仓库/镜像，WB 若在更新 LLVM 上直接运行 TSan 应无需 shim。
