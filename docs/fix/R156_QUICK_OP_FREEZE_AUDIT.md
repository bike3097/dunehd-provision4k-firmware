# R156 快速连续操作卡死/无响应审计与修复（2026-12-19）

## 1. 反馈与审计范围

- 反馈：部分用户快速连续操作遥控器后，Kodi 界面卡死或停止响应，只能拔插电源。
- 审计范围：皮肤高频焦点/点击动作、播放 keymap、`script.dune-control` 播放命令、原生 Emby C++ 播放/服务热路径、系统启动/自检脚本。
- 说明：本次没有拿到卡死时的真机 `kodi.log` / `dune-control.log` / 内核日志，结论基于源码级审计、Kodi 21 Omega 源码行为核对和离线 mock 回归；真机长稳仍需 beta66 镜像验证。

## 2. 根因（按优先级）

### P0 根因 1：高频焦点联动调用 `Skin.SetString`，每次同步保存整个 `guisettings.xml`

Kodi 21 Omega `xbmc/interfaces/builtins/SkinBuiltins.cpp` 的 `SetString()` 在写入后**无条件**调用：

```cpp
CSkinSettings::GetInstance().SetString(string, params[1]);
CServiceBroker::GetSettingsComponent()->GetSettings()->Save();
```

即每次 `Skin.SetString(key,value)` 都会在 UI 线程同步序列化并落盘 `guisettings.xml`（慢速 eMMC / 同时 Emby 扫库或缩略图 I/O 时耗时更明显）。

原皮肤把**瞬时 UI 状态**也存成了 Skin.String，并放在高频焦点事件里：

- `Home.xml`：63 个入口按钮 `<onfocus>Skin.SetString(home.section,...)</onfocus>`；另有 21 处点击写 `media.root`。
- `Settings.xml`：5 个分类按钮 `onfocus` + `onclick` 写 `settings.cat`（共 11 处，含 onload 兜底）。
- 用户快速左右/上下移动焦点时，每按一次遥控键触发一次完整设置落盘；按压越快，待处理事件和同步 I/O 越积越多，表现为光标不跟手、长时间无响应，最后只能断电。

### P0 根因 2：播放 keymap 连按触发 `RunScript(script.dune-control,...)` 脚本风暴

`packages/mediacenter/kodi-theme-bluray/keymaps/zz-bluray-playback.xml` 把全屏/OSD 的 `back`、`skipplus/skipminus`、`pageplus/pageminus` 映射到 `RunScript(script.dune-control,back|next|prev|osdback)`。

- 每个按键事件会新起一个 Python 插件实例，原 `script.dune-control` 1.0.6 没有跨进程互斥/防抖。
- 快速连按可同时存在多个实例并发执行 `Player.Stop` / `VideoLibrary.GetEpisodes` / `Player.Open` / `Dialog.Close(all,true)` / `ReplaceWindow`；还可能叠加 `select` 模态框。
- `_playback_stop` 原本最多同步等待 3 秒；多个实例叠加等待进一步放大阻塞和窗口切换竞态。
- 停播路径还调用 `Skin.SetString(media.root, ...)` 和 `Skin.SetString(home.section, ...)`，同样触发同步设置保存。

### 已检查、暂未发现需改动的链路

- `dune_menu_log.py`：日志写入失败静默、文件轮转有上限，不是冻结来源。
- `script.dune-features` 的 `audio-hotplug.py`：JSON-RPC 等待有 30s 上限，不处于 UI 高频操作路径。
- 原生 Emby 补丁：`CEmbyFile::Open` 同步解析播放 URL，但客户端超时限制为 8 秒；图片请求 15 秒；后台服务单 worker 且有界退出。源码中未见无限循环或锁顺序反转；如后续仍有播放卡死，应优先取 Emby 超时日志再决定是否调整超时/异步化。
- 其余 `Skin.SetString`：`SkinSettings.xml`（125 处点击配置）、`MyVideoNav.xml`（19 处点击排序/菜单）、`Startup.xml`（13 处首启初始化）均为低频用户显式操作，不改为窗口属性以免丢失持久偏好。

## 3. 本轮修复

### 3.1 皮肤（`skin.bluray` rc138 → rc139）

- `Home.xml`：`home.section`/`media.root` 写入改为 Home 窗口内存属性：
  - `<onfocus>SetProperty(home.section,<值>,home)</onfocus>`
  - `<onclick>SetProperty(media.root,<值>,home)</onclick>`
  - 所有读取改为 `Window(home).Property(home.section)` / `Window(home).Property(media.root)`。
- `Settings.xml`：`settings.cat` 改存 Settings 窗口（10004）内存属性：
  - `SetProperty(settings.cat,<值>,settings)`；
  - 读取改为 `Window(settings).Property(settings.cat)`。
- `Variables.xml`：`HomeBgVar`、`HomeTintVar`、`MediaRootNameVar` 同步改读窗口属性。
- 窗口内存属性不落盘，生命周期覆盖窗口实例；瞬态联动视觉行为保持原样。

### 3.2 `script.dune-control` 1.0.6 → 1.0.7

- 播放命令增加**跨进程 `flock` 单实例锁**非阻塞获取：已有命令在执行时，后续重叠 `RunScript` 直接丢弃并返回，不再叠加窗口/播放器动作。
- 增加同类命令短防抖（monotonic 时间写入锁文件）：
  - `next/prev` 150ms；
  - `back/stop` 300ms；
  - `osdback` 250ms；
  - `episodes` 300ms。
- `_playback_stop` 等待上限 3 秒 → 2 秒，超时记录告警后继续导航，避免无限阻塞。
- `media.root`/`home.section` 写入改用 `xbmcgui.Window(10000).setProperty(...)`，停播路径不再同步写 `guisettings.xml`。
- 版本号：`addon.xml`、`package.mk`、中英文 changelog 同步 1.0.7。
- 说明：keymap 仍为每次按键拉起脚本，但并发已被压到 1 个且连按被丢弃；如后续真机仍有高频卡顿，可再评估常驻服务/原生 C++ 导航替代。

### 3.3 回归门禁

`scripts/smoke-test-dune`：

- 新增 R156 静态门禁：Home/Settings 不得再出现高频 `Skin.SetString`；窗口属性写入/读取完整；版本 1.0.7/rc139 同步；`dune-control` 含 flock、防抖和窗口属性写入。
- R124 播放导航 mock 增加锁/防抖并发用例：持锁时重叠 `back` 被丢弃、释放后同命令在 cooldown 内被丢弃、不同命令可执行、连续 `osdback` 第二发被丢弃。
- R96/25g 正则同步窗口属性读取形态。

## 4. 验证结果

| 检查 | 结果 |
|---|---|
| `python3 -m py_compile packages/addons/script/dune-control/default.py` | PASS |
| `Home.xml` / `Settings.xml` / `Variables.xml` XML 解析 | PASS |
| `./scripts/smoke-test-dune` | `PASS=256 FAIL=0 SKIP=112`（无镜像构建产物导致镜像级 SKIP） |
| `./scripts/lint.sh` | `FAIL=0 SKIP=1`；kdk `errors=0 warnings=0` |

## 5. 残留风险与 WB/真机验收建议

1. **必须用 beta66 真机镜像复核**：本机无构建产物/真机，无法直接复现和验证真实遥控器 key repeat 频率。
2. 建议真机回归脚本：
   - 主页：不进入任何功能，以最快频率左右切换 30 秒；观察是否仍卡顿；同时确认返回主页背景自动跟随焦点图标切换。
   - 设置页：进入设置菜单后快速上下切换分类 30 次，确认右侧面板实时联动且无卡顿。
   - 播放页：播放剧集时快速连按 `返回 / 上一集 / 下一集 / 停止 / OSD 返回`，确认不会弹出多个选集框、不卡死。
   - 混合场景：Emby 后台同步进行中，快速操作主页与播放页 10 分钟。
3. 若仍出现卡死，请保留并取回以下日志（注意脱敏）：
   - `/storage/.kodi/temp/kodi.log`
   - `/storage/.kodi/temp/log/dune-control.log`
   - `journalctl -b` / `dmesg`；
   - 记录卡死前最后操作路径、播放源（本地/Emby/SMB）、是否正在 Emby 扫库。
4. 由于瞬时 `home.section`/`settings.cat` 改为窗口内存属性，**重新启动 Kodi 后首次进入从默认分类/兜底背景开始**；这是有意的内存语义，不影响主题/导航槽位等用户偏好持久化。
