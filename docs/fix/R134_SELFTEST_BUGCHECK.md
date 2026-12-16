# R134 自检脚本 v4.4 bug 检查与修复

日期：2026-12-17  
脚本：`packages/addons/script/dune-features/scripts/dune-selftest.sh`（`SELFTEST_VER=4.4`）

## 发现并修复的 bug

1. **XML 修复判据会扫到注释，导致误判 PASS**
   - 旧实现用整文件 `grep` 检查 `DialogConfirm` 根层 depth / 是否仍有 `group`，文件头注释里恰好写着这两个示例标签，可能把旧版也判成已修复。
   - 修复：新增 `xml_clean` / `xml_has`，用 awk 状态机剥离多行及行内 XML 注释，再按固定字符串匹配；不看注释内容。
   - 同步把 20d 的 DialogSelect、DialogKeyboard、DialogConfirm、VideoOSD、SkinSettings、Startup、Variables、Settings 判据统一走非注释内容；Variables 只检查 `MenuBgTextureVar` 块内是否含 `ui.theme`。

2. **DialogKeyboard grouplist 计数按行算，压缩写法会漏判**
   - 旧实现 `grep -c '<control type="grouplist">'` 统计匹配行数，若多个控件写在同一行会只算 1。
   - 修复：改为 `grep -o -F ... | wc -l` 按实际出现次数计数。

3. **主题运行态检查对空值误报 WARN**
   - rc136 的 Variables 已对 `menu.bg_theme/bg_style/nav.style` 留空做跟随 `ui.theme` 的兜底；旧逻辑在 `ui.theme=1` 时把空值也判为不一致，会产生假警告。
   - 修复：新增 `_THEME_PATCH_OK` 标记；已部署 rc136 补丁且对应项为空时按兜底跟随放行；旧皮肤没有兜底或显式 0/1 冲突时继续 WARN；提示文案明确“一致或由变量兜底跟随”。

4. **gs_value 在单行/同行多 setting 的 XML 上解析失败**
   - 旧实现用贪婪 sed 取第一个含目标 id 的整行，若 `<settings>` 被压成一行，`.*>` 会吞到末尾闭合标签，导致读到空值。
   - 修复：读取前先剥离 XML 注释并按 `><` 拆分标签再定位目标 `<setting>`；保留 `value="..."` 属性式与 `>text<` 文本式两种解析，&amp; 等实体仍由 `gs_unescape` 还原。
   - 验证：单行 `a=1 b=x&y`、多行含注释 `a=2 b=3` 均正确。

5. **新增回归测试**
   - `scripts/smoke-test-dune` 增加：
     - 最新皮肤补丁 + 主题项留空 → 必须 PASS，不得误报 WARN；
     - `DialogConfirm` 仅注释含 depth/group → 必须 WARN，不得误判修复；
     - 原有显式 `ui.theme=1 + 背景/导航=0` → 必须 WARN；
     - 单行 XML 场景由 mock 设置文件覆盖验证。

## 验证结果

- `bash scripts/lint.sh -v`：FAIL=0 SKIP=1（仅 aarch64 ASan 依赖缺失），Python 全家桶 / bash -n / dash -n / shellcheck / C / kdk 全过。
- `bash scripts/smoke-test-dune`：PASS=237 FAIL=0 SKIP=104。
- `bash scripts/ci-local.sh`：PASS lint/aipq-bench/skin-audit/smoke/ant，FAIL=0，仅 asan-aarch64 SKIP。
- 额外边界用例：最新补丁空值兜底、旧皮肤空值告警、仅注释 DialogConfirm 告警、行内注释保留正常标签、boot-trace 缺 SUMMARY 告警、`/flash` rw 告警、单行 guisettings 解析均通过。
- 版本号递增到 `4.4`，便于区分已修复脚本与上一版 v4.3。
