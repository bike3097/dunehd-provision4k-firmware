# R211 ISO/MKV 缓存链路审计与起播、播放卡顿修复报告

日期：2026-12-22  
源码提交：`cce937e4f5`（R211 源码；docs 提交在其后）  
目标版本：固件 `1.0.1R1beta74`（由 beta73 升版）、皮肤 `2.0.0~rc166`（不变）、Kodi 补丁 `101.50 → 109`（+ dovi，新增 `kodi-109-r211-fastvfs-iso-stream.patch`）、`script.dune-control 1.0.14`（不变）、FilteredMovies `1.6.7 + 0007`（不变）、dune-selftest `v5.2`（不变）  
关联：用户 2026-12-21 两个日志 `kodi.old.log`（1045 行，18:14 启动）、`kodi.log`（735 行，19:57 启动），均为 `1.0.1R1beta71` 旧构建；`docs/fix/R210_skin_cleanup.md`、`docs/wb-followup-R211.md`、`docs/fix/patches/R192-iso-playback.patch`

## 一、结论

两个日志来自 beta71（Kodi 21.3 / `e0614d7a…`，2026-12-21 14:43 编译），不是当前源码，但完整复现了 ISO 播放慢、播放卡顿与无声链路：

1. **MKV 只走 FastVFS 一层缓存**；**ISO 确实同时走了 FastVFS 与 Kodi 内置 `CBlurayIsoCache` 双层缓存**（FastVFS 100MB RingBuffer + 100MB 2MB 块 LRU；`CBlurayIsoCache` 默认 256KB 页 / 64MB 总量 / 前向预读 1 页）。日志 `New Cache GUI Settings: Buffer Mode: 4 / Memory Size: 256 MB / Read Factor: 4.00 x / Chunk Size: 2097152 bytes` 只是 Kodi 配置；FastVFS 命中 URL 在 `File.cpp` 会清 `READ_CACHED` 并绕过 `CFileCache`，ISO 的 `CDVDInputStreamFile` 又使用 `READ_NO_CACHE`，所以**没有**套 Kodi `CFileCache`，问题在 FastVFS 与 `CBlurayIsoCache` 两层。
2. **ISO 起播慢**：FastVFS 首读对 ISO 做内联阻塞尾块预取 479–553ms（预取尾块与 libbluray 实际读取偏移并不一致），且每个 LRU miss 都启动/重置流式 Worker；libbluray 初始化读取 UDF/元数据跨度极大，日志中 `worker reset` 连续触发，导致打开到音频解码约 4.5–7.8 秒。
3. **ISO 播放卡顿/抢占**：`ActiveAreaDetector` 对 `.iso/.img` 走 `udf://.../BDMV/STREAM` 选最大 `.m2ts`，在 5%~88% 多点连续 ffmpeg seek 解码；它创建第二条 FastVFS 会话（第二路 `FastVFS: opened` + 独立 Worker），播放期间每隔约 0.6–4 秒触发大量 `worker reset`，与主播放争抢连接、带宽与 LRU，并反复刷 `FastVFS: open failed`、`GetDirectory - Error getting udf://...`、`ScanFileForActiveArea ... no scannable .m2ts`。
4. **R192 修复未进官方补丁序列**：`docs/fix/patches/R192-iso-playback.patch` 里的 PSR15 音频能力、跳过 ISO ActiveArea 扫描、`RenderManager` discSource 纳入 iso/img 三项 Kodi C++ 修复，beta73 构建回执只列 `101.50→108+dovi`，fork 基线中仍是旧逻辑（PSR15 依赖电视 EDID 输出 0x0001，ActiveAreaDetector 仍有 ISO UDF 分支）。

**已通过新增 `kodi-109-r211-fastvfs-iso-stream.patch`（7 个文件）修复上述问题，并把 R192 的 C++ 修复正式合入官方补丁序列**；MKV 链路与非 FastVFS 源（本地/SMB 等）行为保持不变。本地全部离线门禁与 FastVFS harness 已通过；实际交叉编译、镜像构建与真机验收由 WB 执行（见交接单）。

## 二、日志审计证据

| 证据 | 日志位置/内容 | 结论 |
|---|---|---|
| 旧构建 | 两日志第 2–5 行：`1.0.1R1beta71`，Kodi 21.3 `e0614d7a…` | 日志不是当前 beta73 源码产物，但可定位链路缺陷 |
| Kodi 全局缓存配置 | 两日志第 44 行：`Buffer Mode: 4 / Memory Size: 256 MB / Read Factor: 4.00 x / Chunk Size: 2097152 bytes` | 仅配置记录；FastVFS 命中 URL 已绕开 `CFileCache`，不是双层来源 |
| ISO 打开（91,409,088,512 字节） | `kodi.old.log` 518（18:37:52）、623（18:40:03）、955（19:40:40） | 走 `emby://play/*.iso`，每条均打印 `enable Bluray ISO cache` |
| ISO 打开（39,001,391,104 字节） | `kodi.old.log` 729（18:56:51 `http://192.168.1.9:5211/api/strm/...bluray.iso`） | 同上，内置 ISO cache 启用 |
| ISO 打开（59,035,877,376 字节） | `kodi.log` 642（21:11:29 `...bluray.iso`） | 同上；21:11:27 开始打开到 21:11:32.2 音频解码约 4.5s |
| `CBlurayIsoCache` 统计 | `kodi.log` 21:13:21 stop：`98757 reads, 100155 pageHits / 99 pageMisses, 2253 pfLoads (0 failed), 2012 evicts`；`kodi.old.log` 18:37：`26590 reads, 26853 pageHits / 115 pageMisses, 566 pfLoads, 333 evicts`；18:40：`73478 reads, 74327 pageHits / 261 pageMisses, 1662 pfLoads, 1431 evicts` | 预读加载(pfLoads)/驱逐(evicts)远高于同步 pageMisses，说明 256KB 页缓存在 FastVFS 之上重复拷贝、抖动 |
| ISO 首读阻塞 | `kodi.log` 21:11:28.315 tail 59,032,731,648 → 21:11:29.345 2MB → 29.751 28MB → 30.384 16MB → 31.098 656MB 连续 `worker reset`；`kodi.old.log` 18:56:50 打开 39GB ISO 至 18:56:56.008 才探测 `[mpegts]`、18:56:57.87 音频解码，50.6–55.5s 内 8 次 reset | 尾块预取阻塞 479–553ms（且目标尾块与后续实际读取偏移不一致）+ 初始化阶段反复 reset |
| ActiveArea 第二路 FastVFS | 日志第二路 `FastVFS: opened` + 独立 Worker；`GetDirectory - Error getting udf://.../BDMV/STREAM`、`ScanFileForActiveArea ... no scannable .m2ts`、多次 `FastVFS: open failed` | libbluray 主播放之外 ActiveAreaDetector 另开 FastVFS 会话扫描 ISO，播放期间持续 seek/reset 抢占带宽 |
| MKV 仅一层 | `kodi.old.log` 19:24 播放 90GB MKV 两次 `opened iso=0 orig_ext=mkv`；`kodi.log` 19:58 12.7GB / 44.7GB MKV 只有 FastVFS open/close，无 `CBlurayIsoCache` / `enable Bluray ISO cache` | MKV 无内置 ISO cache 叠加，保留原有 FastVFS 尾块预取（466–944ms，与头部 Worker 并行） |

> 联网资料核对：Kodi Wiki Caching 与 Kodi 论坛关于 Bluray ISO 不走 `CFileCache`、应避免双层缓存的讨论，支持“FastVFS 接管时 ISO 只保留一层 VFS 缓存”的修复方向。

## 三、修复内容（Kodi 补丁 109：7 个文件）

| 文件 | 修改 | 解决的问题 |
|---|---|---|
| `xbmc/cores/VideoPlayer/DVDInputStreams/DVDInputStreamFile.h/.cpp` | 新增 `bool IsFastVFS() const`，通过 `dynamic_cast<CFastCurlFile*>(m_pFile->GetImplementation())` 判断底层是否 FastVFS | 让 Bluray 输入层准确识别 FastVFS 接管源 |
| `xbmc/cores/VideoPlayer/DVDInputStreams/DVDInputStreamBluray.cpp` | ① `OpenStream()` 取得 `sourceLength` 后若 `m_pstream->IsFastVFS()`，日志 `CDVDInputStreamBluray::OpenStream - skip Bluray ISO cache: FastVFS already buffers source ({} bytes)` 并直接返回，**跳过 `CBlurayIsoCache`**；非 FastVFS 源仍保留内置缓存。② 合入 R192 `ApplyAudioCapability()`：PSR15 固定声明完整蓝光解码集合，日志 `audio capability PSR15 0x{:04x} (full decoder set; HDMI sink aud_cap valid={})`，不再由电视 EDID 输出 0x0001 | ISO 双层缓存；蓝光音频能力协商不足导致无声 |
| `xbmc/cores/VideoPlayer/VideoRenderers/ActiveAreaDetector.cpp` | 合入 R192：`ScanFileForActiveArea()` 对 `.iso|.img` 或 `udf://` 直接返回 `out.reason="unsupported-iso"`，日志 `skipping ISO/UDF active-area scan: {}`；`RunOneScan()` 的 `!result.valid` 分支识别后设 `m_consecFailedScans=20`、`m_periodicEnabled=false` 停周期重试 | 去掉播放期间第二路 FastVFS + ffmpeg 多点扫描引发的卡顿/争抢 |
| `xbmc/cores/VideoPlayer/VideoRenderers/RenderManager.cpp` | 合入 R192：include `URIUtils.h`，`discSource = StartsWith(filePath, "bluray://") || URIUtils::HasExtension(filePath, ".iso|.img")` | ISO/IMG 正确按光盘源处理渲染/黑边策略 |
| `xbmc/filesystem/StreamFast/CurlBuffer.h/.cpp` | ISO 专用直取模式（MKV 不变）：新增 `FetchBlockDirect()`（独立 `m_direct_fetch_mutex` + 连接池 handle，只取单个 2MB LRU 块并校验长度后写入 LRU）、`m_last_lru_block`、`m_stat_direct_fetch_ok/fail`、`m_logged_iso_direct`；`Read()` ISO 分支：首读日志 `ISO direct-range mode active (tail prefetch skipped, lazy sequential worker)`；随机 miss 直取不启动/重置 Worker；仅相邻块（`block_num == prev_block + 1`）或直取失败时走 Worker 路径；跳过 ISO 阻塞尾块预取（仅 MKV/video 保留）；`m_has_error` 时主动触发 reset 唤醒等待中的 Worker；`Seek()` 对 ISO 不再预触发 Worker reset；summary 新增 `direct=%llu direct_fail=%llu` 并清空统计 | ISO 起播慢、初始化阶段大量 worker reset、随机读打断顺序预读 |
| `kodi-109` 与 R192 关系 | 109 已包含 R192 的全部 Kodi C++ 修复 | WB 无需也不能再重复应用 `docs/fix/patches/R192-iso-playback.patch`，避免冲突/重复 |

## 四、行为对比

| 场景 | 修复前（beta71/beta73 基線） | 修复后（补丁 109） |
|---|---|---|
| Emby/HTTP ISO 缓存 | FastVFS + `CBlurayIsoCache` 双层 | 仅 FastVFS 一层（日志出现 `skip Bluray ISO cache`，无 `CBlurayIsoCache::Start/Stop` 统计） |
| ISO 首读/起播 | 内联尾块预取阻塞 0.5~1s；每次 LRU miss 重置 Worker | 跳过阻塞尾预取；首块/随机元数据 2MB 直取；不启动 Worker |
| ISO 顺序播放 | Worker 顺序预读，但被随机读/ActiveArea 频繁 reset | 连续相邻块才启动/跟随 Worker；随机读直取不打断 Worker（harness 断言 `resets=0 direct=2`） |
| ISO ActiveArea 扫描 | 第二路 FastVFS + ffmpeg 5%~88% seek 扫描 | 直接跳过（`skipping ISO/UDF active-area scan`），不再有第二路会话 |
| MKV | FastVFS 顺序预读 + 尾块预取 | 不变（`tail prefetch ok mode=mkv/video`，harness 保留 MKV 尾预取断言） |
| 非 FastVFS 源（本地/SMB/NFS 等） | `CBlurayIsoCache` 启用 | 不变，仍启用 `CBlurayIsoCache`（`IsFastVFS()` 仅对 FastVFS 接管源生效） |

## 五、验证结果（提交前实际执行）

| 门禁 | 结果 |
|---|---|
| 干净基线补丁序列 | `/home/user/audit-kodi/kodi-dune.tar.gz` 解包后按 `101.50→102→103→104→105→106→107→108→109→dovi-cmv40-compat` 全部 `patch -p1 --fuzz=0 --batch` 成功，`.rej/.orig` = 0 |
| 内置 FastVFS harness（含 109 overlay） | `bash tools/fastvfs-harness/build_and_run_builtin.sh`（用静态 libcurl 8.6.0）**PASS=68 FAIL=0**；新增断言：ISO 直取、Worker 仅相邻块启动（`worker start pos=2097152`）、远端 24MB 随机块直取后 `resets=0 direct=2`、MKV 尾预取保留、summary `direct=` 日志 |
| 独立引擎 harness | `bash tools/fastvfs-harness/build_and_run.sh`（静态 libcurl 8.6.0）**PASS=42 FAIL=0** |
| `bash scripts/lint.sh -v` | **FAIL=0 SKIP=1**（仅缺 aarch64 交叉 ASan 工具；Python/Shell/C/cppcheck/clang-tidy/ASan+UBSan/kdk 全过） |
| `bash scripts/verify-kdk --strict` | PASS：errors=0 / warnings=0 / muted=0 |
| `skin_audit.py` | 全部通过（po 260 / xml 81 / info 129 / var 92 / include 568 / texture 485 / localize 352(94) / version 1 / focus 203） |
| `verify-skin-clean.py` | PASS（字符串无死项，include 58 / media 117 / 透明误用 0 / kdk-ignore 0 / 版本一致） |
| `skin_button_contract.py` | PASS（78 checks） |
| `smoke-test-dune` | **PASS=318 FAIL=0 SKIP=113**（新增 33d R211 补丁/harness 断言与 30u beta74 发布说明断言；113 条为缺镜像/kodi.bin 的镜像级判据） |
| `compile_check_all.sh` | 本机无权威 Kodi tar 与含 `compile_commands.json` 的构建目录，**SKIP 退出码 3**；脚本已纳入 109（七补丁），实际交叉编译由 WB 构建机执行 |

## 六、P0–P3 审计记录

| 级别 | 问题 | 处理 |
|---|---|---|
| P1 | ISO 在 FastVFS 上叠加 `CBlurayIsoCache` 双层缓存，pfLoads/evicts 远高于 pageMisses | 补丁 109 `IsFastVFS()` 直接跳过内置 ISO cache；非 FastVFS 源保持原逻辑 |
| P1 | ISO 首读阻塞尾预取 + libbluray 初始化大量 `worker reset`，起播 4.5–7.8s | 109 跳过 ISO 尾预取；随机读 2MB direct-range 不启停 Worker；相邻顺序块才延迟启动 Worker |
| P1 | `ActiveAreaDetector` 对 ISO 开第二路 FastVFS + ffmpeg seek 扫描，导致播放周期性卡顿/抢占 | 109 合入 R192：跳过 ISO/UDF 扫描并停周期重试 |
| P1 | PSR15 蓝光音频能力仅声明 0x0001（依 EDID），存在无声风险；`RenderManager` discSource 未包含 iso/img | 109 合入 R192 两项修复 |
| P2 | 旧 `compile_check_all.sh` 仅校验/编译六个补丁（不含 109）；旧 smoke 硬编码六补丁字符串并把 release tag 锁在 beta73 | 已扩展到七补丁（含 109），更新 smoke 30s/30t/33d/30u 断言与 beta74 发布说明 |
| P2 | harness 原只有 4MB 文件，无 ISO 随机直取/Worker 不重置回归；无 libcurl >=7.83 的本地环境无法编译 harness | 新增 `/big.iso` 32MB 限速顺序流 + 显式区间直取测试，断言 `resets=0 direct=2`；`gen_builtin_test_tree.py` 支持 overlay 109；本地用静态 libcurl 8.6.0 跑通 |
| P3 | R192 旧补丁长期悬空，文档未说明其与 109 重叠 | 本报告与 WB 交接单明确 109 已包含 R192 C++ 修复，禁止重复应用 |
| P3 | `gen_builtin_test_tree.py` 新增 `subprocess.run` 未显式 `check=False`，pylint W1510 | 已补 `check=False`，lint 通过 |

## 七、文件清单

- 新增：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-109-r211-fastvfs-iso-stream.patch`（456 行，7 文件）
- 修改：`tools/fastvfs-harness/builtin/main.cpp`（ISO 直取/MKV/随机直取不重置 Worker/日志断言，55→68 条）
- 修改：`tools/fastvfs-harness/gen_builtin_test_tree.py`（支持 overlay 109，`check=False`）
- 修改：`tools/fastvfs-harness/build_and_run_builtin.sh`（叠加 109 到内置 harness）
- 修改：`tools/fastvfs-harness/test_server.py`（`/big.iso` 32MB 限速顺序流 + 直取区间）
- 修改：`tools/emby-r146/compile_check_all.sh`（六补丁→七补丁，纳入 109）
- 修改：`scripts/smoke-test-dune`（更新六补丁/beta73 断言，新增 33d R211 与 30u beta74 门禁）
- 修改：`projects/Amlogic-ce/devices/Amlogic-ng/options`（`DUNE_RELEASE_TAG` beta73→beta74）
- 新增：`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta74`
- 文档：`docs/fix/R211_fastvfs_iso_stream.md`、`docs/wb-followup-R211.md`

> 审计工作树 `/home/user/audit-kodi/kodi-r211` 仅本地审计用，未纳入仓库；harness 本地依赖静态 libcurl 8.6.0（`/tmp/curl86`，7.81 缺 `curl_easy_header`），仓库脚本未写死该路径。

## 八、仍需 WB / 真机闭环

1. WB 拉取最新 `coreelec-21-cpm`，按 `docs/wb-followup-R211.md` clean 构建 `1.0.1R1beta74`：Kodi 补丁必须包含并按序应用 **109**（`101.50→109+dovi`），clean 重编 `kodi.bin`；皮肤 rc166、dune-control 1.0.14、FilteredMovies 1.6.7+0007 可复用 beta73 产物。**不要再单独应用 R192 补丁**。
2. 构建后跑全套门禁（`compile_check_all.sh` 七补丁在新构建机上必须真实执行 PASS，非 SKIP；`smoke-test-dune FAIL=0`；其余 lint/kdk/skin 门禁 0 失败），并做安装树/镜像校验（见交接单）。
3. 真机升级保留用户数据后复测日志中 39GB/59GB/91GB ISO 与 90GB/44.7GB/12.7GB MKV：重点确认起播加速、播放不卡顿、声音正常，日志出现 `skip Bluray ISO cache` / `ISO direct-range mode active` / `skipping ISO/UDF active-area scan` / `PSR15 ... full decoder set`，且 `CBlurayIsoCache` 统计、第二路 ActiveArea FastVFS、ISO 批量 worker reset 消失；同时回归 beta73 音量 OSD/皮肤与 beta72 真机矩阵。