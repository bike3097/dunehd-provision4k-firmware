# R124 播放页交互修复：剧集切集 / 返回电影与连续剧页 / 底部导航

## 目标

- [x] 连续剧播放中可直接切上一集 / 下一集，不再必须先停止回列表
- [x] 全屏播放按遥控器「返回」回到电影库或连续剧库，不直接回主页
- [x] 播放页底部导航符合国内习惯：电影与连续剧区分操作，补进度条与时间

## 根因

1. Kodi 21 从视频信息页点播放时，若 `videoplayer.autoplaynextitem` 未勾选剧集，
   只把当前单集放进 `TYPE_NONE` 单曲播放列表；此时 `PlayerControl(Next)` 实际落到
   「下一章节」，无法切下一集。
2. 播放页 OSD 底栏原有「主页」键固定 `ActivateWindow(Home)`，且没有上一集/下一集；
   返回全屏播放若窗口栈落到主页，就直接回主页，未按片源归档。
3. 原底栏 6 个图标无文字，书签/静音占据常用位置，不符合国内遥控器操作习惯。

## 实施

- [x] `script.dune-control` 新增非交互命令 `next/prev/back`（不弹主菜单）：
  - `next/prev`：按 `VideoPlayer.TVShowDBID` + `VideoPlayer.DBID` 查本地
    `VideoLibrary.GetEpisodes`，按 `(season, episode)` 排序后 `Player.Open` 目标
    `episodeid`；首/尾/非剧集/失败均有提示，非剧集回退 Kodi 原生 Next/Prev；
    多曲播放列表场景保留 `PlayerControl(Next/Previous)` 兜底。
  - `back`：停止播放后按片源类型（或皮肤记忆 `media.root`）导航到
    `videodb://movies/titles/` 或 `videodb://tvshows/titles/`；主页起播时用
    `ActivateWindow(...,return)` 压栈，已回 Videos 时用 `ReplaceWindow` 保历史。
- [x] 新增 `kodi-theme-bluray/keymaps/zz-bluray-playback.xml`（z 前缀保证加载在默认
  `remote.xml` 之后），覆盖全屏返回与 `skipplus/skipminus/pageplus/pageminus`；
  由 `package.mk` 安装到 `/usr/share/kodi/system/keymaps/`。
- [x] `VideoOSD.xml` 底栏重做：进度条 + 已播/总时长，6 个带文字图标：
  - 电影：快退 / 播放暂停 / 快进 / 字幕 / 音轨 / 更多
  - 连续剧：上一集 / 播放暂停 / 下一集 / 字幕 / 音轨 / 更多
  - 同槽位单按钮，文字用 `$VAR` 切换、图标用 `selected` 切换 radio 纹理，
    不引入隐藏按钮，左右焦点链保持连续。
- [x] 书签/静音移入「更多」浮层；新增音轨直达键（filteredmovies/原生互斥不变）。
- [x] 中英双语字符串（皮肤 31406/31435-31439、dune-control 30620-30623），版本
  `skin.bluray 2.0.0~rc130`、`script.dune-control 1.0.3`。
- [x] 冒烟测试更新并新增 R124 静态 + mock 判据（切集/首尾/非剧集/返回电影与剧集/keymap）。

## 验证结果（云端）

- [x] `bash scripts/lint.sh`：FAIL=0（Python/Shell/C/kdk 全部通过，kdk errors=0 warnings=0）
- [x] `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray`：全部通过
- [x] `bash scripts/smoke-test-dune`：PASS=220 FAIL=0 SKIP=104（镜像级判据因无构建产物 SKIP）

## 真机复测

- [ ] WorkBuddy 增量编译后实机验证：连续剧下一集/上一集、末集提示、电影快退/快进、遥控返回电影/连续剧页、OSD 焦点链。
