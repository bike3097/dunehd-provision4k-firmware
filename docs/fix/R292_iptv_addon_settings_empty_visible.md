# R292：多实例插件隐藏空设置入口，IPTV 插件设置直开真实实例（修复「无可用类别」）

> 基线与编号：本修复已基于远端最新 `beta125`（`922299e029`，含 R291 X10.6.1 兼容移植两项补丁 `kodi-137-r291-bluray-refresh-title.patch`、`kodi-138-r291-stereo-gui-thread.patch`）重新集成为 **R292**，新增第 38 个内置补丁 `kodi-139-r292-addon-settings-visible.patch`；此前本地未推送的 R291 IPTV 修复提交 `e9cb735286` 仅作备份保留在本地分支 `backup/r291-iptv-settings`。

## 现象（beta124 真机，2027-01-01）

用户反馈 Kodi 设置 → 直播电视 → **IPTV 源设置** 相关入口进入 IPTV Simple Client 插件设置后，窗口只显示 **「无可用类别」**，左下角为「高级」，底部提示「尝试改变设置级别以查看更多类别和设置。」，没有任何可配置项（附图窗口 10140，当前控件标签 `无可用类别`）。

真机 `1.0.1R1beta124` 上 `pvr.iptvsimple 21.11.0`、`skin.bluray 2.0.0~rc175`、Kodi 21.3（`e0614d7a6713369bbcfe42152223f1cdaec3dbf1`）。

## 根因

1. **IPTV Simple 21.11.0 是多实例设置插件**

   - `/usr/share/kodi/addons/pvr.iptvsimple/addon.xml`：`version="21.11.0"`，依赖 `kodi.binary.instance.pvr` 8.2.0/8.3.0；
   - `/usr/share/kodi/addons/pvr.iptvsimple/resources/instance-settings.xml`（37,667B）：真正的 IPTV 设置定义（名称、启用、M3U 播放列表 URL、缓存、起始频道序号、EPG、录制等）；
   - `/storage/.kodi/userdata/addon_data/pvr.iptvsimple/instance-settings-1.xml`（5,370B）：真机当前实例 1，名称 `Migrated Add-on Config`，启用 true，`m3uUrl=http://192.168.1.9:8088/jiangsu_flow.m3u8`、`epgUrl=http://192.168.1.9:8088/epg_guide.xml`、`numberByOrder=true`；
   - `/usr/share/kodi/addons/pvr.iptvsimple/resources/settings.xml`（14,070B）：旧的 add-on 级别 `settings.xml`，第 1 段注释明确写着这是 multi-instance 之前的旧配置迁移定义，全部设置均为隐藏级别 `<level>4</level>`（Internal）。

2. **Kodi 把只有隐藏迁移定义的 add-on 级别设置当成「有设置」**

   - `xbmc/addons/gui/GUIDialogAddonSettings.cpp::ShowForMultipleInstances()`：
     `if (addon->HasSettings(ADDON_SETTINGS_ID))` 成立时把「编辑插件设置」（10013）加入选择框；
   - `CAddon::HasSettings()` → `LoadSettings()` + `CAddonSettings::HasSettings()`：只要解析出 add-on 级别设置定义就为 true，隐藏的 `<level>4</level>` 迁移项也算；
   - 但 `CGUIDialogSettingsBase::SetupView()` 用 `section->GetCategories((SettingLevel)GetSettingLevel())` 过滤类别，`SettingLevel` 为 Basic=0、Standard=1、Advanced=2、Expert=3、Internal=4，**Internal(4) 永不在用户界面显示**，于是进入后 `m_categories` 为空，只显示占位类别「无可用类别」；
   - 真机用「只含空 `<section>` 的合法 settings.xml」做临时绑定测试时该入口仍然存在，说明仅删空/清空 XML 定义不能消除入口，必须按「用户可见类别」判断。

3. **为什么不能直接删除 `resources/settings.xml` 的隐藏定义**

   IPTV Simple 源码（tag `21.11.0-Omega`）`src/iptvsimple/utilities/SettingsMigration.cpp` 通过 `kodi::addon::CheckSettingString/Int/Float/Boolean` 读取 add-on 级别旧 `settings.xml` 的值，再迁移到实例设置；若实例设置里的 `kodi_addon_instance_name` 非空则跳过迁移，迁移成功后实例名称写为 `Migrated Add-on Config`。因此这些隐藏定义必须保留，否则旧版（multi-instance 之前）升级用户无法迁移配置。

4. **皮肤入口 `Addon.OpenSettings(pvr.iptvsimple)` 只能呼出多实例选择框**

   `packages/mediacenter/kodi-theme-bluray/files/1080p/Settings.xml`「IPTV 源设置」条目的动作是 `Addon.OpenSettings(pvr.iptvsimple)`；Kodi 的 `AddonBuiltins.cpp::AddonSettings()` 只读取 `params[0]` 后调用 `ShowForAddon()`，多实例插件必然先弹选择框（框内有「添加插件配置」「编辑插件设置」「编辑 "Migrated Add-on Config" [启用]」）。用户如果选中「编辑插件设置」就会掉进上面的「无可用类别」空页面。

## 修复

### 1. Kodi 核心补丁：`kodi-139-r292-addon-settings-visible.patch`

新增第 38 个内置补丁 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-139-r292-addon-settings-visible.patch`，改 3 个文件：

- `xbmc/addons/gui/GUIDialogAddonSettings.cpp`
  - 新增匿名辅助 `HasVisibleSettings(addon, instanceId)`：先要求 `addon->HasSettings(instanceId)`，再遍历 `addon->GetSettings(instanceId)->GetSettingsManager()->GetSections()`，只要任一 `section->GetCategories(SettingLevel::Expert)` 非空就返回 true。`Expert` 是最高用户可选级别（Basic..Expert），Internal(4) 隐藏定义不计入；判定逻辑与设置窗口 `SetupView()` 的 `GetCategories(GetSettingLevel())` 一致，并覆盖用户把设置级别切到最高（高级/专家）后可见的所有项。
  - `ShowForSingleInstance()` 把入口条件由 `addon->HasSettings(instanceId)` 改为 `HasVisibleSettings(addon, instanceId)`，任何插件/实例都不再进入只有「无可用类别」的空设置页；无可见设置时仍弹原有「该插件不支持设置」提示。
  - `ShowForMultipleInstances()` 把添加「编辑插件设置」（10013）的条件由 `addon->HasSettings(ADDON_SETTINGS_ID)` 改为 `HasVisibleSettings(addon, ADDON_SETTINGS_ID)`；隐藏迁移项不再生成这个空入口。
  - 新增公开静态方法 `ShowForInstance(addon, instanceId)`：拒绝 `ADDON_SETTINGS_ID`（0），要求 `instanceId` 在 `addon->GetKnownInstanceIds()` 中且 `HasVisibleSettings()` 为真，然后调用 `ShowForSingleInstance(addon, true, instanceId)`；实例不存在/已删除/无可见设置时返回 false，由调用方回退。
- `xbmc/addons/gui/GUIDialogAddonSettings.h`
  - 声明 `static bool ShowForInstance(const ADDON::AddonPtr& addon, ADDON::AddonInstanceId instanceId);`。
- `xbmc/interfaces/builtins/AddonBuiltins.cpp`
  - `AddonSettings(params)` 支持可选第二参数 `params[1]`（实例 ID，十进制整数）：`StringUtils::IsInteger` 校验且 `atoi > 0` 时调用 `CGUIDialogAddonSettings::ShowForInstance(addon, instanceId)`，成功直接进入该实例真实设置；参数非法、实例不存在或打开失败时回退 `ShowForAddon(addon)`；
  - 只传 `params[0]` 时行为与之前完全一致，不影响其他插件和 `Addon.OpenSettings(addonId)` 调用方。

### 2. 皮肤入口直开实例 1

`packages/mediacenter/kodi-theme-bluray/files/1080p/Settings.xml`（打包到 `/usr/share/kodi/addons/skin.bluray/1080p/Settings.xml`）第 426 行附近，把：

```xml
<onclick condition="System.AddonIsEnabled(pvr.iptvsimple)">Addon.OpenSettings(pvr.iptvsimple)</onclick>
```

改为：

```xml
<onclick condition="System.AddonIsEnabled(pvr.iptvsimple)">Addon.OpenSettings(pvr.iptvsimple,1)</onclick>
```

- `Settings → 直播电视 → IPTV 源设置` 一次确认直接进入实例 1 的真实 IPTV 设置（名称、启用、M3U URL、EPG、录制等），不再先弹多实例选择框，也就不会遇到「编辑插件设置 → 无可用类别」；
- 若实例 1 被用户删除（Kodi 只允许在多于 1 个实例时删除，且迁移默认实例 ID 就是 1）或没有可见设置，`ShowForInstance` 返回 false，核心自动回退 `ShowForAddon` 选择框，不会死键；
- 新增配置/管理多个配置仍可通过插件浏览器的「配置」（`ShowForAddon` 多实例选择框）完成：选择框现在只剩「添加插件配置」「编辑 "Migrated Add-on Config" [启用]」（多实例时加「删除插件配置」）「取消」，不再有空的「编辑插件设置」。

### 3. 未改动项

- 未删除/修改 IPTV Simple 的 `resources/settings.xml` 隐藏迁移定义，保留旧版配置迁移能力；
- 未修改用户 `instance-settings-1.xml`、`settings.xml`、`guisettings.xml`，M3U/EPG 配置原样保留；
- 未修改 `FullscreenLiveTV` keymap、PVR 核心、皮肤其他条目。

## 验证

### 静态验证

- 用 Kodi 21.3 Omega 源码树 `xbmc-21.3-Omega`（审计副本）对补丁做零 fuzz dry-run：
  `patch -p1 --fuzz=0 --batch < kodi-139-r292-addon-settings-visible.patch` 三个文件全部检查通过；
- 检查 `HasVisibleSettings` 引用的 `GetSettingsManager()`（`CSettingsBase` public）、`GetSections()`、`GetCategories(SettingLevel::Expert)`、`GetKnownInstanceIds()`、`StringUtils::IsInteger()` 与 `SettingLevel.h` 枚举可见性，并显式补充 `<algorithm>`（`std::find`）与 `<cstdlib>`（`std::atoi`）头文件；
- `tools/emby-r146/compile_check_all.sh` 更新为 38 个内置补丁：新增 `P_R292`、补丁存在性列表、`--fuzz=0` 应用步骤（位于 `P_R291_B` 之后）与 `compile_check.py --patch "$P_R292"`，补丁顺序 `P_R291_B < P_R292`；
- VM 无 `sources/kodi/kodi-e0614*.tar.gz` 与 `build.*/compile_commands.json`，`compile_check_all.sh` 在本机按设计 SKIP，真实交叉编译需由 WB 构建完成；
- `scripts/smoke-test-dune`：更新 R205 皮肤断言为 `Addon.OpenSettings(pvr.iptvsimple,1)`，更新全部补丁计数断言为 38，新增 R292 门禁（见文末）。
- 本地 `bash scripts/smoke-test-dune`：`PASS=393 FAIL=0 SKIP=113`（113 条镜像级判据因 VM 无构建产物按设计 SKIP；R291、R292 新门禁均 PASS）。

### beta124 真机动态复测（2027-01-01）

设备 `1.0.1R1beta124` 运行中的 Kodi 进程 pid 4703。真机 `/usr` 为只读 squashfs，本轮未替换任何运行文件，仅做 UI 复现与临时 bind-mount 反证（测后已完全恢复）：

1. **基线复现（与用户照片一致）**
   - 回主界面 `(10000, 主界面)`，执行 `kodi-send -a "Addon.OpenSettings(pvr.iptvsimple)"`；
   - 弹出选择框 `(12000, 选择对话框)`，默认焦点 `编辑 "Migrated Add-on Config" [启用]`；
   - 按 Up → 焦点 `编辑插件设置`；按 OK → 进入 `(10140, 插件设置)`，当前控件 `无可用类别`（用户照片现场）；
   - 返回选择框（回到 `编辑插件设置`），Down 到 `编辑 "Migrated Add-on Config" [启用]` 按 OK → 进入 `(10140, 插件设置)`，当前控件 `名称`；继续 Down 依次为 `启用 (*)`、`位置 (远程路径 (互联网地址))`、`- M3U播放列表URL`、`- 缓存 m3u 到本地储存 (*)`、`起始频道序号`、`仅通过M3U顺序排列频道 (*)`、`自动刷新模式` 等，证明实例 1 的真实配置完整可进入，问题只在空的 add-on 级别入口。
2. **资源级反证（只影响插件入口列表，不改用户数据）**
   - 将临时文件 `/storage/r291_test/settings.xml` `mount --bind` 覆盖 `/usr/share/kodi/addons/pvr.iptvsimple/resources/settings.xml` 后仅 `systemctl restart kodi.service`；
   - 当 add-on 级别设置定义不可用时，`ShowForMultipleInstances` 不再生成「编辑插件设置」：选择框只剩 `添加插件配置`、`编辑 "Migrated Add-on Config" [启用]`、`取消`，默认焦点就在实例项，按 OK 直接进入真实设置（当前控件 `名称` → `启用 (*)` → `- M3U播放列表URL` 等）；
   - 另测「只留空 `<section>` 的合法 XML」时「编辑插件设置」仍在（与根因一致：仅清空定义不够，必须按可见类别判断）；因此最终方案采用 R292 C++ 补丁的 `HasVisibleSettings(..., SettingLevel::Expert)`，不改插件 XML。
   - 反证结束后 `umount`、删除 `/storage/r291_test`、重启 `kodi.service`；恢复后原 `resources/settings.xml` 大小 14,070B、无残留挂载、Kodi 回主界面。

### 验证边界与 beta126 验收

- beta124 系统镜像仍是旧的 `kodi.bin` 与旧皮肤，R292 的 C++ 改动和 `Addon.OpenSettings(pvr.iptvsimple,1)` 直开要等 WB 用本补丁重编 `kodi.bin` 并打包进下一版（beta126）才生效；beta124 上已动态验证旧核心确实存在空入口、实例配置本身正常，以及去掉 add-on 级别入口后的选择框表现；
- beta126 真机验收：
  1. `设置 → 直播电视 → IPTV 源设置` 按 OK：应直接进入真实 IPTV 设置（当前项「名称」，不是「无可用类别」，也不是多实例选择框）；
  2. 插件浏览器找到 IPTV Simple Client → 配置：选择框不再出现「编辑插件设置」，只应有「添加插件配置」「编辑 "Migrated Add-on Config" [启用]」「取消」，默认焦点在实例项，按 OK 进入真实设置；
  3. 在插件配置选择框选「添加插件配置」应仍可新增第二个配置并在保存后回到选择框看到两个实例；添加第二个实例后选择框才出现「删除插件配置」；
  4. 打开 IPTV 直播、频道列表、EPG 均正常，`kodi.log` 无新增 error/warning。

## 门禁

`scripts/smoke-test-dune` 新增 R292 断言：皮肤 `Settings.xml` 的 `IPTV 源设置` 动作为 `Addon.OpenSettings(pvr.iptvsimple,1)` 且不再保留旧无参动作；补丁文件存在且包含 `HasVisibleSettings` / `SettingLevel::Expert` / `ShowForInstance` / `GetKnownInstanceIds` / `AddonSettings` 第二参数与回退逻辑；`compile_check_all.sh` 包含 `P_R292` 且顺序位于 `P_R291_B` 之后、38 个补丁计数文案更新；R292 文档与 WB 交接单关键内容断言。
