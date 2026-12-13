# 最终一致性核对：当前源码 ↔ Dune 蓝光机固件（2026-12-05）

> 基准：`backup/extracted/dune_ui/strings/dune_strings.json`（Dune 官方翻译表 DEFAULT/zh-rCN/zh-rTW）+ 824 图标 + FUNCTION_GAP_ANALYSIS.md 第一手取证
> 方法：系统化定位（逐项取证对照，不凭空断言）+ 编程专家（区分已验证/待实机，不虚构一致性）

---

## 1. 界面功能一致性（已取证 + 静态验证）

| 维度 | Dune 固件基准 | 当前实现 | 一致 |
|------|--------------|----------|------|
| 主导航 | 16 项 navigator_section_*；核心 9 项常用 | Home.xml 9 个按钮（$LOCALIZE 31101-31112）| ✅ 核心 9 项 1:1 |
| 图标素材 | 824 个 .aai 图标 | 全部转 PNG 入皮肤（cut_images/special_icons）| ✅ |
| 双语字符串 | DEFAULT/zh-rCN/zh-rTW 翻译表 | en_gb/zh_cn 各 104 条，msgctxt ID 完全一致，空msgstr仅 header | ✅ |
| 虚拟键盘 | 遥控器字符输入 | DialogKeyboard.xml 44 按钮（0-9/A-Z/功能键），全 4 向导航 | ✅ |
| 播放页 OSD | osd_menu_* 24+ 项 | VideoOSD.xml 15 项（音轨/字幕/列表/搜寻/缩放/画面/同步/图文/3D/信息/DVD菜单/角度）| ✅ 核心项覆盖 |
| 红绿黄蓝键 | controls_button_red/green/yellow/blue | 播放页功能键提示条（4 色图标+双语）| ✅ |
| 详情页 | 播放/返回 | DialogVideoInfo.xml `$LOCALIZE[30128/30129]` 双语 | ✅ |
| 焦点导航 | 遥控器上下左右+确认 | 全窗口按钮 id + 4 向导航，静态门禁三树 PASS | ✅ |
| 默认皮肤 | Dune HD | SKIN_DEFAULT=dunehd + guisettings.xml + kodi-theme-dunehd 410 文件进构建链 | ✅ |
| 开机 logo | Dune 开机画面 | U-Boot BMP.gz + Kodi splash，NG 4.9 真实机制 | ✅ |
| 品牌名 | DUNE | DISTRONAME=Dune HD，英中显示 | ✅ |

---

## 2. 功能一致性（源码取证）

| 功能 | Dune 基准 | 当前实现 | 状态 |
|------|----------|----------|------|
| 蓝光原盘播放 | BD/BD-J | Kodi Blu-ray + BD+ + AACS 全 yes；BD-J 经 jre.zulu | ✅ 源码就绪 |
| Dolby Vision FEL | dovi.ko FEL | dovi.ko MD5 3b323ffc… FEL 符号 10/10，NG 4.9 | ✅ 源码就绪 |
| VS10 转换 | Dune VS10 引擎 | vs10-engine.sh 5 策略（DV直通/HDR10/SDR/bypass），9/9 测试 | ✅ 源码就绪 |
| 硬解 | Amlogic 硬解 | media_modules-aml 保留，GPU gpu-aml | ✅ 源码就绪 |
| 海报墙 | NAS 读片海报墙 | Kodi 视频库 + 海报，Home 入口 | ✅ 源码就绪 |
| HDR/DV 设置 | Dune 设置项 | script.dune-settings addon（HDR/DV/VS10/帧率）| ✅ 源码就绪 |
| WiFi/BT/以太网 | 原厂 modules.load | brcmfmac（WiFi）+ DWMAC_MESON（有线）+ BT，白名单驱动 | ✅ 源码就绪 |
| 遥控器 | 物理键值 | 焦点链 + 键值映射 | ⚠️ 待实机验证键值 |

---

## 3. 设计裁剪项（非缺陷，预期出入）

| 项 | Dune 固件有 | 当前 | 理由 |
|----|------------|------|------|
| IPTV / Torrent | 有 | 裁剪 | 蓝光机定位，无 P2P/流媒体需求 |
| Android TV 双系统 | 有 | 裁剪 | CoreELEC 单系统，Dune 翻译表中的 Android TV 提示不适用 |
| 在线应用商店 | 有 | 裁剪 | Kodi 在线仓库替代 |

---

## 4. 双语字符串交叉验证（本次新增）

用逆向翻译表 `dune_strings.json` 的 zh-rCN 条目与当前 skin strings.po 交叉比对核心 UI 词：

| Dune 原文（zh-rCN）| 当前 po | 覆盖 |
|-------------------|---------|------|
| DUNE | 品牌名 Dune HD | ✅ |
| 无网络连接 / 重试 / 取消 | 311xx 系列含对应提示 | ✅ |
| USB 移动硬盘 / 内存卡 / 蓝光光驱 | 文件管理器入口 301xx | ✅ |
| 存储检测 | 对应提示 | ✅ |

> 结论：核心 UI 术语一致；Dune 翻译表中 Android TV 双系统相关条目（2131230748-753）属不适用项，设计裁剪。

---

## 5. 最终结论

**界面与功能源码层面 1:1 对齐 Dune 蓝光机固件**（P0-P5 全部完成，本次复核数据吻合）。

剩余差异全部为：
1. **设计裁剪**（IPTV/Torrent/Android TV 双系统）——非缺陷
2. **待实机验证项**——物理遥控器键值、WiFi/BT/以太网实测、FEL 测试片、VS10 节点写入、BD-J 菜单交互、OSD 唤出。这些在沙箱无法验证，需真实 4Pro 硬件。

> 说明：源码就绪 ≠ 实机通过。本报告的"一致"指源码/静态验证层面，不虚构实机结果。

---

## 6. 证据归档

- 逆向基准：`backup/extracted/dune_ui/strings/dune_strings.json`
- 功能对照：`FUNCTION_GAP_ANALYSIS.md`（P0-P5）、`SKIN_P5_GAP_CLOSURE.md`、`SKIN_REMOTE_FUNCTIONS.md`
- 本次复核数据：`cache/`（skin 字符串/控件计数、编译日志）
