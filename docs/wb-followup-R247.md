# WB 交接：beta95 / R247 FastVFS ISO 多连接并行预取

- 日期：2026-12-25
- 源码分支：`coreelec-21-cpm`
- 目标版本：`1.0.1R1beta95`（`projects/Amlogic-ce/devices/Amlogic-ng/options` 已更新）
- 本轮改动：新增 Kodi 补丁 125（`kodi-125-r247-fastvfs-iso-parallel-prefetch.patch`），内置补丁序列由 25 变为 26；仅修改 `xbmc/filesystem/StreamFast/CurlBuffer.cpp` 与 `CurlBuffer.h`，需重编 `kodi.bin`
- 组件版本不变：`skin.bluray 2.0.0~rc171`、`script.dune-control 1.0.16`、`dune-features 1.0.11`、`dune-selftest v6.3`

## 1. 本轮要解决的问题

`dune-logs-v6.2-20261224_203852.tar.gz`（beta92）复查确认：4K UHD ISO `贼巢 (2018) 2160p TrueHD Atmos.bluray.iso`（95.9GB，平均码率约 11.4MB/s）通过 STRM 302 走 115CDN 时，FastVFS 单连接预读只有约 4.4MB/s（beta91 同片约 5.6MB/s），块间隔 3~5s 断档并触发 `CAMLCodec::GetPicture decoder timeout`。R238 已修的双轨配对问题与本次吞吐瓶颈是两件事，不重复处理。

补丁 125 对 `>=64MB` 且支持 Range 的 ISO，在连续顺序读 3 块后启动 4 条独立 curl 连接，每次 4MB（2 个 2MB LRU 块）、窗口 48MB，直接写入 g_lru_cache；Seek 通过 epoch 取消在途请求并重定位预取游标；3 次分块失败降级回单连接 Worker。MKV、小 ISO、非 Range 路径保持 R211/R238 原行为。

详细根因、代码审计与边界见 `docs/fix/R247_fastvfs_iso_parallel_prefetch.md`。

## 2. 构建要求

1. 在干净 Kodi 21.3 基线上按顺序应用补丁 101.50 → 102 → … → 124 → **125** → `kodi-dovi-cmv40-compat.patch`，必须 `--fuzz=0 --batch` 零 `.rej/.orig`。`tools/emby-r146/compile_check_all.sh` 已登记 `P_R247`；开发机缺权威 Kodi 基线 tar 与 aarch64 交叉工具链；WB 构建机已具备 `sources/kodi/kodi-e0614*.tar.gz`、`build.DuneHD-Amlogic-ng.arm-21` 构建树及 aarch64 工具链，真实全量交叉编译须在 WB 构建机完成，**WB 构建机上必须实际跑通 `compile_check_all.sh` 并回执 PASS，不能以 SKIP 替代**。
2. 重编 `kodi.bin`，生成 `1.0.1R1beta95` 镜像并回填构建回执（镜像名、SHA256、编译/门禁日志）。
3. 本机已完成：补丁应用一致性、FastVFS harness 普通/ASan+UBSan 构建（79 项全过）、cppcheck/clang-tidy 审计。真实 aarch64 交叉编译与真机播放验收由 WB 完成。

## 3. 真机验收单（腾讯极光 4 Pro）

| 序号 | 场景 | 预期结果 | 取证 |
| --- | --- | --- | --- |
| 1 | Emby → STRM 302 打开 `贼巢 (2018) 2160p TrueHD Atmos.bluray.iso`，连续播放 ≥10 分钟 | 无周期性卡顿/卡死、无音画不同步；主观播放流畅 | 手机录屏/拍照，记录开始/结束时间 |
| 2 | 同上日志 | 出现 `FastVFS: ISO parallel prefetch active conns=4 chunk=4MB window=48MB`；关闭后 summary 含 `prefetch_ok>0 prefetch_fail=0 prefetch_blocks>0`；无 `decoder timeout`、无 `AMLCodec::Reset`；无 `ISO parallel prefetch degraded` | 完整 `kodi.log`（不要截断） |
| 3 | 播放中快进到 60 分钟附近、快退到 10 分钟附近，各继续播放 ≥2 分钟 | 画面继续，无花屏/无声；日志出现 `reseek>0` 且后续仍为并行预取 | `kodi.log` 与操作时间点 |
| 4 | 播放 1080p ISO 与 `黑鹰坠落 2160p TrueHD Atmos.mkv` 各 ≥3 分钟 | 行为与 beta94 一致，MKV 不出现并行预取启用行，无 decoder timeout | `kodi.log` summary 的 `direct=/lru_hit=` 等 |
| 5 | 暂停/继续与退出播放 | 退出 1.5s 内正常回海报墙，无卡顿；`kodi.log` 无异常关闭/线程相关报错 | `kodi.log` + 操作录屏 |
| 6 | 若出现 `ISO parallel prefetch degraded` | 记录是第几次分块失败、当时是否切换 Wi-Fi/弱网，回传完整日志；确认降级后仍能播放（可能回到单连接限速） | 完整 `kodi.log`、网络说明 |

## 4. 日志判定速查

- 正常启用：`FastVFS: ISO parallel prefetch active conns=4 chunk=4MB window=48MB url=...`（INFO，正常级别可见，无需开 debug）。
- 分块明细：`FastVFS: parallel prefetch chunk ok start=... bytes=... blocks=... elapsed_ms=...`；失败为 `... chunk failed ... fails=N/3`。
- Seek 取消：`FastVFS: parallel prefetch chunk discarded (epoch changed)` 属于正常取消，不计失败；随后出现新的启用/分块日志。
- 降级：`FastVFS: ISO parallel prefetch degraded (...); fallback to single Worker url=...`（WARNING）。
- summary：`FastVFS: ... summary ... prune=... errors=... elapsed_ms=... prefetch_ok=... prefetch_fail=... prefetch_blocks=... reseek=... url=...`。

## 5. 回滚与风险

- 回滚：去掉补丁 125 及 `compile_check_all.sh` 中 `P_R247`，补丁数回到 25，重编 `kodi.bin` 回刷 beta94；无配置/数据库迁移。
- 风险：4 条并发连接可能触发 115CDN 并发限流，已设计 3 次失败降级回单连接 Worker；预取连接已单独收紧为 connect 3s / total 5s / low-speed 3s，join 最长约 5s。DeferredSessions 淘汰/清理路径持全局锁调用 Close，可能短时阻塞打开新片，但已受此上限约束。真机若发现退出卡顿或持续 degraded，请回传日志再评估窗口/连接数。
- 不涉及：剧库独立插件、Emby 总开关、TinyPPI、截屏花屏（R246）、双轨 DTS 配对（R238）与日志噪声（R238/R232）均未改动。