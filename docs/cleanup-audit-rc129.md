# 自研代码补检 + 硬编码/死代码/死文件/未使用清理报告（rc129 / beta53）

- 分支 `coreelec-21-cpm`，基线 `75abdb29dc`（上一轮全家桶复测报告）
- 范围：上一轮 lint-scope 未覆盖的自研文件（uas/dovi5-apply/dovi5-notify/dovi5-prepare/zram-swap/log-axis/build-dune-dual/patch-r26-fixes.py/patch-zhcn.py/extra_uas_entries.h/units/configs）+ 49 个已纳入文件
- `scripts/lint-scope.txt` 由 49 → **58** 个文件（13 py + 44 sh + 1 c）；`scripts/lint.sh` 全绿

## 一、上一轮未检文件补检结果

| 文件 | 检查 | 结果 |
|---|---|---|
| `extra_uas_entries.h` | 用 stub 宏（USB_SC/PR_DEVICE、US_FL_*、UNUSUAL_DEV）+ `gcc -std=c11 -Wall -Wextra -Wpedantic -Werror` 展开编译，并查重 VID:PID | 5 条 UNUSUAL_DEV 语法正确、无重复 VID:PID、无告警 |
| `uas-boot / uas-rebind / uas-resume` | bash -n / dash -n / shellcheck -s busybox -S warning | 0 告警 |
| `zram-swap` | 同上 | 0 告警；发现 1 个空值语义 bug（见下） |
| `dovi5-apply` | 同上 | **SC2034 HDR10_F_SRC_MASK 未使用** + 0x52 硬编码 → 已修 |
| `dovi5-notify / dovi5-prepare` | 同上 | 0 告警（dovi5-prepare 的 SC2329 是 trap 回调，误报） |
| `log-axis` | 同上 | 0 告警；`&& \|\|` 当 if-else 的隐患 → 已修 |
| `build-dune-dual` | bash -n + shellcheck -s bash | 0 告警 |
| `patch-r26-fixes.py` | pyflakes/flake8/pylint/mypy/vulture | 仅 black 需重排（AST 不变） |
| `patch-zhcn.py` | 同上 | **mypy：fill_empty_msgstr 返回类型标注错**（实际 tuple[str,int] 标成 str）；**F841/W0612 未用变量 existing**；black 待重排 → 全修 |
| 全部 systemd unit / timer | 自写脚本扫同 section 重复键 + `systemd-analyze verify` | `dovi5-apply.timer` 两条 `OnBootSec` 重复（后者覆盖前者）→ 已修 |
| 其余新增 systemd/udev/config | 核对 package.mk 安装与启用、引用的可执行文件、配置键是否被脚本读取 | 全部被引用/安装（`sleep.d/uas-resume`、`udev.d/*.rules` 由 `scripts/install` 自动安装）；kodi-data-ram/kodi-tmpfs-log 配置键逐个有读取 |

## 二、硬编码处理

| 位置 | 硬编码 | 处理 |
|---|---|---|
| `dovi5-apply` | `cur=$((0x52))`、`new=$((cur & ~0x52))` 写死，而同文件已定义 `HDR10_F_SRC_MASK=0x52` 却从未使用 | 两处改用 `$HDR10_F_SRC_MASK`，常量成为唯一来源 |
| `device-fingerprint.sh`（2 处）/ `device-guard.sh`（2 处） | 64 个 `0` 组成的"无效指纹"字面量在两脚本里重复出现 | 两脚本各定义 `INVALID_ID`（注释要求保持一致），全部改引用；device-guard 的 `[ -z ] \|\| [ = ] && { }` 同时改成规范 if |
| `dune-selftest.sh` | JSON-RPC 探活地址写死 `http://127.0.0.1:8080/jsonrpc`，而脚本已读 guisettings 却只判 true/false 不取端口 | 从 `services.webserverport` 解析 `WS_PORT`（缺省 8080），URL 用它拼接 |
| `zram-swap` | `ZRAM_PAGE_CLUSTER="${ZRAM_PAGE_CLUSTER:-0}"` 把"显式设空 = 保留内核默认"变成 0 | 改 `${ZRAM_PAGE_CLUSTER-0}`：未定义默认 0，显式空串不写 page-cluster |
| `strm-probe.py` | `DEFAULT_RANGE = 8*1024*1024` 与 `MIN_TRUSTED_SAMPLE = 8*1024*1024` 重复魔数 | `DEFAULT_RANGE = MIN_TRUSTED_SAMPLE` |
| `audio-hotplug.py` | `wait_rpc_ready(max_wait=30.0, interval=1.5)` 函数默认值与全局常量重复且唯一调用方显式传参、默认值永不生效 | 去掉死默认参数，改为必填实参 |
| `dune-control/package.mk` | `PKG_VERSION="1.0.1"` 与 `addon.xml version="1.0.2"` 不一致 | 对齐为 1.0.2 |
| `dovi5-apply.timer` | `OnBootSec=15s` + `OnBootSec=45s` 同键重复，systemd 只认最后一条（15s 那次触发被吞） | `OnBootSec=15s` + `OnStartupSec=45s`，两次触发都保留 |
| `aipq-engine.sh` | `${n#$SYSROOT}` / `${p#$SYSROOT}` 未引用的模式展开（SC2295） | 改 `${n#"$SYSROOT"}` |

## 三、死代码 / 死文件 / 未使用清理

| 对象 | 判定依据 | 处理 |
|---|---|---|
| `dune-features/scripts/dune_diagnostics.py` | 全仓库无任何调用方/导入方；文档头写"设置里点一下导出诊断日志"属 R17 已删除的 `script.dune-settings` 遗留 | 删除（git rm），package.mk 注释同步删去 |
| `dune-features/scripts/dune_logger.py` | 仅被 dune_diagnostics.py `import dune_logger`；随其删除后无任何引用 | 删除（git rm） |
| `dune_menu_log.py: snapshot()` | 全仓库无调用（含 default.py、脚本、皮肤） | 删除函数 |
| `skin_audit.py: split_label()` | 全仓库无调用（vulture 60% + grep 确认） | 删除函数（`re` 仍被其它函数使用） |
| `skin-selfheal.sh: FALLBACK_SKIN=""` | 带 `shellcheck disable=SC2034` 的空占位，脚本其余部分从未引用 | 删除变量与占位注释 |
| `vs10-engine.sh: MODE_SDR8=5` | 带 `shellcheck disable=SC2034` 的占位常量，从未引用（值与 MODE_BYPASS 相同） | 删除常量与占位注释 |
| `Amlogic-ng/linux/linux.aarch64.conf.r20-orig` | R20 时留的旧内核 config 备份，构建系统只认 `linux.aarch64.conf`，全仓库无引用（git 历史可随时找回） | 删除（git rm） |
| `dune-control` strings.po `#30210 "Off"` | en_gb/zh_cn 均有定义，default.py 的 AIPQ_PRESETS 已移除"关闭"档（冒烟明确断言 30210 不得出现）；全仓库无引用 | 中英两份都删除，注释范围改 30211-30213 |
| vulture 其余 3 项（strm-probe `redirect_request` 及 fp/newurl） | urllib 重定向钩子的固定签名参数，属回调接口 | 保留（非死代码） |

## 四、复测（最终工作树）

| 检查 | 结果 |
|---|---|
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=0：py_compile 13、pyflakes、flake8、pylint(rcfile)、black(100)、mypy、bash -n/dash -n/shellcheck(44 脚本)、cppcheck、clang-tidy、ASan+UBSan 8 组参数、kdk 全过 |
| `ant validate / audit / kdk / lint` | 4 个 target 全 rc=0 |
| `bash scripts/smoke-test-dune` | **PASS=162 FAIL=0 SKIP=104**（与基线一致） |
| `patch-zhcn.py` 干跑（临时 po） | 正常输出并追加 437 条，无异常 |
| `gcc` 展开 `extra_uas_entries.h` | -Wall -Wextra -Wpedantic -Werror 通过 |

## 五、附带改进与遗留

- `scripts/lint.sh` 的语法检查从 `python3 -m py_compile` 改成 `compile()`，不再在源码树生成 `__pycache__`（已清掉本轮产生的 4 个 `__pycache__` 目录）。
- 遗留：云主机无 root/loop，104 条镜像级冒烟判据仍 SKIP，需在构建机跑 `scripts/smoke-test-dune` 补齐；`build-dune-dual` 的 `su builder` 路径依赖构建机账号环境，静态检查通过但未在本机实跑。
- 未改版本号（rc129 / beta53 不变）。