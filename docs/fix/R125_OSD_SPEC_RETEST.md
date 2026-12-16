# R125 播放页规格 v2.1 复测与真机脚本检测

来源：<https://chat.deepseek.com/share/b74h1rijwidrr4h9ar>
《OPPO UDP-203 播放页 OSD 与 TinyPPI 插件修改规格文档（v2.1）》
基线：`coreelec-21-cpm` @ `d570d82f8c`（R124），本轮版本：`skin.bluray 2.0.0~rc131` / `script.dune-control 1.0.4` / `dune-selftest.sh v4.1`。

## 一、规格逐项复测

- [x] 选中态白色细框：`OSDIconButton` 焦点纹理改为 `focus_thin.png`（64×64 单像素白描边、透明底，无染色），缩放到 120×104 槽位约 1.6~1.9px，接近 1.5px 规格。
- [x] 底栏 6 图标（连续剧）：上一集 / 播放暂停 / 下一集 / 字幕 / **选集** / 更多；槽 5 按片源动态切换：连续剧=选集（`script.dune-control episodes`，本地剧集库弹原生选择列表，选中直接 `Player.Open`），电影=音轨（filteredmovies/原生双路径互斥），音轨在连续剧下仍可从「更多」浮层进入。
- [x] 返回键分层（L1/L2/L3）：`VideoOSD` keymap 覆盖 `<back>` → `RunScript(script.dune-control,osdback)`；焦点在更多/画质二级浮层时只把焦点移回主栏（收浮层、不关 OSD、不停播）；焦点在主栏时 `Dialog.Close(all,true)` 关 OSD；纯净全屏再由 `FullscreenVideo` keymap → `back` 停播回电影库/连续剧库。
- [x] L0 模态弹窗：系统原生对话框优先吃返回键，关闭后回到下层，不触发停播。
- [x] L3 返回目标：按更早的用户明确要求回到「电影页 / 连续剧页」（`videodb://movies/titles/`、`videodb://tvshows/titles/`），而不是规格里的 115 插件详情页；主页起播用 `ActivateWindow(...,return)` 保栈，其余用 `ReplaceWindow`。
- [x] 连续剧切集：上一集/下一集按本地剧集库 `(season, episode)` 排序定位，首集/末集/非剧集/失败均有双语提示，不依赖自动连播播放列表。
- [ ] 字幕避让（OSD 呼出上移 48px/8%）：Kodi 21.3 字幕层由播放器 OverlayRenderer 直接绘制，皮肤 XML 无法位移；需改 Kodi core，本轮不伪称已实现。
- [ ] 顶部信息轻量条 5 秒淡出：现有为「信息」键触发的 `DialogFullScreenInfo`，未改为常驻自动淡出条（避免破坏现有信息页布局）。
- [ ] 防烧屏 2px 微移 / 暂停 5 分钟降亮度：未实现，需 core/窗口定时动画支持。
- [ ] 模式自动识别文件名兜底：当前依赖 Kodi `VideoPlayer.Content(episodes/movies)`（媒体库/插件应正确打标）；纯文件名正则兜底未做。
- [ ] 长按功能、选集抽屉独立窗口、片头/片尾跳过、片尾 15 秒倒计时、断点续播复合 key、TinyPPI JSON 配置：本轮未实现（后续候选池保留）。
- [ ] BD-J L4 返回：当前仍走 `back` 停播；未按 BD-J/原盘菜单做单独分支，待真机原盘验证后再定。
- [ ] 底栏图标映射差异：电影仍保留上一轮确定的国内习惯「快退/播放/快进/字幕/音轨/更多」；未改成规格的「主页/退出·播放·书签·音轨·字幕·星号」。
- [x] 原焦点底块/主题色/其他页面联动未被改坏：`lint.sh`、kdk、skin_audit 全通过。

## 二、真机脚本 `dune-selftest.sh` 检测

- [x] 语法：`sh -n`、`bash -n` 通过；`shellcheck -s bash -S warning` 0 告警。
- [x] 修复安全漏洞：`--out` 原先只校验 `/storage` `/tmp` `/flash` 前缀，`/tmp/../etc/xxx` 可目录穿越；新增拒绝 `.`、`..`、重复斜杠路径段，并加冒烟回归（退出码 2 且不落盘）。
- [x] 修复缺失文件 stderr 噪音：`< file 2>/dev/null` 改为 `2>/dev/null < file`，mock 根无 device-tree/cmdline/asound 时不再向终端喷 `cannot open`。
- [x] 新增 20c 真机核验：检查 `zz-bluray-playback.xml` 的 back/osdback/next 映射、`VideoOSD.xml` 的 prev/next/episodes 入口、`dune-control` 的 `_playback_osd_back`/`_playback_episodes`/`GetEpisodes`，以及 `Includes.xml` 的 `focus_thin.png`。
- [x] 版本升到 4.1；`--sysroot` mock 实测 0 FAIL，20c 在含新皮肤/插件的 mock 根下 4 项全 PASS。

## 三、验证结果

- [x] `bash scripts/lint.sh`：FAIL=0（Python/Shell/C 全通过；kdk errors=0 warnings=0）。
- [x] `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray`：全部通过（xml/info/var/include/texture/po/localize/version/focus）。
- [x] `bash scripts/smoke-test-dune`：PASS=223 FAIL=0 SKIP=104（无构建镜像，镜像级判据跳过）。
- [x] `dune-selftest.sh --sysroot` 空根运行：rc=0、无 stderr、0 FAIL；构造含新 keymap/OSD/dune-control 的 mock 根后 20c 全 PASS。
- [ ] 真机复测：需 WorkBuddy 增量编译后安装新固件，再跑 4.1 脚本并人工验证遥控返回分层/选集/白框（本轮未连真机，未伪造结果）。
