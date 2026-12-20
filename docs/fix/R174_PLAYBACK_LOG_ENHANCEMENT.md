# R174 播放日志增强：Emby 格式/容器/ISO 标记 + FFmpeg 实际探测格式（INFO 级）

日期：2026-12-20  
范围：`xbmc/filesystem/Emby/*`、`xbmc/cores/VideoPlayer/DVDDemuxers/DVDDemuxFFmpeg.cpp`、`scripts/smoke-test-dune`  
状态：**源码与门禁全部通过，已提交推送；随下一版 WB Kodi 镜像（含 R171–R174）生效。**

## 一、背景

R173 日志排查中，`14734` 起播成功但 `kodi.log` 无法直接看出是 MKV 还是 MP4，只知道不是 ISO；同时 `EmbyService: resolved playback for <id> (external-direct)` 没有记录 Emby 返回的容器、协议、直链能力等信息。R174 补齐这些日志，并全部放在默认 INFO 级别即可见，不依赖 DEBUG 日志开关。

## 二、新增/增强的日志

### 1. Emby 同步汇总加入 ISO 数量

```
EmbyLibrary: sync complete for DuneHD - 279 movies (12 ISO), 0 shows, 0 episodes, 0 favourites
```

- `EmbySyncSummary` 新增 `isos` 计数；成功写入电影/分集时若 `item.isIso` 则累加。
- 用于确认 R173 的 ISO 识别修复在真机同步后实际命中并写入多少 ISO 条目。

### 2. Kodi 请求的 Emby 播放路径（含 `.iso` 后缀与 isoPath 标记）

```
CEmbyFile: playback path emby://play/14880.iso (isoPath=yes)
CEmbyFile: playback path emby://play/14734 (isoPath=no)
```

- 在 `CEmbyFile::Open()` 校验 itemId 后打印；不打印 query、直链 URL、token。
- 可直接判断 Kodi 播放层是否走到 `.iso` 光盘镜像分支，以及是否为旧库残留的无后缀路径。

### 3. Emby 播放解析日志：格式 + ISO + 协议 + 直链能力

```
EmbyService: resolved playback for 14880 (external-direct; container=iso; iso=yes; protocol=Http; directPlay=yes; directStream=no)
EmbyService: resolved playback for 14734 (external-direct; container=mkv; iso=no; protocol=Http; directPlay=yes; directStream=no)
EmbyService: resolved playback for 123 (emby-stream; cached=yes; container=mkv; iso=no; protocol=File; directPlay=yes; directStream=no)
```

- `container`：优先使用 Emby PlaybackInfo 的 `Container`（小写）；为空时按解析路径去掉 `?query/#fragment/|options` 后取扩展名；仍无则 `unknown`。
- `iso`：容器包含 `iso` 或路径（去 query、URL 解码后）以 `.iso` 结尾则为 `yes`。
- `protocol`：Emby 返回的 `Protocol`（为空输出 `unknown`）。
- `directPlay` / `directStream`：Emby `SupportsDirectPlay` / `SupportsDirectStream`。
- 同源缓存命中也会打印完整字段（`cached=yes`），不再静默返回；缓存结构 `CachedPlayback` 同步保存这些元数据。
- 仍不输出外部直链 URL、query 签名或 Emby token。

### 4. FFmpeg 实际探测出的媒体格式提升到 INFO

`DVDDemuxFFmpeg.cpp`：

```
CDVDDemuxFFmpeg::Open - probing detected format [matroska,webm]
CDVDDemuxFFmpeg::Open - probing detected format [mov,mp4,m4a,3gp,3g2,mj2]
```

- 原 `LOGDEBUG` 提升为 `LOGINFO`（含 unnamed format 分支），每次起播多一行，不影响性能。
- 配合第 3 条，可直接区分 `14734` 这类普通容器具体是 MKV 还是 MP4；ISO/蓝光走 `udf://`/libbluray 分支时也有对应路径日志。

## 三、验证

| 项目 | 结果 |
|---|---|
| 宿主 Emby 单测（真实 `EmbyClient.cpp` + mock） | **PASS=78 FAIL=0** |
| `git apply --stat` 整份 Emby 补丁 | PASS，28 files changed，3833 insertions（新增 `DVDDemuxFFmpeg.cpp` 4 行 hunk，`git apply --check` 对基线通过） |
| `./scripts/smoke-test-dune` | **PASS=288 FAIL=0 SKIP=112**（新增 R174 日志字面量断言） |
| `./scripts/verify-kdk` | PASS，errors=0 warnings=0 muted=6 |
| `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1（仅缺 aarch64 交叉工具链 ASan） |

## 四、WB 编译与真机验收

1. 拉取最新 `coreelec-21-cpm`（R171–R174 都在）；重编 Kodi（Emby 补丁 + `DVDDemuxFFmpeg` hunk），重打包镜像。
2. 真机播放后在 `kodi.log` 搜索：
   - `EmbyLibrary: sync complete` → 查看括号内 ISO 数量；
   - `CEmbyFile: playback path` → 确认是否 `emby://play/<id>.iso (isoPath=yes)`；
   - `EmbyService: resolved playback` → 查看 `container=` / `iso=` / `protocol=` / `directPlay=`；
   - `probing detected format` → 查看 FFmpeg 实际识别容器（如 `matroska,webm`、`mov,mp4,...`）。
3. 若 `14734` 再次出现 403，同一时间点这几行日志可明确其容器格式与外部直链解析结果，便于继续对照远端响应。