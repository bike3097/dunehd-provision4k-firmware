# 功能裁剪校验总表：原厂蓝光机 ↔ 当前项目（源码 + 皮肤）

> **生成日期**：2026-12-07
> **用途**：后续功能裁剪与完善的**单一参考基准**。所有结论按"已实现/未实现、已开发/未开发、不需要"四类归位。
> **基线**：`CoreELEC-cpm/`（NG 4.9 / Kodi 21 / skin.dunehd 1.1.0）+ device-guard + VS10 + 真实 KEYDB。
> **对标对象**：Dune HD Pro Vision 4K（原厂 Android 7.1 / Realtek RTD1619DR 私有框架，即本项目逆向的蓝光机）+ 腾讯极光4 Pro（A4111 / S905X4-J，硬件底座）。

## 0. 取证来源（可回查，避免凭空对比）

| 来源类型 | 具体文件 / 链接 | 提取内容 |
|---------|----------------|---------|
| 原厂 UI 真相源 | `backup/extracted/dune_ui/translations_full/dune_language_english.txt`（3917 行） | 16 项主导航、74 个设置分类、24+ OSD 菜单、功能文案 |
| 原厂菜单映射 | `backup/extracted/dune_ui/translations_full/dune_menu_map.json` | 主导航/设置分类的中英对照 |
| 原厂 APK | `backup/extracted/dune_apps/dune.apk`、`DuneHDSystemUI.apk` | 界面框架、SystemUI |
| 原厂图标 | `backup/extracted/dune_ui/plugin_icons/`（824 个 .aai→PNG） | 功能入口图标（Movies/Music/TV/Sources/Apps/Setup/光盘/网络等） |
| 原厂蓝光栈 | `backup/extracted/bluray/`（vbdj/lib/bluco.jar 等 9 个 jar） | BD-J 私有实现 |
| 官方产品页（多引擎搜索） | `dune-hd.com/products/dune-hd-pro-vision-4k` | Key Features：AV1 / YouTube 4K HDR / Dolby Vision VS10 / HD audio / ISO 4K DV P7 FEL / AFR |
| 官方在线手册（多引擎搜索） | `dune-hd.com/eng/support/online_manual/system_setup` | 设置菜单 8 大节、Blu-ray audio ①Best quality ②PiP、MODE 快捷键 |
| 当前皮肤 | `CoreELEC-cpm/packages/mediacenter/kodi-theme-dunehd/files/` | 15 个 XML、Home 9 按钮、VideoOSD 15 项、键盘 44 键 |
| 当前设置插件 | `CoreELEC-cpm/packages/addons/script/dune-settings/source/default.py` | HDR/DV/VS10/帧率设置入口 |
| 当前功能开关 | `CoreELEC-cpm/projects/Amlogic-ce/devices/Amlogic-ng/options`（L93-218） | SKINS/SKIN_DEFAULT/BLURAY/OPTICAL/CEC/ADDITIONAL_PACKAGES 等 |

**搜索说明**：Bing 用 `Dune HD Pro Vision 4K` 被电影《沙丘》污染，改用 DuckDuckGo `site:dune-hd.com` 命中官方产品页与在线手册，已交叉验证。

---

## 1. 原厂功能与界面全景（逆向结论）

### 1.1 主界面主导航（16 项，`navigator_section_*`）

| # | 原厂导航 | 中文 | 说明（官方 details 文案） |
|---|---------|------|------------------------|
| 1 | Files | 文件 | 浏览本地文件 |
| 2 | Sources | 来源 | HDD / 家庭网络 / USB 存储 |
| 3 | Explorer | 浏览器 | 网络/设备浏览 |
| 4 | TV | 电视 | DVB / IPTV 等广播节目 |
| 5 | Favorites | 收藏夹 | 快捷入口 |
| 6 | Apps | 应用程序 | 浏览器 / 在线服务 |
| 7 | Dune HD Apps | DUNE HD 应用 | 原厂在线应用 |
| 8 | All Apps | 所有应用 | — |
| 9 | Collections | 收藏 | 影片/照片/音乐整理标注 |
| 10 | Setup | 设定 | 播放器设置与外观 |
| 11 | Video | 视频 | 网络视频资源 |
| 12 | Music and Radio | 音乐和广播 | 网络音乐/电台 |
| 13 | News and Weather | 新闻和天气 | 在线资讯 |
| 14 | Social Networks | 社交网络 | — |
| 15 | Games | 游戏 | 逻辑/桌面游戏 |
| 16 | File Manager | 文件管理器 | 本地文件管理 |

### 1.2 设置菜单（官方手册 8 大节 + 翻译表 74 分类）

官方手册 Setup 主节：**General / Video / Audio / Network / Applications / Miscellaneous / Appearance / Information**（注：媒体播放中禁止进入设置，须先停止播放；SETUP 键进入）。
翻译表扩展出 74 个 `*_setup_title`，代表性：`video_setup_hdr_and_dovi_settings`（HDR/DV）、`video_setup_sdr_hdr_conversion`、`video_setup_auto_framerate`/`auto_resolution`、`video_setup_vxp_settings`（画质增强）、`audio_setup_title`+`setup_title_ess_dac_settings`（ESS DAC）、`parental_control_setup_title`、`optical_drive_setup_title`、`firmware_upgrade`、`network_browser`/`smb_server`/`dlna_renderer`、`dvbs`/`dvbc`/`dvbt_setup_title`、在线服务（Netflix/ivi/Facebook/Twitter/YouTube/torrent/IPTV/inet_radio 等 20+）。

### 1.3 播放页 OSD 菜单（`osd_menu_*`，24+ 项）

音轨 / 字幕 / 播放列表 / 时间搜寻 / 缩放 / 画面设置 / 音频同步 / 图文电视 / 3D / 信息 / 扩展信息 / DVD 菜单 / 角度选择 等。红绿黄蓝功能键：`controls_button_red/green/yellow/blue` = Help / Style / Skin / View。

### 1.4 官方 Key Features（产品页实锤）

`4K Dolby Vision & HDR10+` · `AV1` · `YouTube 4K HDR` · `Dolby Vision VS10` · `HD audio` · `ISO 4K DV P7 FEL` · `AFR（自动帧率）` · `1Gbit` · `WiFi ac 2T2R` · `4+64GB` · Android 双系统。官方明确：面向 HDD/NAS 高端本地播放，Android App/流媒体非主功能、无完整 Netflix。

---

## 2. 统一对比总表（核心交付）

图例：**✅已实现** ｜ **🟡已开发待实机验** ｜ **🔨未开发** ｜ **⚪不需要（设计裁剪）** ｜ **❌未实现且需要（缺口）**

### 2.1 主界面 / 导航（16 项 vs 当前 9 按钮）

| 原厂导航 | 当前实现 | 分类 | 说明 / 后续动作 |
|---------|---------|------|----------------|
| Video 视频 | Home id50 `ActivateWindow(Videos)` | ✅已实现 | 1:1 |
| TV 电视 | Home id51 指向 `Videos,sources://` | 🟡部分 | 原厂 TV=DVB/IPTV，当前无 tuner 借视频源入口；⚪DVB 属裁剪 |
| Music and Radio | Home id52 `ActivateWindow(Music)` | ✅已实现 | 音乐已覆盖；网络电台属裁剪 |
| Favorites 收藏夹 | Home `ActivateWindow(Favorites)` | ✅已实现 | Kodi 原生收藏 |
| Files 文件 | Home `ActivateWindow(FileManager)` | ✅已实现 | P3 由 Apps 改为 File Manager |
| Sources 来源 | Home `Videos,sources://` | ✅已实现 | — |
| Setup 设定 | Home `RunAddon(script.dune-settings)` | ✅已实现 | P2 自建 Dune 样式设置插件 |
| Explorer / All Apps / Dune HD Apps / Collections | 无 | ⚪不需要 | 依赖在线服务/应用框架，按裁剪约束不做 |
| News and Weather / Social Networks / Games | 无 | ⚪不需要 | 在线资讯/社交/游戏，裁剪 |
| 品牌/双语标题 | `$LOCALIZE[31101]` Dune HD + 英中 | ✅已实现 | 逆向自 `product_name`/`general_root_node` |

### 2.2 播放功能（官方 Key Features 逐项）

| 原厂功能 | 当前实现 | 分类 | 说明 / 后续动作 |
|---------|---------|------|----------------|
| 蓝光原盘/BD-J | `libbluray` + `KODI_BLURAY_SUPPORT=yes` | ✅已实现 | 原盘播放可用 |
| BD-J 交互菜单 | `jre.zulu` + `jre-zulu-builtin` 双 JRE 打包 | ✅已实现 | 依赖链 8/8；原厂 bluco.jar 无法复用，走 Kodi libbluray |
| ISO 4K DV P7 FEL | 内核原生 DV + `CONFIG_DOLBY_FW` + VS10 引擎 | 🟡已开发待验 | FEL 需实机双层片验证 |
| Dolby Vision VS10 | `scripts/vs10-engine.sh` 决策引擎（DV直通/转HDR10/转SDR/bypass） | 🟡已开发待验 | 节点依赖实机，`VS10_ENGINE.md` |
| SDR/HDR/HDR10+ 转换 | VS10 引擎 + `script.dune-settings` UI 入口 | ✅已实现 | P2 补入口 |
| AFR 自动帧率 | `video.adjustframerate` JSON-RPC 透传 + 设置入口 | ✅已实现 | P2 |
| AV1 硬解 | `amvdec_av1` 内核内置 + 白名单保留 | ✅已实现 | 4Pro 硬件支持 |
| HD audio 源码输出 | Kodi ALSA + `CEC_SUPPORT=yes`；数字音频位流 | 🟡已开发待验 | 需实机确认功放位流 |
| Blu-ray audio 双模（Best quality / PiP） | Kodi 原生音轨切换 | 🟡部分 | 原厂 PiP 副轨逻辑 Kodi 无完全对应，实机确认 |
| YouTube 4K HDR / 在线流媒体 | 无 | ⚪不需要 | 按裁剪约束不做，官方亦声明非主功能 |
| 4K/HDR10 输出 | Mali GPU + Amlogic DRM + 内核解码 | ✅已实现 | — |
| 正版光盘 AACS 解密 | 真实 KEYDB（190846 条）+ libaacs/libbdplus | ✅已实现 | 本轮 P0 补齐（`REAL_KEYDB_INTEGRATION_REPORT.md`） |

### 2.3 播放页 OSD / 功能键（Dune 24+ vs 当前 15）

| 原厂 OSD 项 | 当前实现 | 分类 |
|------------|---------|------|
| 音轨 / 字幕 / 播放列表 / 时间搜寻 / 缩放 / 画面 / 音频同步 / 图文电视 / 3D / 信息 / DVD菜单 | `VideoOSD.xml` 15 项，action 经 Kodi 21 官方 ID 取证 | ✅已实现（P5） |
| 扩展信息 / 角度选择 | `Action(PlayerProcessInfo)` / `Action(ShowVideoMenu)` | ✅已实现 |
| Deinterlacing 独立去隔行 | 映射到画面设置页（Kodi 无独立 action） | 🟡部分待验 |
| 红绿黄蓝功能键 | 播放页 4 色功能键条 + 双语提示 | ✅已实现（P5） |
| 播放控制条 | `VideoFullScreen.xml` 7 按钮 + 菜单入口 id76 | ✅已实现 |

### 2.4 界面窗口 / 对话框

| 窗口 | 当前实现 | 分类 |
|------|---------|------|
| Startup 启动页 | `Startup.xml` + onload 跳转（首次开机直接进桌面） | ✅已实现 |
| Home 主界面 | 3×2 大图标 + 双语 + 4 向焦点导航 | ✅已实现 |
| 海报墙/影片列表 | `MyVideoNav.xml` | ✅已实现 |
| 详情页 | `DialogVideoInfo.xml`（双语 30128/30129） | ✅已实现 |
| 虚拟键盘 | `DialogKeyboard.xml` 44 键 QWERTY+数字+功能键 | ✅已开发（P4）待验 |
| 确认/进度/通知/音量/选择 | 5 个标准 Dialog | ✅已实现 |
| 开机三套画面（U-Boot/splash/扩容） | Dune logo 替换 | 🟡已实现待验（遗留任务 #143） |

### 2.5 设置分类（74 类 vs 当前 dune-settings 插件）

| 原厂设置 | 当前实现 | 分类 |
|---------|---------|------|
| 通用/网络/Wi-Fi/音频/视频/播放/外观/高级/日期时间/电源 | Kodi 原生设置页 + `@DISTRONAME@` 品牌 | ✅部分（结构非 1:1） |
| HDR/DV 设置 | `script.dune-settings` 入口调 `vs10-engine.sh` | ✅已实现（P2） |
| SDR/HDR 转换 / 自动帧率 | 同上 | ✅已实现（P2） |
| 童锁 / 固件升级 / 系统存储 / 用户配置 | Kodi 部分有 | 🟡部分 |
| ESS DAC 设置 | 无（4Pro 无 ESS DAC 硬件） | ⚪不需要 |
| 内置显示屏 / FIP 显示屏 | 无（4Pro 用蓝灯，DTB 已修） | ⚪不需要 |
| DVB-S/C/T / IPTV / Torrent / 网络收音机 | 无（无 tuner / 流媒体裁剪） | ⚪不需要 |
| 在线服务（Netflix/Facebook/Twitter/ivi/等 20+） | 无 | ⚪不需要 |

### 2.6 硬件 / 驱动 / 系统（对齐底座）

| 项 | 当前实现 | 分类 |
|----|---------|------|
| 4Pro 唯一 DTB `sc2_s905x4_tencent_aurora4pro` | ✅单 DTB | ✅已实现 |
| WiFi（BCM PCIe） | `brcmfmac` + `CONFIG_BRCMFMAC_PCIE=y` + `dhdpci.ko` 后备 | 🟡已实现待验 |
| 蓝牙 / 遥控器配对导入 | `btmtk*`/`rtk_btusb` + `bluetooth_import` | ✅已实现 |
| 有线千兆 | `DWMAC_MESON` + `MESON_GXL_PHY` | 🟡待验 |
| 蓝灯指示 | `aurora4pro-led` + TCA6507 | ✅已实现 |
| Dolby Vision FEL | 内核原生 DV | 🟡待验 |
| 设备绑定（防替换） | device-guard 四层骨架（allowlist 待实机采集） | 🟡已开发待验 |
| 编码 / DVB / 摄像头 / 全家桶 WiFi / 投屏 / DLNA / Web / Entware | 已裁剪 | ⚪不需要 |

---

## 3. 四象限汇总（用户要求的分类）

### ✅ 已实现且已开发（可保留，进下一版基线）
- 皮肤 15 窗口（Home 9 按钮 / 海报墙 / 详情页 / OSD 15 项 / 键盘 44 键 / 5 标准对话框 / Startup）
- 双语英中 105 条字符串、824 图标 PNG、品牌 Dune HD
- 蓝光原盘 + BD-J（双 JRE）、AACS 真实密钥库、DV/VS10/AFR/SDR-HDR 转换
- 4Pro 单 DTB、蓝牙配对导入、蓝灯、SMB/NFS 海报墙、HDMI-CEC
- 首次开机直接进桌面、皮肤自愈、启动取证
- 设备 options 已关 AirPlay/DLNA/MySQL/Web/PulseAudio（裁剪落地）

### 🟡 已开发但待实机验证（不能算完成，需目标机确认）
- VS10 引擎的节点写入（DV 直通/转 HDR10/转 SDR/bypass）
- DV FEL 双层片播放、HD audio 位流、Blu-ray audio PiP 副轨
- WiFi PCIe 驱动、有线千兆、BD-J 交互菜单实机唤出
- 虚拟键盘遥控器输入、OSD 菜单唤出、Deinterlacing 映射
- 三套开机画面、device-guard 四层门禁（allowlist 采集）
- 自动帧率经 JSON-RPC 的实际生效

### 🔨 未开发（如后续要做，需单独立项）
- 原厂 `video_setup_vxp_settings` 画质增强（VXP，Kodi 无原生对应）
- ESS DAC / 内置显示屏类硬件专属设置（若换硬件才需要）
- 自定义机型指纹采集工具（device-guard 从骨架到生产可用）

### ⚪ 不需要（已明确裁剪，后续不要再补，避免走回头路）
- 在线服务/流媒体：Netflix / YouTube 4K / ivi / Facebook / Twitter / megogo / okko / dunehdtv
- 主导航：Explorer / All Apps / Dune HD Apps / Collections / News&Weather / Social Networks / Games
- 数字电视：DVB-S/C/T / IPTV / Torrent / 网络收音机 / SMB Server / DLNA Renderer / Web Browser
- 系统设置：童锁深化 / 固件在线升级 / 用户多配置 / Widget / Root / ADS 标记
- 硬件无关：内置显示/FIP、视频编码（amvenc/jpegenc/encoder）、摄像头、全家桶 USB WiFi
- 服务：AirPlay/AirTunes、UPnP/DLNA、MySQL、Web 管理、mDNS、PulseAudio、Entware、tmate

> **[2026-12-07 决策更新] Web 的裁剪边界澄清（重要，避免误裁控制通道）**：
> "Web 管理"裁剪仅指**静态网页管理界面**（`webinterface.default` 10MB + `xbmc.webinterface`，已物理移除）。
> **8080 webserver 本身不裁、且已恢复**——`KODI_WEBSERVER_SUPPORT="yes"`，提供免密 JSON-RPC over HTTP
> （`services.webserver=true` / `port=8080` / `authentication=false` / 监听 `0.0.0.0`），
> 这是**后期遥控器 app 的唯一控制通道**。`services.webskin` 置空用 Kodi 内建极简界面；
> `/jsonrpc` 由 webserver 核心处理，不依赖任何 webinterface addon。
> 新镜像模板 + 老用户 `/storage` 残留配置均通过 `webserver-selfheal.py` 强制开启，双保险。
> 同类另移除：`game.controller.*`（4 游戏控制器）、`skin.estuary`（诊断残留官方皮肤）、
> `repository.*`（在线仓库入口）。**保留** `metadata.*`（海报墙）与 `inputstream.*`（VS10/注入）不动。

---

## 4. 后续裁剪/完善建议（按优先级）

| 优先级 | 动作 | 依据象限 |
|-------|------|---------|
| P0 | 实机跑一轮 🟡 清单，把"已开发待验"转为"已实现"或记录失败边界 | 🟡 全部 |
| P1 | 保留 ⚪ 裁剪项现状，任何"补回在线服务/游戏/DVB"的需求先用本表判定为"设计裁剪"再决策 | ⚪ |
| P2 | 若追求蓝光画质 1:1，评估 VXP 增强可行性（🔨，需实机 + 源码级移植，成本高） | 🔨 |
| P3 | device-guard allowlist 实机采集，完成四层门禁生产化 | 🟡 |

---

## 5. 交叉引用（避免重复造轮子）

- `FUNCTION_COMPARISON.md` — 三方功能对比（驱动级 + 功能级 + 瘦身统计）
- `FUNCTION_GAP_ANALYSIS.md` — P0-P5 差距闭环（G1-G7 + 遥控器 + OSD）
- `SKIN_P5_GAP_CLOSURE.md` — 皮肤 OSD/功能键/双语闭环
- `SKIN_REMOTE_FUNCTIONS.md` — 遥控器焦点导航与键盘
- `OTHER_FUNCTIONS.md` — 五层架构 + 保留/裁剪矩阵
- `BRAND_MENU_RESTORE.md` — 品牌/菜单 1:1 还原
- `REAL_KEYDB_INTEGRATION_REPORT.md` — 正版解密密钥库整合
- `VS10_ENGINE.md` — VS10 决策引擎
- `BLURAY_COREELEC_DEV.md` — 蓝光 CoreELEC 开发文档

> 本文档为**总表**，不重复上述文档细节；冲突时以真相源（原厂翻译表 + 官方手册 + 当前源码实测）为准。
