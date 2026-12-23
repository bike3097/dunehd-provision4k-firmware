# WB 交接：R235 / 1.0.1R1beta90 构建与真机验证

## 交付口径

- 目标版本：`1.0.1R1beta90`
- `dune-features`：`1.0.9`（`dune-selftest` v6.1）
- TinyPPI：`2.13.0`（上游 `1cf129fa91c357a1926af96fd79f24de3608def4`，最后兼容 NG 21.3 / Kodi 21 的版本），2.7.6 旧插件与旧补丁物理移除
- 皮肤：`skin.bluray 2.0.0~rc169`（无改动）
- Kodi 内置补丁：保持 21 个（`kodi-101.50-...` 至 `kodi-120-...` + `kodi-dovi-cmv40-compat.patch`），本轮未改 Kodi C++ 补丁
- 本轮**未 WB 构建、未真机验证**；beta83–beta89 未构建，需与 beta90 一并进入镜像验收。

## 本轮改动清单

1. `projects/Amlogic-ce/packages/mediacenter/kodi-addon-tinyppi/package.mk`：锁定 2.13.0 commit `1cf129f`、SHA256 `aa8dc61d...`、`AGPL-3.0-or-later`；安装前清空目标目录并移除 `__pycache__`。
2. 删除旧 TinyPPI 补丁 0001–0006；新增：
   - `patches/0001-dune-coreelec21-ng-rebase.patch`（Dune 内核/VS10/合成 DV/21 下限适配与 32600–32609 重编号）；
   - `patches/0002-dune-web-dashboard-and-settings.patch`（`web_enabled=true` 默认、`.dune_web_default_v2` 迁移、`show_synth_dv_details` 设置）。
3. `packages/addons/script/dune-features/scripts/dune-selftest.sh`：`SELFTEST_VER="6.1"`，20j-6 查 v2 标记，新增 20m TinyPPI 2.13.0/内核适配/合成 DV/旧版残留清理。
4. `packages/addons/script/dune-features/package.mk`：`1.0.8 → 1.0.9`。
5. `projects/Amlogic-ce/devices/Amlogic-ng/options`：`DUNE_RELEASE_TAG="1.0.1R1beta90"`。
6. 文档与门禁：新增 `release-notes-1.0.1R1beta90`、`docs/fix/R235_tinyppi_2.13.0_upgrade.md`、`docs/wb-followup-R235.md`；更新 `README.md`、`scripts/smoke-test-dune`。

## 构建前检查

1. 确认 `options` 的 `DUNE_RELEASE_TAG="1.0.1R1beta90"`，`dune-features/package.mk` 为 `1.0.9`，`dune-selftest.sh` 为 `SELFTEST_VER="6.1"`。
2. 确认 TinyPPI 下载源可达并校验 SHA256 `aa8dc61da686f1f6da91f6ec00228c661ef31f541a9f3db783c50f57aa685196`（URL 为 `.../CE-Repo/script.tinyppi/archive/1cf129fa...tar.gz`）；仓库依赖 `script.module.sidedata` 已是 1.6.0。
3. 确认补丁目录仅有两个补丁：`0001-dune-coreelec21-ng-rebase.patch`、`0002-dune-web-dashboard-and-settings.patch`；旧 0001–0006 不再存在。补丁在新鲜 2.13.0 源码树上 `patch -p1` 已本机验证成功，WB 仍需在真实包解压目录按序应用确认 0 reject。
4. 构建日志确认 TinyPPI 安装树 `/usr/share/kodi/addons/script.tinyppi/addon.xml` 版本为 `2.13.0`，且没有旧 2.7.6 文件/`__pycache__` 残留。
5. 确认镜像 `/etc/release-notes` 为 beta90 内容；Kodi 21 个内置补丁仍按原顺序应用（本轮不改 Kodi 补丁）。

## 真机验收清单

### 本轮直接相关

1. **TinyPPI 版本与旧版物理移除**：升级/刷入 beta90 后确认 `/usr/share/kodi/addons/script.tinyppi/addon.xml` 为 2.13.0；`/storage/.kodi/addons/script.tinyppi` 旧 2.7.6 副本不存在；`/storage/.kodi/addons/packages/script.tinyppi-2.7.6.zip` 与 `addons-backup-stale/script.tinyppi-*` 被清理；`legacy-addons-cleanup.log` 有对应 removed 记录；用户 `addon_data/script.tinyppi` 配置保留。
2. **8099 可访问**：开机后 `kodi.log` 出现 `TinyPPI: KodiMonitor started` 与 `script.tinyppi --> web: dashboard listening on`；`curl -i http://<盒子IP>:8099/` 返回 HTTP 200；全新 profile 与旧 profile（曾 `web_enabled=false`/含旧 v1 标记）各验证一次；再手动关闭 web_enabled 并重启确认 v2 尊重关闭。
3. **TinyPPI 播放模式/VS10**：播放 HDR/SDR 片源切换 IPT/TUNNEL/HDR10/SDR10/sdr8/bypass 各一次，确认播放中只走原生 Action、不写 sysfs 失败卡死，非播放切换写 `amdolby_vision/parameters/dolby_vision_mode`；检查日志无 `mode_select`/NameError/权限错误。
4. **HDR10→DV 合成信息**：HDR10 片源验证合成 RPU 状态和 `show_synth_dv_details` 详情开关/文案 32600–32609 显示正常（无缺文案/错位）。
5. **dune-selftest v6.1**：运行 `sh /storage/dune-selftest.txt`，重点确认 20j-6（v2 迁移）与 20m（版本/内核适配/合成 DV/旧版清理）通过；如 20m 报 `_DV_STATUS` 或旧残留，请回传完整自检报告与 `legacy-addons-cleanup.log`。

### 继承必测（beta83–beta89 累计，仍需在 beta90 镜像确认）

6. **关机/重启**（R230 补丁 115/116）：主界面关机、重启各 3 次，正常退出无 SIGSEGV、无卡死；`kodi.log` 有 `Application stopped`；无 `_ctypes.so`/Python 段错误。
7. **截屏/花屏**（R230 补丁 114 + R233 补丁 120）：播放 HDR/DV 时暂停截屏、切 OSD、多次截图，无黑屏/花屏/彩条噪点。
8. **影片根页/分类点击**（R231 补丁 117 + R233 补丁 119）：根页“文件/播放列表/视频插件”逐项可进；类型/地区/年份/演员/导演/专辑/艺术家/标签分类目录按 OK 正常进入；电影集详情、视频版本条目正常。
9. **观看标签/默认图标**（R231 皮肤 rc169）：根页右侧无裸 `%`/空“已观看”；无 `Default*.png` missing texture。
10. **日志降噪与 Emby/FastVFS**：无 `Player.GetItem failed: Invalid params`、JSONRPC 枚举刷屏、`CLibKeyboard::GetRepeat` ENOSYS、`sources.xml` 空标签 debug、字幕目录 404、`installaddon` 空参报错；Emby 增量同步与 FastVFS 播放/ISO 直读正常。

### 日志采集与脱敏

- 采集 `kodi.log`、`kodi.old.log`、`kodi_crashlog_*.log`、`dune-control.log`、`dune-selftest` 输出、`legacy-addons-cleanup.log`、`dmesg`。
- 对外转发前脱敏序列号、MAC、令牌/签名 URL、默认 Web 口令。

## 回滚与风险边界

- 最小回滚为回退本轮提交并重新构建 beta89 口径（TinyPPI 2.7.6 + 0001–0006），但会重新失去 8099 v2 修复与 2.13.0 的 VS10/合成 DV 改进。
- 2.13.0 首次在 Dune 4.9 内核/Kodi 21.3 上运行，若出现 TinyPPI 启动异常，先保留完整 `kodi.log` 与 `dune-selftest` 输出，不要删除 `addon_data` 配置；可临时通过回退提交恢复 2.7.6。
- v2 迁移会一次性重新开启 dashboard（覆盖旧 v1 下关闭状态），之后尊重用户关闭；若不希望开启，只需在首次进入 v2 后手动关闭并重启确认。
