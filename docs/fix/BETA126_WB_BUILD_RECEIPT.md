# BETA126 WB 专属处理回执（R292：多实例插件隐藏空设置入口、IPTV 源设置直开实例 1 + 增量编译发布）

> 版本：`1.0.1R1beta126`（分支 `coreelec-21-cpm`；远端基线 `658d42d040`，WB 主提交 HEAD `6e62d156af` / 修正提交见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2027-01-01
> 对应交接：`docs/wb-followup-R292.md`、`docs/fix/R292_iptv_addon_settings_empty_visible.md`、`docs/fix/BETA125_WB_BUILD_RECEIPT.md`

## 一、本轮范围（R292，相对 beta125）

并入远端 R292 提交 `658d42d040`，并在 beta125（含 R291 X10.6.1 兼容移植）基线上打包：

| # | 改动 | 说明 | 验证 |
|---|---|---|---|
| 1 | 新增第 38 个 Kodi 内置补丁 `kodi-139-r292-addon-settings-visible.patch` | 新增 `HasVisibleSettings(addon, instanceId)` 按用户可见类别（`SettingLevel::Expert` 及以下）判定；`ShowForSingleInstance()` / `ShowForMultipleInstances()` 改用该判定，多实例选择框不再出现只有隐藏迁移项导致的空「编辑插件设置」；新增 `ShowForInstance(addon, instanceId)` | 38 补丁零 fuzz 累积应用 + 真实交叉编译通过（`rc=0`，`GUIDialogAddonSettings.h` 纳入编译覆盖） |
| 2 | `Addon.OpenSettings(addonId [, instanceId])` 支持可选第二参数 | `StringUtils::IsInteger` 校验且 `>0`、`GetKnownInstanceIds()` 存在且有可见设置时直开指定实例；参数非法/实例不存在/打开失败回退 `ShowForAddon(addon)`；只传插件 ID 行为不变 | 同上 |
| 3 | 皮肤 `Settings.xml`「IPTV 源设置」动作改为 `Addon.OpenSettings(pvr.iptvsimple,1)` | 一次确认直接进入实例 1 真实 IPTV 设置（名称/启用/位置/M3U URL/缓存/起始频道序号/EPG 等）；实例 1 不存在时核心自动回退多实例选择框 | 皮肤与 smoke R205/R292 断言通过 |

**根因与未改动项**：`pvr.iptvsimple 21.11.0` 是多实例设置插件，add-on 级 `resources/settings.xml`（14,070 B）的 `<level>4</level>` 隐藏项仅供 `SettingsMigration.cpp` 迁移旧版配置，不能删除；Kodi `CAddon::HasSettings(ADDON_SETTINGS_ID)` 对只有隐藏定义的插件仍返回 true，导致选择框出现「编辑插件设置」，而设置窗口 `SetupView()` 用 `GetCategories(GetSettingLevel())` 过滤后为空，显示「无可用类别」。本轮不改插件 XML、不改用户 `instance-settings-1.xml` / `settings.xml` / `guisettings.xml`，M3U/EPG 配置原样保留。

## 二、重要口径

- **定制层完整保留**：`skin.bluray` 2.0.0~rc175、DV/VS10/FEL、AI PQ、音频透传、SSH、103 overlay `dhdpci.ko`（3,009,968 B）、内置 `dovi5-blob.ko`、`dune-selftest v6.12`，以及 R291/R290/R289/R288/R287/R285/R284/R283/R282/R281/R280/R277/R279 均不变；X10.6.1 不兼容项继续隔离，不混刷。
- **真机验收未执行**：代理未刷机，所有真机项均待用户按第六节与回归矩阵第 50 条回填，不冒充完成。

## 三、主机验证与 WB 增量编译执行记录

1. 拉取双端最新：Gitee 为 `922299e029`，GitHub 追加 R292 `658d42d040`，已 fast-forward 并入。
2. `tools/emby-r146/compile_check_all.sh`：权威 Kodi 基线零 fuzz 应用 **38 个内置补丁** + 真实交叉编译全部通过（`rc=0`）。
3. 构建前全量门禁：`GATES FAILS=0`，`smoke PASS=503 FAIL=0 SKIP=33`、`harness 68/0`、`lint 0/0`、`verify-kdk 0/0`、皮肤三项、`ci-local 11/0/0`、`audit-extra 0/0`、DTB 自检通过、`.orig/.rej` 0 项。
4. 构建：`runuser -u builder` 执行 `scripts/image release` 与 `scripts/image mkimage`，均 `rc=0`。

## 四、构建后门禁（WB 真实执行）

| 门禁 | 结果 |
|---|---|
| `verify_image.py` beta126 镜像必检 | **83/83 PASS**（`=== 结果: ALL PASS`）；覆盖 R292 皮肤与 `kodi.bin`、38 补丁、`pvr.iptvsimple` 隐藏迁移定义保留、R291 三项落地、R283–R290 / R282 / R281 / R280 / R277+R278+R279 防回归、103 overlay `dhdpci.ko`、dovi5、音频透传、DTB/Image.lzo、tar 内 `SYSTEM` 与镜像一致性 |
| `run_gates.sh` 全量门禁 | **GATES FAILS=0**：`compile_check`（38 补丁零 fuzz + 真实交叉编译）、`py_compile`、`menu_test`、`host_tests`、`harness 68/0`、`smoke 511/0/29`、`lint 0/0`、`verify-kdk 0/0`、`verify-skin-clean`、`skin-button 78 checks`、`skin-audit`、`ci-local`、`audit-extra`（dtb-consistency / aarch64-asan）、`dtb-selftest`、`git-diff-check`、`.orig/.rej` 0 项 |

关键二进制与资源指纹（与 beta125 对照）：

| 文件 | beta126 | 说明 |
|---|---|---|
| `kodi.bin` | `d4b1a1abaa2f9ce739e01e7aeebe7dcfe7ff9306eb592c165bef40068ea6cadf`（29,535,504 B） | 因 R292 第 38 个补丁真实变化；beta125 为 `f0ed42c2…`，镜像与 tar 内 `SYSTEM` 一致 |
| `skin.bluray/1080p/Settings.xml` | `c4aadc3dc91a6bf26c0df358d456b5d951d94087d268cf1e269889c7ac47873d` | IPTV 源设置动作 `Addon.OpenSettings(pvr.iptvsimple,1)`，镜像与 tar 一致 |
| `pvr.iptvsimple/resources/settings.xml` | `04d4874bd0013e2011b31b265b156df5e257376d5c84971d46d025bdbc9c0d83`（14,070 B） | 旧版隐藏迁移定义保留，未删空 |
| `dhdpci.ko` | `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`（3,009,968 B） | 103 overlay 唯一路径、版本串 `103.20.56.42`，与 beta125 逐字节一致 |
| `dtb.img` / `Image.lzo` / `dune-selftest.sh` | `6dd0e3a0…` / `bfd1bc46…` / `d4650154…` | 与 beta125 逐字节一致，自检 v6.12 |

## 五、发布产物与站点上线回填

| 产物 | 大小（字节） | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta126.tar` | 274,360,320 | `018e725fb5c6f367d28cdd15b2d385c7583bb5a802c1c95723d2f3489a95cf10` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta126-Generic.img.gz` | 250,594,734 | `b7e2cf49be6cf40ce7354b298c6dc10482f2f9717372c7c72df1169d39183778` |

站点与对外文档（HTTP 服务 `127.0.0.1:3000` 实测）：

- 发布页 `index.html` 与 `DuneHD-ProVision4K-更新日志.md` 切到 beta126，新增用户视角章节「beta126：IPTV 源设置直达真实配置，不再出现空白设置页」；beta125 标记为历史版本，beta113 仍为稳定回退版，beta112 仍为撤回状态。
- `DuneHD-真机回归矩阵.md` 新增第 50 条（R292 IPTV 插件设置空入口修复与累计验收，勾选框待真机回填）；`log-paths.html` 同步版本口径；`dune-selftest.txt` 为 v6.12（SHA256 `d4650154…`）。
- beta126 双包及各自 `.sha256`、页面与自检脚本均 HTTP 200；beta125 旧包（`.tar` / `-Generic.img.gz` 与 `.sha256`）已撤下并返回 404；页面旧 SHA 命中 0 次。

推送记录：主提交与回执 HEAD 修正提交均已推送 GitHub / Gitee 的 `coreelec-21-cpm` 分支，最终双端 HEAD 一致、工作树干净。

## 六、真机验收清单（刷入 beta126 后逐项回填）

1. 主界面进入 `设置 → 直播电视 → IPTV 源设置` 按 OK：直接进入真实 IPTV 设置页（当前项「名称」，向下可看到「启用」「位置」「- M3U播放列表URL」「- 缓存 m3u 到本地储存」「起始频道序号」「EPG」等），不出现「无可用类别」，也不先弹多实例选择框；原 M3U/EPG 与播放列表保持可用。
2. 设置 → 插件 → 我的插件 → PVR 客户端 → IPTV Simple Client → 配置：选择框只含「添加插件配置」「编辑 "Migrated Add-on Config" [启用]」「取消」，不再有「编辑插件设置」；默认焦点在实例项，按 OK 进入真实设置页。
3. 选择「添加插件配置」可新增第二个配置并进入其设置，保存后选择框可见两个实例并出现「删除插件配置」；删除实例 1 后走「IPTV 源设置」应回退多实例选择框而非报错/死键。
4. 切换 IPTV 直播、频道列表、EPG、回放左右键（R290）均正常，`/storage/.kodi/temp/kodi.log` 无新增 error/warning（尤其无 `failed to initialize addon settings`、`asked to focus`）。
5. `systemctl --failed` 0 项；`sh /usr/lib/coreelec/dune-selftest.sh --no-bundle` `FAIL=0 WARN=0`；确认本机仍为 `skin.bluray`、103 overlay `dhdpci.ko`（3,009,968 B）、内置 `dovi5-blob.ko`，复验回归矩阵第 49、48、47…33 条累计项。

---
