# R193：OSD 白底 / 详情简介 / 搜索入口 / 监控视频参数修复

日期：2026-12-21  
基线：`5e6e5316b9`（R192）  
目标版本：固件 `1.0.1R1beta72`、皮肤 `2.0.0~rc154`（R194 复核补丁后 rc155）、DuneRemote `v1.3.7 (versionCode 19)`
复核补充：R194 发现并修正 `Defaults.xml` 的 `transparent + solid.png` 根因（见 `docs/fix/R194_osd_default_white_rootfix.md`）。

## 一、用户反馈与修复

| # | 反馈 | 根因 | 修复 | 涉及文件 |
|---|---|---|---|---|
| 1 | 播放 OSD「更多」浮层未选中行白底白字，看不清；要求与 OSD 导航统一 | 公共 radiobutton 行 `OsdMenuRow` / `OsdQualityRow` / `PosterSortRow` 只有 `texturefocus`（且为整块蓝色底图），缺 `texturenofocus`，Kodi 回退默认白色 `solid.png` | 三处公共行统一：显式 `<textcolor>$VAR[ThemePrimaryVar]</textcolor>`；焦点改为 `osd_row_focus.png`（2px 白色圆角细框 9-slice）叠加 `ThemeFocusVar`，透明底；`<texturenofocus></texturenofocus>` 去掉白底；`OsdGlassTitle` 标题补显式主色 | `kodi-theme-bluray/files/1080p/Includes.xml`、新增 `files/media/osd_row_focus.png` |
| 2 | 影片详情页简介显示不全（图二底部被裁） | `<control type="textbox" id="4">` 无滚动配置 | 增加 `<autoscroll time="3000" delay="4000" repeat="5000">true</autoscroll>`，长简介自动缓慢上滚循环显示完整 | `kodi-theme-bluray/files/1080p/DialogVideoInfo.xml` |
| 3 | 详情页点「搜索」退回海报墙，不进检索页 | 两层根因：① `plugin.video.filteredmovies` 虽预装到 `/usr/share/kodi/addons`，但未写入 Kodi addon-manifest，Kodi `CAddonDatabase::SyncInstalled()` 将旧数据库里的它同步为 `enabled=0`，皮肤 `System.AddonIsEnabled()` 为假走 `ActivateWindow(Videos)`；② 插件上游 `lib/common.py` 写死 `ADDON_PATH = special://home/addons/<id>/`，系统预装目录为 `special://xbmc/addons`，导致 T9 窗口按 home 路径找不到 `Custom_5111_MovieFilter.xml` 抛 `RuntimeError: XML File for Window is missing` | ① `kodi/package.mk` 的 addon-manifest 注入循环加入 `plugin.video.filteredmovies`（非 optional 的 system 清单项，首装即启用且可自愈旧数据库 enabled=0）；② `kodi-addon-filteredmovies/package.mk` 的 `makeinstall_target()` 用 sed 将 `ADDON_PATH` 改为 `xbmcaddon.Addon(ADDON_ID).getAddonInfo("path").rstrip("/") + "/"` 并校验补丁生效；③ `verify-addon-filteredmovies` 增加该断言；④ `smoke-test-dune` §30 增加 manifest 与 ADDON_PATH 断言 | `projects/Amlogic-ce/packages/mediacenter/kodi/package.mk`、`.../kodi-addon-filteredmovies/package.mk`、`scripts/verify-addon-filteredmovies`、`scripts/smoke-test-dune` |
| 4 | DuneRemote 播放监控页 ISO 播放时视频编码/分辨率/帧率显示 `—`（图三） | Emby/FastVFS 直出 ISO 常无 `streamdetails.video`；原解析只读 `streamdetails.video[0]`，InfoLabels 无视频编码/分辨率/帧率兜底；`resolution` 未去千分位逗号 | `Player.GetProperties` 增加 `currentvideostream` 回退；`XBMC.GetInfoLabels` 增加 `VideoPlayer.VideoCodec`；`MonitorInfo` 增加 `videoCodec`、`resolution` 去逗号；新增 `resolveVideoCodec/Resolution/Fps` 纯函数（流信息优先、监控标签兜底）；`KodiMediaParser.parseStreamInfo` 拆辅助函数降圈复杂度；补 4 个回归测试；版本升 `1.3.7 (19)` | DuneRemote：`KodiJsonRpcClient.kt`、`KodiMediaParser.kt`、`CoreElecInfoLabels.kt`、`RemoteModels.kt`、`MonitorPage.kt`、`CoreElecAdaptationTest.kt`、`app/build.gradle.kts`、APK/CHANGELOG/README/docs |

## 二、版本与发布资料

- 皮肤 `2.0.0~rc153 → rc154`（R194 再升至 rc155）：`package.mk`、`files/addon.xml`（version + news 增 rc154、删最旧 rc144 保持长度）、`files/changelog.txt`。
- 固件 `options`：`DUNE_RELEASE_TAG="1.0.1R1beta72"`；新增 `release-notes-1.0.1R1beta72`。
- `scripts/smoke-test-dune`：版本断言与负向 fixture 更新为 rc154，新增 R193 三条断言。
- DuneRemote：`apk/DuneRemote-v1.3.7.apk`（2,259,940 字节，SHA-256 `eff1e1667812fbe1720ed15f72b6e554c0afe311d7a88973d0ea07ed63a41596`，v2 签名证书 `CN=Dune Remote` SHA-256 `e74864fbf5df744852fdf2b0c6f697388d0fca27bc582a944dd8e9b8b2644a19`）、`apk/CHANGELOG.md`、`apk/README.md`、`docs/v1.3.7-ISO播放监控媒体信息补齐修复报告.md`。

## 三、复测结果（2026-12-21，VM `vm`）

| 项目 | 命令 | 结果 |
|---|---|---|
| kdk 第 1 次 | `bash scripts/verify-kdk --strict` | PASS：errors=0 warnings=0 muted=0 |
| kdk 第 2 次 | `bash scripts/verify-kdk --strict` | PASS：errors=0 warnings=0 muted=0 |
| 皮肤清理门禁 | `python3 scripts/verify-skin-clean.py` | PASS：include 55 全被使用、variable 无死项、控件 id 无重复、media 111 个全部被引用、公用类收口达标、内联可收口按钮 0、字体引用完整、版本一致 |
| 按钮契约 | `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| 静态检查全家桶 | `bash scripts/lint.sh -v` | FAIL=0 SKIP=1（Python py_compile/pyflakes/flake8/pylint/black/mypy、Shell bash/dash/shellcheck、C cppcheck/clang-tidy/ASan+UBSan 全 pass；aarch64 交叉 ASan 因未装 aarch64-linux-gnu-gcc/qemu-aarch64 SKIP） |
| 冒烟测试 | `bash scripts/smoke-test-dune` | PASS=300 FAIL=0 SKIP=112（SKIP 为无本机镜像产物时的镜像级判据，以及无离线源码包时的 addon 源码核验） |
| 插件校验脚本 | `bash scripts/verify-addon-filteredmovies` | SKIP：离线环境 `curl` 无法解析 `ghfast.top`，取不到源码包；脚本语法 `bash -n` 通过，package.mk 新增断言已人工核对 |
| ant 皮肤链 | `ant -f packages/mediacenter/kodi-theme-bluray/verify/build.xml validate audit kdk lint` | SKIP：本机未安装 `ant`（`ant: command not found`）；等价检查已由 kdk ×2、verify-skin-clean、skin_button_contract 覆盖 |
| DuneRemote 单测 | `./gradlew :app:testDebugUnitTest --offline` | 63/63 PASS（0 failures / 0 errors / 0 skipped） |
| DuneRemote detekt | `./gradlew :app:detekt --offline` | PASS，0 issues（首次因 `parseStreamInfo` 圈复杂度 15 失败，拆分后通过） |
| DuneRemote lint | `./gradlew :app:lintDebug --offline` | PASS，`No issues found.`（0 errors / 0 warnings） |
| DuneRemote Release | `./gradlew :app:assembleRelease --offline` | PASS，v2 签名校验通过，`versionCode=19 versionName=1.3.7` |

> 备注：本机 VM 仅有 4 GB 内存，DuneRemote 首次把 test+detekt+lint+assembleRelease 放在同一条 Gradle 命令时 daemon 在 lint 阶段被系统回收；改为 `--no-daemon --max-workers=1` 分任务重跑后全部通过。

## 四、真机验证（beta71 设备临时验证）

设备 `192.168.1.13`（beta71，`skin.bluray rc153`）：

- 通过 JSON-RPC `Addons.SetAddonEnabled` 启用 filteredmovies；因 `/usr` 为只读 squashfs，临时将修复后的插件复制到 `/storage/.kodi/addons/plugin.video.filteredmovies` 作为 home overlay，`systemctl restart kodi` 后日志确认从 `/storage/.kodi/addons/plugin.video.filteredmovies/resources/skins/Default/1080i/Custom_5111_MovieFilter.xml` 加载成功，`Filtered list populated with 291 items`，无异常。
- 通过 JSON-RPC 导航 `videos` → 选中影片 → `select` 打开 12003 详情页 → `up` 到「首页」→ `right`×2 到「搜索」→ `select`：窗口由 12003 变为 10101 进度条后进入 13001 FilteredMovies T9 窗口，验证「搜索」不再退回海报墙。
- 该 `/storage/.kodi/addons/plugin.video.filteredmovies` 临时覆盖仍留在设备上供 beta71 当前测试；刷入 beta72 后建议删除（见 WB 文档）。
- 说明：皮肤 OSD「更多」透明底/白细框、详情页长简介自动上滚与 DuneRemote 监控页三项视频参数属于视觉/交互表现，需 beta72 镜像（或新 APK）真机复核；静态门禁与逻辑单测已覆盖。

## 五、仍需 WB 处理

见 `docs/wb-followup-R193.md`：合入 R192 Kodi C++ 补丁 + 本轮源码变更，重编 beta72 镜像，并完成真机验收。
