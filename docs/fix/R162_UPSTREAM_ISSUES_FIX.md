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

## 三、WB 处理事项（必须执行）

> 本机已通过当前环境可执行的全部门禁，但受宿主机缺少 aarch64 交叉工具链、Kodi/Emby 构建树、ant/JDK 等限制，全语言全家桶中的 6 项为 SKIP，不能视为 PASS。请 WB 在构建机/CI 上按下列清单补跑并归档证据，**验收标准是 `FAIL=0 SKIP=0`，不得把 SKIP 记为 PASS，不得删除或放宽断言。**

### 3.1 WB 待办总表

| ID | 事项 | 本机现状 | WB 动作 | 验收标准 |
|---|---|---|---|---|
| **WB-R162-01** | 全语言本地门禁总复跑 | `ci-local.sh` FAIL=0 SKIP=6 | 拉取 `coreelec-21-cpm` 最新提交，准备完整工具链与构建树后执行 `CI_LOG_DIR=<归档目录> bash scripts/ci-local.sh` | 输出 `FAIL=0 SKIP=0`；lint / aipq-bench / skin-audit / asan-aarch64 / fastvfs-harness / fastvfs-builtin / emby-r146-tests / compile-check-all / smoke / ant 全部 PASS |
| **WB-R162-02** | aarch64 ASan+UBSan | 缺 `aarch64-linux-gnu-gcc` / `qemu-aarch64`，SKIP | 安装交叉编译器、qemu-user 与 arm64 sysroot 后执行 `bash scripts/asan-aarch64.sh`，并确认 `lint.sh -v` 不再 SKIP 交叉 ASan | 8 组参数矩阵全部 PASS，无 AddressSanitizer / UBSan 报错、无超时 |
| **WB-R162-03** | Python / Shell / C 静态检查全家桶 | `lint.sh` FAIL=0 但 aarch64 ASan 工具缺失 SKIP=1 | 在构建机补齐 pyflakes / flake8 / pylint / black / mypy、shellcheck、cppcheck、clang-tidy、aarch64 交叉工具后执行 `bash scripts/lint.sh -v` | 汇总 `FAIL=0 SKIP=0`；Python/Shell/C/皮肤各工具无跳过、无告警失败 |
| **WB-R162-04** | FastVFS 源码重建与闭环 | 宿主 libcurl 7.81 < 7.83，重编 SKIP；仅预编译夹具 PASS=36 | 使用构建机 libcurl ≥ 7.83（或 `CURL_CFLAGS`/`CURL_LIBS` 指向新库）执行 `bash tools/fastvfs-harness/build_and_run.sh`、`bash tools/fastvfs-harness/build_and_run_builtin.sh` | 两项均 rc=0，独立 harness 7 场景 + 内置 FastVFS 闭环全部 PASS |
| **WB-R162-05** | Emby 单测 + 双补丁干净基线编译检查 | 缺 `build.*` 源码树/基线 tar，SKIP | 构建机准备 Kodi 基线 tar 与 `compile_commands.json` 后执行 `bash tools/emby-r146/run_tests.sh`、`bash tools/emby-r146/compile_check_all.sh` | Emby mock 单测全部通过；FastVFS + Emby 双补丁 `patch --fuzz=0` 无 `.rej/.orig`，`compile_check.py` 检查通过 |
| **WB-R162-06** | 皮肤 / Android Java 侧门禁 | 缺 ant / 有效 `JAVA_HOME`，SKIP | 安装 OpenJDK 11 + ant 后执行 `JAVA_HOME=<jdk> ant -f packages/mediacenter/kodi-theme-bluray/verify/build.xml validate audit kdk lint`（或由 `ci-local.sh` 自动执行） | `validate / audit / kdk / lint` 全部通过 |
| **WB-R162-07** | 全量干净构建 | 本机无构建环境，未执行 | 从最新 `coreelec-21-cpm` 执行干净构建，重点确认 `meson:host` 构建、locale addon XML 解析、5 个修复补丁零 fuzz 应用 | 构建成功；日志无补丁 reject/失败、无 meson 函数缺失/重复报错、无 XML/TOML 解析报错 |
| **WB-R162-08** | kvim2 键值硬件确认 | 无硬件键值依据，保守保留 `0x111 = "KEY_ESC"` | 真机确认 `0x111` 对应按键；若实测为 `KEY_TEXT`，只改该映射值并回归 | 真机按键行为与映射一致；若调整需附真机验证记录 |
| **WB-R162-09** | `pkgcheck` 剩余 11 条 FAIL 复核 | 已从 12 条降至 11 条，均为脚本误报 | 确认不阻断构建；如需治理解析器，单独开提交/分支，不与本轮修复混提 | 给出 11 条均为误报的确认记录；不得通过放宽规则掩盖真实新增告警 |

### 3.2 WB 分阶段执行顺序

1. **阶段 0 · 环境准备**：确认 aarch64 交叉工具链 + qemu-aarch64、libcurl ≥ 7.83、Kodi 基线 tar 与 `compile_commands.json`、OpenJDK 11 + ant、全部 Python/Shell/C 检查工具可用。
2. **阶段 1 · 静态与单元门禁**：执行 `CI_LOG_DIR=<归档目录> bash scripts/ci-local.sh`，将完整日志归档到 WB 日志目录或 `docs/fix/`；逐项确认无 SKIP。
3. **阶段 2 · 专项补跑**：对阶段 1 中仍被标记为 SKIP 的项，按 WB-R162-02 ~ 06 单独执行并保存原始输出；任何失败先定位根因，不得改断言规避。
4. **阶段 3 · 干净构建与补丁验证**：按 WB-R162-07 完成构建，确认 5 个修复补丁、meson、locale、kvim2 在真实构建链路生效。
5. **阶段 4 · 真机确认与归档**：按 WB-R162-08 完成 kvim2 键值确认（如适用），将以下证据回填到交付记录：
   - 代码提交号（起始基线 `4e668a0d74` 或更新提交）；
   - 每条命令原始日志路径；
   - `ci-local.sh` 汇总行（必须含 `FAIL=0 SKIP=0`）；
   - 构建产物校验值（SHA256）与构建日志；
   - 未通过项/剩余风险及责任人。

### 3.3 其他注意事项

1. 本轮改动均可在干净构建时直接生效，无额外配置。
2. `ffmpeg`、`tslib`、`media_tree`、`fbdev` 补丁上下文行含空格/制表符前缀是 unified diff 规范要求，不要用自动格式化工具去掉。
3. `scripts/lint.sh` 与 `scripts/ci-local.sh` 对依赖缺失默认记 SKIP 且仍可能返回 0；WB 验收必须检查输出中的 `SKIP=0` 及每个步骤 PASS，不能只看退出码。
4. 若 WB 环境确实无法提供某项依赖，必须由 WB/产品书面记录风险接受与替代验证，不能直接标 PASS。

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