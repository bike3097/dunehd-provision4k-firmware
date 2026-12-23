# R233：R228–R232 修复审计复测与本轮 bug 修复（beta88）

## 审计范围与方法

本轮针对 R228–R232（beta83–beta87）全部改动做只读审查、上游源码对照与门禁复测，发现 bug 后按最小范围修复并补回归门禁：

- Kodi 内置补丁序列 101.50–118，重点审查 R228 的补丁 110、R230 的补丁 114/115/116、R231 的补丁 117、R232 的补丁 118；对照权威干净基线 `e0614d7a6713369bbcfe42152223f1cdaec3dbf1` 逐 hunk 核对，并检查同文件上游调用链（`OnItemInfo`/`ShowInfo`/`VideoDatabase`/`GroupUtils`/`Picture`/`IScreenshotSurface`）。
- `script.dune-control` 的 `Player.GetItem` 参数与 JSON-RPC schema 对照（`List.Fields.All` 逐项核对）；`evrepeat` 补丁与 udev 规则；`dune-selftest.sh` 20i/20j/20k/20l 逻辑与正/负 mock。
- 实际拉取 `service.coreelec.settings`（`533453227da6930d7f192788c602a6a14553defa`）与 `script.tinyppi`（`fc325e7ce339f64c68e70cfd13cf0303aeae6c39`）对应源码，按顺序执行全部 CoreELEC-settings 补丁脚本并 `py_compile`；TinyPPI 0001–0006 全部 `patch -p1 --dry-run` 通过。
- 皮肤 rc169：`Includes.xml` 观看标签条件、`MyVideoNav.xml` 点击动作、33 个 `Default*.png`（128×128，PNG 头/尺寸/大小校验）、`DialogAddonInfo/Settings` 布局与 kdk/clean 门禁。

## 发现并修复的 bug

### 1. R231 点击分类仍遗漏视频库分类目录与视频版本（Kodi 补丁 119）

- 问题：补丁 117 的 `IsVideoNavigationItem()` 把 `HasVideoInfoTag()`/`IsVideoDb()` 一律视为“非导航”，但 Kodi 的 `videodb://` 分类/集合目录实际也带 VideoInfoTag：
  - 类型/地区/制片厂/标签/演员/导演/编剧/专辑/艺术家等目录（`GetNavCommon`、`GetPeopleNav` 等）带合成 `m_type`（如 `genre`、`actor`、`album` 等），`OnItemInfo()` 会进入 `ShowInfo()` 并打开空的/不匹配的详情对话框，或静默返回 false；
  - 年份目录（`GetYearsNav`）会通过 `GetVideoInfoTag()->SetPlayCount()` 创建空 tag（`IsEmpty()` 为 true），`OnItemInfo()` 返回 false，但 `IsVideoNavigationItem()` 仍返回 false，`OnMessage` 返回 true 把点击吞掉——表现与 beta82 根页点击无反应同类，按 OK 无反应；
  - 当 `Settings → Video → Show video versions as folder` 开启时，`videodb://movies/videoversions/...` 中的视频版本条目在 `OnItemInfo()` 中被明确 `return false`，但旧分类仍判为非导航，点击同样被吞掉。
- 修复（`kodi-119-r233-video-group-nav-fallback.patch`）：
  - 新增 `IsVideoInfoFolder()` 白名单：只有真正有详情页的数据库文件夹（`movie`/`video`/`tvshow`/`season`/`episode`/`musicvideo`/`set`）保留 `OnItemInfo`；
  - 其余 `m_bIsFolder && IsVideoDb()` 的 `videodb://` 文件夹（含分类/年份/空根节点）回退默认 `OnSelect` 导航；
  - `MediaTypeVideoVersion` 条目回退 `OnSelect`（与 `OnItemInfo()` 的 false 语义一致，用于播放/选择版本）；
  - 非文件夹、无 VideoInfoTag 的 `videodb://` 条目也回退 `OnSelect`，避免未知数据库节点被吞掉。
- 影响边界：电影/剧集/季/单集/电影集/音乐视频条目的详情页逻辑不变；普通文件/虚拟根/分享入口/播放列表/插件目录逻辑沿用补丁 117。新增文件不修改补丁 117，保持历史补丁只追加原则。

### 2. TinyPPI 自检把“用户主动关闭 8099”误判为 FAIL（dune-selftest v6.0 / dune-features 1.0.8）

- 问题：R229 允许旧 profile 迁移后由用户在 TinyPPI 设置中关闭 `web_enabled`（迁移标记 `.dune_web_default_v1` 保留）。此时 TinyPPI 仍会打印 `TinyPPI: KodiMonitor started`，但不会打印 `web: dashboard listening on`；v5.9 的 20j-6 在“用户配置”项已正确记 INFO（用户主动关闭），紧接着“监听”项却因 `_ttp229_start>0 && _ttp229_listen==0` 判 FAIL，导致自检误报。
- 修复（`packages/addons/script/dune-features/scripts/dune-selftest.sh`，`SELFTEST_VER="6.0"`）：
  - 增加 `_ttp229_user_off`：仅当 `web_enabled=false` 且迁移标记存在时为 1；
  - 监听检查在 `bind==0 && listen==0 && start>0 && user_off==1` 时记 INFO（“用户主动关闭，8099 不监听属预期”），不再 FAIL；
  - 保留原有 FAIL：无迁移标记的 `web_enabled=false`（旧镜像迁移未执行）仍判 FAIL；`web_enabled=true/默认` 且服务已启动但无监听仍判 FAIL；`cannot bind port` 仍判 FAIL。
- 回归：`scripts/smoke-test-dune` 新增第三组 selftest mock（`web_enabled=false` + 迁移标记 + KodiMonitor started 无 listen），断言用户配置/监听均为 INFO 且无 FAIL；原正向（默认监听 PASS）与负向（false 无标记 FAIL）mock继续通过。

### 3. 截屏缓冲 `new[]`/`delete` 不匹配（Kodi 补丁 120）

- 问题：R230 审查补丁 114 时发现 `CScreenshotSurfaceAML::Capture()`（以及其它平台截屏 surface）使用 `new unsigned char[surfaceSize]` 分配 `m_buffer`，但 `IScreenshotSurface::ReleaseBuffer()` 使用标量 `delete m_buffer`；异步截图的 `CThumbnailWriter::~CThumbnailWriter()` 同样使用 `delete m_buffer`（其 `DoWork()` 已用 `delete[]`）。C++ 中 `new[]` 必须配 `delete[]`，属于未定义行为，在 ASan/非平凡分配器下可能报 mismatched-new-delete。
- 修复（`kodi-120-r233-screenshot-delete-array.patch`）：
  - `xbmc/utils/IScreenshotSurface.h`：`delete m_buffer` → `delete[] m_buffer`；
  - `xbmc/pictures/Picture.cpp`：`CThumbnailWriter::~CThumbnailWriter()` 的 `delete m_buffer` → `delete[] m_buffer`。
- 说明：此修复为审计发现的潜在 UB，不声称是 beta82 截屏花屏/截图点击无反应的直接原因；R230 的截屏清屏/重绘/GL 错误检查与 R231 的点击回退修复保持不变。

## 复测确认无问题的重点项

- **R230 补丁 115 与上游 `kodi-100.10-handle-SIGTERM.patch` 差异**：项目 `package.mk` 不继承 `packages/mediacenter/kodi/patches` 通用补丁，实际只用项目补丁序列；当前实现 `TMSG_POWERDOWN/TMSG_RESTART` 先 `SetExitCode()` 再 Powerdown/Reboot，失败回退 `Stop()`，普通 `TMSG_QUIT` 保留 `Stop(EXITCODE_QUIT)`，不照搬上游把 `TMSG_QUIT` 改仅设退出码的行为，避免“退出不退出”。`CDBusMessage::SendSystem()` 仅在收到正常 reply 时返回非空，错误回复会返回 nullptr 并触发 `Stop` 回退。
- **R230 补丁 114**：`Capture()` 的 `memset` 已由 3 字节/像素修正为 4 字节/像素（整屏 `iWidth*iHeight*4`）；`viewport[2]/[3]` 作为宽高修复旧 `viewport[2]-viewport[0]` 错误；GL 错误检查与状态恢复顺序无新问题（仅通过补丁 120 修 `delete[]`）。
- **R230 补丁 116**：跳过 `PyDict_Clear/Py_Finalize` 不影响 `CApplication::Stop()` 中各插件子解释器的 `CPythonInvoker` 结束路径；无新的重复初始化/多次析构路径。
- **R228 `service.py`**：移除 `movieid` 后请求的 7 个 properties（title/tvshowid/showtitle/season/episode/channelnumber/file）均在 `List.Fields.All` 中；`make_item_key()` 对 movie/musicvideo/channel 使用顶层 `id` 兜底仍可生成键。
- **R228 补丁 110**：FastVFS HTTP 字幕扫描跳过判据 `CFastCurlFile::IsEligible(CURL(dynPath))` 对应完整播放 URL（含文件名/扩展名或 emby 端点/virtual iso 路径），与 FastVFS 实际接管条件一致；仅跳过该层已接管 URL 的父目录字幕枚举，未扩大到普通本地目录。
- **R228 evrepeat / udev**：补丁在 `EVIOCGREP` 返回 ENOSYS 时 `ret=0`，udev 规则只在 EV_REP 能力位存在时触发，均由 mock 覆盖。
- **R228/R229 上游补丁实际应用**：CoreELEC-settings 8 个脚本在精确上游源码上全部返回 0，补丁后全量 `py_compile` 通过；TinyPPI 0001–0006 在精确上游源码上全部可应用；R229 迁移标记只在旧 `web_enabled=false` 时写一次并改 true，后续用户关闭被尊重。
- **R231 皮肤**：33 个 `Default*.png` 均为非空 128×128 PNG；`Integer.IsGreater(ListItem.PercentPlayed,0)`/`PlayCount` 条件避免空值显示裸 `%`/“已观看”；`MyVideoNav.xml` 两个 `<onclick>Action(Info)</onclick>` 与补丁 117/119 配合。
- **R232 补丁 118 / sources.xml / 自检 20l**：ENOSYS/ENOTTY/EINVAL 被吞掉，其他 errno 保留 debug，open 失败仍 error；默认 `sources.xml` 含 `programs/files/games` 空节；20l 只看本次 `kodi.log`，旧 `kodi.old.log` 不会误报。
- **未改动项**：平台/环境探测类启动 debug（IPv4 bind、xkb、DBus UPower/ConsoleKit/UDisks、ALSA surround40/51/ELD、CBluray AACS/JAVA_HOME）保持既有结论，不属业务故障。

## 本地验证记录（2026-12-24，开发机）

- 干净 Kodi 基线 `e0614d7a6713369bbcfe42152223f1cdaec3dbf1` 按 101.50→102→…→118→119→120→dovi-cmv40 顺序 `patch -p1 --fuzz=0 --batch`：21/21 应用成功，`.rej/.orig` 0；应用后树确认含 `IsVideoInfoFolder` 且 `IScreenshotSurface.h`/`Picture.cpp` 各 1 处 `delete[] m_buffer;`。
- `sh -n packages/addons/script/dune-features/scripts/dune-selftest.sh` 通过；正/负/用户主动关闭三组 mock 通过。
- `scripts/smoke-test-dune`：`PASS=339 FAIL=0 SKIP=113`（SKIP 为无构建产物的镜像级判据；含 R227–R233 全部新旧断言与 R233 新 mock）。
- `scripts/lint.sh -v`：`FAIL=0 SKIP=1`（仅缺 aarch64 交叉工具链）；`scripts/verify-kdk --strict`：errors=0 warnings=0；`verify-skin-clean.py` PASS；`skin_audit.py --root packages/mediacenter/kodi-theme-bluray` 全部通过；`skin_button_contract.py` PASS（78 checks）。
- `scripts/ci-local.sh`：`FAIL=0 SKIP=7`（环境依赖缺失项）。
- `scripts/audit-extra-scope.sh`：脚本内 `python-ruff-FE9` 因本机缺 `python3 -m ruff` 模块、`dtb-consistency` 因 PATH 无 `dtc` 记 FAIL=2 SKIP=3；按同等命令改用 `/home/user/.local/bin/ruff check --select F,E9 $(sed -n 's/^py: //p' scripts/lint-scope.txt)` 输出 `All checks passed!`，改用 `/home/user/.build/dtc` 反编译并运行 `scripts/check-r219-dtb.py` 输出 `R219 六处 DTB 属性反编译核验 OK`（仅 dtc 自带 unit_address 警告）。
- `tools/emby-r146/compile_check_all.sh` 本机因缺 `sources/kodi/kodi-e0614*.tar.gz` 与含 `compile_commands.json` 的构建目录按设计 SKIP exit 3；真实交叉编译检查待 WB。
- **尚未 WB 构建，未真机复测**；beta88 需与尚未构建的 beta83–beta87 一并进入镜像验收。