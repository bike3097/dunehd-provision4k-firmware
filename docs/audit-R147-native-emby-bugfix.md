# R147 原生 Emby 代码审计与缺陷修复（2026-12-18）

拉取远端后审计对象：`c5c7378547 fix(kodi): 修复 R146 原生 Emby 编译失败并递增 beta63` 之上的 `kodi-102-native-emby.patch`（17 文件）。
审计方式：逐文件静态审计 + 本地语法检查（g++ -fsyntax-only，真实 Kodi 头文件 + fmt/rapidjson/spdlog/tinyxml/tinyxml2）+ 补丁零 fuzz 应用验证 + `lint.sh` / `smoke-test-dune` 门禁。

## 一、已修复缺陷（本轮提交）

| # | 级别 | 问题 | 影响 | 修复 |
|---|---|---|---|---|
| 1 | P1 安全 | Emby 密码明文进入 `guisettings.xml` | 设置项 `emby.password` 是普通 `edit` 设置，用户点「登录并同步」后密码会随设置保存落盘，任何人可读固件配置或备份拿到密码 | 登录分支取到密码后立即 `SetString(SETTING_EMBY_PASSWORD, "")`，密码只参与一次性换 token，不再持久化；会话文件本来也不存密码 |
| 2 | P1 功能 | 退出登录后视频库残留 `emby://` 死条目 | 点「退出登录」后「影片/连续剧」里仍列出全部 Emby 条目，点播放必然失败，只能手动清库 | 新增 `CEmbyLibrary::Purge()`：以空同步集合走一次 stale 清理，删掉全部 `emby://` 电影/剧集/分集并清 `[Emby] ` 收藏，随后发 `OnRefresh` 刷新界面 |
| 3 | P1 稳定性 | 分页无防护，服务端忽略 `StartIndex` 会重复入库 | 反向代理/兼容层忽略分页参数时，同一页 200 条会被反复拉取，最多 500 页 × 200 = 10 万条重复写入 `files`/`movie` 表，同步几乎卡死、库被污染 | 记录上一页首条 id，若与当前页首条相同立即跳出；空页跳出；终止条件改为按原始数组长度判断 |
| 4 | P1 体验 | 同步进度通知条堆积 | 原 4 秒节流 + 每条 4 秒展示，大库同步会排队几十条通知，同步结束后还要弹一两分钟才播完 | 进度节流放宽到 10 秒，并限制单次同步最多 6 条进度通知；开始与完成通知保留 |
| 5 | P2 播放 | 外部 302 / STRM 签名直链被缓存 5 分钟 | 外部直链带过期签名，缓存后在有效期内反复播放旧 URL，反而更早失效，表现为「刚还能播，过一会必失败」 | 只缓存本机自建的 Emby 流地址，外部直链每次重新解析、不缓存 |
| 6 | P2 播放 | 播放解析在主线程最长阻塞 15 秒 | Emby 离线/丢包时点播放，界面会僵住十几秒才有反应 | 客户端支持独立超时，播放解析路径改为 8 秒；媒体库同步仍用 15 秒 |
| 7 | P2 详情页 | 季度没有海报 | 剧集详情页的季度列表只有文字，和 OPPO Cinema 风格详情页不搭 | 同步时按分集汇总季号，把剧集海报/背景写入 `seasonArt`（含「全部季度」），季度瓦片有图 |
| 8 | 编译 | 本地源码缺 `settings/SettingsComponent.h` | 构建机已直接改补丁修好该编译错误，但本地 `kodi-work` 源码未同步，一旦由本地重新生成补丁会把修复覆盖掉 | 已把该 include 同步进源码，`MediaSettings.cpp` 本地语法检查 PASS，重新生成的补丁保留修复 |

## 二、审计中确认无问题的点

- `performed` 路径：`SetDetailsForEpisode(details, art, idShow, -1)` 第四参是 `idEpisode`（非季号），传 -1 表示按路径查重，用法正确；`AddNewEpisode` 内部 `AddFile` 会把播放路径写进 `files/path` 表，因此 `SetPlayCount` / `AddBookMarkToFile` 按路径写入有效。
- `GetPlaybackSources` 对空 `MediaSources` 已做判空并返回错误，`ResolvePlaybackUrl` 的 `sources.front()` 不会越界。
- `PlaybackInfo` 401/403 才提示「登录过期」，其余错误只写日志，不刷屏。
- 锁顺序：`m_taskMutex` → `m_sessionMutex` 单向获取，`Process` 不回取 `m_taskMutex`，无死锁路径；关闭时 `m_stopRequested` 取消同步且不弹错误。
- 外部 URL 同源判定用协议 + 主机 + 端口三元组，跨源一律不加 token；图片 token 走请求头不进 URL。
- `GetEpisodesNav` 清理用 `idShow` 过滤，`DeleteTvShow` 级联删除分集，不会误删用户自建库条目（只处理 `emby://` 前缀）。

## 三、仍然存在的已知限制（未改，记录在案）

1. 只支持单文件 ISO；Emby 侧为目录型蓝光（BDMV 结构）的条目无法直接播放，需要后续扩展 `emby://play/{id}/BDMV/...` 路径映射。
2. ISO 依赖服务端返回 `Content-Length`；若中间层用 chunked 不返回长度，Kodi 的 UDF 读取会失败。
3. 每次同步都是全量扫描，没有增量同步，也没有把 Kodi 播放进度/已看状态回写 Emby。
4. Emby 合集（BoxSet）不导入 Kodi 电影合集。
5. `emby://series/` 仅作剧集父路径，不进「文件」视图浏览；库视图不受影响。
6. 开启多用户登录屏时，服务在登录后才应启动，当前逻辑位于 `!UsingLoginScreen()` 分支内，登录屏模式下不自动启动。
7. 同一影片的多版本（多 MediaSources）会以同一 id 入库只保留一条，不同 id 的多版本会各自成为一条（与 Emby 条目一致）。

## 四、验证结果

| 检查 | 结果 |
|---|---|
| 4 个 Emby cpp 语法检查 | PASS（4/4） |
| `MediaSettings.cpp` 语法检查（含本次改动 + SettingsComponent 修复） | PASS |
| 补丁生成（base + FastVFS 后 17 文件 diff） | PASS，88786 bytes |
| `patch -p1 --fuzz=0` 应用 | PASS，`xbmc/filesystem/Emby/` 与源码逐字节一致 |
| `scripts/smoke-test-dune` | PASS=249 FAIL=0 SKIP=106（第 34 节新增 8 条回归断言） |
| `scripts/lint.sh` | FAIL=0 SKIP=1 |
| 真实交叉编译 / 真机 | 本轮未执行，需构建机重编 beta64 后验证 |

新增门禁断言（`scripts/smoke-test-dune` 第 34 节）：`settings/SettingsComponent.h` 包含、密码清空、`CEmbyLibrary::Purge`、`seasonArt[-1]`、`lastFirstId` 分页保护、`if (!isExternal)` 缓存保护、`client.SetTimeout(8)`、`kMaxProgressToasts`。