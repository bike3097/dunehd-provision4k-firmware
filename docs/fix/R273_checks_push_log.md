# R273 检查与推送记录

- 分支：`coreelec-21-cpm`，基线 `2dce42c715`（beta116 release）
- 改动文件：
  - `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/coreelec/smp-affinity.sh`
  - `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/boot-trace.sh`
  - `scripts/smoke-test-dune`
  - `docs/fix/R273_beta116_bootloop_smp_affinity.md`
  - `docs/fix/R273_checks_push_log.md`
  - `docs/wb-followup-R273.md`

## 本地验证

| 检查 | 结果 |
|---|---|
| `sh -n smp-affinity.sh` | PASS |
| `sh -n boot-trace.sh` | PASS |
| `SMP_AFFINITY_CONF=/nonexistent sh smp-affinity.sh`（默认闸门） | exit 0，不写任何 IRQ 亲和性 |
| `sh scripts/smoke-test-dune` | `PASS=377 FAIL=0 SKIP=113`（含 R273 门禁） |
| `bash scripts/lint.sh -v` | `FAIL=0 SKIP=1`（交叉 aarch64 ASan 工具缺失跳过；shellcheck 全过） |
| `git diff --check` | 无空白错误 |
| `compile_check_all.sh` / 真机 | 未运行（未改 Kodi 补丁；真机待 WB 构建 beta117 后验收） |

## 说明

- 本轮未改内核/DTB/`dhdpci.ko`/Kodi/ALSA/虚拟环绕，仅默认关闭 R261 起才真正生效的 `smp-affinity` IRQ 亲和改写并补强启动取证；需 WB 构建 `1.0.1R1beta117`。
