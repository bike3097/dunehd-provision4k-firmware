# WB 交接：R242 / beta93 Emby 总开关与剧库（Juku）共存（并入未构建 beta93）

目标版本：`1.0.1R1beta93`（不新开 beta94）
版本变化：`skin.bluray 2.0.0~rc170 → 2.0.0~rc171`；`script.dune-control 1.0.15 → 1.0.16`；`dune-features 1.0.11`、`dune-selftest v6.3`、`plugin.video.filteredmovies 1.6.7 + 0009` 不变；Kodi 内置补丁仍 23 个（修订补丁 102、119）。

## 一、必做构建项

1. **重新编译 `kodi.bin`**（补丁 102 与 119 有改动）：
   - 补丁 102：新增 `emby.enabled` 设置、`CMediaSettings` 回调、`CEmbyService` 开关启停/取消/清理逻辑、39654–39659 字符串、`special://profile/emby_disabled` 标记。
   - 补丁 119：`IsVideoNavigationItem` 对 `item.IsPlugin()` 回退 `OnSelect`（剧库插件目录/播放不再误入原生详情页）。
   - 两个补丁均在 `emby-r168-base` 审计树上零 fuzz 应用；`EmbyService.cpp`/`MediaSettings.cpp` 已通过 g++ 语法检查；完整 Kodi 构建需 WB 机器确认。
2. **重新打包皮肤** `skin.bluray 2.0.0~rc171`（Settings/Home/Includes/SkinSettings/Variables/MyVideoNav XML、双语 strings.po 31872–31874、addon.xml、changelog.txt）。
3. **重新打包** `script.dune-control 1.0.16`（default.py、emby_writeback.py、system.d/dune-emby-writeback.service、双语 strings.po 30651/30804–30808、addon.xml）。
4. 核对镜像 `/etc/release-notes` 首行应为：`DuneHD / Tencent Aurora 4Pro 固件 1.0.1R1beta93（皮肤 2.0.0~rc171，dune-control 1.0.16，dune-features 1.0.11，dune-selftest v6.3）`。
5. 剧库插件仍独立安装，不放进镜像；用户侧继续使用清理版 `plugin.video.juku 0.81.4`。

## 二、构建后静态核对（镜像内）

- `packages/mediacenter/kodi-theme-bluray/files/addon.xml` 与 `package.mk` 均为 `2.0.0~rc171`；`script.dune-control/package.mk` 与 `addon.xml` 均为 `1.0.16`。
- 皮肤 `Settings.xml` list 55 首项含 `$VAR[EmbyEnabledLabelVar]` 与 `RunScript(script.dune-control,emby-toggle)`；`Home.xml` 含 70 个 `HomeNavButton` 与 7 个 `plugin.video.juku` 剧库直达按钮；`MyVideoNav.xml` 海报无 `aspectratio=scale`。
- `dune-control` `SLOT_OPTIONS` 含 `("juku", 30651)`；`emby_writeback.py` 含 `emby_disabled`/`is_emby_enabled`；`dune-emby-writeback.service` 含 `ConditionPathExists=!/storage/.kodi/userdata/emby_disabled`。
- Kodi 补丁总数仍 23，`kodi-102-native-emby.patch` 含 `emby.enabled` / `SetEnabled(bool enabled)` / `Task::Type::PURGE` / `STR_EMBY_DISABLED_STATUS`；`kodi-119...` 含 `if (item.IsPlugin())`。

## 三、真机验收清单（WB 构建后）

1. **Emby 开关**：设置→Emby 第 1 项显示 `Emby 开关：已开启（点击关闭）`；点击后提示关闭，列表项变 `已关闭（点击开启）`；等待数秒，影片/剧集页 Emby 条目消失（仅剩本地/非 Emby 内容）。
2. **关闭后后台状态**：`kodi.log` 无新的 `EmbyService: event listener connected`、无 `library sync` 进度；`ps` 无 Emby 线程相关异常；`/storage/.kodi/userdata/emby_disabled` 存在；`dune-emby-writeback.timer` 下一次触发期间 `emby_writeback.json` 时间戳不更新，或 service 因条件下跳过（`systemctl status dune-emby-writeback.service` 显示 condition skipped）。
3. **剧库切换**：保持 Emby 关闭、剧库插件已安装启用，按主页「影片」应进入剧库电影分类（`plugin://plugin.video.juku/?action=category&typeId=1&page=1`），按「剧集」进入剧库剧集分类（typeId=2）；剧库根菜单条目按 OK 进入剧库自己的二级源页/播放页，不再弹出 Kodi 原生视频详情页；返回键回主页。
4. **剧库直达槽位**：皮肤设置→底部导航任选一槽，选择框出现 11 项（含「剧库」）；选中后主页该槽显示剧库入口，按 OK 打开剧库主菜单；卸载/禁用剧库后按该入口进入「插件管理」。
5. **重新开启 Emby**：设置→Emby 点开关恢复 `已开启`；无需重新登录，日志出现 `EmbyService: master switch changed to enabled` 和全量同步，影片/剧集库重新出现；回写定时器恢复（`emby_disabled` 标记被删除）。
6. **回归**：Emby 开启时主页影片/剧集仍进入原 Emby 库，详情页、搜索插件、播放正常；剧库根菜单 16:9 缩略图不拉伸；Emby 2:3 海报比例正常；ES/详情页焦点链无异常。
7. **日志检查**：关闭/开启切换过程中无 ERROR/异常栈；`dune-control.log` 有 `EMBY toggle emby.enabled=false/true` 记录；回写脚本关闭状态不报错。