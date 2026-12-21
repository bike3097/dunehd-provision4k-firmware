# R181 皮肤公用类收口 · 零重复 / 零警告 / 零错误 · 死代码清理

日期：2026-12-21　分支：`coreelec-21-cpm`　皮肤版本：`2.0.0~rc147`

本轮只做结构收口与清理，不改任何界面的坐标、字号语义、颜色和按键行为；R179/R180 调好的 OPPO 玻璃外观与黑金主题保持一致。

## 1. 公用类收口（Includes.xml 53 个定义全部被引用）

| 公用类 | 收口的重复内容 | 调用数 |
|---|---|---:|
| `HomeNavButton` | 首页 63 个导航按钮的外壳、单个/双 `onclick` 条件槽、焦点属性；内部嵌套调用 `NavFocusStyle` | 63（Home.xml 内已无内联 `NavFocusStyle` 按钮） |
| `OsdGlassSurface` | 播放 OSD 更多浮层 8 种可见组合的玻璃底+自适应边框，画质浮层玻璃底+边框 | 9 |
| `OsdGlassTitle` | 两处浮层标题（20×20 图标 + 48 高标题，默认 Body/Primary 继承） | 2 |
| `OsdMenuRow` | 更多浮层 15 行（380×46、Small、图标 24、`row_focus_l.png`、左右键/双动作槽） | 15 |
| `OsdQualityRow` | 画质浮层 3 行（220×46、四态图标染色、`onleft=70013`） | 3 |
| `PosterSortRow` | 海报墙排序下拉 8 行（340×46、Small、8px 圆点、排序动作四连击、邻接 9101..9108） | 8 |
| `GlassDivider` | 排序面板标题线 + 6 条行间线（x16/y94/w308/1FFFFFFF） | 8 |
| `DlgActionButton` | 本轮 19 个窗口 81 处内联动作按钮统一调用；扩展 `font/align/textcolor` 默认参数兼容原调用（全皮肤含历史调用共 24 个窗口 94 处） | 81 新增 / 94 合计 |
| `DlgCloseButton` | DialogAddonInfo 关闭按钮改调用公用类（全皮肤共 6 处调用） | 1 新增 / 6 合计 |

另修复 `OSDIconButton`：定义里一直漏输出 `<label>$PARAM[label]</label>`，导致 OSD 底栏图标按钮有图标无文字，本轮补上。

`NavFocusStyle` 从旧式 include 改为标准 `<param name="key"> + <definition>` 写法，消除 `skin_audit` 提示「收到未声明参数 ['key']」，嵌套调用与 `$PARAM[key]` 贴图展开保持原语义。

仍保留 8 个带特殊属性的内联按钮（不满足简单动作按钮模板）：DialogConfirm 3（`pulseonselect`）、DialogProgress 1（`pulseonselect`+自定义 `textcolor`）、DialogSelect 3（多条件方向导航）、DialogSubtitles 1（方向导航）。新门禁锁定这 8 个例外，任何其它可收口内联按钮出现即失败。

## 2. 死代码 / 死文件清理

- **死文件 14 个（git rm）**：`nav_{favorites,movies,music,network,pictures,settings,tv,tvshows,video}_f_oppo.png`（9 个旧烘焙焦点贴图，焦点已改为 `nav_*_f_neutral.png` + 主题染色）、`icon_game.png`、`osd_home.png`、`osd_speaker.png`、`osd_processinfo.png`、`vs10_auto.png`。保留 18 个在用 nav 纹理（9 组 `_n` / `_f_neutral`）。
- **死参数 4 个**：`HighlightBox.edge`、`SimpleList.itemgap`、`SettingOptionItem.w`、`FocusedR.w`；同步删除 Settings.xml 12 处 `w=930` 调用参数。
- **过期注释**：删除 Includes.xml/VideoOSD.xml 中 R177/R180 重复旧说明；Includes.xml 头注释的重复统计改为真实数量。
- **字体 kdk-ignore 清零**：6 个兼容字体名（`font23_narrow`、`font12_title`、`font12`、`font13_title`、`font32`、`font24_title`）由真实控件引用：DialogSeekBar 时间码/章节标签、VideoOSD 时间标签、DialogNumeric 标题/数字输入、DialogButtonMenu 标题；Font.xml 删除全部 6 条 `kdk-ignore`。

## 3. 门禁与测试

新增/更新：
- `scripts/skin_xml_expand.py`：展开 include（嵌套 + 参数替换 + 旧式写法），供 smoke 断言展开后的真实控件树。
- `scripts/verify-skin-clean.py`：清理质量门禁，检查 include/variable 闭环、死默认参数/未知传参、展开后控件 id 重复、贴图缺失/未引用、公用类调用数量、可收口内联动作按钮为 0、kdk-ignore=0、6 个兼容字体被引用、版本一致与 news 长度；已接入 smoke 第 22 节。
- `scripts/skin_button_contract.py`：先展开 include（嵌套/参数/旧式）再检查按钮契约。
- `scripts/lint-scope.txt`：登记两个新 Python 脚本，纳入 lint 全家桶。
- `scripts/smoke-test-dune`：1080p 窗口写入展开副本供断言；R156/selftest 预期升至 rc147，兼容 rc147 版本注入；26c/27c/27d/27f 改用 ElementTree 按 id 取组，避免紧凑 XML 无换行导致切片失败；27c 的可见条件计数按实际 8 组组合（每组均引用 70018/70019/70023，含取反）修正；27f 去掉已不存在的标题显式 `<font>Body</font>` 断言（默认 label 即 Body），保留 8 个排序行 Small 字号与标签断言。
- `dune-selftest.sh` R156：允许 `SetProperty(home.section/media.root,...)` 收口在 Home 调用的 `HomeNavButton` 中，同时禁止 Home 本体出现 `Skin.SetString(home.section)` 或 `Skin.SetString(media.root)`。

## 4. 复测结果（2026-12-21）

| 门禁 | 结果 |
|---|---|
| `bash scripts/verify-kdk` 第 1 次 | PASS：errors=0 warnings=0 muted=0 |
| `bash scripts/verify-kdk` 第 2 次 | PASS：errors=0 warnings=0 muted=0 |
| `python3 scripts/verify-skin-clean.py` | PASS：include 53、variable 无死项、id 无重复、media 100 全被引用、内联可收口按钮 0、kdk-ignore 0、字体完整、版本一致 |
| `python3 scripts/skin_button_contract.py` | PASS (78 checks) |
| `python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py` | 9 项全过（xml/info/var/include/texture/po/localize/version/focus） |
| `bash scripts/lint.sh` | FAIL=0 SKIP=1（仅 aarch64 交叉 ASan 因主机缺 `aarch64-linux-gnu-gcc/qemu-aarch64` 跳过；Python pylint/flake8/pyflakes/black/mypy 与 Shell/C 十项全过） |
| `bash scripts/smoke-test-dune` | PASS=291 FAIL=0 SKIP=112（112 条为镜像级判据，本机无构建产物，按脚本既定策略 SKIP） |

说明：本轮为纯重构与清理，无坐标/尺寸/样式视觉改动，未生成新的界面预览；最终视觉验收仍以 R179/R180 的真机皮肤为准。可验证范围限于离线静态与模拟门禁，真机回归（遥控焦点、OSD/排序面板实际渲染）需刷入构建产物后确认。
