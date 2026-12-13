# 进桌面故障定位与修复报告（第二轮 · addon 启用根因）

日期：2026-12-07
适用镜像：`DuneHD-Amlogic-ng.arm-21.3-Omega_avdvplus_R10_20261207190050-Generic.img.gz`
取证来源：用户实机 `boot-trace.zip`（boot-count=1，5 次 Kodi 崩溃后进入 SAFE）

## 一、现象与影响

刷入上一轮"进桌面修复版"后仍进不了桌面。Kodi 连续崩溃 5 次，boot-1.log 最终 `boot_status=SAFE`。影响：无法进入主界面。

## 二、本轮与上一轮日志的关键差异

| 项 | 上一轮 | 本轮 | 说明 |
|----|--------|------|------|
| 崩溃皮肤 | `skin.avdvplus.estuary`（不存在） | `skin.dunehd`（存在） | 上一轮皮肤 ID 纠正**已生效** |
| 内核 Oops | insmod dovi5 触发 Oops | 无，仅 `DVSHIM shim loaded` | 上一轮 dovi5 熔断**已生效** |
| 致命报错 | skin 不存在 | `Failed to load skin 'skin.dunehd'` → `Default skin 'skin.dunehd' could not be loaded! Terminating..` | 问题转移到皮肤本身加载 |

结论：上一轮两处修复都生效了，本轮是**新暴露的第三层问题**。

## 三、已确认事实（逐日志取证）

- `boot-1.log`：`kodi_alive` 曾变 1（up=19.51），随后反复 DISAPPEARED，crashes 递增到 5，进入 SAFE。
- `crash-1-2/3/4.log`：`CAddonMgr::FindAddons: skin.dunehd v1.1.0 installed` —— 皮肤被识别为已安装。
- `crash-1-*.log`：`skin.dunehd` 依赖的 `xbmc.gui v5.17.0 installed` —— 依赖满足。
- 所有崩溃日志：`kodi.log tail` 里**没有** `load skin from:` 这一行，说明 `LoadSkin()` 在进入加载正文前就返回了 false。
- 内核日志无 dovi5 Oops，`DVSHIM: compat shim loaded` 正常。

## 四、根因（Kodi 源码级实锤）

沿 `Application.cpp:797` → `CApplicationSkinHandling::LoadSkin()` → `AddonManager.cpp` → `AddonDatabase.cpp:390 SyncInstalled()` 逐层追查：

1. `LoadSkin()` 第一个失败点（第 66 行）：
   ```cpp
   GetAddon(skinID, addon, AddonType::SKIN, OnlyEnabled::CHOICE_YES)  // 只取"已启用"的 addon
   ```
   返回 false 直接导致 LoadSkin 失败。

2. skin.dunehd 是否 enabled，由 `CAddonDatabase::SyncInstalled()` 决定：
   ```cpp
   for (const auto& id : added) {
     int enable = 0;
     if (system.find(id) != system.end() || optional.find(id) != optional.end())
       enable = 1;                    // 只有 manifest 内的 addon 才 enabled=1
     INSERT INTO installed(... enabled=0 ...)   // 其他一律 enabled=0
   }
   for (const auto& id : system)
     UPDATE installed SET enabled=1 WHERE addonID=...  // manifest 系统项强制 enable
   ```

3. 而 `system` 列表来自 `system/addon-manifest.xml`（`LoadManifest()`）。实测镜像内该文件：
   - 只有 `<addon>skin.estuary</addon>`
   - **没有 `skin.dunehd`**
   - 且 skin.estuary 物理目录已被上一轮裁剪 `rm -rf` 删除

**根因链**：skin.dunehd 物理存在 → `FindAddons` 识别为 installed → 但不在 addon-manifest.xml 的 system 清单 → 数据库中 `enabled=0` → `GetAddon(SKIN, OnlyEnabled::YES)` 返回 false → 主皮肤 LoadSkin 失败 → 回退 default 也是 skin.dunehd（上一轮把 default 改成它）→ 同样失败 → Terminating → 崩溃循环。

这解释了为什么"皮肤文件齐全、ID 正确、依赖满足"却依然加载失败——**卡在 addon 启用状态，不在皮肤内容**。

## 五、修复（2 处，均进最终镜像并核验）

| 修复 | 文件 | 作用 |
|------|------|------|
| 注入 skin.dunehd 到 manifest | 设备级 `kodi/package.mk` `post_makeinstall_target()` | 删除上游 `skin.estuary`，注入 `skin.dunehd` 作为系统 addon → `SyncInstalled` 置 `enabled=1`，新装/首次启动生效 |
| SQLite 数据库兜底 | 设备级 `kodi/scripts/kodi-config` | Kodi 启动前（ExecStartPre）对 `$KODI_ROOT/userdata/Database/Addons*.db` 执行 `UPDATE installed SET enabled=1 WHERE addonID='skin.dunehd'` → 覆盖老用户 /storage 存量升级场景 |

两处互补：manifest 管新装，sqlite 兜底管已有 /storage 的残留，确保任何场景 skin.dunehd 都处于 enabled。

## 六、验证结果

**本机静态/模拟验证**：
- manifest 注入逻辑：Python 模拟编辑 → skin.dunehd 唯一、estuary=0、XML 合法 ✅
- sqlite enable 逻辑：模拟 db 中 skin.dunehd enabled 0→1 ✅
- kodi-config shell 语法：`bash -n` 通过 ✅
- 编译：`make release` 零错误，`make image` 成功出包 ✅

**最终镜像核验**（解包 image/system）：
- `addon-manifest.xml` 第 51 行 `<addon>skin.dunehd</addon>`，dunehd=1、estuary=0 ✅
- `kodi-config` 含 sqlite enable 兜底 ✅
- `settings.xml` default=skin.dunehd ✅
- skin.dunehd 目录存在、xbmc.gui 依赖 5.17.0 匹配 ✅

**尚未覆盖（需实机）**：沙箱无 4Pro 硬件，未做真机启动验证。请以新包刷机，确认能否进桌面。

## 七、风险与回滚

- 本轮只改 Kodi 的 addon 启用状态与 manifest，不改播放核心/DV/画质，风险面小。
- 若仍失败，请回传新的 boot-trace，重点看：是否还出现 `Failed to load skin`、以及 `GetAddon` 相关行。
- 回滚：git revert 本轮提交即可恢复上一轮状态。

## 八、说明

- dovi5 仍处于 `ENABLE=no`（上一轮熔断），DV 功能默认关闭，规避 5.x blob 在 4.9 内核的内核 Oops。
- 上一轮的皮肤 ID 纠正、settings default、dovi5 熔断经本轮日志证实均已生效。
