# beta97 / R249 WB 构建交接与真机验收单

对应版本：`1.0.1R1beta97`（`projects/Amlogic-ce/devices/Amlogic-ng/options`）。
日志输入：`dune-logs-v6.4-20261225_212949.tar.gz`（beta96）。详细分析见 `docs/fix/R249_log_review_fix.md`。

## 1. 本轮改动（必须全部进入镜像）

| 组件 | 改动 | 文件 |
|---|---|---|
| TinyPPI 2.13.0 | 补丁 0001 增加 Kodi 21.3 原生 DV/HDR 标签回退（`_NATIVE_LABELS` 34 项、`_read_native_labels`、`_apply_native_kodi21`、缓存键 native，每次快照按缺补缺，不依赖 raw `dovi.rpu` 是否存在或可解析），0002 不变 | `projects/Amlogic-ce/packages/mediacenter/kodi-addon-tinyppi/patches/0001-dune-coreelec21-ng-rebase.patch` |
| Kodi 补丁 | 删除补丁 125（R247）与补丁 127（R248）；新增补丁 128 `kodi-128-r249-fix-cache-state-churn.patch`（`VideoPlayer.cpp` DONE 非实时分支 SetCaching(FULL) 增加音/视频队列 `AcceptsData()` 守卫）；补丁 126 保留 | `projects/Amlogic-ce/packages/mediacenter/kodi/patches/` |
| 皮肤 | `2.0.0~rc173`：`AnimWindowSlide` 增加 `out` 参数；`MyVideoNav.xml` 调用 `out=0` 去除返回 180ms 淡出等待 | `packages/mediacenter/kodi-theme-bluray/` |
| 门禁/工具 | `compile_check_all.sh` 27 补丁序列（P_R249）；`smoke-test-dune` R249 门禁（旧 R247/R248 块替换为 R249 正向断言 + 125/127 反向断言）；FastVFS harness 删除 `large.iso`/`large.mkv`/`/stats` 与并行预取断言；README/发布说明/文档更新 | `tools/emby-r146/compile_check_all.sh`、`scripts/smoke-test-dune`、`tools/fastvfs-harness/`、`README.md` |

不变：FilteredMovies 1.6.8 + 0010、dune-control 1.0.16、dune-features 1.0.12、dune-selftest v6.4。

## 2. 构建要求

1. **干净解包**：删除旧 Kodi 解压目录与 `image/.stamps/kodi`（补丁 125/127 已物理删除，旧构建树可能残留并行预取代码——beta96 日志出现 MKV 却走 ISO direct-range 文案，且 4 路 Range 403 证明旧并行代码在镜像内，必须从干净基线重来）。
2. 内置 Kodi 补丁按 `101.50 → 102 → … → 124 → 126 → 128 → dovi-cmv40-compat` 共 27 个零 fuzz 应用；补丁 128 仅改 `xbmc/cores/VideoPlayer/VideoPlayer.cpp`，位于 103/110 之后应用（已在 103+110 后的 21.3 源码上验证 `git apply`/`patch` 零 fuzz）。
3. **TinyPPI**：删除旧 `kodi-addon-tinyppi` 解包/构建 stamp，在新鲜 2.13.0 源码上依次应用 0001、0002，确认 `resources/lib/info/dvinfo.py` 含 `_apply_native_kodi21` 且无 `_sidedata_has_rpu`（无条件读取 `_read_native_labels()`）；核对 `script.module.sidedata` 1.6.0 的 `lib/sidedata/native_libs/aarch64/libdovi.so` 在镜像并可被 `ctypes.CDLL` 加载；构建产物 `/usr/share/kodi/addons/script.tinyppi/resources/lib/info/dvinfo.py` 同步更新。
4. **皮肤**：重打 `skin.bluray 2.0.0~rc173` 包，确认 `1080p/Includes.xml` 含 `<param name="out">180</param>`、`1080p/MyVideoNav.xml` 含 `<param name="out" value="0"/>`。
5. 执行 `tools/emby-r146/compile_check_all.sh`（期望 27 补丁全量 OK、0 `.rej/.orig`），回填真实交叉编译日志与产物 SHA256；本地开发机无基线 tar/compile_commands 时该脚本按设计 SKIP，不能当通过。
6. 构建后跑 `scripts/ci-local.sh`、`scripts/smoke-test-dune`、TinyPPI `compileall` + 皮肤 XML 良构/`verify-kdk --strict`。

## 3. 内核 / 驱动侧待排查（本仓库无源码，需 WB 处理）

beta96 dmesg 明确记录 CPU1 软中断卡死，与播放卡顿起点重合，应用补丁无法根治：

- `[663.136745@1] IRQRatio___ERR.irq:6 ratio:25` 起持续打印 `t_isr:254 t_total:1000 cnt:1152078 meson_timer_interrupt t:208`。
- `[682.122666@1] rcu_preempt self-detected stall on CPU 1`、`[682.530670@0] rcu_sched stall on CPU1`。
- `[708.150669@1] NMI watchdog: BUG: soft lockup - CPU#1 stuck for 22s! [swapper/1:0]`，`PC is at __do_softirq+0xc0/0x41c`；`[705.080745@0] audio_ddr_mngr frddr stop`、`[711.268145@1] vfm_map_store:add dvblpath dvbldec amlvideo ppmgr deinterlace amvideo` 后恢复。
- 同期 `CAMLCodec::GetPicture: decoder timeout - elf:[5028ms]` → `CAMLCodec::Reset #1`，视频线程 45 秒无日志（疑 `codec_reset` ioctl/内核解码器未返回）。

请 WB 在 `linux-amlogic` 内核/驱动树中核对：
1. `meson_timer_interrupt` / IRQ 6 计数与 IRQRatio 告警来源，确认 CPU1 是否在 vdec（`amlvideo2`/`dvblpath`）或 dhd WiFi RX 软中断中长时间不退出；核查 `__do_softirq` 长耗时路径、softirq 是否被下半部滥用、是否存在 `local_bh_disable` 过长或中断风暴。
2. `codec_reset` / `CAMLCodec::Reset` 对应 amlvideo/vdec ioctl 在解码异常/流关闭时是否可能永久等待；是否存在 4.9 内核已知的 DV P5（ST-SL→SDR）解码/切模式重置竞态。
3. dhd `18.35.387.23.311` 的 `Do not send DS-ACK`、低吞吐与软中断关系；必要时对比其他固件版本 dhd/vdec 补丁。
4. 若修复内核问题，复测 4K DV P5 MKV 连续播放 ≥10 分钟，确认无 `soft lockup`/`RCU stall`/`IRQRatio`、无 `decoder timeout`，`dune-selftest v6.4` FAIL 归零。

## 4. 真机验收矩阵（beta97）

| # | 场景 | 通过标准 |
|---|---|---|
| 1 | 播放 4K Dolby Vision Profile 5 MKV，打开 TinyPPI「播放器处理信息」 | CM 版本显示 `CMv4.0`（或片源实际版本）不再“不适用”；结构 ST-SL、版本 1.0、配置文件 5.0；L1 Lum `0 | 1001 | 32` 附近非全 0、L1 PQ 非 `010`、L5 有效区域非 `010`；L6 有实际 MaxCLL/FALL；HDR10 MDL/CLL/FALL 若片源无静态 HDR10 SEI 可为 0/不适用但不再全部错位为 `010` |
| 2 | 播放带静态 HDR10 元数据的 HDR10 片源 | HDR10 MDL、MaxCLL/FALL 正常显示实际 cd/m² 数值；TinyPPI 各项与播放器信息一致 |
| 3 | 播放 4K MKV/ISO（>=64MB）起播 | kodi.log 无 `video parallel prefetch active`、无 4 路 `HTTP 403 (permanent)`；FastVFS 日志为单 Worker 顺序读；起播正常 |
| 4 | 模拟/遇到卡顿（或长时间暂停后恢复） | kodi.log 不再出现 40ms 级 `SetCaching 1→2→3→0` 高频循环（单次状态切换正常） |
| 5 | 进入海报墙按遥控器返回主界面 | 即时返回，不再有约 190~200ms 卡顿；kodi.log `Window Deinit(MyVideoNav)` 到 Init(Home) 间隔明显缩短 |
| 6 | 点底部「剧库」 | 仍进入剧集分类/原生剧集库，不进插件管理页 |
| 7 | WiFi 5G 播放连续剧 ≥10 分钟 | 无卡顿/无 soft lockup/无 decoder timeout；若仍卡，收集新日志并附 `dmesg` 给内核排查 |

## 5. 回执要求

请在 `docs/fix/BETA97_WB_BUILD_RECEIPT.md` 回填：27 补丁零 fuzz 应用输出、`compile_check_all.sh` 结果、构建耗时、镜像与各组件 SHA256、TinyPPI 产物 `dvinfo.py` 含回退函数的 grep 证据、真机验收矩阵 1–7 结果与新日志包名。
