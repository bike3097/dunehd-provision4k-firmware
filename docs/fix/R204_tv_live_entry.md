# R204 电视直播入口 + 撤销音乐页音乐会入口 修复报告

> **更新（R205 / rc161 / dune-control 1.0.11）**：设置已新增「直播电视」分类；底部导航槽位由点击循环升级为原生选择面板（`script.dune-control slot N`，插件未启用保留循环兜底）。皮肤版本为 `2.0.0~rc161`、dune-control 为 `1.0.11`，构建/验收请以 `docs/fix/R205_live_tv_settings_slot_picker.md` 与 `docs/wb-followup-R205.md` 为准。

日期：2026-12-22  
源码提交：`b7ddcee7be`（R204 源码；docs 提交在其后）  
目标版本：固件 `1.0.1R1beta72`、皮肤 `2.0.0~rc160`、插件 `plugin.video.filteredmovies 1.6.7`（不变）、dune-control `1.0.10`、dune-selftest `v5.2`  
关联：`docs/fix/R203_concert_musicvideo.md`、`docs/wb-followup-R203.md`、`docs/wb-followup-R204.md`

## 一、结论

用户反馈两点：

1. R203 在音乐页新增的「音乐会」侧栏入口没必要（用户通过皮肤设置替换底部导航入口即可）；
2. 底部导航需要可用的「电视直播（IPTV）」入口，否则无法进入 IPTV 直播。

本轮处理：

| # | 事项 | 处理结果 |
|---|---|---|
| 1 | 撤销 R203 的「音乐会」侧栏入口 | 删除 `MyMusicNav.xml` 中 `#31621` 入口项与「流派」后的音乐视频跳转；删除中/英文 `#31621` 字符串（`skin_audit` 无未使用字符串）；**保留 Kodi 106 补丁**，Emby 音乐会/演唱会仍写入音乐视频库、不再出现在「连续剧」 |
| 2 | 完善「电视直播」入口 | 底部导航 7 个槽位原本已支持 `tv`（`ActivateWindow(TVChannels)`，对应 IPTV 频道列表），但原中文标签为「电视」且排在循环末尾（从「音乐」要按 5 次才到）。本轮将中文标签 `#31852` 改为「电视直播」（英文保留 `Live TV`），并把 7 个槽位的循环顺序统一调整为：影片 → 连续剧 → 音乐 → **电视直播** → 视频 → 图片 → 网络 → 设置 → 收藏 → 无。用户在皮肤设置里对「音乐」槽位（默认第 3 位）点一次即可切成「电视直播」，主界面显示「电视直播」按钮，点击进入 `TVChannels` IPTV 频道列表 |
| 3 | 版本与门禁 | 皮肤 `2.0.0~rc159` → `2.0.0~rc160`；`addon.xml` news（1324 字符 ≤ 1500）、`changelog.txt`、`package.mk`、beta72 发布说明同步；冒烟 30n 改为断言「音乐页无音乐会入口 + 电视直播槽位/标签/一键切换」，版本门禁改 rc160 |

说明：`tv` 槽位并非本轮新造功能，而是皮肤自 beta36（R99）起已内置的主页入口；本轮按用户反馈把入口名称改得更明确、顺序前移，保证在设置里从「音乐」一键替换即可看到并使用 IPTV 直播。无需修改默认 `home.slot1-7` 初始值（仍为 影片/连续剧/音乐/图片/网络/设置/收藏），不会覆盖用户已有配置。

## 二、改动明细

- `packages/mediacenter/kodi-theme-bluray/files/1080p/MyMusicNav.xml`：删除 `$LOCALIZE[31621]`「音乐会」条目。
- `packages/mediacenter/kodi-theme-bluray/files/language/resource.language.zh_cn/strings.po`：删除 `#31621`；`#31852` `msgstr "电视"` → `"电视直播"`。
- `packages/mediacenter/kodi-theme-bluray/files/language/resource.language.en_gb/strings.po`：删除 `#31621`；`#31852` 保持 `"Live TV"`。
- `packages/mediacenter/kodi-theme-bluray/files/1080p/SkinSettings.xml`：7 个槽位（控件 id 30–36）的 10 步循环动作统一改为 `movies → tvshows → music → tv → video → pictures → network → settings → favorites → none → movies`；兜底 `onclick` 保留全部 10 个合法值与默认 `tvshows`。
- `packages/mediacenter/kodi-theme-bluray/files/addon.xml`：版本 `2.0.0~rc160`；news 顶部新增 rc160 说明，rc159 说明修正为仅描述 Emby 音乐会写入 musicvideo（避免继续声称音乐页入口存在），总长 1324 字符。
- `packages/mediacenter/kodi-theme-bluray/files/changelog.txt`：顶部新增 rc160 说明（保留 rc159 历史）。
- `packages/mediacenter/kodi-theme-bluray/package.mk`：`PKG_VERSION="2.0.0~rc160"`。
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`：标题皮肤改 rc160；周期 R192–R204；R203 条目改为仅 Emby 归类；新增 R204 条目；WB 清单补 `docs/wb-followup-R204.md`；重编要求改 rc160；真机确认项补电视直播入口验收。
- `scripts/smoke-test-dune`：所有 `2.0.0~rc159` 期望/负向夹具改 `2.0.0~rc160`；30n 断言改为：Kodi 106 补丁字段存在、`MyMusicNav.xml` 不含 `31621`/`videodb://musicvideos/titles/`、中英语言包不含 `#31621`、中文 `#31852` 为「电视直播」、英文为 `Live TV`、7 槽位均含 `music → tv` 切换动作。
- `docs/fix/R203_concert_musicvideo.md`、`docs/wb-followup-R203.md`：顶部增加 R204 取代说明（皮肤部分以 R204 为准，Kodi 106 与插件 1.6.7 继续有效）。
- 文档：`docs/fix/R204_tv_live_entry.md`、`docs/wb-followup-R204.md`。

## 三、本机门禁结果（提交前实际复跑）

| 门禁 | 结果 |
|---|---|
| 改动 XML 解析 | PASS：`Home.xml`、`SkinSettings.xml`、`MyMusicNav.xml`、`addon.xml` 全部良构 |
| 槽位循环脚本校验（7 槽位逐步模拟） | PASS：每槽位 10 个选项无重复、覆盖全部 10 值、顺序为 `movies→tvshows→music→tv→video→pictures→network→settings→favorites→none→movies` |
| `bash scripts/smoke-test-dune` | PASS=312 FAIL=0 SKIP=113（含 30n R203/R204 断言、23i 主页电视入口 7 槽位/图标/双语；镜像级判据因无构建产物 SKIP） |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1（Python 35 文件 py_compile/pyflakes/flake8/pylint/black/mypy；Shell；C；kdk 全过；aarch64 交叉 ASan 未装 SKIP） |
| `bash scripts/verify-kdk --strict` | PASS：errors=0 warnings=0 muted=0 |
| `python3 scripts/verify-skin-clean.py` | PASS（include 56、variable 无死项、media 111、透明误用 0、版本一致） |
| `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过：xml 81 / info 129 / var 92 / include 545 / texture 467 / po 263 / localize 334（94 条已人工确认提示）/ version 1 / focus 201 |

## 四、文件清单

- `packages/mediacenter/kodi-theme-bluray/files/1080p/MyMusicNav.xml`
- `packages/mediacenter/kodi-theme-bluray/files/1080p/SkinSettings.xml`
- `packages/mediacenter/kodi-theme-bluray/files/language/resource.language.zh_cn/strings.po`
- `packages/mediacenter/kodi-theme-bluray/files/language/resource.language.en_gb/strings.po`
- `packages/mediacenter/kodi-theme-bluray/files/addon.xml`
- `packages/mediacenter/kodi-theme-bluray/files/changelog.txt`
- `packages/mediacenter/kodi-theme-bluray/package.mk`
- `scripts/smoke-test-dune`
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`
- `docs/fix/R203_concert_musicvideo.md`、`docs/wb-followup-R203.md`（仅加取代说明）
- 文档：`docs/fix/R204_tv_live_entry.md`、`docs/wb-followup-R204.md`

## 五、仍需 WB / 真机闭环

1. WB 拉取最新 HEAD（含 `b7ddcee7be`），确认 Kodi 补丁已按序应用到 106（`kodi-106-r203-concert-musicvideo.patch` 仅改 `EmbyLibrary.cpp`；若此前已按 R203 编译过可复用 Kodi 产物），**clean 重编 `skin.bluray` rc160** 并重新打包 beta72。
2. 构建树校验 rc160、`MyMusicNav.xml` 无 `31621`/`videodb://musicvideos/titles/`、中文 `#31852` 为「电视直播」、`SkinSettings.xml` 含 `home.slotN,music)→tv` 切换动作、`addon.xml` 版本 rc160。
3. 真机：设置 → 外观 → 皮肤设置 → 底部导航，确认「音乐」槽位按一次变成「电视直播」并写入对应 `home.slotN=tv`；返回主界面看到「电视直播」按钮，点击打开 IPTV 频道列表并可播放；确认 7 个槽位循环顺序与标签正常、旧配置未被重置。
4. 真机回归：Emby 音乐会/演唱会仍不出现在「连续剧」；音乐页不再有「音乐会」侧栏项（原侧栏只保留 歌手/专辑/歌曲/流派/最近添加）；普通电视剧、音乐、视频入口不受影响。
5. 限制：本机无 CoreELEC 交叉工具链、无正式 Kodi 构建树/真机；本轮只改皮肤 XML/字符串/门禁与发布说明，未编译固件、未做真机视觉与遥控验证。