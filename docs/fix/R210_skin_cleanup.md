# R210 `skin.bluray` 全量审计与未使用项清理报告

日期：2026-12-22  
源码提交：`7fd6ba286a`（R210 皮肤清理；docs 提交在其后）  
目标版本：固件 `1.0.1R1beta73`、皮肤 `2.0.0~rc166`（由 rc165 升版）、Kodi 补丁 `101.50 → 108`（不变）、`script.dune-control 1.0.14`（不变）、FilteredMovies `1.6.7 + 0007`（不变）  
关联：`docs/fix/R209_volume_osd_percent.md`、`docs/wb-followup-R209.md`、`docs/wb-followup-R210.md`

## 一、结论

对 `packages/mediacenter/kodi-theme-bluray` 做了全量资源/代码/字符串审计：**未发现新增功能性缺陷**；发现并清理了双语 `strings.po` 中 **22 个已无任何引用的旧字符串（中英各 22 条，282 → 260）**，并在 `scripts/verify-skin-clean.py` 新增死字符串门禁，防止后续再回退。其余候选（字体、颜色、贴图、include、variable、keymap、verify 脚本、addon 元数据图）均有真实引用或安装/校验用途，确认保留。

| 项 | 审计结果 | 处理 |
|---|---|---|
| 窗口 XML | 79 个窗口，`skin_audit` xml 81 项 0 失败；kdk 0 errors / 0 warnings / 0 muted | 保留；无重复控件 id、无未知 infolabel/纹理 |
| include / variable | include 58 个全部被使用且参数契约完整；variable 无死项 | 保留 |
| media 贴图 | 117 个文件全部被窗口/公共类引用 | 保留 |
| 颜色表 | `files/colors/defaults.xml` 与 `files/1080p/Colors.xml` 各 43 色，name/value 完全一致，且均被引用 | 两份均保留 |
| 字体 | 6 个 fontset、14 个唯一字体名；`fzltdhk.ttf` 被引用；`font13` 在皮肤 XML 无引用但 FilteredMovies 插件窗口仍在用（插件 XML/补丁写死 `font13`），缺失会导致插件文字空白；`font23_narrow`/`font32` 为 TinyPPI 兼容必需；`font12/font12_title/font13_title/font24_title` 为 CoreELEC-settings 兼容字体 | **全部保留，不删** |
| 字符串 | 双语各 282 条；按 `$LOCALIZE[]` + `Font.xml` 的 `idloc` 引用计算，双语各 22 条未被引用 | **已删除 22×2 条**，双语各 260 条；新增门禁 |
| 安装/校验文件 | `keymaps/zz-bluray-playback.xml` 由 `package.mk` 安装到 `system/keymaps`；`verify/infolabels.txt`、`verify/skin_audit.py`、`verify/build.xml`、`.kdk.json` 为校验依赖；`files/resources/{icon.png,fanart.jpg,screenshot.jpg}` 为 addon 元数据图 | 保留 |

## 二、清理明细

### 1. 删除的 22 个未引用 PO ID（中英同步删除）

| ID | 原文案（en_gb） | 说明 |
|---|---|---|
| `31000` | BluRay | 旧品牌字符串，已被 R189 OppoWordmark 取代 |
| `31197` | Video Engine | 旧画质引擎文案 |
| `31425` | Subtitle | 旧字幕轨文案 |
| `31426` | Audio / Subtitle: press UP to select | 旧 OSD 提示 |
| `31632` | OPPO | 旧品牌文本，R187/R189 后无引用 |
| `31652` | Skin version | 旧皮肤版本文案 |
| `31700`–`31713` | 上一段/快退/播放暂停/停止/快进/下一段/音轨/字幕/书签/播放信息/播放设置/视频设置/菜单/播放列表 | 旧 OSD 帮助条文案，已由新版公共类替换 |
| `31830` | HDR | 无引用 |
| `31851` | Weather data: | 旧详细页天气文案，无引用 |

> 保留说明：`#31644`（Large fonts）与 `#31870`（System ops & diagnostics）虽不在 `$LOCALIZE[]` 内，但由 `Font.xml` 的 fontset `idloc="..."` 引用，必须保留；本轮已纳入死字符串门禁的引用集合。

### 2. 皮肤版本与发布说明

- `packages/mediacenter/kodi-theme-bluray/package.mk`：`PKG_VERSION` 由 `2.0.0~rc165` → `2.0.0~rc166`；`PKG_LONGDESC` 同步为 OPPO UDP-203 风格四主题描述（修正旧的 black&gold-only 描述）。
- `files/addon.xml`：`version` → `2.0.0~rc166`，news 增加 R210 条目；按 Kodi `<news>` 1500 字符上限移除最旧的 `rc153` 单行历史（完整历史仍保存在 `changelog.txt`），当前 news 长度 1461。
- `files/changelog.txt`：新增 rc166 / R210 条目。
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta73`：皮肤版本改为 rc166，重点补 R210 清理说明，验证段同步更新。

### 3. 死字符串门禁与冒烟回归

- `scripts/verify-skin-clean.py`：
  - 新增 `check_strings()`：扫描 `files/language/*/strings.po` 与全部 `1080p/*.xml`（去注释），引用集合同时识别 `$LOCALIZE[\d+]` 与 `idloc="\d+"`；若 PO ID 不在引用集合中则直接 FAIL。
  - 输出摘要增加「字符串无死项」。
- `scripts/smoke-test-dune`：
  - 全部当前皮肤版本断言 rc165 → rc166（含 selftest 负向用例 sed 输入）。
  - 旧 R31 断言 `for id in 31000 31001 31011` 调整为 `31001 31011`（`31000` 已清理）。
  - 移除已失效的「#31851 双语必须成对存在」旧回归锁定（该 ID 本轮已作为死字符串删除）。
  - 新增 30t / R210 段：校验双语 PO 各 260 条且无重复、无未引用项、`31644/31870` 保留、已删 ID 不再出现、`verify-skin-clean.py` 含死字符串门禁、beta73 发布说明含 R210/rc166。

## 三、P0–P3 审计与修复记录

| 级别 | 问题 | 处理 |
|---|---|---|
| P1 | 双语 PO 共 44 条死字符串（22 ID × 2 语言），长期积累导致语言包与皮肤实际界面不一致 | 已按引用扫描全部删除；保留 `idloc` 引用条目；新增 `verify-skin-clean` 死字符串门禁阻断回退 |
| P2 | 删除 `#31000/#31851` 后，旧 smoke 断言会误报（31000 key label、31851 成对检查） | 同步调整/移除旧断言，新增 R210 回归段 |
| P2 | `addon.xml` news 接近 1500 字符上限，新增 R210 条目后超限（1579） | 移除最旧 rc153 单行 news（changelog 保留完整历史），news 长度 1461 < 1500 |
| P3 | `PKG_LONGDESC` 仍写旧「black&gold skin」，与当前 OPPO 蓝/黑金/银/红四主题不符 | 同步更新描述 |
| — | `font13` 在皮肤 XML 无引用但被 FilteredMovies 插件使用；`font23_narrow`/`font32` 为 TinyPPI 兼容；CoreELEC-settings 兼容字体 | 经核实后保留，未误删 |

## 四、本机验证结果（提交前实际执行）

| 门禁 | 结果 |
|---|---|
| `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过：xml 81 / info 129 / var 92 / include 568 / texture 485 / **po 260** / localize 352(94) / version 1 / focus 203 |
| `bash scripts/verify-kdk --strict` | PASS：errors=0 warnings=0 muted=0 |
| `python3 scripts/verify-skin-clean.py` | PASS：include 58 / media 117 / **字符串无死项** / 透明误用 0 / 公用类收口达标 / 内联可收口按钮 0 / kdk-ignore 0 / 字体引用完整 / 版本一致 |
| `python3 scripts/skin_button_contract.py` | PASS：78 checks |
| `bash scripts/lint.sh -v` | PASS：FAIL=0 SKIP=1（仅缺 aarch64 交叉 ASan 工具） |
| `bash scripts/smoke-test-dune` | PASS=316 FAIL=0 SKIP=113（较 R209 的 317 少 1：移除 31000/31851 两条旧断言、新增 1 条 R210 段；113 条镜像级判据因无构建产物 SKIP） |
| `msgfmt --check`（zh_cn / en_gb） | 语法通过（仅既有 header 元数据字段缺失 warning，不影响 Kodi 加载） |

> 本轮未改 Kodi C/C++ 补丁与 shell/固件逻辑，`compile_check_all.sh` 结论沿用 R209：本机无基线 tar/构建目录，SKIP 退出 3；实际交叉编译与镜像打包由 WB 完成。

## 五、文件清单

- 修改：`packages/mediacenter/kodi-theme-bluray/files/language/resource.language.zh_cn/strings.po`（282 → 260）
- 修改：`packages/mediacenter/kodi-theme-bluray/files/language/resource.language.en_gb/strings.po`（282 → 260）
- 修改：`packages/mediacenter/kodi-theme-bluray/files/addon.xml`、`files/changelog.txt`、`package.mk`（rc166）
- 修改：`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta73`
- 修改：`scripts/verify-skin-clean.py`（新增 `check_strings` 死字符串门禁）
- 修改：`scripts/smoke-test-dune`（rc166 断言、R31/31851 旧断言调整、新增 R210 段）
- 文档：`docs/fix/R210_skin_cleanup.md`、`docs/wb-followup-R210.md`；`docs/fix/R209_volume_osd_percent.md` / `docs/wb-followup-R209.md` 顶部增加 R210 目标版本指引

## 六、仍需 WB / 真机闭环

1. WB 拉取最新 `coreelec-21-cpm`，按 `docs/wb-followup-R210.md` 构建 `1.0.1R1beta73`：Kodi 补丁 `101.50 → 108`（R209 已要求）+ **皮肤 `2.0.0~rc166`**（R210）；若 beta73 之前已构建过 rc165 镜像，必须重打皮肤并重新出镜像，不能沿用 rc165。
2. 构建后复跑全套门禁（见交接单），确认安装树 `skin.bluray` 为 rc166、双语 PO 各 260 条且不含已清理 ID。
3. 真机验收 R209 音量 OSD 0–100 百分比 + beta72/R198–R208 回归矩阵；R210 皮肤清理本身不改变界面布局与交互，重点确认界面无缺失文案（空标签/黑块）。