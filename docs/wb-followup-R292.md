# WB 交接单：R292 多实例插件隐藏空设置入口、IPTV 插件设置直开真实实例（下一版 beta126）

> 基线：远端最新 `coreelec-21-cpm` `922299e029`（beta125，R291 X10.6.1 兼容移植已占用 137/138 补丁号）。R292 补丁号为 `kodi-139`，基于该基线集成，无编号冲突。

## 交付内容

- 新增 Kodi 内置补丁：
  `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-139-r292-addon-settings-visible.patch`
  （第 38 个内置补丁，位于 `kodi-138-r291-stereo-gui-thread.patch` 之后），改 3 个文件：
  - `xbmc/addons/gui/GUIDialogAddonSettings.cpp` / `.h`：
    - 新增 `HasVisibleSettings(addon, instanceId)`：在 `addon->HasSettings(instanceId)` 基础上，
      遍历 `GetSettings(instanceId)->GetSettingsManager()->GetSections()`，仅当某 section 的
      `GetCategories(SettingLevel::Expert)` 非空才认为有用户可见设置（Internal=4 隐藏迁移项不计入）；
    - `ShowForSingleInstance()` 改用 `HasVisibleSettings()`，避免再进入只显示「无可用类别」的空设置页；
    - `ShowForMultipleInstances()` 仅在 `HasVisibleSettings(addon, ADDON_SETTINGS_ID)` 为真时才添加
      「编辑插件设置」（10013）；
    - 新增公开静态 `ShowForInstance(addon, instanceId)`：校验 `instanceId` 在
      `GetKnownInstanceIds()` 中且有可见设置后，用 `ShowForSingleInstance(addon, true, instanceId)`
      打开指定实例。
  - `xbmc/interfaces/builtins/AddonBuiltins.cpp`：
    - `Addon.OpenSettings(addonId [, instanceId])` 支持可选第二参数（十进制实例 ID，`StringUtils::IsInteger`
      校验且 > 0）；有效时调用 `ShowForInstance` 直开该实例，失败/参数非法/实例不存在时回退
      `ShowForAddon(addon)`；不传第二参数时行为不变。
- 修改皮肤：
  `packages/mediacenter/kodi-theme-bluray/files/1080p/Settings.xml`（打包到
  `/usr/share/kodi/addons/skin.bluray/1080p/Settings.xml`）中「IPTV 源设置」动作：
  `Addon.OpenSettings(pvr.iptvsimple)` → `Addon.OpenSettings(pvr.iptvsimple,1)`。
  - `设置 → 直播电视 → IPTV 源设置` 一次确认直接进入实例 1 的真实 IPTV 设置（名称/启用/M3U URL/EPG 等），
    不再先弹多实例选择框，也不会误选「编辑插件设置」看到「无可用类别」；
  - 实例 1 不存在（用户新增多个实例后删除 1）时核心自动回退多实例选择框；
  - 插件浏览器的「配置」仍走 `ShowForAddon` 多实例选择框（可添加/删除/编辑配置），但不再有空的
    「编辑插件设置」。
- 根因：`pvr.iptvsimple 21.11.0` 是多实例设置插件，add-on 级别 `resources/settings.xml` 只剩隐藏
  `<level>4</level>` 旧配置迁移定义（`SettingsMigration.cpp` 迁移旧版配置需要这些定义，不能删除）；
  Kodi 的 `CAddon::HasSettings(ADDON_SETTINGS_ID)` 对只有隐藏定义的 add-on 仍返回 true，
  `ShowForMultipleInstances` 因此加入「编辑插件设置」，而设置窗口 `SetupView()` 用
  `GetCategories(GetSettingLevel())` 只显示 Basic..Expert，Internal(4) 永不显示 →「无可用类别」。
- 门禁：`tools/emby-r146/compile_check_all.sh` 已登记 `P_R292`、38 个补丁计数与 `--fuzz=0` 应用/编译检查；
  `scripts/smoke-test-dune` 已更新 R205 皮肤断言为 `Addon.OpenSettings(pvr.iptvsimple,1)`、补丁计数断言为 38，
  并新增 R292 门禁；本地 smoke `PASS=393 FAIL=0 SKIP=113`，补丁零 fuzz dry-run 通过。
- 文档：`docs/fix/R292_iptv_addon_settings_empty_visible.md`。

## 构建要求

- 本修复包含 Kodi C++ 补丁，**必须重新编译 `kodi.bin`**；请把
  `kodi-139-r292-addon-settings-visible.patch` 加入 Kodi 补丁序列（第 38 个，紧跟
  `kodi-138-r291-stereo-gui-thread.patch`），基于 beta125（含 R291 两项 X10.6.1 兼容补丁）一起打包生成 beta126 镜像；
- 构建前请运行 `bash tools/emby-r146/compile_check_all.sh`，确认 38 个补丁零 fuzz 应用且
  `GUIDialogAddonSettings.cpp`、`AddonBuiltins.cpp` 真实交叉编译通过（VM 上无 Kodi 源 tar 与
  build 目录，本机只做了 `patch --dry-run --fuzz=0` 和头文件/符号人工核对）；
- 打包回执请确认：
  - 镜像内 `kodi.bin` 已包含 R292 补丁（`GUIDialogAddonSettings::ShowForInstance` /
    `HasVisibleSettings` 逻辑）；
  - `/usr/share/kodi/addons/skin.bluray/1080p/Settings.xml` 中「IPTV 源设置」动作为
    `Addon.OpenSettings(pvr.iptvsimple,1)`；
  - `/usr/share/kodi/addons/pvr.iptvsimple/resources/settings.xml` 仍保留原隐藏迁移定义（未被删除/改空）。

## 真机验收（beta126）

1. 主界面进入 `设置 → 直播电视 → IPTV 源设置` 按 OK：应直接打开真实 IPTV 设置页（当前项为「名称」，
   可继续向下看到「启用」「位置」「- M3U播放列表URL」「- 缓存 m3u 到本地储存」「起始频道序号」「EPG」等），
   不出现「无可用类别」，也不先弹多实例选择框；原 M3U/EPG 配置和播放列表应保持可用。
2. 进入设置 → 插件 → 我的插件 → PVR 客户端 → IPTV Simple Client → 配置：选择框只应有
   「添加插件配置」「编辑 "Migrated Add-on Config" [启用]」「取消」，不应再有「编辑插件设置」；
   默认焦点在实例项，按 OK 应进入真实 IPTV 设置页。
3. 在选择框选「添加插件配置」：应仍能新增第二个配置并进入其设置；保存后返回选择框可见两个实例，
   并出现「删除插件配置」；删除实例 1 后，再走「IPTV 源设置」应回退到多实例选择框而不是报错/死键。
4. 切换 IPTV 直播、频道列表、EPG、回放左右键（R290）均正常，`/storage/.kodi/temp/kodi.log` 无新增
   error/warning（尤其无 `failed to initialize addon settings`、`asked to focus`）。

## 当前 beta124 运行态

- beta124 真机已完成 UI 复现（`Addon.OpenSettings(pvr.iptvsimple)` → 选择框 Up 到「编辑插件设置」→ OK →
  窗口 10140 当前控件「无可用类别」；Down 到「编辑 "Migrated Add-on Config" [启用]」→ OK → 真实设置页
  当前控件「名称」→「启用 (*)」→「- M3U播放列表URL」等）；
- 真机临时 bind-mount 反证已测完并清理：`umount`、删除 `/storage/r291_test`、重启 `kodi.service`，
  原 `resources/settings.xml` 恢复 14,070B、无残留挂载、Kodi 回主界面；
- beta124 未改任何运行文件，R292 需等 beta126 打包后正式生效。
