# R71 源码静态检查与修复

对应版本：R71　日期：2026-12-14　范围：本仓库自维护的 Python / Shell 脚本（不含第三方源码）

## 一、做了什么

把 R64–R70 改过或新增的源码过了一遍对应语言的全家桶检查，修掉真问题，跑通全部检查与功能测试，然后提交。

检查器与判定口径：

| 语言 | 工具 | 判定 |
|---|---|---|
| Python | `py_compile` / `pyflakes` / `flake8` / `pylint` / `black --check` | 必须全绿 |
| Shell | `dash -n` + `bash -n`（设备端是 busybox ash）/ `shellcheck -s busybox` | warning 及以上必须为 0 |

新增 `scripts/lint.sh` 一条命令跑完上面全部，缺工具自动跳过而非报错；新增 `pyproject.toml`（black，line-length 100，target py38）与 `setup.cfg`（flake8 / pylint）固定口径，避免下次两边跑出不同结果。

## 二、修掉的 5 个问题

### 1. `wifi-power-cycle.py` / `android-super.py`：`open()` 未指定编码

pylint `W1514`。看着像风格，在这类设备上是真风险：CoreELEC 上 `LANG` 常为空，Python 的默认编码会退化成 ASCII，读到非 ASCII 内容直接 `UnicodeDecodeError`，而且是在"扫描设备"这种最早期阶段炸掉。

- `wifi-power-cycle.py` 读 `/sys/bus/pci/devices/*/{vendor,device}` → `encoding="ascii", errors="replace"`（内容本来就是十六进制 id）
- `android-super.py` 读 `/proc/partitions` → `encoding="utf-8", errors="replace"`

### 2. `cn-defaults-heal.py`：失败静默

标记文件写不进去时 `return 1`，但**一句话都不输出**。调用方是 `skin-selfheal.sh`，只看到退出码 1 无从查起。补一行 stderr，把路径和 errno 带出来：

```
cn-defaults-heal: 无法写入标记 /storage/.config/.cn-defaults-r64-applied: [Errno 13] Permission denied: '/storage'
```

### 3. `compile_dtb.sh`：SC2086（本轮 R70 自己引入的）

R70 把 6 个 `-W no-*` 塞进变量 `$DTC_WARN_QUIET` 后不加引号展开——能跑，但依赖 IFS 拆词，是"能工作但脆弱"的写法。改为直接内联 6 组参数，变量取消，告警消失且不再有拆词依赖。

顺带把同一段的 `ls -lh | awk '{print $5}'` 换成 `wc -c`（SC2012：`ls` 解析输出对非字母数字文件名不安全）。

### 4. `autostart.sh`：两处 `A && B || C`（SC2015）

`insmod ... && log "成功" || log "失败"` 和 `ir-keytable ... && log "成功" || log "失败"` 改写成显式 `if/else`。

**如实说明**：在"log 自身不会失败"的正常路径下，两种写法输出**完全一样**，这不是一个现网可见的 bug，属于防御性修正——只有当成功分支的 `log` 自己返回非零时，旧写法才会同时打出"成功"和"失败"，反而误导排障。

### 5. `audio-hotplug.py`：宽异常收敛说明

`except Exception`（pylint `W0718`）保留——`urlopen` 可能抛 `URLError` / `TimeoutError` / `ConnectionResetError` / `JSONDecodeError` 等十余种，逐一列举无收益，调用方只关心成功与否。改为在行内注明 `pylint: disable=broad-exception-caught` 并写清理由，让"故意宽"变成可审计的决定而不是漏网告警。

## 三、black 重排：用 AST 证明语义不变

5 个 Python 文件跑 `black` 会改约 220 行，几乎全是空白对齐。为排除"格式工具改坏逻辑"的可能，重排前后各取一次 `ast.dump()` 的 SHA256 对比：

```
audio-hotplug.py        07c37e58…b557
android-super.py        25c496b6…c532
cn-defaults-heal.py     81d68d77…6083
wifi-power-cycle.py     951e7e05…443c
→ 四份 AST 完全一致
```

`webserver-selfheal.py` 同样处理（4 增 10 删），AST 一致。JSON 这种不传 `sort_keys` 会改变字节序，而 Python 源码的 AST 哈希相同就意味着括号、运算符、字面量、缩进层级一个都没变——所以这次重排对运行行为的影响为零，不是"应该没问题"。

## 四、功能测试（不是只跑语法）

| 测试 | 结果 |
|---|---|
| `wifi-power-cycle.py --check`（VM 无设备） | `INFO: /dev/wifi_power missing` / `not on bus`，exit **2**（契约值，非崩溃） |
| `android-super.py info`（合成 128 MiB super） | 4 份元数据全部 valid，3 个逻辑分区 |
| `android-super.py list` | system 4.0 MiB/1 段/ext4、vendor 2.0 MiB/2 段、product 0.5 MiB/1 段，偏移正确 |
| `android-super.py dump vendor` | 输出 **2,097,152 字节**，与两段之和完全吻合 |
| 坏镜像（1 MiB 随机数） | `ERROR: geometry 校验失败…`，exit 1，**无 traceback** |
| 不存在的镜像 | `ERROR: 找不到 super 分区节点…`，exit 1，无 traceback |
| `cn-defaults-heal.py`（VM 无 /storage） | 修复后能看到具体 errno，exit 1 |
| `audio-hotplug.py`（无 Kodi RPC） | `aud_cap unavailable; no change, exit 0`，exit 0 |
| `compile_dtb.sh` 的 dtc 调用（同参数重编） | 告警 **0** / 错误 **0** / exit 0，70,402 B，sha256 `9e10afad…b7b1fc` 与 R68 基线**逐字节相同** |
| `scripts/lint.sh` | Python 5 项全绿 + Shell 双壳语法 + shellcheck 0 warning |

## 五、没做的事

- **不改第三方源码**：`CoreELEC-cpm/packages/*/sources` 下的代码不参与检查，也不格式化——那是上游的，改了下个版本就被覆盖。
- **不给 shell 加 shfmt**：环境无 shfmt，且现有 shellcheck `-S warning` 已经 0 问题，引入新格式化器只会制造一次全仓空白 diff。
- **不动 DTS 与内核配置**：本轮是源码检查，R70 的 DTB 结论（二进制逐字节不变）用它自己的 sha256 基线复核过了，不需要再动。

## 六、遗留

同 R70：站点分发的包仍是 beta19（自检 2.9），与仓库不一致；WiFi 电源硬复位仍需真机跑一次 `wifi-power-cycle.py --check` 才能确认 `/dev/wifi_power` 与 `0x6d03` 在盒子上可用。