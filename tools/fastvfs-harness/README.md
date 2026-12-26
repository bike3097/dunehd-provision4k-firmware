# FastVFS P1 独立 harness

把第三方插件 `vfs.stream.fast` 的核心引擎 `CCurlBuffer` 从 Kodi addon SDK 中剥离出来，
在纯 g++ 环境下验证它能独立完成 HTTP/HTTPS 文件的预读、Range、Seek、302 跟随与降级逻辑。

这是开发方案 `docs/plan-builtin-stream-fast.md` 阶段 P1 的可复现验证工程。
按方案口径：**先在 Kodi 外跑通核心引擎，再改 Kodi 文件层**，不要一上来改 `FileCache.cpp`。

## 目录结构

```
fastvfs-harness/
├── build_and_run.sh          # 引擎层一键：编译 + 起服务 + 跑 + 清理
├── build_and_run_builtin.sh  # 内置层一键：提取 101.50 + 叠加 109/122 + stub 编译 + 运行
├── gen_builtin_test_tree.py  # 从 fastvfs 补丁解析 new file 到临时树（支持 overlay 后续补丁）
├── test_server.py            # 本地 HTTP 服务：Range/302/慢速/403 等端点及 32MB /big.iso
├── harness                   # 编译产物（gitignore，勿提交）
├── builtin/                  # 内置层测试的轻量 Kodi stub + main.cpp
│   ├── URL.h / IFile.h / SpecialProtocol.h
│   ├── main.cpp
│   └── utils/{log.h,SystemInfo.h}
├── kodi/                     # Kodi addon SDK 的 stub 头（替代真实 SDK）
│   ├── General.h
│   ├── Network.h
│   └── addon-instance/VFS.h
└── src/
    ├── CurlBuffer.{h,cpp}    # 上游 v2.2.0 核心引擎（仅关闭 CURLOPT_VERBOSE 调试日志）
    ├── tinyxml2.{h,cpp}      # 上游依赖（读 guisettings.xml 代理配置）
    ├── client.h              # stub，原插件入口类，引擎不依赖
    └── harness.cpp           # 主程序：9 场景断言
```

## 依赖

- g++（支持 C++17）
- libcurl >= 7.83 开发库（`curl_easy_header` 依赖；Kodi 固件使用 8.6.0）
  系统 libcurl 过旧时可手动指定静态库：
  `CURL_CFLAGS="-I<curl>/include" CURL_LIBS="<curl>/lib/libcurl.a -lz -lzstd -lbrotlidec -lbrotlicommon" ./build_and_run.sh`
- python3

## 运行

```sh
cd tools/fastvfs-harness
chmod +x build_and_run.sh build_and_run_builtin.sh
./build_and_run.sh           # 引擎层（上游 2.2.0 副本）
./build_and_run_builtin.sh   # 内置层（自动叠加 101.50 + 109）
```

`build_and_run_builtin.sh` 在 `kodi-109-r211-fastvfs-iso-stream.patch` 存在时会自动把它
overlay 到已提取的 101.50 源码树，因此内置层回归始终覆盖当前 ISO 直取修复。

退出码 0 表示全部场景通过。断言输出形如 `[PASS] ...` / `[FAIL] ...`，
末尾汇总 `PASS=N FAIL=0`。

## 覆盖场景

| 场景 | 端点 | 验证点 |
|---|---|---|
| 标准 206 Range | `/final.iso` | Open/GetLength/IsRangeSupported、顺序 Read 数据内容、Seek 后 Read 数据内容、Close |
| HTTP 302 跟随 | `/redirect.iso` | 跳转后正确读取最终资源 |
| 服务器无 Range | `/norange.iso` | 降级后不崩溃、拒绝非零 Seek、Seek(0) 可读 |
| 慢速响应 | `/slow.iso` | 分块慢速传输不卡死、不崩溃 |
| 小文件 LRU | `/small.iso` | 256KB 文件走 LRU 路径，首读与 Seek 后内容正确 |
| 边界与重开 | `/final.iso` | 空 URL 拒绝、`Read(nullptr,N)`、非法 whence、Seek 溢出钳制、只读 Write/Truncate、Close 后同对象重开 |
| Seek/Read 压力 | `/final.iso` | 48 次随机 Seek+Read，覆盖 reset 信号并发路径，内容一致且不死锁 |
| 过期签名 403 刷新 | `/expired-redirect.iso` → `/signed/1.iso`(403) → 原始 URL → `/signed/2.iso` | 清缓存回原始 URL 重新 302 换签名，读取与 Seek 数据正确 |
| 持续 403 有界失败 | `/always-403.iso` | 重试达到上限后 Read 返回错误，不永久挂起 |
| 异常 Range 防护 | `/liar200.iso`、`/liar206.iso`、`/short206.iso`、`/capped.iso` | 服务器忽略 Range、起点错误、短读、CDN capped 206 不污染 LRU，跨段读取内容正确 |
| 大文件限速顺序流 | `/big.iso`（32MB） | 显式区间直取立即返回；开区间顺序流限速，用于验证内置层随机读不打断 Worker |

## 内置层原生测试（VFS 原生支持）

`build_and_run_builtin.sh` 从 `kodi-101.50-builtin-fastvfs.patch` 提取
`FastCurlFile` / `FastVFSCompat` / 生成的 `CurlBuffer`，配合 `builtin/` 下的轻量 Kodi stub
（`URL/IFile/CLog/CSpecialProtocol/CSysInfo/ServiceBroker`）直接编译运行，验证：

- `CFastCurlFile::IsEligible` 路由（query/`|` 选项、Emby 流、ISO 虚拟目录、海报/JSON/非媒体拒绝、SMB/NFS 本地 NAS 不接管）
- 真实 `Open/Read/Seek/Stat/IoControl/Close` 与 1.5s 延迟会话复用/过期重开
- `FastVFSLog` 对 URL userinfo/query 与 `Authorization`/`Cookie` 的脱敏
- SMB/NFS 本地 NAS 不命中 FastVFS（`IsEligible=false`），由 Kodi 原生缓存负责；
  命中 FastVFS 的 HTTP/HTTPS/DAV 视频在 `CFile::Open` 自动旁路 `CFileCache`，见
  `docs/fix/R151_CACHE_DEFAULT_AND_FASTVFS_BYPASS.md`
- R211（补丁 109）ISO 直取模式：ISO 首块/远端随机块走 2MB `FetchBlockDirect` 不启动 Worker；
  连续相邻块才延迟启动流式 Worker（`worker start pos=2097152`）；远端随机块直取后
  close summary 断言 `resets=0 direct=2`；ISO 跳过阻塞尾块预取，MKV 仍保留尾块预取；
  日志断言覆盖 `ISO direct-range mode active`、`source=direct-range`、`direct=%llu direct_fail=%llu`。
- R253（补丁 131）：`build_and_run_builtin.sh` 依次叠加 P_R222/P_R237/P_R238/P_R253，stub 新增
  `ServiceBroker.h` 与 `CLog::IsLogLevelLogged`，覆盖 `FastVFSLog` 级别早退/栈缓冲/退出保护、
  Emby Token 头脱敏、DeferredSessions 锁外回收、`Stat` URL 校验；本机 libcurl 7.81 不满足
  `curl_easy_header`（>=7.83）时脚本按既有逻辑返回 3，完整运行由 WB 构建机执行。

## 当前结果（2026-12-22，本机 g++ 11.4 + 静态 libcurl 8.6.0）

```
引擎层:  ========== 结果: PASS=42 FAIL=0 ==========
内置层:  RESULT PASS=79 FAIL=0
```

内置层断言含 R211 的 ISO 直取、延迟 Worker、随机直取不重置 Worker、MKV 尾预取保留
与 summary `direct=` 日志断言。R249 已物理移除 R247/R248 并行预取补丁与相关 80MB
`large.iso`/`large.mkv`、`/stats` 并发峰值用例（115CDN 对同 URL 并发 Range 返回 403），
FastVFS 恢复 R211 单 Worker 基线；历史 R247 通过数为 PASS=79，删除后断言数按实测为准。
引擎层与内置层在宿主 ASan+UBSan 下通过。历史基线：2026-12-18 宿主/ aarch64 qemu 为 PASS=36 / 26；
2026-12-21 内置层为 PASS=55；2026-12-22 R211 后为 PASS=68；2026-12-25 R247 后为 PASS=79。日志侧确认引擎真实执行了 `Stat Success`、
`DownloadRange 发送 Range`、`Accept-Ranges` 探测、302 `Effective URL` 更新等路径，非空跑。

## 上游版本

- 仓库：https://github.com/forbxy/vfs.stream.fast
- 2026-12-18 基线：`v2.2.0` 源码包，`CurlBuffer.cpp` 3359 行
- 2.2.0 相对 1.3.3 的主要变化：403 错误页不污染 RingBuffer/LRU、ISO 非对齐 seek 修复、
  `Content-Type` 兜底识别视频、Emby 本地代理 ISO 虚拟路径（`/VIDEO_TS.IFO`、`/BDMV/...`、
  `/AACS/...`、`/CERTIFICATE/...`）、302 多跳与动态大小、重连恢复。
- 内置版源码由 `tools/fastvfs-p2/gen_kodi_curlbuffer.py` 从上游 2.2.0 转换生成，
  带 Kodi 兼容层和 URL 脱敏；本 harness 直接编译上游 2.2.0 副本。
