# R217 beta75 日志全面复查与剩余问题修复（beta78）

## 1. 复查范围与结论

本轮复查对象：

1. 新上传 `dune-remote.log`（19K，App v1.3.9 (21)，21:15:01–21:15:54）
2. 新上传 `dune-control.log`（17K，22:10:09–22:16:20）
3. 之前交付的 `dune-logs-v5.3-20261222_215513.tar.gz` 全量 19/7 文件
4. 单独上传的 `kodi.log` 与 `kodi.old.log`（sha256 与 tar 包内同名文件完全一致：kodi.log `8b21b029…`，kodi.old.log `40c61edd…`）

结论：R215（Kodi 补丁 110 + FilteredMovies 补丁 0008）与 R216（beta77）已覆盖绝大部分日志错误；本轮新发现并在固件侧补齐的两项是：

- **旧 filteredmovies 用户目录每次启动刷 warning**（此前只在 R215 文档中建议手动删除，无自动清理）。
- **关机/重启时 CoreELEC-settings 服务未在 Kodi 5 秒内退出被强杀**（`script didn't stop in 5 seconds` + `threading._shutdown` `SystemExit` traceback，此前未处理）。

其余日志项均已逐条核对 R215/R216 源码或在当前源码验证为预期行为/环境噪声。

## 2. 逐日志审计明细

### 2.1 dune-remote.log（App v1.3.9）

| 观察 | 判定 |
|---|---|
| 仅 1 条 WARN：`Realtime WebSocket unavailable, HTTP polling continues: ConnectException` | Kodi 未开实时 WebSocket 或短时连接失败，App 自动降级周期 HTTP 轮询，后续正常刷播放进度，无报错 |
| 21:15:xx 周期 `Player.GetActivePlayers/GetItem/GetProperties/XBMC.GetInfoLabels` | 正常轮询，无 401/403、无 TinyPPI 请求 |
| 文件在播放开始约 30s 后截断 | 用户提前停止抓日志；日志中不含 TinyPPI 请求详情 |
| 版本为 v1.3.9 (21) | TinyPPI 令牌大小写/仪表板入口已在 R216 的 DuneRemote v1.3.11 (23) 修复并单独交付；本日志无法用于验证 v1.3.11 连接，需真机复测 |

### 2.2 dune-control.log

| 证据 | 状态 |
|---|---|
| 22:11:20/32/46 `--enrolled` rc=1；22:11:22/33/48 `--enroll` 写 `/flash/device-guard/allowlist.json` 失败 | R216 已修（beta77）：`device-guard.sh` 临时 remount rw → 写 tmp → mv → sync → remount ro；本日志来自 beta75，仍复现旧问题 |
| 22:12:29/31/32 `[AUDIO] 当前 AC3 转码=None` → `[NOTIFY] 失败` | R216 已修（beta77）：读取失败仍可手动选择写入并显示 RPC 详情 |
| 22:11:59、22:12:52 两次 `android-super.py features`；22:13:29、22:14:22 两次 `超时 90s，终止子进程`；22:15:41 两条 `rc=-9 ok=False out=[timeout]` | R216 已修（beta77）：flock 单实例 + 残留镜像清理 + 240s 超时 + 杀进程组/有限等待；本日志 beta75 触发旧 90s 超时和并发 |
| `[ess] --has usb_vfd rc=1 ok=False` | 预期负向探测：本机无该硬件，非错误 |
| `dune-selftest` 汇总等其余命令 | 无新增失败 |

### 2.3 dune-logs-v5.3 tar 包

| 项 | 判定 |
|---|---|
| `dune-selftest-v5.3` 汇总 PASS=123 WARN=0 FAIL=0；boot-1/2/3 均 `kodi_FAILED=no` | 通过 |
| 采集提示 19/7 缺失 | 历史日志轮转/未生成，非故障 |
| `audio-hotplug` 对 `audiooutput.eac3/dtshd/truehdpassthrough` 报 `-32602 hidden/unsupported setting` | R164 起按 skip 中性处理（隐藏设置读取失败属 Kodi 设置级别特性） |
| `journalctl.txt` / `dmesg.txt`：cvbs、ion、DMA、aucpu、T9015 ASoC、dhd WiFi 重试后自愈、systemd bpf-firewall、ro `/etc/credstore`、NFS sysctl、evrepeat 等 | 内核/平台历史启动噪声，selftest 判定 WiFi 自愈，无需固件处理 |
| `kodi.log` / `kodi.old.log` | 见下两节 |

### 2.4 kodi.log（21:54:51–22:00:34）

| 证据 | 判定 |
|---|---|
| 21:55:33、21:58:08 `Create - unsupported protocol(emby)` | R215 已修（beta76/77）：Emby/FastVFS 日志降噪与协议处理；真机仍为 beta75 |
| 21:55:36 同 URL 两路 FastVFS 会话 T:6994/T:7006；21:56:33 `OutputPicture - timeout waiting for buffer` | R215 已修：ActiveAreaDetector 跳过 `emby://` 与 FastVFS，避免重复会话/扫描抢读 |
| 21:58:16 ISO `FastVFS: session reused` 后仍 `enable Bluray ISO cache` / `CBlurayIsoCache::Start`；22:00:26 `LogStats stop: 126793 reads` | R215 已修（补丁 110）：`CDVDInputStreamFile::IsFastVFS()` 穿透 `CEmbyFile::IsFastVFS()`，FastVFS 已缓冲时跳过 Bluray ISO 缓存 |
| 22:00:25 `decoder timeout - elf:[6866ms]`（伴随一次 TrueHD→AC3 音轨切换） | R215 去双层缓存针对此问题；beta75 仍复现属旧版，列入 beta78 真机重点复测（需对比是否仍出现、是否只在音轨切换瞬间） |
| 21:58:28、22:00:14 两次 `skipping ISO/UDF active-area scan` | R215 `m_permanentSkip` 已修重复 L5 唤醒；beta75 仍走旧版 |
| 21:59:25 书签面板 6 条 `CreateLoader - unsupported protocol(chapter) in chapter://emby/play/15038.iso/1..6` | R215 已修：Emby ISO 跳过章节缩略图加载 |
| 21:59:30 字幕选择器 `Control 100 in window 13001 has been asked to focus, but it can't` | R215 / FilteredMovies 补丁 0008 已修（defaultcontrol 100→10） |
| `CAddonMgr::FindAddons` filteredmovies 1.6.7（系统）与 1.6.3（`/storage/.kodi/addons`）并存 warning | **本轮 R217 修复**：启动前彻底清理旧版目录/旧包缓存/旧备份残留（见 3.1） |
| 21:59:11 `CPythonInvoker(7, script.tinyppi/main.py): waiting on thread …` | 仅等待线程收尾，无后续 `didn't stop in 5 seconds`/traceback，TinyPPI 窗口关闭后正常退出，非故障 |
| `JSONRPC: Could not parse type "Setting.Details.SettingList"` | Kodi 21 已知无害初始化顺序 warning（随后自行 resolving），无功能影响 |
| `DBus error: … UPower was not provided` | 系统无 UPower 服务，Kodi 电源/屏保探测噪声，无功能影响 |

### 2.5 kodi.old.log（21:52:04–21:54:48）

| 证据 | 判定 |
|---|---|
| filteredmovies 1.6.7/1.6.3 并存 warning | **本轮 R217 修复**（同 2.4） |
| `DBus UPower`、`JSONRPC SettingList` | 同上，无害噪声 |
| 21:54:37 HDMI 热插拔/模式设置触发 Kodi 重启；21:54:39.289 `CPythonInvoker(4, service.coreelec.settings/service.py): waiting on thread`；21:54:44.233 `script didn't stop in 5 seconds - let's kill it`；21:54:44.493 `threading._shutdown` → `SystemExit` traceback | **本轮 R217 修复**（见 3.2） |

## 3. 本轮修复内容

### 3.1 filteredmovies 旧用户副本自动清理（R217）

文件：
- `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/scripts/filteredmovies-stale-cleanup`（新增）
- `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/package.mk`（安装到 `/usr/lib/coreelec/filteredmovies-stale-cleanup`，755）
- `projects/Amlogic-ce/packages/mediacenter/kodi/scripts/kodi-config`（Kodi 启动前 ExecStartPre 调用）

行为：
- 仅处理 `plugin.video.filteredmovies`；系统版 addon.xml 不存在 → 不动（用户自装唯一副本）；用户目录不存在、为符号链接、addon.xml 缺失 → 不动。
- 从两边 addon.xml 的根 `<addon ...>` 标签解析 `version`（支持跨多行属性），逐段数字比较。
- 系统版 **>=** 用户版：**彻底删除**旧插件源码目录 `/storage/.kodi/addons/plugin.video.filteredmovies`（不再生成 `addons-backup-stale` 备份，避免继续残留旧插件），写日志 `removed stale user plugin.video.filteredmovies <旧版本> (kept system <系统版本>)` 到 `/storage/.kodi/temp/filteredmovies-stale-cleanup.log`（>256KB 轮转为 `.old`）；系统新版本 `/usr/share/kodi/addons/plugin.video.filteredmovies` 保留不动，`userdata/addon_data/plugin.video.filteredmovies` 用户配置/筛选预设保留。
- 旧版安装包缓存清理：删除 `/storage/.kodi/addons/packages/plugin.video.filteredmovies-*.zip` 中版本低于系统预装版的包（如旧 1.6.3.zip），保留 >= 系统版的包。
- 旧备份残留清理：删除 `/storage/.kodi/addons-backup-stale/plugin.video.filteredmovies-*`（仅此前 R217 beta 设计留下的旧版备份前缀），其他备份文件不动，空目录顺手删除；即使用户目录已不存在也会执行。
- 用户版更高：保留原样，只写一行 keep 日志，不干预用户手动升级。
- 幂等：删除后下次启动用户目录不存在继续清可选残留后直接退出；脚本对所有异常吞掉并返回 0，不影响 Kodi 启动。

### 3.2 CoreELEC-settings 关机 5 秒超时（R217）

文件：
- `projects/Amlogic-ce/packages/mediacenter/CoreELEC-settings/scripts/patch-r217-shutdown.py`（新增，post_patch 调用）
- `projects/Amlogic-ce/packages/mediacenter/CoreELEC-settings/package.mk`

上游 `src/service.py` 在 `xbmcm.abortRequested()` 后的退出流程：关闭窗口 → 取消 asyncio tasks → `oe.stop_service()` → `monitor.stop()` → 停止 `dbus_utils.LOOP` → `LOOP_THREAD.stop()` → **在 loop 线程已停止后调用** `dbussy.dbus.dbus_connection_set_watch_functions/set_timeout_functions` 解绑原生 watch/timeout → 清空 dispatch 属性。日志时序显示 `updates::updateThread ## Stopped` 21:54:39.288 已出现，说明主线程已进入收尾阶段，但此后直到 21:54:44.233 被 Kodi 强杀仍未返回；尾部唯一可能在 loop 停止后长时间阻塞的原生调用就是上述 dbussy 解绑（`oe.stop_service()` 里的 `STOP SERVICE DONE` 用默认 LOGDEBUG 级别记录，常规日志不可见，不能作为是否走到的依据）。

修法（全部幂等，标记 `R217_SHUTDOWN_FIX`）：
- `service.py`：
  - 移除 loop 停止后的 `dbus_connection_set_watch_functions` / `dbus_connection_set_timeout_functions` 原生调用与 `conn._dbobj` 访问；只保留无阻塞的 `_server_dispatch/_client_dispatch = None` 属性清理。
  - 增加 `R217_SHUTDOWN` INFO 阶段日志：`begin`、`window_closed`、`tasks_cancelled`、`stop_service_done`、`monitor_stopped`、`loop_stopped`、`done`，下次真机日志可直接确认各阶段耗时与是否走完。
  - `service_thread.stop()` 的本地 socket 增加 `settimeout(1.0)`，避免异常状态下 connect/send 卡死。
- `resources/lib/modules/bluetooth.py`、`connman.py`：退出路径 `join(timeout=2)` 收紧到 `0.25`（原最坏叠加 3×2s + 2s = 8s，直接超过 Kodi 5s 窗口）；相关线程为 daemon 或只做 D-Bus agent 注销，Kodi 进程退出关闭总线连接后 BlueZ/Connman 会自动移除 agent。
- `resources/lib/dbus_utils.py`：`LoopThread.stop()` 的 `join(timeout=2)` 收紧到 `0.5`。
- 结果：整个退出清理最坏耗时被压到约 2 秒以内，不会触发 Kodi 5 秒强杀与 `threading._shutdown` traceback；即使个别 D-Bus 调用慢，也只遗留 daemon 清理线程，不阻塞脚本线程返回。

## 4. 修改文件清单

- `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/scripts/filteredmovies-stale-cleanup`
- `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/package.mk`
- `projects/Amlogic-ce/packages/mediacenter/kodi/scripts/kodi-config`
- `projects/Amlogic-ce/packages/mediacenter/CoreELEC-settings/scripts/patch-r217-shutdown.py`
- `projects/Amlogic-ce/packages/mediacenter/CoreELEC-settings/package.mk`
- `packages/addons/script/dune-features/scripts/dune-selftest.sh`（日志包可选采集 filteredmovies-stale-cleanup.log）
- `scripts/lint-scope.txt`
- `scripts/smoke-test-dune`
- `projects/Amlogic-ce/devices/Amlogic-ng/options`（beta77 → beta78）
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta78`
- `docs/fix/R217_log_audit_fix.md`、`docs/wb-followup-R217.md`

## 5. 本机验证与真机待验收

### 5.1 本机验证（2026-12-23）

- `scripts/smoke-test-dune`：**PASS=323 FAIL=0 SKIP=113**（SKIP 全部为无构建镜像时的镜像级判据）；R217 用例覆盖清理脚本 mock（旧版 1.6.3 被系统 1.6.7 彻底删除、新版系统目录保留、旧 1.6.3 安装包缓存删除而 1.6.9 保留、旧备份残留删除、用户更高版本 1.6.9 保留、系统版缺失不处理、日志内容、二次运行幂等）与 CoreELEC-settings 补丁（完整锚点 fixture 应用、二次执行字节一致幂等、无 dbussy 原生解绑、join 上限/阶段日志标记、Python 编译）。
- `scripts/lint.sh -v`：**FAIL=0 SKIP=1**（Python 46 文件 / Shell / C / kdk 全通过；仅交叉 aarch64 ASan 因工具链未安装 SKIP）。
- `scripts/verify-kdk --strict`：**errors=0 warnings=0**。
- 真实上游 `service.coreelec.settings` commit `533453227da6930d7f192788c602a6a14553defa` 源码 fixture 上验证：`patch-r217-shutdown.py` 四个文件均匹配并应用、二次执行幂等；`service.py`、`bluetooth.py`、`dbus_utils.py` 通过 `python3 -W error -m py_compile`（`connman.py` 上游原有无效转义由 R159 补丁在构建期处理）。
- 本机无完整 CoreELEC 交叉构建树，未能本机编译镜像；由 WB 按 `docs/wb-followup-R217.md` 构建 beta78 并真机验收。
- 固件 R217 修复已提交并推送：`coreelec-21-cpm` @ `08b5511047`（fix(r217): beta78 clean stale filteredmovies addon and bound settings shutdown）。
- R217 清理策略调整（旧版彻底删除、保留新版与旧包缓存清理）已提交并推送：`coreelec-21-cpm` @ `7ba692fe5b`（fix(r217): delete stale filteredmovies addon residue, keep new system copy）。

### 5.2 需 WB 构建机与真机验收

- WB 构建 beta78 镜像，确认 `/usr/lib/coreelec/filteredmovies-stale-cleanup`、`kodi-config` 调用、CoreELEC-settings 补丁（`R217_SHUTDOWN_FIX` 标记与阶段日志）进入镜像。
- 真机验收见 `docs/wb-followup-R217.md`。
