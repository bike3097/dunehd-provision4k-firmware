# R228 交接单：beta83 构建与 beta82 v5.4 日志缺陷/界面收尾复测

> 注：beta83 未构建，R228 已并入 beta84；后续 R229 TinyPPI 8099 修复与交接见 `docs/fix/R229_tinyppi_8099_dashboard.md`、`docs/wb-followup-R229.md`。

目标版本：`1.0.1R1beta83`（`options` 已递增；皮肤 `2.0.0~rc168`，`dune-features 1.0.3`，`dune-selftest v5.5`，`dune-control 1.0.15`）
开发侧报告：`docs/fix/R228_beta82_v54_log_and_ui_fix.md`
基线：`4da380d92f`（R227 selftest v5.4）

## 一、WB 构建需要执行

1. 拉取 `coreelec-21-cpm` 最新提交，确认 `options` 的 `DUNE_RELEASE_TAG="1.0.1R1beta83"`，`release-notes-1.0.1R1beta83` 存在。
2. 下列包必须重编/重装（不要复用旧 stamp）：
   - **Kodi**：补丁 `kodi-110-r215-emby-fastvfs-playback.patch` 更新（新增 `filesystem/FastCurlFile.h` include 与 `OpenInputStream` FastVFS HTTP(S) 外部字幕扫描跳过）。删除旧 Kodi 解压/编译目录与 `image/.stamps/kodi`，按 `101.50 → 102 → … → 113 → dovi` 顺序 `patch -p1 --fuzz=0 --batch` 干净重编，确认无 `.rej/.orig`。
   - **CoreELEC-settings**：`package.mk` 增加构建期执行 `scripts/patch-r228-wizard-installaddon.py` 补丁；构建日志应出现 `R228: wizard InstallAddon guard applied`，安装后 `oeWindows.py` 仅在 `lang_new`/`lang_str` 非空时调用 `InstallAddon`/`SetGUILanguage`。
   - **TinyPPI**：新增 `0005-publish-tinyppi-service-property.patch`，`monitor.py` 启动设置并退出清理 `TinyPPI.Service` 属性。
   - **evrepeat**：更新补丁（ENOSYS 静默）与 `70-input-repeat.rules`（仅 EV_REP 设备执行），重装 `/usr/bin/evrepeat` 与 udev 规则后执行 `udevadm control --reload-rules`。
   - **skin.bluray**：`files/addon.xml`/`changelog.txt`/`package.mk` 为 `2.0.0~rc168`（插件信息 420/120 + 插件设置页 960/128）。
   - **dune-features**：`1.0.3`，含 `dune-selftest.sh` v5.5。
3. 构建后门禁（仓库根目录）：
   - `./scripts/lint.sh -v`、`./scripts/verify-kdk --strict`、`./scripts/smoke-test-dune`（有镜像时要求 FAIL=0；开发机基线 `PASS=334 FAIL=0 SKIP=113`，SKIP 为无构建产物镜像级判据）、`./scripts/ci-local.sh`、`./scripts/audit-extra-scope.sh`（期望 FAIL=0）。
   - Kodi 补丁须在干净基线 0 fuzz 应用；`tools/emby-r146/compile_check_all.sh` 在 WB 环境真实 PASS。
4. 安装树核对：
   - `skin.bluray` 2.0.0~rc168；`script.dune-control` 1.0.15；`dune-features` 1.0.3；`/usr/lib/coreelec/dune-selftest.sh` 版本 5.5；`script.tinyppi/resources/lib/service/monitor.py` 含 `TinyPPI.Service`；`70-input-repeat.rules` 含 `ATTRS{capabilities/ev}!="*[13579bdf]?????"`。
   - `CoreELEC-settings` 的 `oeWindows.py` 含 `R228_WIZARD_INSTALLADDON_FIX`；`/usr/bin/evrepeat` 已更新。
5. 产出镜像与 SHA256 后回填本节。

## 二、beta83 真机复测（Dune HD Pro Vision 4K，全新刷机，仅 Emby）

| 项 | 操作 | 通过标准 |
|---|---|---|
| 播放记忆 RPC | 播放 4K MKV 与 ISO 各 2–3 分钟，抓 `kodi.log` | 无 `[script.dune-control/memory] rpc Player.GetItem failed: Invalid params.` |
| FastVFS HTTP 字幕 404 | 播放 LitePan STRM 代理的 4K MKV（`/api/strm/play/.../n/`） | 无 `.../n/> Failed with code 404` / `GetDirectory - Unable to get http directory`；字幕/音轨仍可选 |
| 向导 InstallAddon | 全新刷机走开机向导，保持简体中文默认语言完成 | `kodi.log` 无 `installaddon called with invalid number of parameters` |
| evrepeat | 冷启动后 `journalctl -b \| grep evrepeat` | 无 `evrepeat ... failed with exit code 1`；遥控长按重复正常 |
| 插件设置页（昨天照片项） | 设置 → 插件 → TinyPPI → 设置，焦点移到“生成新令牌”等长说明项 | 底部说明文字（如“的浏览器都会被登出。”）整行完整显示，不被裁 |
| 插件信息页 | DuneHD Enhancements → 信息 | 简介末行完整，截图/按钮不重叠 |
| OSD「更多」 | 播放电影按 OK → 更多 | 9 行含 TinyPPI 完整显示，最后一行不被面板裁切 |
| device-guard（若测） | 设置 → DuneHD 增强 → 注册本机 | 成功；`/flash/device-guard/allowlist.json` 存在且 `/flash` 仍为 ro；脚本行号/内容应为 R216+（不再出现旧 line 95 报错） |
| 自检 v5.5 | `sh /usr/lib/coreelec/dune-selftest.sh` | `FAIL=0`；验收1 FilteredMovies 版本为 1.6.7+（不再 WARN 未知）；20j 全 PASS；无 `kodi.old.log` 历史误报 |

## 三、已知非阻断项

- 冷启动前 ~2 分钟 WiFi 未关联时，Kodi 内置仓库与 CoreELEC Addon 更新检查会各记 2 条 DNS 解析失败；为保留首帧不等网络启动策略，本轮不改启动时序，联网后功能正常。
- DuneRemote APK 不在本仓库处理，按既有流程由用户自行发布。
