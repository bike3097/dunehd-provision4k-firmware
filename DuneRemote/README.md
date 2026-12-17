# Dune Remote（Dune HD 遥控器）

Dune Remote 是一款面向 **Dune HD Pro Vision 4K（CoreELEC / Kodi 21）** 的 Android 遥控器 App。界面延续《Dune HD Pro Vision 4K 用户使用说明书》的深蓝黑金视觉风格，采用**底部四 Tab 分类导航**（遥控 / 媒体 / 监控 / 设置，设置页为分组列表样式），使用 **Kotlin + Jetpack Compose + MVVM** 开发，通过局域网 Kodi JSON-RPC 控制播放器；2 秒内连续按两次返回键退出程序。

## 功能

- 局域网连接 Kodi JSON-RPC（默认端口 `8080`），支持测试连接、可选 Basic Auth 与 HTTPS。
- SSDP + mDNS 自动发现局域网 Kodi/CoreELEC，点击结果填入；支持多设备保存、切换、删除与旧配置迁移。
- 密码使用 Android Keystore AES-256-GCM 加密存储；关闭系统备份并排除配置备份。
- 蓝光机风格遥控面板：电源、静音、方向键 + OK、返回、主页、菜单、信息、播放信息、播放/暂停、停止、上一集/下一集、快退/快进、音量加减；方向键、快退/快进、音量支持长按连发。按键动作对齐 Kodi 21.2 `CActionTranslator` 与 CoreELEC `kodi-remote`（`skipprevious` / `skipnext` / `codecinfo` 等），主页通过 `GUI.ActivateWindow(home)` 实现。
- Kodi WebSocket（9090）实时通知 + HTTP 轮询兜底；断线自动指数退避重连。
- 文本输入（`Input.SendText`）、音轨/字幕切换、当前播放列表选集、Wake-on-LAN 网络唤醒（需填写设备 MAC）；按键操作与工具切换后立即刷新播放快照。
- 监控页通过 `XBMC.GetInfoLabels` 读取 CoreELEC `DialogPlayerProcessInfo` 使用的 InfoLabels（视频/音频解码器、像素格式、去隔行、实时码率、HDR/杜比视界、缓存、CPU/内存/温度/频率、队列等），并保留 `Player.GetItem(streamdetails)` 媒体信息与设备信息。
- **TinyPPI 监控增强（可选）**：设置页新增「监控增强」分组与使用说明，可配置 TinyPPI Web 面板端口（默认 `8099`）与访问令牌；开启后监控页通过 TinyPPI HTTP API `/api/state` 显示 HDR 源/有效/输出、帧率、视频处理、音频、系统分组与杜比视界元数据，并把 CPU/温度/内存/缓存合并到设备负载卡片；连接失败自动回退 CoreELEC InfoLabels。
- 中英文双语、TalkBack 语义与进度条无障碍描述；横竖屏滚动适配。
- 日志统一走 Log4j 2（2.26.1，Android 兼容）：连接/按键/发现/WOL/WebSocket/RPC/凭据/设置等关键路径带模块标签输出，并异步落盘到 `Android/data/com.dunehd.remote/files/logs/dune-remote.log`（2 MB 滚动，保留 3 份备份），不记录密码。
- Release 构建开启 R8 混淆、资源裁剪与签名（`keystore.properties` 本地注入，不随源码分发）。

## 快速开始

1. 在播放器进入 Kodi `设置 → 服务 → 控制 → Web 服务器`：开启「允许通过 HTTP 远程控制」，并**设置用户名和密码**（CoreELEC R58 默认关闭 Web 服务且开启认证，空密码时 Kodi 会拒绝启动 8080 服务）。
2. 如需 WebSocket 实时推送（9090），同时开启「允许其他系统上的程序控制 Kodi」；否则 App 会自动使用 HTTP 轮询兜底。
3. 确保手机与播放器位于同一局域网。
4. 安装 APK：Release 包位于 `app/build/outputs/apk/release/app-release.apk`（已签名混淆），Debug 包位于 `app/build/outputs/apk/debug/app-debug.apk`。
5. 首次启动点击「连接设备」，填写设备 IP（例如 `192.168.1.13`）、端口 `8080` 与第 1 步设置的用户名/密码，测试并保存。

### 可选：开启 TinyPPI 监控增强

1. 在电视端打开 `设置 → 插件 → 我的插件 → 程序插件 → TinyPPI → 配置`，开启 Web 面板（HTTP 接口），默认端口 `8099`。
2. 若开启了「读取鉴权」，在电视端执行 `RunScript(script.tinyppi,web_info)` 查看 8 位访问令牌；关闭读取鉴权时令牌留空。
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
./gradlew :app:testDebugUnitTest           # JUnit + Lincheck + BlockHound（29 项）
./gradlew :app:testDebugUnitTest --tests "com.dunehd.remote.smoke.AppSmokeTest"  # JVM 冒烟测试
./gradlew :app:sharkAnalyze -Pheap=app.hprof  # Shark CLI 分析真机 HPROF
```

Debug 包已集成 LeakCanary，可在真机自动检测 Activity/Fragment/ViewModel 泄漏。

## 日志与构建缓存

- 日志门面：`app/src/main/java/com/dunehd/remote/core/DuneLog.kt`，实现为 Log4j 2 `log4j-api` + `log4j-core`；配置在 `app/src/main/resources/log4j2.xml`，Console Appender 输出到 `System.out`（Android 上由 Logcat 的 `System.out` 标签接收）。
- 日志级别：`com.dunehd.remote` 为 `DEBUG`，根日志为 `WARN`；敏感信息（密码、密文、文本输入内容、MAC）不入日志。
- Gradle 已开启构建缓存：`gradle.properties` 中 `org.gradle.caching=true`，用于 Kotlin/Java 任务输出缓存。
- SDK/构建链基线与迁移细节见 [docs/SDK升级记录.md](docs/SDK升级记录.md)。
- ccache 4.14.4 已安装于本机 `~/.local/bin/ccache`；本工程目前没有 C/C++/NDK 源码，因此构建过程不会实际调用 ccache。后续接入 NDK 时可把 `CMAKE_C_COMPILER_LAUNCHER=ccache`、`CMAKE_CXX_COMPILER_LAUNCHER=ccache` 加入外部原生构建参数。

更多设计细节、协议映射与测试清单见 [docs/开发文档.md](docs/开发文档.md)，v1.1.0 功能实现与审查见 [docs/v1.1.0-功能实现与审查报告.md](docs/v1.1.0-功能实现与审查报告.md)，历史质量记录见 [docs/质量检查报告.md](docs/质量检查报告.md)、[docs/代码审查报告.md](docs/代码审查报告.md)。
