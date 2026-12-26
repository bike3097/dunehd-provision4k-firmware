# Dune Remote（腾讯极光 4 Pro / Dune HD 遥控器）

Dune Remote 是一款面向 **腾讯极光 4 Pro / Dune HD Pro Vision 4K（CoreELEC / Kodi 21）** 的 Android 遥控器 App。固件侧出厂 DTB 为 `sc2_s905x4_tencent_aurora4pro.dtb`（Amlogic S905X4-J），App 的 Kodi JSON-RPC、TinyPPI、Emby 与局域网发现协议与固件 beta91+ 对齐。界面延续《Dune HD Pro Vision 4K 用户使用说明书》的深蓝黑金视觉风格，采用**底部四 Tab 分类导航**（遥控 / 媒体 / 监控 / 设置，设置页为分组列表样式），使用 **Kotlin + Jetpack Compose + MVVM** 开发，通过局域网 Kodi JSON-RPC 控制播放器；2 秒内连续按两次返回键退出程序。

## 功能

- 局域网连接 Kodi JSON-RPC（默认端口 `8080`），支持测试连接、可选 Basic Auth 与 HTTPS。
- SSDP + mDNS 自动发现局域网 Kodi/CoreELEC，点击结果填入；支持多设备保存、切换、删除与旧配置迁移。Android 17（API 37）起启动时申请系统「本地网络」(`ACCESS_LOCAL_NETWORK`) 运行时权限，拒绝后无法访问局域网播放器。
- 密码使用 Android Keystore AES-256-GCM 加密存储；关闭系统备份并排除配置备份。
- 蓝光机风格遥控面板：电源、静音、方向键 + OK、返回、主页、菜单、信息、播放信息、播放/暂停、停止、上一集/下一集、快退/快进、音量加减；方向键、快退/快进、音量支持长按连发。按键动作对齐 Kodi 21.2 `CActionTranslator` 与 CoreELEC `kodi-remote`（`skipprevious` / `skipnext` / `codecinfo` 等），主页通过 `GUI.ActivateWindow(home)` 实现。
- Kodi WebSocket（9090）实时通知 + HTTP 轮询兜底；断线自动指数退避重连。
- 文本输入（`Input.SendText`）、音轨/字幕切换、当前播放列表选集、Wake-on-LAN 网络唤醒（需填写设备 MAC）；按键操作与工具切换后立即刷新播放快照。
- 监控页通过 `XBMC.GetInfoLabels` 读取 CoreELEC `DialogPlayerProcessInfo` 使用的 InfoLabels（视频/音频解码器、像素格式、去隔行、实时码率、HDR/杜比视界、缓存、CPU/内存/温度/频率、队列等），并保留 `Player.GetItem(streamdetails)` 媒体信息与设备信息。
- **TinyPPI 监控增强（可选）**：设置页新增「监控增强」分组与使用说明，可配置 TinyPPI Web 面板端口（默认 `8099`）与访问令牌；开启后监控页通过 TinyPPI HTTP API `/api/state` 显示 HDR 源/有效/输出、帧率、视频处理、音频、系统分组与杜比视界元数据，并把 CPU/温度/内存/缓存合并到设备负载卡片；连接失败自动回退 CoreELEC InfoLabels。
- **原生 Emby 客户端（自研，不依赖 Kodi 插件）**：支持 Emby 服务器直连登录、加密保存凭据、媒体库/剧集/季/分集浏览、搜索、追剧式影片详情页（backdrop、评分/年份/时长/分级/题材、简介、媒体规格、文件路径、演员）、收藏、触发服务器媒体库扫描并显示进度、详情页一键让 Kodi 播放（兼容 STRM/302 直链）。界面遵循 OPPO Cinema 风格：宽屏多列海报墙 + 16:9 沉浸式详情页。
- **历史播放与续播（v1.5.0）**：媒体页新增「历史播放」页签，所有播放过的电影、剧集 / 分集、其他视频按类型分类，按最近播放倒序持久保存（最多 300 条，覆盖安装保留，卸载清除）；支持「全部 / 电影 / 剧集 / 其他」筛选、同步刷新、类型与 Emby 来源角标、播放进度条与续播时间。播放开始时立即入库，播放中按 Kodi `Player.GetItem` 快照更新断点，停止/退出/切后台落盘；播放进度达到 95% 视为看完并清除续播点。点击电影/剧集/其他历史条目从上次断点继续播放（Kodi 库条目走 `Player.Open(resume=true)`，Emby 与直链条目重新解析地址后 `Player.Seek` 续播），已看完条目从头播放。
- **影视库动态聚合列表（v1.4.3）**：媒体 → 影视库连接设备后自动读取 Kodi 视频资料库，默认「全部」汇总电影与剧集并分页加载；可切换「全部 / 电影 / 电视剧」，点击电影直接下发 Kodi `Player.Open` 续播，点击剧集进入季 → 分集播放。数据范围与 Kodi 资料库一致：已同步进 Kodi 的 Emby 影片、已扫描入库的 NAS/SMB 影片都会显示；剧库 clean 插件不写 Kodi 资料库，需在剧库插件内浏览或经 Emby/STRM 入库后才会出现在影视库。未同步的 Emby 媒体库仍可在「Emby」页直接浏览播放。
- **剧集库选集（P2）**：媒体页提供「剧集库选集」，当前播放为剧集时按 `tvshowid` 直达 `VideoLibrary.GetEpisodes` 分集页，不依赖当前播放列表。
- **自定义按键与反馈（P2）**：设置 → 外观 → 按键与反馈，可调触感轻/中/强、按键音开关与底部 4 个快捷按键布局（9 个动作互不重复）。
- **四套主题风格（P2）**：经典黑金 / OPPO 蓝光机 / 典雅银 / 中国红，均支持日/夜版，与 AUTO/LIGHT/DARK 模式自由组合。
- **网络安全（P3）**：设置 → 网络安全 可开启仅 HTTPS/WSS、维护主机白名单；`network_security_config.xml` 信任系统 CA 与用户私有 CA（不包含自定义证书固定）。
- **横屏双栏（P3）**：宽度 ≥ 600dp 且横向更宽的平板/手机横屏自动切换为左侧紧凑遥控栏（紧凑页头 + 遥控面板）、右侧播放卡片与设备列表/当前内容双栏，左右独立滚动；底部导航栏同步启用紧凑模式；窄屏保持单栏。
- 中英文双语、TalkBack 语义与进度条无障碍描述；横竖屏滚动适配。
- 日志统一走 `DuneLog`：控制台仍由 Log4j 2 输出到 Logcat，本地落盘由独立的 `LocalLogWriter` 异步追加到 `Android/data/com.dunehd.remote/files/logs/dune-remote.log`；类似 Kodi 的 `kodi.log`/`kodi.old.log`，每次启动 App 会把上一次日志归档为 `dune-remote.old.log` 并重新生成本次日志（单文件超过 2 MB 时也会滚动归档为 old，只保留一份 old），导出/分享时只发送当前会话 `dune-remote.log`，上一份 old 日志保留在本地备用；未捕获崩溃自动写入堆栈。设置页「运行日志」可查看当前日志路径与大小，并一键分享/导出当前日志文件。不记录密码与敏感令牌。
- 监控页一键远程截屏；设置页可查看应用运行日志（当前 + old 末尾，最多 128KB）；设置页「直播电视」可查看 PVR 频道、EPG 节目单并预约/取消录制。
- Release 构建开启 R8 混淆、资源裁剪与签名（`keystore.properties` 本地注入，不随源码分发）。

## 快速开始

1. 在播放器进入 Kodi `设置 → 服务 → 控制`：确认已开启「允许通过 HTTP 远程控制」（默认端口 `8080`）。本定制固件 beta62+（含 beta91）默认开启 8080、认证开启，用户名为 `kodi`、默认密码为 `kodi`，首次连接后建议在 Kodi 中修改密码；若曾手动关闭，请重新开启并填写用户名和密码（空密码时 Kodi 会拒绝启动 8080 服务）。
2. 如需 WebSocket 实时推送（9090）：进入 `设置 → 服务 → 控制 → 应用程序控制`，开启「允许其他系统上的程序控制 Kodi」（`Allow remote control from applications on other systems`）。固件默认只监听 `127.0.0.1:9090`（`services.esallinterfaces=false`），未开启时 App 会自动回退 HTTP 轮询，不影响遥控与监控；该接口无独立密码，建议只在可信局域网开启。
3. 确保手机与播放器位于同一局域网；固件 beta91+ 已启用 Avahi/Zeroconf（`_xbmc-jsonrpc-h._tcp`），可在连接弹窗点击「扫描局域网设备」自动发现并填入 IP。Android 17 首次启动请允许「本地网络」权限。
4. 安装 APK：Release 包位于 `app/build/outputs/apk/release/app-release.apk`（已签名混淆），历史版本位于 `apk/`，Debug 包位于 `app/build/outputs/apk/debug/app-debug.apk`。
5. 首次启动点击「连接设备」，填写设备 IP（例如 `192.168.1.13`）、端口 `8080` 与第 1 步设置的用户名/密码，测试并保存。

### 下载与更新日志

- 最新 APK 与历史版本位于 GitHub 二进制目录 [`apk/`](apk/README.md)，当前版本 `v1.5.0`。
- v1.5.0 历史播放与续播说明见 [`docs/v1.5.0-历史播放与续播说明.md`](docs/v1.5.0-历史播放与续播说明.md)。
- 版本更新日志见 [`apk/CHANGELOG.md`](apk/CHANGELOG.md)。
- v1.4.3 影视库动态列表与来源说明见 [`docs/v1.4.3-影视库动态列表与来源说明.md`](docs/v1.4.3-影视库动态列表与来源说明.md)。
- v1.4.2 审计修复记录见 [`docs/v1.4.2-源码审计修复报告.md`](docs/v1.4.2-源码审计修复报告.md)。
- v1.4.1 源码全面检查结果见 [`docs/v1.4.1-源码全面检查报告.md`](docs/v1.4.1-源码全面检查报告.md)。

### 使用原生 Emby

1. 在 App 底部进入「媒体」→ 顶部切换到「Emby」。
2. 首次使用点击「配置 Emby 服务器」，填写服务器地址（例如 `http://192.168.1.10:8096`，会保留 `/emby` 前缀）、用户名与密码；登录成功后凭据使用 Keystore 加密保存，`serverUrl/username/deviceId` 在登出后保留，token 与密码清空。
3. 登录后自动加载媒体库视图；点击媒体库、剧集、季、分集逐级浏览，顶部搜索可跨库搜索。点击影片进入详情页，可「播放 / 继续播放」「收藏」「查看剧集」。
4. 详情页播放时 App 通过 `POST /Items/{id}/PlaybackInfo` 向 Emby 获取流地址：若 MediaSource 提供 http(s) 直链（适合 STRM/302 场景）则直接下发给 Kodi `Player.Open`；否则拼接 `/Videos/{id}/stream?static=true&MediaSourceId=...`。播放前需确保手机已连接 Kodi 设备。
5. 点击「扫描媒体库」会调用 Emby `POST /Library/Refresh`，随后每 2 秒轮询 `GET /ScheduledTasks` 的 `RefreshLibrary` 任务进度，最多 30 次；结束后自动刷新当前列表。注意这是触发**Emby 服务器端**扫描，不是手机本地扫描。

### 可选：开启 TinyPPI 监控增强

1. 固件 beta90+ 已预装 TinyPPI 2.13.0 并默认开启 Web 面板（HTTP 接口，端口 `8099`，`.dune_web_default_v2` 会修复旧版被关闭的配置）；如曾手动关闭，可在电视端打开 `设置 → 插件 → 我的插件 → 程序插件 → TinyPPI → 配置` 重新开启。
2. App 已对齐 TinyPPI 2.13.0 的 `/api/hello`、`/api/state` 字段（`playing`、`hdr_type`、`effective`、`output_type`、`vs10`、`metrics`、`groups`、`metadata`）。若开启了「读取鉴权」，在电视端执行 `RunScript(script.tinyppi,web_info)` 查看 8 位访问令牌（自动转大写）；关闭读取鉴权时令牌留空。
3. 在本 App 的 `设置 → 监控增强 → TinyPPI 监控数据源` 中启用，确认端口并填入令牌，点击「测试连接」通过后保存。
4. 播放视频时监控页会优先展示 TinyPPI 增强信息；TinyPPI 关闭或连接失败时自动回退到 CoreELEC InfoLabels。设置页与配置弹窗内均提供完整使用说明。

## 工程结构

```text
DuneRemote/
├── app/src/main/java/com/dunehd/remote/
│   ├── data/                 # 数据层：JSON-RPC 客户端、模型、本地设置
│   ├── domain/repository/    # 领域层：RemoteRepository 接口
│   ├── ui/remote/            # 表现层：UiState、ViewModel、Compose 页面与组件
│   └── ui/theme/             # 深蓝黑金主题
├── docs/开发文档.md           # 完整开发文档
└── app/build.gradle.kts      # 模块依赖与构建配置
```

## 构建

要求：JDK 17、Android SDK（Platform 37.1）、Gradle 9.9.4（工程自带 wrapper）。

```bash
export JAVA_HOME=/path/to/jdk17
export ANDROID_HOME=/path/to/Android/Sdk
./gradlew :app:assembleDebug
./gradlew :app:assembleRelease   # 需要根目录 keystore.properties（不随源码包分发）
```

## 质量检查

```bash
./gradlew :app:detekt                       # Detekt 静态检查
./gradlew :app:lintDebug                    # Android Lint（警告视为错误）
./gradlew :app:testDebugUnitTest           # JUnit + Lincheck + BlockHound
./gradlew :app:testDebugUnitTest --tests "com.dunehd.remote.smoke.AppSmokeTest"  # JVM 冒烟测试
./gradlew :app:assembleDebugAndroidTest     # 编译 Compose UI Test（真机执行需 connectedDebugAndroidTest）
./gradlew :app:sharkAnalyze -Pheap=app.hprof  # Shark CLI 分析真机 HPROF
```

Debug 包已集成 LeakCanary，可在真机自动检测 Activity/Fragment/ViewModel 泄漏。

## 日志与构建缓存

- 日志门面：`app/src/main/java/com/dunehd/remote/core/DuneLog.kt`；控制台输出走 Log4j 2（`log4j2.xml` 仅保留 Console Appender，Android 上进入 Logcat）。
- 本地落盘：`app/src/main/java/com/dunehd/remote/core/LocalLogWriter.kt` 使用独立守护线程顺序追加 `dune-remote.log`（每行刷新；每次启动归档上一次为 `dune-remote.old.log`，2 MB 滚动只保留一份 old）；`DuneRemoteApp.onCreate()` 初始化外部私有目录 `Android/data/com.dunehd.remote/files/logs/`，不可用时回退内部 `files/logs/`。未捕获异常由 `CrashLoggingHandler` 写入堆栈并刷盘。
- 日志导出：设置页「运行日志」显示路径与大小，点击通过 `FileProvider` 调起系统分享面板，可选择发送或保存到本地文件；`LogExport` 只导出当前会话 `dune-remote.log`（避免把 old 当主文件）；`dune-remote.old.log` 保留在本地供排查。
- 日志级别：`com.dunehd.remote` 为 `DEBUG`，根日志为 `WARN`；敏感信息（密码、密文、文本输入内容、MAC）不入日志。
- Gradle 已开启构建缓存：`gradle.properties` 中 `org.gradle.caching=true`，用于 Kotlin/Java 任务输出缓存。
- SDK/构建链基线与迁移细节见 [docs/SDK升级记录.md](docs/SDK升级记录.md)。
- ccache 4.14.4 已安装于本机 `~/.local/bin/ccache`；本工程目前没有 C/C++/NDK 源码，因此构建过程不会实际调用 ccache。后续接入 NDK 时可把 `CMAKE_C_COMPILER_LAUNCHER=ccache`、`CMAKE_CXX_COMPILER_LAUNCHER=ccache` 加入外部原生构建参数。

原生 Emby 实现说明、插件调研结论、接口清单、安全边界与测试证据见 [docs/v1.3.0-原生Emby支持报告.md](docs/v1.3.0-原生Emby支持报告.md)。更多设计细节、协议映射与测试清单见 [docs/开发文档.md](docs/开发文档.md)，v1.1.0 功能实现与审查见 [docs/v1.1.0-功能实现与审查报告.md](docs/v1.1.0-功能实现与审查报告.md)，v1.4.0 P2/P3 交付与审计见 [docs/v1.4.0-P2P3交付与审计报告.md](docs/v1.4.0-P2P3交付与审计报告.md)，v1.3.12 全家桶复测见 [docs/v1.3.12-全家桶复测报告.md](docs/v1.3.12-全家桶复测报告.md)；历史质量记录见 [docs/质量检查报告.md](docs/质量检查报告.md)、[docs/代码审查报告.md](docs/代码审查报告.md)。

## 主题与视觉

- **影视放映厅主题**：夜间为深蓝黑 + 金色幕布，日间为暖象牙胶片 + 琥珀字；背景带 35mm 胶片齿孔与放映机光晕。
- **自动日/夜切换**：设置 → 外观 → 主题模式支持「自动 / 日间 / 夜间」；自动模式按本地时间 06:00–18:00 显示日间胶片、18:00–06:00 切到夜间放映厅，每 30 秒校准一次并持久化选择。
- **布局适配**：窄屏主内容最大宽度 560dp；宽度 ≥ 600dp 且横向时切换为左侧紧凑遥控栏 + 右侧内容双栏，底部导航同步启用紧凑模式；影视库海报网格在宽屏自动切换 3 列，手机保持 2 列；监控信息行采用弹性权重避免长值挤压标签。
