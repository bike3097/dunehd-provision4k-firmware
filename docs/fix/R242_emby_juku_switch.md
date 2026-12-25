# R242：Emby 总开关与剧库（Juku）共存兼容

日期：2026-12-25
基线：`bf487afead`（R241，beta93 源码未 WB 构建）；本轮继续并入待构建 beta93，不新开 beta94
版本：固件 `1.0.1R1beta93`、`skin.bluray 2.0.0~rc171`、`script.dune-control 1.0.16`、Kodi 内置补丁仍 23 个（修订补丁 102、119，不新增编号）

## 一、用户需求与结论

用户希望在不把剧库插件集成进固件的前提下，让 **原生 Emby** 与 **独立安装的剧库插件（plugin.video.juku 清理版 0.81.4）** 共存、各自正常使用，并给 Emby 增加独立开关以方便在 Emby 与剧库之间切换。

结论：需要同时改 **Kodi 点击回退补丁、原生 Emby 服务、dune-control、皮肤** 四处，缺一不可：

1. **剧库点击被吞/误弹原生详情页**：`MyVideoNav` 容器统一 `onclick=Action(Info)`；剧库根菜单/二级目录条目是带 `VideoInfoTag` 的 `plugin://` 目录，补丁 117/119 的 `IsVideoNavigationItem` 之前只对非 `HasVideoInfoTag` 的目录回退 `OnSelect`，导致剧库条目被送进 Kodi 原生 `DialogVideoInfo`，无法进入剧库自己的二级源列表/播放链路。
2. **剧库根菜单图片被拉伸**：剧库节点用 16:9 thumb 同时作为 poster，`MyVideoNav` 海报墙 `aspectratio=scale` 会把 16:9 图压进 2:3 海报框。
3. **剧库入口与 Emby 切换**：原皮肤底部 7 槽候选无剧库；原生 Emby 设置只有登录/同步/扫描/退出，没有停用开关，关闭 Emby 只能退出登录（会清会话文件并丢失凭据）。
4. **关闭 Emby 必须停全链路**：仅隐藏皮肤入口不够；C++ EmbyService 仍有后台同步、WebSocket 事件监听、服务器扫描线程、回写定时器与本地库条目，必须统一受 `emby.enabled` 控制。

## 二、改动明细

### 1. Kodi 补丁 119（`kodi-119-r233-video-group-nav-fallback.patch`）

- `IsVideoNavigationItem` 增补：`HasAddonInfo` 仍交给插件信息页；其余 `item.IsPlugin()` 一律视为导航项，`Action(Info)` 返回 false 后由既有补丁 117 分支回退 `OnSelect`。
- 效果：剧库目录（带 movie/tvshow 元数据）按默认 Select 进入下一级插件页面，可播放条目直接播放；Emby/Kodi 视频库条目仍按 `Action(Info)` 打开自定义 `DialogVideoInfo`。
- 补丁仍为第 19 个内置补丁，总数保持 23。

### 2. Kodi 补丁 102（`kodi-102-native-emby.patch`）

- 设置：`system/settings/settings.xml` 的 emby section 新增 `emby.enabled`（boolean，default=true，label/help 39654/39655）；`Settings.h` 增加 `SETTING_EMBY_ENABLED`；`Settings.cpp` 注册到 `CMediaSettings` 回调。
- 回调：`CMediaSettings::OnSettingChanged` 收到 `emby.enabled` 时调用 `CEmbyService::SetEnabled()`。
- `CEmbyService`：
  - 新增 `IsEnabled()`/`SetEnabled(bool)`、`m_enabled` 原子开关、`Task::Type::PURGE`、`QueuePurgeTask()`、`PurgeLibrary()`、`ReadEnabledSetting()`、`UpdateDisabledMarker()`。
  - `Start()` 读取设置并写/删 `special://profile/emby_disabled`；禁用时跳过后台同步和事件监听，队列一次 PURGE 自愈清理。
  - 禁用时：取消事件监听与服务器扫描（不阻塞 GUI 线程 join，线程谓词观察 `m_enabled` 退出）、清空排队任务、取消进行中的库同步/事件应用、清播放缓存，并由 PURGE 调用 `CEmbyLibrary::Purge()` 移除 `emby://` 库条目后刷新视频库。
  - 启用时：重新加载保存的 `emby_session.json`，启动事件监听并入队 `forceFull=true` 全量同步，重建被清理的 Emby 库。
  - `LoginAndSync`/`RequestSync`/`RequestServerScan`/回放地址解析/图片请求在关闭状态均有保护并提示 `Emby is disabled...`（39656）；`Logout` 仍可清理会话。
  - 会话文件不清除；不要求重新输入密码。`emby_disabled` 标记供 Kodi 之外的 systemd 回写服务读取。
- 新增英文字符串 39654–39659（开关、说明、禁用提示/通知/状态）；中文界面文案在皮肤 settings 与 dune-control 中提供。

### 3. `script.dune-control 1.0.16`

- 新增 `emby-toggle` 命令：`Settings.GetSettingValue/SetSettingValue` 读写 `emby.enabled`；读/写失败不假装成功，报 `切换 Emby 开关失败：<detail>`；成功后提示 30805/30806。
- `emby-sync` / `emby-status` / `emby` 菜单在关闭时直接拦截并提示 30804/30808。
- `SLOT_OPTIONS` 增加 `("juku", 30651)`（11 项，剧库位于「收藏」与「留空」之间），原生槽位选择面板可直接把任一底部槽设为剧库。
- `system.d/dune-emby-writeback.service` 增加 `ConditionPathExists=!/storage/.kodi/userdata/emby_disabled`，关闭状态定时器不启动回写。
- `emby_writeback.py` 新增 `is_emby_enabled()`/`default_disabled_marker_path()`，`sync_once()` 识别 `emby_disabled` 标记后返回 `status=disabled` 且不读写状态队列、不构造 API 客户端，防止手动/外部触发绕过开关；`status_text()` 显示关闭说明。
- 版本 1.0.15 → 1.0.16，`addon.xml` 中英文 changelog 同步；新增文案 30651、30804–30808（双语）。

### 4. 皮肤 `skin.bluray 2.0.0~rc171`

- `Settings.xml`：设置→Emby 列表（list 55）首项新增 `$VAR[EmbyEnabledLabelVar]` 开关项，点击执行 `RunScript(script.dune-control,emby-toggle)`；变量读 `System.GetBool(emby.enabled)` 显示 `Emby 开关：已开启（点击关闭）` / `已关闭（点击开启）`。
- `Home.xml` + `Includes.xml`：
  - `HomeNavButton` 新增 `act3/cond3` 条件动作参数（默认 noop/false，兼容旧 63 个按钮）。
  - 7 个槽位各新增剧库按钮（id 1164–1170，共 70 按钮）：`RunAddon(plugin.video.juku)`；未安装/未启用时 `ActivateWindow(AddonBrowser)`。
  - 7 个槽位的影片/剧集按钮：`SetProperty(media.root, ...)` 后，若 `System.AddonIsEnabled(plugin.video.juku) + !System.GetBool(emby.enabled)` 则打开剧库 `plugin://plugin.video.juku/?action=category&typeId=1|2&page=1`；否则打开原 `videodb://movies|tvshows/titles/`。条件互斥且穷举，Emby 开关即切换实际片库入口。
  - `HomeFocusTile` 7 个底座的焦点条件补 1164–1170；默认按钮排除列表补 `juku`（槽位 7 为精确匹配无需兜底）。
- `SkinSettings.xml`：7 个槽位兜底循环改为 `收藏 → 剧库 → 留空 → 默认`，未知值兜底列表补 `juku`。
- `Variables.xml`：`navSlotName1..7` 增加 `juku → 剧库` 分支；新增 `EmbyEnabledLabelVar`。
- `MyVideoNav.xml`：海报图（item/focused 两处）`aspectratio` 由 `scale` 改 `keep`，16:9 剧库菜单图不被拉伸，2:3 Emby 海报保持完整。
- 双语字符串 31872–31874（开关开/关、剧库）；版本 rc170 → rc171、`addon.xml` news 精简到 1500 字内并加 rc171 条目、`changelog.txt` 追加 rc171 段；`scripts/verify-skin-clean.py` HomeNavButton 计数 63 → 70。

### 5. 门禁与文档

- 新增 `tools/dune-control-r242/test_emby_switch.py`：离线校验 Emby 开关读写/失败回退、关闭状态 sync 拦截、回写标记门控与 pending 保留、槽位 11 项与 juku 写入、systemd 条件、补丁 102/119 与皮肤契约。
- `scripts/smoke-test-dune` 追加 R242 块并更新 rc171/11 项槽位断言。
- 本报告、`docs/wb-followup-R242.md`、beta93 发布说明与 README 同步。

## 三、兼容性边界（诚实说明）

- 剧库仍为**独立安装插件**，未集成进固件；本方案只让固件/皮肤/点击链路不冲突。清理版 0.81.4 原本即未写 Kodi 视频库，原生 Emby 已同步库条目不会被剧库删除。
- “Emby 关闭 → 移除 Emby 库条目”调用现有 `CEmbyLibrary::Purge`，只删除 `emby://` 条目与播放缓存；会话文件保留，Emby 服务端数据不受影响。重新开启时增量状态不足以重建被删行，因此强制全量同步（`forceFull=true`）。
- 剧库入口的「未安装/未启用回退插件管理」仅打开插件浏览器，不自动安装插件。
- Emby 开关默认开启，与既有行为一致；关闭后 `emby://` 播放/图片请求返回失败，正在播放中的已打开流不受影响。
- 若用户通过原生 `Settings.SetSettingValue`（JSON-RPC/核心设置页）改 `emby.enabled`，CMediaSettings 回调同样即时生效并写/删标记，不依赖皮肤。
- 剧库入口依赖插件固定 addon id `plugin.video.juku` 与链接参数 `action=category&typeId=...`；若未来上游改动路由参数，皮肤入口需同步修订。

## 四、验证结果

- `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray`：全部 PASS（xml 81 / info 129 / var 94 / include 577+ / po 263 / version 1 / focus 203，失败 0）。
- `python3 scripts/verify-skin-clean.py --root packages/mediacenter/kodi-theme-bluray`：PASS。
- `python3 scripts/skin_button_contract.py`：PASS（78 checks）。
- `python3 tools/dune-control-r242/test_emby_switch.py`：PASS。
- `python3 tools/dune-control-r207/test_p1.py`：15/15 PASS（既有 Emby 回写/规则/直播助手/播放器记忆回归）。
- `bash scripts/lint.sh -v`：PASS（Python 48 个、Shell、C、kdk 3.4.0 errors=0 warnings=0；aarch64 交叉 ASan 因工具链缺失按既有记录 SKIP）。
- 补丁验证：`kodi-102-native-emby.patch` → `105` → `117` → `119` 在干净 `emby-r168-base` 审计树上顺序零 fuzz 应用通过（4/4，无 .rej）；`EmbyService.cpp`、`MediaSettings.cpp` 用 Kodi 真实头文件与 g++（`-std=c++17 -DTARGET_POSIX -DTARGET_LINUX -fsyntax-only`）语法编译通过（rc=0）；补丁内 `system/settings/settings.xml` 通过 ElementTree 解析；`GUIWindowVideoBase.cpp` 改动经补丁应用和人工复核（本机缺 FFmpeg 头文件未完成完整编译）。
- `bash scripts/smoke-test-dune`：连续两轮 PASS=352 FAIL=0 SKIP=113（SKIP 为未构建镜像/真机的既有镜像级判据；R242 新增块 PASS，R210/R228/R233 历史版本断言同步到 rc171/263 条字符串/补丁 119 新结构）。
- 额外语法检查：81 个皮肤/插件 XML 文件 ElementTree 解析通过；dune-control 与皮肤 4 个 `strings.po` 通过 `msgfmt -c`（Kodi 内置英文字符串文件存在上游既有非标准关键字，未纳入本轮改动）。

## 五、未验证项 / WB 真机验收

- beta93 尚未 WB 构建：需重编 `kodi.bin`（补丁 102、119）、重打包 `skin.bluray 2.0.0~rc171` 与 `script.dune-control 1.0.16`，TinyPPI/FilteredMovies/dune-features/dune-selftest 不变。
- 真机需确认：
  1. 设置→Emby 首项显示 `Emby 开关：已开启（点击关闭）`，点击后变 `已关闭（点击开启）`；关闭后 Emby 影片从影片/剧集库消失，后台日志无 Emby 同步/事件重连，2 分钟回写定时器跳过（无新的 `emby_writeback.json` 更新）。
  2. 关闭 Emby 后主页「影片/连续剧」自动进入剧库电影/剧集分类；剧库根菜单点击进入二级页（不再弹原生详情页），可播放条目直接播放；底部任一槽设为「剧库」后可直接打开 plugin.video.juku 主菜单。
  3. 重新开启 Emby：无需重新登录，日志出现全量同步并恢复影片/剧集库条目；回写定时器恢复。
  4. 剧库根菜单 16:9 缩略图在海报墙中不被纵向拉伸；Emby 2:3 海报比例正常。