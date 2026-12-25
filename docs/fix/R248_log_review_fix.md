# R248：beta95 真机日志复查与一次性修复

- 日期：2026-12-25
- 版本：`1.0.1R1beta96`（已 WB 构建发布，见 `docs/fix/BETA96_WB_BUILD_RECEIPT.md`）
- 日志：`dune-logs-v6.3-20261225_190922.tar.gz`（beta95 / R247，`dune-selftest v6.3`、`skin.bluray 2.0.0~rc171`）
- 补丁：新增 `kodi-126-r248-skip-emby-thumb-probe.patch`、`kodi-127-r248-fastvfs-video-parallel-prefetch.patch`、FilteredMovies `0010-filteredmovies-r248-search-fade-fix.patch`；修改 `kodi-102-native-emby.patch` 一条告警降级；内置 Kodi 补丁 26 → 28
- 组件：FilteredMovies `1.6.8`、皮肤 `2.0.0~rc172`、`dune-features 1.0.12`、`dune-selftest v6.4`、`script.dune-control 1.0.16` 不变

## 1. 日志证据与根因

| 用户反馈 | 日志证据 | 根因 | 修复 |
| --- | --- | --- | --- |
| 播放影片仍卡；进入海报墙按返回回主界面卡顿 | `CVideoThumbLoader::LoadItemLookup` 对每部 `emby://play/N` 逐项探测；后台 `BackgroundLoader` 出现 253 次 `CEmbyFile: playing Emby item`（多线程 T:4722/T:4817/T:5308/T:5377），实际打开 115CDN 播放流并探测 17GB MKV；19:07:30 Back 后线程到 19:07:35.424 才退出（0.8–4.7s）；日志伴随多线程 `Using codec: HEVC` / `swrate 100–195%` 干扰与退出登录后 67 条 `failed to resolve Emby playback URL` | 海报墙缩略图加载对 `emby://` 条目执行流探测，后台打开完整远程播放流，抢占 115CDN 带宽/CPU 并拖住返回 | 补丁 126：`LoadItemLookup` 入口跳过 `emby://` 并打一次 `CVideoThumbLoader: skip emby:// stream probe (R248)`（DEBUG）；补丁 102 将 `no Emby session for image` 降为 DEBUG |
| 播放影片仍卡（4K MKV/MP4/TS） | 93 条 FastVFS summary 全为 `orig_ext=mkv/mp4/ts` 且 `prefetch_ok=0` | R247 并行预取仅绑定 `m_is_iso`，非 ISO 大视频仍是单连接 Worker | 补丁 127：`IsParallelPrefetchEligible()` 与顺序读门控改为 `m_is_video`（>=64MB 且支持 Range 的 ISO/MKV/MP4/TS），日志改 `video parallel prefetch active/degraded`，保留 4 连接、4MB 分块、48MB 窗口、3 次失败降级、Seek epoch 重定位 |
| 筛选页搜索不弹键盘 | FilteredMovies `window_handler.py` 调用 `Dialog().input(_loc(32055), default=current)` 与 `input(_loc(32061), default=time.strftime(...))` | Kodi `Dialog.input` 关键字参数应为 `defaultt`，`default` 触发 TypeError，键盘/预设输入直接失败 | FilteredMovies 补丁 0010：改位置参数 `input(label, current)` / `input(label, time.strftime(...))` |
| 筛选后海报墙空白 | `Custom_5111_MovieFilter.xml` 中 panel 绑定 `MFG.IsRefreshing` 的条件 fade（100→0）在属性变 false 后未恢复 | 刷新属性驱动的淡出动画把 panel opacity 留在 0；顶部筛选条与计数仍显示 | 补丁 0010：删除该条件 fade 及 Python `MFG.IsRefreshing` set/clear；保留 clear+reload 刷新 |
| VideoOSD 时间码偏移 | 左时间 `00:00:36` 落在蓝框右侧外，右时间正常 | `VideoOSD.xml` 左右时间标签与 148px 底片不同 x/宽且未居中 | 皮肤 rc172：左右标签改为与底片同 x/宽并 `align=center aligny=center`（左 x=210，右 x=1562，y=812 h=32，w=148），仍显示 `hh:mm:ss` |
| 点剧库进插件页 | 19:02:35 / 19:08:19 点击后 `Init AddonBrowser(10040)`；设备未装/未启用 `plugin.video.juku`，命中 `cond2 !System.AddonIsEnabled` 回退 `ActivateWindow(AddonBrowser)` | Home.xml 剧库槽位回退目标是插件管理页 | 皮肤 rc172：7 个槽位改为 `ActivateWindow(Videos,plugin://plugin.video.juku/?action=category&typeId=2&page=1,return)`，未启用回退 `ActivateWindow(Videos,videodb://tvshows/titles/,return)`，不再 `RunAddon`/`AddonBrowser` |
| 日志缺失贴图 | 8 个 `DefaultAddon*.png`（InfoProvider/LookAndFeel/PVRClient/Inputstream/Repository/Service/AudioDecoder/Program）各 2 次 missing texture | 皮肤 media 缺这 8 个默认插件图标 | 新增 8 个 128×128 RGBA 图标，`verify-skin-clean.py` 白名单同步，media 共 158 个 |
| 自检 decoder timeout 误报 | `decoder timeout - elf:[29165ms]` 出现在 19:00:25.269，紧随 24.897 stop / 25.197 `CloseFile` | 停播 flush 期间的超时被计为播放故障 | selftest v6.4：`_cnt_timeout_effective` 排除 `CVideoPlayer::CloseFile` 后 2 秒内 timeout；新增 20q 核验 R248 标记、无 `LoadItemLookup.*emby://play`、`video parallel prefetch active`、OSD 对齐 |

## 2. 其他日志项复核

- `requested setting (emby.*) was not found` 7 行：设置尚未生成时的读缺省，未引发功能异常，未改动。
- 19:06:28 两轮 Emby background full sync（紧随 server scan）：对应用户登录/手动同步排队任务，非循环触发，未改。
- `bluray_custom.jpg`、`script.dune-control not found locally`、`service.coreelec.settings not found locally`、`JSONRPC bind IPv4`：既有环境/启动时序信息，本轮未改。
- 本次 playback 日志无 ISO 样本；R247 ISO 并行预取保留并统一归到 `m_is_video` 下。
- “更多”菜单用户已确认解决，未改动。

## 3. 验证与门禁

- `scripts/verify-addon-filteredmovies --tarball sources/kodi-addon-filteredmovies/fm.tar.gz`：全部 PASS（含 0010/R248 断言，补丁应用数 >=10）。
- `scripts/verify-skin-clean.py` PASS（media 158）；`scripts/skin_button_contract.py` PASS(78)；`skin_audit.py` 通过。
- `scripts/smoke-test-dune`、`scripts/lint.sh -v`、`verify-kdk --strict` 结果见 `docs/fix/R248_checks_push_log.md`。
- WB 构建机具备 Kodi 基线 tar（`sources/kodi/kodi-e0614d7a6713369bbcfe42152223f1cdaec3dbf1.tar.gz`）、`build.DuneHD-Amlogic-ng.arm-21` 构建树与 `compile_commands.json`、aarch64 工具链与 libcurl 8.5.0；已实跑 `compile_check_all.sh`（真实 PASS，46/46）、`tools/fastvfs-harness/build_and_run_builtin.sh`（PASS=84 FAIL=0）与增量 aarch64 交叉编译（release/mkimage exit 0）；真机验收由用户按 `docs/wb-followup-R248.md` 回归矩阵执行。
