# WB 交接：beta96 / R248 beta95 真机日志复查修复

- 日期：2026-12-25
- 源码分支：`coreelec-21-cpm`
- 目标版本：`1.0.1R1beta96`（`projects/Amlogic-ce/devices/Amlogic-ng/options` 已更新）
- 本轮改动：新增 Kodi 补丁 126（`kodi-126-r248-skip-emby-thumb-probe.patch`）、127（`kodi-127-r248-fastvfs-video-parallel-prefetch.patch`）与 FilteredMovies 补丁 0010；内置 Kodi 补丁序列 26 → 28；FilteredMovies 1.6.8、皮肤 rc172、dune-features 1.0.12（dune-selftest v6.4）
- 构建影响：需重编 `kodi.bin`、重打 FilteredMovies 插件包、重打 `skin.bluray` 与 `dune-features`/自检脚本

## 1. 修复内容

针对 `dune-logs-v6.3-20261225_190922.tar.gz` 一次性处理：补丁 126 跳过 `emby://` 缩略图后台流探测，消除返回主界面卡顿和播放抢占带宽/CPU；补丁 127 将 FastVFS 4 连接并行 Range 预取扩展到 >=64MB 的 ISO/MKV/MP4/TS（保留 48MB 窗口、Seek epoch 重定位和 3 次失败降级）；FilteredMovies 0010 修复搜索/预设键盘不弹与筛选后海报墙淡出空白；皮肤 rc172 调整 OSD 左右时间码对齐，并修正剧库槽位落点为剧库分类/原生剧集库而非插件管理页；补齐 8 个 DefaultAddon 图标；selftest v6.4 排除停播 flush timeout 误报并新增 20q。

详细根因、日志证据与边界见 `docs/fix/R248_log_review_fix.md`。

## 2. 构建要求

1. 在干净 Kodi 21.3 基线上按顺序应用补丁 101.50 → 102 → … → 125 → **126 → 127** → `kodi-dovi-cmv40-compat.patch`，必须 `--fuzz=0 --batch` 零 `.rej/.orig`。`tools/emby-r146/compile_check_all.sh` 已登记 `P_R248_PROBE`（126）与 `P_R248_FASTVFS`（127），文案已更新为二十八补丁；**WB 构建机上必须实际跑通 `compile_check_all.sh` 并回执 PASS，不能以 SKIP 替代**。
2. 重编 `kodi.bin`、FilteredMovies 1.6.8（补丁 0001–0010）、皮肤 rc172、dune-features 1.0.12、dune-selftest v6.4，生成 `1.0.1R1beta96` 镜像并回填构建回执（镜像名、SHA256、编译/门禁日志）。
3. 开发机侧静态门禁与两轮 smoke 记录见 `docs/fix/R248_checks_push_log.md`；WB 构建机已具备 Kodi 基线 tar、`build.DuneHD-Amlogic-ng.arm-21` 构建树与 `compile_commands.json`、aarch64 工具链（`aarch64-linux-gnu-gcc` / `qemu-aarch64`）与 libcurl 8.5.0，已实跑 `compile_check_all.sh`（真实 PASS，46/46）、`tools/fastvfs-harness/build_and_run_builtin.sh`（PASS=84 FAIL=0）与增量 aarch64 交叉编译（release/mkimage exit 0），门禁与产物 SHA256 见 `docs/fix/BETA96_WB_BUILD_RECEIPT.md`；真机验收由用户按第 3 节回归矩阵执行。

## 3. 真机验收单（腾讯极光 4 Pro）

| 序号 | 场景 | 预期结果 | 取证 |
| --- | --- | --- | --- |
| 1 | 进入海报墙停留 ≥30 秒后按返回回主界面，重复 3 次 | 返回无 1 秒以上卡顿；`kodi.log` 出现 `CVideoThumbLoader: skip emby:// stream probe (R248)`，无 `LoadItemLookup.*emby://play`，无 `CEmbyFile: playing Emby item` 后台刷屏 | 录屏 + 完整 `kodi.log` |
| 2 | 播放 4K MKV/MP4/TS 各 ≥5 分钟（如 `黑鹰坠落 2160p TrueHD Atmos.mkv`） | 播放流畅无周期性卡顿/decoder timeout；`kodi.log` 出现 `FastVFS: video parallel prefetch active conns=4 chunk=4MB window=48MB`，summary `prefetch_ok>0 prefetch_fail=0`；无 `parallel prefetch degraded` | 录屏 + 完整 `kodi.log` |
| 3 | 播放 4K UHD ISO ≥5 分钟并快进/快退各 1 次 | 行为同 beta95（并行预取/重定位）；日志出现 `reseek>0`；无降级/无 decoder timeout | 完整 `kodi.log` |
| 4 | FilteredMovies 筛选页点击搜索、点击预设（年份/时长） | 立即弹出输入键盘/预设 Dialog，可输入确认；不再静默失败 | 录屏 |
| 5 | 设置筛选条件（如评分 6 分以下/时长 30 分钟以下并重置）后返回海报墙 | 筛选计数与下方海报墙同时显示，无空白 panel；重置可恢复全部影片 | 录屏 |
| 6 | 播放任意影片调出 VideoOSD | 左右时间码在蓝色底片内水平/垂直居中，无压边、无省略号；总时长 `hh:mm:ss` 完整 | 实拍/截屏 |
| 7 | 未安装/未启用剧库插件时点击底部“剧库”；已启用时再点 | 未启用进入原生剧集库（`videodb://tvshows/titles/`），不再进插件管理页（AddonBrowser 10040）；启用后进入剧库分类 | 录屏 + `kodi.log` 无 `Init AddonBrowser` |
| 8 | 运行 `dune-selftest` v6.4 | 无缺失 `DefaultAddon*.png` 贴图告警；20q 全部 PASS；停播后 `CloseFile` 2 秒内 timeout 不再计 FAIL | 上传日志包 |

## 4. 日志判定速查

- 补丁 126：正常应出现 `CVideoThumbLoader: skip emby:// stream probe (R248)`（DEBUG，每组会话一次）；不应出现 `LoadItemLookup` 对 `emby://play` 的后台探测。
- 补丁 127：`FastVFS: video parallel prefetch active conns=4 chunk=4MB window=48MB url=...`（INFO）；失败降级为 `FastVFS: video parallel prefetch degraded (...); fallback to single Worker`（WARNING）。
- 补丁 102：`CEmbyFile: no Emby session for image` 降为 DEBUG。
- 自检：`SELFTEST_VER="6.4"`；20q 项核验 R248。

## 5. 回滚与风险

- 回滚：去掉补丁 126/127 与 FilteredMovies 0010，皮肤回 rc171、dune-features 回 1.0.11、selftest 回 v6.3，补丁数回 26，重编并回刷 beta95；无数据库/配置迁移。
- 风险：补丁 127 将并行预取扩大到 MKV/MP4/TS 后，高码率 115CDN 并发请求增加，保留 4 连接/48MB 窗口与 3 次失败降级，真机若遇 115 限流会打印 degraded 并自动回到单连接 Worker，请回传完整日志评估。
- FilteredMovies 0010 为纯 UI/输入行为修正，不影响数据库 schema；皮肤 rc172 需确认 Kodi 缓存已刷新（清理 cached textures/皮肤缓存由升级脚本处理）。
- 不涉及：Emby 总开关/剧库独立插件安装逻辑、R247 ISO 预取参数、TinyPPI、解码器与截屏修复均未改动。
