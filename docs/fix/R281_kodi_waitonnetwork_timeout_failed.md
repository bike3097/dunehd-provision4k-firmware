# R281 kodi-waitonnetwork 开机网络等待超时被误标 failed

> 对象：Dune HD Pro Vision 4K / Tencent Aurora 4Pro，`1.0.1R1beta121`
> 依据：beta121 真机只读采集 `systemctl --failed`、`/etc/os-release`、`/flash/boot-trace/boot-3/4.log` 与 ConnMan 1.44 上游源码静态核对
> 范围：仅 `projects/Amlogic-ce/packages/mediacenter/kodi/system.d/kodi-waitonnetwork.service` 与门禁/文档，不涉及内核、驱动、Kodi 或虚拟环绕

## 一、现象与证据

beta121 真机（2027-01-01 10:09 CST 只读采集）出现 1 个 failed systemd 单元，beta119 同期为 0：

```
---FAILED
  UNIT                       LOAD   ACTIVE SUB    DESCRIPTION
● kodi-waitonnetwork.service loaded failed failed Wait on network
1 loaded units listed.
```

同时：
- `/etc/os-release` `VERSION="1.0.1R1beta121"`、release-notes 为 beta121；`kodi.bin`、`vsurround.so`、`vsurround-ctl.sh`、`vsurround.conf.sample`、`kodi.service` 的 SHA256 与 `BETA121_WB_BUILD_RECEIPT.md` 一致。
- 无 `/storage/.kodi/temp/kodi_crash.log`；`kodi.service` active (running)，命令行含 `--audio-backend=alsa`；`KODI_AE_SINK` 废弃提示与 ALSA udev `NAME=` 告警已消失。
- 但 `dune-selftest` 会对非空 `systemctl --failed` 给出 `warn`，因此该单元失败会破坏“systemctl --failed 为空 / selftest WARN=0”的验收口径并污染后续全量日志审查。
- 现有采集没有保留该单元的 `systemctl status`/`ExecMainStatus` 字段，具体退出码需后续真机只读日志确认；但源码层面的缺陷是确定的，见下节。

## 二、根因

项目级 `kodi-waitonnetwork.service` 当前配置：

```
Environment=WAIT_NETWORK_TIME=3
EnvironmentFile=/storage/.cache/coreelec/network_wait   # 默认 WAIT_NETWORK_TIME=10
ExecStart=/usr/sbin/connmand-wait-online --timeout=${WAIT_NETWORK_TIME}
SuccessExitStatus=1
```

上游 ConnMan 1.44 `src/connmand-wait-online.c`（`PKG_VERSION=1.44`，`packages/network/connman/package.mk`）：
- 网络在超时内进入 `ready`/`online`：`exit_value=0`，返回 `0`；
- 超时定时器触发：`timeout_triggered()` 设置 `exit_value = -ETIMEDOUT`，`main()` 最终 `return -err`，即进程退出码 **110**；
- 只有 `SuccessExitStatus=1` 时，systemd 将退出码 1 视为成功，但 110 不在列表，会被判为 `failed`。

因此只要开机后 10 秒内网络尚未进入 ConnMan online，该单元就会稳定标记为 failed。旧版 `wait-time-sync` 的 R90/R152 遗留口径（`SuccessExitStatus=1`）没有随切换到 `connmand-wait-online` 更新。Kodi 已由 R152 解除对 `network-online.target` 的启动排序阻塞，所以桌面仍能进入，但单元失败与 selftest 告警会持续存在；beta121 两次启动 M2 为 23.38s / 25.34s（beta119 为 16.57s），网络就绪偏慢时会更容易触发。

## 三、修复

仅改 Amlogic-ce 设备项目实际生效副本（遵循 R152/R280 范围约定，不动 Amlogic-ne 与 `packages/` 通用副本）：

```
SuccessExitStatus=1 110
```

- 110 是 `connmand-wait-online` 的有界超时退出码，属既定兜底行为：超过 `WAIT_NETWORK_TIME` 后放弃等待，让 `network-online.target` 继续，不再把整个单元记为 failed；
- 仍保留 1；参数错误、D-Bus 不可用等非预期退出码仍会标记 failed，便于发现真正故障；
- 不改变 `WAIT_NETWORK_TIME`、不改变 Kodi 启动顺序、不缩短/延长开机等待，仅修正服务状态判定。

## 四、门禁

- `scripts/smoke-test-dune`：R152 断言补 `SuccessExitStatus=1 110`；新增 R281 专项门禁（检查 110 与 1 均存在、`ExecStart`/兜底变量未变、文档存在）。
- 不修改 `dune-selftest.sh`（保持 v6.12）：修复后真机该项应回到 `pass "systemd failed 单元 无失败单元"`。

## 五、真机验收（待执行）

1. 升级 beta122（含 R281）后冷启动，执行 `systemctl --failed --no-pager` 应为空；`systemctl status kodi-waitonnetwork.service` 对超时场景显示 `status=110/ETIMEDOUT` 但 `Active: active (exited)` / 非 failed（或若网络及时上线则 `status=0/SUCCESS`）。
2. `dune-selftest.sh --no-bundle` 不再出现 `systemd failed 单元: kodi-waitonnetwork.service`，`WARN=0 FAIL=0`。
3. 不要求该单元拉长 Kodi 首帧等待；若出现网络就绪变慢导致功能问题，另按 `WAIT_NETWORK_TIME` 配置与 Wi-Fi 启动链排查，不能用恢复失败状态代替。
4. 未执行项：本轮因设备安全策略禁止触发重启/关机/刷机操作，未在真机执行重启类动态复测；未取得 beta121 该单元的 `ExecMainStatus` 原文。上述结论基于已采集状态与上游源码静态核对，修复待 WB 出包后真机复验。

## 六、附带发现（未改，记录备查）

- `/etc/os-release` `BUILD_ID=940a696fab...` 是 beta120 提交 hash，而 beta121 提交为 `e8849ccecb...`：WB 构建发生在 beta121 发布提交之前，`scripts/image` 取构建时 `HEAD`，属既有发布流程产物标识偏差，不影响版本名/功能，未在本轮改动。
- beta121 启动 M1→M2 比 beta119 慢约 6–8 秒（23.38/25.34 vs 16.57），但两次均 `DESKTOP REACHED`、`boot_status=OK`、`kodi_FAILED=no`；缺少本次逐秒启动时间线，未归因，后续真机复测可补 `systemd-analyze critical-chain` 与 journal 时间线。
- beta121 当前虚拟环绕为 `off`（`enable=0`），配置值已迁移到新 standard；本轮未做播放/开关/重启类动态实测，R277/R279 真机验收仍待后续执行。
