# R173 Emby ISO 电影无法播放日志分析与修复报告（路径缺少 .iso 后缀，非 VFS 原生故障）

日期：2026-12-20  
输入日志：`kodi.log`（20:40–20:44，beta68 真机）、`kodi.old.log`、`embyserver.txt`  
涉及版本：CoreELEC `coreelec-21-cpm` / 原生 Emby VFS（`kodi-102-native-emby.patch`）  
状态：**根因已定位并修复，本地门禁全部通过；已提交推送，待 WB 重编 Kodi / 镜像后真机复测。**

## 一、结论：是「路径/ISO 标记」问题，不是 VFS 原生传输问题

日志证据链：

1. 每个失败的 ISO 片目都先解析成功：
   - `20:43:19.153 EmbyService: resolved playback for 14880 (external-direct)`
   - `20:44:03.623 EmbyService: resolved playback for 15037 (external-direct)` 等，`ResolvePlaybackUrl` 均返回了可播放 URL，`CEmbyFile::Open` 没有报打开失败。
2. 但实际交给 Kodi 播放层的路径没有 `.iso` 后缀：
   - `20:43:21.537 Open - error probing input format, emby://play/14880`
   - 15037 / 15038 / 14900 / 14904 / 14905 / 14916 / 14964 / 15091 / 16083 全部同样报 `emby://play/<id>`（无 `.iso`），全部在 `DVDDemuxFFmpeg::Open` 探测阶段被拒。
3. Kodi 源码判定（`DVDFactoryInputStream.cpp`）：
   - 只有 `fileitem.IsDiscImage()` 为真（URL 以 `.iso` 等光盘镜像扩展名结尾）才会进入 `udf://` + `CDVDInputStreamBluray`（蓝光原盘）或 `CDVDInputStreamNavigator`（DVD）分支；
   - 没有 `.iso` 后缀时走普通 `CDVDInputStreamFile`，FFmpeg 直接探测裸 ISO 字节。FFmpeg 不支持直接解析 UDF/蓝光 ISO 容器，必然报 `error probing input format`。
4. `CEmbyFile::Exists/Stat/Open/Read/Seek` 本身没有失败日志（R165 后 `Exists/Stat` 纯本地分类，`Open` 已成功解析并打开外部直链），FastVFS 也没有在这一批 ISO 上报协议/IO 错误。因此不是 VFS 原生打开/读取/Seek 链路故障。

### 附带观察（非本次 ISO 根因）

- `emby://play/14734`（非 ISO 片目）于 `20:44:23` 成功进入播放（E-AC3 音频、`VideoFullScreen`），约 15 秒后 `20:44:39` 出现 `FastVFS: Worker HTTP 403 permanent error, no retry (wait for seek).` 随后 underflow EOF。这是 `external-direct` 外部直链在后续 Range 请求时被远端返回 403（签名过期/防盗链/服务端拒绝 Range 等），属于外部直链/服务端策略问题，不是 ISO 后缀问题；本报告未改动该外部 URL 的直链行为，若后续复现需要抓取对应外部 URL 的 403 响应头继续定位。
- 多次 `Create - unsupported protocol(emby) in emby://play/<id>?mimetype=application%2foctet-stream` 是 `CDirectoryFactory::Create` 对非目录路径的无害告警，不影响播放解析。

## 二、根因代码位置

`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`  
`xbmc/filesystem/Emby/EmbyClient.cpp` → `ParseItem()` 原逻辑：

```cpp
item.path = GetString(j, "Path");
item.container = GetString(j, "Container");
...
const Value& ms = sources->value[0];
if (item.container.empty())
  item.container = GetString(ms, "Container");
if (item.path.empty())
  item.path = GetString(ms, "Path");
...
item.isIso = (containerLower == "iso" ||
              (pathLower.size() >= 4 && pathLower.compare(pathLower.size() - 4, 4, ".iso") == 0));
```

问题有两个：

1. **STRM 库场景顶层字段遮蔽 MediaSources**：Emby 的 `.strm` 影片在条目顶层返回本地 `.strm` 路径与 `Container=strm`（均非空），真正的 ISO 信息在 `MediaSources[0].Path`（外部签名 URL）和 `MediaSources[0].Container=iso`。旧代码只在顶层为空时才读 MediaSources，因此 `isIso=false`，库中保存 `emby://play/<id>`（无 `.iso`）。
2. **签名 URL 的 query 干扰后缀判断**：外部直链常为 `.../movie.iso?sign=...` 或 `.ISO?...`；旧判断直接对完整字符串取末尾 4 字符，带 `?query` 时也判不出 `.iso`。
3. `Fields` 请求未显式包含 `Container`，部分 Emby 版本不返回顶层容器字段，进一步降低判定可靠性。

## 三、修复内容（R173）

`EmbyClient.cpp`：

- 新增 `StripQueryAndDecode()`：裁剪 `?query` / `#fragment` / `|protocol-options`，再做 `CURL::Decode`，用于 URL 路径判定。
- 新增 `LooksLikeIsoPath()`：规范化小写后严格判断是否以 `.iso` 结尾（覆盖 `.ISO`、带签名 query 的 `.iso?token=...`、`.bluray.iso`）。
- 新增 `IsIsoContainer()`：按逗号拆分并 trim 容器字段，只要包含 `iso` 即判定（大小写无关）。
- `ParseItem()` 在读取顶层 `Path/Container` 后先做一次 ISO 判定；读取 `MediaSources[0]` 时再同时用 `msContainer` / `msPath` 判定并合并结果，不再只在顶层为空时才看 MediaSources。
- `GetItems()` 的 `Fields` 增加 `Container`。
- 效果：库同步后 ISO 片目的播放路径变为 `emby://play/<id>.iso`；Kodi 的 `IsDiscImage()` 命中 → 走 `udf://` + libbluray 原盘解析；现有旧库条目会在下一次后台同步/手动同步时以新路径重建，旧 `emby://play/<id>` 条目由 `CleanupStale` 清理，Emby 侧播放进度/观看状态按 Emby UserData 重新应用。

未改动：`EmbyFile.cpp` VFS 原生实现、FastVFS、`ResolvePlaybackUrl` 同源/外部直链策略。

## 四、验证结果

- 宿主单测（真实 `EmbyClient.cpp` + mock Emby）：新增 `isofields` 场景 5 条，覆盖：
  - 顶层 `.strm` + `Container=strm`、MediaSources `Path=.../foo.iso?sign=abc`、`Container=iso` → `isIso=true`；
  - 顶层 URL `.ISO?token=1` → `isIso=true`；
  - 顶层 `.strm`、MediaSources 不透明 URL + `Container=iso` → `isIso=true`；
  - 本地 `.iso` → `isIso=true`；
  - 普通 `.mkv` strm → `isIso=false`。
  - 结果：**PASS=78 FAIL=0**（`EMBY_SRC_DIR` 指向按补丁重建的源码，rapidjson 1.1.0）。
- `git apply --stat kodi-102-native-emby.patch`：PASS，27 files changed，3750 insertions（EmbyClient.cpp 行数 850→893，补丁 hunk 头与 blob hash 同步更新）。
- `./scripts/smoke-test-dune`：**PASS=288 FAIL=0 SKIP=112**（R173 ISO 路径识别静态断言已并入第 34 节原生 Emby 门禁）。
- `./scripts/verify-kdk`：PASS，errors=0 warnings=0 muted=6。
- `python3 scripts/skin_button_contract.py`：PASS（78 checks）。
- `bash scripts/lint.sh -v`：FAIL=0 SKIP=1（仅缺 aarch64 交叉工具链 ASan）。

## 五、WB 编译交接与真机复测

1. 拉取 `coreelec-21-cpm` 最新提交（包含 R171 Vivid+、R172 日志修复、R173 ISO 路径修复）。
2. **重编 Kodi**：R172 与 R173 都修改了 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`，需从干净 Kodi 基线应用补丁后编译 `kodi.bin`。
3. 重新打包 `script.dune-features`（selftest 5.1）与镜像。
4. 真机验收：
   - 启动后等待 Emby 后台同步完成（或设置 → Emby 手动同步），再看 `kodi.log`：
     - ISO 片目播放路径应为 `emby://play/<id>.iso`；
     - 不再出现 `Open - error probing input format, emby://play/<id>`；
     - 应看到 UDF/bluray 相关解析并正常起播；
   - 若 ISO 仍报 `error probing input format` 且路径已是 `.iso`，则需要抓取该片 `external-direct` 实际 URL 的 HTTP 状态码/响应头（是否 403/404/HTML/不支持 Range），再按外部直链问题定位；
   - 非 ISO 的 14734 若再次出现 `Worker HTTP 403`，记录同一时间点 Emby 返回的直链与远端响应，另行处理。