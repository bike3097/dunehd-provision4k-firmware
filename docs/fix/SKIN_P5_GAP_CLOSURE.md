# 皮肤功能 vs Dune 固件逆向 — P5 差距闭环报告

> 日期：2026-12-05
> 基线：CoreELEC-cpm NG 4.9 / Kodi 21 / skin.dunehd 1.1.0（三树一致）
> 真相源：`backup/extracted/dune_ui/translations_full/dune_language_english.txt`（3917 行官方翻译表）+ `dune_menu_map.json`
> 方法：系统化问题定位（先证据后修复）+ 编程专家六步闭环 + 多引擎搜索取证（kodi.wiki Action IDs / Window IDs / Keymap）

---

## 1. 现象与影响（审计发现）

对当前皮肤 14 个窗口与 Dune 官方翻译表逐项比对，发现 **3 项真实功能出入**（非设计裁剪）：

| # | 现象 | 证据 | 根因 | 影响 |
|---|------|------|------|------|
| D1 | 播放页无 OSD 菜单 | Dune `osd_menu_*` 定义 24+ 项（音轨/字幕/播放列表/时间搜寻/缩放/画面/音频同步/图文电视/3D/信息/延展信息/DVD菜单/角度）；当前 `VideoFullScreen.xml` 仅 6 个播放按钮 | 缺 `VideoOSD.xml` 窗口 | 蓝光机高频操作（换音轨/字幕/时间搜寻）在 TV 上无从触发，仅靠遥控器裸键 |
| D2 | 红绿黄蓝功能键未呈现 | Dune `controls_button_red/green/yellow/blue` = Help/Style/Skin/View；对应图标 `special_icons/controls_button_*.png`（4 个，均已随皮肤打包）存在但未被任何窗口引用 | 图标闲置 | 界面 1:1 还原缺标志性元素 |
| D3 | 详情页硬编码中文 | `DialogVideoInfo.xml` 按钮 label 直接写"播放/返回"，而 strings.po 已有 30128/30129 双语 | 未用 `$LOCALIZE` | 非双语，破坏英中双语一致性 |

**未确认为缺陷（设计裁剪，不计入修复）**：
- 主导航 16 项 vs 当前 8 项：`Explorer/Dune HD Apps/All Apps/News and Weather/Social Networks/Games` 依赖在线服务/游戏，按"移除流媒体/游戏"约束刻意不做（见 `FUNCTION_GAP_ANALYSIS.md` §1.1）；`Explorer/File Manager` 本地浏览由 Kodi `ActivateWindow(FileManager)` 覆盖。
- 上下文弹出菜单 `navigator_popup_*`（40+ 项）：Kodi 内建 `ContextMenu` action + DialogSelect 覆盖大部分（标记已看/信息/复制等由 Kodi 原生提供）。
- 在线插件（Netflix/YouTube/社交/torrent/IPTV）：按减肥目标裁剪。
- 设置页 74 类 vs Kodi 原生结构：属"深水区"（需自绘整个 Settings 窗口），已在 P2 用 `script.dune-settings` addon 补 HDR/DV/VS10 高频项。

---

## 2. 修复与取证（多引擎搜索结论）

所有新增 action/window 名均经 kodi.wiki 官方页取证，**不使用未经验证的字符串**（避免死配置）：

| Dune 菜单项 | Kodi 实现 | 取证来源 |
|-------------|-----------|----------|
| Playlist | `ActivateWindow(videoplaylist)` | Window IDs: `videoplaylist`=10028 |
| Audio tracks | `Action(AudioNextLanguage)` | Action IDs: AudioNextLanguage |
| Subtitles | `Action(NextSubtitle)` | Action IDs: NextSubtitle |
| Time search | `ActivateWindow(seekbar)` | Window IDs: `seekbar`=10115 |
| Zoom | `Action(AspectRatio)` | Action IDs: AspectRatio |
| Picture settings | `ActivateWindow(osdvideosettings)` | Window IDs: `osdvideosettings`=10123 |
| Audio sync correction | `Action(audiodelay)` | Action IDs: audiodelay |
| Deinterlacing mode | `ActivateWindow(osdvideosettings)` | Kodi 无独立去隔行 action，映射到画面设置（同源） |
| Teletext | `ActivateWindow(teletext)` | Window IDs: `teletext`=10550 |
| 3D mode | `Action(StereoMode)` | Action IDs: StereoMode |
| Information | `Action(CodecInfo)` | Action IDs: CodecInfo |
| Extended information | `Action(PlayerProcessInfo)` | Action IDs: PlayerProcessInfo |
| DVD menu / Angle selection | `Action(ShowVideoMenu)` | Action IDs: ShowVideoMenu |
| Close | `Close` | Action IDs: Close（dialog 内置） |

**唤出机制**：`VideoOSD.xml` = Kodi 标准 `WINDOW_DIALOG_VIDEO_OSD`（ID 12901）。播放时遥控器"菜单"键触发 `OSD` action 即弹出（Keymap Wiki 确认）；另在 `VideoFullScreen.xml` 控制条加显式"菜单"按钮（id=76，`ActivateWindow(videoosd)`），双路径降低 keymap 依赖。

---

## 3. 改动文件与脚本

| 文件 | 改动 |
|------|------|
| `scripts/gen_video_osd.py` | 新增：确定性生成 `VideoOSD.xml`（15 按钮，2 列网格，4 向导航环绕） |
| `scripts/patch-osd-entry.py` | 新增：播放控制条加菜单按钮 id=76（接入导航环）+ 重新生成 VideoOSD（Close 修正） |
| `scripts/apply_p5.py` | 新增：三树 strings 扩展（20 条/语言）+ 详情页双语 + 功能键条 + 三树同步 |
| `1080p/VideoOSD.xml` | 新增（三树）：15 项 OSD 菜单 |
| `1080p/VideoFullScreen.xml` | 功能键提示条 + 菜单按钮 id=76 |
| `1080p/DialogVideoInfo.xml` | 硬编码中文 → `$LOCALIZE[30128/30129]` |
| `language/*/strings.po` | +20 条双语字符串（30134-30153），msgid=msgstr，0 重复 |

备份：`backup/p5-osd-bak/`（改动前完整皮肤树）。

---

## 4. 验证结果（可证伪）

| 验证项 | 结果 |
|--------|------|
| 三树焦点门禁 `check-skin-focus.py` | ✅ 3/3 PASS（15 XML，id 完整、导航无悬空、Home 环绕） |
| 三树 md5 一致性 `diff -qr` | ✅ 零差异 |
| VideoOSD XML 合法性 | ✅ 15 按钮全有 id，onclick 15 项全部取证 |
| strings 双语 | ✅ 104 条/语言，0 重复 |
| **图片引用完整性** | ✅ 168 处引用，0 缺失 |
| **字符串引用完整性** | ✅ 39 处 `$LOCALIZE`，0 缺失 |
| 基线回归 | 见 `FUNCTION_GAP_ANALYSIS.md`：device-guard 9/9、VS10 9/9（本轮未触碰） |

---

## 5. 实机待验（沙箱无法完成）

1. OSD 菜单唤出（遥控器 menu 键 → OSD action；或点击 id=76 菜单按钮）
2. 各 action 在真实播放器下的行为（尤 `AudioNextLanguage`/`NextSubtitle`/`ShowVideoMenu` 需有对应音轨/字幕/BD-J 片源）
3. Deinterlacing 映射：Kodi 无独立去隔行 action，当前指向画面设置页，需实机确认可接受
4. 功能键提示条位置（posy=930）与播放控制条（posy=995）无遮挡——静态无重叠，实机渲染确认
5. 双语固定字符串（"English / 中文"）在目标语言的显示效果

---

## 6. 回滚

`backup/p5-osd-bak/skin.dunehd` 为改动前完整树；`scripts/apply_p5.py` / `patch-osd-entry.py` / `gen_video_osd.py` 均幂等可重放。三树同步，恢复时按树覆盖即可。
