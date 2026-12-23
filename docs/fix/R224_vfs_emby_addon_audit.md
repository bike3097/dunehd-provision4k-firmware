# R224 自研插件、内置原生 FastVFS/Emby 与其他上游改动审计

日期：2026-12-23  
目标版本：`1.0.1R1beta82`（随 beta82 构建，不新增单独固件版本）  
范围：自研 Kodi 插件 `script.dune-control`、`dune-features` 系统脚本、`plugin.video.filteredmovies`（上游 1.6.7 + 0001–0008）、内置 FastVFS（补丁 101.50/109/113）、内置 Emby（补丁 102/106/107/110）、其他自研补丁 103/104/105/108/111 与 `kodi-dovi-cmv40-compat`，以及 `CoreELEC-settings`、中文语言包等上游修改。

## 一、审计结果

| 项 | 结果 |
|---|---|
| `script.dune-control` | `addon.xml` 与 `package.mk` 均为 `1.0.15`；212 条中英字符串与代码引用一一对应，无缺失/无未引用 ID；全部 Python 模块均被 `default.py` / `service.py` 调用；systemd 单元与安装清单一致；未发现旧版包装函数残留。 |
| `dune-features` | 12 个脚本均有实际调用；所有 systemd 单元与 udev 规则已打包。发现缺口：旧 `plugin.video.emby`、`plugin.video.emby.vfs`、`vfs.stream.fast`、`script.dune-settings`、`script.dune-features` 及系统预装 addon 的用户目录旧副本没有开机清理逻辑，已在本轮补齐。 |
| `plugin.video.filteredmovies` | 8 个补丁均在 `package.mk` 安装流程中依次应用；T9 旧检索入口已由 0002 删除；`filteredmovies-stale-cleanup` 只删旧版用户目录/旧包缓存/旧备份，保留系统 1.6.7 与用户配置。 |
| 内置 FastVFS / 重复缓存 | 最终补丁树经 113 后不含 `CBlurayIsoCache`、`blurayisocache` 配置与 `IsFastVFS()` 死判据；`dune-selftest` 已识别新日志 `ISO direct stream mode without separate ISO cache`；仅历史补丁 109/110/112 与历史发布说明保留追溯文本。 |
| 内置原生 Emby | 设置键统一为 `emby.server/username/password/login/sync/serverscan/logout`，无旧插件键冲突；`emby_rules.py` 与补丁 107 的 C++ 判定优先级和字段一致；旧 Python 插件源码目录与旧包缓存现由 R224 脚本启动前清理。 |
| 其他自研补丁与上游修改 | `CoreELEC-settings` 目录内 8 个 patch/注入脚本均被 `package.mk` 调用，无孤立脚本；`kodi-language-zh_cn` 额外翻译、`kodi-fs-maintain`、`kodi-config` 调用链完整；补丁序列与补丁 113 引用一致，无活跃源码残留旧缓存类名。 |
| 文档 / 版本说明 | 发现 README 过期：`dune-control 1.0.14`、FilteredMovies `+0007`、补丁表只写到 109、验证基线停在 `PASS=319`、最新文档停在 R222；已全部修正。beta82 发布说明“既有十个补丁”误写已改为“既有十二个补丁”。 |

## 二、本轮修复

1. 新增 `packages/addons/script/dune-features/scripts/legacy-addons-stale-cleanup`，由 `kodi-config` 在 Kodi 启动前调用：
   - 旧能力替代类：`plugin.video.emby`、`plugin.video.emby.vfs`、`vfs.stream.fast`、`script.dune-settings`、`script.dune-features` 用户目录直接物理删除（符号链接跳过）。
   - 系统预装类：`script.dune-control`、`script.tinyppi`、`script.module.sidedata`、`skin.bluray`，仅系统版本 ≥ 用户目录版本时删除旧副本；用户版本更高时保留并记日志。版本比较兼容 `~rcNNN` 后缀。
   - 清理上述 ID 的旧包缓存与 `addons-backup-stale/<id>-*` 备份残留；`userdata/addon_data` 用户配置全部保留。
   - 日志：`/storage/.kodi/temp/legacy-addons-cleanup.log`（256KB 轮转 `.old`），异常吞掉不阻塞 Kodi 启动。
   - `dune-features` 包版本由 `1.0.0` 升至 `1.0.1`。
2. 新增 R224 冒烟门禁：验证旧目录删除、用户新版保留、符号链接跳过、旧包缓存/CDN 备份清理、`addon_data` 保留与 `kodi-config` 调用。
3. 修正 README 与 beta82 发布说明中的过时版本/补丁序列/文档指针。
4. 保留 `filteredmovies-stale-cleanup` 原逻辑不变，避免与新脚本重复处理同一 addon。

## 三、验证

- `smoke-test-dune`：含 `R224 legacy addon cleanup assertions OK`，开发机 `PASS=330 FAIL=0 SKIP=113`（`smoke-r224.log`）。
- `lint.sh -v`（shellcheck 覆盖新脚本）、`verify-kdk --strict`、`audit-extra-scope.sh` 可运行子项复测；缺少 ruff/dtb 工具时对应项按既有 SKIP 记录。
- 未验证项：无真机环境，未执行升级后真实 `/storage/.kodi/addons` 清理与重启验收；需 WB 构建 beta82 后在装有旧 Emby/FastVFS 插件的设备上检查 `legacy-addons-cleanup.log` 与 Kodi 启动日志无旧插件并存告警。

## 四、回滚

- 若需保留用户目录旧副本用于排查，可移除 `kodi-config` 中对 `/usr/lib/coreelec/legacy-addons-stale-cleanup` 的调用并重编；脚本本身只读系统版本、不修改系统 addon 与用户 `addon_data`。
