# R129 播放页更多浮层新增停止键并按类型排序（rc135 / dune-control 1.0.5）

## 问题
- 用户反馈播放页没有「停止」键；核查确认皮肤未添加：底栏仅 6 槽（快退/播放暂停/快进/字幕/音轨/更多 或 上一集/播放暂停/下一集/字幕/选集/更多），
  「更多」浮层也没有停止；语言包已有 `#31403 Stop/停止` 但未引用。停止只能靠返回键分层（OSD 主栏返回先关 OSD，再返回由 `dune-control back` 停播回库）或遥控器自带 Stop 键。

## 修改
`packages/mediacenter/kodi-theme-bluray/files/1080p/VideoOSD.xml`
- 「更多」浮层新增 `radiobutton id=70046`：`$LOCALIZE[31403]`（停止），电影/连续剧统一显示，不设可见条件限制；点击 `RunScript(script.dune-control,stop)`。
- 浮层行按类型分组重排：
  1. 播放控制：停止(70046)、静音(70041)、播放列表(70018)
  2. 音画：音轨(70010)、视频设置(70027)、画质(70013)
  3. 信息与导航：播放信息(70021/70028 互补)、书签(70012)、碟片菜单(70019)
  4. 设置：播放器设置(70020)、TinyPPI设置(70023)
  5. 直播：录制(70024)、频道(70025)、指南(70026)
- 焦点链：`70103` 与星号键 `70042` 的上键改指 70046（按上直接落到第一行「停止」）；`70102` 显隐条件补 `Control.HasFocus(70046)`。
- 浮层仍为最多 11 行（新增停止后非直播最满 11 行，高度 588 不变）。
- 版本 rc134→rc135，addon.xml news 加 rc135 条目（并压缩旧条目保持 news <1500 字符）；package.mk 同步。

`packages/addons/script/dune-control/default.py` / addon.xml / package.mk
- 新增 `stop` 播放命令：与 `back` 共用 `_playback_stop()`，`Player.Stop` 停播后按片源回电影库/连续剧库并同步 `media.root`/`home.section`；电影与连续剧统一。
- `OSD_PANEL_IDS` 加入 `70046`，浮层内按返回仍先收敛回 OSD 主栏（不直接关 OSD）。
- 版本 1.0.4→1.0.5（package.mk 从历史 1.0.3 对齐到 1.0.5），双语 changelog 更新。

`scripts/smoke-test-dune`
- 更新 26c 更多浮层行序判据；新增 29f-5 停止键/焦点/dune-control stop 接入判据。
- 播放导航 mock 增加 stop 电影/剧集统一回库断言，以及焦点在 70046 时 osdback 只回主栏断言。

## 验证
- [x] `bash scripts/lint.sh`：FAIL=0（kdk errors=0 warnings=0）
- [x] `skin_audit.py`：全部通过（xml/info/var/include/texture/po/localize/version/focus）
- [x] `bash scripts/smoke-test-dune`：PASS=229 FAIL=0 SKIP=104
- [x] git commit & push origin coreelec-21-cpm
- [ ] 用户 WorkBuddy 增量编译 rc135 实机复测：电影/连续剧播放按上/更多进入「更多」浮层，第一行「停止」，确定后停播并回对应媒体库；返回键在浮层内仍先回 OSD 主栏。
