# R170 / beta68：beta67 历史日志遗留项修复（Emby 边车路径 + 皮肤未启用插件兜底）

日期：2026-12-20
范围：`beta23-src`（分支 `coreelec-21-cpm`，基线 `a24066a3c1` R169）

## 一、背景

上一轮 `beta67-历史日志复查-分类整理-20261220.md` 在分类复核 beta67 日志后，留下两项已定位、可在源码层闭环的 P2 问题：

1. **B1｜Emby 虚拟边车后缀误判（P2）**：播放 `emby://play/14523` 时，Kodi 探测器会依次请求
   `14523.Vprj`、`14523.edl`、`14523.txt`、`14523.chapters.xml`。旧实现 `ClassifyEmbyPath()`
   与 `CEmbyFile::Open()` 只剥离 `.iso`，把任意后缀都当成 itemId 去
   `ResolvePlaybackUrl()`，产生成组的
   `EmbyService: PlaybackInfo failed for 14523.<ext>: HTTP 500` 与
   `CEmbyFile: failed to resolve Emby playback URL for 14523.<ext>` 噪声（每部片源 4 组）。
2. **B2｜皮肤按钮对“已安装但未启用”插件无兜底（P2）**：beta67 `kodi.log` 中
   `script.dune-control` ×4 与 `plugin.video.filteredmovies` ×1 报
   `ExecuteAsync - Not executing non-existing script ...`，而启动日志确认两者均已安装。
   Kodi `AddonBuiltins.cpp::RunScript` 只执行 **已启用** 插件；皮肤调用点仍使用只判断“已安装”的
   `System.HasAddon()`，插件被用户禁用后按钮变成死键并刷错误日志。

## 二、修复内容

### 2.1 B1：Emby 可播放路径只接受纯 itemId 或单个 `.iso` 后缀

文件：`projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch`
（`xbmc/filesystem/Emby/EmbyFile.cpp` 新增代码，hunk 行数已同步为 `+1,342`）

- 新增 `NormalizeEmbyPlayItemId(std::string& itemId)`：
  - 仅在末尾为 `.iso`（大小写不敏感）时剥离一次；
  - 剥离后必须非空，且只允许 ASCII 字母/数字、`-`、`_`；
  - 拒绝 `.`、`/`、空白、`%2F` 解码后的斜杠、多重后缀等；
  - 因此 `14523.Vprj/.edl/.txt/.chapters.xml`、`14523.txt.iso` 等边车名在
    `ClassifyEmbyPath()` 即判 `INVALID`，在 `CEmbyFile::Open()` 中直接返回 `false` 并打
    `CEmbyFile: ignoring non-playable Emby path ...`（DEBUG），**不会触发任何 PlaybackInfo 请求**。
- `ClassifyEmbyPath()` 与 `CEmbyFile::Open()` 的 `play` 分支都要求 `parts.size() == 2`，
  与 `Exists()`/`Stat()` 的分类口径一致；合法 `emby://play/14523` 与历史
  `emby://play/14523.iso` 行为保持不变。

### 2.2 B2：皮肤插件入口统一切 `System.AddonIsEnabled()` 并补原生兜底

皮肤版本：`2.0.0~rc141 → 2.0.0~rc142`（`files/addon.xml`、`files/changelog.txt`、`package.mk`）。

- `DialogVideoInfo.xml` 搜索按钮：`System.HasAddon` → `System.AddonIsEnabled`，
  插件缺失/被禁用时回退 `ActivateWindow(Videos)`。
- `VideoOSD.xml`：
  - `filteredmovies` 的全部字幕/音轨/预取入口由 `System.HasAddon` 改为
    `System.AddonIsEnabled`，未启用时回退原生字幕窗 / `ActivateWindow(osdaudiosettings)`；
  - `script.dune-control` 的上一集/下一集/选集按钮增加 `System.AddonIsEnabled` 条件：
    启用时走原脚本，未启用时分别回退
    `PlayerControl(Previous)` / `PlayerControl(Next)` / `ActivateWindow(videoplaylist)`；
  - More 菜单停止按钮增加互斥条件：脚本未启用时回退 `PlayerControl(Stop)`。
- `Includes.xml`：`OSDIconButton` 新增 `onclick4` / `onclick4_vis` 参数（默认 `noop`/`false`），
  用于承载未启用插件的原生兜底动作，其他 OSD 按钮不受影响。
- 全皮肤目录已无 `System.HasAddon` 残留。`keymaps/zz-bluray-playback.xml` 中的 `RunScript` 属
  Kodi keymap 无条件的播放导航（无法在 keymap XML 内写条件），保留原行为并登记为“要求
  `script.dune-control` 保持启用”的运维约束。

### 2.3 门禁

`scripts/smoke-test-dune`：

- 更新 R165 断言：`ClassifyEmbyPath` 使用 `NormalizeEmbyPlayItemId`；
- 新增 R170 断言：校验 helper 只剥离 `.iso`、字符白名单、`Open()` 在 `ResolvePlaybackUrl()`
  之前拒绝非 itemId 路径；
- 新增皮肤 R170 断言：全皮肤禁止 `System.HasAddon`，确认 `dune-control` 与 `filteredmovies`
  的 `AddonIsEnabled` 条件及原生兜底动作齐全；
- 同步皮肤版本断言 `2.0.0~rc142`，并适配 v4.9 selftest 负向替换脚本。

## 三、验证结果

| 检查 | 结果 |
|---|---|
| `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| `bash scripts/verify-kdk` | **errors=0 warnings=0 muted=6**，PASS |
| `bash scripts/lint.sh -v` | **FAIL=0 SKIP=1**（Python 29 文件全过、Shell 全过、C 全过；aarch64 交叉 ASan 因工具链缺失跳过） |
| `bash scripts/smoke-test-dune` | **PASS=285 FAIL=0 SKIP=112**（112 条为无构建镜像的镜像级判据 SKIP） |
| EmbyFile 单文件补丁 `git apply --check` | 通过（hunk 行数 342 正确） |
| helper 独立 C++ 用例 | 通过：接受纯数字/字母数字/单个 `.iso`，拒绝 `.Vprj/.edl/.txt/.chapters.xml/.txt.iso/空格/../%2F` 等 |

## 四、未改项与后续真机项

- **B3｜片目 15037 `Open - error probing input format`**：日志脱敏后无最终 STRM URL，
  无法区分服务端返回异常还是 VFS 透传问题；需 beta68 真机复测，并对照 Emby/STRM 服务端响应。
- **B4-1｜`Create - unsupported protocol(emby)`**：`DirectoryFactory` 无 emby 目录 provider，
  属无害告警；不影响 `Exists()`/`Stat()`/播放，暂不引入空目录 provider。
- **B4-2｜Emby 裸 IP 未自动补 `:8096`**：保留现状，避免误伤 `http://host` 的 80 端口反向代理；
  设置页 placeholder 已明确示例 `:8096`，如需要可在下一轮做“仅内网 IPv4 无端口时默认补 8096”的
  可配置提示。
- **真机验收**：刷入 beta68 后播放 `14523` 等含 Emby 边车探测的片源，确认日志不再出现
  `PlaybackInfo failed for <id>.<ext>` 组；在皮肤中禁用 `script.dune-control` 或
  `plugin.video.filteredmovies` 后按 OSD 对应按键，确认无 `non-existing script` 报错且回退可用。