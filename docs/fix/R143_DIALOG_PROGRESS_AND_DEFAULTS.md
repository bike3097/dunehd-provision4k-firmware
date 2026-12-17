# R143：Emby 添加影视库弹窗空白 + 重刷后默认英文/按键音未修复

## 1. 图片问题：Emby 添加影视库后弹窗只有亮蓝块 + 小「否」

> **R144 复核修正（2026-12-17 晚）**：截图中的发光蓝块与「否」按钮同时与旧版
> `DialogExtendedProgressBar.xml`（10151，800x200 @(560,440) + 按钮 190x44 @(1130,620)）
> 逐像素吻合。Emby Next Gen 的库同步进度使用 `xbmcgui.DialogProgressBG()` → 窗口 10151，
> 不是 10101。R144 已把 10151 改为右上角通知条（无遮罩/无按钮），Emby 直接后台同步服务器元数据；
> 本节对 DialogProgress(10101) 的契约修复仍然有效，继续保留。详见 `R144_EMBY_TOAST.md`。

### 症状（用户实机截图 2026-12-17）

安装 Emby 插件后添加影视库，点确定弹出：

- 深蓝设置页背景上，一块 800x200 左右的亮蓝色空白矩形；
- 右下角只有一个很小的胶囊描边按钮「否」；
- 没有标题、正文、进度条，也没有「确定/是」。

### 定位

按截图比例换算回 1920x1080 皮肤坐标：

| 元素 | 截图反推 | `DialogProgress.xml`（rc136） |
|---|---|---|
| 面板 | 800x200，约 @(560,440) | `SolidRect` 800x200 @(560,440) |
| 按钮 | 190x44，约 @(1130,620) | `button id="10"` 190x44 @(1130,620) |

Kodi 日志也有实锤：`kodi.old.log` 出现 `Control 11 in window 10101 has been asked to focus, but it can't`，
窗口 10101 即 `CGUIDialogProgress`，CPM 定制固件仍由 `DialogProgress.xml` 承载该窗口。
**这是进度对话框，不是确认框 DialogConfirm（10100）**；此前 R128/R134 一直改的是 DialogConfirm，
没有修到真正加载的文件。

### 根因

旧 `DialogProgress.xml` 只有面板和 id=10 按钮，Kodi `CGUIDialogBoxBase / CGUIDialogProgress` 写入的控件全缺：

| C++ 写入 | 控件 ID | 旧文件状态 |
|---|---|---|
| `SetHeading()` → 标题 | `1` label | **缺失** → 标题空白 |
| `SetText()/SetLine()` → 正文 | `9` textbox | **缺失** → 正文空白 |
| 取消按钮 | `10`（CONTROL_CHOICES_START） | 存在，但静态文案写死 `106`(否) 且无 id1 标题 |
| 进度条 | `20`（CONTROL_PROGRESS_BAR） | 使用了 slider 标签 `texturesliderbackground / texturesliderbar`，`progress` 控件不读取，且无 `<info>` → 不绘制 |

此外 `DialogExtendedProgressBar.xml`（窗口 10151，扫库/刮削进度）也误写成 20/10 按钮布局，
缺 Kodi `CGUIDialogExtendedProgressBar` 真正的控件 ID `30/31/32`，扫库进度同样不会显示。

### 修复

- `DialogProgress.xml` 按 Kodi 21.3 `GUIDialogBoxBase.h / GUIDialogProgress.cpp` 契约重写：
  窗口级 `depth=DepthDialog+` + 扁平绝对坐标（与 DialogConfirm 一致）；
  标题 `label id=1`、正文 `textbox id=9`、进度 `progress id=20`（`info=System.Progressbar` +
  `texturebg`/`midtexture`）、取消按钮 `button id=10`（`$LOCALIZE[222]` 取消）；
  面板 1000x420 @(460,330)，不再用 `SolidRect` include 传 `$VAR` 颜色，避免颜色解析异常。
- `DialogExtendedProgressBar.xml` 改右下角 690x170 状态面板，`id=30/31/32`。
- 皮肤版本 `2.0.0~rc136` → `2.0.0~rc137`：上次 R136 按钮整改没有 bump 版本号，
  CoreELEC 增量编译按包版本缓存可能不重编 `kodi-theme-bluray`，刷机后仍是旧皮肤内容。
- `scripts/smoke-test-dune` 新增 §32 控件契约断言；`dune-selftest.sh` 20d 增加线上诊断。

## 2. 默认仍英文 + 按键音：旧标记永久跳过

### 根因

`cn-defaults-heal.py` 旧版逻辑：

```python
if os.path.exists(MARKER_R64): return
if os.path.exists(MARKER_R72): return
```

标记在 `/storage/.config/`，刷机/OTA 保留 `/storage` 时旧标记一直在。
即使 guisettings 又回到英文/按键音默认值，脚本也永远跳过；且旧 R64 写入后没有移除 `default="true"`，
Kodi 读取时仍可能把它当默认项。

### 修复（R143）

- 新增 R143 迁移标记 `.cn-defaults-r143-selfheal-v2`：**不存在时强制收敛一次**所有目标
  guisettings（含 `.kodi.FAILED`、`.kodi-data.persist` 副本），写完标记后不再强制；
- 此后**每次开机**执行 `default_only` 自愈：只修节点缺失或 Kodi 标 `default="true"`（用户从未改过）的项，
  用户手改过的语言/按键音/字体一律保留；
- 改写时移除 `default="true"`，下次不会再误判；
- 目标值：`locale.language=resource.language.zh_cn`、`lookandfeel.font=Default`、
  `locale.use24hourclock=true`、`audiooutput.guisoundmode=0`、`audiooutput.guisoundvolume=0`、
  `bluray.playerregion=3`。

## 3. 验证

- `scripts/smoke-test-dune`：§32 进度对话框 XML 契约 + cn-defaults-heal 旧标记/强制迁移/后续尊重用户；
- `scripts/lint.sh`；`dune-selftest.sh` 静态检查；
- 需 builder 重新编译皮肤包（版本 rc137）+ 镜像后真机验证：
  Emby 添加影视库 → 弹窗应有标题/正文/进度条/取消按钮；重刷保留 `/storage` 后默认为中文、无按键音。