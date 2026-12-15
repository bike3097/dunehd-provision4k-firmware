# kdk 官方校验报告（KodiDevKit CLI）— skin.bluray @ rc129

本文件记录第三方官方口径校验器 **kdk** 的接入方式、首轮结果、修复项与复测结论。
与 `docs/audit-settings-page-rc129.md`（手写审计，针对设置页四个交互维度）互补：
那份看的是"交互对不对"，这份看的是"皮肤本身合不合 Kodi 的规矩"。

---

## 一、kdk 是什么、怎么用（联网核对官方文档后的结论）

kdk 是 **KodiDevKit** 的命令行版 —— 同一套检查规则的独立发行包，不依赖 Sublime Text，
可在终端与 CI 里跑。它检查 Kodi v21（Omega）与 v22（Piers）的皮肤，共 10 项：
Variables、Includes、Maps、Labels、Fonts、IDs、Images、XML Validation、File Integrity、Kodi Repo。

安装与基本命令：

```
pip install --user kdk
kdk validate /path/to/skin      # 先出摘要，再让你选类目细看（交互式）
kdk validate --list             # 直接打印每条问题（CI 用这个）
kdk validate --json             # 结构化输出，便于脚本二次处理
kdk validate --quiet            # 只看摘要
kdk validate --report           # 另存文本报告
kdk addon validate /path/to/addon   # 校验 Python 插件（按 xbmc/repo-scripts 的评审口径）
kdk textures unpack Textures.xbt    # 解包纹理
```

退出码：有 error 时返回 1，可直接让 CI 失败；加 `--strict` 时 warning 也算失败。

**静音机制**：XML 里写 `<!-- kdk-ignore-file: 类目; 理由 -->`（整个文件）或
`<!-- kdk-ignore: 类目, 类目; 理由 -->`（下一行）可把已知无害项静音，
被静音项不计入 error/warning，但仍在 HTML 报告里带理由列出。本皮肤的 73 个 XML 文件已在使用这套注释。

### 为什么加了一层包装脚本

直接用 `kdk validate <本仓库皮肤目录>` 会多报一条**假问题**：
`addon id skin.bluray does not match folder files` —— 因为仓库里皮肤放在
`packages/mediacenter/kodi-theme-bluray/files/`，而 kdk 按"Kodi 仓库要求 addon id == 文件夹名"来核。
所以新增 `scripts/verify-kdk`：先把 `files/` 拷成 `skin.bluray/` 再校验，
自动处理"未安装 kdk 就打 SKIP 返回 0"，并把 `--json` 结果按类目汇总成中文摘要。

同时给 ant 工程加了 `kdk` target，`ant -f verify/build.xml` 的 `all` 现在跑三层：
Xerces XML 合法性 → skin_audit.py 语义审计 → kdk 官方十项。

---

## 二、首轮结果（修复前）

```
kdk 3.4.0 · Kodi omega · 皮肤 skin.bluray
errors=0  warnings=2  muted=722
```

未静音的两条，都在 Kodi 仓库提交规则上：

| # | 位置 | 规则 | 问题 |
|---|---|---|---|
| 1 | addon.xml:27 | repo.schema | `<news>` 1516 字符，超过 1500 上限 |
| 2 | addon.xml:3 | repo.id-mismatch | addon id 与文件夹名不一致（**包装后消失**，属校验路径假象） |

被静音的 722 条里，XML Validation 占 707（invalid-tag 225 + redundant 479 + invalid-attr 3），
另外 Fonts 10（旧式 unicode 属性 / 未使用字体）、IDs 5（窗口写数字 id 而非语义名）。
这些此前用文件内 `kdk-ignore-file` 一律静音了 —— 但"全部静音"等于没有校验，
本轮按"能不能判定为无害"逐类处理。

---

## 三、本轮修掉的（全部是 kdk 抓出来、我上一轮手写审计没覆盖的）

| # | 类别 | 数量 | 性质 | 处理 |
|---|---|---|---|---|
| 1 | `<news>` 超长 | 1 条 | Kodi 仓库硬规则，会被打回 | 压缩 rc129 条目到 287 字符，全文降到 1350 |
| 2 | `<coordinates>` 内 `<width>/<height>/<system>` | 139 处 / 71 文件 | Kodi 只读 `<coordinates>` 里的 left/top，其余子标签从不解析（纯冗余，零风险） | 全部删除 |
| 3 | 非 grouplist 控件上的 `<itemgap>` | 46 处 / 28 文件 | `CGUIControlFactory` 把 itemgap 读进 buttonGap 后**只传给 CGUIControlGroupList**，list/fixedlist/panel/wraplist 一概不读 → 写了等于没写 | 删除（保留全部 grouplist 的 itemgap，那是真生效的） |
| 4 | `<radiosize>` | 20 处 | Kodi 不读 `radiosize`，radio 标记会退回默认尺寸 16px，与作者写的 24 不符 | 改为 `<radiowidth>/<radioheight>` |
| 5 | `<texturefocus condition="...">` | 3 处 | **真行为缺陷**：`GetTexture` 只取第一个同名子节点、不读 condition，所以那对"box 真/假"条件纹理里后一条永远不生效；而 box=true 自引入起就没有调用方 | 收敛成单条焦点纹理，删掉死分支与随之失效的 `box` 参数、`ThemeOSDBoxVar`/`ThemeOSDBoxFocusVar` 两个变量 |

第 5 项值得单独说：它是 kdk 的 `xml.invalid-attr` 唯一命中的三条，
而它背后是一个**从没生效过**的功能分支 —— 手写审计只审布局与交互，看不到这种"写了但 Kodi 不这么读"的死代码。

---

## 四、复测

```
kdk 3.4.0 · Kodi omega · 皮肤 skin.bluray
errors=0  warnings=0  muted=517
结论: PASS
```

| 校验 | 结果 |
|---|---|
| kdk（官方十项） | errors 0 / warnings 0 / muted 517，Kodi Repo 项全清 |
| skin_audit.py | 8 项 PASS（xml 80 / info 129 / var 83 / include 411（63 提示）/ texture 631 / po 252 / localize 325（93 提示）/ version 1） |
| ant | `BUILD SUCCESSFUL`（validate + audit + kdk 三层） |
| smoke | PASS=162 FAIL=0 SKIP=104 |

修复前后：muted 722 → 517，未静音的 error/warning 2 → 0。

---

## 五、剩下 517 条为什么不动（逐类说明）

| 类目 | 数量 | 判断 |
|---|---|---|
| XML Validation · xml.redundant | 479 | 与 `<defaults>` 同值的显式写法（如 `<aligny>` 与默认值相同）。Kodi 完全容忍，逐条删除会让 diff 淹没 60 多个文件，且换 Kodi 版本时默认值可能变 —— 保留显式写法更稳 |
| XML Validation · invalid-tag | 23 | 全是"Kodi 忽略这个标签"的历史写法（progress 上的 texturesliderbackground/bar、image 上的 `<border>`、edit 的 textcolor2/bordersize、slider 的 texturebg 系列、Includes 里带 `$PARAM[itemgap]` 的 list itemgap 等）。删它们要连带改调用方参数，收益低于回归风险，留作下一轮清理 |
| Fonts | 10 | 旧式 `unicode` 属性（Kodi 已忽略）与未使用字体定义，属刻意保留的字体集兼容层 |
| IDs | 5 | 窗口写数字 id（10000 / 10116）而非语义名。数字 id 在 CPM 固件与旧 Kodi 上同样有效，且本皮肤不投官方仓库 |

这四类都保留原有 `kdk-ignore-file` 注释与理由，属于"已裁决、有记录"的技术债，不是未处理项。

---

## 六、可复用命令

```
# 只要官方校验（未装 kdk 会 SKIP 且退出 0）
bash scripts/verify-kdk
bash scripts/verify-kdk --list      # 连被静音的也打出来
bash scripts/verify-kdk --strict     # warning 也算失败

# 三层一起跑
/home/user/tools/apache-ant-1.10.18/bin/ant -f packages/mediacenter/kodi-theme-bluray/verify/build.xml
bash scripts/smoke-test-dune

# 单独校验 Python 插件（例如预装的 filteredmovies 源码）
kdk addon validate /tmp/plug/filteredmovies/plugin.video.filteredmovies
```

## 七、未覆盖

- 仍是静态校验：kdk 不跑 Kodi，观感与运行期行为（尤其本轮删掉的 itemgap、radiosize 改动）
  只能刷机确认；这些改动都是"Kodi 原本就不读"的标签，理论上画面零变化。
- kdk 的规则库是第三方维护，个别条目可能与 Kodi 实际行为有偏差；本轮凡涉及"删了会不会变样"的判断，
  都回到 Kodi Omega 源码（GUIControlFactory / GUIAction / CGUIWindowSettingsCategory）核对过再动手。