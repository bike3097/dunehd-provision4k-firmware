# R175 真机日志审计：Emby ISO 旧路径残留/重复影片清理 + 缺失内置插件清单

日期：2026-12-20  
范围：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`、`scripts/smoke-test-dune`  
状态：**源码与冒烟门禁通过；待 WB 重编 Kodi / 重打镜像后真机验收。**

## 一、本轮输入的 beta68 真机日志分类

日志：`kodi.log`（528 行，21:51:35–21:54:59，beta68，Kodi 编译时间 2026-12-20 21:22:00）。  
配套：`dune-logs-v5.1-20261220_215157.tar.gz`（selftest v5.1 全 PASS）。

### 1. 阻塞项：ISO 播放全部失败（52 次 `error probing input format`）

- 所有失败条目都满足同一组证据：
  - `CEmbyFile: playback path emby://play/<id> (isoPath=no)`
  - `EmbyService: resolved playback for <id> (external-direct; container=strm; iso=yes; ...)`
  - `Open - error probing input format, emby://play/<id>`
- 说明 R173/R174 的 ISO 识别已生效（`iso=yes`、`sync complete ... 279 movies (101 ISO)`），但 **Kodi 播放层拿到的仍是旧的无 `.iso` 后缀路径**；Kodi 因路径无 `.iso` 不会进入 `udf://` / libbluray 分支，FFmpeg 把裸 ISO 当普通流探测失败。
- 唯一成功起播的是非 ISO：`14510`（`container=mkv; iso=no`，`probing detected format [matroska,webm]`）。
- 测试期间 `MyVideoNav.xml` 在 21:52:10 加载（同步 21:54:23 才完成），整段 21:52–21:54:46 的尝试都命中旧 UI 列表里的旧路径条目；即使 DB 后来写入 `.iso`，旧列表仍指向旧行，所以“和上一版一样”。根因仍是 **旧路径行在新路径写入时没有被及时替换**。

### 2. 阻塞项：重复扫描后出现两个同名影片

- 复现链：
  1. R173 把 ISO 库路径从 `emby://play/<id>` 改为 `emby://play/<id>.iso`；
  2. Kodi `SetDetailsForMovie()` / `SetDetailsForEpisode()` 按 **完整路径精确匹配** 现有行；
  3. 新扫描先调用 `SetDetailsForMovie(.iso)` → 查不到旧的无后缀行 → **新建一行**；旧的无后缀行仍留在库里 → 同一部影片两条记录；
  4. `CleanupStale()` 只在全部写完后执行；扫描中途被浏览/取消时，旧行会一直保留。同步期间用户打开影片墙即可看到两份同名条目，点中旧行继续报 `isoPath=no`。

### 3. 高优先级发现：beta68 镜像少了 4 个内置插件（相对 19:58 上一版日志）

对比 `kodi.old.log`（19:58，beta68 上一版镜像）与本次 `kodi.log` 的 `CAddonMgr::FindAddons`：

| 插件 | 19:58 镜像 | 本次 21:51 镜像 |
|---|---|---|
| `resource.language.zh_cn` | v11.0.104 installed | **缺失** |
| `plugin.video.filteredmovies` | installed | **缺失** |
| `script.module.sidedata` | installed | **缺失** |
| `script.tinyppi` | installed | **缺失** |

- 直接现象：`CLangInfo::SetLanguage: could not find or enable language add-on 'resource.language.zh_cn', loading default...`，界面回退英文；TinyPPI 播放信息、过滤影片插件也不可用。
- 这四个包都是 `kodi/package.mk` 的 `PKG_DEPENDS_TARGET` 本地依赖，属于 **WB 本次增量打包漏装/漏带**，不是 Kodi 源码补丁问题；下一版镜像需强制重装/重打包这四个包并用 `FindAddons` 日志确认出现。

### 4. 非阻塞噪声（无需本轮改代码）

- `DBus error ... UPower`：CoreELEC 无 UPower 服务，正常。
- `JSONRPC: Could not parse type "Setting.Details.SettingList"`：Kodi 启动期类型解析顺序日志，随后 `Successfully initialized`，不影响功能。
- `Create - unsupported protocol(emby) in emby://play/<id>?mimetype=...`：Kodi 对播放项做目录能力探测时的无害降级警告，成功起播的 MKV（14510）同样有，与本轮 ISO 失败无关。
- selftest v5.1 全项 PASS。

## 二、代码修复（R175）

修改 `kodi-102-native-emby.patch` 中新增文件 `xbmc/filesystem/Emby/EmbyLibrary.cpp`：

1. 新增 `RemoveConflictingMoviePaths()` / `RemoveConflictingEpisodePaths()`：
   - 在 `SetDetailsForMovie()` / `SetDetailsForEpisode()` **之前**，按本次 Emby itemId 精确检查旧候选路径 `emby://play/<id>` 与 `emby://play/<id>.iso`；
   - 若旧候选与本次目标路径不同且存在旧行，调用 `DeleteMovie(oldId)` / `DeleteEpisode(oldId)` 先删旧行，再写入新路径；
   - 每条替换打印：`EmbyLibrary: replacing legacy movie path <old> (idMovie=N) with <new>`。
   - 效果：逐条自愈，不再出现“新旧两行并存”；即使扫描在中途被取消，也不会留下重复行。
2. `CleanupStale()` 加固：
   - 用 `seenMoviePaths` / `seenEpisodePaths` 去重，同一路径多行时只保留第一行；
   - 清理失败/枚举失败打印 `LOGWARNING`；删除每行打印 `removing stale/duplicate ...`；
   - 末尾汇总 `EmbyLibrary: cleanup scanned N movie rows, removed X stale/duplicate movie rows and Y stale/duplicate episode rows`。
3. 同步末尾新增 `EmbyLibrary: legacy path migration replaced N movie rows`，便于下一版日志直接确认迁移数量（预期首次升级后约 101）。
4. `scripts/smoke-test-dune` 增加 R175 断言：旧路径替换必须先于 `SetDetailsForMovie/Episode`、候选路径包含无后缀与 `.iso`、清理去重与两条新日志字面量均存在。

## 三、验证

| 项目 | 结果 |
|---|---|
| `./scripts/smoke-test-dune` | **PASS=288 FAIL=0 SKIP=112**（纯源码树无镜像产物，镜像级判据按约定 SKIP） |
| `git diff --check` | PASS |
| 宿主 Emby 单测 / compile-check | 本环境无 Kodi 构建树与 rapidjson/compile_commands；由 WB 构建机按原门禁复跑 |

## 四、WB 下一版构建 / 真机验收清单

1. **强制重新安装 4 个漏包**（并核对镜像内 `/usr/share/kodi/addons/`）：
   - `kodi-language-zh_cn` → `resource.language.zh_cn`（v11.0.104）
   - `kodi-addon-sidedata` → `script.module.sidedata`
   - `kodi-addon-tinyppi` → `script.tinyppi`
   - `kodi-addon-filteredmovies` → `plugin.video.filteredmovies`
   构建前先 `scripts/clean kodi-language-zh_cn` / `scripts/clean kodi-addon-sidedata` / `scripts/clean kodi-addon-tinyppi` / `scripts/clean kodi-addon-filteredmovies`，再正常 `scripts/image release`（四者已在 `kodi/package.mk` 的 `PKG_DEPENDS_TARGET` 中，不要只单独重打包 kodi 包）。构建后检查镜像 `kodi.log` 出现 `CAddonMgr::FindAddons: resource.language.zh_cn ... installed`，且界面为简体中文。
2. 重编 `kodi`（Emby 补丁 R175）并重打镜像；`compile_check_all` / `run_tests` 照常跑。
3. 真机同步后先看三行日志：
   - `EmbyLibrary: legacy path migration replaced 101 movie rows`（首次迁移；具体数字与 ISO 条目数一致）
   - `EmbyLibrary: cleanup scanned 279 movie rows, removed 0 stale/duplicate movie rows and 0 stale/duplicate episode rows`（清理后应无残留；若首次清理有删除，再同步一次应为 0）
   - 返回影片墙（必要时退出重进）应只剩 279 条、无同名重复；旧无后缀条目消失。
4. 播放任意 ISO：
   - 日志应为 `CEmbyFile: playback path emby://play/<id>.iso (isoPath=yes)`；
   - 不再出现 `error probing input format, emby://play/<id>`；
   - 应进入 `udf://` / `CDVDInputStreamBluray` 分支，开始读 BDMV 并起播。
5. 如果仍失败：保留完整 `kodi.log`，重点搜索 `EmbyLibrary: replacing legacy` / `cleanup scanned` / `isoPath=` / `CDVDInputStreamBluray` / `probing detected format` 五行链路定位。