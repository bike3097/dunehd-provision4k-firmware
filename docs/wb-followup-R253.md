# R253 / beta100 WB 构建与真机验收交接单

日期：2026-12-26
基线：`beta99`（源码已推 R252，未构建）→ 本轮 `1.0.1R1beta100`（合并 beta98/R251 + beta99/R252 + beta100/R253 一起构建）
仓库：`/home/user/Doubao/chats/38459604496519170/beta23-src`，分支 `coreelec-21-cpm`

## 一、本轮改动（源码已提交，待构建）

1. **Kodi 补丁 131** `kodi-131-r253-player-hotpath-audit.patch`（第 30 个内置补丁，位于补丁 130 之后）：
   - `FastVFSCompat.cpp`：`FastVFSLog` 增加 `IsLoggingUp()/IsLogLevelLogged()` 早退，512 字节栈缓冲单次格式化；补充 `X-Emby-Token`/`X-MediaBrowser-Token` 脱敏；退出阶段不再访问已销毁日志对象。
   - `CurlBuffer.cpp`：删除 `Read() requested`、`LRU hit Block#`、`Seek() requested`、`RingBuffer -> LRU` 每读/每块/每次 seek DEBUG 刷屏；保留 INFO 首次命中/填充/worker/reset/告警与 close summary。
   - `FastCurlFile.cpp`：`DeferredSessions` 持有 `unique_ptr<CCurlBuffer>`，驱逐/同 key 替换/过期清理/析构全部在释放 `m_mutex` 后 Close/join Worker；`CFastCurlFile::Stat` 增加 `m_url == url.Get()` 校验。
   - `ActiveAreaDetector.cpp/.h`：`SetManualAspect` 解析一次存入 `m_manualAspectX1000` 原子变量，`TryGetActiveArea()` 每帧不再锁 `m_mutex`；稳定且 L5 可用时跳过周期性后台文件扫描（保留 L5 transition/overlay 唤醒）。
   - `VideoPlayer.cpp`：`IsWaitingForVideoDrainAtEof()` 的 5 秒 watchdog（超时日志沿用 `EOF render-drain wait exceeded`）同时覆盖 `waitingForRender` 与 decoder-only `waitingForVideoEof`。
2. **30 补丁口径**：`compile_check_all.sh` 加入 `P_R253` 并更新“三十个内置补丁/三十补丁全量编译检查”；`smoke-test-dune`、`tools/kodi-r243/test_volume_curve.py`、README、版本说明同步。
3. **FastVFS harness**：`build_and_run_builtin.sh` 改为顺序叠加 P_R222/P_R237/P_R238/P_R253，新增 `builtin/ServiceBroker.h` stub 与 `log.h::IsLogLevelLogged`，保证提取的内置源码与最终补丁树一致。
4. 版本 `1.0.1R1beta100`、`release-notes-1.0.1R1beta100`、README、R253 报告；皮肤/插件/selftest 未动。

## 二、WB 构建机必须执行

1. `git fetch && git reset --hard origin/coreelec-21-cpm`，确认 HEAD 为 R253 提交、工作树干净；确认 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/` 共 30 个 `.patch`。
2. 干净解包构建 beta100（本版累计包含 R251 FEL EOF/WiFi 治理、R252 截屏 AT_END、R253 播放热路径）：
   - `bash tools/emby-r146/compile_check_all.sh`：必须真实通过，输出“三十个内置补丁”“三十补丁全量编译检查”，30 个补丁零 fuzz、0 `.rej/.orig`，46+/46 编译项包含 `FastVFSCompat.cpp`、`CurlBuffer.cpp`、`FastCurlFile.cpp`、`ActiveAreaDetector.cpp`、`VideoPlayer.cpp`（不得 SKIP）；
   - `bash tools/fastvfs-harness/build_and_run_builtin.sh`：libcurl >=7.83 环境运行完整原生层测试（DeferredSessions 复用/过期/Range 校验/403 刷新），期望全部 PASS；
   - 全量镜像 tar + img.gz、SHA256、站点同步与回执 `docs/fix/BETA100_WB_BUILD_RECEIPT.md`；
   - lint、smoke、kdk、skin clean/audit/button 全部复跑。
3. 若固件包缓存未刷新，强制重打 `kodi` 包；无需改内核/DTB。

## 三、镜像静态验收

- 镜像/Kodi 源码确认 `FastVFSLog` 含 `IsLoggingUp()`/`IsLogLevelLogged`、`char stack_buf[512]`，补丁 131 已应用且源码不再含 `FastVFS: Read() requested`、`FastVFS: LRU hit Block#`、`FastVFS: Seek() requested` 日志调用；
- 确认 `DeferredSessions` 已无持锁 `buffer->Close()`；`ActiveAreaDetector` 存在 `m_manualAspectX1000`；`IsWaitingForVideoDrainAtEof` 含 `waitingForDrain` 5 秒 watchdog；
- 确认 `options` 为 `1.0.1R1beta100`，补丁目录 30 个文件，`compile_check_all.sh` P_R253 在 P_R252 之后。

## 四、真机验收（刷 beta100 后）

1. **播放日志量与降噪**：打开 Kodi debug，连续播放 4K/SDR MKV 与蓝光 ISO 各 1 段（每段 >=10 分钟），导出 `dune-logs`：
   - `kodi.log` 中不得再出现 `FastVFS: Read() requested`、`FastVFS: LRU hit Block#`、`FastVFS: Seek() requested`、`FastVFS: RingBuffer -> LRU`；
   - 同片源同播放时长下日志行数应较 beta96（约 4.46 万行/12 分钟）明显下降；保留 `FastVFS: opened size=`、`LRU first hit/fill`、`summary reads=` 正常级别日志；
   - 正常播放无新增 `FastVFSLog` 格式化异常/崩溃，退出 Kodi 时无崩溃（`IsLoggingUp` 静态析构路径）。
2. **延迟关闭与切换影片**：连续在剧集/MKV/ISO 之间快速切换 10 次、播完退出再重开同片 5 次，界面不得出现 10~15 秒级卡顿；日志中同 URL 1.5 秒内重开仍出现 `session reused`，过期回收正常。
3. **关闭 debug 日志播放**：关闭 Kodi debug 日志，播放 4K 高码率 MKV/ISO 30 分钟，CPU 占用/掉帧应不高于 beta99（本机无法测，需真机日志/PPI 对比）；确认正常播放不受影响。
4. **黑边检测**：播放 4K DV（L5 可用）片源与 SDR 片源各 1 段：
   - L5 稳定后不再出现周期性 `ActiveAreaScan periodic=true`（仅首次/切换/overlay 事件）；黑边显示与原行为一致；
   - 手动设置 PGS 画面比例（设置页切换 16:9/2.35:1/auto）后黑边比例立即生效，切回 auto 恢复自动检测；连续播放无崩溃。
5. **片尾退出**：播放双轨 DV FEL ISO、普通 MKV 到片尾，记录从结束到回主界面耗时；不得出现 `EOF render-drain wait begins` 无限重复；如超时只应出现单条 `EOF render-drain wait exceeded` 并在约 5 秒内退出。
6. **截屏/WiFi 回归**：按 beta99 `docs/wb-followup-R252.md` 第四节完成 4K DV/HDR10 播放/暂停/OSD/主界面截屏验收，应为 `at_end=1/0` 成功且无花屏；按 `docs/wb-followup-R251.md` 复测 WiFi 长播与 SSH 稳定。
7. 真机运行 `dune-selftest` 无新增 FAIL；导出 `dune-logs` 并附带上述日志/截图。

判据：第 1–5 项全部符合；若 `FastVFSLog` 早退影响日志可见性（例如首次命中/错误行缺失），请回传对应片段与 `kodi.log`，WB 按补丁 131 单点回滚或调高日志点。

## 五、回滚与风险

- 补丁 131 不改配置/皮肤/数据库，可单点删除补丁 131 并恢复 29 补丁口径回退到 beta99 源码；回滚无迁移。
- 风险点：`FastVFSLog` 在日志未初始化/DestroyLogging 后直接丢弃日志，属预期；`DeferredSessions` 锁外关闭期间若析构与 CleanupLoop 并发已通过局部容器与 join 顺序隔离，需 WB 在编译与单测中确认无 data race；`IsWaitingForVideoDrainAtEof` 扩展 watchdog 后若片尾正常 drain 超过 5 秒会提前退出（与 R251 对 render drain 的 5 秒上限一致），真机若出现提前截断请回传片源与日志。
- beta98/R251、beta99/R252 尚未构建，本版 beta100 一起进入镜像；真机验收按本单 + R251/R252 交接单合并执行。