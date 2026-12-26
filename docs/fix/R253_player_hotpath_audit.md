# R253：在播播放器 / XBMC 播放链路系统性审计优化（beta100）

日期：2026-12-26
适用：CoreELEC 21 / Kodi 21.3（`coreelec-21-cpm`，基线 `e0614d7a6713369bbcfe42152223f1cdaec3dbf1`）
补丁：`kodi-131-r253-player-hotpath-audit.patch`（第 30 个内置 Kodi 补丁，叠加在补丁 130 之后）
范围：FastVFS 读取/延迟关闭、ActiveAreaDetector 黑边检测、`CVideoPlayer` 片尾 drain、播放日志热路径；未改 UI、皮肤、插件版本、内核/DTB。

## 一、审计范围与证据

对 29 补丁后的完整 Kodi 21.3 源码树逐一检查了自研播放链路：`StreamFast/CurlBuffer.*`（4133 行，RingBuffer + LRU + Range 校验 + Worker）、`FastCurlFile.*`（延迟关闭会话与 IFile 包装）、`FastVFSCompat.*`（日志与脱敏）、`ActiveAreaDetector.*`、`VideoPlayer.cpp/.h`、`DVDVideoCodecAmlogic.cpp/.h`（双轨 DTS 配对）、`BitstreamConverter*`、`ScreenshotAML.cpp`、`RenderManager.cpp`，并复核 beta96 真机日志 `/tmp/v64/kodi.log`（44,611 行 / 5.4 MiB，21:17–21:30 播放 11 段 MKV/ISO）与内核 4.9 amvideocap 源码。

本轮确认并修复 6 类问题，全部是代码可证的实际缺陷或热路径开销；没有为了凑改动重写已稳定的 R211/R238/R249/R251/R252 逻辑。

## 二、发现与修复

### 1. FastVFSLog 在级别过滤前无条件格式化、分配、脱敏
- 证据：`FastVFSLog()` 原实现先 `vsnprintf(nullptr, 0, ...)` 得到长度，再 `std::vector<char> buf(needed+1)` 第二次 `vsnprintf`，最后 `msg.assign` → `RedactUrlsInMessage`（6 种 scheme 逐位置扫描）→ `RedactSensitiveHeaders`（逐行扫描 4 个敏感头）→ 才调用 `CLog::Log()`。Kodi 的 `CLog::Log` 在 DEBUG 关闭时直接丢弃，但上面的格式化/堆分配已经发生。
- 影响：`CCurlBuffer::Read()` 每次 Kodi 256KB 读都调用 2 条 DEBUG（`Read() requested` + `LRU hit Block#`）；`Seek()`、RingBuffer 填块也各一条。beta96 日志中 FastVFS 共 31,603 行，其中 `Read() requested` 14,061 行、`LRU hit Block#` 13,964 行、`Seek() requested` 1,530 行、`RingBuffer -> LRU` 1,557 行（合计约 31,100 行，占全日志 70%）；即使用户关闭 debug，播放线程每次读取仍白做两次格式化、堆分配和脱敏。
- 修复（`FastVFSCompat.cpp`）：
  - 先映射 `log_level`，再查 `CServiceBroker::IsLoggingUp()` 与 `CServiceBroker::GetLogging().IsLogLevelLogged(log_level)`，不记录直接返回，零格式化零分配。
  - 常见日志改走 512 字节栈缓冲 `char stack_buf[512]` 单次 `vsnprintf`；仅当 `needed >= 512` 时用 `va_copy` 的 `ap2` 走堆缓冲，省掉常见日志的 vector 分配与第二次格式化。
  - `IsLoggingUp()` 同时修复 R150 审计遗留的退出时序风险：`DeferredSessions` 静态析构可能在 `CServiceBroker::DestroyLogging()` 之后调用 `buffer->Close()` → `FastVFSLog()`，旧代码会取到已销毁的 `CLog` 单例；现在日志已销毁时直接返回。
  - 敏感头表在原有 `Authorization`/`Proxy-Authorization`/`Cookie`/`Set-Cookie` 基础上补充 `X-Emby-Token`、`X-MediaBrowser-Token`，防止 DEBUG 抓头泄露 Emby 令牌。

### 2. FastVFS DEBUG 热路径刷屏
- 删除 `Read()` 的 `Read() requested` 与每命中一条 `LRU hit Block#`、`Seek()` 的每次 `Seek() requested`、RingBuffer 每块 `RingBuffer -> LRU`。按 beta96 样本可少约 3.1 万行日志（44,611 → 约 1.3 万行），显著降低 debug 播放时同步文件写入、SD 卡/emmc I/O 与日志轮转压力；正常 INFO 级别下这些行本来也不可见。
- 保留：`opened size=...`、`worker start/reset`、`LRU first hit`、`LRU first fill`、`tail prefetch ok/failed`、所有 WARNING/ERROR，以及关闭时 `summary reads=... bytes=... seeks=... lru_hit=... resets=...` 统计；诊断信息未丢失，只是不再每次读/每次 seek 输出。

### 3. DeferredSessions 持锁 join 阻塞 UI
- 证据：`FastCurlFile.cpp` 中 `DeferredSessions::Put()` 在同 key 替换和超过 4 个会话驱逐时，直接持 `m_mutex` 调用 `it->second.buffer->Close()` 再 `delete`；`CleanupLoop()` 同样持锁调用 `Close`。`CCurlBuffer::Close()` 会置停止标志并 `join()` Worker；如果 Worker 正在 curl connect（`CURLOPT_CONNECTTIMEOUT=10`）或低速超时（15s）的网络请求中，join 可能耗时数秒到十余秒。
- 影响：期间 UI 线程的 `CFastCurlFile::Open()` → `DeferredSessions::Take()` 或 `Close()` → `Put()` 都要抢同一把 `m_mutex`，切换影片/重开同 URL 时出现无界面的 10 秒级卡顿。
- 修复：`CachedSession::buffer` 改为 `std::unique_ptr<CCurlBuffer>`；`Put()` 在锁内只把旧/被驱逐缓冲 move 到局部 `retired` vector，解锁后再 `retired.clear()` 触发 Close/join；`CleanupLoop()` 每轮在锁内摘出过期会话到局部 `expired`，解锁后 `expired.clear()`；析构函数锁内只置 `m_running=false`、move 出线程对象与剩余缓冲，解锁后 `notify_all()` → join 清理线程 → 回收缓冲。`Take()` 返回 `std::unique_ptr<CCurlBuffer>`，`Open()` 直接 move 进 `m_buffer`。

### 4. CFastCurlFile::Stat URL 归属
- 旧实现只要 `m_opened && m_buffer` 就返回当前流 `GetLength()/IsDirectory()/mtime`，不比对传入 `url`。同一 `CFastCurlFile` 对象上查询其他 URL 时会把当前文件大小/模式错报成新 URL 的 `stat`。修复为 `if (m_opened && m_buffer && m_url == url.Get())`；其他 URL 继续走独立 HEAD/GET 探测，行为与未打开实例一致。

### 5. ActiveAreaDetector 渲染热路径锁与稳定 L5 后台扫描
- 手动宽高比：`TryGetActiveArea()` 每帧由 RenderManager 调用（约 24–60 次/秒，部分路径每帧 2 次），旧 `ApplyManualAspect()` 每次都锁 `m_mutex`、拷贝 `m_manualAspect` 字符串并调用 `ParseAspectRatio()`。改为 `SetManualAspect()` 在设置变化时解析一次，把 `aspect*1000` 存入 `std::atomic<uint32_t> m_manualAspectX1000{0}`（0 表示 auto/无效）；`ApplyManualAspect()` 仅一次 atomic load，不再加锁；解析规则保持原 6 种字符串映射不变。
- 稳定 L5 跳过周期扫描：`ThreadProc()` 原先在稳定且 periodicEnabled=false 时仍每 15 秒经 `ScanFileForActiveArea` 打开文件、seek、解码一帧；L5 可用的 Dolby Vision 片源其有效区域由元数据精确给出。本轮在 `m_stable && m_l5Available && !m_variableAR && !m_havePending && !l5Scan` 时跳过周期性文件扫描，仅保留 `NotifyL5Transition()` 触发的 3 次 L5 过渡批次（`l5Scan=true`）和 overlay 事件唤醒。L5 变为不可用时下一轮心跳自然恢复扫描，ISO/FastVFS 的 `m_permanentSkip` 逻辑不变。

### 6. EOF drain watchdog 覆盖 decoder-only drain
- `CVideoPlayer::IsWaitingForVideoDrainAtEof()` 的 5 秒计时器原先仅在 `waitingForRender`（`HasFutureFrame || IsOutputPictureInFlight`）时启动。若解码器处于 `!HasData() && IsInited() && !IsEOS()`（`waitingForVideoEof=true`）但已无在途渲染帧，函数直接返回 `true`，计时器从未启动，`HandleReadPacketEndOfStream()` 会以 100ms 循环永久等待——与 R251 修的 FEL ISO `waitingForRender` 循环是同一函数的另一条漏网路径。
- 修复：`const bool waitingForDrain = waitingForRender || waitingForVideoEof;` 统一启动/检查 5 秒看门狗；超时仍输出 `EOF render-drain wait exceeded`、清空 `m_eofRenderWaitStart` 并 `return false`；未超时路径与 R251 的最终 return 语义保持。

## 三、未改动/排除项

- R211/R238/R249/R251/R252 已验证逻辑（LRU Range 200/206/Content-Range 校验、ISO 直取、双轨 DTS 配对、SetCaching 守卫、EOF waitingForRender 修复、截屏 AT_END）保持原样。
- 未把 `FastVFS` 的 2MB 块完整等待改成短读流式返回：`CDVDInputStreamFile::Read` 注释明确“不支持非完整读”，libbluray `ReadBlocksDirect` 按 `Read()/2048` 计块，短读会破坏 ISO 块对齐，保留整块语义。
- 未改 `CLog` 全局级别、未改皮肤/插件/selftest、未改内核 CEC/Audio 噪声（beta96 中 ActiveAE 停播瞬间重开、Emby WebSocket 停播 curl 56、CEC TX FAIL 均非播放卡顿主因）。

## 四、验证

- 在权威基线 `e0614d7a` 解包树按 `compile_check_all.sh` 顺序零 fuzz 应用全部 30 个补丁：全部成功，0 个 `.rej/.orig`。
- `FastVFSCompat.cpp` 在独立桩环境（`-std=c++17 -Wall -Wextra -Werror`）编译并执行 3 条用例：URL userinfo/query/协议选项脱敏、Authorization/Cookie/X-Emby-Token 脱敏、>512 字节长消息堆路径完整输出，退出 0。
- `CurlBuffer.cpp`/`FastCurlFile.cpp` 用新 libcurl 头（临时声明 `curl_easy_header` 等）在提取后的内置源码树上 `g++ -std=c++17 -Wall -Wextra -fsyntax-only` 通过（本机 libcurl 7.81 < 7.83，完整 harness 运行与链接由 WB 执行）。
- 两轮 `scripts/lint.sh`、`scripts/smoke-test-dune` 记录见 `docs/fix/R253_checks_push_log.md`；真实 aarch64 交叉编译、镜像打包与真机验证见 `docs/wb-followup-R253.md`。

## 五、回滚

只需删除补丁 131 并把补丁序列退回 29（`compile_check_all.sh` 移出 P_R253、README/门禁恢复 29 补丁口径），即可回到 R252/beta99 源码状态；补丁 131 不改前序补丁文件，不改数据结构/配置/数据库/皮肤，无迁移成本。