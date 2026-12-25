# R249 beta96 真机日志复查与一次性修复（beta97）

日志包：`dune-logs-v6.4-20261225_212949.tar.gz`（设备 Tencent Aurora Box 4pro，CoreELEC NG，导出时间 2026-12-25 21:30:18）。自检 `dune-selftest v6.4`：`PASS=183 WARN=0 FAIL=2`。

## 1. 结论摘要

| 用户反馈 / 日志现象 | 根因 | 本轮动作 |
|---|---|---|
| TinyPPI「播放器处理信息」CM 版本“不适用”，HDR10/L6/L1/L5 多处 `0`/`010` 占位 | beta96 运行镜像里 `video.sidedata` 仅产出 `dovi.config`，TinyPPI 依赖的 RPU 字段为空（`script.module.sidedata` 依赖的 libdovi 解析未产出或运行镜像未带 RPU，日志无 raw 无法再细分）；Kodi 21.3 自身已解析首帧并通过原生标签暴露这些字段 | TinyPPI 补丁 0001 每次快照读取 21.3 原生标签并按缺补缺（34 标签，不覆盖已有 RPU 字段） |
| WiFi 看连续剧卡顿、疑似 WiFi 不稳定 | WiFi 5G 连接全程正常，无掉线/重关联；卡顿起点 CPU1 软中断 soft lockup 22s + `CAMLCodec::GetPicture decoder timeout` → `AMLCodec::Reset` 阻塞，FastVFS 读与解码同时停摆 | 应用侧：删除失效并行预取恢复单 Worker；补丁 128 消除 SetCaching 抖动；内核/驱动软中断与 decoder Reset 阻塞写 WB 交接复验 |
| 播放影片还是卡 | beta96 仍启用并行预取：5 组 4 路并发 Range 全部被 115CDN 返回 403，降级回单 Worker 且起播多耗 140–285ms；另有缓存状态机高频抖动 | 物理删除补丁 125/127 及 harness 死代码；新增补丁 128 |
| 海报墙按返回卡顿一下回主界面 | MyVideoNav 使用 AnimWindowSlide，WindowClose 淡出 180ms，Window Deinit 实测 190/197ms | 皮肤 rc173：AnimWindowSlide 增加 out 参数，MyVideoNav 设 out=0 |
| 点剧库进插件页 | R248 rc172 已改为直达 `videodb://tvshows/titles/` 或剧库分类；beta96 日志两次点击均正常 | 日志复核通过，无需再改 |

## 2. TinyPPI DV 元数据（截图：CM 版本不适用、HDR10 MDL/CLL、L6、L1、L5 全为 0/010）

- 现场：播放 《除恶》S01E07，3840x1608 25fps，HEVC Main10，Dolby Vision Profile 5→SDR，音频 DD+ 5.1 Atmos；TinyPPI 显示 DV 版本 1.0、profile 5.0、ST-SL、RPU/BL/EL 勾选，但 CM 版本“不适用”，HDR10 MDL `010 cd/m²`、HDR10 CLL/FALL `010`、L6 MDL/MaxCLL/FALL `010`、L1 Lum `010`、L1 PQ `010 10 12-bit`、L5 `010 10...`。
- 日志证据：`CAMLCodec::OpenDecoder DOVI: version 1.0, profile 5, el type 0`；`Parsed DoVi metadata (first frame): meta [CMv4.0 2-0 1-L8] source_meta [CMv4.0 2-0 1-L8] has_l254 [true] l2_count [0] l8_count [1]`。
- 源码与上游核对：上游最新 TinyPPI 2.29.0 仍只走 `Player.Process(video.sidedata)` 的 `dovi.rpu`（由 `script.module.sidedata` 调 libdovi 解析）。本固件锁定的 Kodi 21.3 avdvplus `e0614d7a` 源码 `AMLFrameMetadata.h` 虽已定义 `dovi.rpu` 并在 `DVDVideoCodecAmlogic.cpp` 尝试抓取 HEVC NAL 62，但 beta96 截图显示 `config` 段可用（版本 1.0、profile 5.0、ST-SL、RPU/BL 勾选）而所有 RPU 派生行（CM 版本、L1/L5/L6/source MDL）均为空——运行镜像未产出可用解析结果（与日志中 MKV 却打印 ISO direct-range 一致，运行镜像/依赖与源码基线可能不一致；日志不含 raw sidedata，无法在本地再区分是 raw 无 `dovi.rpu` 还是 bundled libdovi 加载/解析失败）。另一方面 21.3 C++ `PopulateDoviStreamMetadata` 已解析首帧（日志 `Parsed DoVi metadata (first frame): meta [CMv4.0 2-0 1-L8] ...`），`GUIInfoManager.cpp` 1244–1345 与 `guiinfo/PlayerGUIInfo.cpp` 1059–1245 通过 `Player.Process(video.dovi.*)`（`meta.version`、`dual.track`、`has.config`、`l1.*.pq`、`l5.*.offset`、`l6.*`、`source.*.pq` 等）与 `video.hdr.has.mdcv/min.lum/max.lum`、`video.hdr.has.cll/max.cll/max.fall` 直接暴露同一份元数据。因此回退改为**不按 `dovi.rpu` 是否存在来开关**：每次快照都读取原生标签，只在 parsed 结果缺对应字段时补齐；即使 raw 含 `dovi.rpu` 但解析失败，也能显示。
- 修复：`projects/Amlogic-ce/packages/mediacenter/kodi-addon-tinyppi/patches/0001-dune-coreelec21-ng-rebase.patch` 修改 `resources/lib/info/dvinfo.py`：
  - 新增 `_NATIVE_LABELS`（34 个标签→短键）与 `_read_native_labels()`、`_native_int/_native_float`；`_snapshot()` 无条件读取原生标签并纳入缓存键第 6 项 `native`，切换片源/元数据变化可及时刷新；`_derive()` 在 `_parse` 后始终调用 `_apply_native_kodi21()` 再 `_build_info`，上层 `dvmetadata.py`/浮层通过同一快照自动受益。
  - 用 `Player.Process(video.dovi.meta.version)`（匹配 `^CMv\s*(\d+(?:\.\d+)?)`，日志值 `CMv4.0 2-0 1-L8`）重建 `rpu.cm_version=4.0`（界面显示 `CMv4.0`）；`video.dovi.dual.track`（`DT-DL`/`ST-DL`）补 `structure`，单层由 config 推 `ST-SL`；`video.dovi.has.config` 系列重建 `config`；`video.hdr.has.mdcv/cll` 系列重建 HDR10 静态 `mdcv/cll`；重建最小 `rpu`（profile、el_type、l1 PQ/nits、l5 offsets、l6 nits/cll/fall、source PQ/nits），只补缺失项，不覆盖 sidedata 已有字段。
  - 字段口径对齐 21.3 原生标签：`level6_min_lum` 与 `hdr.min.lum` 标签已是 cd/m²（GUI 层已乘 0.0001）；`dual.track` 仅在 `DT-DL`/`ST-DL` 时写入；`has_l5/has_l6/hdr_has_mdcv/hdr_has_cll` 为 1 才写对应块，避免把无 L5/L6/HDR10 SEI 的片源写成全 0 块。
- 验证：伪造 `xbmc`/`sidedata` 模块运行 `/tmp/test_dvinfo.py`（P5 配置 + 全套 21.3 标签），并追加 raw 含 `"dovi.rpu"` 但解析返回空 RPU 的回归用例（模拟运行镜像 libdovi 未产出），输出 `hdr_format=dolbyvision`、`cm_version=CMv4.0`、`structure=ST-SL`、`dv_version=1.0`、`dv_profile=5.0`、`dv_rpu_present=true`、`dv_bl_present=true`、`dv_el_present=false`、`l1_nits=0 | 1001 | 32`、`l1_pq=7 | 3079 | 1638`、`l5_offsets=0 | 0 | 276 | 276`、`rpu_mdl=1001 | 0.0001`、`l6_rpu_max_cll_fall=1000 | 400`；`hdr10_mdl=0 | 0`、`hdr10_max_cll_fall=0 | 0` 因 P5 无静态 HDR10 SEI 属正常。`python3 -m py_compile` 通过。
- 生效条件：替换补丁 0001 后需 WB 重新解包并编译 `kodi-addon-tinyppi`（2.13.0 含 0001+0002；同时核实 `script.module.sidedata/lib/sidedata/native_libs/aarch64/libdovi.so` 进入镜像且可被 ctypes 加载），真机重启后播放 HDR/DV 片源查看 TinyPPI。

## 3. 播放卡顿 / WiFi 稳定性 / 内核软中断

### 3.1 时间线（kodi.log / dmesg.txt）

- 21:26:14.000 打开《除恶》S01E01 探测（读 1 块即关），21:26:14.032 正式播放 S01E07：`FastVFS: opened size=4384145375 range=1 video=1 iso=0 ring=100MB orig_ext=mkv target_ext=mkv`；首块 3 次 `FetchBlockDirect`（各约 400ms），之后单 Worker 顺序写 RingBuffer。
- 21:26:14–21:28:06 视频缓存（RingBuffer）约 100%，LRU 单块填充多为 0.3–1.5s；21:28:07–29 突然变慢：#125 3.2s、#126 3.5s、#127 1.5s、#133 5.15s（21:28:29.852 完成）。
- 21:28:30.7 dmesg `[663.136745@1] IRQRatio___ERR.irq:6 ratio:25`，随后持续 `t_isr:254 t_total:1000 cnt:1152078 meson_timer_interrupt t:208`。
- 21:28:33.409 T:5232 `CAMLCodec::GetPicture: decoder timeout - elf:[5028ms]`（AMLCodec.cpp:2891，超时 5s）→ `CVideoPlayerVideo::ProcessDecoderOutput` `VC_FLUSHED` → `CAMLCodec::Reset #1 ... ok_total=3461`；T:5232 直到 21:29:18.509 才退出，期间 21:28:33–21:29:18 无任何日志，阻塞点在 `codec_reset` ioctl/内核解码器。
- 21:28:48.288–21:29:12.081 T:5231 `SetCaching 1→2→3→0` 循环约 466 次（每循环约 40ms）。原因：DONE 分支见视频队列 time-level 低触发 FULL；FULL 因 `GetCacheStatus` 无效且视频队列 `AcceptsData()==false`（满）立即回 INIT；INIT 遇同步状态非 STARTING 回 PLAY；PLAY 见未 stalled 回 DONE，形成 24 秒高频状态机抖动。
- 21:28:49.880 FastVFS Worker `Worker download ended (Error/Aborted). Res: 28. Operation too slow. Less than 1 bytes/sec transferred the last 15 seconds` → `Retry... (1/5)` → `Connection dropped but buffer sufficient (104734161 > 94371840). Pausing reconnect...`（缓存 99.9MiB，阈值 90%）；Worker 挂起等待消费，直到 21:29:12.081 CloseFile。
- 21:29:12–21:29:18 停播退出；`ActiveAE::InitSink - failed to init`（21:29:17.142，随后 ALSA 重开成功）、Emby WebSocket `curl 56`（21:29:18.949）均为停播时序噪声。

### 3.2 WiFi 判定

- `wlan0` MAC `10:2c:6b:fd:fa:0e`，SSID `501-5G`，BSSID `18:2a:57:35:a8:c8`，5G ch36 80MHz，RSSI -57dBm，`dhd` 固件 `18.35.387.23.311`；关联成功、IPv4 online check 成功。
- 全日志无 deauth/disassoc/重关联/DHCP 租约变化；`dhd_bus_handle_mb_data: Do not send DS-ACK, host_active_cnt is 1` 共 9 次，间隔约 20–60s，是流控状态提示而非断连。**结论：没有 WiFi 不稳定的日志证据。**
- 真正异常是内核 CPU1 软中断卡死：`[682.122666@1] rcu_preempt self-detected stall on CPU 1`、`[682.530670@0] rcu_sched stall on CPU1`、`[708.150669@1] NMI watchdog: BUG: soft lockup - CPU#1 stuck for 22s! [swapper/1:0]`，`PC is at __do_softirq+0xc0/0x41c`；`[705.080745@0] audio_ddr_mngr frddr stop`、`[711.268145@1] vfm_map_store:add dvblpath dvbldec amlvideo ppmgr deinterlace amvideo`（视频关闭）后恢复。软中断与视频解码器/关闭强相关，日志未指明具体 softirq 类型（不能完全排除 dhd RX 软中断参与）；仓库不含内核 vdec/dhd 源码（`projects/Amlogic-ce/devices/Amlogic-ng/patches/linux` 仅 7 个补丁），不盲改内核。

### 3.3 应用侧修复

1. **补丁 128 `kodi-128-r249-fix-cache-state-churn.patch`**：`VideoPlayer.cpp` 非实时 DONE 分支在 `(audio<=20 || video<=5)` 之外增加 `m_VideoPlayerAudio->AcceptsData() && m_VideoPlayerVideo->AcceptsData()`，队列已满时不再进 FULL；与实时分支已有守卫一致。FULL→INIT→PLAY→DONE 死循环最多只剩一次，主线程不再 40ms 级空转/刷日志。
2. **删除补丁 125/127 恢复单 Worker**：`video parallel prefetch active conns=4 chunk=4MB window=48MB` 在 beta96 出现 5 组，每组 140–285ms 内 4 路 `HTTP 403 (permanent)`，`summary prefetch_ok=0 prefetch_fail=3`，随后 `video parallel prefetch degraded (chunk failures); fallback to single Worker` 与 `prefetch wait timeout and direct fetch failed block=2/95`。115CDN 对同签名 URL 并发 Range 返回 403，R247/R248 并行预取在真机从未成功，只在每次起播增加 4 路 403 与降级延迟。已物理删除两个补丁，并清理 `tools/fastvfs-harness` 的 `large.iso`/`large.mkv`/`/stats`/`max_active_large` 与 `compile_check_all.sh` 引用，FastVFS 回到 R211 单 Worker 路径（首块直取 + 顺序 Worker + 403 刷新重试）。

## 4. 海报墙返回主界面卡顿

- beta96 日志：21:18:36.656 Back → `PreviousWindow: Deactivate` → 21:18:36.846 `Window Deinit(MyVideoNav)`（190ms）→ 36.858 Init Home；21:25:56.845 Back → 57.042 Deinit（197ms）→ 57.054 Init Home。
- 根因：`packages/mediacenter/kodi-theme-bluray/files/1080p/MyVideoNav.xml` 第 10 行 `<include>AnimWindowSlide</include>`；`Includes.xml` 定义 `AnimWindowSlide` 的 WindowClose 为 180ms fade，Kodi 等待动画完成才 Deinit。
- 修复（rc173）：`AnimWindowSlide` 增加 `<param name="out">180</param>`，WindowClose 使用 `time="$PARAM[out]"`；`MyVideoNav.xml` 改为 `<include content="AnimWindowSlide"><param name="out" value="0"/></include>`。进入动画保持原 280ms 推入 + 240ms 淡入；其他引用默认 180ms 不变。

## 5. 其他反馈与日志项

- **点剧库进插件页**：beta96 21:25:54.237 Home Select → `Window Init(MyVideoNav)` 24ms → `GetDirectory(videodb://tvshows/titles/)`；21:25:58.057 再次点击同样正常；21:29:20–28 列表快速点开《除恶》S01E01~E07 每项仅读 1 块 256KB（约 1.9s）后 Close。R248 rc172 修复有效。
- **FastVFS 日志文案**：MKV 播放日志出现 `FastVFS: ISO direct-range mode active`，但同一对象 `opened ... iso=0`、`Media type from URL ext=mkv, is_video=1, is_iso=0`；源码 `iso_direct_mode` 判定依赖 `m_is_iso`，静态源码与运行镜像在此处不一致（疑 WB 构建树/补丁叠加与仓库基线差异），R249 已删除 125/127 并恢复单 Worker 基线，要求 WB 重新干净解包构建后核对日志；行为上首块直取与顺序 Worker 均正常，不影响播放正确性。
- **selftest FAIL=2**：`soft lockup` 与 `kodi.old/kodi decoder timeout`（R230 已排除停播 2 秒内误报，本次 21:28:33 距 21:29:12 停播 39 秒，属真实超时）。保留真实告警，不掩盖；待内核/驱动修复后应归零。
- **ActiveAE / Emby WS / CEC**：停播后 `ActiveAE::InitSink` 失败自动重开、Emby WS `curl 56` 在停止播放之后、`cec: TX FAIL_OTHER(timeout)` 约每 2s 既有噪声，均非播放卡主因，本轮不改行为。

## 6. 版本、门禁与交付

- `DUNE_RELEASE_TAG="1.0.1R1beta97"`；皮肤 rc172→rc173；TinyPPI 2.13.0（补丁 0001 更新，0002 不变）；FilteredMovies 1.6.8、dune-control 1.0.16、dune-features 1.0.12、selftest v6.4 不变。
- 内置 Kodi 补丁：删除 125/127，新增 128；总数 27（101.50 + 102~124 + 126 + 128 共 26 个编号补丁 + dovi 兼容 1 个）。`compile_check_all.sh` 27 补丁序列；`smoke-test-dune` R247/R248 旧门禁替换为 R249 门禁（含反向断言 125/127 不存在）；FastVFS harness 移除并行预取用例与死代码。
- 详见 `docs/wb-followup-R249.md`、`docs/fix/R249_checks_push_log.md`、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta97`。
