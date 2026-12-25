# R241 全量门禁复测与推送日志

日期：2026-12-25
仓库：`/home/user/Doubao/chats/38459604496519170/beta23-src`
分支：`coreelec-21-cpm`（远端 `origin`：`github-dune:bike3097/dunehd-provision4k-firmware.git`）
基线提交：`15f9000c43`（R241：皮肤 UI 布局加固，OSD 时间码防截断与全屏时间到秒）
目标版本：固件 `1.0.1R1beta93`、`skin.bluray 2.0.0~rc170`

## 一、本轮执行环境与工具

| 工具 | 版本 / 路径 |
| --- | --- |
| Python | 3.11.9（`/home/user/.local/bin/python3`） |
| Bash | GNU bash 5.1.16 |
| dash | `/bin/dash` 可用 |
| ShellCheck | 0.11.0 |
| ruff | 0.17.8（独立 CLI `/home/user/.local/bin/ruff`） |
| Apache Ant | 1.10.18（`/home/user/tools/apache-ant-1.10.18/bin/ant`） |
| JDK | OpenJDK 11.0.33.1（`JAVA_HOME=/usr/lib/jvm/java-11-openjdk-amd64`） |
| kdk | 3.4.0（Kodi Omega，`/home/user/.local/bin/kdk`） |

## 二、Python 全家桶

命令：`bash scripts/lint.sh -v`（白名单 `scripts/lint-scope.txt`，48 个自研 Python 文件）

| 工具 | 结果 |
| --- | --- |
| `py_compile`（compile 语法检查） | PASS（48 个） |
| `pyflakes` | PASS |
| `flake8` | PASS |
| `pylint`（`scripts/pylintrc`） | PASS |
| `black --check` | PASS |
| `mypy --ignore-missing-imports` | PASS |
| `ruff check --select F,E9` | PASS（48 个文件 All checks passed） |

FilteredMovies 插件源码（`fm.tar.gz`，8 个补丁 git apply 零 fuzz）：

- `py_compile`：15 个 Python 文件，0 失败；
- `xml`：8 个 XML 文件，0 失败；
- `R215 0008`：`defaultcontrol=10` 断言通过；
- `pyflakes`：PASS；
- `ruff check --select F,E9`：PASS（All checks passed）。

## 三、XML 全家桶

| 检查 | 结果 |
| --- | --- |
| 自研 XML 全量 ElementTree（dune-control / dune-features / emby4 / jellyfin / kodi-theme-bluray） | PASS（88 个文件，0 失败） |
| 皮肤 XML 数量 | 81 个 |
| Ant Xerces `validate`（81 个皮肤 XML） | PASS（81 file(s) successfully validated） |
| `skin_audit.py` | PASS：xml 81 / info 129 / var 92 / include 570 / texture 485 / po 260 / localize 352（94 条为已人工确认的内核字符串提示）/ version 1 / focus 203，失败 0 |
| `verify-skin-clean.py` | PASS（include 58 全部被使用、media 150 全部被引用、无重复控件 id/死项/透明误用） |
| `skin_button_contract.py` | PASS（78 checks） |
| kdk 官方校验 | PASS（errors=0，warnings=0，muted=0） |

## 四、Ant 全家桶

命令（工作目录仓库根目录，`JAVA_HOME=/usr/lib/jvm/java-11-openjdk-amd64`）：

```sh
ant -f packages/mediacenter/kodi-theme-bluray/verify/build.xml validate audit kdk lint
```

结果：`BUILD SUCCESSFUL`（总耗时 2 分钟 0 秒）

- `validate`：Xerces 81 个皮肤 XML 通过；
- `audit`：`skin_audit.py` 全部通过；
- `kdk`：errors=0、warnings=0；
- `lint`：仓库级 `scripts/lint.sh` 通过（该目标按设计设 `LINT_NO_KDK=1`，并跳过本机缺失的 aarch64 交叉 ASan，故内部 SKIP=2、FAIL=0）。

## 五、Shell 全家桶

命令：`bash scripts/lint.sh -v`（白名单内 64 个 Shell 脚本）

- `bash -n`：全部 PASS；
- `dash -n`：非 bash 脚本全部 PASS；
- `shellcheck -s bash -S warning -f gcc`：全部 PASS（0 条 warning）。

## 六、kdk 官方校验

- 版本：kdk 3.4.0 · Kodi Omega · 皮肤 `skin.bluray`；
- 汇总：**errors=0　warnings=0　muted=0**，结论 PASS；
- 说明：`kdk --list` 原始报告中的 `1080p/DialogVolumeBar.xml` `Player.VolumePercent` 属于固件 Kodi 补丁 108 注册的自定义 info，包装脚本 `scripts/verify-kdk` 按既有白名单显式放行，不计入 error；皮肤文件内未使用 kdk-ignore 静音注释（muted=0）。

## 七、额外复测（`scripts/audit-extra-scope.sh`）

结果：`FAIL=0　SKIP=2　RC=0`

| 步骤 | 结果 |
| --- | --- |
| `filteredmovies-source` | PASS（8 补丁零 fuzz、15 Python、8 XML、R215 断言、pyflakes、ruff 全过） |
| `python-ruff-FE9` | PASS |
| `xml-scope` | PASS（88 个自研 XML 良构） |
| `ant-full` | PASS（validate/audit/kdk/lint 全目标 BUILD SUCCESSFUL） |
| `dtb-consistency` | SKIP：`dtc` 未安装；已用 `cmp` 确认 `dtb.img` 与 `sc2_s905x4_tencent_aurora4pro.dtb` 字节完全一致 |
| `aarch64-asan` | SKIP：本机未安装 `aarch64-linux-gnu-gcc` / `qemu-aarch64`（x86_64 ASan+UBSan 8 组参数已通过） |

## 八、本轮测试脚本修正

`scripts/audit-extra-scope.sh` 做环境健壮性修正（不改业务代码）：

1. 新增 `run_ruff()`：优先 `python3 -m ruff`，当前解释器无 ruff 模块时回退到独立 `ruff` CLI，避免环境差异误报 FAIL；
2. `audit_ant()`：支持 `ANT_BIN`，未配置 `JAVA_HOME` 时从 `java -XshowSettings:properties -version` 推导；
3. `audit_dtb()`：`dtb.img` 与单板 DTB 字节比对通过后，缺 `dtc` 返回 3 明确记为 SKIP，不再产生空日志 FAIL。

修正后已复跑：`bash scripts/lint.sh -v` → `FAIL=0 SKIP=1`（仅缺 aarch64 交叉工具链）；`bash scripts/audit-extra-scope.sh` → `FAIL=0 SKIP=2`（缺 `dtc` 与 aarch64 交叉工具链）。

## 九、结论与提交推送

- 本轮要求的 **Python 全家桶、XML 全家桶、Ant 全家桶、Shell 全家桶、kdk** 全部 PASS；
- 无新增源码缺陷，未改动皮肤/固件业务逻辑；
- 已提交并推送至 `origin/coreelec-21-cpm`（提交内容：`scripts/audit-extra-scope.sh` 环境适配 + 本检查日志 + R241 报告回链；基线 `15f9000c43` 已包含 R241 皮肤 UI 修复）。
- 尚需 WB 构建 beta93 后真机验收的项目保持不变（见 `docs/fix/R241_skin_ui_layout.md` 第六节与 `docs/wb-followup-R241.md`）。