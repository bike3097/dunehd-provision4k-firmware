# 功能差距审计：当前实现 ↔ Dune HD Pro Vision 4K 蓝光机固件

> 日期：2026-12-05
> 基线：当前 `CoreELEC-cpm/`（NG 4.9）+ `skin.dunehd` + device-guard/VS10
> 对标真相源：`backup/extracted/dune_ui/translations_full/dune_language_english.txt`（3917 行官方翻译表）+ `dune_menu_map.json` + `dune.apk`/`DuneHDSystemUI.apk`
> 方法：双向取证（Dune 侧逆向功能/设置/插件清单 ↔ 当前侧盘点 options/皮肤/脚本）+ 逐项比对

---

## 0. 结论摘要（TL;DR）

| 维度 | 一致 | 缺失/出入 | 严重度 |
|------|------|----------|--------|
| 主界面菜单文字 | ✅ 9 项主导航 + 双语已 1:1 | — | — |
| 主界面图标素材 | ✅ 824 个 `.aai`→PNG | — | — |
| **皮肤是否真进镜像** | ✅ **已修复(P0)** | 原 SKINS=Estuary/ADDITIONAL_PACKAGES 空 → 现 kodi-theme-dunehd 进构建链 | ~~🔴~~ ✅ |
| **皮肤双树同步** | ✅ **已修复(P0)** | 原 8 文件不一致 → 现源树/build树/theme包三处 md5 一致 | ~~🔴~~ ✅ |
| 设置项覆盖 | 🟡 部分 | Dune 74 个设置分类，当前 po 覆盖 ~16 类；Kodi 原生设置页结构不同（非 1:1） | 🟡 中 |
| 插件/在线服务 | 🟡 部分 | Dune 内置 20+ 在线服务插件（Netflix/YouTube/社交/ torrent 等）→ 按要求裁剪（非出入，是设计取舍） | ⚪ 预期 |
| 核心播放功能 | ✅ | 蓝光/BD-J(待JRE)/DV FEL/VS10/硬解/字幕 均在 | — |
| BD-J 交互菜单 | ✅ **已修复(P2)** | jre.zulu 已加入 ADDITIONAL_PACKAGES，依赖链 8/8 齐全（+30~50MB 取舍见 G6） | ~~🟡~~ ✅ |
| 开机 logo | ✅ **已修复(P1)** | 原 NE 死补丁 → 现 U-Boot BMP.gz + Kodi splash 已按 NG 真实机制部署 | ~~🔴~~ ✅ |
| 遥控器焦点导航 | ✅ **已开发(P4)** | 原 Home/播放页/键盘按钮无 id/无 4 向导航 → 现全修复，静态门禁 3 树 PASS。见 `SKIN_REMOTE_FUNCTIONS.md` | ~~🟡~~ ✅ |
| 虚拟键盘 | ✅ **已开发(P4)** | 原仅 1 个 edit 空壳 → 现 44 按钮 QWERTY+数字+功能键，遥控器可输入 | ~~🟡~~ ✅ |
| **播放页 OSD 菜单系统** | ✅ **已开发(P5)** | 原播放页仅 6 播放按钮、无菜单 → 现 `VideoOSD.xml` 15 项（音轨/字幕/播放列表/时间搜寻/缩放/画面/音频同步/图文电视/3D/信息/DVD菜单/角度），对齐 Dune `osd_menu_*` 24+ 项；action 全部经 Kodi 21 官方 Action/Window IDs 取证。见 `SKIN_P5_GAP_CLOSURE.md` | ~~🟡~~ ✅ |
| **红绿黄蓝功能键** | ✅ **已开发(P5)** | 原 Dune `controls_button_red/green/yellow/blue` 图标未用 → 现播放页功能键提示条（4 色图标+双语 Help/Style/Skin/View） | ~~🟡~~ ✅ |
| **详情页双语** | ✅ **已修复(P5)** | `DialogVideoInfo.xml` 硬编码"播放/返回" → `$LOCALIZE[30128/30129]` 双语 | ~~🟡~~ ✅ |

> **P0-P5 全部完成（2026-12-05）**：G1-G7 + 遥控器交互（P4）+ OSD 菜单系统/功能键/详情页双语（P5，见 `SKIN_P5_GAP_CLOSURE.md`）。剩余仅实机验证（无线/蓝牙/有线/FEL 测试片/VS10 节点/BD-J 菜单/遥控器物理键值/键盘输入/OSD 菜单唤出）。

---

## 1. Dune 固件功能真相（第一手取证）

### 1.1 主导航（16 项，`navigator_section_*`）
Files / Sources / Explorer / TV / Favorites / Apps / Dune HD Apps / All Apps / Collections / Setup / Video / Music and Radio / News and Weather / Social Networks / Games / File Manager

**当前皮肤**：Home.xml 只实现 9 项（Video/Music/TV/Favorites/Files/Sources/Setup + 2 项）。
**出入**：Dune 的 `News and Weather`/`Social Networks`/`Games`/`Dune HD Apps`/`All Apps`/`Explorer`/`File Manager` 未做导航项。
> 说明：后几项依赖在线服务/游戏，按"移除流媒体/游戏"约束本就不做，属**设计取舍**非缺陷；但 `Explorer`/`File Manager`（本地文件浏览）是蓝光机常用功能，当前用 Kodi 文件管理器替代，入口未显式呈现。

### 1.2 设置项分类（74 个 `*_setup_title`，Dune 官方）

**核心（蓝光机相关，当前 po 已覆盖文案）**：
General / Network / Wi-Fi / Audio / Video / Playback / Appearance / Advanced / Date and Time / Power Management / Parental Control / Optical Drive / Dune HD Information / Firmware Upgrade / Plugins / Miscellaneous / Network Browser / File Browser / Photo Viewer / Language / Subtitles

**Dune 有、当前未覆盖（部分为设计裁剪）**：
| 分类 | Dune 原文 | 当前状态 | 判定 |
|------|----------|---------|------|
| HDR/DV 设置 | `video_setup_hdr_and_dovi_settings` | ✅ **已补(P2)**：Dune 样式 script addon（HDR/DV/VS10/探测），Home 右侧面板入口 | ~~🟡~~ ✅ |
| SDR/HDR 转换 | `video_setup_sdr_hdr_conversion` | VS10 引擎实现（sdr→hdr/hdr→sdr/auto）但无 UI | 🟡 需补设置入口 |
| 自动帧率/分辨率 | `video_setup_auto_framerate`/`auto_resolution` | Kodi 原生有，但皮肤无 Dune 样式入口 | 🟡 |
| 高级视频 VXP | `video_setup_vxp_settings` | 无 | 🟡 Dune 画质增强，非 Kodi 原生 |
| DVB-S/C/T 数字电视 | `dvbs`/`dvbc`/`dvbt_setup_title` | 已裁剪（无 tuner） | ⚪ 设计裁剪 |
| IPTV / Torrent | `iptv`/`torrent_setup_title` | 已裁剪（流媒体/P2P） | ⚪ 设计裁剪 |
| 在线服务（Netflix/Facebook/Twitter/ivi/Hulu/Amazon 等 20+） | `*_setup_title` | 已裁剪 | ⚪ 设计裁剪 |
| 网络浏览器/SMB Server/DLNA Renderer | 对应 setup_title | 已裁剪（DLNA）/ Kodi 有 SMB | ⚪ |
| 系统存储/应用升级/童锁/用户配置 | `sysstor`/`app_fw_upgrade`/`parental`/`user_profiles` | Kodi 部分有 | 🟡 |
| 内置显示/物理显示屏 | `built_in_display`/`fip_display` | 无（4Pro 用蓝灯，DTB 已修） | ⚪ 硬件无关 |

### 1.3 插件/应用清单
Dune `.aai` 图标 824 个已转换（plugin_icons：genre_*、setup、usb、sources、watched、subtitles、imdb 等）——**素材齐全**。
Dune 内置在线服务插件（Netflix/YouTube/社交/ torrent/IPTV/网络收音机等）——**按减肥目标全部裁剪**，符合约束。

---

## 2. 当前实现盘点

| 层 | 项 | 当前值 |
|----|----|--------|
| options | `SKINS` | **Estuary**（distributions/CoreELEC/options:94，设备级未覆盖）|
| options | `ADDITIONAL_PACKAGES` | **空**（skin.dunehd 未加入）|
| options | 功能开关 | BLURAY/OPTICAL/DVDCSS/SMB/NFS/ALSA/CEC=yes；AirPlay/UPnP/MySQL/Web/mDNS/Entware=no |
| 皮肤包 | `build-custom/packages/skin.dunehd/package.mk` | 存在于项目，但**未在 CoreELEC-cpm 构建树中** |
| 默认皮肤 patch | `02-default-skin.patch` | 改 `CoreELEC-src/.../Amlogic-ne/.../guisettings.xml` → **NE 已删，死补丁** |
| 开机 logo patch | `03-boot-logo.patch` | 改 `CoreELEC-src/.../Amlogic-ne/...` → **死补丁** |
| BD-J | `jre.zulu` | 无引用，未打包 |
| 部署脚本 | `scripts/deploy.sh` | U 盘部署时 `guisettings.xml` 设 skin.dunehd + 复制皮肤（**这是唯一让皮肤生效的路径**）|
| DV | dovi.ko + VS10 | NG 4.9 ko 已备 + 决策引擎 9/9 测试通过 |

---

## 3. 出入清单（按严重度）

### 🔴 致命（当前皮肤/品牌实际不会进编译镜像）

**G1. 皮肤未进构建链**。`SKINS="Estuary"` 未改、`ADDITIONAL_PACKAGES+=""` 空、`package.mk` 只在 `build-custom/` 未进 `CoreELEC-cpm/`。结果：编译出的镜像里是 **Estuary 皮肤 + CoreELEC 品牌**，DuneHD 皮肤只能靠 U 盘 `deploy.sh` 部署。
> 修复方向：①设备 options `SKINS=""` + `ADDITIONAL_PACKAGES+=" skin.dunehd"`；②把 `build-custom/packages/skin.dunehd/` 并入 `CoreELEC-cpm/projects/Amlogic-ce/packages/mediacenter/`（或在 image 配置里指向）；③`DISTRIBUTION` 品牌（DISTRONAME 已=Dune HD）。

**G2. 默认皮肤 patch 是死补丁**。`02-default-skin.patch` 目标路径是 `CoreELEC-src/.../Amlogic-ne/.../guisettings.xml`，NE 源码已删除、分支名 ne。应改为 NG 基线 `CoreELEC-cpm/.../Amlogic-ng/...`，或直接改 `config/guisettings.xml` 参与 xml_merge。

**G3. 开机 logo patch 死补丁**。`03-boot-logo.patch` 同样指向 CoreELEC-src/Amlogic-ne，NG 未生效。

**G4. 皮肤双树不同步**。`skin.dunehd/`（源，1.0.0/Aurora/13 条字符串）与 `build-custom/.../skin.dunehd/`（构建副本，1.1.0/Dune HD/84 条字符串）有 8 个文件不一致，deploy.sh 复制的是**旧的**源树（1.0.0）——U 盘部署会得到旧版皮肤。需统一为一棵树（建议 build 副本为准，删/同步源树）。

### 🟡 中（功能/设置覆盖不完整）

**G5. 设置项非 1:1**。Dune 74 个设置分类，当前 po 只覆盖约 16 类文案；Kodi 设置页是 Kodi 原生结构（只有入口改名 `@DISTRONAME@`）。特别是 **HDR/DV 设置页、SDR/HDR 转换、自动帧率** 这几个蓝光机高频项，VS10 引擎虽已实现但无 UI 入口，用户无法在 TV 上操作。
> 修复方向：在 Kodi 设置里加自定义项或皮肤层做 Dune 样式设置页（工作量大，需实机确认 Kodi 21 设置结构）。

**G6. BD-J 交互菜单不可用**。Dune `bluco.jar` + libbluray 补丁实现完整 BD-J；当前 libbluray 编译进去了（`KODI_BLURAY_SUPPORT=yes`）但 `jre.zulu` 未打包，原盘**交互菜单**（非强制、部分片子需要）不可用。是否补 JRE 待定（体积 +5~10MB）。

**G7. Explorer/File Manager 导航入口缺失**。Dune 主导航有本地文件浏览，当前靠 Kodi 视频库/文件管理器替代但首页无显式入口。

### ⚪ 预期出入（设计裁剪，非缺陷）
- 在线服务插件（Netflix/YouTube/社交/torrent/IPTV/网络收音机）——按"移除流媒体/游戏"约束刻意不做。
- DVB-S/C/T、ViP、SIP 电话、数字标牌、系统存储等——4Pro 无 tuner/非蓝光核心。
- 这些已在 `FUNCTION_COMPARISON.md` / `OTHER_FUNCTIONS.md` 记录为裁剪项。

---

## 4. 处理进度（P0-P1 已于 2026-12-05 完成 ✅）

| 优先级 | 动作 | 状态 |
|--------|------|------|
| P0 | **G1 皮肤进构建链** | ✅ 已落地。创建 `CoreELEC-cpm/packages/mediacenter/kodi-theme-dunehd/`（遵循真实 `kodi-theme-<name>` 机制，410 文件），设备 options 设 `SKIN_DEFAULT="dunehd"` + `SKINS=""`（去掉 Estuary），新增设备级 `kodi/guisettings.xml` 设默认皮肤。注意：原方案写 `ADDITIONAL_PACKAGES` 是错的，真实机制走 `mediacenter` virtual 包的 SKIN_DEFAULT/SKINS → kodi-theme-* 依赖 |
| P0 | **G4 统一皮肤双树** | ✅ 已落地。以 build 副本（1.1.0/84条）为准同步，源树/build树/theme包三处 md5 完全一致（diff -qr 零差异）；修 deploy.sh 的 guisettings bug（`skin.text`→`skin.set('value',...)`）|
| P1 | **G2/G3 重写死补丁** | ✅ 已落地。两个 patch 重写为 NG 4.9 真实机制（不再指向 CoreELEC-src/Amlogic-ne）。02=设备级 guisettings（xml_merge）；03=u-boot/package.mk 通用 boot-logo 复制段 + splash 素材部署。03 在干净基线 `git apply --check` 通过 |
| P2 | **G5 补 HDR/DV 设置入口** | ✅ 已落地。新建本地 script addon `packages/addons/script/dune-settings/`（Kodi 21/xbmc.python 3.0.0）：Dune 样式菜单调 `vs10-engine.sh`（SDR/HDR 转换策略 + 片源类型 + 探测 + 应用），自动帧率经 JSON-RPC 透传 Kodi `video.adjustframerate`；Home 右侧面板加 `RunAddon(script.dune-settings)` 入口（#30133）；三树 po/Home md5 一致；桩环境跑通 apply 分支（节点写入验证）|
| P2 | **G6 打包 BD-J JRE** | ✅ 已落地。用户决策打包：`jre.zulu` 加入 ADDITIONAL_PACKAGES，依赖链 8/8 齐全（jre-libbluray/jdk-aarch64-zulu/libXext/libXi/libXrender/chrome-libXtst/jre-libXinerama），DISPLAYSERVER=no 匹配其非 X11 库复制分支。代价 +30~50MB |
| P3 | **G7 File Manager 入口** | ✅ 已落地。Home.xml id56 原 Apps（Programs，本机无意义）→ File Manager（folder.png/#30112/ActivateWindow(FileManager)）；顺带修正 id57 Setup 误用 #30112 的错位（→#30111）；Programs 残留 0，三树 md5 一致 |

### P0-P1 关键取证结论（避免死配置）
- `SKINS`/`SKIN_DEFAULT` **不是死变量**：由 `packages/virtual/mediacenter/package.mk:15-18` 消费，拉入 `kodi-theme-<name>` 包（如 `kodi-theme-Estuary`）。皮肤包必须命名 `kodi-theme-*` 放 `packages/mediacenter/`。
- **默认皮肤**由 `kodi/package.mk:472` 的 `xml_merge.py` 决定，设备级路径 `devices/Amlogic-ng/kodi/guisettings.xml` 是正确位置（原先不存在，本轮创建）；xml_merge 自动过滤不存在的文件。
- **U-Boot logo**：NG 用 `u-boot/package.mk:71-80` 的 `find_file_path splash/${DEVICE}/*boot-logo-1080.bmp.gz`，无 `DEVICE_BOOT_LOGO`/`subdevice_config.sh` 机制（那是 Amlogic-no 的）；本轮新增通用 `boot-logo-1080.bmp.gz` 复制段 + 素材。
- **Kodi splash**：`kodi/package.mk:23` 从 `distributions/CoreELEC/splash/Amlogic-ng/splash-1080.png` 替换 media/splash.png；本轮已替换为 Dune logo（原版备份 `backup/splash-1080.png.coreelec-orig`）。

### P0-P1 验证结果
| 验证项 | 结果 |
|--------|------|
| options SKIN_DEFAULT/SKINS 覆盖 | ✅ dunehd / 空 |
| kodi-theme-dunehd 包 + 410 皮肤文件 | ✅ |
| mediacenter 依赖目标存在 | ✅ |
| xml_merge 后默认皮肤=skin.dunehd | ✅ |
| 三树 md5 一致 | ✅ |
| U-Boot BMP.gz + Kodi splash PNG | ✅ |
| u-boot logo 复制段 | ✅ |
| shell/XML 语法 | ✅ |
| 03 patch git apply --check | ✅ |
| device-guard / VS10 回归 | ✅ 9/9 + 9/9 |

### P2-P3 关键取证结论（避免死配置）
- **皮肤不能执行 shell**：Kodi skin XML 只能发 builtin，`RunScript`/shell 需在 `xbmc.python.script` addon 内。故 G5 采用本地 script addon（非皮肤直接调 shell）。
- **addon 进镜像**：`ADDITIONAL_PACKAGES` 由 `packages/virtual/misc-packages/package.mk:9` 的 `PKG_DEPENDS_TARGET` 消费 → 加入 `dune-settings` + `jre.zulu` 即进构建链。
- **addon id 派生**：`config/functions:1361` 按 `PKG_SECTION.PKG_NAME` 生成 = `script.dune-settings`；addon.xml 用 `@PKG_ADDON_ID@`/`@ADDON_NAME@`/`@ADDON_VERSION@` 占位符（config/functions:1678 替换），与官方 tvheadend43 一致。
- **自动帧率**：Dune `video_setup_auto_framerate` 对应 Kodi `video.adjustframerate`（JSON-RPC Settings.Get/SetSettingValue，值 0/1/2），无需自造节点。
- **BD-J JRE**：`jre.zulu` 包完整存在，`PKG_DEPENDS_UNPACK=jdk-aarch64-zulu`（aarch64 目标），依赖 8/8 齐全；`DISPLAYSERVER=no` 走其非 X11 库复制分支，机制匹配。
- **File Manager**：Kodi 内置窗口 `ActivateWindow(FileManager)`，无需额外 addon。

### P2-P3 验证结果
| 验证项 | 结果 |
|--------|------|
| addon Python / patch 脚本语法 | ✅ 3/3 |
| addon.xml / 14 个 skin XML 合法 | ✅ |
| 三树 Home + 双语 po md5 一致 | ✅ |
| ADDITIONAL_PACKAGES 两包 + misc-packages 消费链 | ✅ |
| addon 完整流程（桩：主菜单→策略→片源→apply，节点写入） | ✅ |
| VS10 脚本副本 md5 一致（原=addon 内） | ✅ |
| jre.zulu 依赖链 8/8 | ✅ |
| device-guard / VS10 回归 | ✅ 9/9 + 9/9 |

---

## 5. 说明

- 本报告只做**审计与差距标注**，未修改任何代码/配置（遵循"系统变更前须授权"）。
- 所有"设计裁剪"项已在此前 `FUNCTION_COMPARISON.md` / `OTHER_FUNCTIONS.md` / `NG_DRIVER_SLIST.md` 记录，本轮不重复计入缺陷。
- 实机相关（字体渲染、设置页折行、DV 节点、BD-J）仍待目标机验证。
