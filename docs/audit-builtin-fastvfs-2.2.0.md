# 内置 FastVFS 升级 2.2.0：审计修复与验证记录（2026-12-18）

## 1. 变更摘要

- 以 `vfs.stream.fast` **2.2.0 源码包**为基线重新生成内置 `CCurlBuffer`，替换 R145 的 1.3.3 版本。
- 重新实现 `CFastCurlFile` 适配层，去除插件 SDK 依赖，保持 Kodi 原生 `IFile` 集成方式不变。
- 生成器 `tools/fastvfs-p2/gen_kodi_curlbuffer.py` 重写为 2.2.0 → Kodi 转换器：
  - 关闭 libcurl `CURLOPT_VERBOSE`（0L），避免认证头 / Cookie 写入 debug 日志；
  - URL 统一经 `CFastVFSUrl::GetRedacted()` 脱敏（去掉 `user:pass@`、截断 query），日志入口再做兜底脱敏；
  - `CCurlBuffer::Open` 重置 `m_closed=false`，支持关闭后重新打开。

## 2. R145 审计问题处理状态

| 编号 | 问题 | 状态 |
|---|---|---|
| P1-1 | 日志泄露 URL 中的 api_key / Authorization / Cookie | 已修：内置版 VERBOSE=0 + URL/日志脱敏 |
| P1-2 | Emby 本地代理/无后缀 URL 完全不进入内置 FastVFS | 已修：移除 loopback 跳过；支持视频后缀、`/emby/videos/` stream/original/download、`/bdmv/`、`/video_ts/`、`/aacs/`、`/certificate/`、`.iso/` 等 ISO 虚拟路径；2.2.0 自带 Content-Type 兜底 |
| P1-3 | 视频 URL 的 Write/Delete/Rename 回归到普通路径 | 已修：`FastCurlFile` 转发 `OpenForWrite/Write/Truncate/Delete/Rename` 到 `CCurlBuffer` |
| P2-1 | 无 Range 流被误报可 Seek | 已修：覆写 `IOCTRL_SEEK_POSSIBLE` 返回 `IsRangeSupported()` |
| P2-2 | Stat 未设置 `st_mode` | 已修：设置 `_S_IFREG` / `_S_IFDIR` |
| P2-3 | 无 ReOpen / 打开态保护 / 延迟关闭复用 | 已修：实现 `ReOpen`、`m_opened` 保护、1500ms 延迟关闭会话缓存（移植自 2.2.0 `client.cpp`） |
| P3-1 | 代理 / HTTP2 硬编码 | 保留 `m_use_kodi_proxy=false`；`m_enable_http2=true` 对齐实机 2.2.0 HTTP2 行为，后续可做 advancedsettings 可配置项 |

## 3. 2.2.0 核心能力移植

- 2026-12-13 修复：Worker 记录 `m_worker_http_status`，4xx/5xx 响应体不再写入 RingBuffer/LRU，避免网盘 403 HTML 污染缓存；
- 2026-12-12 修复：ISO 非对齐 seek 重置循环、重复下载、Curl 42 误报、封面探测误报、302 多跳、动态文件大小、重连恢复；
- 无扩展名直链按 `Content-Type` 兜底识别视频并启用 LRU；
- Emby 本地代理把 ISO 展开为根目录虚拟文件系统时，同样进入加速路径；
- 保留 2.2.0 `client.cpp` 的 ISO 延迟关闭复用策略（1500ms grace）。

## 4. 验证结果

- 独立 harness（`tools/fastvfs-harness`，上游 2.2.0 核心 + 本地静态 libcurl 8.6.0）：
  `PASS=14 FAIL=0`，覆盖 206 Range+Seek 数据校验、302 跟随、无 Range 降级、慢速响应。
- `kodi-101.50-builtin-fastvfs.patch` 对干净 Kodi 源码 `patch -p1 --dry-run` 10 个文件全部通过。
- 说明：本次改动尚未在 CoreELEC 交叉编译环境做完整 Kodi 构建，推送前以静态检查 + harness 验证为准；
  固件编译与真机 STRM→302→ISO 回归需在构建流水线/真机补验。


## 5. 全家桶 / 冒烟接入（2026-12-18 补测）

- `scripts/lint-scope.txt` 新增：`tools/fastvfs-p2/compile_check.py`、`tools/fastvfs-p2/gen_kodi_curlbuffer.py`、
  `tools/fastvfs-harness/test_server.py`、`tools/fastvfs-harness/build_and_run.sh`，全部进入 lint 全家桶。
- `tools/fastvfs-p2/compile_check.py` 去掉 WorkBuddy 绝对路径，支持 `--build-dir/--kodi-src/--source-dir`
  与 `KODI_BUILD_DIR/KODI_SRC` 环境变量，可在任意构建机复跑。
- `scripts/ci-local.sh` 新增 `fastvfs-harness` 门禁步骤；`build_and_run.sh` 对 libcurl < 7.83 返回 SKIP(3)
  并支持 `CURL_CFLAGS/CURL_LIBS` 指定静态库。
- `scripts/smoke-test-dune` 新增第 33 节，静态断言 R145 补丁的 2.2.0 核心能力、安全脱敏/VERBOSE=0、
  全家桶接线全部存在。
- 本轮本地结果：
  - `scripts/lint.sh -v`：PASS（18 个 py + shell + C + kdk，FAIL=0 SKIP=1）
  - `scripts/smoke-test-dune`：`PASS=249 FAIL=0 SKIP=105`（镜像级 105 项因无构建产物跳过）
  - `scripts/ci-local.sh`（静态 libcurl 8.6.0）：lint/aipq/skin/fastvfs-harness/smoke/ant 全部 PASS，
    仅 aarch64 ASan 依赖缺失 SKIP
  - fastvfs-harness：`PASS=14 FAIL=0`


## 6. OTA/刷机自动关闭 Kodi 文件缓存（2026-12-18）

> **[R151 更新]** 本节“默认关闭 + FORCED_ALWAYS 强制收敛”策略已被 R151 取代：默认恢复 Kodi 原生
> `filecache.buffermode=4`（照顾 SMB/NFS 本地 NAS），FastVFS 命中 URL 改为在 `CFile::Open` 按 URL
> 自动旁路 `CFileCache`；旧设备首次升级一次性 `3 → 4`，之后保留用户手改。
> 详见 `docs/fix/R151_CACHE_DEFAULT_AND_FASTVFS_BYPASS.md`。

- 刷机：`projects/Amlogic-ce/devices/Amlogic-ng/kodi/guisettings.xml` 经 xml_merge 注入
  `/usr/share/kodi/config/guisettings.xml`，含 `<setting id="filecache.buffermode" value="3"/>`。
- OTA/保留 `/storage`：`cn-defaults-heal.py` 新增 `FORCED_ALWAYS={"filecache.buffermode":"3"}`，
  每次开机于 `skin-selfheal.service`（`Before=kodi.service`）阶段强制收敛，
  包括 `/storage/.kodi.FAILED/userdata` 与 `/storage/.kodi-data.persist/config` 副本。
- 冒烟测试已断言：镜像默认模板含 3；旧用户值为 4/1 时均收敛为 3；其余语言/按键音用户手改仍保留。
