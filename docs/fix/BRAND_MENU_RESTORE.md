# 品牌改名与菜单 1:1 还原报告（CoreELEC → Dune HD）

> 通过逆向蓝光机原厂固件，提取真实品牌名与官方菜单文本，重构 Kodi 皮肤与系统品牌显示。
> 逆向对象：用户合法拥有并已本地解包的 Dune HD Pro Vision 4K 官方固件（自用定制）。
> 日期：2026-12-05

---

## 1. 逆向取证：品牌名从哪来

不臆测品牌名，全部来自固件内的权威证据：

| 证据来源 | 文件 | 提取到的值 |
|---------|------|-----------|
| vendor 属性 | `vendor_build.prop` | `persist.sys.bt_auto_name2=Dune`、大量 `dunehd_*` 属性 |
| 官方翻译表 | `system/dunehd/firmware/translations/dune_language_english.txt` | `product_name = Dune HD` |
| APK 应用名 | `dune.apk` (`com.dunehd.app`) | `app_name=DUNE`，字符串 `Dune HD Media Center` |
| 启动界面 | 已有 `Startup.xml` | `DUNE HD PRO VISION 4K` |

**结论**：品牌 = **Dune HD**，产品 = **Pro Vision 4K**（S905X4-J / tv184a / A4111）。英文名优先，中文显示为「Dune HD」（原厂翻译表中文值 `产品名称` 是键名瑕疵，已修正为品牌名）。

### 关键发现：完整翻译表

初次提取的 `backup/extracted/bluray/translations/*.txt` 每文件仅 1 行（被截断）。挂载原厂 `system.img`（982MB ext2）后，在 `system/dunehd/firmware/translations/` 找到**完整的 3917 行官方翻译表**（英/中/繁等），这才是 1:1 菜单文本的权威来源。已归档到 `backup/extracted/dune_ui/translations_full/`。

---

## 2. 1:1 菜单文本对照（官方翻译表原文）

主界面导航（`navigator_section_*`）——皮肤已按此重构，英中双语同时显示：

| Dune 官方 key | English | 中文 | 皮肤显示 |
|--------------|---------|------|---------|
| `general_root_node` | Home | 首页 | Home / 首页 |
| `navigator_section_video` | Video | 视频 | Video / 视频 |
| `navigator_section_music_and_radio` | Music and Radio | 音乐和广播 | Music and Radio / 音乐和广播 |
| `navigator_section_collections` | Collections | 收藏 | Collections / 收藏 |
| `navigator_section_tv` | TV | 电视 | TV（中英同，显示一次）|
| `navigator_section_favorites` | Favorites | 收藏夹 | Favorites / 收藏夹 |
| `navigator_section_files` | Files | 文件 | Files / 文件 |
| `navigator_section_sources` | Sources | 来源 | Sources / 来源 |
| `navigator_section_applications` | Apps | 应用程序 | Apps / 应用程序 |
| `navigator_section_setup` | Setup | 设定 | Setup / 设定 |

设置分类（`*_setup_title`）、按钮（Yes/No/OK/Cancel 等）、OSD 菜单（Playlist/Audio/Subtitles 等）共 83 条已全部导入皮肤 strings（见 `dune_menu_map.json` 与 strings.po）。

---

## 3. 改了什么

### 3.1 皮肤品牌与双语（skin.dunehd）

| 文件 | 改动 |
|------|------|
| `addon.xml` | name `DuneHD Blu-ray Skin` → **`Dune HD Pro Vision 4K`**；provider `Aurora Project` → **`Dune HD`**；版本 1.0.0→1.1.0；补英文 description；描述去掉 CoreELEC 字样 |
| `language/resource.language.en_gb/strings/strings.po` | **新建**，83 条字符串（英中双语固定，30100-30132） |
| `language/resource.language.zh_cn/strings/strings.po` | **新建**，与英文文件同为双语显示 |
| `1080p/Home.xml` | 8 个主菜单项由硬编码中文改为 `$LOCALIZE[301xx]`，按 Dune `navigator_section_*` 官方命名/顺序重排，全部双语显示 |
| `1080p/Startup.xml` | `CoreELEC 21.3 Omega` → `Dune HD Pro Vision 4K · S905X4-J` |
| `1080p/includes.xml` | 底部栏 CoreELEC 字样 → 双语 string |
| `VideoFullScreen/DialogConfirm/MyVideoNav.xml` | 硬编码中文（播放/返回/是/否/示例影片/海报墙视图）→ 双语 string |

### 3.2 系统层品牌（CoreELEC 源码）

| 文件 | 改动 |
|------|------|
| `devices/Amlogic-ne/options` | 新增 `DISTRONAME="Dune HD"` —— Kodi 设置入口 `service.coreelec.settings` 的 `name="@DISTRONAME@ Configuration"` 自动变为 **"Dune HD Configuration"**，无需改插件源码 |

> 原理：CoreELEC 设置的 addon.xml 用 `@DISTRONAME@` 占位符，设备级 options 覆盖发行版默认值（CoreELEC）即可全局改名。已模拟加载顺序验证：`CoreELEC → Dune HD` 生效。

**未改动的 CoreELEC 字样**：构建脚本/日志/注释中的 `CoreELEC`（如 `slim-coreelec.sh`、`compile_dtb.sh`）是**技术平台说明**，非设备界面品牌，保留以避免误导（底层确为 CoreELEC 21.3）。

---

## 4. 验证结果

| 检查项 | 结果 |
|--------|------|
| 15 个皮肤 XML 合法性 | ✅ 0 错误 |
| strings.po 格式（msgid=msgstr=84） | ✅ 英/中均通过 |
| 重复 string ID | ✅ 0 |
| 全皮肤 `$LOCALIZE` 引用 | ✅ 无缺失 |
| 皮肤内 CoreELEC 品牌 | ✅ 0 处 |
| DISTRONAME 覆盖（模拟加载） | ✅ CoreELEC → Dune HD |
| 源码树/构建副本皮肤一致性 | ✅ md5 全部一致 |

---

## 5. 产物

- **逆向证据**：`backup/extracted/dune_ui/translations_full/`（完整 3917 行英/中翻译表 + `dune_menu_map.json`）
- **双语 strings**：`skin.dunehd/files/language/`（英/中两份）
- **报告**：本文件 `BRAND_MENU_RESTORE.md`

---

## 6. 已知边界

- Kodi 原生"设置"窗口内部仍是 Kodi/CoreELEC 的设置项结构， Skin 层面已把入口改名为 "Setup / 设定" 并指向 `ActivateWindow(Settings)`。要 100% 复刻 Dune 私有设置页需自绘整个 Settings 窗口（属于后续深水区，当前未做）。
- 中英双语通过**固定双语字符串**（msgctxt 30100+，两种语言文件 msgstr 均为「English / 中文」）实现恒显示，不依赖界面语言切换。
- 实机显示效果（字体渲染、长文本折行）需上机确认。

---

*本报告所有名称与菜单文本均来自原厂固件的逆向提取，非人工编造。证据文件保留在 `backup/extracted/dune_ui/translations_full/` 供复核。*
