# R158 首次刷机设置向导 SSH/SMB 单选按钮文字偏上修复（2026-12-19）

## 1. 反馈与根因

- 反馈：初次刷机进入 CoreELEC 设置向导，在“开启/关闭 SSH、SMB”这一步，SSH 和 SMB 两个文字偏上，看起来不在单选按钮方框内。
- 定位：该向导窗口来自 `service.coreelec.settings` 插件的
  `skins/Default/1080i/service-CoreELEC-Settings-wizard.xml`（`oe.py` 固定以 `Default` 皮肤加载）。
- 根因：`1406`（SSH）/ `1407`（Samba）两个 `radiobutton` 仅配置了坐标、高度、`textoffsetx=45` 和按钮九宫格贴图，**没有声明字体、文字颜色及垂直对齐**。在 1080p 字体（`font13_title` 28px）和 75px 高按钮下，文字按默认顶部对齐绘制，落在按钮上沿甚至方框外，表现为“文字偏上”。
- 同窗口的 `1401`/`1402` 按钮已声明 `font13_title`、`white`、`align=center`；`skin.bluray` 中其他单选按钮均显式写 `aligny=center`。

## 2. 修复内容

新增构建期补丁脚本：

`projects/Amlogic-ce/packages/mediacenter/CoreELEC-settings/scripts/patch-r158-wizard-ui.py`

- 在 `post_patch` 阶段针对上游源码 `skins/Default/1080i/service-CoreELEC-Settings-wizard.xml`：
  - 仅修改 `id="1406"` 与 `id="1407"` 两个 `radiobutton`；
  - 在 `<label />` 后补齐：
    - `<font>font13_title</font>`
    - `<textcolor>white</textcolor>`
    - `<align>left</align>`
    - `<aligny>center</aligny>`
  - 保留原有 `<textoffsetx>45</textoffsetx>` 与按钮焦点/非焦点贴图；
  - 带幂等标记 `R158_WIZARD_RADIO_ALIGN`，重复执行不会重复插入。
- `CoreELEC-settings/package.mk` 的 `post_patch()` 调用该脚本（上游源码下载后、Makefile 拷贝到
  `resources/skins/Default/1080i` 与 `resources/skins/skin.estuary/xml` 之前生效）。
- `scripts/lint-scope.txt` 加入该脚本，纳入 Python 静态检查。
- `scripts/smoke-test-dune` 新增 `34d. R158` 门禁：用最小 XML 样例实际执行补丁两次，验证
  `1406/1407` 恰好生成 2 组 `aligny=center`、2 组 `font13_title` 且幂等，并检查 `package.mk` 已调用。

## 3. 验证结果

| 检查 | 结果 |
|---|---|
| 使用真实上游 533453227da6 版 `service-CoreELEC-Settings-wizard.xml` 执行补丁两次 | 成功，输出 XML 良构；`1406/1407` 均含字体/白字/垂直居中 |
| `bash scripts/lint.sh -v` | `FAIL=0 SKIP=1`（仅 aarch64 交叉 ASan 缺工具链 SKIP） |
| `./scripts/smoke-test-dune` | `PASS=261 FAIL=0 SKIP=112`（新增 R158 1 条 PASS） |

说明：本机无固件镜像构建产物与真机，尚未做真实屏幕像素级复核；需要构建新镜像后确认首次刷机向导里的 SSH/SMB 文字垂直居中。

## 4. WB/真机验收

1. 构建含本提交的镜像，全新刷机进入首次设置向导，翻到 SSH/SMB 页面。
2. 确认两个单选按钮文字在 75px 方框内垂直居中，不再压上边框或落到框外；选中/未选中的贴图和文字颜色正常。
3. 确认按钮点击仍然切换 SSH/SMB 状态，后续页面布局未受影响。