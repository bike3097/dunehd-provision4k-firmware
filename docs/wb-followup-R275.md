# R275 beta118 真机动态调试与 selftest v6.12 误报修复 WB 构建交接

- 目标版本：建议 `1.0.1R1beta119`（beta118 已在真机确认可进桌面并正常播放）
- 分支：`coreelec-21-cpm`；基线提交 `ae04e84699`（beta118 release）
- 背景：beta118 真机 SSH 动态复核通过，但 `dune-selftest.sh` v6.11 报 `PASS=199 WARN=0 FAIL=1`，唯一 FAIL 为 `[FAIL] 内核崩溃信号` 命中 `[ 10.147528@0]h Call trace:`。该 `Call trace:` 是 DHD 103 已知 `__local_bh_enable_ip` WARNING 在 `---[ end trace ]---` 之后补印的第二段栈回溯；v6.11 的 awk 在 end trace 就提前结束剥离导致误报，不是新内核故障。

## 1. 改动清单（本次提交）

1. `packages/addons/script/dune-features/scripts/dune-selftest.sh`
   - `SELFTEST_VER="6.12"`；
   - DHD 103 单次已知 WARNING 块剥离：按 Amlogic printk 硬中断前缀 `]h` 跳过整段硬中断日志（上限 600 行，含 `end trace` 后的 `Call trace:` / `Exception stack`）直到下一条正常内核日志；无 `]h` 的旧格式仍回退到 `end trace` 结束；其它独立 WARNING/Oops/panic/BUG 仍 FAIL。
2. `scripts/smoke-test-dune`
   - selftest 版本断言 6.12；
   - R274 mock 改为真机一致的 `]h` 硬中断格式与 `end trace`→`Call trace`/`Exception stack` 顺序；
   - 新增负向 1b 独立硬中断 Call trace 仍 FAIL 的回归；新增 R275 门禁（v6.12 标记 + 两份 R275 文档）。
3. 新增文档：`docs/fix/R275_beta118_ssh_dynamic_review_selftest_v612.md`、本交接单 `docs/wb-followup-R275.md`。
4. 未改：内核 4.9.269、`Image.lzo`、`dtb.img`、`dhdpci.ko`（103.20.56.42 overlay 与 R274 剔除 101 逻辑均保持不变）、`package.mk`、ALSA 1.2.11、vsurround 插件/菜单、`smp-affinity.sh`、`boot-trace.sh`、Kodi 及皮肤/插件。

## 2. 构建前核对

1. 拉取 `coreelec-21-cpm` 最新提交。
2. 确认：`dune-selftest.sh` 含 `SELFTEST_VER="6.12"`、`hardirq = ($0 ~ /\]h[ \t]/)`、`left=600`；`scripts/smoke-test-dune` 含 R275 门禁。
3. 增量构建必须刷新设备 filesystem 中的 `/usr/lib/coreelec/dune-selftest.sh`，并重新打包 SYSTEM/tar/img.gz；不要动 `dhdpci.ko`。
4. 源码门禁：`sh scripts/smoke-test-dune`、`bash scripts/lint.sh -v` 全绿；记录 PASS/FAIL/SKIP 数值。

## 3. 构建产物必检项（beta119 回执逐项记录）

1. 解包 `target/SYSTEM` 确认 `/usr/lib/coreelec/dune-selftest.sh` 为 `SELFTEST_VER="6.12"`，记录 SHA256；确认 `dhdpci.ko` 仍为唯一 103.20.56.42 overlay（SHA256 `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`）。
2. `/etc/os-release` 为 `1.0.1R1beta119`、`/etc/release-notes` 首行为 beta119。
3. 与 beta118 保持一致：`Image.lzo` `bfd1bc46bf53bcaf13a7cd7f43c048512f73d58758838fb2a62e4619c49df985`、`dtb.img` `6dd0e3a08519951638b0c74bff45ead233b0beec5660b9363112c253a00e3cd8`、`kodi.bin` `231f2bf322d29f8bfca5b9dd589c80076e687d5104b4ae08854b342cc9ca26d4`、`libasound.so.2.0.0` `473f5dda53bea1956b4327a801f8ec702b0a8ef4fb0d1ab81868466e0d4c0a47`、`libasound_module_pcm_vsurround.so` `247888bf9e624b013f79d7447fcbd37c60f38656497fafc657d5de3aa20bf7b5`（允许仅版本号/发布说明变化）。
4. 回执记录 tar / img.gz / `dune-selftest.sh` / `dhdpci.ko` 的 SHA256。

## 4. 真机验收清单（beta119 刷入后回填）

1. 连续冷启动/重启 3 次：均进入主界面，`/flash/boot-trace/boot-<n>.log` 有 M1/M2/M3 与 `DESKTOP REACHED`；`systemctl --failed` 为空。
2. 运行 `sh /usr/lib/coreelec/dune-selftest.sh --no-bundle`：`FAIL=0`、`WARN=0`；`[PASS] 内核日志错误扫描`；`[PASS] R274 DHD 启动优先回退`；`R261 DHD 驱动匹配` 为 info（133 行版本符号告警 + 1 次 `__local_bh_enable_ip` WARNING 归类）；不再出现 `[FAIL] 内核崩溃信号` 误报。
3. 播放/网络/音频健康：Kodi 无 `kodi_crash.log`；Emby/FastVFS 蓝光 ISO 播放正常；`eth0` 正常；虚拟环绕默认 stock 隔离（override absent）、Kodi 输出 `surround71` 2.0 覆盖正常。
4. 若仍出现 `[FAIL] 内核崩溃信号`：回传完整 `dune-selftest` 报告、`dmesg | grep -iE 'WARNING|Call trace|Oops|panic|BUG'` 与 `/flash/boot-trace/`。

## 5. 回执表格（WB 构建后填写）

| 文件 | 大小 | SHA256 |
| --- | --- | --- |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta119.tar` | 待填 | 待填 |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta119-Generic.img.gz` | 待填 | 待填 |
| 镜像内 `dune-selftest.sh`（v6.12） | 待填 | 待填 |
| 镜像内 `dhdpci.ko`（103.20.56.42） | 3009968 | `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`（应保持不变） |

## 6. 回滚与边界

- 本轮不改内核/驱动/ALSA/Kodi，仅修复自检脚本误报；若不需要新镜像，也可把 v6.12 的 `dune-selftest.sh` 单独下发到设备运行，但正式发布仍需按 beta119 出包。
- 保留 R274 的 103 overlay 与 101 剔除逻辑；不要因修自检而回退 DHD 配置。
