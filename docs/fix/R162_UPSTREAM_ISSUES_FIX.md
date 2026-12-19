# R162 上游已知问题修复与复测报告

日期：2026-12-19
分支：`coreelec-21-cpm`
范围：R161 全仓源码审计报告「五、已知限制与遗留项」第 3 条列出的 4 类上游既有非阻断问题，共修改 8 个源码/配置文件，并补充 `scripts/smoke-test-dune` 回归断言。

## 一、修复内容

### R162-1 locale addon 默认设置 XML 引号缺失

- 文件：`packages/addons/service/locale/source/settings-default.xml`
- 问题：第 3 行 `<setting id="locale" default="true>en_GB</setting>` 的属性引号未闭合，XML 无法解析。
- 修复：改为 `<setting id="locale" default="true">en_GB</setting>`，语义保持 `en_GB` 默认值不变。

### R162-2 v4l-utils kvim2 键表 TOML 重复键

- 文件：`packages/sysutils/v4l-utils/keymaps/kvim2.toml`
- 问题：`0x111` 在第 39 行已映射为 `KEY_ESC`，第 49 行再次映射为 `KEY_TEXT`，TOML 解析报重复键。
- 修复：保留先出现的 `0x111 = "KEY_ESC"`，将重复行改为注释说明；无硬件键值依据，不臆造新的 scancode。
- 备注：若后续真机确认该键实际为 `KEY_TEXT`，只需调整映射值，不影响其他按键。

### R162-3 meson package.mk 函数重复定义

- 文件：`packages/python/devel/meson/package.mk`
- 问题：上游历史提交 `ccc7e504da` 将原 `make_host()` 改名为 `makeinstall_host()`，导致文件内出现两个同名 `makeinstall_host()`，缺少 `make_host()`。
- 修复：恢复第 14 行函数名为 `make_host()`，保留第 19 行 `makeinstall_host()`；与 `ccc7e504da^` 原始定义一致。

### R162-4 5 个补丁不满足 `git apply` 严格格式解析

以下补丁由 GNU patch 可宽松解析，但 `git apply` 报错；修复仅调整补丁格式/上下文行数，不改变补丁语义：

1. `packages/addons/addon-depends/tslib/patches/tslib-06-linear-print-coordinates.patch`
   - 第 17 行上下文行补回前导空格（` \t\t`）。
2. `projects/Amlogic-ce/packages/linux-driver-addons/dvb/media_tree/patches/media_tree-07-fix-si2157-init.patch`
   - 第 10 行上下文行补前导空格（` \tcmd.rlen = 1;`）。
3. `packages/addons/addon-depends/vdr/patches/vdr-02-disable-logspam.patch`
   - hunk 头 `@@ -777,11 +777,6 @@` 按实际行数修正为 `@@ -777,10 +777,5 @@`。
4. `packages/multimedia/ffmpeg/patches/libreelec/ffmpeg-003-pgs-bt2020-colorspace.patch`
   - 空上下文行补空格前缀；最后一个 hunk 头 `@@ -680,6 +713,11 @@` 修正为 `@@ -680,5 +713,10 @@`。
5. `projects/Generic/devices/x11/patches/linux/linux-revert-fbdev--Make-registered-fb---private-to-fbmem-6-1.patch`
   - 第二个 hunk 头 `@@ -627,10 +627,16 @@` 修正为 `@@ -627,9 +627,15 @@`。

### R162-5 回归门禁

- 文件：`scripts/smoke-test-dune`
- 新增 `34g. R162 上游已知问题修复回归` 共 4 条断言：
  - locale `settings-default.xml` 可被 XML 解析器解析；
  - `kvim2.toml` 可被 TOML 解析器解析（无重复键）；
  - `meson/package.mk` 中 `make_host`/`makeinstall_host` 各定义一次；
  - 5 个上游补丁通过 `git apply --numstat` 严格格式校验。

## 二、复测结果

| 检查项 | 结果 |
|---|---|
| `bash scripts/lint.sh` | **FAIL=0 SKIP=1**（仅缺 aarch64 交叉 ASan 工具链） |
| `bash scripts/smoke-test-dune` | **PASS=272 FAIL=0 SKIP=112**（较 R161 增加 4 条 R162 断言全部 PASS） |
| `bash scripts/ci-local.sh` | **FAIL=0 SKIP=6** |
| XML 全仓解析 | 213 个，仅 `config/addon/dummy.xml` 为 0 字节占位模板（预期），`locale` XML 已通过 |
| TOML 全仓解析 | 13 个，**bad=0** |
| JSON 全仓解析 | 8 个，2 个 `config/noobs/*.json` 为带注释模板（既有预期），无新增问题 |
| `.patch` 严格校验 | 889 个全部通过 `git apply --numstat`，**bad=0** |
| 5 个补丁上下文重建校验 | 按 hunk 上下文重建旧文件后，5 个补丁 `git apply --check` 与 `patch -p1 --batch --fuzz=0 --dry-run` 均 rc=0 |
| `tools/pkgcheck` | FAIL 由 12 条降为 11 条；meson 重复定义已消除，其余 11 条为脚本误报（条件分支同名函数、多行 find 正则、反引号引用前文变量） |
| `git diff --check` | 非 `.patch` 文件 rc=0；`.patch` 文件因 unified diff 上下文行必须保留空格/制表符前缀会报尾随空白提示，属补丁格式本身，不影响 `git apply` / `patch` 校验 |

## 三、WB 注意事项

1. 本轮改动均可在干净构建时直接生效，无额外配置；建议 WB 构建机拉取最新 `coreelec-21-cpm` 后执行一次完整编译确认。
2. `kvim2.toml` 保留 `0x111 = "KEY_ESC"` 为无硬件信息下的保守选择，如真机键值实测不同再调整。
3. `ffmpeg`、`tslib`、`media_tree`、`fbdev` 补丁上下文行含空格/制表符前缀是 unified diff 规范要求，不要用自动格式化工具去掉。
4. `tools/pkgcheck` 剩余 11 条 FAIL 均为已知误报，可作为后续改进 pkgcheck 解析器的候选，不阻断构建。

## 四、本轮变更文件

- `packages/addons/service/locale/source/settings-default.xml`
- `packages/sysutils/v4l-utils/keymaps/kvim2.toml`
- `packages/python/devel/meson/package.mk`
- `packages/addons/addon-depends/tslib/patches/tslib-06-linear-print-coordinates.patch`
- `packages/addons/addon-depends/vdr/patches/vdr-02-disable-logspam.patch`
- `packages/multimedia/ffmpeg/patches/libreelec/ffmpeg-003-pgs-bt2020-colorspace.patch`
- `projects/Amlogic-ce/packages/linux-driver-addons/dvb/media_tree/patches/media_tree-07-fix-si2157-init.patch`
- `projects/Generic/devices/x11/patches/linux/linux-revert-fbdev--Make-registered-fb---private-to-fbmem-6-1.patch`
- `scripts/smoke-test-dune`
- `docs/fix/R162_UPSTREAM_ISSUES_FIX.md`
- `docs/fix/R161_FULL_SOURCE_AUDIT_RETEST.md`（补记 R162 已处理）