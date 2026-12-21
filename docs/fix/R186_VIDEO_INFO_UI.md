# R186 影片详情页 UI / 按键布局优化（参考 OPPO CINEMA 截图）

> R189 后续变更：详情页左上品牌已改为公共 `OppoWordmark`（192×30 官方比例字标）+ 本地化 `CINEMA` 标签，旧烘焙图 `detail_brand_oppo_cinema.png` 已删除；其余 R186 布局/按键/收藏逻辑仍有效。

## 目标

按用户提供的 OPPO CINEMA 影片详情页截图，重构 Kodi 皮肤 `DialogVideoInfo.xml`（窗口 12003）：全屏剧照 + 柔和渐变遮罩、左侧信息区（品牌/标题/评分年份类型/剧情/ISO 格式徽标/青绿播放胶囊/完整文件路径）、右上四枚圆角导航、底部分段进度条；同时修复模态详情页内按键跳转被拒与收藏按钮仅打开收藏夹的问题。

## 代码审计结论

1. **详情页为模态对话框**：`CGUIDialogVideoInfo` 继承 `CGUIDialog`（默认 `MODAL`）。Kodi `CGUIWindowManager::ActivateWindow_Internal` 在 `HasModalDialog(true)` 时会拒绝 `ActivateWindow` 并播放错误音，因此旧版右上导航 300–303 与收藏 61 直接 `ActivateWindow` 实际是死键。修复：所有跳转先 `Dialog.Close(all,true)` 再激活目标窗口。
2. **C++ 控件契约**：`CGUIDialogVideoInfo.cpp` 中 `CONTROL_IMAGE=3` 先判空后写图、`CONTROL_TEXTAREA=4` 必须存在（C++ `SetLabel` 写剧情）、`CONTROL_BTN_PLAY=8 / RESUME=9 / TRAILER=11 / DIRECTOR=13` 由 C++ 处理点击、`CONTROL_LIST=50` 缺失时 `GUI_MSG_LABEL_BIND` 安全忽略、`id=5` 存在会触发 C++ 切换 4/50 显隐。本轮按参考图移除小海报 3、演员栏 50，不放 5，保留 4/8/9/11/13。
3. **收藏按钮**：Kodi 皮肤无原生 toggle-favourite builtin；旧 61 只是打开 `FavouritesBrowser`。改为调用 `script.dune-control` 的 `favorite` 命令，通过 JSON-RPC `Favourites.AddFavourite`（Kodi 内部用 `CFavouritesService::AddOrRemove` 实现 toggle）真实加入/移出收藏；`script.dune-control` 未启用时回退先关闭详情页再打开收藏夹。
4. **路径与格式数据**：`VideoGUIInfo` 对视频库非目录项 `ListItem.Path` 只返回父目录，`ListItem.FilenameAndPath` 才是真实文件完整路径，故路径行使用 `VideoInfoPathVar`（`FilenameAndPath`→`Path`）；旧格式徽标优先 `VideoCodec` 会把参考图要求的 `ISO` 覆盖成编码，现改为扩展名优先映射大写（ISO/MKV/MP4/M2TS/TS/AVI/MOV/M4V/VOB/BDMV/WEBM），再编码，再介质类型。
5. **字体缺字**：`fzltdhk.ttf` 字符集不含 `▷` U+25B7（实测 fc-query），旧播放按钮 `▷` 会渲染空白；改用字体自带的 `→`（U+2192）作主行动前缀。
6. **内核原生 favorite 控件路线放弃原因**：本机缺少 FFmpeg/deps 头文件（`libavutil/crc.h` 等），`g++ -c GUIDialogVideoInfo.cpp` 无法完成编译验证（`/tmp/r186-compile/out.log`），因此不引入未编译验证的 C++ 核心补丁，改用皮肤 + 已有 `script.dune-control` Python 路线。

## 改动内容

1. `packages/mediacenter/kodi-theme-bluray/files/1080p/DialogVideoInfo.xml`
   - 全屏 fanart（`InfoFanartVar`）+ 顶/左/底三张柔和渐变遮罩替代旧硬切黑矩形；左上 `detail_brand_oppo_cinema.png` 字标；
   - 右上 4 枚 112×52 圆角玻璃导航（首页/收藏/搜索/设置），均先 `Dialog.Close(all,true)` 再跳转；
   - 左侧信息区：剧集季集副标题、clearlogo/回退 Clock 标题、`$VAR[VideoInfoMetaVar]`（★评分/年份/类型自动收敛）、剧情 textbox id=4（`80,446,780×136`）、`$VAR[VideoInfoFormatVar]` 圆角格式徽标、分级徽标（Mpaa 空则隐藏）；
   - 操作行 grouplist：`→ 播放`(8,228×72 青绿胶囊，失焦用 `ThemePlayButtonDimVar` 压暗青绿) → `续播`(9,176×72) → `选集`(60,176×72，先关模态再进季/集列表) → 心形收藏(61,72×72) → 返回(62,72×72) → 预告(11,168×72) → 导演(13,168×72)；按钮全部 `textoffsetx=0`，移除 kdk 报告冗余属性；
   - 完整文件路径（`$LOCALIZE[31803]` + `$VAR[VideoInfoPathVar]`）、技术规格 `$VAR[VideoSpecVar]`、底部分隔线与分段进度条。
2. `packages/mediacenter/kodi-theme-bluray/files/1080p/Variables.xml`
   - 新增 `VideoInfoMetaVar`、`VideoInfoFormatVar`、`VideoInfoPathVar`、`ThemePlayButtonDimVar`（OPPO `CC1F9E73` / 黑金 `CCA58B4B`）、`ThemeBadgeVar`（OPPO `CC2E6DA4` / 黑金 `CC8A6E36`）；
   - 删除死变量 `ListItemPosterVar`。
3. 新增 10 个皮肤贴图（`files/media/detail_*.png`）：品牌字标、心形/返回的常态与焦点态、圆角 chip、导航按钮底、左/顶/底渐变遮罩；ant texture 审计确认均被引用、无死文件。
4. `packages/addons/script/dune-control/default.py`、语言包、版本 `1.0.10`
   - 新增 `favorite` 命令及 `_favorite_thumb` / `_favorite_video_details` / `_resolve_favorite_target` / `_favorite_exists` / `_toggle_video_favorite` / `handle_favorite_command`；
   - 电影/单集按 DB 真实文件路径以 `media` 类型收藏；剧集/季以 `window=videos` + `videodb://tvshows/titles/...` 路径收藏；复用跨进程锁 `_acquire_playback_slot("favorite")`（冷却 0.35s）防连按；成功通知已加入/已移出/状态已切换，失败 L30632 错误通知；
   - en_gb / zh_cn 新增 30630–30633，`msgfmt --check` 通过。
5. 皮肤版本 `2.0.0~rc149`（`files/addon.xml`、`package.mk`、`changelog.txt`、`addon.xml <news>`）。
6. 门禁同步：`scripts/smoke-test-dune` 更新 1.0.9/rc148 旧版本断言并新增 34r186 回归（模态关闭顺序、C++ 契约控件、favorite onclick 六参、10 个贴图、变量/映射、dune-control favorite mock 全分支）；`dune-selftest.sh` 版本正则适配 `1.0.10`。

## 本轮验证

| 检查项 | 结果 |
|---|---|
| `ant -f verify/build.xml validate audit kdk`（连续 2 次 + 终验 1 次） | BUILD SUCCESSFUL；XML 81 项 PASS；audit info/var/include/texture/po/version/focus 全 PASS；kdk 3.4.0 `errors=0 warnings=0 muted=0` |
| `bash scripts/lint.sh -v` | PASS，`FAIL=0 SKIP=1`（Python py_compile/pyflakes/flake8/pylint/black/mypy、Shell bash/dash/shellcheck、C cppcheck/clang-tidy/ASan+UBSan 8 组、kdk 全通过；aarch64 交叉 ASan 因工具链未安装 SKIP） |
| `bash scripts/smoke-test-dune`（基线 + 连续复测） | `PASS=295 FAIL=0 SKIP=112`（含新增 34r186 回归；112 条为无构建镜像的镜像级判据 SKIP） |
| `python3 -m py_compile` / `msgfmt --check` | PASS |
| `git diff --check` | PASS |

本轮未改 C/C++ 源码，无新增内核补丁。

## 真机验收（需 WB 重新构建镜像）

1. 海报墙进入影片详情页，核对全屏剧照、左上品牌、右上四枚导航、左侧标题/评分年份类型/简介/ISO 徽标/青绿播放胶囊/完整路径/底部进度条与参考图一致；
2. 默认焦点在播放按钮，按 OK 正常播放；有续播进度时显示续播按钮；
3. 右上首页/收藏/搜索/设置四键均可跳转（不再按键无反应）；
4. 心形收藏：按一次提示「已加入收藏」，再按提示「已移出收藏」；到收藏夹核对影片确实加入/移除；
5. 剧集/季详情页：选集按钮进入对应季集列表；心形按剧集/季路径收藏；
6. 返回按钮关闭详情页回到海报墙；无 `▷` 豆腐块或缺字。
