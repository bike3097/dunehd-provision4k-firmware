# R262 / beta107：截图复查——续播按钮显示、DuneRemote 历史去重续播、硬件探测修正

- 轮次：R262（beta107，源码修复，未 WB 构建）
- 输入：用户 5 张真机/手机截图 + beta105 `kodi.log` / `dune-control.log` / v6.6 日志包复核
- 关联：`release-notes-1.0.1R1beta107`、`docs/wb-followup-R262.md`、`docs/fix/R262_checks_push_log.md`

## 1. 影片详情页「继续播放」不显示（补丁 133 + 皮肤）

- 现象：影片已有续播进度（DuneRemote 历史显示「继续播放 · 00:27」等），但 Kodi 影片详情页只有「播放」，没有「继续播放」。
- 根因：R255 在 `DialogVideoInfo.xml` 给 id=9 加 `<visible>ListItem.IsResumable</visible>`；该皮肤条件依赖 `ListItem` 上下文/插件 ListItem 的 resume 信息，FilteredMovies 插件列表项与部分 Emby 原生条目上可能为 false，而 `CGUIDialogVideoInfo::Update()` 原本只做 `CONTROL_ENABLE/DISABLE` 不会隐藏按钮，导致 `ListItem.IsResumable` 一旦误判按钮永远不显示。
- 修复：
  - 新增 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-133-r262-resume-button-visibility.patch`（第 32 个内置补丁）：`CGUIDialogVideoInfo::Update()` 在 `GetControl(CONTROL_BTN_RESUME)` 存在时，按 `m_movieItem->GetVideoInfoTag()->GetResumePoint().IsPartWay()` 执行 `CONTROL_ENABLE + SET_CONTROL_VISIBLE` 或 `CONTROL_DISABLE + SET_CONTROL_HIDDEN`，与 `Play(true)` 判定完全同源。
  - `packages/mediacenter/kodi-theme-bluray/files/1080p/DialogVideoInfo.xml` 删除 id=9 的 `<visible>ListItem.IsResumable</visible>`，由 C++ 控制显隐；id=8 仍从头播放，`defaultcontrol=8` 不变。
- 结果：FilteredMovies / 原生 Emby / Kodi 影视库三种入口，只要条目带 resume 点（`GetResumePoint().IsPartWay()` 为真）就显示「继续播放」并走 `Play(true)`；未播放或看完由 C++ 隐藏。

## 2. DuneRemote v1.5.1 历史播放

### 截图问题
- 「谍网追凶」同一影片出现两张「电影」卡（均继续播放 · 00:27）：同一播放同时落成 `kodi:movie:<id>`（影视库/App 入库）与 `kodi:file:<path>`（Player.GetItem 快照缺 dbId 时生成），或 Kodi 库重复条目。
- 「大闹天宫 (2012).bluray.iso」显示为「其他」、无海报，且与 Emby「大闹天宫」重复：光盘文件名条目未归类为电影，且跨 Emby/Kodi/file 未合并。
- 部分卡片只有续播时间，点击 Kodi 库条目只依赖 Kodi 书签（App 记录进度而 Kodi 书签缺失时回到 0）；流式/Emby 续播只尝试 1 次+400ms 重试，慢起播时落点失败。

### 修复（`duneremote-app` 分支 v1.5.1 / versionCode 30）
- `PlaybackHistoryCodec`：
  - 先按 key 去重（同 key 取最新），再按内容身份合并：电影用规范化片名+年份（剥离 `.bluray.iso/.iso/.mkv/.mp4/.ts/...` 扩展名、`(2012)` 年份括号、Bluray/Remux/4K/2160p/HDR/DV/Atmos/IMAX 等技术标签）；剧集优先用 `剧名 + SxxExx/1x01`（`绿色星球 · S01E01` 与 `1x01. 雨林天地` 归并）。
  - 合并优先级：带 kodiId 的库条目 > Emby 条目 > 带 filePath 条目；保留最新断点/时长、海报、年份字幕，补齐 kodiId/embyId/filePath/tvShowId/seasonNumber；`.bluray.iso` 等光盘文件自动升级 `OTHER → MOVIE`。
  - 合并 key 优先 `kodi:movie/ episode:<id>` 或 `emby:*`，不再保留 `kodi:file:*` 副本。
- `HistoryController`：
  - `resolveSnapshotKey` 优先沿用当前 activeKey（按 filePath/title/Emby 未知流匹配），避免 `Player.GetItem` 缺 id 时再生 `kodi:file:` 重复条目。
  - 点击历史 Kodi 影视库条目：`Player.Open(resume=true)` 后静默按历史 `resumeSeconds` 补 `Player.Seek`（失败不弹错误提示，避免 Kodi 原生 resume 已成功时误报）；流式/Emby 条目 seek 最多 10 次×400ms 轮询等待播放器就绪，全部失败才提示「已开始播放，但自动跳转上次进度失败」。
  - `upsertEntry` 返回合并后的规范 key，播放/快照跟踪始终落在规范条目上；Kodi 同步合并后同步更新 activeKey。
- 验证：`HistoryFeatureTest` 新增 `codec merges duplicate movie from library and file snapshot` 与 `codec merges emby movie with bluray iso other entry and upgrades to movie`；全量 104 项单元测试通过。APK `DuneRemote-v1.5.1.apk` 见 `duneremote-app` 分支 `DuneRemote/apk/`。

## 3. 硬件探测截图矛盾（dune-control 高级菜单）

- 截图旧输出：`fip_display = present (内置FIP，4Pro无)`、`led_indicator = not_present (4Pro TCA6507 蓝灯)`。
- 根因：
  - `detect_fip` 把通用 `/dev/fb1` 当成 FIP 面板节点；Amlogic 4.9 在 4Pro 无内置 FIP 屏时也注册 `/dev/fb1`，误报 present。
  - `detect_led` 只查 `/sys/class/leds/led-blue` 与 `0-0045`；R258 后 TCA6507 注册的是 `strip-blue/strip-red/strip-green`，I2C 总线号为动态 `*-0045`，误报 not_present。
- 修复 `packages/addons/script/dune-features/scripts/ess-hw-detect.sh`：
  - `fip_display` 只认真实 `/sys/class/display/fip|vfd`、`/sys/class/vfd` 或 `/sys/class/graphics/fb*/name` 含 `fip/vfd`；
  - `led_indicator` 识别 `strip-blue/strip-red/strip-green` 及 `/sys/bus/i2c/devices/*-0045`，同时保留 `led-blue` 兼容。
  - 4Pro 预期输出：`ess_dac=not_present`、`fip_display=not_present`、`usb_vfd=not_present`（未插模块）、`led_indicator=present`。
- 画质/AI PQ 截图复核：AI PQ 5/5 核心节点可读写（`aipq_set_policy=0`、`pq_default`、`pq_data`、`cur_ai_scenes`、`cur_aipq_sp` + `aipq_en=127`）；VXP 探测 10 个可用/可写节点（video brightness/contrast/saturation/vpp_*、amvecm 三项、aipq_en、di bypass_all）。`[MISS]` 的 sharpness/sharp、amvideo 三项、amvpp enhance_enable 是 4.9.269 未提供的可选节点，探测按可写节点数下结论，不伪造节点或效果。

## 4. 之前提交日志复核结论

- beta105 `kodi.log`：
  - `FastVFS: worker reset ... seeks=54 resets=42`、`decoder timeout - elf:[5000ms]`、`OutputPicture - timeout waiting for buffer`（20:01/20:20）与快进/快退持续倍速风暴同刻，已由 R261 SmallSkip 步进 + R262 续播补 Seek 处理；
  - `EXCEPTION: Kodi is not playing any file`（19:48:06）为停播后旧脚本/回调查询 `getPlayingFile()` 与 Player 释放的竞态，单次无功能影响；
  - 启动期 `CRepository: failed read mirrors.tuna...`（无 NTP DNS）与 `EmbyService: login failed`（19:39:46）在 19:40:25 网络就绪后自动重连 `192.168.1.9:8096` 并完成 288 电影/11 剧集/192 单集同步；
  - `HandleAction - ignoring action 7`（20:20:22）为模态信息框关闭动画期间的一次确认键丢弃，Kodi 通用行为；
  - 20:05:31 `GetSettingValue audiooutput.ac3transcode failed -32602` 已由 R261 guisettings 回退与直通提示修复。
- `dune-control.log`：20:04:23 硬件探测误报（本次 R262 修复）；20:05:31 AC3（R261 修复）；device-guard 首次 `--enrolled rc=1` 为未注册正常返回，随后 `--enroll` 成功注册。
- v6.6 日志包：dune-selftest v6.6 `PASS=183 WARN=1 FAIL=0` 唯一 WARN 为 DHD ISR `__local_bh_enable_ip`，随 R261 删除 4.9.255 预编译 overlay 消除；boot-2 启动拖延由 R260 减少全盘 sync / DHD 修复覆盖。

## 5. 自检与回滚

- `dune-selftest v6.7 → v6.8`：20s 增补 `R262 续播按钮显隐`（皮肤 id=9 无 `<visible>ListItem.IsResumable</visible>`）与 `R262 硬件探测准确性`（ess-hw-detect 对 4Pro 输出 fip=not_present/led=present）。
- `compile_check_all.sh` 加入第 32 个补丁 `P_R262`；`scripts/smoke-test-dune` 增加 R262 门禁。
- 回滚：皮肤恢复 `<visible>ListItem.IsResumable</visible>` 并移除补丁 133 即回到 R255 行为（不推荐）；DuneRemote 安装 v1.5.0 APK 可回退；硬件探测仅恢复旧脚本即回到误报状态（不推荐）。
