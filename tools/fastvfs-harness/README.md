# FastVFS P1 独立 harness

把第三方插件 `vfs.stream.fast` 的核心引擎 `CCurlBuffer` 从 Kodi addon SDK 中剥离出来，
在纯 g++ 环境下验证它能独立完成 HTTP/HTTPS 文件的预读、Range、Seek、302 跟随与降级逻辑。

这是开发方案 `docs/plan-builtin-stream-fast.md` 阶段 P1 的可复现验证工程。
按方案口径：**先在 Kodi 外跑通核心引擎，再改 Kodi 文件层**，不要一上来改 `FileCache.cpp`。

## 目录结构

```
fastvfs-harness/
├── build_and_run.sh          # 一键：编译 + 起服务 + 跑 + 清理
├── test_server.py            # 本地 HTTP 服务，覆盖 4 种响应
├── harness                   # 编译产物（gitignore，勿提交）
├── kodi/                     # Kodi addon SDK 的 stub 头（替代真实 SDK）
│   ├── General.h
│   ├── Network.h
│   └── addon-instance/VFS.h
└── src/
    ├── CurlBuffer.{h,cpp}    # 上游 v2.2.0 核心引擎（仅关闭 CURLOPT_VERBOSE 调试日志）
    ├── tinyxml2.{h,cpp}      # 上游依赖（读 guisettings.xml 代理配置）
    ├── client.h              # stub，原插件入口类，引擎不依赖
    └── harness.cpp           # 主程序：4 场景断言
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
chmod +x build_and_run.sh
./build_and_run.sh
```

退出码 0 表示全部场景通过。断言输出形如 `[PASS] ...` / `[FAIL] ...`，
末尾汇总 `PASS=N FAIL=0`。

## 覆盖场景

| 场景 | 端点 | 验证点 |
|---|---|---|
| 标准 206 Range | `/final.iso` | Open/GetLength/IsRangeSupported、顺序 Read 数据内容、Seek 后 Read 数据内容、Close |
| HTTP 302 跟随 | `/redirect.iso` | 跳转后正确读取最终资源 |
| 服务器无 Range | `/norange.iso` | 降级后不崩溃、Read 仍返回数据 |
| 慢速响应 | `/slow.iso` | 分块慢速传输不卡死、不崩溃 |

## 当前结果（2026-12-18，本机 g++ 13.3 / 静态 libcurl 8.6.0）

```
========== 结果: PASS=14 FAIL=0 ==========
```

日志侧确认引擎真实执行了 `Stat Success`、`DownloadRange 发送 Range`、
`Accept-Ranges` 探测、302 `Effective URL` 更新等路径，非空跑。

## 上游版本

- 仓库：https://github.com/forbxy/vfs.stream.fast
- 2026-12-18 基线：`v2.2.0` 源码包，`CurlBuffer.cpp` 3359 行
- 2.2.0 相对 1.3.3 的主要变化：403 错误页不污染 RingBuffer/LRU、ISO 非对齐 seek 修复、
  `Content-Type` 兜底识别视频、Emby 本地代理 ISO 虚拟路径（`/VIDEO_TS.IFO`、`/BDMV/...`、
  `/AACS/...`、`/CERTIFICATE/...`）、302 多跳与动态大小、重连恢复。
- 内置版源码由 `tools/fastvfs-p2/gen_kodi_curlbuffer.py` 从上游 2.2.0 转换生成，
  带 Kodi 兼容层和 URL 脱敏；本 harness 直接编译上游 2.2.0 副本。
