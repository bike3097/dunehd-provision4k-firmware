# R256 检查与推送记录

## 1. 静态与脚本验证

- `bash -n packages/sysutils/zram/package.mk`：RC=0。
- `sh -n packages/sysutils/zram/scripts/zram-swap`：RC=0。
- 构建默认值实跑（`sh -c '. ./packages/sysutils/zram/package.mk; ...'`）：
  - 未覆盖：`defaults=1024/yes`；模板渲染为 `ZRAM_SIZE_MB="1024"`、`ZRAM_ENABLED="yes"`、`ZRAM_SWAPPINESS="100"`、`ZRAM_PAGE_CLUSTER="0"`；
  - 覆盖：`ZRAM_SIZE_MB=512 ZRAM_ENABLED_DEFAULT=no` → `override=512/no`。
- zram mock 测试（临时 sysfs/proc、stub `modprobe/mkswap/swapon/swapoff/rmmod`）：
  - `start`：`disksize=1024M`、`comp_algorithm=lz4`、`page-cluster=0`、`swappiness=100`，保存原值 `7/60`；
  - `stop`：恢复 `page-cluster=7`、`swappiness=60`，`/run/zram-swap.*` 保存文件清理；
  - `ZRAM_ENABLED=no` 时 `start` 不创建 sysfs、不写参数（no-op）。
- `bash scripts/lint.sh -v`（内部命令）：`FAIL=0 SKIP=1`，rc=0；Python/Shell/C 全过，kdk `errors=0 warnings=0`；新增/修改的 `zram-swap`、`zram/package.mk` 纳入 Shell 检查。
- `python3 -B scripts/verify-skin-clean.py`：PASS，rc=0。
- `ant -f packages/mediacenter/kodi-theme-bluray/verify/build.xml validate audit kdk`：BUILD SUCCESSFUL，skin_audit 全通过，kdk omega errors=0 warnings=0，rc=0。
- `bash scripts/smoke-test-dune`（连续两轮）：两轮均 `PASS=362 FAIL=0 SKIP=113`，rc=0；R256 门禁通过（含 zram mock、配置模板、service 顺序、vm/network/udev 规则、文档与 README 断言）；113 条为需要 WB 构建产物 `build.DuneHD-Amlogic-ng.arm-21/image`/`target/*.tar` 的镜像级判据，按脚本规则 SKIP，不是失败。

## 2. 本轮自查发现并修复的问题

- `packages/sysutils/zram/package.mk` 是 CoreELEC shell 语法（非 Makefile），初稿误用 `?=` 导致 shell 语法错误 → 改为 `"${ZRAM_SIZE_MB:-1024}"` / `"${ZRAM_ENABLED_DEFAULT:-yes}"`，`bash -n` 通过。
- 历史 R78 门禁使用 `grep -q 'pvr.iptvsimple ppp"'`，`ADDITIONAL_PACKAGES` 末尾追加 `zram` 后失效 → 改为正则 `ADDITIONAL_PACKAGES\+="[^"]*pvr\.iptvsimple ppp( |")`，既保留 ppp 约束又兼容后续追加包。
- R256 文档/README 缺少门禁断言的精确 token（`read_ahead_kb=512`、`rmem_max`）→ 补齐文档与 README 描述后通过。

## 3. 提交与边界

- 固件分支：`coreelec-21-cpm` → `origin`；提交见本轮提交记录（`R256: CoreELEC 底层优化（zram/脏页回写/IO调度/TCP缓冲，beta103）`）。
- 改动文件：
  - `projects/Amlogic-ce/devices/Amlogic-ng/options`
  - `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta103`
  - `packages/sysutils/zram/package.mk`
  - `packages/sysutils/zram/scripts/zram-swap`
  - `packages/sysutils/zram/config/zram.conf`
  - `packages/sysutils/zram/config/zram.conf.sample`
  - `packages/sysutils/zram/system.d/zram-swap.service`
  - `projects/Amlogic-ce/packages/linux/sysctl.d/vm.conf`（新增）
  - `projects/Amlogic-ce/packages/linux/sysctl.d/network.conf`
  - `projects/Amlogic-ce/packages/linux/udev.d/40-r256-io-tuning.rules`（新增）
  - `scripts/smoke-test-dune`、`README.md`、`docs/fix/R256_coreelec_lowlevel.md`、`docs/wb-followup-R256.md`、`docs/fix/R256_checks_push_log.md`
- 未改动：Kodi C++ 补丁（仍 30 个）、内核设备补丁（仍 9 个）、皮肤（仍 `2.0.0~rc175`）、DuneRemote、其余插件。
- 未验证项：当前环境无 WB 镜像构建能力（image/target 不存在，113 条 SKIP）；无真机，zram 模块真实加载/lz4 算法选择、真实 `/proc/swaps`、udev 对 mmcblk 队列的实际生效、长时间播放内存/IO/网络回归需 WB 按 `docs/wb-followup-R256.md` 验收。

## WB 实跑回填（beta103 已发布，2026-12-26）

R256 zram/脏页/IO/TCP 已并入 beta103 由 WB 干净解包全量构建上线；镜像内核配置、zram service（basic.target.wants）、sysctl/udev 规则与产物 SHA256 见 `docs/fix/BETA103_WB_BUILD_RECEIPT.md`。
