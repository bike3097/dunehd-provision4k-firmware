# 当前优化计划执行报告（rc129）

> 日期：2026-12-16　分支：`coreelec-21-cpm`
> 依据：`docs/feature-roadmap-rc129.md` 第 2 节“当前优化计划”
> 说明：本报告只把本机真实执行并复测通过的项标为完成；真机、aarch64 交叉构建等环境受限项保持待办并写明阻塞原因。

## 1. 本轮实际完成项

### 1.1 P1 · AI PQ 探测准确率基线与缺陷修复

- 新增可复现基准脚本 `scripts/audit-aipq-probe.py`，模拟 6 种 sysfs 节点组合：
  - 完整可用（5/5 节点，`--preset low --apply` 写策略/位图/25 场景 53 个非零单元）
  - 仅 `pq_default` 可用（部分可用，回退缩放并保存 `pq_base`）
  - 仅只读诊断节点、无节点、仅策略可写不完整、缺可选 `am_vecm aipq_en`
- 基准发现并修复 1 处分类缺陷：原 `aipq-engine.sh --probe` 只要有任意核心节点就报“仅只读诊断节点存在”；当只有 `aipq_set_policy` 可写、缺 PQ 表时措辞不准确。已改为区分“仅只读节点”和“节点不完整（缺策略或 PQ 表可写节点）”。
- `scripts/smoke-test-dune` 增加“仅策略可写 → 诚实分级为不完整”回归断言。
- 基准结果：**6/6 = 100.0%（fixture）**。
- 诚实边界：fixture 基于源码节点语义模拟；真机节点权限与实际画面效果仍需上机确认。

### 1.2 P1 · Super / Android 特性闭环矩阵

- 使用真实离线解包固件树（Dune r24、腾讯 4 Pro 2021）重新运行 `android-super.py features --json`：
  - Dune 检出 17 项能力（含 `eac3_convert`、`vfd`、`miracast_hdcp2`、HAL AI PQ 证据）
  - 腾讯 4 Pro 检出 16 项能力（含 `pppoe`）
- 产出 `docs/feature-closure-matrix-rc129.md`，逐项标注“已移植 / 已具备 / 有条件 / 不可移植 / 仅记录”，并给出证据、代码位置、验收条件和真机待办。
- 结论包括：PPPoE 已移植待真机；AC3 转码已移植；`hdr10_tmo_alg.ko`/Miracast HDCP2/AISR/sharp 不可移植或仅记录；VFD 仅支持外接 USB 探测，不伪造内置 TM1628。

### 1.3 P2 · 遥控焦点静态审计与清理

- 扩展 `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py`：新增 `focus` 检查，覆盖全部 80 个皮肤 XML 的 `SetFocus(id)`、方向键 `<onup/ondown/onleft/onright>` 目标、`<defaultcontrol>`，校验目标 id 是否是已定义控件或 include 传入 id。
- 结果：**189 个焦点目标校验，0 失败**；纳入 ant / skin_audit / lint 门禁，防止后续改皮肤出现遥控丢焦点回归。
- 未发现需要删除的未使用新脚本；新增 `scripts/audit-aipq-probe.py` 已登记 `scripts/lint-scope.txt`。

### 1.4 P0 · 离线可验证项加固

- **PPPoE 构建配方离线验证**：
  - 重新下载 ppp 2.4.9 tarball，SHA256 与 `package.mk` 中 `f938b35eccde533ea800b15a7445b2f1137da7f88e32a16898d02dee8adc058d` 一致；
  - 两个补丁（最小化 PPPoE、运行时路径 `/run/ppp`）在 2.4.9 原树上 `patch -p1` 干净应用；
  - 按 `configure_target`/`make_target` 等价命令用 host gcc 编译出 `pppd`、`pppoe.so`、`pppoe-discovery`，产物齐全。
  - 阻塞：当前 VM 无 aarch64 交叉工具链/完整 CoreELEC 构建产物，无法做目标架构交叉构建；host 无 `/etc/ppp/options` 与 `/dev/ppp`，真实拨号需真机。
- **AC3 转码开关**：
  - 确认 `audiooutput.ac3transcode` 是 Kodi 21 的标准音频设置项（与公开 Kodi 21 配置样例一致）；
  - 现有 R77 静态/mock 读写测试全部通过；真机播放 EAC3/AC3 的转码生效与回退仍待验收。
- **镜像层冒烟 SKIP**：104 条 SKIP 来自无完整构建产物/镜像的镜像级断言；本轮无构建环境，保持诚实 SKIP，未伪造通过。

### 1.5 补充 · aarch64 专用 ASan+UBSan 交叉检测

- 新增 `scripts/asan-aarch64.sh`：使用 `aarch64-linux-gnu-gcc -fsanitize=address,undefined` 交叉编译自研 C 文件（当前 `wait-time-sync.c`），通过 `qemu-aarch64 -L /usr/aarch64-linux-gnu` 在用户态执行与 host ASan 相同的 8 组参数矩阵（期望退出码 0/0/0/2/2/2/2/2）。
- 说明：qemu 用户态下 LeakSanitizer 依赖 ptrace 不可用，脚本显式设置 `ASAN_OPTIONS=detect_leaks=0`，内存越界/UB 检测与 UBSan 仍启用；host ASan+UBSan 继续保留。
- 已接入 `scripts/lint.sh` C 段：检测到交叉工具链时自动运行，缺失时 SKIP；`scripts/lint-scope.txt` 登记新脚本。
- 实测：**PASS aarch64 ASan+UBSan (8 组参数)**，`bash scripts/lint.sh -v` FAIL=0 SKIP=0（含 host 与 aarch64 两套 ASan）。

## 2. 未完成项与阻塞原因

| 计划项 | 状态 | 阻塞 / 下一步 |
| --- | --- | --- |
| PPPoE 真机验收 | 未完成 | 需 aarch64 交叉构建环境与 4 Pro 真机：确认镜像内文件、菜单连接/断开、获取 IP、DNS 恢复 |
| aarch64 交叉构建 | 未完成 | VM 无工具链/构建产物 |
| AC3 转码真机播放验收 | 未完成 | 需真机播放 EAC3/AC3 片源验证 |
| Dune/4 Pro 已移植能力真机复测 | 未完成 | 需真机节点（`bypass_all`、`vs10`、`aipq_en`）读写与画面验证；源码与 fixture 已验证 |
| AI PQ 真机准确率样本 | 部分完成 | fixture 6/6 已完成；真机节点日志/样本待采集 |
| Super 真机只读扫描 | 未完成 | 需真机 `/dev/super` 与 root/loop 环境执行 `features` 并存档 JSON |
| UI 遥控器全链路真机回归 | 部分完成 | 静态焦点检查 189/189 通过；真机按键回归待执行 |
| 长期 Kodi 22 兼容评估 | 未开始 | 需单独立项评估上游成本，避免破坏现有 OPPO 皮肤与插件 |
| 构建机/CI 化 | 未开始 | 需具备完整构建环境与镜像产物 |

## 3. 本轮变更文件

- 修改 `packages/addons/script/dune-features/scripts/aipq-engine.sh`：修正不完整节点分级
- 修改 `scripts/smoke-test-dune`：新增 AI PQ 不完整分级回归断言
- 新增 `scripts/audit-aipq-probe.py`：AI PQ 探测/应用 fixture 基准（6 场景）
- 修改 `scripts/lint-scope.txt`：登记新基准脚本与 `asan-aarch64.sh`
- 新增 `scripts/asan-aarch64.sh`：aarch64 交叉编译 ASan+UBSan + qemu 参数矩阵
- 修改 `scripts/lint.sh`：C 段接入 aarch64 ASan（工具链缺失时 SKIP）
- 修改 `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py`：新增 `focus` 遥控焦点静态检查
- 新增 `docs/feature-closure-matrix-rc129.md`：Super/Android 特性闭环矩阵
- 修改 `docs/feature-roadmap-rc129.md`：回填本轮可验证进度与真机待办
- 新增 `docs/optimization-plan-execution-rc129.md`：本报告

## 4. 复测记录

第一轮复测发现并修复 3 个静态检查问题（`skin_audit.py` 空行/flake8、`audit-aipq-probe.py` pylint `subprocess-run-check`、black 格式）；修复后第二轮全量复测：

| 检查项 | 第二轮结果 |
| --- | --- |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=0（Python/Shell/C/kdk 全通过；含 host ASan 与 aarch64 交叉 ASan 各 8 组参数） |
| `bash scripts/asan-aarch64.sh` | PASS（aarch64 ASan+UBSan，8 组参数 0 报错） |
| ant `validate audit kdk lint` | BUILD SUCCESSFUL（内层 lint SKIP=1 为既有项） |
| `scripts/verify-kdk` | errors=0 warnings=0 muted=517 |
| `skin_audit.py --root .` | 全部通过，含 focus 189 项 0 失败 |
| `python3 scripts/audit-aipq-probe.py` | 6/6 = 100.0%（fixture） |
| dune-features shellcheck `-s busybox -S style` | 0 告警 |
| `compileall` / `pyflakes` | 通过 |
| `bash scripts/smoke-test-dune` | PASS=208 FAIL=0 SKIP=104（新增不完整分级断言通过） |
| PPPoE 2.4.9 离线构建配方验证 | SHA256、补丁 apply、native 编译 pppd/pppoe.so/pppoe-discovery 通过 |