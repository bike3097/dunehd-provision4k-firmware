# R176 FastVFS LRU / ISO / MKV 链路审计与正常级别日志补齐

日期：2026-12-20  
范围：`kodi-101.50-builtin-fastvfs.patch`、`kodi-102-native-emby.patch`、FastVFS 内置 harness、`scripts/smoke-test-dune`  
对应版本：R176（beta69 候选源码；镜像需 WB/用户自行重编）

## 1. 结论

**beta68 日志里完全没有 FastVFS 行，不是 FastVFS 没工作，而是正常日志级别把成功路径全过滤了。**

- Kodi 默认日志级别为 `Level 0`（Normal），只放行 `LOGINFO / LOGWARNING / LOGERROR`；beta68 `kodi.log` 明确有 `Disabled debug logging due to GUI setting. Level 0.`。
- 修复前 FastVFS 的成功播放链路（opened / worker start / LRU 命中 / 尾块预取 / close）几乎全是 `FVL_DEBUG`，只有出错才偶尔打 WARNING，所以正常日志里看不到 VFS 信息。
- **普通验收不需要打开 Kodi debug**：R176 补齐了 INFO 摘要，正常 Level 0 即可看到是否走 FastVFS、识别成 ISO 还是 MKV/视频、LRU 是否命中、尾块预取结果和关闭统计。
- 打开 debug（设置 → 系统 → 日志 → 启用调试日志）仅用于进一步看逐块 HTTP 头、Range 字节区间、连接复用等细节，不是本轮验收必需项。

## 2. LRU / ISO / MKV 链路审计发现与修复

| # | 问题 | 影响 | 修复 |
|---|---|---|---|
| 1 | `DownloadRange` / Worker 对 Range 响应缺少校验 | 服务器忽略 Range 返回 200、206 起点错误或短读时，错误数据可能写进 RingBuffer/LRU，ISO 尾块或 MKV seek 读到错位数据 | `DownloadRange` 严格校验 200/206、`Content-Range` 的 start/end/total 与请求、已知大小一致；短读直接失败；`start>0` 收到 200 直接拒绝；401/403/416 不重试；异常响应只记 WARNING，不污染 LRU |
| 2 | Worker 206 只校验状态，缺 `Content-Range` 校验 | 同上，长视频流中途服务端异常会静默错位 | `WorkerHeaderCallback` 解析状态行和 `Content-Range`，按 `m_download_position` 校验；异常置 `m_worker_range_invalid`，`HandleWrite` 拒收；Worker 等待 Seek 或关闭，不做无效重试 |
| 3 | CDN 把单个开区间 206 截到固定大小后正常结束 | 旧逻辑把第一次 206 结束当整个文件 EOF，ISO 后半段或 MKV 跨块 seek 读不到数据 | `res==CURLE_OK` 时仅在已到 `total_size` 才算 EOF；提前结束记 INFO `worker response ended early ... (capped range), continuing` 并继续发起下一段 Range |
| 4 | 重定向到无扩展名 CDN 会丢 ISO/视频标志 | 重定向后 `is_iso/is_video` 被覆盖，ISO 虚拟目录/尾块策略失效 | `RefreshMediaTypeFromUrl` 仅在识别到视频扩展名时更新；明显图片/文本扩展名才清除；`Content-Type` 兜底增加 `iso9660` / `video/iso` / `application/x-iso` |
| 5 | LRU 命中未校验缓存块长度 | 短块命中后 `Read` 可能返回错误长度或把坏块当完整块 | 新增 `LRUBlockCache::Erase`；Read/Seek 命中时按文件总大小核对预期块长，短块淘汰重下并记 WARNING `dropping invalid LRU Block` |
| 6 | 已知总大小但提前 EOF 被当成尾块缓存 | 截断块进入 LRU 后影响后续打开 | 检测 `download_end < block_end_ideal` 时拒绝缓存截断块并计错误 |
| 7 | 非 Range 流中断重试会重复写入/错位 | 续传时从 0 又发全量数据，下载指针已前进 | 非 Range 流中断标记错误等待 Seek/关闭；非 Range `Seek(0)` 真正清空 RingBuffer 并将 Worker 重置到 0（INFO `sequential stream rewind`） |
| 8 | HandleWrite 与 reset/abort 竞态 | reset 触发后仍可能写入旧响应数据 | 回调入口即拒绝 `m_trigger_reset` / `m_abort_transfer` |
| 9 | 延迟关闭会话无上限 | 快速切换影片可能积压多个 100MB RingBuffer | `DeferredSessions` 增加 `kMaxDeferredSessions = 4`，超限回收最早过期会话并记 INFO `deferred session limit` |
| 10 | 正常日志级别无 VFS 摘要，且原调试日志可能带完整 URL | 无法验收是否走 FastVFS；URL query token 可能泄漏 | 新增 INFO：opened / worker start / LRU first hit / LRU first fill / tail prefetch ok/failed / session reused / worker reset / LRU config / close summary；所有 URL 统一脱敏；`File.cpp` 升为 INFO 且不再打印原始 URL |
| 11 | Emby 播放日志缺少正常级别摘要 | 只能看到 playback path，无法确认实际播放阶段 | `EmbyFile.cpp` 增加 INFO `CEmbyFile: playing Emby item {} via {}`；FastVFS 是否接管由随后 `CFile::Open` 的统一 INFO 日志确认，两个补丁保持相互独立 |

## 3. 正常日志级别能看到什么

以下均为 `LOGINFO`（Level 0 正常日志可见，URL 已脱敏）：

```text
FastVFS: opened size=123456789 range=1 video=1 iso=1 ring=100MB orig_ext=iso target_ext=iso url=https://host/path.iso?***
FastVFS: worker start pos=0 range=1 iso=1 video=1 ring=100MB url=https://host/path.iso?***
FastVFS: LRU first hit block=0 offset=0 copy=65536
FastVFS: LRU first fill block=2090 bytes=1097695 source=tail-prefetch
FastVFS: tail prefetch ok mode=iso block=2090 bytes=1097695 elapsed_ms=38
FastVFS: close summary reads=12 bytes=786432 seeks=1 lru_hit=2 lru_miss=1 ring_fill=1 resets=0 tail_ok=1 tail_fail=0 errors=0 elapsed_ms=245 url=https://host/path.iso?***
File::Open - FastVFS eligible URL bypasses Kodi CFileCache to avoid double caching
CEmbyFile: playing Emby item 12345 via http
```

正常日志中出现的异常/回退信号（`LOGWARNING`）：

```text
FastVFS: DownloadRange server ignored Range (HTTP 200 for start=...)
FastVFS: DownloadRange Content-Range mismatch ...
FastVFS: DownloadRange short/malformed response ...
FastVFS: Worker Range response mismatch ...
FastVFS: dropping invalid LRU Block#...
FastVFS: worker response ended early at .../... (capped range), continuing
FastVFS: tail prefetch failed mode=iso ...
```

验收 grep：

```bash
grep -E "FastVFS|FastVFS eligible|CEmbyFile: playing" /storage/.kodi/temp/kodi.log
```

- ISO 播放应看到 `iso=1`、`target_ext=iso`，以及 `tail prefetch ok mode=iso` 或失败原因；
- `close summary` 的 `errors=0` 表示本次会话无 Range/缓存校验异常；
- 若看到 `DownloadRange ...` / `Worker Range response mismatch`，说明服务端 Range 行为异常，需要结合紧跟的 `url=` 脱敏地址排查。

## 4. 回归测试

| 项目 | 结果 | 说明 |
|---|---|---|
| FastVFS 内置 harness（libcurl 8.6.0 静态） | **PASS=47 FAIL=0** | 新增 `/liar200.iso`（忽略 Range 返回 200）、`/liar206.iso`（206 起点错误）、`/short206.iso`（206 短读）、`/capped.iso`（单次 206 截到 1MB）；校验失败响应不污染 LRU、跨段读取正确、正常级别 INFO/WARNING 可见、日志脱敏 |
| `scripts/smoke-test-dune` | **PASS=289 FAIL=0 SKIP=112** | 新增 33c R176 断言；112 条镜像级判据因当前无构建镜像 SKIP |
| `scripts/lint.sh` | **FAIL=0 SKIP=1** | Python / Shell / C / kdk 皮肤通过；1 个工具依赖未安装 SKIP |
| 补丁格式 | 通过 | `git apply --numstat` 两个 Kodi 补丁均通过，`git diff --check` 无空白错误 |

## 5. 尚未在本机完成的部分

- 本 VM 没有 Kodi 完整构建树与 ARM 工具链，真实 Kodi / ARM 编译需 WB 构建机跑 `compile_check` 后打包。
- beta68 真机日志仍缺 R175 指出的 4 个内置插件（`resource.language.zh_cn`、`plugin.video.filteredmovies`、`script.module.sidedata`、`script.tinyppi`），镜像侧仍需 WB 清理并重编插件包。
- R176 改动尚未在真机镜像验收；需等 WB 重新打 beta69 后按第 3 节日志 grep 复核 ISO/MKV 播放与 FastVFS 日志。