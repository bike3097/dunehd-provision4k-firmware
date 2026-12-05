# 皮肤 Ant/kdk + Python 全家桶审计闭环

日期：2026-12-05
执行：系统化问题定位技能（先取证后修复）+ 编程专家 Pro 技能（最小完整实现）
范围：skin.dunehd 三树 + scripts/*.py + 两个 addon default.py

---

## 1. 现象与目标

用户要求：对皮肤做 ant 检查修复；对皮肤 Python 脚本做 cppcheck/clang-tidy/asan 全家桶式检查修复。

工具选型（取证）：
- 皮肤静态检查业界权威 = Kodi 官方 review bot 使用的 **kdk 3.4**（`kdk validate`），覆盖 XML 结构/变量/include/标签/字体/控件ID/图片/builtin/仓库规则。
- Python 对标：语法(`py_compile`)、`ruff`(pyflakes/pycodestyle/isort)、`pylint`、`mypy`、`bandit`(安全)、运行时 `faulthandler`+`PYTHONWARNINGS=error::ResourceWarning`+幂等重放。

---

## 2. 皮肤 Ant/kdk 检查：真缺陷 5 类已修复

### 关键定位过程（系统化）
首次 kdk 仅报 6 warning——根因是 addon.xml 的 `xbmc.gui 5.18.0` 让 kdk 按 Kodi 22 规则跳过 Omega 完整检查。修正为 5.17.0 后暴露 119 error，随后逐类取证区分真伪。

### 已修复的真缺陷（Kodi 21 通用规则，与 kdk 版本无关）

| 编号 | 缺陷 | 证据 | 修复 |
|------|------|------|------|
| A1 | `xbmc.gui 5.18.0` | kdk `repo.gui-too-new` + 项目实为 CoreELEC 21.3-Omega/Kodi 21 | → `5.17.0`（三树） |
| A2 | `<resolution>` 非法元素、缺 `folder` | kdk schema + 权威 xsd 仅认 `<res>`；Kodi 靠 `folder` 定位窗口目录 | → `<res width=1920 height=1080 aspect=fullscreen folder=1080p/>`（三树） |
| A3 | `includes.xml` 小写 | Kodi Linux 只加载 `Includes.xml`；所有 `<include>DuneColors/DuneTopBar/…</include>` 全失效，皮肤视觉崩溃 | 重命名 → `Includes.xml`（三树） |
| A4 | `<texturefocus>-</texturefocus>` 等 34 处 | kdk `images.not-empty`：Kodi 不识别 `-` 为空纹理 | 全部留空（三树） |
| A5 | `ActivateWindow(Favourites)` + 字符串段 | 正确窗口名 `Favorites`；皮肤字符串应在 31000-31999（Kodi 21/22 官方规范） | 窗口名修正；38 个 `$LOCALIZE` + 104 条 po msgctxt `301xx→311xx`（三树） |

### 假阳性判定（金标准对照实验，不臆改）
kdk 3.4 面向 Kodi 22 新布局（`resources/skins/Default/`），本皮肤与 Kodi 21 官方 Estuary 一样用顶层 `1080p/` + 根 `language/`。用**同一个 kdk 3.4 检查官方 Estuary Omega** 作对照：官方皮肤自身报 **40 error + 136 warning**，含同类 `fonts.undefined`/`includes.unused`/`xml.invalid-tag`/`xml.unknown-infolabel`。故剩余 84 项（字体 fontset、颜色范围、DialogProgress deprecated、标签未加载等）为**工具版本错配假阳性**，对目标 Kodi 21 不适用，保持不变。

结果：kdk error 119 → 84（消除 35 项真实项），warning 73（4 项为仓库提交规范：无 screenshot/icon 位置/icon 透明度/id-mismatch，本地皮肤不影响加载）。

---

## 3. Python 全家桶：真实缺陷已修复

### 静态检查
| 工具 | 发现 | 修复 |
|------|------|------|
| bandit | `shell=True`(B602 高危)、`urlopen` scheme(B310)、`ElementTree.parse`(B314×2) | `Execute` 改 `shlex.split`+`shell=False`；DownloadFile 校验 http/https scheme + `# nosec` 注明；门禁脚本改 `defusedxml.ElementTree` |
| ruff | F841 未用变量、E741 歧义变量名、E701 同行多语句、C401 冗余生成器、I001 导入排序、F401 未用导入、UP 系列 | 全部修复；BLE001×2 为有意容错（批量转换跳过坏文件 / AST 求值失败原样返回），加 `# noqa` 说明理由 |
| mypy | `POS` 缺类型注解 | 补 `dict[int, tuple[int,int,int,int]]` |
| pylint | 仅 E0401（xbmc/xbmcaddon 运行环境模块，Kodi 外无法解析） | 非代码缺陷，标注 |

终态：ruff(F/E/BLE) 全通过、bandit 无中高危、mypy 全通过、pylint 无非环境错误。

### 运行时检查（新增 `scripts/tests/test_py_runtime.py`，10/10 通过）
faulthandler + `PYTHONWARNINGS=error::ResourceWarning` 下验证：
- 生成器 `gen_video_osd`/`gen_dialog_keyboard` 产物与仓库**逐字节一致**（幂等）
- `gen_videofullscreen` 生成 XML 合法
- 5 个 patch 脚本在隔离副本**重复运行不产生新变化**（可重入）
- 门禁脚本、`eval_cells` 正常

### 修复中发现并解决的关键回归缺陷
- **生成器-产物漂移**：ant 修复了产物（311xx/空纹理），但生成器模板仍是旧值，重跑会回退。新增 `scripts/sync_generators.py` 同步 7 个生成器的模板常量，使"重新生成=最终产物"。这是本次检查抓到的最有价值的隐藏缺陷。

---

## 4. 交付物

- 修复脚本：`scripts/ant_audit_fix.py`（皮肤真缺陷，幂等，三树同步）、`scripts/sync_generators.py`（生成器模板同步）
- 测试：`scripts/tests/test_py_runtime.py`（运行时全家桶，10 用例）
- 改动：三树 addon.xml、8 个 XML（`Includes.xml` 重命名/空纹理/窗口名/字符串段）、双语言 strings.po、7 个生成器、steamlink default.py、check-skin-focus.py
- 备份：`backup/ant-audit-bak/`（原始 scripts/、addons/、addon.xml）
- 基线：`backup/ant-audit-bak/skin_xml_baseline.md5`

---

## 5. 验证结果与未覆盖范围

**已验证**：三树零差异、焦点门禁 3/3、字符串 38/38 引用完整且全在 31000 段、kdk 真缺陷清零、ruff/pylint/mypy/bandit 全通过、运行时 10/10、device-guard 9/9、VS10 9/9 基线未回归。

**待实机**（沙箱无法覆盖）：Kodi 21 真机加载皮肤后确认 `Includes.xml` 生效（颜色/按钮模板渲染）、`Favorites` 窗口跳转、双语文本显示、OSD 菜单唤出、功能键提示条渲染。
