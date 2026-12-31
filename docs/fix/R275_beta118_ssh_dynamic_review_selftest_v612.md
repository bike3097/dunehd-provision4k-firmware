# R275 beta118 真机 SSH 动态调试与近期 10 个 Beta 复核（selftest v6.12 误报修复）

> 版本：`1.0.1R1beta118`（4Pro / Amlogic-ng / 内核 4.9.269）
> 方式：SSH 登录真机只读动态调试（不重启 Kodi、不改用户配置、不写 /flash）；修复后的自检脚本仅在 `/tmp` 运行验证后清理。
> 关联：`docs/wb-followup-R275.md`、`docs/fix/BETA118_WB_BUILD_RECEIPT.md`、`docs/fix/R274_beta117_bootloop_dhd101_firmware_download.md`

## 一、结论

1. beta118 已稳定进入 CoreELEC 主界面并处于正常使用态：`boot-trace` 记录 M1=9.12s、M2=16.32s、M3=21.07s（`DESKTOP REACHED`）；`systemctl --failed` 为空；Kodi 进程运行中；无 `kodi_crash.log`。
2. 真机 `dune-selftest.sh` v6.11 报告 `PASS=199 WARN=0 FAIL=1`，唯一 FAIL 为 `[FAIL] 内核崩溃信号`，摘录 `[ 10.147528@0]h Call trace:`。**经定位这是自检脚本 v6.11 的误报，不是新内核故障**：该 `Call trace:` 属于 DHD 103 已知的 `__local_bh_enable_ip` WARNING 块。
3. 根因：4.9.269 arm64 的 WARNING 输出顺序为 `WARNING → 寄存器 dump → ---[ end trace ]--- → Call trace: → Exception stack`；v6.11 的 awk 在 `---[ end trace` 即停止剥离，漏掉后面的第二段 `Call trace:`，被崩溃硬信号再次命中。
4. 已修复为 selftest v6.12：命中 DHD 103 已知 WARNING 后，按 Amlogic printk 硬中断前缀 `]h` 跳过整段硬中断日志（上限 600 行，含 end trace 后的 Call trace / Exception stack），直到下一条正常内核日志；无 `]h` 的旧格式/mock 仍回退到 `end trace` 结束。其它独立 WARNING/Oops/panic/BUG 仍判 FAIL。
5. 真机用 v6.12 副本（`/tmp/dune-selftest-v6.12.sh --no-bundle`）复测：**`PASS=205 WARN=0 FAIL=0`**，`[PASS] 内核日志错误扫描`，`R261 DHD 驱动匹配` 以 info 归类 133 行版本符号告警 + 1 次已知 WARNING；无其它崩溃信号。

## 二、真机动态调试证据（beta118 运行态）

| 项 | 结果 |
|---|---|
| 系统/内核 | `1.0.1R1beta118`，Linux 4.9.269 aarch64，`DUNEHD` / `Amlogic-ng` |
| 启动取证 | `/flash/boot-trace/boot-1.log`：M1=9.12s、M2=16.32s、M3=21.07s，`DESKTOP REACHED`；`boot-trace.service` 已完成并停止，`/flash` 为 ro |
| 内核模块 | `dhdpci` 驻留；运行态版本 `103.20.56.42(20260506-3)(ab62e2f)`；overlay 为已知可启动 103 预编译模块；`dovi5`/`dv_compat_shim` 已加载 |
| dmesg 扫描 | 仅 1 个已知 `__local_bh_enable_ip` WARNING（133 行版本符号告警）；无新增 Oops/panic/BUG/未知 error；历史 WiFi 首载失败 5 行已由 step0 硬件复位自愈 |
| 网络 | `eth0` 192.168.1.12/24 link up，默认路由与 DNS 正常；`wlan0` 存在、真实固件 MAC、operstate=dormant（未连接 WiFi，正常）；`wifi-selfheal.log` 本次无 FAIL |
| Kodi 服务 | `kodi.service` active (running)，`kodi.bin` 运行中；无 `kodi_crash.log`；systemd 无 failed 单元 |
| 实际播放 | 真机日志显示正在通过 Emby + FastVFS 播放 UHD 蓝光 ISO（84GB 级、直读 ISO 流），音频从 AC3 切到 TrueHD 8 声道均成功打开，无 decoder timeout/崩溃；FastVFS LRU 直读与播放器流程正常 |
| 系统健康 | 温度 29~36°C，内存可用 67%~81%，`/storage` 0%，`/flash` 51%，负载约 1.2（播放/Emby 同步中，正常范围） |
| ALSA / pstore | 用户态 `aplay` / `libasound` 为 1.2.11（R268 回退版生效）；`/sys/fs/pstore` 已挂载且为空（无 panic 持久日志） |
| smp-affinity | 单元进程 ExitMainStatus=0；`/storage/.config/smp-affinity.conf` 不存在，脚本按 R273 默认闸门在写 IRQ 亲和前 `exit 0`；`/flash/boot-trace/live-1.log` 无脚本写入报错 |
| 虚拟环绕 | 插件文件存在；覆盖模板存在；`/usr/config` 仅样例（enable=0），`/storage/.config` 无 override 配置文件 → 默认 stock ALSA 生效；Kodi 输出为 `ALSA:surround71:CARD=AMLAUGESOUND,DEV=0` 且 channels=2.0，`covered=yes`（在虚拟环绕覆盖范围内）；预设读取正常（默认 standard） |

### 非阻塞观察（不是故障，无需处理）

- Kodi 启动后在 20:29:24 有 1 次 `CCurlFile::CReadState::FillBuffer - Timeout was reached(28)` 并自动重连（网络/插件资源请求的瞬态超时），后续 Emby 同步与播放均正常。
- `kodi-autostart.service` 的 `ExecStart=-/bin/sh -c "... test -f /storage/.config/autostart.sh && exec ..."` 在没有用户 autostart.sh 时 shell 返回 1，systemd 记录 `status=1/FAILURE`，但前缀 `-` 已忽略且 `systemctl --failed` 为空；属 CoreELEC 既有基线行为，不改。
- `wlan0` 未连接 WiFi（当前使用有线）；如需 WiFi，在 CoreELEC 网络设置连接即可，不影响当前系统。
- 虚拟环绕本次仅做只读运行态检查与主机回归（`run_host_tests.sh` / `test_vsurround_menu.py` 通过），未在真机切换开关/重启 Kodi，以免打断正在进行的播放与改动用户配置；开启方式仍为音频菜单选择虚拟环绕并重启 Kodi，当前 Kodi 输出 `surround71` 2.0 已在覆盖范围。

## 三、近期 10 个 Beta（beta109~beta118）复核结果

| Beta / 变更 | 真机动态复核结果 |
|---|---|
| beta109 R264 死代码/路径清理 | 系统启动、脚本运行正常；smoke 全量门禁通过（R264 用例） |
| beta110/111 R265/R266 DHD 101、禁用 FW coredump、蓝光无 index.bdmv ISO | beta118 已恢复 103 可启动 overlay，101 源码模块不再装入；运行态 DHD 103 驻留；实际播放 UHD 蓝光 ISO 正常，无相关报错 |
| beta112 R267 ALSA 用户态 1.2.16.1 | 已被 beta113 回退覆盖，当前不生效 |
| beta113 R268 ALSA 回退 1.2.11 + pstore 取证 | `aplay`/`libasound` 运行态 1.2.11；`/sys/fs/pstore` 已挂载且空，`/flash/boot-trace` 含 boot/live 日志 |
| beta114~116 R269~R272 虚拟环绕插件/菜单/运行时/预设/覆盖检查 | 插件、覆盖模板、stock 隔离、默认关闭、Kodi 设备覆盖与 2.0 声道、预设状态全部 PASS；主机端 vsurround 测试通过 |
| beta117 R273 默认关闭 smp-affinity + boot-trace 实时取证 | 无 `smp-affinity.conf`，脚本默认不写 IRQ 亲和；boot-trace 记录完整 M1/M2/M3 且已停止，pstore 挂载 |
| beta118 R274 恢复 103 dhdpci.ko overlay + selftest v6.11 | 运行态 103.20.56.42，启动进桌面、播放正常；v6.11 自检唯一 FAIL 为已知 WARNING 块边界误报，本提交 v6.12 修复 |

## 四、代码改动

1. `packages/addons/script/dune-features/scripts/dune-selftest.sh`
   - `SELFTEST_VER` 6.11 → 6.12；
   - DHD 103 已知 WARNING 剥离逻辑由“到 `---[ end trace` 结束”改为“命中 WARNING 后跳过连续 `]h` 硬中断行（最多 600 行）直到下一条正常内核日志”；无 `]h` 的旧格式仍保留 end-trace 回退；
   - 不改任何系统配置、不掩盖其它崩溃信号。
2. `scripts/smoke-test-dune`
   - 同步 selftest 6.12 版本断言；
   - R274 mock 改为与真机一致的 `]h` 硬中断前缀 + `end trace` 后第二段 `Call trace:`/`Exception stack` 格式；
   - 新增负向 1b：103 已知 WARNING 之后、正常日志之前出现独立硬中断 `Call trace:` 仍必须判 `[FAIL] 内核崩溃信号`；
   - 新增 R275 门禁校验 v6.12 逻辑标记与两份 R275 文档。

## 五、验证记录

- 源码：`sh -n dune-selftest.sh` 通过；`scripts/smoke-test-dune` 全量通过（`FAIL=0`，镜像级判据在无构建产物环境记 SKIP）。
- 真机（beta118，SSH）：v6.12 临时副本 `--no-bundle` 运行，`PASS=205 WARN=0 FAIL=0`；未改动 `/flash` 与 `/storage` 用户配置；临时脚本/报告已清理。
- 未执行：跨多个冷启动 3 次的复测（本轮真机保持运行未重启，避免打断使用）；虚拟环绕实机开关/预设切换（见上）；beta119 镜像构建与刷机验收由 WB 完成。

## 六、后续

- WB 按 `docs/wb-followup-R275.md` 增量出包 beta119（仅 selftest v6.12 + 文档/门禁，无内核/驱动/ALSA/Kodi 变更）。
- 刷入 beta119 后运行 `sh /usr/lib/coreelec/dune-selftest.sh` 应直接显示 `FAIL=0`，不再出现 `[FAIL] 内核崩溃信号` 误报。
