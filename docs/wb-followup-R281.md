# WB 增量构建交接（R281 → beta122）

## 背景

beta121 真机只读采集发现 `kodi-waitonnetwork.service loaded failed failed Wait on network`（`systemctl --failed` 唯一项）。上游 ConnMan 1.44 的 `connmand-wait-online` 超时返回 110（`-ETIMEDOUT`），但项目级 unit 只写 `SuccessExitStatus=1`，因此开机 10 秒内网络未就绪时该单元必被 systemd 标 failed，进而触发 `dune-selftest` 的 failed unit 告警。详见 `docs/fix/R281_kodi_waitonnetwork_timeout_failed.md`。

## 需要进入下一个版本（beta122）的改动

1. `projects/Amlogic-ce/packages/mediacenter/kodi/system.d/kodi-waitonnetwork.service`
   - `SuccessExitStatus=1` → `SuccessExitStatus=1 110`（并加 R281 注释）。
   - **必须重新安装/打包该 systemd unit 到镜像 `/usr/lib/systemd/system/kodi-waitonnetwork.service`**；此文件由 `projects/Amlogic-ce/packages/mediacenter/kodi/package.mk` 的 `enable_service kodi-waitonnetwork.service` 安装，改动后需确认镜像内文件包含 `SuccessExitStatus=1 110`。
2. `scripts/smoke-test-dune`
   - R152 单元断言补 `SuccessExitStatus=1 110`；
   - 新增 R281 专项门禁（退出码列表同时含 1 与 110，验证文档存在）。
3. 文档：`docs/fix/R281_kodi_waitonnetwork_timeout_failed.md`、`docs/wb-followup-R281.md`。

不改：`kodi.service`、`kodi-autostart.service`、`kodi.target`、`kodi.sh`/`kodi.conf`、虚拟环绕插件/脚本、内核/DHD/DTB、`packages/` 通用副本与 Amlogic-ne 副本、`dune-selftest.sh`（保持 v6.12）。

## 构建后镜像必检

- 镜像内 `/usr/lib/systemd/system/kodi-waitonnetwork.service` 含 `SuccessExitStatus=1 110`，且仍含 `Environment=WAIT_NETWORK_TIME=3` 与 `ExecStart=/usr/sbin/connmand-wait-online --timeout=${WAIT_NETWORK_TIME}`。
- `scripts/smoke-test-dune` 全量通过（含 R152 与 R281 门禁）。
- 其余产物哈希仅在 WB 常规重新打包范围内变化；如仅 unit 变更，确认 `kodi.bin`、`vsurround.so` 等无源码改动项不被意外重编。

## 真机验收清单（升级后只读优先）

1. 冷启动后 `systemctl --failed --no-pager` 为空（若升级后未重启，建议至少后续自然重启/用户重启后复测）。
2. `systemctl status kodi-waitonnetwork.service --no-pager`：即使超时也为非 failed（`status=110/ETIMEDOUT` 可接受）；网络及时就绪时为 `status=0/SUCCESS`。
3. `journalctl -b -u kodi-waitonnetwork.service --no-pager` 无新的参数/路径错误；`WAIT_NETWORK_TIME` 仍来自 `/storage/.cache/coreelec/network_wait`（默认 10）。
4. `dune-selftest.sh --no-bundle` 无 `systemd failed 单元` 告警，`WARN=0 FAIL=0`。
5. 顺带补测此前未执行的 beta120/beta121 动态项：播放 `emby://play/15044.iso`（《双子杀手》UHD ISO）≥10 秒后切换虚拟环绕/重启 Kodi，确认 4–8 秒完成无 SIGKILL（R277）；开启虚拟环绕后 PCM `S16_LE 2ch 48000 RUNNING`、maps 含插件、standard 新预设生效（R279）。当前 beta121 真机 `vsurround: off (enable=0)`，测试后按需恢复 `enable=0`。

## 备注与未验证项

- 本轮真机只读采集未保留 `kodi-waitonnetwork.service` 的 `ExecMainStatus` 原文；110 结论基于 ConnMan 1.44 上游源码与 unit 的 `SuccessExitStatus` 语义核对，修复依据充分但需 beta122 真机确认。
- 因安全策略不允许任何可能触发重启/关机/刷机的操作，本轮未执行重启 Kodi、切换虚拟环绕、播放测试等动态验证；不得把本交接当成真机验收完成。
- beta121 启动 M1→M2 较 beta119 偏慢（23.38/25.34 vs 16.57），尚未归因；如后续复测仍偏慢，先取启动 journal 时间线再定改动，不要为此盲改 unit。
