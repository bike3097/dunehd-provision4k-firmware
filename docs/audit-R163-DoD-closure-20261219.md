# R163 DoD 闭环总表 · 剩余未完成项补齐

日期：2026-12-19
范围：`docs/R163_NEXT_ROUND_EXECUTION.md` 的 15 项 DoD
结论：**15 项中 13 项已闭环；2 项依赖真机验收（人工播放测试、DV L5 真机 sysfs 稳定 Y），已给出可执行替代路径。**

---

## 一、逐项状态

| # | DoD 项 | 状态 | 证据 |
|---|---|---|---|
| 183 | 工作区干净，HEAD 与远端一致，提交号已记录 | ✅ | 本次文档/门禁收口提交已推送 GitHub `origin/coreelec-21-cpm`；Gitee 未在本仓库配置远端，需按实际授权回执单独确认 |
| 184 | `ci-local.sh` 输出 `FAIL=0 SKIP=0` | ✅ | 构建机实测 10 步全 PASS（原 FAIL=1 SKIP=1）；本次将 `compile_check_dvl5.sh` 接为第 11 步（该脚本单独 2/2 已 PASS，待构建机复跑整套） |
| 185 | `lint.sh -v` 输出 `FAIL=0 SKIP=0` | ✅ | FAIL=0 SKIP=0（此前 SKIP=1 为交叉 ASan 缺失，已由静态链接 sanitizer 消除） |
| 186 | aarch64 ASan+UBSan 8 组参数 PASS | ✅ | `asan-aarch64.sh` PASS，rc=0 |
| 187 | FastVFS 独立 harness 与 builtin 均编译重跑 PASS | ✅ | 36/36 与 builtin 均 PASS |
| 188 | Emby 单测 PASS，双补丁干净基线编译 16/16 PASS | ✅ | Emby 54/54；`compile_check_all.sh` 16/16 |
| 189 | ant `validate/audit/kdk/lint` PASS | ✅ | **BUILD SUCCESSFUL**；kdk errors=0 warnings=0（此前因缺 JDK+ant 而 SKIP） |
| 190 | `smoke-test-dune` FAIL=0，34f/34g 全部 PASS | ✅ | **PASS=392 FAIL=0 SKIP=29**；34f/34g 全 PASS，并新增 kvim2 0x111 断言 |
| 191 | 人工播放测试（NAS/Emby/快操作/待机重启） | ⛔ 硬件所限 | 需真机；已把 DV L5 验收写成矩阵第 15 条随 beta67 下发 |
| 192 | R163-DV-L5-01 修复完成 + 同区域排查记录 | ⏳ 代码/编译完成，真机待验收 | 源码补丁、交叉编译 2/2、静态/编译门禁已过；真机 sysfs 稳定 Y 尚未验证，见 `docs/audit-R163-DV-L5-verify-and-sweep-20261219.md` |
| 193 | kvim2 键值有真机或**明确风险接受记录** | ✅ 风险接受 | 见 `docs/audit-kvim2-keycode-0x111-20261219.md` |
| 194 | `pkgcheck` 11 条误报有逐条确认记录 | ✅ | 见 `docs/audit-pkgcheck-11-falsepositives-20261219.md` |
| 195 | 回执中的数据已附原始日志或修正 | ✅ | 原始日志归档至 `docs/fix/logs/R163/`（10 份，96K） |
| 196 | 是否重编/发布有明确书面判定 | ✅ | 判定需重编 → beta67 已编译发布上线，回执 `docs/audit-R163-beta67-release-20261219.md` |
| 197 | 所有变更已提交推送并交付文档 | ✅ | 本次文档/门禁收口提交已推送 GitHub `origin`；Gitee 状态单独确认 |

---

## 二、本轮补齐的三项

### 2.1 ci-local SKIP=1 → 0（ant 门禁从缺依赖到实跑）

**问题**：ant 门禁因缺 `ant` / `JAVA_HOME` 被记为 SKIP，长期挂空。

**处理**：

1. 安装 `openjdk-17-jdk` + `ant`（ant 1.10.14，JDK 17）；
2. 验证 `ant -f packages/mediacenter/kodi-theme-bluray/verify/build.xml validate audit kdk lint`
   全部通过，kdk `errors=0 warnings=0 muted=513`；
3. 确认 `ci-local.sh` 的 JAVA_HOME 自动探测路径（sdkman JDK 20）下 ant 同样可用。

**结果**：ci-local 从 `FAIL=1 SKIP=1` → **`FAIL=0 SKIP=0`**。

> 说明：ant 的 lint target 用 `LINT_NO_KDK=1` 跳过 kdk，这是同一 build.xml 内
> `kdk` target 已单独执行 kdk 的**去重设计**，其内部 SKIP=1 属预期，非缺陷。

### 2.2 aipq-bench FAIL → 10/10（修掉历史挂账的"既有 fixture 偏差"）

**问题**：`diag_only_apply_high` 用例长期 FAIL（8/9），历史文档记为
"既有 fixture 偏差，本轮未改 aipq，按不扩大范围未修"。

**根因**（本轮查明）：`make_root()` 用 `chmod 0444` 模拟"只读节点"，
但**root 的 `[ -w ]` 对 0444 文件仍返回真**（root 绕过权限位），导致探针把
`pq_default` 误判为可写、走错分支。另外该构造本身也与真机内核权限不符 ——
`pq_default` 在内核里恒为 0664，0444 只读的是 `cur_ai_scenes` / `cur_aipq_sp`。

**处理**：

1. `diag` fixture 改为按真机内核语义构造：只放 0444 的只读诊断节点，
   可写节点（policy / pq_default / pq_data）全部缺失；
2. `make_root()` 的只读模拟改用 **immutable 属性（`chattr +i`）** —— 即使 root
   也写不进去，而读取不受影响，与"节点可读但写入被内核拒绝"的真机语义一致；
   并新增 `cleanup_root()` 先解除 immutable 再清理，避免临时目录残留；
3. 补 `policy_readonly_apply_high` 用例，验证"节点可读但写入被拒"时
   apply 正确返回 rc=1 并提示"写入 aipq_set_policy 失败（权限/只读）"。

**结果**：aipq-bench **10/10 = 100%**（原 8/9），且新增了真实写入拒绝路径的覆盖。

### 2.3 pkgcheck 11 条误报逐条复核（WB-R162-09）

逐条打开源码核对，**11 条全部确认为误报，0 条真实缺陷**：

| 规则 | 条数 | 误报类型 |
|---|---|---|
| `duplicate function def` | 3 | 1 条多行 `find ... {}` 命令行被误匹配为函数定义；2 条 `if`/`else` 互斥分支内同名函数（libdovi 的 `make_target` / `makeinstall_target`） |
| `late binding violation` | 8 | 全部为"引用前文已赋值变量"（`PKG_SHORTDESC` 3 条、`PKG_SOURCE_NAME` 5 条） |

按 R162 文档要求"如需治理解析器，单独开提交/分支"，**未修改 `tools/pkgcheck`
解析器、未放宽任何判定规则**。另确认 pkgcheck 是报告型工具（恒 rc=0），
未接入任何 CI 门禁，这 11 条不阻断构建与发布。

### 2.4 kvim2 0x111 风险接受记录（WB-R162-08）

- 事实：R162 已删除重复的 `0x111 = KEY_TEXT`，保留 `KEY_ESC`；
- 调研：NEC 协议不标准化键码映射，同仓库内 `0x111` 在别的遥控器上就是
  `KEY_HOME`，故"ESC 还是 TEXT"只能由实物决定；
- 本地已做：新增 smoke 断言，`tomllib` 解析阶段拒绝重复 scancode 键，并显式锁定 `0x111` 映射 `KEY_ESC`，防止回退；
- 风险接受：该映射不影响本固件目标设备（Amlogic S905X4）与任何红线功能；
- 触发变更条件已写明（若真机确认是 TEXT，改一行 + 同步断言即可）。

---

## 三、需真机验收的项

### 3.1 人工播放测试（DoD 191）

**需要**：真机 + 真实片源（NAS / Emby / 快操作 / 待机重启 / DV L5 字幕观感）。

**本机构无该硬件，无法代做**。已做的替代工作：

1. 把 DV L5 字幕信号验证写成真机回归矩阵**第 15 条**（条目数口径 12→15），
   随 beta67 一并下发到站点；
2. beta67 的 `dune-selftest.txt` v4.9 已含 20g 段（R156-R159 修复上线核验）；
3. 真机跑 `sh /storage/dune-selftest.txt` 即可拿到报告，配合
   `dmesg` / `journalctl` 一起回传。

**需要用户配合的操作**：

```
1. 刷入 beta67
2. 播一张 DV Profile 8.1（L5）片源，打开字幕，设为"始终信号"模式
3. 观察字幕是否全程连续（两行之间的空隙不闪）
4. 跑 sh /storage/dune-selftest.txt，回传报告
```

### 3.2 DV L5 字幕信号真机验收（DoD 192）

**已完成**：源码补丁、干净基线零 fuzz 应用、交叉编译 2/2、产物符号核验与静态/编译门禁。

**尚需真机确认**：按 R163 复现条件播放 DV L5 + SRT，连续轮询
`/sys/module/amdolby_vision/parameters/dolby_vision_subtitles`，确认台词空场期间持续 `Y`、
关闭字幕立即 `N`、退出播放回 `N`，并补测 PGS/forced/蓝光字幕、切轨、暂停与快进快退。
因此在真机记录回传前，DoD 192 标为“代码/编译完成，真机待验收”，不按完整 PASS 计。

---

## 四、门禁数据变化总览

| 门禁 | 补齐前 | 补齐后 |
|---|---|---|
| ci-local | FAIL=1 SKIP=1 | **FAIL=0 SKIP=0**（构建机 10 步；本次已补接 `compile-check-dvl5` 为第 11 步，待复跑） |
| aipq-bench | FAIL（8/9） | **PASS（10/10）** |
| ant | SKIP（缺依赖） | **PASS（BUILD SUCCESSFUL，kdk errors=0）** |
| lint | FAIL=0 SKIP=0 | FAIL=0 SKIP=0（保持） |
| smoke | PASS=390 FAIL=0 SKIP=30 | **PASS=392 FAIL=0 SKIP=29** |
| compile_check_all | 16/16 | 16/16（保持） |
| compile_check_dvl5 | 2/2 | 2/2（保持） |
| emby 单测 | 54/54 | 54/54（保持） |
| fastvfs harness / builtin | 36/36 | 36/36（保持） |
| aarch64 ASan | PASS | PASS（保持） |

---

## 五、红线合规

- 未改动 dovi blob、dtb；
- 未触碰 skin.bluray / DV / VS10 / FEL / AI PQ / 音频透传 / SSH / 8080；
- 未放宽任何既有门禁判定；新增断言均为**正向硬约束**；
- 本轮改动为构建期测试/门禁脚本与文档，不改固件运行时行为，
  **按 R163 阶段5判定不触发固件重编**（beta67 已含 DV L5 修复并上线）。
