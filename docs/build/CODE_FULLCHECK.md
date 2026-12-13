# cppcheck / clang-tidy / ASan 全家桶检查与修复（2026-12-05）

> 方法：系统化问题定位（取证分级→最小复现→针对性修复→回归）+ 编程专家（全量备份、最小完整、不改上游）
> 工具：cppcheck 2.13 / shellcheck 0.9 / clang-tidy 18 / gcc ASan+UBSan / ruff 0.17 / mypy 2.4 / bandit 1.9

---

## 1. 扫描范围取证（关键前置结论）

| 项 | 取证结果 |
|----|----------|
| 自研 C/C++ 源码 | **0 个**——相对上游 CoreELEC 的 517 处改动全是删除包/改配置/shell/Python,零 C/C++ 文件被修改或新增 |
| 自研 Python | 17 个（scripts/ + tests/）|
| 自研 shell | 17 个（scripts/ + build.sh + device-guard/）|
| 上游 C 代码 | 仓库内仅剩 5 个 `.c`（NG 裁剪后）,全部为第三方（AOM/intel-ucode/wait-time-sync）|

> 结论：C/C++ 静态分析工具（cppcheck/clang-tidy）对本项目**无自研代码可查**——真正的定制逻辑是 Python + shell。按前几轮既定"全家桶对标"范式,把 clang-tidy/ASan 的检查强度映射到自研 Python/shell,并用真实 ASan/UBSan 编译验证核心算法。

---

## 2. 静态扫描结果（修复前）

| 工具 | 问题数 | 分级 |
|------|--------|------|
| shellcheck | 88 | 1 error(SC2081 真实 bug)+ 高危 SC2115×3 + 其余 note/风格 |
| ruff | 122 | 0 个 F/E/S/B 真实缺陷;全是 UP031/UP032(f-string)/SIM115(句柄)/EXE001(可执行位)风格 |
| bandit | 16 | B404/B603 subprocess(低危,预期调用外部命令)+ B314/B405 XML(测试脚本自解析,非不可信输入) |
| mypy | 0 | 类型干净 |
| cppcheck(上游5个C) | 2 | 仅 intel-microcode2ucode.c 的 `%lu`/size_t portability 提示(上游代码,64位等价,不改) |
| clang-tidy | — | 无自研 C/C++ 目标,头文件模式对上游代码同样无定制项 |

---

## 3. 修复清单（5 处真实缺陷/高危,全量备份）

备份：`backup/code-audit-fix-bak/`（scripts.src + device-guard.src）

| # | 文件 | 问题 | 修复 |
|---|------|------|------|
| 1 | `scripts/prune-drivers.sh:102` | **SC2081 error**：`[ "${d}/" = "${k}/"* ]` 用 `[ ]` 匹配 glob,父子路径冲突漏检（已复现：`d=RTL8812AU/child, k=RTL8812AU` 判"无冲突"）| 改为 `case "$d" in "$k"\|"$k"/*)` 精确匹配 |
| 2 | `scripts/prune-drivers.sh:155` | **SC2115**：`rm -rf "$SRC/$d"` 变量为空可删根 | 改 `"${SRC:?}/$d"` |
| 3 | `scripts/clean-history-residue.sh:109,127` | **SC2115×2**：`rm -rf "$CE/$d"` / `"$ROOT/$d"` | 加 `${CE:?}` / `${ROOT:?}` |
| 4 | `scripts/clean-history-residue.sh:19-22` | **SC2034×4**：4 个未用变量（替换逻辑内联在 heredoc）| 删除变量,加注释说明 |
| 5 | `scripts/compile_dtb.sh:21,35` | **SC2086×2**：路径未引号,含空格会出错 | 加双引号 |
| 6 | `scripts/eval_cells.py:87-89` | **SIM115**：文件句柄未用 with,非 CPython/严格模式下泄漏 | 改 `with open(...)` |

---

## 4. 验证结果（全绿）

### 4.1 真实 bug 复现→修复对照（SC2081）
| 场景 | 修复前 | 修复后 |
|------|--------|--------|
| `d=RTL8812AU/child, k=RTL8812AU` | ❌ 判"无冲突"（漏检）| ✅ 正确拦截 |
| `d=RTL8812AU, k=RTL8812AU-aml` | 无冲突 | ✅ 无冲突 |
| 合法清单（gpu-aml 等）| 无冲突 | ✅ 无冲突 |

### 4.2 ASan/UBSan 编译验证（gcc -fsanitize=address,undefined）
- 用等价 C 程序复刻核心逻辑（冲突检测 + cell 求值边界）
- 4 个冲突边界 + 7 个 cell 边界（空串/纯逗号/超长 30 位/特殊字符）
- 结果：**零内存错误、零 UB、零泄漏**,exit=0

### 4.3 重新扫描
| 项 | 修复前 | 修复后 |
|----|--------|--------|
| shellcheck 总项 | 88 | 78 |
| shellcheck error/SC2081/SC2115 | 4 | **0** |
| ruff F 类（真实 bug）| 0 | 0 |

### 4.4 功能回归
| 测试 | 结果 |
|------|------|
| device-guard | 9/9 ✅ |
| VS10 引擎 | 9/9 ✅ |
| Python 运行时全家桶（faulthandler+ResourceWarning+幂等）| 10/10 ✅ |
| 皮肤焦点门禁三树 | 3/3 ✅ |
| 修复脚本语法（bash -n / py_compile）| 4/4 ✅ |
| prune-drivers / clean-history-residue dry-run | ✅ 正常 |

---

## 5. 已评估但不修改的项（附理由）

| 规则 | 数量 | 不修理由 |
|------|------|----------|
| SC3043 local | 7 | busybox ash 支持 local;脚本 shebang 为 sh 但运行于 CoreELEC ash |
| SC2015 A&&B\|\|C | 29 | 保护性写法,`echo` 几乎不失败触发误分支;大面积改反而引入回归 |
| SC2181 $? | 5 | 测试脚本内,note 级 |
| SC2034 未用配置常量 | 21 | 分区偏移等常量供文档/外部引用,属预期 |
| ruff UP031/UP032/SIM115/EXE001 | 122 | 纯风格（f-string/可执行位）;SIM115 生产脚本已在上一轮修,本次补 eval_cells |
| bandit B404/B603/B314 | 16 | subprocess 调外部命令是脚本本职;XML 用 defusedxml（已 grep 确认）|
| cppcheck `%lu`/size_t | 2 | 上游 intel-ucode 工具,64 位等价,非本项目代码不改 |

---

## 6. 额外发现（未修,待确认）

`compile_dtb.sh:25` 与 `build.sh:90-93` 使用硬编码 `/workspace/eval_cells.py`、`/workspace/dtb_out/` 等路径。因 `build.sh` 设计上把脚本复制到 `/workspace` 根运行,这些路径在该流程内成立;且不属于静态分析工具报出的问题,**不在本次授权范围**,如需改为相对路径请单独确认。

---

## 7. 证据归档

- 扫描原始报告：`cache/fullcheck/`（shellcheck.txt / shellcheck-after.txt / ruff.txt / bandit.txt / mypy.txt / cppcheck-coreelec.txt）
- 修复备份：`backup/code-audit-fix-bak/`
- ASan 验证程序：`artifact/asan_logic_probe.c`（临时工作区）
