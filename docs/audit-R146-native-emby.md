# R146 CoreELEC Kodi 原生内置 Emby 实现与代码审计报告（2026-12-18）

目标：不安装 `plugin.video.emby` / `plugin.video.emby.vfs` / `vfs.stream.fast` 等插件，直接在 CoreELEC 的 Kodi C++ 源码中内置 Emby 登录、后台媒体库同步、详情页元数据、海报/背景图、收藏/续播、STRM/302/ISO 播放，并复用 R145 内置 FastVFS 视频缓存。

交付补丁：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`（必须在 `kodi-101.50-builtin-fastvfs.patch` 之后应用；不修改 FastVFS 补丁已有内容）。

## 一、实现内容

| 模块 | 路径（Kodi 源码） | 说明 |
|---|---|---|
| 数据类型 | `xbmc/filesystem/Emby/EmbyTypes.h` | 会话、条目、人员、媒体流、播放源结构 |
| Emby REST 客户端 | `xbmc/filesystem/Emby/EmbyClient.h/.cpp` | `System/Info/Public`、`Users/AuthenticateByName`、`Users/{id}/Items` 分页、`Items/{id}/PlaybackInfo`、`Library/Refresh`；认证头 `X-Emby-Authorization` / `X-Emby-Token` |
| 视频库同步 | `xbmc/filesystem/Emby/EmbyLibrary.h/.cpp` | Movie / Series / Episode 写入 Kodi 原生 `CVideoDatabase`：标题、原名、剧情、评分、年份、类型、演员、导演、UniqueID、HDR/编码/音轨/字幕、海报/背景/Logo/缩略图、已看/续播书签；清理过期 Emby 条目；同步 Emby 收藏 |
| 后台服务 | `xbmc/filesystem/Emby/EmbyService.h/.cpp` | 单例后台线程任务队列；登录并同步、手动同步、退出、服务端扫描、启动自动同步；会话写入 `special://profile/emby_session.json`（不存密码，0600）；全程 `CGUIDialogKaiToast::QueueNotification` 通知条，无模态对话框 |
| VFS 协议 | `xbmc/filesystem/Emby/EmbyFile.h/.cpp` | 注册 `emby://`：播放 `emby://play/{id}[.iso]`（解析 PlaybackInfo 后交给 `CFile`，HTTP(S) 流自动命中内置 FastVFS）；图片 `emby://image/{id}/{Type}.jpg?...`（token 走请求头） |
| 接入 | `FileFactory.cpp`、`filesystem/CMakeLists.txt`、`Application.cpp`、`Settings.*`、`MediaSettings.cpp`、`system/settings/settings.xml` | 启动时自动拉起服务、关闭时取消并停止；设置→媒体库新增 Emby 分组（服务器/用户名/密码/登录并同步/立即同步/扫描服务器/退出登录） |
| 文案 | `strings.po` 39610–39637 + `zhcn-extra.json` | 设置项、帮助和通知中英文文案 |

### 关键行为

- **登录**：`POST Users/AuthenticateByName`，成功后保存 token/服务器信息并立即后台同步。
- **扫描**：递归分页拉取 Movie/Series/Episode，写入原生视频库；首页 OPPO Cinema 皮肤现有“影片/连续剧”、详情页、海报墙直接读取这些原生数据。
- **路径**：电影/分集可播放路径 `emby://play/{id}`；ISO 追加 `.iso` 触发 Kodi UDF/蓝光镜像流式读取；剧集 `emby://series/{id}/`。
- **播放**：`ResolvePlaybackUrl` 调用 PlaybackInfo，缓存 5 分钟；同源 Emby 流自动追加 `api_key`，外部 302/STRM 直链保持原样不附 token；普通 HTTP(S) 流走 `CFile` → `FileFactory` 既有 FastVFS 路由。
- **通知不弹窗**：同步开始、进度（4 秒节流）、完成、失败、登录、退出、扫描均用通知条；关闭 Kodi 时取消同步且不弹错误。
- **安全**：日志不打印密码/token/完整播放 URL；session 不存密码；只有同源 URL 追加 token；收藏同步保留用户原收藏。

## 二、代码审计结论

**静态审计与本地模拟测试通过，未发现阻断性代码缺陷；尚需在 WB 构建机做真实交叉编译与真机联调后签收。**

| 检查项 | 结果 | 说明 |
|---|---|---|
| 新增/修改 C++ 语法检查 | PASS | 4 个新 cpp（`EmbyClient/Library/File/Service`）以 Kodi 头文件 + fmt 9.1.0 / rapidjson 1.1.0 / spdlog 1.11.0 执行 `g++ -std=c++17 -fsyntax-only`，全部 PASS；旧文件（Settings/MediaSettings/Application/FileFactory）改动很小但依赖 libavutil/tinyxml/kodi-dev Interface 头，需完整构建验证 |
| 本地 mock Emby 联调 | PASS | 用真实 `EmbyClient.cpp` + libcurl stub 搭本地 mock Emby：登录取得 token/userId/server；`GetItems` 解析 ISO/收藏/续播/HDR DOVI/人员/流信息；`GetPlaybackInfo` 生成正确 stream URL 且外部 302 直链不附 token；HTTP 401 返回“认证失败，请重新登录” |
| 补丁可应用性 | PASS | 基于 `git archive HEAD` + `kodi-101.50-builtin-fastvfs.patch` 副本，`git apply --check` 与 `git apply` 均成功，应用后 `xbmc/filesystem/Emby/` 与工作区逐字节一致（85078 bytes） |
| `scripts/smoke-test-dune` | PASS | 新增第 34 节原生 Emby 门禁（补丁模块/接口/认证头/ISO/图片/设置/通知/中英文案/禁止模态对话框/禁止重复 FastVFS）后：`PASS=249 FAIL=0 SKIP=106`（106 项为无构建产物镜像级 SKIP） |
| `scripts/lint.sh` | PASS | `FAIL=0 SKIP=1`（aarch64 ASan 依赖缺失跳过），kdk 皮肤 errors=0 |
| 真实 CoreELEC/Kodi 交叉编译 | 未执行 | 当前环境无完整工具链/构建目录/约 4GB 内存限制；补丁已按 Kodi Omega 21 源码接口编写，需 WB 构建机验证 |
| 真机播放与皮肤详情页 | 未执行 | 需真实 Emby 4.x 服务验证同步耗时、海报加载、收藏打开、STRM/302/ISO（HDR/DV）播放及 FastVFS 命中 |

### 审计中已修复的问题

1. **收藏电影曾生成无效播放 URL**：改为收藏目标 `emby://play/{id}`（`isFolder=false`），剧集收藏改为 `videodb://tvshows/titles/{idShow}/`（`isFolder=true`）。
2. **切换已看/取消续播残留书签**：`ApplyUserData` 在已看或无进度时调用 `ClearBookMarksOfFile(path, CBookmark::RESUME)`。
3. **清理失效条目未使用动态路径**：`CleanupStale` 优先使用 `GetDynPath()`，并清理不再存在的 Emby 分集。
4. **关闭 Kodi 时同步线程阻塞或误报错**：增加原子取消标志，`Stop()` 置位并 join，取消时不弹错误通知。
5. **日志/会话安全**：播放日志仅记录“http/emby”类型而不记录 URL；session 不写入密码，权限设为 0600；图片 token 放请求头，不进入 URL。

### 已知风险与待真机确认

- **真实 Emby 4.x 响应差异**：目前 mock 覆盖了核心接口，仍需确认真实库的 `Fields` 兼容性、分页边界（>1000 条目）、大库同步耗时；当前为全量扫描，无增量同步与播放进度回写 Emby。
- **ISO/蓝光目录播放**：`emby://play/{id}.iso` 依赖 Kodi `IsDiscImage` 进入 UDF/BD 流式读取；若 Emby 侧该条目是目录型蓝光而不是单 ISO 文件，需要后续扩展 `emby://play/{id}/BDMV/...` 路径映射。
- **收藏并发**：同步收藏写回 `FavouritesService` 时保留用户原有收藏，但未在真机验证与界面收藏操作的并发刷新。
- **设置可见级别**：Emby 设置项均为 level 1，CoreELEC 默认标准级别可见；若用户调低设置级别可在“设置→媒体库”切回标准/专家查看。
- **登录屏模式**：`Application::Initialize` 中服务启动位于 `if (!profileManager->UsingLoginScreen())` 块内；CoreELEC 默认无登录屏会自动启动，如开启多用户登录屏需后续补登录后启动逻辑。

## 三、应用方式

补丁位于 CoreELEC 源码树包目录下，构建时按文件名顺序自动依次应用：

```
projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-101.50-builtin-fastvfs.patch
projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch
```

无需安装任何 Emby Python 插件；OTA/刷机包构建后自动内置。首次使用：设置 → 媒体库 → Emby，填写服务器地址（如 `http://192.168.1.10:8096`）、用户名、密码，点击“登录并同步”，右上角通知条会显示同步进度；完成后进入“影片/连续剧”即浏览 Emby 媒体库与详情页。