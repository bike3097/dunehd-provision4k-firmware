# R205 设置直播电视分类 + 底部导航槽位选择面板 修复报告

> **更新（R206 / rc162 / dune-control 1.0.12）**：设置 → 系统新增「备份与恢复」入口；`script.dune-control` 升至 `1.0.12`，新增 `settings_backup.py` 与 `dune-settings-restore.service`（Kodi 启动前应用 pending 恢复），皮肤升至 `2.0.0~rc162`。构建/回执请以 `docs/fix/R206_settings_backup_restore.md` 与 `docs/wb-followup-R206.md` 为准。

日期：2026-12-22  
源码提交：`4c2746cb6f`（R205 源码；docs 提交在其后）  
目标版本：固件 `1.0.1R1beta72`、皮肤 `2.0.0~rc161`、dune-control `1.0.11`、插件 `plugin.video.filteredmovies 1.6.7`（不变）、dune-selftest `v5.2`  
关联：`docs/fix/R203_concert_musicvideo.md`、`docs/fix/R204_tv_live_entry.md`、`docs/wb-followup-R204.md`、`docs/wb-followup-R205.md`

## 一、结论

按上一轮建议落实两项 P0 体验短板：

| # | 项目 | 实现结果 |
|---|---|---|
| 1 | 设置页新增「直播电视」分类 | `Settings.xml` 左列从 6 分类扩为 7 分类（新增按钮 id 26 / `settings.cat=live`，右列列表 id 56），右列提供 8 个直达入口：打开电视直播（`TVChannels`）、IPTV 源设置（`pvr.iptvsimple`，插件未启用回退 `AddonBrowser`）、直播电视设置（`PvrSettings`）、频道管理（`PVRChannelManager`）、频道分组（`PVRGroupManager`）、电视节目单（`TVGuide`）、录制列表（`TVRecordings`）、定时录制（`TVTIMERS`）。左列 7 项压缩为 78px 高度并保持双主题、焦点竖条、OK/右键联动、底部返回条件链全部完整 |
| 2 | 底部导航槽位改为原生选择面板 | 皮肤设置 7 个槽位（30–36）点击优先执行 `RunScript(script.dune-control,slot,N)`；`script.dune-control` 1.0.11 新增 `slot` 命令，用 Kodi 原生 `Dialog().select()` 列出 10 项（影片/连续剧/音乐/电视直播/视频/图片/网络/设置/收藏/留空），自动预选并标注当前项；选中后直接 `Skin.SetString(home.slotN,<值>)`，取消不改原值。**dune-control 未启用时保留原点击循环兜底**，不会死键 |

附带文案：设置「直播电视」分类复用 `#31852` 中文「电视直播」；新增皮肤字符串 `#31622–#31629`（中英）与 dune-control 字符串 `#30640–#30650`（中英）。`#31852` 同时用于主界面按钮与设置分类，保持命名统一。

## 二、改动明细

### 皮肤 `skin.bluray`（`2.0.0~rc160` → `2.0.0~rc161`）

- `packages/mediacenter/kodi-theme-bluray/files/1080p/Settings.xml`
  - 新增左列分类按钮 `id=26`（`$LOCALIZE[31852]`，`onfocus/onclick` 写 `settings.cat=live`），按视觉顺序插在「系统」(23) 与「关于」(24) 之间；7 个分类按钮统一为 y=184/270/356/442/528/614/700、高 78，焦点竖条同坐标同高；上下循环 `20→21→22→23→26→24→25→20`。
  - 每个分类按钮的 `onright` 生成 6 条互斥分类定向 + 1 条当前列兜底（共 7 条），底部返回 `9990` 的 `onup` 增加 `live→26` 条件。
  - 新增右列 `list id=56`（`visible: settings.cat == live`），控件契约与 50–55 一致（`SettingOptionItem` / `SettingOptionItemFocusedR col=56`）。
  - IPTV 源设置条目条件互补：`System.AddonIsEnabled(pvr.iptvsimple)` → `Addon.OpenSettings(pvr.iptvsimple)`；否则 → `ActivateWindow(AddonBrowser)`，避免插件未启用时确认键无反应。
  - 更新文件头注释为 7 分类/7 列。
- `packages/mediacenter/kodi-theme-bluray/files/1080p/SkinSettings.xml`
  - 7 个槽位按钮（30–36）在 label 后新增：`<onclick condition="System.AddonIsEnabled(script.dune-control)">RunScript(script.dune-control,slot,N)</onclick>`。
  - 原 10 步循环及未知值兜底全部保留，但条件统一加前缀 `!System.AddonIsEnabled(script.dune-control) + `，确保插件启用时不会在脚本执行后二次推进槽位。
  - 更新底部导航配置注释（原生选择面板 + 循环兜底）。
- `packages/mediacenter/kodi-theme-bluray/files/language/resource.language.zh_cn/strings.po` 与 `en_gb/strings.po`
  - 新增 `#31622 IPTV 源设置 / IPTV source settings`、`#31623 直播电视设置 / Live TV settings`、`#31624 频道管理 / Channel manager`、`#31625 频道分组 / Channel groups`、`#31626 电视节目单 / TV guide`、`#31627 录制列表 / Recordings`、`#31628 定时录制 / Timers`、`#31629 打开电视直播 / Open Live TV`。
- `files/addon.xml`、`files/changelog.txt`、`package.mk`：皮肤版本升 `2.0.0~rc161`；news 顶部新增 rc161 条目（总长 1436 字符 ≤1500）；changelog 顶部新增 rc161 说明。

### 插件 `script.dune-control`（`1.0.10` → `1.0.11`）

- `packages/addons/script/dune-control/default.py`
  - 新增 `SLOT_COMMAND = "slot"`、`SLOT_OPTIONS`（10 项：movies/tvshows/music/tv/video/pictures/network/settings/favorites/none，对应 `#30641–#30650`）。
  - 新增 `_slot_current_index(slot)`：用 `xbmc.getCondVisibility("String.IsEqual(Skin.String(home.slotN),<value>)")` 查找当前值；`handle_slot_command(args)` 校验槽位 1–7（非法参数记录 WARN 返回 False），弹 `xbmcgui.Dialog().select(heading, items, preselect=current)`，当前项标签追加 `#30005`「（当前）」；选中执行 `xbmc.executebuiltin("Skin.SetString(home.slotN,<value>)")`，取消(-1)不写入；记录 `SLOT` 日志（slot / selected / prev）。
  - `main()` 在播放/收藏命令之前分发 `slot` 命令，不弹主菜单。
- `resources/language/resource.language.zh_cn/strings.po`、`en_gb/strings.po`：新增 `#30640` 标题（底部导航入口）与 `#30641–#30650` 10 个入口名称。
- `addon.xml`、`package.mk`：版本升 `1.0.11`，双语 changelog 顶部补 1.0.11 说明（未改安装文件清单，仍为 `addon.xml/default.py/dune_menu_log.py/resources`）。

### 门禁与发布说明

- `scripts/smoke-test-dune`
  - 版本期望/负向夹具：皮肤 `2.0.0~rc161`，dune-control `1.0.11`（含 R156/29g-6 mock 与 selftest 负向 sed）。
  - 设置页联动/焦点/确认/返回断言由 6 分类升级为 7 分类：`L_N/R_N=7`、列表 50–56、左按钮 20–26、每按钮 `onright ≥7`、常驻标记 ≥14、`Action(Right)` ≥7、返回条件 ≥7。
  - 新增 30o 回归：检查设置 `live` 分类/列表 56 的 8 个入口、IPTV 源设置条件互补；7 个槽位均含 `slot N` 调用与 `!System.AddonIsEnabled` 兜底；皮肤与 dune-control 双语字符串齐备；Python mock 验证选择电视直播写入 `home.slot3=tv`、当前项预选/标记、取消不写、非法槽位被忽略。
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`：标题版本更新为皮肤 rc161 / dune-control 1.0.11；周期 R192–R205；新增 R205 说明；WB 清单补 `docs/wb-followup-R205.md`；重编与真机确认项更新。
- `docs/fix/R204_tv_live_entry.md`、`docs/wb-followup-R204.md`：顶部加 R205 取代说明。
- 新增文档：`docs/fix/R205_live_tv_settings_slot_picker.md`、`docs/wb-followup-R205.md`。

## 三、本机门禁结果（提交前实际复跑）

| 门禁 | 结果 |
|---|---|
| XML 解析 | PASS：`Settings.xml`、`SkinSettings.xml`、皮肤 `addon.xml`、dune-control `addon.xml` 全部良构 |
| 左右分类联动静态校验 | PASS：left/right 均为 7，集合一致（about/emby/live/look/net/play/sys）；7 个左按钮各 7 条 `onright`（6 条件 + 1 兜底）且均带 `Action(Right)` |
| `bash scripts/smoke-test-dune` | PASS=313 FAIL=0 SKIP=113（含 30o R205 断言与 Python slot mock；镜像级/源码包判据因无产物/未传 tarball SKIP） |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1（Python 35 文件 py_compile/pyflakes/flake8/pylint/black/mypy；Shell；C；kdk 全过；aarch64 交叉 ASan 未装 SKIP） |
| `bash scripts/verify-kdk --strict` | PASS：errors=0 warnings=0 muted=0 |
| `python3 scripts/verify-skin-clean.py` | PASS（include 56、variable 无死项、media 111、透明误用 0、版本一致） |
| `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过：xml 81 / info 129 / var 92 / include 547 / texture 468 / po 271 / localize 342（94 条已人工确认提示）/ version 1 / focus 203 |
| PO 格式校验 | PASS：皮肤与 dune-control 四个 `.po` 均通过 `msgfmt --check`，ID 无重复（皮肤 271、dune-control 80） |

## 四、文件清单

- `packages/mediacenter/kodi-theme-bluray/files/1080p/Settings.xml`
- `packages/mediacenter/kodi-theme-bluray/files/1080p/SkinSettings.xml`
- `packages/mediacenter/kodi-theme-bluray/files/language/resource.language.zh_cn/strings.po`
- `packages/mediacenter/kodi-theme-bluray/files/language/resource.language.en_gb/strings.po`
- `packages/mediacenter/kodi-theme-bluray/files/addon.xml`
- `packages/mediacenter/kodi-theme-bluray/files/changelog.txt`
- `packages/mediacenter/kodi-theme-bluray/package.mk`
- `packages/addons/script/dune-control/default.py`
- `packages/addons/script/dune-control/addon.xml`
- `packages/addons/script/dune-control/package.mk`
- `packages/addons/script/dune-control/resources/language/resource.language.zh_cn/strings.po`
- `packages/addons/script/dune-control/resources/language/resource.language.en_gb/strings.po`
- `scripts/smoke-test-dune`
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`
- `docs/fix/R204_tv_live_entry.md`、`docs/wb-followup-R204.md`（仅加取代说明）
- 文档：`docs/fix/R205_live_tv_settings_slot_picker.md`、`docs/wb-followup-R205.md`

## 五、仍需 WB / 真机闭环

1. WB 拉取最新 HEAD（含 `4c2746cb6f`），确认 Kodi 106 补丁仍按序应用（R205 不改 Kodi/插件 `filteredmovies`）；**clean 重编 `skin.bluray` rc161 与 `script.dune-control` 1.0.11** 并重打 beta72（此前按 R204/rc160/1.0.10 打的包必须重做）。
2. 构建树校验 rc161 / 1.0.11 / `slot,1..7` / `live` 列表与 8 个 PVR 入口 / 新字符串；详见 `docs/wb-followup-R205.md`。
3. 真机验证：
   - 设置 → 外观 → 皮肤设置 → 底部导航：点击任一槽位弹出原生选择框（10 项、当前项带「（当前）」并预选），选「电视直播」后设置标签立即更新；取消不改值；连续点击无异常。
   - 设置 → 直播电视：8 个入口可逐项打开；`pvr.iptvsimple` 启用时「IPTV 源设置」进入插件设置；禁用时进入插件浏览器；PVR 未配置/未启用时相关窗口不崩溃、有合理空态。
   - 主页「电视直播」按钮可进 IPTV 频道列表并播放；临时禁用 `script.dune-control` 后槽位仍可通过原循环逻辑切换（兜底回归）。
4. 限制：本机无 CoreELEC 交叉工具链、无 Kodi 正式构建树/真机；**未验证真机 `Dialog().select()` 外观、`Addon.OpenSettings(pvr.iptvsimple)`、PVR 窗口别名打开行为与遥控焦点**；窗口别名已对照 Kodi Omega `WindowTranslator.cpp`（`pvrsettings`/`tvchannels`/`tvguide`/`tvrecordings`/`tvtimers`/`pvrchannelmanager`/`pvrgroupmanager` 均在映射表），需 WB/真机确认。若 `PVRChannelManager` / `PVRGroupManager` 在真机无法由 `ActivateWindow` 打开，可改走 PvrSettings 内对应按钮并回传日志。