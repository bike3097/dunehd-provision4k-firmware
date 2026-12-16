# AI PQ 插件关联 Shell 脚本全家桶复查记录（rc129 / beta53）

## 检查范围

AI PQ / 画质 / 注册功能调用的 `packages/addons/script/dune-features/scripts/*.sh` 共 9 个：
`aipq-engine.sh`、`vxp-engine.sh`、`device-fingerprint.sh`、`device-guard.sh`、`ess-hw-detect.sh`、`dv-tune.sh`、`vs10-engine.sh`、`dune-rollback.sh`、`dune-selftest.sh`。

检查工具：`bash -n`、`dash -n`、`shellcheck -s busybox -S style`（全等级含 info/style）、`scripts/lint.sh` Shell 段（`-S warning`）。

## 修复项（全为 style/note 级真实隐患清理）

- [x] `aipq-engine.sh` 2 处 `A && B || C` 伪 if-else（探测结论、应用结果）改标准 if/else，避免 B 失败时误执行 C。
- [x] `dv-tune.sh`：
  - `write_node` / 保存偏好 / 清除偏好 3 处 `&& ||` 改 if/else；
  - `set -- $_vals`（SC2086 未加引号拆词）改 `read -r` 读取 4 字段，仍是 0 额外进程。
- [x] `vs10-engine.sh` 3 处 `&& ||` 改 if/else（chip_dv 判定、节点日志、写 sysfs）。
- [x] `dune-selftest.sh` 2 处 `ls -t`（SC2012 文件名含空格/特殊字符风险）改 Shell 内置 `-nt` 比较选最新/最新 3 份 boot 日志，不再依赖 ls 解析。
- [x] 复查其余 5 个脚本：`shellcheck -s busybox -S style` 0 告警/0 note；`bash -n` + `dash -n` 全过。
- [x] 行为回归：dv-tune mock SYSROOT `--preset llldv-hdr --apply` 偏好写入正常；aipq/vxp 探测/应用 rc 语义保持；device-guard 注册/已注册/重置流程保持。

## 复查结果

- [x] `bash scripts/lint.sh`：`FAIL=0 SKIP=0`
- [x] `ant validate audit kdk lint`：BUILD SUCCESSFUL
- [x] `bash scripts/smoke-test-dune`：`PASS=162 FAIL=0 SKIP=104`
