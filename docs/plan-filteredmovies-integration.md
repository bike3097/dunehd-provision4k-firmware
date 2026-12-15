# 播放页字幕/音轨接 filteredmovies 插件：开发方案（rc125 / beta49）

> 起因：核对「203 那个 115 插件」时把 `plugin.video.filteredmovies`（forbxy，v1.6.3，2026-12-06）
> 源码拉下来读了一遍，发现我们皮肤对它的调用方式用错了接口 —— 现在 `onfocus` 调的
> `?mode=populate_subtitle_list` 只是往 **id=80000 的列表控件**里塞条目（cpm / estuary-search
> 那套皮肤在 OSD 里画了这个列表），我们 80 个 XML 里没有 80000，所以每次只是空跑一趟 + 往 klog 写日志。
>
> 插件给皮肤的正式入口是 `?mode=select_subtitle` / `?mode=select_audio`：弹它自带的模态窗
> （window 1112，`Custom_1112_MediaSelect.xml` + 背景图都在 addon 里，只用到核心字体 `font12`，
> **和皮肤解耦**），一个窗口里 Tab 切字幕/音轨、显示当前选中、位置和透明度可在插件设置里调。

---

## 一、设计口径

| 项 | 取值 |
|---|---|
| 字幕键（底部 `70011`） | 装了插件 → `RunScript(plugin.video.filteredmovies, ?mode=select_subtitle)`；没装 → 退回 Kodi 原生 `ActivateWindow(osdsubtitlesettings)` |
| 音轨行（更多浮层 `70010`） | 同上，`?mode=select_audio` / 退回 `ActivateWindow(osdaudiosettings)` |
| 判定方式 | 皮肤层 `System.HasAddon(plugin.video.filteredmovies)`，**两条 onclick 条件互斥**（Kodi 对 `onclick` 是"条件为真的全执行"，不是取第一条，所以必须互斥，不能靠顺序） |
| 空跑预取 | 删掉 `populate_subtitle_list` / `populate_audio_list` 的 `onfocus` —— 本皮肤没有 80000 列表，这两调用只会写日志 |
| 画质三档 | **不接插件**。读源码确认 `set_vs10_mode&target_mode=` 内部就是 `Action(vs10.x)` + 一条 toast，直接指定时不校验片源支持，接上只多一条提示、多一个依赖，不接 |
| 倍速 / 片头片尾 / 重启接口 | 本轮不做（见第三节） |

## 二、变更清单

### P0 调研（已完成）
- [x] P0-1 拉源码核对两条入口的真实行为（`default.py` 里 `populate_*` 找 80000、`select_*` 走 window_handler 弹 1112）
- [x] P0-2 确认参数解析：`RunScript(addon, ?mode=xxx)` 与 `RunScript(addon, 0, ?mode=xxx)` 两种写法都能进 `router`
- [x] P0-3 确认插件弹窗自包含：`resources/skins/Default/1080i/Custom_1112_MediaSelect.xml` 只引用核心字体 `font12`，不 `<include>` 皮肤文件
- [x] P0-4 确认本皮肤无 id=80000 控件（`grep 80000 files/1080p/*.xml` 为空）
- [x] P0-5 打可安装 zip（`plugin.video.filteredmovies/addon.xml` 结构，176 个文件）备用

### P1 皮肤改造
- [x] P1-1 `Includes.xml` 的 `OSDIconButton` 增两个参数：`onclick2` / `onclick2_vis`，并把原 `<onclick>$PARAM[onclick]</onclick>` 加条件门 `$PARAM[onclick_vis]`（默认 `true`，对所有既有按钮零影响）
- [x] P1-2 `VideoOSD.xml` 底部字幕键 `70011`：`onclick2` = select_subtitle（插件在）、`onclick` = 原生窗口（插件不在）、`onclick_vis` 取反条件；去掉 `onfocus` 预取
- [x] P1-3 `VideoOSD.xml` 更多浮层音轨行 `70010`：两条互斥 `onclick`（select_audio / osdaudiosettings）；去掉两条 `onfocus`
- [x] P1-4 冒烟新增 §29 四条判据（互斥条件、兜底仍在、皮肤内不再出现 `populate_*`、画质仍是 `Action(vs10.*)`）

### P2 不做（写清理由）
- [x] P2-1 不加「倍速」浮层行 —— 203 没有这个键，且 Kodi 原生 OSD 已有倍速
- [x] P2-2 不加片头片尾 `record_skip_point` —— 需要手动打点，属另一个功能
- [x] P2-3 不把 `restart_linux_kodi` / `reboot_from_nand` 放播放页 —— 误触风险，留在设置页
- [x] P2-4 画质三档不接 `set_vs10_mode` —— 理由见口径表

### P3 校验与提交

> 实施记录：`Includes.xml` 的 `OSDIconButton` 增 `onclick_vis`（默认 true）/ `onclick2` / `onclick2_vis`（默认 false），
> 输出段变为「插件条件段 + 原生条件门」，对既有按钮零影响；`VideoOSD.xml` 字幕键与音轨行改互斥双路径，
> 删掉两条 `populate_*` 空跑。冒烟新增 §29 四条。校验：audit 8 项全 PASS、ant BUILD SUCCESSFUL、smoke PASS=153 FAIL=0 SKIP=103。
- [x] P3-1 `skin_audit.py` 8 项全 PASS
- [x] P3-2 `ant -f verify/build.xml` BUILD SUCCESSFUL
- [x] P3-3 `scripts/smoke-test-dune` FAIL=0
- [x] P3-4 版本 `2.0.0~rc125` / `1.0.1R1beta49` + release-notes
- [x] P3-5 git 提交并推送 `coreelec-21-cpm`
- [x] P3-6 本文件逐项打钩

## 三、风险与上机点

1. **互斥条件的写法**是这次唯一的坑：`onclick` 在 Kodi 里是"所有条件为真的都执行"，不是"取第一个"。所以插件段与原生段必须写成 `System.HasAddon(...)` / `!System.HasAddon(...)` 一对，不能靠先后顺序。
2. **弹窗层级**：插件窗是 `type="dialog"` 的 doModal，从 OSD（12901）里唤起时能否正常压在 OSD 之上、关闭后 OSD 是否还在，只能上机看。若被 OSD 挡住，改法是在 `onclick_pre` 里先 `Dialog.Close(all,true)`（代价是这次选完不会自动回 OSD）。
3. **未装插件时零变化**：兜底段就是原来那个 Kodi 原生窗口，所以不装插件的机器行为与 rc124 完全一致。

## 四、附录：115 网盘那套插件的结论（本轮不做，仅记录）

`plugin.video.115`（feelfar，v0.3.3.2）+ `service.file115proxy`（本地代理，默认端口 6227，fake115 同源思路）
是 B 站那个「OPPO 115 插件」在 Kodi 侧对应的实现，但**整套是 Python 2**（`import StringIO, gzip, urllib, urllib2`、
`urllib2.HTTPRedirectHandler`），依赖 `script.module.xbmcswift2`。Kodi 21 是 Python 3.11，装上去会直接 ImportError 起不来。
结论：这三台机器上 115 这条路没有可用现成插件，继续走 Emby。