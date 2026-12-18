# R145 内置 FastVFS 代码审计与 bug 报告（2026-12-18）

审计对象：`b9b47462e6 feat(kodi): 内置 FastVFS 原生视频缓存加速（R145, beta62，未发布）`
代码位置：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-101.50-builtin-fastvfs.patch`

## 一、检测结果

| 检测项 | 结果 | 说明 |
|---|---|---|
| 补丁可应用性 | PASS | 对实际 Kodi 源 `avdvplus/xbmc@e0614d7a` 全量 `--dry-run` 10 个文件全部干净通过 |
| `scripts/lint.sh -v` | PASS | `FAIL=0 SKIP=1`（aarch64 ASan 依赖未装，跳过） |
| `scripts/ci-local.sh` | PASS | lint / aipq-bench / skin-audit / smoke / ant 全通过；`FAIL=0 SKIP=1` |
| `scripts/smoke-test-dune` | PASS | `PASS=248 FAIL=0 SKIP=105`；本 VM 无 `build.*/image` 与 target 包，镜像级 105 项跳过 |
| Kodi 完整交叉编译 | 未在本机复跑 | 无 CoreELEC 工具链且内存 3.9GB；WB 记录 327/327 jobs 通过 |
| `tools/fastvfs-harness/build_and_run.sh` | **FAIL（环境）** | 本机 libcurl 7.81.0 无 `curl_easy_header` / `CURLH_HEADER`（7.83+ 才有），编译失败；固件 libcurl 为 8.6.0 不受影响，但 harness 不可复现 |

结论：**编码/链接层面暂未发现阻断问题，但存在 4 个行为/安全问题，其中日志泄露令牌和写操作回归建议修复后再出固件。**

## 二、发现的问题

### P1-1 日志泄露 URL 凭证、API Key 与 HTTP 认证头（安全）

位置（补丁应用后的 Kodi 源码）：

- `xbmc/filesystem/FastCurlFile.cpp:65`
  `CLog::Log(LOGDEBUG, "FastVFS: IsEligible hit ext={} url={}", ext, url.Get());`
  直接打印完整 URL，包含 `?api_key=...`、`|Authorization=...`、`user:password@`。
- `xbmc/filesystem/StreamFast/CurlBuffer.cpp:1273`
  `FastVFSLog(FVL_INFO, "FastVFS: 正在打开文件: %s", url.GetURL().c_str());`
  **INFO 级默认写入 kodi.log**，每次播放都会把 Emby/网盘签名直链完整落盘。
- `CurlBuffer.cpp:1258 / 1262` WARNING/ERROR 同样打印完整 `m_file_url`。
- `CurlBuffer.cpp:1971-1972` 无条件 `CURLOPT_VERBOSE=1` + `DebugCallback`，调试日志会输出 `[Req Header]`/`[Resp Header]`，其中包含 `Authorization`、`Cookie`、`Set-Cookie`、`X-Emby-Token` 等敏感头；同时带来无谓的日志格式化开销。

影响：Emby API Key、302 签名 URL、网盘直链 token 会被写入 `kodi.log` / `kodi_crash.log`，用户上传日志即泄露；签名过期前可被他人直接拉流。

建议：
- 统一用脱敏函数（类似 `CURL::GetRedacted()`）：去掉 `user:pass@`，把 query 与 `|` 协议选项的值替换为 `<redacted>`。
- `CURLOPT_VERBOSE` 默认关闭；调试开关打开时对 `Authorization/Cookie/Set-Cookie/X-Emby-Token` 头打码后再输出。
- 增加单元用例断言日志中不含 `api_key` / token 明文。

### P1-2 仅按初始 URL 后缀路由，Emby 直链无扩展名时不启用加速（功能）

位置：`xbmc/filesystem/FastCurlFile.cpp` 的 `IsEligible()` / `FileExtOf()`。

当前逻辑只取 `url.GetFileNameWithoutPath()` 找视频后缀，且跳过 `localhost/127.0.0.1`。以下常见 Emby 流程会完全不进内置 FastVFS：

- `http://server:8096/emby/Videos/123/stream?Static=true&MediaSourceId=...`（无 `.iso` 后缀，尤其 302 到网盘后才出现真实文件）
- 初始 URL 无后缀、302 最终 URL 才以 `.iso` 结尾
- 本机 Emby（127.0.0.1 / localhost）直连

如果 Emby Next Gen 实际拼的是 `.../stream.iso?...` 则能命中；需要真机抓一次实际 URL 确认。若实际 URL 无后缀，当前 R145 加速不会生效，等于功能没上线。

建议：
- 允许候选 URL 进入 `Stat()` 后根据最终 `m_effective_url`、`Content-Type`（`video/*`、`application/x-iso9660-image`）和 Range 支持二次判定；非视频则内部回退 `CCurlFile`。
- 至少把 Emby 路径 `/emby/Videos/`、`/Videos/` 下的 `stream`、`original`、`Download` 纳入候选，并加 harness 测试覆盖「无后缀 URL → 302 → .iso」。
- 仅对真实视频候选跳过 API/图片请求，不要依赖“无后缀等于非视频”的一刀切。

### P1-3 视频 URL 的写/删/改名操作回归（功能）

位置：`xbmc/filesystem/FastCurlFile.h:28` 注释称“写/目录操作不支持，交由 FileFactory 的原生 CCurlFile 分支处理”，但 `FileFactory::CreateLoader` 只按 URL 后缀分流，不知道调用方要读写。

后果：Kodi 文件管理器/WebDAV 源对 `.mp4/.mkv/.iso` 等视频 URL 执行 `CFile::OpenForWrite`、`Delete`、`Rename` 时也会拿到 `CFastCurlFile`，继承 `IFile` 默认实现直接返回 `false`，而原生 `CCurlFile` 是支持这些操作的。属于明确接口契约回归（不影响纯播放，但会破坏 WebDAV 上传/改名/删除）。

建议：`CFastCurlFile` 内持有一个 `CCurlFile` 回退成员（或按需构造），对 `OpenForWrite/Write/Truncate/Delete/Rename/SetHidden` 全量转发；或在 `CFile` 的写路径改用原生 `CCurlFile`。补一条 harness/单测。

### P2-1 不支持 Range 的流仍向播放器报告“可 Seek”（功能）

位置：`xbmc/filesystem/FastCurlFile.h` 未覆写 `IoControl`；`CurlBuffer.cpp:2649-2660` 对无 Range 流只允许 `Seek(0, CUR)`。

Kodi `CFile::IoControl(IOCTRL_SEEK_POSSIBLE)` 在 `IFile::IoControl` 返回 `-1` 时会兜底判断 `GetLength() >= 0 && Seek(0, SEEK_CUR) >= 0`。因为 `Seek(0, CUR)` 被放行，内置 FastVFS 对无 Range 流也返回 1；原生 `CCurlFile` 会返回 `m_seekable=false` 即 0。可能让播放器/标签读取器误以为可拖动，实际拖动失败。

建议：覆写 `int IoControl(EIoControl request, void* param)`，`IOCTRL_SEEK_POSSIBLE` 返回 `m_buffer.IsSeekable() ? 1 : 0`，`IOCTRL_SET_RETRY` 可按需支持。

### P2-2 `Stat()` 未设置 `st_mode`（接口正确性）

位置：`xbmc/filesystem/FastCurlFile.cpp:89-91`，只填了 `st_size`、`st_mtime`、`st_atime`，`st_mode` 为 0；原生 `CCurlFile` 会填 `_S_IFREG`（目录填 `_S_IFDIR`）。

影响：凡使用 `S_ISREG(stat.st_mode)` 判断的调用方会把文件当非法类型；目前 Kodi 主路径多用 `== _S_IFDIR` 判断所以暂未爆雷，但属于 `IFile` 接口注释明确要求。

建议：文件设置 `buffer->st_mode = _S_IFREG;`，目录设置 `_S_IFDIR`。

### P2-3 缺失 `ReOpen` 与打开态保护

- `CFastCurlFile` 未覆写 `ReOpen(const CURL&)`，`CFile::Open(..., READ_REOPEN)` 会直接失败。
- 同一实例已 `Open` 时若再调用 `Stat(url, buffer)`，`CCurlBuffer::Stat()` 会重写 `m_support_range/m_total_size/m_is_iso/m_effective_url` 等状态，而下载线程可能正在运行，存在状态竞争。
- 插件版 `client.cpp` 的“ISO 延迟关闭复用会话”未移植，设计文档写了要保留但实现没有；功能仍可播放，只是 ISO 菜单反复开关文件会重新建连。

建议：加 `m_opened` 并在已打开时 `Stat()` 返回缓存值；实现 `ReOpen` 为 `Close()+Open()`；如需要延迟关闭复用，再评估是否移植。

### P2-4 检测工具/测试不可复现与覆盖缺口

- `tools/fastvfs-p2/compile_check.py` 硬编码 `/workspace/repos/beta23-src/...`、`/root/.codebuddy/skills/kodi-dev/scripts/kodi_compile_check.py`，离开 WB 构建机无法运行；应改为命令行参数或仓库相对路径。
- `tools/fastvfs-harness` 使用 `curl_easy_header`（libcurl >= 7.83）。Ubuntu 22.04 自带 7.81 直接编译失败；README 只写“依赖 libcurl-dev”。应加 `LIBCURL_VERSION_NUM` 检查或 fallback，至少在 README 标注最低版本。
- `tools/fastvfs-harness/src/harness.cpp` 只覆盖 206/302/无 Range/慢速四种，且慢速用例只断言 `Read >= 0`；未覆盖 ISO 尾部预取、404/空文件、多跳 302、无后缀 Emby URL、自定义头/鉴权、写操作回归、日志脱敏。不能据此认为 R145 行为全部验证。

### P3 低优先级/文档不一致

- 设计文档承诺的 `advancedsettings.xml <fastvfs>` 配置没有实现；`m_use_kodi_proxy=false` 写死，Kodi 代理设置被忽略；`accel_non_video`、`enable_redirect` 写死。默认值对普通家庭网络可用，但用户配了 HTTP 代理会导致直连失败。
- `tinyxml2.cpp/.h` 被编进 Kodi 主程序，但代理读取路径实际不可达；可删掉减少约 3k 行代码与二进制体积。
- `m_closed` 在 `CCurlBuffer::Open()` 未重置为 `false`；当前 `FileFactory` 每次新建 `CFastCurlFile` 所以未触发，但一旦实现 `ReOpen` 或对象复用会立刻坏掉，建议顺手补上。
- `CFastCurlFile` 未实现 `GetDownloadSpeed()` / `GetProperty(FILE_PROPERTY_EFFECTIVE_URL)`，原生 CCurlFile 有；当前 buffermode=3 下影响小，但信息面板/排查可能拿不到有效 URL 和速度。

## 三、建议修复顺序

1. P1-1 日志脱敏 + 关闭默认 `CURLOPT_VERBOSE`（安全底线）。
2. P1-2 真机抓 Emby 实际播放 URL；若不带 `.iso` 后缀，改为最终 URL/Content-Type 二次判定，否则 R145 加速不生效。
3. P1-3 写/删/改名回退 `CCurlFile`（修 WebDAV 回归）。
4. P2-1 / P2-2 / P2-3 小改，随下个提交一起修。
5. P2-4 把 compile_check 参数化，并给 harness 加版本保护与缺失用例；修完后在构建机重新全量编译 + dune 真机确认。

## 四、审计备注

- 已核对可用的 Kodi 21.3 与 `avdvplus/xbmc@e0614d7a` 两套源码，补丁上下文一致。
- 上游核心 `CurlBuffer` 移植是机械变换（仅替换 kodi::Log / VFSUrl / GetUserAgent 等），逻辑未偏离上游 1.3.3；上述问题多为集成层与工程化缺口，不是引擎算法错误。
- 本报告不改代码，交给 WB 按上表修复；修复前不建议把 beta62 当正式版发布。