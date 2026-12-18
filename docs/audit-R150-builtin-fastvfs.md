# R150 内置 FastVFS 原生支持审计与修复报告（2026-12-18）

- 仓库：`beta23-src`，分支 `coreelec-21-cpm`，基线 HEAD `0fc4e1c6be`（R149）
- 补丁：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-101.50-builtin-fastvfs.patch`
  （10 文件，9937 行；修复前 9710 行）
- 审计范围（自研）：`xbmc/filesystem/FastCurlFile.{h,cpp}`、`xbmc/filesystem/StreamFast/CurlBuffer.{h,cpp}`、
  `xbmc/filesystem/StreamFast/FastVFSCompat.{h,cpp}`、生成器与 harness 脚本。
  `StreamFast/tinyxml2.{h,cpp}` 为第三方依赖，未作为自研缺陷对象。
- 环境：Ubuntu 22.04 x86_64；g++ 11.4、cppcheck 2.13.0、clang-tidy 14.0.0；
  宿主与 aarch64 交叉静态 libcurl 8.6.0；Python 3.12、shellcheck、kdk 3.4.0。
- 审计源码树：base `edff117` + FastVFS + R149 Emby（补丁应用后与审计树逐文件一致）。

## 一、发现与修复

| # | 级别 | 位置 | 问题 | 修复 |
|---|---|---|---|---|
| 1 | P1 内存安全 | `FastCurlFile.cpp` `DeferredSessions::CleanupLoop` | `wait_until(lock, earliest->second.expireAt)` 把 map 节点的 `time_point` 引用传进等待；`wait_until` 释放锁期间主线程 `Take()` 删除该节点，形成 heap-use-after-free（ASan 在内置层测试中实际捕获） | 等待前复制 `const auto next_expire = earliest->second.expireAt`，再传值等待 |
| 2 | P1 日志泄露 / UB | `FastVFSCompat.cpp` `FastVFSLog`；`CurlBuffer.cpp` `ParseProtocolOptions` | DEBUG 日志直接打印含 `cookie=`/令牌/签名的协议选项；`FastVFSLog` 未脱敏 URL 与敏感请求头；`vsnprintf` 写 `std::string::resize(needed)` 的 `&msg[0]` 时写终止符越界 | 协议选项日志只打印长度不打印值；`FastVFSLog` 增加 URL userinfo/query/`|`选项脱敏与 `Authorization`/`Proxy-Authorization`/`Cookie`/`Set-Cookie` 不区分大小写脱敏；格式化改用 `std::vector<char>(needed + 1)` |
| 3 | P1 数据竞争 | `CurlBuffer.h/.cpp` | `m_effective_url` 在 Worker 与主线程间无锁并发读写；`m_total_size`/`m_support_range`/`m_is_video`/`m_is_iso` 为普通字段；`SSL_CERT_FILE` 静态初始化手写标志非线程安全 | 新增 `m_effective_url_mutex` + `GetTargetUrl()/ClearEffectiveUrl()` 包装全部访问；上述字段改 `std::atomic`；CA 证书解析改 C++11 函数局部静态初始化 |
| 4 | P1 并发/死锁 | `CurlBuffer.cpp` `Close`/Worker/`HandleWrite` | `Close()` 未持 `m_ring_buffer_mutex` 设置 `m_is_running=false` 后 notify，存在丢失唤醒；Worker 多处设置 EOF/错误标志与 notify 未持锁；Worker Step1 在锁外清 `m_trigger_reset/m_abort_transfer`，可能吞掉并发 Seek | 统一在同一把 `m_ring_buffer_mutex` 下设置标志、消费 reset/abort、notify；等待条件在同一锁下检查 |
| 5 | P1 边界 UB | `CurlBuffer.cpp` `Stat`/`Read`/`Seek`/`DownloadRange` | `Stat` HTTP 分支对空 URL 调用 `m_file_url.back()`；复用对象时残留旧 `effective_url`/长度/HTTP 状态；`Read(nullptr,N)`、`size > SSIZE_MAX`；超时已读部分数据却返回 -1；`Seek` 非法 whence 与 int64 溢出未处理；`DownloadRange` 未拒绝 `start<0 || length<=0` | 增加空 URL 守卫；`Stat` 开头清状态；`Read` 拒绝空指针、截断超大 size、超时尽量返回 partial；`Seek` 校验 whence 并对 `SEEK_CUR`/`SEEK_END` 溢出饱和并钳制到 `[0,total]`；`DownloadRange` 参数校验 |
| 6 | P1 重开/复用 | `CurlBuffer.cpp` `StartWorker`/`Open`/`OpenForWrite` | 上一轮 Worker 异常退出后 `joinable()` 导致无法重启；复用对象 ring buffer 尺寸变化不重分配；`Open` 未重置 `m_closed`/首读标志/reset/abort/HTTP 状态；`OpenForWrite` 未设 `m_closed=false` 且忽略 `curl_multi_add_handle` 失败 | 先 join 已退出线程并按需 `resize`；`Read` 启动逻辑改依赖 `m_is_running`；`Open` 补齐状态复位；`OpenForWrite` 检查 multi 添加返回值并清理 |
| 7 | P2 WebDAV 头丢失 | `CurlBuffer.cpp` `SetupStatWebDavOptions` | 追加 `Depth: 0` 时新建 slist 并覆盖 `CURLOPT_HTTPHEADER`，丢失 URL 协议选项里的自定义头 | 先复制 `m_custom_header_list` 再追加 `Depth: 0` |
| 8 | P2 写入路径 | `CurlBuffer.cpp` `Write`/`HandleWrite` | 写接口未拒绝空指针非零长度、零长度直接返回 0；传输提前结束未检查 `CURLMSG_DONE` 与 HTTP 状态；单个 chunk 大于 ring buffer 会永久等待 | 增加参数校验、完成时检查 curl/HTTP 错误统一返回 -1、超大 chunk 记录错误并返回 0 中断 |
| 9 | P2 重试/中止 | `CurlBuffer.cpp` Worker/`HandleWrite` | 背压等待期间收到 reset/关闭仍白等 1 秒退避；`CURLE_WRITE_ERROR` 分支为空循环或错误重试 | reset/stop/abort 立即 `continue`；`CURLE_WRITE_ERROR` 区分主动中止与瞬时错误 |
| 10 | P2 原生路由/打开 | `FastCurlFile.cpp` | `IsEligible` 扩展名判断未截断 `?#|`；重复 `Open` 未先 `Close` 残留旧 buffer；`Open` 失败 `m_opened` 状态不明确 | 规范化后截断 `?#|`；`Open`/`OpenForWrite` 先 `Close()`；失败显式 `m_opened=false` |
| 11 | P2 依赖解耦 | `FastVFSCompat.h` | 未使用的 `settings/AdvancedSettings.h` 间接引入 `libavutil/crc.h`，真实 Kodi 头编译被迫依赖 libavutil | 删除该 include；FastVFS 三文件可用真实 Kodi 头独立语法检查 |
| 12 | 清理/静态门禁 | `FastCurlFile`/`FastVFSCompat`/`CurlBuffer` | cppcheck 报可 `const`/裸循环/屏蔽变量/未用参数等；clang-tidy 报日志 level switch 分支同形、Win32 C 风格转型、部分未用参数 | 改 `std::any_of`/`std::for_each`、日志级别改查表、修正转型/未用参数；对 libcurl ABI 必须非 const 回调参数及非 STL 链表加带说明的 inline suppress |

## 二、检测结果（修复后）

| 门禁 | 范围 | 结果 |
|---|---|---|
| g++ `-Wall -Wextra -fsyntax-only`（真实 Kodi 头 + deps 头 + curl 8.6，无 libavutil） | FastVFS 3 个 cpp | 0 warning / 0 error |
| cppcheck 2.13 `--enable=warning,style,performance,portability --inline-suppr` | FastVFS 3 个 cpp（自研；排除第三方 tinyxml2 与上游 Kodi 头） | 0 条项目告警 |
| clang-tidy 14 `-*,clang-analyzer-*,bugprone-*,cert-*,performance-*` | FastVFS 3 个 cpp + 相关头 | 0 条 analyzer/内存/功能缺陷；仅剩 16 条风格/API 形状提示（见下） |
| 宿主 ASan+UBSan（g++ 11.4，静态 libcurl 8.6） | 引擎层 harness（7 场景） | PASS=36 FAIL=0，无 sanitizer 报告 |
| 宿主 ASan+UBSan | 内置层原生测试（`FastCurlFile`+`FastVFSCompat`+生成的 `CurlBuffer`） | PASS=24 FAIL=0，无 sanitizer 报告（并实际捕获修复了 #1 UAF） |
| aarch64 交叉 ASan+UBSan（gcc 11.4 + qemu-aarch64 6.2） | 引擎层 harness | PASS=36 FAIL=0，无 sanitizer 报告 |
| aarch64 交叉 ASan+UBSan | 内置层原生测试 | PASS=24 FAIL=0，无 sanitizer 报告 |
| Python 全家桶（py_compile/pyflakes/flake8/pylint/black/mypy） | 22 个自研 py（含新增 `gen_builtin_test_tree.py`） | 全部 PASS |
| Shell 全家桶（bash -n/dash -n/shellcheck -S warning） | 55 个自研 sh（含新增 `build_and_run_builtin.sh`） | 全部 PASS |
| C 门禁 + aarch64 ASan | `wait-time-sync.c` 8 组参数 + `scripts/asan-aarch64.sh` | 8/8 PASS |
| kdk 3.4.0 | `kodi-theme-bluray` | errors=0 warnings=0 muted=513 PASS |
| `scripts/lint.sh -v` | 全套 | FAIL=0 SKIP=0 |
| `scripts/ci-local.sh` | 全套 | FAIL=0 SKIP=2（无 ant/JAVA_HOME；emby-r146 默认找不到构建源码树） |
| Emby 回归（显式 `EMBY_SRC_DIR`/`EMBY_RAPIDJSON_INCLUDE`） | `tools/emby-r146/run_tests.sh` | PASS=54 FAIL=0 |
| 补丁零 fuzz 应用 | base `edff117` + 新 FastVFS 补丁 + R149 Emby 补丁 | 0 fuzz，无 `.rej/.orig`，应用后整树与审计源树 `diff -qr` 为空 |

clang-tidy 剩余 16 条说明（均非功能缺陷，未改公开签名）：
- `bugprone-easily-swappable-parameters` 9 条：Kodi `IFile::Seek(int64_t,int)` 等覆写签名、libcurl 回调固定参数、内部相邻整数参数；
- `bugprone-branch-clone` 5 条：clang-tidy 14 同形分支误报（分支中变量/日志格式/级别常量不同，如 `auth`/`referer` 等参数解析与不同日志级别分支）；
- `bugprone-reserved-identifier,cert-dcl37-c,cert-dcl51-cpp` 1 条：Kodi `IFile::Stat(..., struct __stat64*)` API 的保留名；
- `cert-dcl50-cpp` 1 条：`FastVFSLog` 保持 printf 风格 C 可变参数以兼容所有 `FastVFS: ... %s/%lld` 日志调用点。

## 三、测试与文档更新

- `tools/fastvfs-harness/test_server.py` 新增 `/small.iso`（256KB，小文件 LRU 路径）。
- `tools/fastvfs-harness/src/harness.cpp` 从 4 场景扩展到 7 场景（新增小文件、边界/空 URL/重开、48 次随机 Seek+Read 压测），断言 `PASS=14 → 36`。
- 新增内置层原生测试：`tools/fastvfs-harness/builtin/`（轻量 Kodi stub + 测试 main）、`build_and_run_builtin.sh`、`gen_builtin_test_tree.py`（从补丁 new file 段提取内置源码，确保测试的就是实际提交补丁）。覆盖 `IsEligible` 路由、真实 Open/Read/Seek/Stat/Close、1.5s 延迟会话复用/过期重开、`FastVFSLog` 脱敏，断言 `PASS=24`。
- `scripts/ci-local.sh` 增加 `fastvfs-builtin` 步骤；`scripts/lint-scope.txt` 登记新增 py/sh。
- `tools/fastvfs-harness/README.md` 更新目录、场景表、内置层说明与结果。
- 重新生成 `kodi-101.50-builtin-fastvfs.patch`（10 文件、9937 行）。

## 四、遗留与 WB 交接注意点

1. **真机/整包未验证**：本机未重编 CoreELEC 镜像，设备此前 beta64 后无法进入系统、当前无法操作；Kodi 实际链接产物、GUI/Emby 播放/ISO libbluray seek 仍待 WB 构建并在设备恢复后实测。先确认新 FastVFS 补丁与 R149 Emby 补丁按顺序 `patch -p1 --fuzz=0` 通过，再做整包构建。
2. **构建依赖**：目标 libcurl 需 >= 7.83（`curl_easy_header`）；FastVFS 已不再需要 libavutil 头。构建机若用系统旧 libcurl 跑 harness，需传 `CURL_CFLAGS/CURL_LIBS` 指向静态/新版本 curl，否则脚本退出 3（ci-local 记为 SKIP）。
3. **路由与日志抽查**：真机确认 `.mkv/.iso`、Emby `/emby/videos/.../stream`、`/BDMV/...`、`/VIDEO_TS.IFO` 走 FastVFS；海报/字幕/json 不走；DEBUG 日志中 URL 的 userinfo/query/`|` 选项及 `Authorization/Cookie` 均已脱敏。
4. **播放链路重点用例**：ISO 首次打开尾部预取、无对齐 Seek、302 多跳、无 Range 服务器降级（仅允许 Seek(0)）、慢速/断流重连、4xx 错误页不污染缓存、同 URL 1.5s 内 Close/Open 复用与过期后新建。
5. **HTTPS**：本地 HTTP 测试服务器只覆盖 HTTP；aarch64 交叉静态 curl 为无 TLS 构建（仅用于内存安全测试），HTTPS/真实 Emby 证书与代理设置需在整包/真机验证。
6. **静态销毁顺序（低风险关注）**：`DeferredSessions` 为函数局部静态单例，其析构会 `Close()` 缓冲并写 `FastVFSLog`；若 Kodi 在静态析构前已拆掉服务定位器/CLog，目标端需留意退出时日志路径，必要时在 Kodi 退出流程显式清理延迟会话。
7. **TSan 提示**：GCC 11 的 libtsan 未拦截 `std::condition_variable::wait_for(steady_clock)` 使用的 `pthread_cond_clockwait`，会产生 double-lock/数据竞争误报（已用最小复现确认）；本轮未把 TSan 纳入门禁，并发修复由代码审计 + ASan/UBSan 压测验证。
8. **既有设备启动问题**仍独立存在（beta64 后进不了系统），需日志/镜像继续排查，不阻塞本次补丁提交。
