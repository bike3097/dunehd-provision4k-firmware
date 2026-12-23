# R228：beta82 / dune-selftest v5.4 真机日志复查与界面收尾

> 注：beta83 未构建，R228 已并入 beta84；后续 R229 TinyPPI 8099 修复与交接见 `docs/fix/R229_tinyppi_8099_dashboard.md`、`docs/wb-followup-R229.md`。

日期：2026-12-23
输入：`dune-logs-v5.4-20261223_185349.tar.gz`（全新刷机 `1.0.1R1beta82`，仅 Emby，无 SMB/USB 片源；v5.4 报告 `PASS=144 WARN=1 FAIL=0`）与 12-22 22:11 四张照片。
目标版本：`1.0.1R1beta83`（待 WB 构建；皮肤 `2.0.0~rc168`、`dune-features 1.0.3`、`dune-selftest v5.5`）。

## 一、日志结论与修复

| 编号 | 日志证据 | 根因 | 修复 |
|---|---|---|---|
| 1 | `kodi.log` 播放 ISO/MKV 每 ~10s：`[script.dune-control/memory] rpc Player.GetItem failed: Invalid params.` | 播放记忆请求 `movieid` 属性不在 `Player.GetItem` 的 `List.Fields.All` 合法字段表 | `service.py` 删除 `movieid`，继续用顶层 `item.id` 兜底；`player_memory.py` 已支持 `item.get(f"{item_type}id") or item.get("id")` |
| 2 | 播放 4K MKV：`CCurlFile::Open - <http://192.168.1.9:5211/api/strm/play/.../n/> Failed with code 404`、`GetDirectory - Unable to get http directory` | `CVideoPlayer::OpenInputStream` 对外部字幕做父目录扫描，FastVFS HTTP(S) 直读地址（LitePan STRM `/api/strm/play/.../n/`）不支持目录列表 | 补丁 `kodi-110-r215-emby-fastvfs-playback.patch` 在 `OpenInputStream` 对 FastVFS 命中 HTTP(S) 跳过 `CUtil::ScanForExternalSubtitles`，与 Emby/active-area 跳过口径一致，保留 Emby 项内字幕属性 |
| 3 | 向导完成时 `installaddon called with invalid number of parameters (should be: 1, is 0)` | CoreELEC-settings `oeWindows.py` 无条件执行 `InstallAddon(lang_new)` / `SetGUILanguage(lang_str)`，用户保持默认语言时两参数均为空 | 新增 `CoreELEC-settings/scripts/patch-r228-wizard-installaddon.py`，仅 `lang_new`/`lang_str` 非空时调用；构建期幂等打补丁 |
| 4 | `journalctl`：`event0/1/2/3/5: Process '/usr/bin/evrepeat -d 500 ...' failed with exit code 1` | evrepeat 对无 EV_REP 设备 EVIOCGREP/EVIOCSREP 返回 `ENOSYS`；udev 规则又对所有 `event*` 执行 | C 补丁对 `EINVAL/ENOTTY/ENOSYS` 静默退出；`70-input-repeat.rules` 新增 `ATTRS{capabilities/ev}!="*[13579bdf]?????"`，只对 capabilities/ev 第 20 位（EV_REP）为 1 的设备执行 |
| 5 | v5.4 唯一 WARN：`验收1 FilteredMovies 版本 :: 系统预装 未知（期望 1.6.7+）` | 系统 `addon.xml` 的 `<addon id=...` 与 `version=...` 分行，单行 `sed` 解析为空 | selftest v5.5 用 `tr '\n' ' '` 合并换行后解析；新增 20j-1 回归 |
| 6 | 12-22 照片：插件信息页简介末行被裁、OSD「更多」第 9 行 TinyPPI 被面板下沿裁 | 简介框高 390≈7 行不足 8 行；OSD 面板高度依赖的 TinyPPI 判定在服务刚启动/属性缺失时缺兜底 | `DialogAddonInfo.xml` 简介框 420、截图面板下移 684/缩至 120；TinyPPI 服务启动写 `Window(home)` 的 `TinyPPI.Service=1` 属性（补丁 0005） |
| 7 | 12-22 照片：TinyPPI 设置页底部说明「的浏览器都会被登出。」下半截被裁（**昨天照片里仍复现的一项**） | `DialogAddonSettings.xml` 对话框高 900、底部 textbox 高仅 64，`Small` 字体+autoscroll 下末行被裁 | 对话框 900→960，底部说明框 64→128；皮肤 `rc168` 同步说明 |
| 8 | 12-22 照片：`device-guard.sh: line 95: /flash/device-guard/allowlist.json: No such file or directory` | 该照片脚本为 pre-R216 版本：line 95 正是旧 `if ! cat > "$ALLOWLIST"`，未 remount /flash rw、未建目录 | 已在 R216 修复并进入 beta82：现脚本 line 95 为 sysroot 守卫，`do_enroll` 内 `flash_begin_rw` + `mkdir -p "$GUARD_DIR"` + 临时文件原子替换；新版 line 号已非 95，beta82 今日日志也未再出现该校验失败 |

补充排查：

- `dune-control.log` 无 ERROR/WARN/Traceback；`dmesg` 中 R219 六类 DTB 噪声 0 命中，未见 decoder timeout、旧 ISO 页缓存、`CFileCache`/`double memory cache`。
- `kodi.log` 开头 01:26:31–34 有 4 条 DNS 解析失败（TUNA addon repo 两次、`update.coreelec.org` 两次）。此时 RTC 未同步且 WiFi 尚未关联（WiFi 于 01:28:10 关联、NTP 于 01:28:14 校时，随后网络与 Emby 均正常）；属于首帧不等网络启动策略下的启动顺序噪声，不影响功能，本轮不改启动时序。
- v5.5 20j 日志回归只检查本次 `kodi.log`，不把升级前 `kodi.old.log` 中的历史错误误报为修复失败；STRM 404 匹配限定 `api/strm/play/` 路径，避免无关 404 误伤。

## 二、复测结果（开发机）

- `scripts/smoke-test-dune`：**PASS=334 FAIL=0 SKIP=113**（新增 R228 门禁与正/负 mock，含 v5.5 20j、插件设置页布局、旧 `kodi.old.log` 不误报断言）。
- `scripts/lint.sh -v`：**FAIL=0 SKIP=1**（Python py_compile/pyflakes/flake8/pylint/black/mypy、Shell bash -n/dash -n/shellcheck、C cppcheck/clang-tidy/ASan+UBSan、kdk 全过；仅缺 aarch64 交叉工具链 SKIP）。
- `scripts/verify-kdk --strict`：**errors=0 warnings=0**。
- `scripts/audit-extra-scope.sh`：**FAIL=0 SKIP=3**（python-ruff-FE9 / xml-scope / dtb-consistency 全 PASS；SKIP 为本机缺 filteredmovies 上游包、ant、aarch64 工具链）。
- `scripts/ci-local.sh`：**FAIL=0 SKIP=7**（lint/aipq-bench/skin-audit/smoke PASS；其余本机缺 Kodi 基线/交叉工具链等 SKIP）。
- Kodi 补丁：在 pre-R215 基线树 `git apply --check` **RC=0**（全补丁可无冲突应用）。
- CoreELEC-settings 补丁：在真实上游 `oeWindows.py` 应用成功并 `py_compile` 通过；smoke 幂等两遍应用通过。
- TinyPPI 补丁：0001–0005 在真实上游源码 `--fuzz=0` 全部应用成功，`monitor.py` `py_compile` 通过。

## 三、未在本机闭环

- Kodi/CoreELEC/TinyPPI/evrepeat/皮肤的完整交叉编译与镜像打包需 WB 构建机执行，见 `docs/wb-followup-R228.md`。
- beta83 真机复测：播放 ISO/MKV 验证日志无 GetItem/STRM 404、向导无 installaddon、journal 无 evrepeat failed、插件设置页底部说明/插件信息简介/OSD 更多 9 行完整，并运行 dune-selftest v5.5 核验 20j 全 PASS。
