# R157 自研源码全面审计与修复（2026-12-19）

## 1. 审计范围

对仓库内自研源码进行只读全量检查（排除第三方依赖库、上游构建系统与工具链），覆盖：

- `script.dune-control`、`script.dune-features` 全部脚本（系统设置/调校/自愈/回滚/PPPoE/VS10/VXP/AIPQ/音频热插拔等）
- 系统自启、自愈与安装脚本（SSH 默认开启、kodi-data-ram、kodi-tmpfs-log、hdmi-recover、uas、zram、log-axis、device-guard、dtb-autoupdate、kodi-fs-maintain、CoreELEC-settings 注入等）
- dovi5-prepare / dovi5-apply / dovi5-notify / `dv5-patch-dovi.py` / `dovi-loader.sh`
- 桌面/皮肤 XML 与 keymap（只读检查）
- 自研测试/构建脚本、`wait-time-sync.c`

基线检查（修复前）：

- `bash scripts/lint.sh -v`：`FAIL=0 SKIP=1`（aarch64 交叉 ASan 因工具链缺失 SKIP）
- `./scripts/smoke-test-dune`：`PASS=256 FAIL=0 SKIP=112`
- `skin_audit.py`：全部 PASS；82 个皮肤 XML 均良构

## 2. 本轮已修复问题

### 2.1 SSH 默认开启脚本导致设置界面关闭后重启又被打开（高）

**文件**：`projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/sshd-default-on.sh`

**问题**：原脚本只在 `/storage/.cache/services/sshd.disable` 存在时禁用 SSH；发现 `sshd.conf` 不存在就直接重建。CoreELEC 设置界面关闭 SSH 的方式是删除 `sshd.conf`（`sshd.service` 使用 `ConditionPathExists=|/storage/.cache/services/sshd.conf`），因此用户在设置里关闭 SSH 后，重启会被 `sshd-default-on.service` 再次打开。

**修复**：

- 增加首次初始化标记 `/storage/.cache/services/sshd.default-created`。
- 首次开机（无 `sshd.conf` 且无标记）→ 创建默认 `SSH_ARGS=` 并写标记。
- 已有 `sshd.conf` → 完全保留用户自定义内容，只补写标记。
- 已有标记但 `sshd.conf` 不存在 → 判定为用户在设置界面关闭了 SSH，不再重建。
- `sshd.disable` 仍优先，同时删除 `sshd.conf` 和标记；移除 disable 文件后，下次开机恢复默认开启语义。
- 增加 `SYSROOT` 前缀（真机为空，不影响 `/storage` 路径），用于离线回归测试。

**升级边界说明**：若用户升级到含本修复的版本前已经通过设置界面关闭 SSH，设备上既没有 `sshd.conf` 也没有标记，第一次升级启动仍可能按“首次初始化”恢复一次默认开启；此后关闭 SSH 可正常持久生效，或在首次启动后重新设置一次即可。

### 2.2 `dune-rollback.sh` 缺用户配置无法回滚，且无条件 `exit 0` 掩盖失败（中）

**文件**：`packages/addons/script/dune-features/scripts/dune-rollback.sh`

**问题**：

- `do_dovi5_off()` / `do_dovi5_loose()` 要求 `/storage/.config/dovi5.conf` 已存在，但出厂默认配置在 `/etc/dovi5.conf`，用户覆盖文件常不存在，导致回滚直接报错。
- 文件末尾无条件 `exit 0`，`--restore --confirm` 无备份失败等错误仍向调用方返回成功。
- `backup()` / `set_conf()` 失败时没有强制返回非 0。

**修复**：

- 新增 `ensure_conf()`：用户配置缺失时创建目录与文件（0600），写入目标键；原文件存在时先备份 `.rollback.bak`，备份失败中止。
- `set_conf()` 的 `sed -i` / `printf >>` 失败均返回 1。
- 文件末尾改为 `exit $?`，保留 `case` 分支真实退出码；无备份执行 `--restore --confirm` 现在返回非 0。

### 2.3 `dv-tune.sh --preset` dry-run 未按文档保存偏好（中低）

**文件**：`packages/addons/script/dune-features/scripts/dv-tune.sh`

**问题**：脚本头部注释声明偏好始终持久化、`--preset auto` 仅保存偏好（dry-run），但实际只有 `--apply` 才写 `storage/.config/dune-settings/dv-tune`。

**修复**：

- 将偏好保存移出 `if [ "$_apply" = "1" ]`：dry-run 也创建目录并保存档位名，但仍不写 sysfs；只有 `--apply` 才写 sysfs 节点。
- 日志明确区分“dry-run 已保存偏好、未写 sysfs”与“reset dry-run 仅预览、未清除偏好/未写 sysfs”。

### 2.4 `kodi-tmpfs-log` 回退默认运行配置路径与包配置不一致（较低/潜在）

**文件**：

- `packages/sysutils/kodi-tmpfs-log/scripts/kodi-tmpfs-log-up.sh`
- `packages/sysutils/kodi-tmpfs-log/scripts/kodi-tmpfs-log-down.sh`

**问题**：两个脚本默认 `KODI_RUNTIME_CONF=/run/libreelec/kodi.conf`，而包配置 `config/kodi-tmpfs-log.conf` 及 systemd drop-in 使用 `/run/kodi-tmpfs-log.env`。若 `/etc/kodi-tmpfs-log.conf` 缺失，会覆盖/删除 `kodi-config` 生成的 `/run/libreelec/kodi.conf`，且 Kodi 服务读取不到变量。

**修复**：两脚本默认值统一为 `/run/kodi-tmpfs-log.env`，与包配置和 drop-in 保持一致。

## 3. 回归门禁补充

`scripts/smoke-test-dune` 新增 `34c. R157` 源码级回归（不依赖镜像构建产物，常驻执行）：

1. `sshd-default-on.sh`：首次创建开关与标记；模拟设置界面关闭（删除 `sshd.conf`）后不重建；已有自定义 `sshd.conf` 原样保留；`sshd.disable` 优先且移除后恢复默认开启。
2. `dune-rollback.sh`：缺用户配置时 `--dovi5-off --confirm` 创建并写入 `ENABLE=no`；无备份执行 `--restore --confirm` 返回非 0；已有配置时保留其他行并生成 `.rollback.bak`。
3. `dv-tune.sh`：`--preset` dry-run 保存偏好且不写 sysfs；`--apply` 写入 sysfs；`--reset` dry-run 不清除偏好。
4. `kodi-tmpfs-log`：断言 up/down 默认路径为 `/run/kodi-tmpfs-log.env` 且不再包含旧默认值。

## 4. 验证结果

| 检查 | 结果 |
|---|---|
| 修改脚本 `bash -n` / `sh -n` | 全部通过 |
| `shellcheck -s bash -S warning`（本次修改文件 + smoke） | 0 问题 |
| `./scripts/smoke-test-dune` | `PASS=260 FAIL=0 SKIP=112`（新增 4 条 R157 全部 PASS；镜像级仍因无构建产物 SKIP） |
| `bash scripts/lint.sh -v` | `FAIL=0 SKIP=1`（Python/Shell/C 全通过；aarch64 交叉 ASan 缺工具链 SKIP） |
| `kdk`（lint.sh 内置） | `errors=0 warnings=0` |

说明：本机未构建固件镜像、未连接真机，未执行真机启动/开关机/OTA 验证；以上为源码级与离线 mock 回归结论。

## 5. 残留风险（本轮只记录，未盲改，交 WB/真机确认）

1. **`kodi-data-ram-sync.sh` 在线同步 SQLite 数据库中间态风险**（中）
   - `kodi-data-ram-sync.sh:28-29` 使用 `rsync -a --delete "$d/" "$dst/"`，运行期间可能同步正在写入的 `Database/*.db*`。
   - `kodi-data-ram-watch.sh` 在 vdec 播放开始/结束状态切换时会带 settle 触发强制同步，sync timer 也存在；异常断电时备份可能处于数据库中间态。
   - 关机路径通过 `kodi-data-ram-setup.service`（`Before=kodi.service ... shutdown.target` + `Conflicts=shutdown.target`）保证先停 Kodi 再同步，风险主要在运行期同步。
   - **WB 验收建议**：真机验证在线同步后 `Database/` 完整性（`PRAGMA integrity_check`）；若要根治，后续可改为运行期跳过 `Database/*.db*`，或使用 `sqlite3 .backup` / 停 Kodi 后同步。

2. **`dovi-loader.sh` 老/新 DV 模块可能双加载**（中，需真机确认）
   - `projects/Amlogic-ce/packages/linux-drivers/amlogic/opentee_linuxdriver/scripts/dovi-loader.sh:125-180`：老 `dovi.ko` `insmod` 成功后仅 `break` 出当前循环，之后仍继续尝试 `dovi5.ko`；两者模块名不同（`dovi` / `dovi5`），存在双模块共存/优先级不确定风险。
   - **WB 验收建议**：在支持老 `dovi.ko` 的机器上确认 `lsmod` 实际加载情况与 DV 播放/待机恢复表现，再决定是否成功后早退或显式卸载另一模块。

3. **音频格式映射重复维护**（低）
   - `audio-hotplug.py` 与 `webserver-selfheal.py` 各自维护一份 `FORMAT_SETTINGS` 映射，后续修改可能漂移；建议 WB 评估抽公共配置或增加一致性测试。

4. **上游历史问题（非自研，不处理）**
   - `scripts/genbuildplan.py:241` 的 `raise("Unresolved references")` 为 Python 3 `raising-bad-type`，属上游代码，未纳入自研修复。

5. **真机/镜像级验证缺口**
   - 本机无固件构建产物、无真机、无 aarch64 cross 工具，`smoke-test-dune` 镜像级 112 条仍 SKIP、aarch64 ASan SKIP；需 WB 构建新镜像后复跑 `lint.sh`、`smoke-test-dune` 及真机验证。

## 6. WB 后续处理清单

1. 构建新测试镜像，复跑 `bash scripts/lint.sh -v` 与 `./scripts/smoke-test-dune`，确认 `FAIL=0` 且镜像级判据不再 SKIP。
2. 真机回归本轮 4 项修复：
   - 设置界面关闭 SSH → 重启 → 确认 SSH 仍关闭；重新打开 SSH → 重启 → 确认可连接；确认原有自定义 `sshd.conf` 不被覆盖。
   - `dune-rollback.sh --dovi5-off --confirm`（无用户配置）能成功；无备份执行 `--restore --confirm` 返回非 0；已有配置可备份/回滚。
   - `dv-tune.sh --preset <档位>`（不带 `--apply`）重启或读取 `--current` 仍保留偏好，且未修改 sysfs。
   - 触发 `kodi-tmpfs-log` 启用/关闭，确认生成/清理的是 `/run/kodi-tmpfs-log.env`，`/run/libreelec/kodi.conf` 未被破坏。
3. 评估并决定是否后续处理第 5 节风险：kodi-data-ram 在线 SQLite 同步、dovi-loader 双模块加载、`FORMAT_SETTINGS` 去重。
4. 如真机发现 SSH 升级首启被恢复一次的场景不可接受，可讨论在 OTA/升级脚本中预置初始化标记，或改为仅在全新刷机首次启动时自动开启。