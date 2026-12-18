# WB 交接：R147 原生 Emby 后续处理 / 验收 / 检测优化清单（2026-12-18）

> 交接对象：WorkBuddy（构建机 + 真机）
> 代码基线：`coreelec-21-cpm` 分支 `744c8638a5`（beta64，含 R147 修复；本轮又追加一处 OTA 旧密码清理，见 §1.4）
> 交付物：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`（89558 bytes，17 文件，必须在 `kodi-101.50-builtin-fastvfs.patch` 之后应用）
> 本机已完成：静态逐文件审计、4 个 Emby cpp + `MediaSettings.cpp` 语法检查、补丁零 fuzz 应用验证、`lint.sh`、`smoke-test-dune`
> 本机无法完成：真实 armv8a 交叉编译、真机 Emby 4.x 联调、真机播放链路（无工具链 / 无构建目录 / 无真机）

---

## 一、必做项（构建机，按顺序）

### 1.1 重编 beta64 并确认产物

```bash
cd <repo>
git pull                      # HEAD 应为本次推送的 R147 提交
make clean && scripts/image release
```

判据：
- 编译 `exit=0`，jobs 全通（beta63 为 327/327，本版新增文件数不变，job 数应一致）
- `kodi.bin` 仍含：`CEmbyService`、`emby://`、`X-Emby-Authorization`、`X-Emby-Token`
- `kodi.bin` **新增**应含：`ClearStoredPassword` 对应的 `removed stored Emby password`
- R145 FastVFS 特征键（`FastVFS: Media type from URL ext=`）仍在，未回退
- `sqlite` 仍是 `DT_NEEDED libsqlite3.so.0`

### 1.2 补丁应用验证（零 fuzz）

```bash
patch -p1 --fuzz=0 < .../patches/kodi-101.50-builtin-fastvfs.patch
patch -p1 --fuzz=0 < .../patches/kodi-102-native-emby.patch
```

判据：10 + 17 文件全部一次成功，无 `.rej`、无 malformed、`xbmc/filesystem/Emby/` 与补丁内容一致。

### 1.3 单文件编译复核（扩展覆盖）

`tools/emby-r146/compile_check.py` 目前只测 `EmbyClient / EmbyLibrary / EmbyFile / EmbyService` 四个 cpp。**本版必须把 `xbmc/settings/MediaSettings.cpp` 也纳入**（R146 就栽在这个文件的缺失 include 上，上一轮构建机是直接改补丁救回来的）。

建议同时纳入：`xbmc/filesystem/FileFactory.cpp`、`xbmc/settings/Settings.cpp`、`xbmc/application/Application.cpp`——这四个都是"只加了几行"的老文件，最容易被漏测。

### 1.4 OTA 升级场景：清除 beta62/beta63 遗留的明文密码

**这是本版新增的行为，必须验证。** beta62/beta63 曾把 Emby 密码写进 `guisettings.xml`，仅改"登录后清空"对已升级设备无效。现已在 `CEmbyService::Start()` 最前面调用 `ClearStoredPassword()`：启动时若发现 `emby.password` 非空，立即清空并 `settings->Save()`。

验证步骤（OTA 升级路径，不要 clean 安装）：
1. 刷入 beta63，登录 Emby（会写入密码）
2. `grep emby.password /storage/.kodi/userdata/guisettings.xml` → 应有明文
3. OTA 升级到 beta64，等 Kodi 起来约 10 秒
4. 再 `grep emby.password` → **值必须为空**
5. `kodi.log` 应出现一次 `EmbyService: removed stored Emby password from settings`（每次启动最多一次）
6. 重启设备后 `grep` 仍为空，且自动同步正常（说明清密码没打断会话复用）

### 1.5 双包校验

沿用既有流程：升级包 sha256、固件包 gzip / MBR=55aa、升级包内 DTB 与源一致、镜像名包含 `1.0.1R1beta64`。

---

## 二、真机验收清单（逐项打勾，附日志判据）

> 日志判据统一在 `/storage/.kodi/temp/kodi.log`（调试日志 `-d` 或不改级别也能看到 INFO 行）。

### 2.1 登录

| # | 场景 | 预期 |
|---|---|---|
| 1 | 正常登录 `http://IP:8096` | 通知「登录成功：<服务器名>」+ 立即开始同步 |
| 2 | 密码错误 | 通知「登录失败：Emby 认证失败（HTTP 401），请重新登录」，**不弹窗**、不写密码 |
| 3 | 服务器地址填错 / 断电 | 15 秒内返回「无法连接 Emby 服务器」，界面不冻结 |
| 4 | 地址只填 `IP:8096`（无 scheme） | 自动补 `http://` 后能登录 |
| 5 | 子路径部署 `http://IP:8096/emby` | 登录、同步、海报、播放全部正常 |
| 6 | HTTPS 自签证书 | 按 Kodi 证书策略处理（预期失败并提示），不得崩溃 |
| 7 | 登录成功后 `grep emby.password guisettings.xml` | 必须为空或不存在 |

### 2.2 媒体库同步

| # | 场景 | 预期 |
|---|---|---|
| 1 | 小库（<200 条） | 30 秒内完成，通知「同步完成：X 部电影，Y 部剧集，Z 集」 |
| 2 | 大库（≥2000 条目，含 ≥5000 分集） | 记录总耗时；界面可正常操作（后台线程，不卡 UI） |
| 3 | 同步过程中的通知条 | **总数 ≤6 条进度 + 开始 + 完成**，同步结束后不再连续弹通知 |
| 4 | 同步期间反复进出「影片」页 | 不崩溃、不出现半截海报导致卡死 |
| 5 | 服务端删片后重新同步 | 该条目从 Kodi 库消失（stale 清理生效） |
| 6 | 服务端上传新片后同步 | 新条目出现，排序「添加时间」正确 |
| 7 | 中途拔网线 | 报「同步失败」，不崩溃；恢复后手动「立即同步」可继续 |
| 8 | 同步中关机 | 不弹错误、正常退出，无 core dump |
| 9 | 二次同步（无变更） | 耗时明显低于首次，库内条目数不翻倍（验证分页重复保护） |

日志判据：`EmbyLibrary: sync complete for <服务器名> - N movies, M shows, K episodes`

### 2.3 详情页与元数据

| # | 检查 | 预期 |
|---|---|---|
| 1 | 海报墙 | 6 列海报正常显示，无灰块、无错位 |
| 2 | 电影详情页 | 背景图、海报、Logo、评分、年份、时长、类型、地区、演员（带头像）、导演、简介齐全 |
| 3 | 剧集详情页 | 剧集海报、背景、「全部季度」与各季度瓦片**都有图**（本次修的点） |
| 4 | 分集列表 | 季/集号正确，缩略图正确，特别篇落在 Season 0 |
| 5 | HDR / DV 角标 | HDR10 / HDR10+ / DV / HLG 角标与文件实际一致（R144 四态角标） |
| 6 | 音频 / 字幕信息行 | 音轨数量、声道、语言与 Emby 一致 |
| 7 | 首屏加载速度 | 海报墙滚动无明显白块/闪烁；`emby://image` 图片请求不重复拉原图 |

### 2.4 播放（重点）

| # | 场景 | 预期 |
|---|---|---|
| 1 | 直连 MP4（H.264 + AAC） | 秒开，可拖动 |
| 2 | MKV 4K HDR10 高码率 | 起播正常，拖动回缓冲正常，长时间播放不断流 |
| 3 | 杜比视界（含 FEL） | 电视进入 DV 模式，画面不偏色、不绿屏 |
| 4 | STRM → 外部 302（网盘/CDN） | 正常起播；**同一影片连续播放 2 次以上**（验证外部直链不再被缓存 5 分钟导致失效） |
| 5 | 单文件 ISO | 起播、章节/拖动正常（依赖服务端返回 Content-Length） |
| 6 | 断点续播 | Kodi 内看到 Emby 的进度条；播完标已看 |
| 7 | FastVFS 命中 | 日志出现 `FastVFS: Media type from URL ext=...` 且无 `VERBOSE` 头打印 |
| 8 | Emby 服务器中途离线 | 起播 8 秒内失败并给提示，**不卡死界面** |
| 9 | 4K 高码率连续播放 ≥60 分钟 | 内存/缓存稳定，无 OOM |

日志判据：`EmbyService: resolved playback for <id> (emby-stream|external-direct)`；`(%s)` 中 `external-direct` 应每次重新解析（同一影片连续两次播放不命中缓存）。

### 2.5 收藏 / 退出 / 升级

| # | 场景 | 预期 |
|---|---|---|
| 1 | Emby 收藏的影片/剧集 | Kodi 收藏夹出现 `[Emby] 名称`，点击影片直接播放、点击剧集进入剧集页 |
| 2 | 用户原有收藏 | 同步后**不丢、不乱序** |
| 3 | 退出登录 | 库内 Emby 电影/剧集/分集全部消失，`[Emby] ` 收藏消失，用户自己的库不受影响 |
| 4 | 退出后再登录 | 重新同步正常，不出现重复条目 |
| 5 | 重启设备 | 自动后台同步（不再需要点登录） |
| 6 | OTA 升级 | 会话保持，自动同步；见 §1.4 密码清理 |

---

## 三、需要"优化检测"的问题（检测能力缺口 + 建议实现）

> 这一节是本次最需要 WB 投入的部分：现在的门禁大多只能证明"补丁文本里有这些字符串"，证明不了"运行时行为对不对"。

### 3.1 门禁只做文本断言，缺行为断言（P1）

现状：`smoke-test-dune` 第 34 节共 24 条断言，全部是"补丁里存在某字符串"。它能挡回归，但挡不住"字符串在、逻辑错"。

建议补三类：
1. **镜像字符串断言**：对 `kodi.bin` 加 `strings | grep` 断言，覆盖 Emby 关键符号与默认值（这条在 beta63 已手工做过，建议固化进 smoke 的镜像分支，随 `BUILD_OK=1` 执行）。
2. **安装后配置断言**：解包镜像后检查 `/storage/.kodi/userdata/guisettings.xml`（模板/默认值）里**不含** `emby.password` 明文。
3. **升级后配置断言**：OTA 升级脚本后置钩子检查 `emby.password` 已被清空（对应 §1.4）。

### 3.2 缺 Emby 客户端离线单测（P1，不需要真机）

现状：`tools/emby-r146/compile_check.py` 只编译不运行；R146 期间的 mock Emby 联调是临时脚本，已随 `/tmp` 清理丢失。

建议：在 `tools/emby-r146/` 下固化 `mock_emby.py`（本地 HTTP 服务）+ `client_test.cpp`，用 stub `CCurlFile` 跑真实 `EmbyClient.cpp`，断言：
- 登录成功取得 token/userId/serverName；401 文案正确
- 分页：正常 2 页能取全；**服务端忽略 `StartIndex` 时必须只取一页并退出**（本次修复的保护）
- `PlaybackInfo` 返回本地 path / 外部 https path 两种分支
- JSON 缺字段、坏 JSON、超大响应（>32MB）不崩

这条能进 `ci-local.sh`，成本低、收益高。

### 3.3 检测覆盖漏了 4 个"改几行"的老文件（P1）

见 §1.3。`compile_check.py` 建议改成"源文件列表来自补丁的 `+++ b/` 行"，这样以后任何补丁改到的文件都会自动纳入编译检查，不用手工维护名单。

### 3.4 ISO 的 Content-Length 依赖没有前置检测（P2）

现状：`emby://play/{id}.iso` 走 `udf://`，需要服务端给出长度。若中间层用 chunked 不返回长度，UDF 读取会失败，但现象是"ISO 播不了"，很难定位。

建议：加一个运维侧自检脚本（或 dune-selftest 子项）：对 `PlaybackInfo` 解析出的最终 URL 发 `HEAD`/`Range: bytes=0-0`，断言返回 `Content-Length` 或 `Content-Range`，把结果写进日志/报告，让用户一眼看出是服务端问题还是固件问题。

### 3.5 日志安全缺自动断言（P2）

现状：R145 对 FastVFS 做了 URL 脱敏并有断言；Emby 侧的"不打印 token/密码/完整 URL"目前只有代码评审保证。

建议：真机跑完 §2 全流程后，对 `kodi.log` 加后置检查脚本，断言不含：
- `api_key=`、`X-Emby-Token`、`X-MediaBrowser-Token`、`Authorization:`
- 用户密码原文、`emby_session.json` 内容
- 外部 302 直链的签名参数（`sign=`、`expires=` 等）

### 3.6 大库同步缺性能基线（P2）

现状：没有"同步耗时 / 库增长"的基线，回归只能靠手感。

建议：固定一个 2000 条目测试库，记录首同步耗时、二次同步耗时、`MyVideos*.db` 体积、峰值内存；写进 `docs/` 作为基线，后续版本对比。

### 3.7 `emby://` 与 FastVFS 的组合回归没有 harness（P2）

现状：FastVFS harness 只测 http 直链；`emby://play/x.iso` → PlaybackInfo → 302 → FastVFS 这条链路只有真机能测。

建议：harness 增加一个"虚拟 emby 解析器"分支（把 `emby://play/x.iso` 直接映射成本地 mock 服务 URL），跑 206 Range / 302 / ISO 尾部预取三组用例。

---

## 四、已知限制（验收时请勿当作 bug 报）

1. 只支持单文件 ISO；Emby 侧为目录型蓝光（BDMV 结构）的条目暂不能播放。
2. ISO 依赖服务端返回 `Content-Length`；chunked 无长度时 UDF 读取会失败。
3. 全量扫描，无增量同步；不把 Kodi 的播放进度/已看状态回写 Emby（双向同步未做）。
4. Emby 合集（BoxSet）不导入 Kodi 电影合集。
5. `emby://series/` 只作剧集父路径，不在「文件」视图可浏览；库视图不受影响。
6. 开启多用户登录屏时，Emby 服务在登录后不会自动启动（CoreELEC 默认无登录屏）。
7. 同一影片的多版本（多 MediaSources）以同一 id 入库保留一条；Emby 里是不同 id 的多版本会各自成为一条。

---

## 五、风险与回滚

- **风险 1**：`ClearStoredPassword()` 在 `Application::Initialize` 早期调用 `settings->Save()`。若构建机实测发现此时写 `guisettings.xml` 有副作用（例如覆盖用户未落盘的改动），改法：把调用移到 `CApplication::OnApplicationMessage` 的首帧，或去掉 `Save()` 只清内存值（下次正常退出时自然落盘）。
- **风险 2**：新增 `#include "settings/Settings.h"` / `SettingsComponent.h` 到 `EmbyService.cpp`，极端情况下可能引入头文件循环。若出现，把清理逻辑改成在 `MediaSettings`/`Application` 侧调用一个静态小函数。
- **回滚**：`kodi-102-native-emby.patch` 单独移除即可回到无 Emby 状态（不影响 FastVFS 补丁）；beta63 恢复只需 `git revert` R147 提交。

---

## 六、优先级建议

| 优先级 | 事项 | 归属 |
|---|---|---|
| P0 | §1.1 重编 beta64、§1.2 零 fuzz、§1.4 OTA 旧密码清理验证 | WB 构建机 |
| P0 | §2.2 大库同步、§2.4 播放（含 STRM 302 连续两次、ISO、DV） | WB 真机 |
| P1 | §3.2 mock 单测固化、§3.3 编译检查覆盖补丁全部文件 | WB / 我们 |
| P1 | §3.1 镜像与配置层断言、§3.5 日志安全断言 | WB |
| P2 | §3.4 ISO 长度自检、§3.6 性能基线、§3.7 组合 harness | 排期 |

---

## 七、2026-12-18 后续执行回执（构建机侧已闭环）

> 本节记录交接清单在构建机上的执行结果，供后续版本与真机验收对照。

### 7.1 已完成

| 项 | 状态 | 证据 |
|---|---|---|
| §1.1 重编 beta64 | **完成** | `scripts/image release` + `scripts/image mkimage` 均 exit=0；产物 `Dune-HD-Pro-Vision-4K_1.0.1R1beta64.tar`（268564480 B）与 `-Generic.img.gz`（245226691 B） |
| §1.2 补丁零 fuzz | **完成** | 从官方基线 `kodi-e0614d7a…tar.gz`（SHA256 与 `package.mk` 的 `PKG_SHA256` 一致）解压，`patch -p1 --fuzz=0` 依次应用 fastvfs（10 文件）与 emby（17 文件），两次 exit=0，无 `.rej`/`.orig`；16 个非新增文件与编译树逐字节一致 |
| §1.1 产物符号 | **完成** | `kodi.bin` 含 `CEmbyService` / `emby://` / `X-Emby-Authorization` / `X-Emby-Token` / `X-MediaBrowser-Token` / `removed stored Emby password from settings`；FastVFS 特征串 `FastVFS: Media type from URL ext=` 仍在（未回退）；`DT_NEEDED` 保持 `libsqlite3.so.0` |
| §1.5 双包校验 | **完成** | 升级包 sha256 `9fdb78dc70f8534b447ac141f5f7e87221e5de99f8a895d822444fb0f0ae3413`；img.gz sha256 `844a42b6612d05abf992e23b72971bd75ae44588bdcdd8bc70e86c02e3776328`；`gzip -t` 通过；MBR 签名 `55aa`；升级包内 `sc2_s905x4_tencent_aurora4pro.dtb` sha256 `ec3af44350c55d485c1566cacc9fd219d09b986594f87f9facbb02b7d5abffe6` 与仓库源一致（dovi blob / dtb 未改动） |
| §3.3 编译检查覆盖 | **完成** | `tools/emby-r146/compile_check.py` 改为从补丁 `+++ b/` 行自动推导受检文件、按目录取编译模板；实测 8/8 通过（新增覆盖 `MediaSettings.cpp`、`Settings.cpp`、`Application.cpp`、`FileFactory.cpp`）；反向验证：删掉 `SettingsComponent.h` include 能复现 R146 原始报错 |
| §3.1 镜像/配置层断言 | **完成** | `scripts/smoke-test-dune` 新增第 35 段（171 行）：`kodi.bin` 符号 7 条 + FastVFS 未回退 1 条 + 安装后配置 XML 解析 1 条 + OTA 清密路径 2 条 + 日志安全 2 条；真实产物下 `PASS=365 FAIL=0 SKIP=30`，无产物时全部走 SKIP |
| §3.5 日志安全静态侧 | **部分完成** | 已断言二进制不含 `X-Emby-Token=` / `X-MediaBrowser-Token=` / `X-Emby-Authorization=`（token 只走 HTTP 头）、含 FastVFS 脱敏标记 `***@`；**如实记录的残留风险**：`EmbyClient.cpp:404` 与 `EmbyService.cpp:527` 确实把 accessToken 以 `api_key=` query 拼进播放 URL，Kodi 自身 `CURL::GetRedacted()` 不截 query —— 若播放 URL 未走 FastVFS，token 仍可能进 `kodi.log`，需真机抓日志复核 |

### 7.2 仍待完成

- §1.4 **OTA 升级实测**（构建机已具备条件、真机执行）：写明文 → OTA 升 beta64 → 开机约 10 秒 → `grep emby.password /storage/.kodi/userdata/guisettings.xml` 必须为空，且 `kodi.log` 出现一次 `EmbyService: removed stored Emby password from settings`；重启后仍为空且自动同步正常。静态侧已确认清理路径已编入（`Application::Initialize` → `CEmbyService::Start()` → `ClearStoredPassword()`，每次启动至多一次）。
- §2 全部真机验收清单（登录 / 同步 / 详情页 / 播放 / 收藏退出升级）。
- §3.2 mock 客户端离线单测、§3.4 ISO 长度自检、§3.6 大库性能基线、§3.7 `emby://`+FastVFS 组合 harness。
- 本轮新增的门禁断言**尚未提交到远端**（工作区改动待提交/推送）。