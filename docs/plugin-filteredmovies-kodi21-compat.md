# plugin.video.filteredmovies × Kodi 21.3 兼容性核查（rc126 / beta50）

核查对象：`plugin.video.filteredmovies` v1.6.3（forbxy，commit 对应 2026-12-06 的 Release Filtered Movies v1.6.3）
目标环境：CoreELEC 21.3 NG（Kodi 21.3 "Omega"），sc2 / S905X4-J，内核 4.9.269

结论：**兼容，可以直接装。** 四个层面逐项查过，没有需要改代码的地方。

| 层面 | 查法 | 结果 |
|---|---|---|
| 加载器声明 | 读 `addon.xml` 的 `<import addon="xbmc.python" version="3.0.0"/>` | 通过。Kodi 19+ 提供的 `xbmc.python` 都 ≥ 3.0.0，21.3 满足；扩展点用 `xbmc.python.script` + `<provides>executable</provides>`，`RunScript(插件id, ?mode=…)` 正是官方推荐写法 |
| Python 版本 | 18 个 `*.py` 全部用 `ast.parse(..., feature_version=(3,11))` 解析 | 全通过。没有 py2 残留（`print` 语句 / `urllib2` / `StringIO` / `iteritems` 全为零），也没有 3.12 才允许的语法（PEP 701 同类引号嵌套 f-string 等） |
| Kodi API 存活性 | 抽出全部 `xbmc*/xbmcgui*/xbmcvfs*/xbmcplugin*` 调用（43 处 `executebuiltin`、35 处 `xbmcgui.Window`、15 处 `getInfoLabel` 等），逐个对照 v21 文档；并查 v21 的 Python API 变更页 | 无移除项。v21 的变更只有新增（`InfoTagMusic.getSongVideoURL`、`InfoTagVideo.setVideoAssetTitle`、`ListItem.setInfo` 的 videoversion），没有删我们用的任何接口。`xbmcvfs.translatePath`（v19 起的正确写法）、`Player.setSubtitleStream / setAudioStream / getAvailableSubtitleStreams / showSubtitles`、`xbmcgui.getCurrentWindowDialogId`、`xbmc.executeJSONRPC`、`Monitor.waitForAbort` 均在册 |
| 导入级冒烟 | 写了一套 Kodi 21 形状的桩模块（`xbmc/xbmcgui/xbmcaddon/xbmcvfs/xbmcplugin`），把 12 个模块真 import 一遍 | 12/12 成功（含 `default.py`、`service.py`、`lib/window_handler.py`）。说明顶层没有缺失依赖、没有 import 期就炸的地方 |

## 皮肤侧的两处注意（已在 rc126 处理）

1. **弹窗只用核心字体 `font10 / font12 / font13`**，三个在我们 `Font.xml` 里都齐（4 套字体集都有），所以 `select_subtitle` / `select_audio` 走的那两个窗口（`Custom_1112_MediaSelect.xml`）字体没问题。
2. 插件另外几个**列表式**窗口（`Custom_1113_OSDSubtitleList.xml` / `1115_OSDAudioList` / `1116_SpeedSelect`）用的是 `font12_title`，这个字体名是 cpm 那套皮肤自定义的，我们原来没有。虽然当前主线不走这几个窗口（它们靠 `id=80000` 列表，本皮肤没有该控件），但一旦将来切过去就会掉字。**rc126 已在 `Font.xml` 四套字体集里补上 `font12_title`（与 `font12` 同款 24 号），并加了冒烟判据守住。**

## 不兼容的那套（对照组，结论不变）

`plugin.video.115` + `service.file115proxy`（feelfar v0.3.3.2）是 Python 2 代码：`import StringIO, gzip, urllib, urllib2`、
`urllib2.HTTPRedirectHandler`，依赖 `script.module.xbmcswift2`。在 Kodi 21（Python 3.11）里 import 就失败，
不是配置能救的，需要整份重写。所以 115 那条线在我们这台机器上没有现成插件可用。

## 上机验证顺序（建议）

1. 装 zip → 设定 → 插件 → 我的插件，确认列表里出现「Filtered Movies」且**没有被标成"不兼容"**（Kodi 会把 `xbmc.python` 版本不满足的插件灰掉，这一步就能验证加载器声明）；
2. 随便放一部片，点 OSD 字幕键，看是否弹 1112 选择器；
3. 插件设置里把选择器位置换成 `top_left` / `bottom_right` 各试一次，确认跟着走；
4. 若弹窗被播放页挡住，下一步就在点击前加 `Dialog.Close(all,true)`（代价是选完不回播放页）。