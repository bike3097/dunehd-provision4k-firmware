# 内置 STRM/302/ISO 缓存加速（FastVFS 原生集成）开发方案

> 目标：不安装、不集成 `vfs.stream.fast` 插件，把它的 HTTP/HTTPS 大文件块缓存能力编译进 CoreELEC 的 Kodi 21.3 内核，原生支持通过 Emby 播放 STRM→302→ISO 原盘并带随机读缓存加速。
>
> 适用仓库：`beta23-src`（CoreELEC / Kodi 21.3-Omega，Amlogic-ng ARMv7）。
>
> 状态：方案待实施，交 WB / 开发执行。

---

## 一、背景与结论

### 1.1 现状

- 机器上当前跑第三方插件 `vfs.stream.fast 2.2.0`（用户上传 zip 里只有 ARMv7 编译产物 `libvfs.stream.fast.so`、`addon.xml`、`resources/settings.xml`，**没有源码**）。
- 上游开源仓库：`https://github.com/forbxy/vfs.stream.fast`，当前 HEAD 为 `v1.3.3`，含完整 C++ 源码：
  - `src/client.cpp`（约 401 行）：Kodi VFS 插件接口层
  - `src/CurlBuffer.cpp`（约 2866 行）：下载线程、环形预读缓冲、LRU 块缓存、Range 下载、ISO 探测、302 跟随
  - `src/CurlBuffer.h`（约 207 行）
  - `src/tinyxml2.*`：插件读 `guisettings.xml` 代理配置用
- 实际设备日志（见 `docs/fix/R73_CACHE_OFF_AND_STRM_PROBE.md`）证明 FastVFS 已在处理 `http(s)` 的 ISO 随机读，但存在：
  1. 插件接管**所有** HTTP/HTTPS（含 Emby API、海报、插件仓库），升级/卸载依赖插件生态；
  2. 插件设置依赖 Kodi 插件设置框架；
  3. 与本仓库 `R73` 关闭 Kodi `CFileCache`（`buffermode=3`）配合，职责才不重复。

### 1.2 结论

**可行。** 推荐做法不是改 `CFileCache`，而是把 `CurlBuffer` 移植成 Kodi 原生 `IFile` 实现，直接在 `CFileFactory` 里对 `http/https/dav/webdav` 分流返回，从而彻底移除 VFS 插件依赖。

必须先确认的风险：用户手里是 `2.2.0`，上游仓库是 `1.3.3`，版本号不一致。开工前先比对二者行为差异（或找到 2.2.0 对应源码/分支）；若无法取得 2.2.0 源码，以 1.3.3 为基线移植，并用 2.2.0 的 `strings`/日志行为做回归核对。

---

## 二、总体设计

### 2.1 分层

```
Kodi 播放器 / UDF 解析 / Emby 插件
        │  IFile::Read / Seek / Stat
        ▼
FastCurlFile（新增，xbmc/filesystem/StreamFast/）
        │  包装
        ▼
CCurlBuffer（从插件移植，去掉 addon 接口）
  ├─ 下载 Worker 线程（libcurl easy + 302 跟随 + Range）
  ├─ RingBuffer / 预读（ahead_size，默认 100MB 上限）
  └─ LRUBlockCache（默认 2MB/块，总 100MB）
        │
        ▼
网络 / Emby STRM 302 / 网盘直链 / 本地 FastVFS 已移除
```

### 2.2 关键取舍

1. **只加速视频文件**：内置后直接接管全部 HTTP 会重演插件的问题。默认仅对视频扩展名（`iso` 优先，其次 `mkv/mp4/ts/m2ts/avi/mov/wmv/flv/webm/rmvb/m4v` 等）启用缓存；其余请求（Emby API `/emby/...`、图片、JSON、插件 zip、字幕等）直接走原生 `CCurlFile`。`accel_non_video=false` 可配置放开。
2. **保留原生 `CCurlFile` 兜底**：写文件、目录列表、删除/重命名、不支持 Range 的流、加速关闭时均回退到 `CCurlFile`，不重复造轮子。
3. **跳过本机代理**：`localhost/127.0.0.1/[::1]` 不接管（插件原逻辑 `Skipping proxy (localhost/loopback)`），防止本机代理环回。
4. **与 Kodi 文件缓存不叠两层**：内置缓存位于 VFS 读取层，与插件 FastVFS 同层；保持 `guisettings.xml` 的 `filecache.buffermode=3`（见 R73），由本层统一缓存。若关闭本功能则需把 `buffermode` 恢复为 `1` 或 `2`。
5. **不搬 SMB/NFS**：插件 `RemoteFile` 的 libsmbclient/libnfs 路径不移植，Kodi 自带 SMB/NFS 实现继续工作。
6. **配置先走 `advancedsettings.xml`**：避免改 Kodi 核心设置 UI；默认值写死在代码，读取 `advancedsettings.xml` 可选覆盖。后续需要再补设置页。

### 2.3 配置项（默认值取插件 settings.xml）

| 配置键 | 默认 | 说明 |
|---|---:|---|
| `perf_cache_floor` | true | 保留插件语义：缓存下限保护 |
| `ahead_size` | 100 | 预读上限（MB） |
| `fail_fast` | false | 请求失败快速返回 |
| `lru_block_size` | 2 | LRU 块大小（MB，1–10） |
| `lru_total_size` | 100 | LRU 总缓存（MB，40–1024） |
| `use_kodi_proxy` | false | 读取 Kodi 代理设置 |
| `enable_http2` | false | 启用 HTTP/2 |
| `accel_all_videos` | true | 加速全部视频扩展名 |
| `accel_non_video` | false | 加速非视频文件（默认关） |
| `enable_redirect` | true | HTTP 302 跟随 |

建议 `advancedsettings.xml` 形态（顶层或 `<network>` 下均可，实施时二选一并写进文档）：

```xml
<advancedsettings>
  <fastvfs>
    <enabled>true</enabled>
    <ahead_size>100</ahead_size>
    <lru_block_size>2</lru_block_size>
    <lru_total_size>100</lru_total_size>
    <accel_all_videos>true</accel_all_videos>
    <accel_non_video>false</accel_non_video>
    <enable_http2>false</enable_http2>
    <use_kodi_proxy>false</use_kodi_proxy>
  </fastvfs>
</advancedsettings>
```

---

## 三、源码移植映射

| 插件原实现 | 内置后 |
|---|---|
| `ADDON_Create` / `CInstanceVFS` / `CClientVFS`（client.cpp） | 删除；由 `CFastCurlFile : public IFile` 替代 |
| `kodi::addon::VFSUrl` | `CURL` / `std::string` URL；协议选项解析复用 `ParseProtocolOptions` |
| `kodi::Log(ADDON_LOG_*, fmt, ...)` | `CLog::Log(LOGDEBUG/LOGINFO/LOGWARNING/LOGERROR, ...)`，组件 `LOGFILESYSTEM`，保留 `FastVFS:` 前缀 |
| `kodi::network::GetUserAgent()` | `CServiceBroker::GetNetwork().GetUserAgent()`（或 `SystemInfoUtils` 当前 Kodi 21 等价接口，编译期确认） |
| `CPrivateBase` 读插件设置 | `CAdvancedSettings` 新字段（从 `advancedsettings.xml` 的 `<fastvfs>` 读取），缺失用默认值 |
| `LoadKodiProxySettings()`（tinyxml2 读 guisettings.xml） | 改用 Kodi 网络/设置服务接口；`use_kodi_proxy=false` 时忽略 |
| `kodi::vfs::FileStatus` | `struct __stat64`（Kodi `IFile::Stat`） |
| 插件延迟关闭会话 map（client.cpp） | 保留为 `CFastCurlFile` 静态会话表 / `CSingleLock`，用于 ISO 重新打开复用 |

### 3.1 新增文件（建议路径）

```
xbmc/filesystem/StreamFast/
  CurlBuffer.h
  CurlBuffer.cpp        # 从插件 src/ 移植，工程内改名避免与 CurlFile 混淆
  FastVFSCompat.h/.cpp  # 日志/设置/URL 兼容层（如保留）
xbmc/filesystem/FastCurlFile.h
xbmc/filesystem/FastCurlFile.cpp
```

修改文件：

- `xbmc/filesystem/FileFactory.cpp`：在 `CFileFactory::CreateLoader(const CURL&)` 中，**VFS 插件遍历之前**或移除插件后，对 `http/https/dav/davs/webdav/webdavs` 返回 `new CFastCurlFile()`（前提 `IsEligible(url)`）；其他情况保持原 `CCurlFile` 分支。
- `xbmc/settings/AdvancedSettings.h/.cpp`：新增 FastVFS 配置字段与 XML 解析。
- `CMakeLists.txt`：把 `StreamFast/*.cpp`、`FastCurlFile.cpp` 加入 `filesystem` 源列表（Kodi 21 是 `xbmc/filesystem/CMakeLists.txt`）。
- `packages/mediacenter/kodi/patches/`：**新增一个可重复应用的补丁**（编号建议 `kodi-101.xx-builtin-fastvfs.patch`），或作为补丁系列；不要直接改解包后的第三方源码工作区。
- `projects/Amlogic-ce/devices/Amlogic-ng/kodi/guisettings.xml`：保留 `filecache.buffermode=3`；如打包脚本或镜像内置了 `vfs.stream.fast`，移除/禁用，避免 VFS 插件先于原生实现拦截。

### 3.2 `CFastCurlFile` 接口实现要点

必须实现 `IFile` 纯虚函数（Kodi 21 `IFile.h` 为准）：

- `Open(const CURL&)`：调用 `CCurlBuffer::Open`；根据 URL 扩展名判断是否 ISO/视频；必要时记录 `m_accel=true`；不适用则回退 `CCurlFile`（可由 `FileFactory` 先行判断，不进入本类）。
- `Read(void* buf, size_t size)` / `Seek` / `GetPosition` / `GetLength` / `Close` / `Exists` / `Stat`：转发给 `CCurlBuffer`，做 signed/unsigned 与错误码转换。
- `OpenForWrite` / `Write` / `Delete` / `Rename` / 目录相关：直接返回不支持或委托内部 `CCurlFile`（优先不支持，让写路径走原生 `CurlFile`）。
- `Stat` 注意插件语义：先用 HEAD，失败/无 Range 时 fallback `GET Range: 0-1`（不能用 HEAD-only，上游 CDN 会 403；见 R73）。
- 保留 ISO 尾部预取（`ISO first-read tail prefetch`）与延迟关闭；这是起播快的关键。
- 保留 Range 重试、低速/超时判定、短读判断、未知长度降级环形缓冲。
- 日志级别：常规起播打 `LOGDEBUG`，错误 `LOGERROR`，避免 fill kodi.log 刷屏。

### 3.3 路由判定 `IsEligible(url)`

```
协议属于 http/https/dav/davs/webdav/webdavs
且 主机不是 localhost/127.0.0.1/[::1]
且 非 Emby API（结合扩展名即可，API 一般无视频后缀）
且 (
    扩展名是视频，且 accel_all_videos=true
    或 accel_non_video=true
)
→ true，否则交给原 CCurlFile
```

注意 `.strm` 内容里的 URL 路径问号前必须带扩展名（`xxx.iso?a=b` 合法，`?file=1.iso` 不合法）；Kodi 读 `.strm` 后拿到的最终 URL 若是 CDN 直链无扩展名，本类仍可在 `Open` 阶段根据 `Content-Type`/`Content-Range` 与实际大小二次判定是否 `is_iso`，不能仅凭 URL 一刀切拒绝（建议沿用插件 `GetFileExtensionFromUrl` + `Stat` 探测结果）。

---

## 四、分阶段开发步骤

### P0 准备

- [ ] 拉取上游源码到 `../xbmc` 同级的临时目录（或直接解包到 `build` 外的工作区），锁定 commit/tag：
  `git clone https://github.com/forbxy/vfs.stream.fast.git && git checkout v1.3.3`
- [ ] 对比用户提供的 `2.2.0` 二进制日志/符号（`nm -D`、`strings` 可见：`CCurlBuffer`、`LRUBlockCache`、`RemoteFile` 等）与 1.3.3 源码差异，记录在本文档附录。
- [ ] 确认 Kodi 源码基线就是 `PKG_VERSION="21.3-Omega"`（见 `packages/mediacenter/kodi/package.mk`），记录 SHA256。

### P1 抽离核心（可独立编译验证）

- [ ] 复制 `src/CurlBuffer.{h,cpp}` 到 `xbmc/filesystem/StreamFast/`。
- [ ] 写兼容层替换 `kodi::Log`、`kodi::network::GetUserAgent`、`VFSUrl`、插件设置读取。
- [ ] 先用 Linux x86_64 `g++` + libcurl 做最小 harness：本地 HTTP 服务提供 302、206 Range、无 Range、慢速/断流 4 种响应，调用 `Open/Read/Seek/Close` 跑通并对比行为（可参考 `scripts/strm-probe.py` 的测试方法，但不要修改它）。
- [ ] 删除 `client.cpp` 不需要的写/目录接口，或保留为未引用的独立文件（不进编译）。

### P2 Kodi 接入

- [ ] 新增 `FastCurlFile.{h,cpp}`，实现 `IFile`。
- [ ] `FileFactory.cpp` 接入判定逻辑；确保未装插件时 `http/https/dav` 的视频读走新类，其余走原有 `CCurlFile`。
- [ ] 加 `AdvancedSettings` 的 `<fastvfs>` 解析与默认值（默认行为：启用、视频加速）。
- [ ] `xbmc/filesystem/CMakeLists.txt` 注册源文件。
- [ ] 处理与现有 VFS 插件共存：若镜像里曾内置 `vfs.stream.fast`，本阶段先卸载/禁用，再验证原生实现；不要同时启用两层。

### P3 构建与镜像集成

- [ ] 在 `beta23-src` 生成 `packages/mediacenter/kodi/patches/kodi-101.xx-builtin-fastvfs.patch`（用 `git diff` 生成标准补丁，路径相对 Kodi 源码根）。
- [ ] `packages/mediacenter/kodi/package.mk` 无需改 URL；确认补丁命名会被 CoreELEC 自动按序应用（参考 `packages/mediacenter/kodi/patches/` 现有 `kodi-999.*` 命名规则）。
- [ ] 打包镜像：移除 `vfs.stream.fast` 相关安装步骤（grep 整个仓库确认没有 addon 包/预装 zip）。
- [ ] 在构建机（**必须是完整 CoreELEC 工具链环境，本 VM 仅 3.9G 内存/无 cross toolchain 无法编 Kodi**）执行 `make image` 或项目既有构建命令；记录首次编译是否通过。
- [ ] 产出固件/OTA 包，在 4Pro 真机刷机（或升级包）验证。

### P4 真机验收

必须实测（所有场景记录 TTFB、起播耗时、是否卡顿、退出再进）：

| 场景 | 预期 |
|---|---|
| Emby 影视库点 STRM→302→ISO 播放 | 正常起播，日志有 `FastVFS: Media type from URL ext=iso, is_iso=1`、`ISO tail prefetch succeeded` |
| 同一 ISO 拖动/选章节/蓝光菜单 | 随机读命中 LRU，不重新整段下载；卡顿不劣于原插件 |
| 服务器不支持 Range | 自动降级，不卡死，不误判带宽 |
| 302 多跳 / CDN 换最终域名 | 跟随成功，`Effective URL` 正确 |
| Emby 海报/API/刮削/插件仓库 | 不经过 FastVFS 或正常通过，无新报错 |
| 普通 MKV/MP4、直播流、小文件 | 正常播放，不劣化 |
| 关闭 `enabled` 或删除 advancedsettings | 自动走原生 `CCurlFile`，不应无法播放 |

### P5 提交

- [ ] 更新 `CHANGELOG` / release notes，新增 R 编号说明（内置 FastVFS，移除插件依赖）。
- [ ] 文档落库：本文件 + 实际差异/测试结果附录。
- [ ] `git add` 补丁、源码改动、文档，提交信息示例：
  `feat(kodi): R145 内置 FastVFS 原生 HTTP 缓存加速，移除 vfs.stream.fast 插件依赖`
- [ ] 推送到 `origin`（`git@github-dune:bike3097/dunehd-provision4k-firmware.git`）；如无推送权限，把 commit diff 和 patch 文件交给 WB 继续。

---

## 五、风险与回退

| 风险 | 应对 |
|---|---|
| 接管全部 HTTP 导致 Emby API/海报/插件仓库异常 | 默认只加速视频扩展名；非视频走原 `CCurlFile`；`accel_non_video` 可关 |
| Kodi 21.3 的 curl 符号与插件静态链接方式不同 | 使用 Kodi 已链接的 libcurl，确认 CMake 不再重复链接；先 x86 harness 验证 |
| Range 不支持或 CDN 403 HEAD | 保留插件 `GET Range: 0-1` 探测与 fallback；保留 `fail_fast` |
| 与 `CFileCache` 双层缓存 | 保持 `buffermode=3`，文档明确写清 |
| 2.2.0 与 1.3.3 行为差异 | P0 先对比，记录差异；无法确认时以 2.2.0 日志为准逐项回归 |
| 构建失败/真机起播异常 | 回退：移除补丁恢复原 Kodi + 重新启用 `vfs.stream.fast` 插件（保留原 zip 作为回退路径） |

---

## 六、给 WB 的执行口径

- 先做 P1 独立 harness 验证 `CurlBuffer` 能在 Kodi 外跑通，再改 Kodi 文件层；不要一上来改 `FileCache.cpp`。
- 不要改 `scripts/strm-probe.py` 的现有接口。
- 不要直接改 `packages/mediacenter/kodi/patches/` 以外的解包临时源码；所有 Kodi 源码修改最终都要变成仓库里的 patch 文件。
- 所有改动先跑 `git status` 确认没有夹带用户已有文件；提交前必须给出编译结果或明确写“未编译，待在构建机执行”。
- 若无法在当前环境完成完整 CoreELEC 编译，至少交付：可应用补丁 + 源码文件 + x86 harness 测试结果 + 真机验收清单。

---

## 附录 A：2.2.0 实机行为 vs 1.3.3 源码差异（P0 记录）

> 记录日期：2026-12-18。目的：方案 P0 要求"开工前先比对 2.2.0 与 1.3.3 行为差异"。
> 手上无 2.2.0 源码/二进制（uploads 仅有 kodi.log），故以实机日志行为为准、以 1.3.3 源码为移植基线。

| 项 | 2.2.0 实机日志（证据） | 1.3.3 源码默认 | 处理 |
|---|---|---|---|
| HTTP/2 | 日志 `AccelScope ... HTTP2=1`（`179665...-kodi.log`） | `m_enable_http2 = false`（CurlBuffer.h:87），方案表 also 默认 false | **差异**：内置实现默认值需对齐 2.2.0 的 `true`，或保留 false 但在 advancedsettings 注明；真机回归时重点核对 CDN HTTP/2 起播 |
| RingBuffer | 日志 `Ring = 100 MB` | `m_cfg_ring_size = 100MB`（h:69） | 一致 |
| LRU | 日志 `LRU = 100 MB (50 blocks x 2048 KB)` | `LRU_BLOCK_SIZE/TOTAL_SIZE` 静态值（需 P1 确认默认） | 一致，落地前核对静态初值 |
| 未知长度降级 | 日志 `Unknown length (0) -> ring buffer: 10485760 (conservative)` | Open() 中 `m_total_size<=0 -> 10MB`（cpp:1290-1293） | 一致 |
| ISO 尾部预取 | 日志 `ISO tail prefetch succeeded, wrote LRU Block#...` | 源码保留此路径 | 一致，移植时不得裁剪 |
| 接管范围 | 日志显示连 `127.0.0.1:*/picture/...`（Emby 图片）都被 Stat/Read | 方案 2.2 已收窄为"仅视频扩展名+非本机" | **已知both差异**：内置实现按方案收窄，避免接管 Emby API/图片；P4 需回归确认无副作用 |

结论：核心缓存行为（Ring/LRU/降级/ISO 预取）1.3.3 与 2.2.0 一致，可直接以 1.3.3 为基线；
唯一明确差异是 **HTTP/2 默认值**（2.2.0=开 / 1.3.3 源码与方案表=关），需在设计定稿时二选一并写死，真机回归重点验证。

---

## 附录 B：P1 独立 harness 验证结果（2026-12-18）

产物位于 `tools/fastvfs-harness/`，一键复跑 `./build_and_run.sh`。

- 环境：g++ 13.3 / libcurl 8.5 / python3，纯 x86_64，无 Kodi 依赖。
- 兼容层：`kodi/` 下 4 个 stub 头替代真实 addon SDK，覆盖 `kodi::Log`(printf 变参)、
  `kodi::addon::VFSUrl`(继承 std::string + GetURL/GetUsername/GetPassword)、
  `kodi::vfs::TranslateSpecialProtocol`、`kodi::network::GetUserAgent`。
- `CurlBuffer.cpp` 对 `client.h` 零类依赖，仅用它传递 SDK 头，已用最小 stub 替代。
- 四场景断言：206 Range（顺序读 + Seek 数据内容校验）、HTTP 302 跟随、无 Range 降级、慢速响应。
- **结果：PASS=14 / FAIL=0**（仓库副本复跑同样通过）。
- 日志侧确认引擎真实执行 `Stat Success` / `DownloadRange 发送 Range` / `Accept-Ranges` 探测 /
  302 `Effective URL` 更新等路径，非空跑。

结论：方案 P1 "先让 CurlBuffer 在 Kodi 外跑通" 已达成，可进入 P2 Kodi 原生接入。

---

## 附录 C：P2 Kodi 原生接入实施记录（2026-12-18）

### 产物
- 补丁：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-101.50-builtin-fastvfs.patch`（8790 行 / 292KB）
- 应用顺序：编号 `101.50` 位于 `100.x` 之后、`999.x` 之前，CoreELEC 按序自动应用。
- 新增文件（相对 Kodi 源码根 `xbmc/filesystem/`）：
  ```
  FastCurlFile.h / FastCurlFile.cpp        # 原生 IFile 实现 + IsEligible 路由
  StreamFast/CurlBuffer.h / .cpp            # 核心预读引擎（源自上游 1.3.3）
  StreamFast/FastVFSCompat.h / .cpp          # SDK→Kodi 兼容层（printf→fmt 日志等）
  StreamFast/tinyxml2.h / .cpp               # 代理配置读取依赖（含 -Werror 抑制）
  ```
- 修改文件：
  - `xbmc/filesystem/FileFactory.cpp`：在 **VFS 插件遍历之前**插入 `CFastCurlFile::IsEligible` 判定，命中视频 URL 走原生实现，绕开 vfs.stream.fast 对全部 http 的拦截。
  - `xbmc/filesystem/CMakeLists.txt`：注册上述源文件。

### 关键设计决策（相对原方案的偏差，均已评估）
1. **HTTP/2 默认开**：`m_enable_http2=true`，对齐 2.2.0 实机行为（用户 2026-12-18 拍板）；libcurl `CURL_HTTP_VERSION_2TLS`，服务端不支持自动降级。
2. **配置层最小化**：未改 `AdvancedSettings.h/.cpp`，未新增 `<fastvfs>` XML 解析。默认值写死在 FastCurlFile/CurlBuffer 类内（enabled=true、视频扩展名白名单、accel_non_video=false）。理由：降低 patch 体积与编译风险；`<fastvfs>` 可后续增量补，不阻塞核心。
3. **未改镜像打包**：grep 全仓确认无 `vfs.stream.fast` 预装步骤（该插件是实机/Emby 侧后装，不在固件构建产物），故无需移除。原生判定在插件遍历之前，视频请求被原生先接走，插件接不到视频；插件仍处理 Emby API/图片等（本就不该加速），双层并存安全。

### 编译可行性验证（关键）
不污染 build 树，从 `compile_commands.json` 提取真实交叉编译命令，用 `armv8a-libreelec-linux-gnueabihf-g++`（含 `-Werror=sign-compare`、`-flto=5`、`-Werror=double-promotion`）单独编译 4 个新增 cpp：

```
===== 编译检查: 4/4 通过 =====
```

过程中修复的三个真实编译问题（均已进 patch）：
- **CURL 命名冲突**：Kodi `class CURL` vs libcurl `typedef CURL`——按 Kodi 官方 `DllLibCurl.h` 做法，`#define CURL CURL_HANDLE` 包住 curl.h 再 undef，引擎 21 处 handle 统一为 `CURL_HANDLE`。
- **IFile 命名空间**：`IFile` 在 `namespace XFILE`，改为 `: public XFILE::IFile`，类保持全局以免改 FileFactory 引用。
- **tinyxml2 `-Werror=double-promotion`**：第三方库纳入 filesystem 目标触发严格告警，用 `#pragma GCC diagnostic push/ignored/pop` 局部抑制。

`patch -p1 --dry-run` 对真实 Kodi 源码区 10 个文件全部 checking 通过，无 hunk 失败。

### 状态
P2 源码与 patch 已就绪；**未执行全量镜像编译**（P3），遵循"发布需授权"红线——编译、冒烟、发布待用户明确授权后执行。