# WB 交接：R217 beta78 构建与真机验收

## 需要 WB 构建机执行

1. 基于 `coreelec-21-cpm` 最新提交（R217）执行 CoreELEC 增量/clean 构建，产出 beta78 镜像（`DUNE_RELEASE_TAG="1.0.1R1beta78"`）。
2. 确认以下内容进入镜像：
   - `/usr/lib/coreelec/filteredmovies-stale-cleanup`（kodi-addon-filteredmovies 包安装，755）；
   - `/usr/lib/kodi/kodi-config` 中包含 `filteredmovies-stale-cleanup` 调用；
   - CoreELEC-settings 构建日志出现 `[R217] patched service.py / bluetooth.py / connman.py / dbus_utils.py`（`patch-r217-shutdown.py` 在 post_patch 执行）。
3. 无需新增 Kodi C++ 补丁（R217 不涉及 kodi.bin 源码变更）；DuneRemote 无需重编（v1.3.11 已单独交付）。
4. 回传构建日志与镜像校验和；本机 VM 无完整 CoreELEC 交叉构建树，无法本机生成 beta78 镜像。

## 真机验收（Dune HD Pro Vision 4K，beta78）

| 项 | 操作 | 预期 |
|---|---|---|
| 旧 filteredmovies 自动清理（彻底删除旧版、保留新版） | 保留 beta75 现状（`/storage/.kodi/addons/plugin.video.filteredmovies` 1.6.3 存在）刷 beta78 后开机 | `/storage/.kodi/addons/plugin.video.filteredmovies` 不再存在；`/usr/share/kodi/addons/plugin.video.filteredmovies/addon.xml` 新版 1.6.7 仍在；不再生成 `/storage/.kodi/addons-backup-stale/` 残留；若已有旧 `addons-backup-stale/plugin.video.filteredmovies-*` 或 `addons/packages/plugin.video.filteredmovies-1.6.3.zip` 一并被删除；`/storage/.kodi/temp/filteredmovies-stale-cleanup.log` 有 `removed stale user plugin.video.filteredmovies 1.6.3 (kept system 1.6.7)` |
| 用户配置保留 | 检查 `/storage/.kodi/userdata/addon_data/plugin.video.filteredmovies/` | 目录保留，插件筛选预设/设置未被删除 |
| 启动日志无并存 warning | `grep -E "already present with higher version|will be ignored" kodi.log` | 0 条命中 |
| 用户高版本不被清理 | （可选）在 `/storage/.kodi/addons/plugin.video.filteredmovies/addon.xml` 放 version 9.9.9 后重启 | 目录保留；清理日志写 `keep user ... 9.9.9 (newer than system ...)`；再次启动不重复 move |
| 设置服务关机收尾 | 进入系统菜单后执行关机或重启（或 `systemctl restart kodi`） | kodi.old.log 不应出现 `service.coreelec.settings/service.py): waiting on thread`、`script didn't stop in 5 seconds - let's kill it`、`threading._shutdown`/`SystemExit` traceback；应出现 `## CoreELEC Addon ## R217_SHUTDOWN ## … ## done` 阶段日志 |
| 若仍出现 5s kill | 同上一项失败时抓取完整 kodi.old.log | 按 R217_SHUTDOWN 阶段日志确认卡在 begin/window_closed/tasks_cancelled/stop_service_done/monitor_stopped/loop_stopped/done 哪一步，回传定位 |
| beta75 遗留播放项复测 | 播放 Emby MKV 与 Emby ISO，记录起播耗时、是否花屏、是否 `decoder timeout`、是否 `unsupported protocol(emby)`/`chapter://` warning、书签/字幕选择器是否报 focus error | R215 修复项应全部消失或明显减少；`decoder timeout` 若仍出现，请记录片源、时间点、是否音轨切换瞬间 |
| TinyPPI App v1.3.11 | DuneRemote 设置 TinyPPI 令牌（输入小写或首字母大写）→ 测试连接/查看监控 | 连接成功，监控页显示正常，无 401；仪表板地址可在浏览器打开 |
| 设备注册/AC3/super/OSD（R216 回归） | 按 R216 验收项复测 | beta78 保持通过 |

## 已知限制与说明

- R217 未修改 Kodi C++ 播放链路；beta75 `kodi.log` 中 `decoder timeout - elf:[6866ms]` 是否随 R215 单层缓存修复彻底消失需 beta78 真机确认，若仍出现将结合新日志继续分析（重点区分音轨切换瞬间与持续解码超时）。
- dune-remote.log 为 v1.3.9 抓取且只持续约 30s，无 TinyPPI 请求记录；不能证明 v1.3.11 真机连接结果，需按上表实测。
- R217_SHUTDOWN 阶段日志仅 INFO 级别，常开可见；若 WB 构建后真机关机仍超时，请附完整 kodi.old.log 即可定位。
- DuneRemote APK 仍由用户按既有流程自行发布 GitHub Release。

## WB 构建回填（2026-12-23，beta80 合入，暂不发布）

- 安装树 `/usr/lib/coreelec/filteredmovies-stale-cleanup`（755）存在；`/usr/lib/kodi/kodi-config` 第 23–24 行含调用；`service.coreelec.settings/service.py` 与 `/usr/lib/coreelec/patch-r217-shutdown.py` 含 `R217_SHUTDOWN`。
- FilteredMovies 8 补丁（0001→0008）`git apply` 零 fuzz；15 个插件 Python 与 8 个 XML 检测全通过；`defaultcontrol=10`。
- 门禁：`ci-local.sh` 11/11 PASS，`smoke-test-dune` PASS=443 FAIL=0 SKIP=29。未发布、未推送；真机验收待用户执行。完整事实见 `docs/fix/BETA80_WB_BUILD_RECEIPT.md`。
