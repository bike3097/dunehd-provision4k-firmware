# Dune Remote SDK / 构建链升级记录

日期：2026-12-17  
工程：`DuneRemote`（`com.dunehd.remote`，versionName 1.1.5 / versionCode 9，业务功能未改动）

## 1. 升级汇总

| 项目 | 升级前 | 升级后 |
| --- | --- | --- |
| Gradle | 8.7 | **9.9.4** |
| Android Gradle Plugin | 8.5.2 | **9.5.3**（内置 Kotlin，默认新 DSL） |
| Kotlin / KGP | 1.9.24（`org.jetbrains.kotlin.android`） | **2.5.0**（AGP 内置 Kotlin + Compose 编译器插件） |
| Compose 编译器 | `kotlinCompilerExtensionVersion = 1.5.14` | **`org.jetbrains.kotlin.plugin.compose` 2.5.0** |
| Compose BOM | 2024.09.02 | **2026.12.00**（UI/Foundation/Animation 1.13.1） |
| compileSdk | 34 | **37.1**（Android 17，`release(37) { minorApiLevel = 1 }`） |
| targetSdk | 34 | **37** |
| minSdk | 26 | 26（保持不变） |
| AndroidX Core KTX | 1.13.1 | **1.20.0** |
| AndroidX Lifecycle | 2.8.6 | **2.11.1**（runtime-ktx / runtime-compose / viewmodel-compose） |
| AndroidX Activity Compose | 1.9.2 | **1.13.0** |
| Kotlin Coroutines | 1.7.3 | **1.11.0**（android / test） |
| Detekt | 1.23.6 | **1.23.8** |
| Lincheck | 2.34 | **2.39** |
| Log4j | 2.26.1 | 2.26.1（3.0.0-beta3 非稳定，保留稳定版） |
| LeakCanary / Shark | 2.14 | 2.14（3.0 仍为 alpha，保留稳定版） |
| BlockHound | 1.0.19.RELEASE | 1.0.19.RELEASE（无更新稳定版） |
| JUnit | 4.13.2 | 4.13.2（保持不变） |

## 2. 关键迁移改动

1. **迁移到 AGP 9 内置 Kotlin / 新 DSL**
   - 移除根工程与模块的 `org.jetbrains.kotlin.android` 插件，保留 `org.jetbrains.kotlin.plugin.compose` 2.5.0；顶层声明高版本 Compose Kotlin 插件后，AGP 9 内置 Kotlin 运行时自动对齐到 KGP 2.5.0。
   - 将 `android { kotlinOptions { jvmTarget = "17" } }` 改为顶层 `kotlin { compilerOptions { jvmTarget.set(JvmTarget.JVM_17) } }`。
   - 将 Gradle 9 已废弃的 `val sharkCli by configurations.creating` 改为 `val sharkCli = configurations.create("sharkCli")`。
   - 不启用 `android.builtInKotlin=false` / `android.newDsl=false` 兼容开关，直接完成新 DSL 迁移。
2. **compileSdk 采用 37.1 并指定 minor API**
   - Compose 1.13.1 要求至少编译到 API 37.1；SDK 安装 `platforms;android-37.1`，模块使用 `compileSdk { version = release(37) { minorApiLevel = 1 } }`，targetSdk 保持 37。
   - MainActivity 原有 `enableEdgeToEdge()` 保留；targetSdk 37 的运行时行为仍需真机验收。
3. **修复新版本 Lint 报错（均为适配项，不改业务行为）**
   - `RemoteScreen.kt`：返回键提示文案改为 Compose `stringResource` 读取，避免 `LocalContext.current.getString` 在配置变化时读取旧资源（`LocalContextGetResourceValueCall`）。
   - `DeviceSettingsStore.kt`：SharedPreferences 写入迁移为 `androidx.core.content.edit { ... }` KTX 扩展（`UseKtx`）。
   - Gradle wrapper 由 9.8.1 升至最新稳定 9.9.4（Lint `AndroidGradlePluginVersion`）。
4. **依赖清理**
   - 移除旧 Compose 编译器版本配置 `composeOptions.kotlinCompilerExtensionVersion`。
   - 移除强制锁定旧版 `kotlin-stdlib-jdk7/jdk8:1.9.20` 的 `resolutionStrategy.force`，由新依赖图和编译链统一解析。

## 3. 验证结果

验证环境：Linux 云主机，JDK 17.0.12，Android SDK Platform 37.1 + Build-Tools 37.0.0，无 Android 真机/模拟器。

| 检查项 | 命令 | 结果 |
| --- | --- | --- |
| 单元测试（JUnit + Lincheck + BlockHound） | `./gradlew :app:testDebugUnitTest` | **29 / 29 通过**，0 失败、0 跳过 |
| Detekt 静态检查 | `./gradlew :app:detekt` | **通过，0 问题** |
| Android Lint（warningsAsErrors） | `./gradlew :app:lintDebug` | **通过，No issues found** |
| Debug APK | `./gradlew :app:assembleDebug` | **成功**，`app-debug.apk` 约 15 MB |
| Release APK | `./gradlew :app:assembleRelease` | **成功**，`app-release.apk` 约 2.0 MB（R8 + 资源裁剪） |
| Release 签名 | `apksigner verify --verbose --print-certs` | **通过**：APK Signature Scheme v2 验证通过 |
| APK 元数据 | `aapt2 dump badging` | package `com.dunehd.remote`，versionCode 9 / versionName 1.1.5，compileSdk 37（37.1 平台），targetSdk 37 |

说明：构建机内存约 4 GB，已通过先执行编译/测试/打包、再单独执行 Lint 的方式避免 Gradle 与 Kotlin 编译守护进程争抢内存；这不影响工程本身。

## 4. 已知非阻塞警告与后续事项

- Kotlin 2.5 / Compose 1.13 下存在 6 条编译警告（不阻塞构建）：
  - `VisualTransformation` / `PasswordVisualTransformation` 已废弃，后续可迁移到 `BasicSecureTextField` 或 `OutputTransformation`。
  - 3 处 `runCatching` 返回值未使用警告（`AndroidDeviceDiscovery.kt`、`KodiWebSocketClient.kt`）。
  - `TinyPpiMonitorCard.kt` 一处条件恒假提示（`connected` 已包含 `snapshot != null` 后的二次判空），可后续整理。
- 未连接 Android 真机/模拟器，因此 targetSdk 37 的运行时行为（edge-to-edge 适配、Keystore、日志落盘、TinyPPI/WebSocket 联调）与 LeakCanary/Shark 真机验证仍需真机补测。
- 未升级到预发布版本：Log4j 3.0.0-beta3、LeakCanary 3.0 alpha 均保持稳定版策略。

## 5. 回退参考

升级前备份位于 `/tmp/duneremote-pre-sdk/`（`build.gradle.kts`、`app/build.gradle.kts`、`gradle.properties`、`gradle/wrapper/gradle-wrapper.properties`）。回退时还需将 Android SDK 平台配置恢复为 compileSdk 34 并恢复旧 `org.jetbrains.kotlin.android` 插件。
