# R247：蓝光原盘（4K UHD ISO）播放卡顿 —— FastVFS ISO 多连接并行预取

- 日期：2026-12-25
- 版本：`1.0.1R1beta95`（源码，未 WB 构建）
- 补丁：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-125-r247-fastvfs-iso-parallel-prefetch.patch`
- 影响文件：`xbmc/filesystem/StreamFast/CurlBuffer.cpp`、`xbmc/filesystem/StreamFast/CurlBuffer.h`
- 组件版本：皮肤 `2.0.0~rc171`、`script.dune-control 1.0.16`、`dune-features 1.0.11`、`dune-selftest v6.3` 均不变；仅需重编 `kodi.bin`

## 1. 日志复查（dune-logs-v6.2-20261224_203852.tar.gz）

日志包来源为 beta92（`dune-selftest v6.2`、`skin.bluray rc169`、`script.dune-control 1.0.15`）。`kodi.log` 为 20:31–20:39 会话，`kodi.old.log` 为 18:44–19:02 的 beta91 会话。

| 证据 | kodi.old.log（beta91） | kodi.log（beta92） |
| --- | --- | --- |
| 4K UHD 原盘 | `贼巢 (2018) 2160p TrueHD Atmos.bluray.iso`，95.9GB | 同一 ISO，STRM 302 → 115CDN 直链 |
| FastVFS 吞吐 | `summary reads=1343 bytes=352059392 seeks=269 lru_hit=1382 lru_miss=137 ring_fill=134 elapsed_ms=50096`，约 5.6MB/s | 块 4→265（2MB/块，约 512MB）历时约 126s，平均约 4.4MB/s；单块 `FetchBlockDirect` 1129/1202/1547ms 多次出现，其余 187–606ms |
| 播放表现 | 50s 内 6 次 `CAMLCodec::GetPicture ... decoder timeout` | 块之间 2.4–5.2s 空窗；20:38:35 `decoder timeout`（`ok_total=1054`），随后 `AMLCodec::Reset #1` |
| 对照 | 同片 `贼巢2` 约 5.8MB/s，`ring_fill=305`/约 110s | `黑鹰坠落 2160p TrueHD Atmos.mkv` 约 456MB/42s（约 10.9MB/s）无 timeout；`FEL RPU_EL测试.mkv` 正常；`FEL RPU_EL测试.iso` 171MB 短测平均 8.35MB/s，其 3 次 timeout 属于 R238 修复范围（双轨 BL/EL 错位配对，beta92 早于 beta93/94） |

计算口径：95.9GB 正片约 140 分钟，平均码率约 11.4MB/s；4K UHD 原盘峰值码率更高。设备侧仅 `wlan0` 5G 80MHz ch36（RSSI -61）工作，`eth0` 在 dmesg 中 link not ready，无有线网口。115CDN 单条 Range 连接在本机实测 3~8MB/s，低于持续码率需求，FastVFS 单连接 Worker 预读长期追不上播放，RingBuffer 近空时触发解码等待超时，表现为卡顿和间歇卡死。

其余日志项复核结论：

- `FastVFS: Read deadlock prevention - dropping 2097152 bytes` 刷屏（beta92 326 行、beta91 1262 行）已在 R238 改为 `m_stat_lazy_prune`/summary `prune=N`，本轮不重复处理。
- `dune-control.log` 无 ERROR/WARN；`dovi5.log` 已加载；dmesg 无相关 vdec/HEVC/Dolby Vision 异常。
- 自检 `dune-selftest v6.2` 两项 FAIL：验收 4 `decoder timeout` 15 行、R232 默认 `sources.xml` 缺 `programs/files/games`。前者已由 R238/R246 链路处理并在 beta93/94 验证，后者 R238 已修；本轮不重复立项。
- 音频、TinyPPI 轮询刷屏、截屏花屏等属于 beta93/94 已处理项，本轮未改其代码。

## 2. 根因与审计结论

R211 将 ISO 播放切换为“随机块 Range 直取 + 顺序播放由单个 Worker 流式预读写入 RingBuffer/LRU”；`SetupWorkerDownloadOptions()` 只发送一条 `Range: start-` 请求，单条 115CDN 连接吞吐上限决定持续预读速度。R238 的 DTS 配对修复解决的是双轨 BL/EL 解码顺序错位导致的花屏/timeout，不改变供数速率；因此 R238 之后 4K UHD 原盘仍会因吞吐不足卡顿。

仅增大 RingBuffer 或 LRU 只能吸收短时抖动，无法把 3~8MB/s 的单连接变成 >11.4MB/s 的持续供给；需要在不改变 ISO 随机访问语义和既有降级路径的前提下，为顺序播放增加并发 Range 预取。

审计范围同时覆盖：

- `CCurlBuffer::Read()`：LRU 命中、块切换、direct-range 分支、旧 Worker 回退；
- `FetchBlockDirect()` / `DownloadRange()`：Range 请求头、HTTP 错误页拒收、重试与取消；
- `Close()` / `ResetForReuse()` / `Open()`：DeferredSessions 与 buffer 复用生命周期；
- `CFastCurlFile`：ISO 全加速关闭进入 DeferredSessions 的行为不变；
- `FastVFSLog` 与 summary：新增字段保持既有前缀和断言子串兼容。

## 3. 修复内容

### 3.1 启用边界

仅当 `IsParallelPrefetchEligible()` 同时满足以下条件时启用：

- `m_is_iso == true`；
- `m_support_range == true`（服务端支持字节 Range）；
- `total_size >= 64MB`（`kPrefetchMinFileBytes`）；
- `m_parallel_prefetch_conns >= 2`（默认 4，上限 8）。

MKV/MP4、小 ISO（<64MB）、非 Range 流、Emby 本地代理读等全部走 R211/R238 原路径；`Read()` 里的顺序块判断也只在 eligible ISO 上生效，因此既有 MKV 尾预取和 direct 统计不变。

### 3.2 并行预取状态机（CurlBuffer.h / CurlBuffer.cpp）

- 启动条件：eligible ISO 连续顺序推进 3 个 2MB 块（streak >= 2），由 `Read()` 调用 `StartPrefetch(m_read_hint_block)`；从当前块所在 chunk 起算（floor，含当前块），避免当前块已在途时重复请求。
- 线程池：默认 4 条线程（`m_parallel_prefetch_conns = 4`），每条线程独立 `curl_easy_init()` handle，循环领取下一个 chunk；每次 `DownloadRange(url, start, 4MB, ..., &cancel_ctx)`。
- 分块与窗口：`kPrefetchChunkBlocks = 2`（2×2MB LRU 块 = 4MB/请求）；`kPrefetchWindowBlocks = 24`（48MB 窗口）；LRU 总容量 50 块 = 100MB，窗口不覆盖当前读块，保留余量。每次 chunk 成功后拆成 2 个 LRU 块调用 `g_lru_cache.Put()` 并唤醒等待线程；日志正常级别 INFO：`FastVFS: ISO parallel prefetch active conns=4 chunk=4MB window=48MB`、每块成功/失败明细。
- 读取等待与兜底：LRU 未命中且顺序块时优先 `WaitForPrefetchedBlock(block_num, 1800ms)`；命中直接返回；超时或随机块用 R211 的 `FetchBlockDirect()` 单块直取兜底。预取未启动前只走单块直取，不提前启动单连接 Worker 空转。
- 降级：单个 chunk 失败不写入该 chunk 的 LRU 块并继续其他 chunk；失败累计达到 3 次（`kPrefetchMaxFailures`）调用 `DegradePrefetch()`：epoch 递增中止其余在途 Range、设置 `m_prefetch_degraded`，后续读取落回原单连接 Worker 路径；WARNING 日志 `FastVFS: ISO parallel prefetch degraded (...); fallback to single Worker url=...`。取消（stop/epoch 变化）不记失败。
- Seek 重定位：`Read()` 检测到回退或跨窗口（>8 块）时调用 `RelocatePrefetch(block_num)`：epoch 递增使在途旧 Range 的进度回调立即返回中止并丢弃旧数据（`parallel prefetch chunk discarded (epoch changed)`），预取游标跳到新目标 chunk；等待中的读取立即被唤醒，不会继续等旧位置的块。
- 生命周期与取消：`RangeCancelContext{stop, epoch, expected_epoch}` 传入 `DownloadRange`，新设置的 `CURLOPT_NOPROGRESS=0` + `CURLOPT_XFERINFOFUNCTION=RangeProgressCallback` + `CURLOPT_XFERINFODATA` 让取消在传输中生效；`Close()`、`ResetForReuse()`、`Open()` 调 `StopPrefetch()` 置 stop、递增 epoch 并 join 线程。`Close()` 对全加速 ISO 仍走 DeferredSessions 延迟销毁，线程 join 在清理线程执行，不新增 GUI 线程同步阻塞点。
- 统计与日志：`LogSessionSummary` 原有字段保持不变，在 `prune=... errors=... elapsed_ms=...` 之后追加 `prefetch_ok=%llu prefetch_fail=%llu prefetch_blocks=%llu reseek=%llu url=%s`；`ResetStats()` 清零新增计数。

### 3.3 配套门禁与测试

- `tools/fastvfs-harness/test_server.py`：新增 80MB `/large.iso`（每 256KB 延迟 20ms，约 12.8MB/s/连接）与 `/stats`（返回 `max_active_large`）。
- `tools/fastvfs-harness/builtin/main.cpp`：新增 POSIX socket 查询 `/stats`（避免与 stub `CURL` 冲突）和 11 项 R247 断言：80MB ISO 打开长度、顺序读 24MB 内容校验、`Seek(64MB)` 重定位预取窗口并读校验、回退 `Seek(8MB)` 读校验、服务器观测 `max_active>=2`（实测 9）、INFO 启用日志、summary `prefetch_ok>0 prefetch_fail=0`、`reseek>0`。
- `tools/fastvfs-harness/build_and_run_builtin.sh`：叠加补丁 109、122、125 后编译运行（需 libcurl >= 7.83，本机使用静态 libcurl 8.6.0）。

### 3.4 R247 审计加固

并行预取 Range 收紧 connect 3s / total 5s / low-speed 3s，join ≤5s；预取状态改用 acquire/release/acq_rel；单次直取失败仅告警回退 Worker，降级仍限 3 次 chunk 失败，线程自退释放 curl handle。

## 4. 验证

| 验证项 | 结果 |
| --- | --- |
| 补丁 125 在 101.50+109+113+121+122 产物上 `patch -p1 --fuzz=0 --batch` | 通过，0 `.orig/.rej`，产物与开发树逐字节一致（`cmp` 通过） |
| 从补丁链重新生成 harness 树（101.50+109+122+125）并构建 | 通过 |
| FastVFS harness 普通版（仓库内补丁链生成） | `RESULT PASS=79 FAIL=0`（新增 11 项，原 68 项全过；服务器观测 `max_active=9`） |
| FastVFS harness ASan+UBSan 版 | 见 `docs/fix/R247_checks_push_log.md`（开发树 79/0；提交前按仓库补丁链再复测） |
| `cppcheck 2.13.0`（warning/performance/portability，inconclusive） | 修改后的 `CurlBuffer.cpp` 无新增告警；仅上游 `tinyxml2.h:206 uninitMemberVar` 既有 3 条 |
| `clang-tidy 14`（默认 check + clang-analyzer/bugprone/cert/performance/concurrency 集合） | 用户代码 0 条内存/并发/未初始化错误；其余为隐式整型提升等既有形状类提示，未新增风险 |
| `compile_check_all.sh` | 已登记 P_R247（26 补丁序列）；开发机缺权威 Kodi 基线 tar 与 aarch64 交叉工具链；WB 构建机已具备 `sources/kodi/kodi-e0614*.tar.gz`、`build.DuneHD-Amlogic-ng.arm-21` 构建树及 aarch64 工具链，真实全量交叉编译须在 WB 构建机完成 |

## 5. 边界与未验证项

- 开发机缺权威 Kodi 基线 tar 与 aarch64 交叉工具链；WB 构建机已具备 `sources/kodi/kodi-e0614*.tar.gz`、`build.DuneHD-Amlogic-ng.arm-21` 构建树及 aarch64 工具链，真实全量交叉编译须在 WB 构建机完成；未执行真实 Kodi/aarch64 编译和镜像构建，`compile_check_all.sh` 的真实通过结果须由 WB 在 beta95 构建机产出。
- 未在腾讯极光 4 Pro 真机播放 95.9GB 原盘，未验证实际无线环境下的持续吞吐、发热/功耗与多连接对路由器的压力；需要 WB 构建 beta95 后真机验收。
- 多连接会增加同时在途请求数（默认 4，最大 8）。若 115CDN 对同账号并发连接限流，代码在连续 3 次分块失败后自动降级单连接 Worker，行为回退到 R211；降级后的吞吐仍受单连接上限约束。日志出现 `ISO parallel prefetch degraded` 时请把完整 `kodi.log` 交回分析。
- 非 ISO 的 MKV/MP4 以及 <64MB 小 ISO 未启用并行预取，其卡顿问题不在本轮范围；如后续出现同等码率不足，再按相同边界单独评估。
- 预取线程在 `Close()` 的 DeferredSessions 清理/淘汰路径 join；预取连接已单独收紧为 connect 3s / total 5s / low-speed 3s，join 最长约 5s。DeferredSessions 淘汰/清理路径持全局锁调用 Close，可能短时阻塞打开新片，但已受此上限约束。

## 6. 回滚

1. 从 `compile_check_all.sh` 移除 `P_R247` 登记及调用，补丁总数改回 25；
2. 删除 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-125-r247-fastvfs-iso-parallel-prefetch.patch`，补丁序列回到 124 后直接接 dovi 兼容；
3. 回退 `options` 的 `DUNE_RELEASE_TAG` 与 beta95 发布说明、README、`scripts/smoke-test-dune` 中 R247 相关门禁；
4. 重编 `kodi.bin` 并回刷 beta94 镜像即可完全恢复 R238/R246 行为（无数据迁移、无配置保存格式变更）。

## 7. 真机验收要点

- 播放 95.9GB `贼巢 (2018) 2160p TrueHD Atmos.bluray.iso`（Emby → STRM 302）至少 10 分钟；
- `kodi.log` 应出现 `FastVFS: ISO parallel prefetch active conns=4 chunk=4MB window=48MB`，关闭文件后的 summary 含 `prefetch_ok>0` 且 `prefetch_fail=0`；
- 播放中不应再出现 `decoder timeout` 与长时间块空窗；快进/快退后应出现 `reseek>0` 且画面继续正常；
- 回归 MKV（`黑鹰坠落 2160p TrueHD Atmos.mkv`）、小 ISO 与暂停/继续，确认日志不出现并行预取启用行，行为与 beta94 一致；
- 若出现 `ISO parallel prefetch degraded`，记录网络环境与日志回传。