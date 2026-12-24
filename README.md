# DuneRemote 遥控器 App 与 CoreELEC 定制固件分支

本分支包含面向 Amlogic S905X4-J（A4111）平台的 CoreELEC 21 / Kodi 21.3 定制固件源码，以及配套的 Android 遥控器应用 **DuneRemote** 源码（当前版本 `1.4.2`）。固件基于 CoreELEC / LibreELEC 构建体系与 Kodi 开源项目，遵循 GPLv2 及上游各组件的原始许可。

> 分支说明：本分支用于维护 DuneRemote App 及其与固件的配套源码；固件主线功能与最新构建记录位于 `coreelec-21-cpm` 分支，历史快照位于 `master` 分支。

## DuneRemote 遥控器 App

DuneRemote 位于 `DuneRemote/` 目录，采用 Kotlin + Jetpack Compose + MVVM 开发，通过局域网 Kodi JSON-RPC 控制播放器。

主要功能：

- 局域网连接 Kodi JSON-RPC（默认端口 `8080`），支持连接测试、可选 Basic Auth 与 HTTPS。
- SSDP + mDNS 自动发现局域网设备，支持多设备保存、切换、删除与旧配置迁移。
- 凭据使用 Android Keystore AES-256-GCM 加密存储，日志不记录密码与敏感内容。
- 蓝光机风格遥控面板：电源、静音、方向键与 OK、返回、主页、菜单、信息、播放控制、上一集/下一集、快退/快进、音量加减；支持长按连发。
- Kodi WebSocket（9090）实时通知与 HTTP 轮询兜底，断线自动退避重连。
- 文本输入、音轨/字幕切换、当前播放列表选集、Wake-on-LAN 网络唤醒。
- 播放监控页：显示视频/音频解码、分辨率、帧率、HDR/杜比视界、码率、缓存、CPU/内存/温度/频率等运行状态。
- 中英文双语、TalkBack 无障碍描述、横竖屏适配。
- 日志按模块落盘并轮转（`dune-remote.log` / 单份 `dune-remote.old.log`，2 MB 滚动），不记录密码。
- 剧集库选集、自定义快捷按键布局/触感强度/按键音、四套主题风格（经典黑金 / OPPO 蓝光机 / 典雅银 / 中国红）。
- 仅 HTTPS/WSS、主机白名单、系统+用户 CA 信任；宽度 ≥ 600dp 横屏双栏布局（左栏紧凑页头 + 遥控面板，底栏紧凑模式）。

完整功能说明、配置步骤与工程结构见 [`DuneRemote/README.md`](DuneRemote/README.md)；v1.4.0 P2/P3 交付与审计见 [`DuneRemote/docs/v1.4.0-P2P3交付与审计报告.md`](DuneRemote/docs/v1.4.0-P2P3交付与审计报告.md)。

### 快速开始

1. 在播放器进入 Kodi `设置 → 服务 → 控制 → Web 服务器`：开启「允许通过 HTTP 远程控制」，并设置用户名和密码。
2. 如需 WebSocket 实时推送（9090），同时开启「允许其他系统上的程序控制 Kodi」；否则 App 会自动使用 HTTP 轮询兜底。
3. 确保手机与播放器位于同一局域网。
4. 构建或安装 APK：Debug 包输出到 `DuneRemote/app/build/outputs/apk/debug/app-debug.apk`，Release 包输出到 `DuneRemote/app/build/outputs/apk/release/app-release.apk`。
5. 首次启动点击「连接设备」，填写设备 IP、端口 `8080` 与第 1 步设置的用户名/密码，测试并保存。

### 构建 DuneRemote

要求：JDK 17、Android SDK（Platform 37.1）、Gradle 9.9.4（工程自带 wrapper）。

```bash
cd DuneRemote
export JAVA_HOME=/path/to/jdk17
export ANDROID_HOME=/path/to/Android/Sdk
./gradlew :app:assembleDebug
./gradlew :app:assembleRelease   # 需要根目录 keystore.properties（不随源码分发）
```

### 质量检查

```bash
cd DuneRemote
./gradlew :app:detekt
./gradlew :app:lintDebug
./gradlew :app:testDebugUnitTest
./gradlew :app:testDebugUnitTest --tests "com.dunehd.remote.smoke.AppSmokeTest"
./gradlew :app:assembleDebugAndroidTest
```

## CoreELEC 定制固件部分

- **系统基线**：CoreELEC 21.3 Omega / Kodi 21.3，Linux 内核 4.9.269，Amlogic S905X4-J（SC2）平台。
- **播放与缓存**：内置 FastVFS 流式缓存模块，支持 HTTP/HTTPS 流 Range 预读、内存 LRU 与环形缓冲。
- **媒体库**：原生 Emby 媒体库同步、播放地址解析与增量更新能力。
- **界面皮肤**：蓝光机风格皮肤 `skin.bluray`，提供多套主题与统一播放 OSD。
- **画质与音频**：HDR / Dolby Vision 输出策略、音频直通与 AC3 转码；画质档位与 AI PQ 为软件近似实现。
- **插件与工具**：FilteredMovies 筛选/搜索增强、`dune-control` 设置与诊断工具、只读真机自检脚本。
- **系统维护**：启动轨迹记录、配置自检与服务恢复脚本。

### 构建固件

在具备完整 CoreELEC 交叉工具链与依赖的 Linux x86_64 构建环境中执行：

```bash
PROJECT=Amlogic-ce DEVICE=Amlogic-ng ARCH=arm make image
```

开发机/审计环境不包含完整交叉工具链时，可先运行仓库内的静态检查与冒烟脚本；实际镜像构建与真机验证由构建机和目标硬件完成。

### 固件质量检查

```bash
bash scripts/lint.sh -v
bash scripts/smoke-test-dune
```

## 仓库结构

| 路径 | 说明 |
|---|---|
| `DuneRemote/` | DuneRemote Android 遥控器 App 源码与文档 |
| `CoreELEC-cpm/` | CoreELEC 构建源码树与定制包 |
| `projects/`、`packages/`、`config/` | CoreELEC 定制配置、补丁与插件 |
| `scripts/` | 构建、自检与审计脚本 |
| `docs/` | 开发、修复与验证文档 |
| `licenses/`、`3rdparty/` | 许可与第三方组件说明 |

## 许可与声明

- 本项目新增代码按 GPLv2 发布；上游 CoreELEC / LibreELEC / Kodi 及其依赖的版权归各自作者所有，遵循其原始许可。
- 本项目为独立开源定制项目，与任何第三方硬件厂商或媒体品牌不存在隶属、代理、授权或背书关系；文中提及的名称仅用于说明硬件兼容性与格式。
- 使用者应自行确认固件与 App 的使用符合当地法律法规及设备许可要求。