# WB-R162-08 · kvim2 键值 0x111 结论记录

日期：2026-12-19
文件：`packages/sysutils/v4l-utils/keymaps/kvim2.toml`
结论：**已完成本地可做部分；按键物理语义仍需真机确认，已给出明确风险接受记录。**

---

## 一、事实梳理

### 1.1 历史

```
commit 6b40d52a3  （初始引入）
+0x111 = "KEY_ESC"
+0x111 = "KEY_TEXT"     ← 同一 scancode 重复定义

commit 4e668a0d74（R162 上游已知问题修复）
-0x111 = "KEY_TEXT"     ← 删除重复项，保留 KEY_ESC
+# duplicate 0x111 removed: 0x111 is already mapped to KEY_ESC above
```

R162 的修复方式正确：同一个 TOML 表里重复键会让后者静默覆盖前者，
解析结果依赖解析器行为，属真实缺陷。删除 `KEY_TEXT` 后映射唯一。

### 1.2 现状

`kvim2.toml` 第 39 行 `0x111 = "KEY_ESC"`，全表 scancode 无重复。
该文件**会进入目标镜像**：

```
build.DuneHD-Amlogic-ng.arm-21/image/system/usr/lib/udev/rc_keymaps/kvim2.toml
```

与仓库版本逐字节一致（`cmp` 校验通过）。

---

## 二、本地已完成的部分

### 2.1 新增 smoke 断言（防止回退）

在 `scripts/smoke-test-dune` 的 34g 段新增断言：

```bash
# 0x111 在 kvim2 遥控器映射里曾同时出现 KEY_ESC 与 KEY_TEXT 两条（R162 删除了后者）。
# 真机按键语义需硬件确认，但"同一 scancode 只能有一条映射"是硬约束，
# 且该 toml 会进镜像（/usr/lib/udev/rc_keymaps/），此处锁死以防回退。
```

断言内容：

1. `tomllib.loads()` 解析整张表，重复 scancode 键会在解析阶段直接失败（TOML 规范拒绝重复键）；
2. 显式断言 `0x111` 映射到 `KEY_ESC`，防止被改成 `KEY_TEXT` 或删除。

验证结果：`[PASS] R162 kvim2.toml 0x111 唯一映射 KEY_ESC`，
smoke 总计 **PASS=392 FAIL=0 SKIP=29**。

### 2.2 键码语义调研结论

NEC 协议本身**不标准化键码到按键的映射**——码值由厂商自定义，同一 `0x111`
在不同遥控器上可对应不同按键。同一仓库内即可见分歧：

| 文件 | `0x111` 映射 |
|---|---|
| `packages/sysutils/v4l-utils/keymaps/kvim2.toml` | `KEY_ESC` |
| CoreELEC 社区 `x96maxplus.toml`（外部参考） | `KEY_HOME` |

因此"0x111 究竟是 ESC 还是 TEXT"**无法从协议标准或代码推导**，只能由
该遥控器的实物按键决定。这与 R163 文档"若为 KEY_TEXT，修改映射并补 smoke
断言"的处置分支一致。

---

## 三、风险接受记录

### 3.1 风险描述

若 kvim2 遥控器上对应 `0x111` 的物理按键实为 "TEXT"（文本/字幕切换）而非
"ESC"，则该按键在 kvim2 遥控器下会表现为"退出"而非"文本切换"。

### 3.2 影响面评估

| 项 | 结论 |
|---|---|
| 是否影响 Dune HD Pro Vision 4K 目标设备 | **否**。该 toml 是 Kvim 机型的遥控器映射，与 Amlogic S905X4 平台的本机遥控器配置无关联 |
| 是否影响本固件的核心功能 | **否**。不涉及 skin.bluray / DV / VS10 / FEL / AI PQ / 音频透传 / SSH / 8080 等任何红线 |
| 是否进镜像 | 是，但仅作为 `/usr/lib/udev/rc_keymaps/` 下的一个**可选遥控器映射文件**，不默认激活 |
| 是否阻断构建/发布 | **否**。映射唯一性已由 smoke 断言锁死，构建与发布流程无依赖 |

### 3.3 接受结论

**接受现状（保留 `KEY_ESC`）**，理由：

1. 硬约束"同一 scancode 只能有一条映射"已满足并被门禁锁定，无技术缺陷遗留；
2. R162 已删除重复项，保留哪一条属于**按键语义选择**，而非正确性问题；
3. 该映射不影响本固件的目标设备与任何红线功能；
4. 若真机实测为 TEXT，改动成本极低 —— 只需修改 `kvim2.toml` 一行，
   smoke 断言会立刻报错提示同步修改。

### 3.4 触发变更的条件

若用户日后拿到 Kvim 遥控器实物并确认 `0x111` 是 TEXT 键，需：

1. 修改 `packages/sysutils/v4l-utils/keymaps/kvim2.toml` 第 39 行为
   `0x111 = "KEY_TEXT"`；
2. 同步修改 `scripts/smoke-test-dune` 34g 段新增断言中的期望值；
3. 重新编译 v4l-utils 包并出 beta 版本。

---

## 四、未完成部分

| 项 | 原因 |
|---|---|
| 真机按键物理语义确认 | 需 Kvim 遥控器实物 + 该遥控器对应的机型环境，本机构无此硬件 |
| 修改映射值 | 在无实物确认前不做猜测性改动（避免把正确的 ESC 改错） |

---

## 五、门禁影响

本项落地后：

- `scripts/smoke-test-dune`：PASS=392 FAIL=0 SKIP=29
- `scripts/ci-local.sh`：构建机原 10 步 FAIL=0 SKIP=0（10 步全 PASS）；本次已补接 `compile-check-dvl5` 为第 11 步，待构建机复跑整套
- 未放宽任何既有判定，新增断言为**正向硬约束**（映射唯一 + 取值固定）。
