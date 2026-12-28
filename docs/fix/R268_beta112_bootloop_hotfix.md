# R268 beta112 启动循环紧急恢复与取证修复

## 1. 现象与时间线

用户反馈 beta112 再次出现频繁重启，并上传新的 `boot-trace.zip`。解包 `/flash/boot-trace/`：

| 启动 | 时间（UTC） | 结果 | 关键信息 |
|---|---|---|---|
| boot-1 | 2026-12-27 10:16:45 | 成功 | M1=10.34s、M2=16.58s、M3=29.91s；`hdmichecksum=0x85f30000`；旧启动参数（无 `keymap=us`、`hdmitx=` 为空） |
| boot-2 | 2026-12-28 13:26:05（本地 21:26） | 成功 | M1=13.49s、M2=25.67s、M3=38.15s；`vout=576cvbs`、`hdmichecksum=0x00000000`（无 HDMI EDID）；`boot_status=OK` |
| boot-3～8 | 2026-12-28 13:37:01～03（本地 21:37） | 失败 | 每轮仅写完 9 行启动头，up=8.54～9.69s，无 M1、无 kodi、无 pstore 目录；`hdmichecksum=0x85f30000`（HDMI EDID 有效）；`reset_hard=no`、`reset_soft=no` |

boot-2 时间落在 beta112 发布回执（2026-12-28 21:20 CST / 13:20 UTC）后约 6 分钟，符合“刷入 beta112 后第一次启动成功，随后带电视/HDMI 重启进入 6 连重启”的时序；boot-1 为旧镜像。boot-3～8 的异常与 beta109（R265）同为“启动约 9～10 秒硬复位”，但 beta112 相对 beta111 只改了 ALSA 用户态，内核、DTB、`dhdpci.ko` 均未变，因此不能直接套用 R265 的 DHD 结论。

## 2. 已排除/待验证线索

- **ALSA 用户态（首要嫌疑）**：beta112 唯一相对 beta111 的变化是 `alsa-lib 1.2.11→1.2.16.1`、`alsa-utils 1.2.11→1.2.16`。启动早期 `/usr/lib/udev/rules.d/90-alsa-restore.rules` 对 `controlC[0-9]*` 执行 `soundconfig %k`，后者会对每张声卡调用大量 `amixer`（新 `alsa-utils` + 新 `libasound`）。boot-2 无 HDMI EDID（HDMI 声卡/控制项可能尚未就绪）而成功，boot-3～8 有 EDID 后在启动早期失败，与“HDMI 声卡 control 节点出现后 soundconfig 触发异常”高度相关；尚未拿到 panic 现场，不能断言。
- **DHD/PCIe 残留路径（次要嫌疑）**：`dhdpci.ko` 与 beta111 完全相同（SHA256 `06bc2202…6ffbae`），R265 已过滤 `-DDHD_FW_COREDUMP`。复核 `ap6xxx-aml c952e407` 源码：`BCMDBG_ASSERT` 默认未启用（Makefile 未加 `-DBCMDBG`、`CONFIG_BCMDHD_DEBUG2` 未开），`BUG_ON` 仅在 `DHD_FW_COREDUMP`/`DNGL_AXI_ERROR_LOGGING`/`DHD_DEBUG_UART`/`BCM_DETECT_TURN_ON_FAILURE` 等未编入分支；`dhd_cto_recovery_handler` 的 `BUG_ON(1)` 只在异常事件 handle 为空时触发，启动早期不活跃。但 R67 已确认该机热重启时 WiFi 芯片 attach 必然失败，不能排除失败路径触发其他内核 oops/硬件复位。
- **启动参数差异**：boot-2/3～8 相比 boot-1 多了 `keymap=us`、`hdmitx=,8bit`，且 `vout=576cvbs` vs `1080p60hz`；这些可能来自用户设置/刷机后 env，非 beta112 源码改动，需在真机 A/B 中一并观察。
- **pstore 为空的原因（取证缺陷）**：R265 的 `capture_pstore` 排在启动头写盘 + `sync` 之后；失败启动在写完头后立刻复位，`/sys/fs/pstore` 与 `/var/lib/systemd/pstore` 尚未复制，因此看不到上一轮 ramoops。不能以“无 pstore”推断“非内核 panic/硬复位”。

## 3. 本轮代码改动（R268）

1. **紧急回退 ALSA 用户态到 1.2.11**：`git revert 049bd26bbe`，恢复 `alsa-lib 1.2.11`（含 topology version-script 补丁）与 `alsa-utils 1.2.11`，按 R267 交接单既定回退方案执行；内核、DTB、`dhdpci.ko`、Kodi 均不变。目的：先恢复可启动镜像，同时做一次干净 A/B。
2. **boot-trace 取证顺序前移**：
   - 读取 boot-count 后立刻复制 `/sys/fs/pstore`、`/var/lib/systemd/pstore` 到 `/flash/boot-trace/pstore-<n>/`、`pstore-systemd-<n>/`，不再先写 header/`sync`；
   - 立即保存本次启动早期 `dmesg` 尾 300 行到 `/flash/boot-trace/dmesg-<n>.log`；
   - 再写 `boot-count`、启动头（新增 `early_pstore=...` 行）并 `sync`；M1 仍在之后记录。
   - 这样即使随后在 1 秒内硬复位，下次启动也能读回上一轮 pstore 或至少本轮 8.5s 前的内核日志；若无 pstore 但有 dmesg，可区分“panic 未落盘”与“硬复位（看门狗/电源）”并定位最后加载的驱动/服务。

## 4. 验证边界

- 本机：`sh -n boot-trace.sh` 通过；`bash scripts/lint.sh` 全部 PASS（`FAIL=0 SKIP=1`，交叉 ASan 工具缺失跳过）；`sh scripts/smoke-test-dune` 结果 `PASS=372 FAIL=0 SKIP=113`（未构建镜像，镜像级判据为 SKIP）；ALSA package.mk 已回到 1.2.11 且 topology 补丁恢复。
- 真机尚未刷入验证；需 WB 按 `docs/wb-followup-R268.md` 构建 beta113 后确认可进桌面。若 beta113 仍循环，把新的 `/flash/boot-trace/` 全量打包回传，其中 `pstore-*`/`dmesg-*` 是下一轮定位依据。

## 5. 真机可选先行验证（不刷机，beta112 当前镜像）

在电视开启/HDMI 连接状态下反复重启时，可先尝试关闭电视或拔掉 HDMI 线后冷启动：若此时能进入桌面，基本锁定 HDMI/EDID/音频链路（ALSA 或 HDMI 驱动），再刷 beta113 做 ALSA 回退验证；若拔 HDMI 仍循环，则更偏向 DHD/电源/其他驱动，beta113 的 pstore/dmesg 取证更重要。