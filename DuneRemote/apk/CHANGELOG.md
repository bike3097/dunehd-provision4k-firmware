# DuneRemote APK 更新日志

## v1.5.0 — 2026-12-26（versionCode 29）

### 历史播放与续播
- 媒体页新增第 4 个页签「历史播放」：持久保存所有播放过的视频，按「电影 / 剧集 / 其他」分类，支持全部与分类筛选、最近播放倒序、最多 300 条。
- 播放开始时立即写入历史；播放中通过 Kodi `Player.GetItem` 快照跟踪当前内容与断点（每 5 秒节流落盘）；停止、退出、切后台、连接丢失、关机前落盘。达到 95% 视为看完并清除续播点，历史仍保留。
- Kodi 视频库历史通过 `VideoLibrary.GetMovies` / `GetEpisodes` 的 `lastplayed` 回补合并，旧播放记录也能看到；本地正在播放的较新进度优先。
- 点击历史条目续播：Kodi 影视库条目使用 `Player.Open`（`options.resume=true`）；Emby 条目重新解析播放地址后 `Player.Seek` 到断点；直链条目 `Player.Open` 后 `Player.Seek` 到断点；已看完或断点无效则从头播放。
- 历史页展示海报、类型角标、Emby 来源角标、进度条、续播时间；支持手动同步刷新；隐藏本地已删/已看完的续播点仍保留条目。
- 播放记录仅保存公开元数据（标题、类型、ID、GUID、年份、集数、海报、断点/总时长、最近时间），不保存访问令牌、密码或带鉴权的播放 URL。

### 验证
- 单元测试 102/102 PASS（含新增 `HistoryFeatureTest` 11 项、`KodiJsonRpcClientMockWebServerTest` 新增 2 项，连续两轮）；Detekt 0 issue；Android Lint `No issues found`；Release 构建成功。
- APK Signature Scheme v2 通过，证书 SHA-256 `e74864fbf5df744852fdf2b0c6f697388d0fca27bc582a944dd8e9b8b2644a19`，与 v1.4.3 一致，可覆盖安装。
- APK：`DuneRemote-v1.5.0.apk`（2,401,996 字节）
- SHA-256：`6029cfcfd91e0fe6708a97c5894a0e9583de6dc6ecb759ff58559a52a0cbab1e`

## v1.4.3 — 2026-12-25（versionCode 28）

### 影视库动态聚合列表
- 进入「媒体 → 影视库」并连接 CoreELEC 后自动拉取动态影视列表，不再停在静态分类页；默认「全部」合并 Kodi VideoLibrary 的电影与剧集，分页加载、下拉刷新。
- 新增「全部 / 电影 / 电视剧」筛选；点击电影直接发 `Player.Open` 续播，点击剧集进入季/分集列表并播放分集。
- 影视库数据范围与 Kodi 视频资料库一致：已同步进 Kodi 的 Emby 影片、已扫描入库的 NAS/SMB 影片都会显示；剧库 clean 插件不写 Kodi 资料库，需在剧库插件内浏览或经 Emby/STRM 入库后显示；未同步的 Emby 库仍走「Emby」页。
- 修复从分类返回后无内容的问题：返回「全部」时自动重载聚合列表；搜索返回沿用原逻辑。

### 验证
- 单元测试 89/89 PASS（连续两轮重跑）；Detekt 0 issue；Android Lint `No issues found`（连续两轮）。
- Release 构建成功，APK Signature Scheme v2 通过，证书 SHA-256 `e74864fbf5df744852fdf2b0c6f697388d0fca27bc582a944dd8e9b8b2644a19`，与 v1.4.2 一致，可覆盖安装。
- APK：`DuneRemote-v1.4.3.apk`（2,378,216 字节）
- SHA-256：`654c53c26855e8c6dcbaaaabd237dcf839bd4b1e63f84da8a02c79976fefad62`

## v1.4.2 — 2026-12-24（versionCode 27）

### 源码审计问题修复
- **安全策略补齐**：SSDP 设备描述请求、Kodi/Emby 海报加载纳入仅 HTTPS/主机白名单校验；Emby API 与图片关闭自动重定向；SSDP 仅接受 HTTP(S) Location，单项异常不再中断整轮发现。
- **白名单归一化**：保存/解析白名单时统一去掉 `scheme`、端口、路径与 IPv6 方括号，修复输入 `http://host:port` 或 `[::1]` 后无法匹配的问题；手工输入未加括号 IPv6 自动规范为 `[地址]`。
- **搜索竞态**：剧集库/Emby 修改搜索词即递增请求序号，旧搜索或加载更多结果不会回填新查询。
- **日志与退避**：RPC、Emby、快照轮询异常改为单行摘要；TinyPPI 不可用后 10 秒内不再重复请求；切连设备时重置监控探针状态。
- **稳定性**：`LocalLogWriter.stop()` 等待写线程收尾后再关闭；WebSocket 握手校验 `Sec-WebSocket-Accept`；`keyPress` 取消时复位按压态；Emby `/ScheduledTasks` 非 JSON 响应统一包装为 Emby 错误。
- **体验与性能**：海报/背景/演员头像增加 16 项 LRU 内存缓存；季标题“特别篇/第 N 季”改用中英文字符串资源；通用异常使用本地化提示；TinyPPI 令牌输入框改为密码遮罩，开启仅 HTTPS 时隐藏 TinyPPI HTTP 网页入口；日志查看改为 IO 线程读取；补齐 3 处可点击元素 `Role.Button` 语义；`gradle.properties` 默认堆降至 1400 MB/512 MB 元空间，降低低内存云主机打包 OOM 风险。

### 验证
- 单元测试 87/87 PASS；Detekt 0 issue；Android Lint `No issues found`；连续两轮复测通过。
- APK：`DuneRemote-v1.4.2.apk`（2,378,232 字节）
- SHA-256：`9421132ef318b6f151daeed9c4a5852a47b33d5fc7ed0714ed7b51b61875faf9`
- 签名：APK Signature Scheme v2，证书 SHA-256 `e74864fbf5df744852fdf2b0c6f697388d0fca27bc582a944dd8e9b8b2644a19`，与 v1.4.0/v1.4.1 一致，可覆盖安装。

## v1.4.1 — 2026-12-24（versionCode 26）

### 适配与优化
- **横屏双栏门槛下调到 600dp**：宽度 ≥ 600dp 且横向更宽时启用双栏，手机横屏（如 780×360）也能左侧遥控、右侧内容同屏显示；584×320 等窄屏仍保持单栏。
- **双栏左栏精简**：左栏改用紧凑页头 + 遥控面板，减少横屏高度占用；底部导航栏在双栏/矮屏下启用紧凑模式，缩小内边距与图标。
- **TinyPPI 日志降噪**：客户端异常改为单行摘要、不再打印堆栈；监控探测连续失败按 10 秒退避记录，恢复可用时记一条日志；配置测试失败日志改为单行摘要。

### 验证
- `PreferencesFeatureTest` 补充 780×360=true、584×320=false 断言；`testDebugUnitTest`（87/87 PASS）、`detekt`（0 issue）、`lintDebug`（No issues found）连续两轮通过；Release APK 由原发布密钥库从源码完整编译，v2 签名构建通过，证书 `CN=Dune Remote`（SHA-256 `e74864fbf5df744852fdf2b0c6f697388d0fca27bc582a944dd8e9b8b2644a19`），与 v1.4.0 一致，可覆盖安装。
- APK：`DuneRemote-v1.4.1.apk`（2,360,948 字节）
- SHA-256：`ae47dd90598b8186131c2574ee4e68e844d28af877314609181388beea7588e5`

### 源码全面检查（2026-12-24，本轮不改代码）
- **范围**：DuneRemote 全部 66 个主 Kotlin 源文件、15 个资源 XML、18 个测试文件；`testDebugUnitTest` 87/87 PASS，Detekt 0 issue，Android Lint `No issues found`，XML 全部可解析，中英文字符串各 470 条且键/占位符一致，无 TODO/FIXME。
- **待下轮修复（安全策略一致性）**：仅 HTTPS/白名单目前未覆盖 SSDP 设备描述请求、Kodi/Emby 海报加载及 Emby HTTP 自动重定向；白名单未按请求侧规则归一化 `scheme/端口/IPv6`，输入 `http://host:port` 或 `[::1]` 可能导致误拦截。
- **待下轮修复（稳定性与体验）**：SSDP Location 未限制为 HTTP(S)，非 HTTP URL 会中断整轮 SSDP；剧集库/Emby 修改搜索词时未递增序号，极端情况下旧搜索结果回填新查询；WebSocket 握手未校验 `Sec-WebSocket-Accept`；`LocalLogWriter.stop()` 未等待写线程结束；`keyPress` 取消时可能残留按压态；海报每次重组重复加载无缓存；TinyPPI 不可用时仍按轮询频率重试，RPC/Emby/快照失败仍打印完整堆栈。
- **待下轮修复（细节）**：`KodiLibraryParser` 硬编码“特别篇/第 N 季”未国际化；通用异常直接展示英文原始信息；TinyPPI 令牌输入框明文显示、网页入口固定 HTTP；日志查看在主线程读取；未加括号的 IPv6 主机地址解析失败；Emby `/ScheduledTasks` 非 JSON 响应未包装；`gradle.properties` 默认 2 GB 堆在低内存云主机上构建 Release 易内存不足。
- 详细问题清单与定位见 [`docs/v1.4.1-源码全面检查报告.md`](../docs/v1.4.1-源码全面检查报告.md)。

## v1.4.0 — 2026-12-24（versionCode 25）

### P2 新功能
- **剧集库选集**：媒体页新增「剧集库选集」入口，当前播放条目带 `tvshowid` 时直达剧集库分集页（`VideoLibrary.GetEpisodes`），返回栈可回到季/剧集库；非剧集时进入剧集库根。
- **自定义按键与反馈**：设置 → 外观 → 按键与反馈，支持触感强度轻/中/强、按键音开关，以及底部 4 个快捷按键布局自定义（9 个动作互不重复，可恢复默认）。
- **四套主题风格**：新增 OPPO 蓝光机、典雅银、中国红，与经典黑金一起均提供日/夜两套调色板，可与 AUTO/LIGHT/DARK 组合。

### P3 新功能
- **网络安全**：设置 → 网络安全 新增仅 HTTPS/WSS 开关与主机白名单，统一拦截 Kodi JSON-RPC/WebSocket、TinyPPI、Emby 的明文或白名单外请求；`network_security_config.xml` 信任系统 CA 与用户安装的私有 CA（未做自定义证书固定）。
- **平板/横屏双栏**：宽度 ≥ 840dp 且横向时，左侧遥控面板，右侧播放卡片、设备列表与当前页面内容，左右独立滚动；窄屏保持单栏。
- **自动化测试基建**：新增 MockWebServer 协议测试 3 项、Compose UI Test 设置页用例（`assembleDebugAndroidTest` 编译通过）；Shark CLI 继续支持离线分析真机 HPROF。

### 修复与清理
- 修复文档口径：工程与 `duneremote-app` 分支根 README 统一为 v1.4.0；日志说明统一为 `dune-remote.log` / 单份 `dune-remote.old.log`（2 MB 滚动），删除“保留 3 份备份”的过时描述。
- 清理 3 处未使用 `runCatching` 警告，密码输入框旧 API 改为局部抑制并登记迁移项；compileDebugKotlin 0 warning。

### 验证
- 单元测试 87/87 PASS（新增偏好/编码/触感/白名单、MockWebServer、ViewModel 持久化、剧集库直达分集等 11 项）；Detekt 0 issue；Android Lint No issues found；Debug/Release/AndroidTest 构建通过。
- Release APK v2 签名通过，`versionCode=25`、`versionName=1.4.0`。
- APK：`DuneRemote-v1.4.0.apk`（2,360,952 字节）
- SHA-256：`b10ec5fe0fe60e24726f7c1e582e3f1418aa537d395be3e0074e864b0ae7bb5d`

## v1.3.12 — 2026-12-24（versionCode 24）

### 适配与修复
- **腾讯极光 4 Pro 固件配套**：固件侧 beta91/R236 启用 Avahi/Zeroconf 并补充 Kodi JSON-RPC 服务发现广播，遥控器扫描与自动发现可按同一套 mDNS/SSDP 协议匹配；App 副标题与说明文案统一补充“腾讯极光 4 Pro / Dune HD”。
- **Android 17 局域网权限**：`targetSdk=37` 下新增 `android.permission.ACCESS_LOCAL_NETWORK` 声明；首次进入主界面在 Android 17+ 且未授权时主动申请，拒绝后给出提示并记录日志，避免局域网扫描与 HTTP/WebSocket 请求被系统拒绝。
- TinyPPI 解析器注释与 2.13.0 服务端字段对齐；README/开发文档修正 CoreELEC 8080 默认开启与 `kodi/kodi` 默认口令口径。

### 验证
- 单元测试 76/76 PASS；Detekt 0 issues；Android Lint 0 issues；Release 构建与 v2 签名通过；aapt2 已确认 APK 含 `ACCESS_LOCAL_NETWORK` 权限。
- APK：`DuneRemote-v1.3.12.apk`（2,305,616 字节）
- SHA-256：`da688f4e95abd751bc409a7f43f0099632ebae51e61e563e759137f961c9bf7a`

## v1.3.11 — 2026-12-23（versionCode 23）

### 修复
- **TinyPPI 无法连接（401）**：访问令牌字母表固定为 `ABCDEFGHJKLMNPQRSTUVWXYZ23456789` 且服务端严格区分大小写，手机输入法容易输入小写或首字母大写。配置页令牌改为明文可见，保存时去首尾空格并统一转大写；客户端请求 `/api/state` 返回 401 时自动用大写令牌重试一次。
- **TinyPPI 配置页补充仪表板入口**：弹窗显示当前仪表板地址，并新增「打开网页仪表板」按钮（无浏览器时安全忽略，仍可手动复制地址）；同步更新连接指引文案（中/英）。
- 回归测试新增令牌归一化、仪表板地址生成与 401 大写重试用例。

### 验证
- 单元测试 76/76 PASS；Detekt 0 issues；Android Lint 0 issues（No issues found）；Release 构建与 v2 签名通过。
- APK：`DuneRemote-v1.3.11.apk`（2,288,524 字节）
- SHA-256：`ec12a778a34589954e00c2e0ead5f3134e30a2d8dce7998e33d021385393cda7`

## v1.3.10 — 2026-12-22（versionCode 22）

### 修复
- **非杜比视界片源不再显示“杜比视界 版本 0.0 · Profile 0 · Level 0”**：Kodi 在 SDR/H264 等非 DV 片源上会返回 `video.dovi.version.major/minor=0`、`profile=0`、`level=0` 占位值。解析层将 0/0.0/N/A/占位符归一化为空，监控页仅在存在真实 DV 数据时才显示“杜比视界”行；真实 DV 片源的 `1.0 · Profile 7 · Level 6` 等数据保持不变。
- 同步补全 `hasProcessData` 对 DV 版本/等级的判定，避免只有 DV 数据时被误判为空。

### 验证
- 单元测试 75/75 PASS（新增零占位值归一化、真实 DV 数据保留用例）；Detekt 0 issues；Android Lint 0 issues；Release 构建与 v2 签名通过。
- APK：`DuneRemote-v1.3.10.apk`（2,287,432 字节）
- SHA-256：`7ddf2bf7df593f5325e5eea05909da7087d82c45f1cdb203b99a1aa29b4f1692`

## v1.3.9 — 2026-12-22（versionCode 21）

### 修复
- **监控页解码器误判**：Kodi 在 Amlogic 硬解时 `Player.Process(videodecoder)` 返回 `am-h265` / `am-h264` 等名称，`Player.Process(videohwdecoder)` 可能为空；旧版只认后者为 true，导致监控页把硬解显示成“AM-H265 · 软解”。现在按解码器名称识别 `am-`/`aml-`/`mediacodec`/`vaapi` 等硬解前缀，并明确排除 `ff-`/`ffmpeg`/`avcodec`/`sw-` 软解前缀，监控页正确显示“AM-H265 · 硬解”。
- **WebSocket 不可用时日志刷屏**：移除每次连接尝试的 DEBUG 日志和失败堆栈，仅首次失败记录一条摘要（不带堆栈）；退避状态跨前后台/重进页面保留（2s→4s→…→60s），Kodi 未开 9090 端口时不再反复输出完整 `ConnectException` 堆栈，HTTP 轮询继续兜底。

### 验证
- 单元测试 73/73 PASS（新增 am-h265 硬解、ff-h265 软解、videohwdecoder=true 兼容用例）；Detekt 0 issues；Android Lint 0 issues（No issues found）；Release 构建与 v2 签名通过。
- APK：`DuneRemote-v1.3.9.apk`（2,287,436 字节）
- SHA-256：`6628a3ca356ea9eb4a2c22df47c961c629b3e6441a5ec7cc139bf52f3fac82c7`


## v1.3.8 — 2026-12-22（versionCode 20）

### 新增
- **远程截屏**：播放监控页新增「截屏」按钮，通过 Kodi JSON-RPC `Input.ExecuteAction(screenshot)` 触发电视端截图，与手动操作共用 `actionMutex` 串行保护。
- **应用内日志查看**：设置页新增「查看运行日志」，合并读取 `dune-remote.old.log` 与 `dune-remote.log` 末尾（最多 128KB），弹窗等宽滚动显示；原「导出运行日志」保留。
- **直播 EPG 预约录制**：设置页新增「直播电视」分组，打开 PVR 指南可切换频道、查看 EPG 节目单、预约/取消预约录制并刷新已预约列表；失败显示错误态，不崩溃。

### 验证
- 单元测试 70/70 PASS；Detekt 0 issues；Android Lint 0 issues；Debug/Release 构建成功。
- APK：`DuneRemote-v1.3.8.apk`（2,287,436 字节）
- SHA-256：`639c92488153ff1bda53dfe5f7dd3b55b2a69c53710ee58f48dc391dae6174db`

## v1.3.7 — 2026-12-21（versionCode 19）

### 修复
- **ISO 播放监控页媒体信息补齐**：Emby/FastVFS 直出的 ISO 在 Kodi 中经常没有 `streamdetails.video`，导致监控页「视频编码 / 分辨率 / 帧率」全部显示 `—`。
  - `Player.GetProperties` 请求新增 `currentvideostream`，解析出临时视频流的编码/宽高/帧率作为回退。
  - `XBMC.GetInfoLabels` 新增 `VideoPlayer.VideoCodec` 标签；当 `currentvideostream` 也缺失帧率时，以 `VideoPlayer.VideoFPS` 兜底。
  - 监控信息解析兼容 `1,920` / `1,920×1,080` 这类带千分位逗号的分辨率写法，统一归一化为 `1920×1080`。
  - 视频编码优先 `streamdetails.video[0]`，缺失时依次回退 `currentvideostream.codec` 与 `VideoPlayer.VideoCodec` 标签；分辨率、帧率采用同样的「流信息优先、监控标签兜底」策略。
- 拆分 `KodiMediaParser.parseStreamInfo` 的视频字段解析逻辑为纯函数辅助方法，通过 Detekt 圈复杂度检查（阈值 15）。

### 验证
- 单元测试 63/63 PASS；Detekt 0 issues；Android Lint 0 issues（No issues found）；Release 构建与 v2 签名通过。
- APK：`DuneRemote-v1.3.7.apk`（2,259,940 字节）
- SHA-256：`eff1e1667812fbe1720ed15f72b6e554c0afe311d7a88973d0ea07ed63a41596`

## v1.3.6 — 2026-12-20（versionCode 18）

### 修复
- **播放按钮防重复提交**：Kodi 媒体库条目新增 1.5 秒冷却 + 请求中互斥，避免双击/连点连续发送两次 `Player.Open`；播放列表条目同步增加请求中保护；Emby 详情页保留原有防重复逻辑并补回归测试。
- **监控信息按需刷新**：播放、切轨、遥控刷新等操作统一尊重「监控页是否可见」，在媒体页/遥控页操作时不再额外发送 `XBMC.GetInfoLabels` 和 TinyPPI 请求，避免 Kodi 忙于起播时被 36 个标签请求拖到 5 秒超时。

### 优化
- 连接弹窗与连接失败提示补充/修正 Kodi 设置路径（设置 → 服务 → 控制 → 允许通过 HTTP 远程控制），并说明 WebSocket 9090 的可选开启方式（应用程序控制 → 允许其他系统上的程序控制 Kodi）。

### 验证
- 单元测试 59/59 PASS；Detekt 0 issues；Android Lint 0 issues；Release 构建与 v2 签名通过。

## v1.3.5 — 2026-12-20（versionCode 17）

### 修复
- **日志分享/导出只发送当前会话日志**：修复 v1.3.4 点击「导出运行日志」时把上一次启动的 `dune-remote.old.log` 当主文件分享的问题。
  - `LogExport` 改为 `ACTION_SEND` 单文件分享，只选择当前 `dune-remote.log`，并附带 `ClipData` 与读取权限，兼容主流 IM/邮件/文件管理器。
  - 设置页「运行日志」右侧大小改为当前日志大小，副标题明确“点击分享或保存当前日志；上次启动归档为 `.old.log`”。
  - 上一次会话 `dune-remote.old.log` 仍保留在本地备用，不随分享发送。
- 新增回归测试 `export picks current session log instead of old`。

### 验证
- 单元测试 58/58 PASS；Detekt 0 issues；Android Lint 0 issues；Release 构建成功，v2 签名通过。
- APK：`DuneRemote-v1.3.5.apk`（2,259,576 字节）
- SHA-256：`38e778eded9981e1671c0a40b89e6addd5318fc9ddcdd88584348fcfc7d7f741`

## v1.3.4 — 2026-12-20（versionCode 16）
- 日志改为 Kodi 风格：每次启动把上一次 `dune-remote.log` 归档为 `dune-remote.old.log`，重新从空白 `dune-remote.log` 记录。
- 运行中单文件超过 2 MB 滚动时同样只保留一份 old；启动时清理旧版 `.1`~`.N` 编号备份。
- 本地日志并发计数竞态修复（先计数再入队）、主线程日志 IO 移除；57 项单元测试通过。

## v1.3.3 — 2026-12-20（versionCode 15）
- 修复 `LocalLogWriter` 并发计数竞态与主线程日志格式化/建目录阻塞（BlockHound/Lincheck 复测）。
- 请求 ID 并发压力与日志并发写入回归；55 项单元测试通过。

## v1.3.2 — 2026-12-20（versionCode 14）
- `Player.Open` 读超时提高到 60 秒，避免大 ISO 已起播却误报失败。
- 仅监控页可见时拉取 InfoLabels/TinyPPI；空闲轮询降为 3 秒；WebSocket 指数退避 2→30 秒；冷启动失败自动重连。

## v1.3.1 — 2026-12-20（versionCode 13）
- 新增独立线程本地日志 `LocalLogWriter`、未捕获崩溃落盘、设置页「运行日志」入口与分享导出。
- 日志路径：`Android/data/com.dunehd.remote/files/logs/dune-remote.log`。

## v1.3.0 — 2026-12-18（versionCode 12）
- 新增原生 Emby：登录、媒体库/剧集/季/分集浏览、搜索、沉浸详情页、收藏、触发扫描并显示进度、一键下发 Kodi 播放。

## v1.1.5 及更早版本
- 遥控/媒体/监控/设置四 Tab、Kodi JSON-RPC 与 WebSocket、SSDP/mDNS 发现与 Wake-on-LAN、多设备与 Keystore 凭据加密、TinyPPI 监控增强、蓝光机主题与中英文/无障碍。
- 历史详细报告见仓库 `DuneRemote/docs/`。
