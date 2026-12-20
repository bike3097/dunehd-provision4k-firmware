# DuneRemote APK 更新日志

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
