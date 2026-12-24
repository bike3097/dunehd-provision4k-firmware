# R238：双轨杜比视界蓝光 ISO 花屏/卡死根因修复、OSD TinyPPI 行透明与秒级时间码（beta93）

## 1. 真机回传与问题分类

回传日志包：`dune-logs-v6.2-20261224_203852.tar.gz`（beta92 / 1.0.1R1beta92，皮肤 rc169）。
用户反馈：与上一轮一样，卡、花屏，TinyPPI 透明，皮肤需要修改，播放时间秒显示；另自检 FAIL=2。

- kodi.log（新启动）：40 条 ERROR、0 条 WARNING；另有 326 行 `FastVFS: Read deadlock prevention - dropping 2097152 bytes` DEBUG 日志（顺序播放每跨一个 2MB LRU 块触发一次，属正常 lazy prune，不是真死锁，但属于未收口的日志噪声，本轮一并处理）。
  - 4 条 `CAMLCodec::GetPicture ... decoder timeout - elf:[5001ms]`：出现在 16193 双层杜比视界 FEL 测试 ISO、15085 贼巢 ISO 播放中；
  - 36 条 `[h264] non-existing PPS 0 referenced / no frame!`：20:34:01 打开带菜单 ISO（夺命…）时 FFmpeg 从 837MB 中段探测 H.264 流的一次性 50ms 突发，随后正常起播，无伴随卡顿（非主片 HEVC/DV 链路，属探测噪声）；
  - 0 条 `Invalid hvcC`、0 条 `Stat HTTP Error 28`、0 条 `video@emby`（R237 补丁 121 已生效）。
  - 播放期间 TinyPPI 8099 `GET /api/state` 每约 1.5 秒一条 debug，刷约 2000 行。
- 关键解码日志（16193 FEL ISO）：
  - `Annex-B extradata kept for dual-layer (176 bytes)`、`hints.extrasize(176)`、`DOVI version 1.0 profile 7 el type 1`、`OpenDecoder READY`；
  - 首帧 `AddData ... sz:16713(16832) dts:0.000 pts:0.000`；
  - 输出图片 pts 仅 0.000 / 0.167 / 0.375 / 0.792 / 1.001，随后跳到 56.431、70.654，缓冲区满后 `skip add data`，每 5 秒 timeout；实屏截图仍是全屏灰白雪花噪点 + 左侧绿蓝竖条。
- 对照单轨 MKV（16194 双层试机片）同片源首帧与 ISO 转换输出逐 NAL 对齐，MKV 正常出帧无 timeout。
- 自检 v6.2 FAIL=2：验收4 decoder timeout 15 行（kodi.log 4 + kodi.old.log 11，后者为 beta91 遗留）；R232 默认 sources.xml 缺 programs files games。

## 2. 根因

### 2.1 ISO 花屏/卡死：DualLayerConvert 按 PTS 配对，EL PTS 存在 B 帧重排偏移

对测试 ISO `BDMV/STREAM/00000.m2ts` 前 30 个视频包实测：

| 解码序号 | BL DTS | BL PTS | EL DTS | EL PTS |
|---|---|---|---|---|
| 0 | 599.9583 | 600.0000 | 599.9583 | 600.0000 |
| 1 | 600.0000 | 600.0417 | 600.0000 | 600.1251 |
| 2 | 600.0417 | 600.0834 | 600.0417 | 600.0417 |
| 3 | 600.0834 | 600.1251 | 600.0834 | 600.0834 |

- BL/EL 的 **DTS 按解码顺序严格一一对应**；EL 的 **PTS 存在 1~2 帧重排偏移**（最高 83.4ms）。
- 原 `CDVDVideoCodecAmlogic::DualLayerConvert` 以半帧（20.9ms）PTS 容差查找配对包：
  - 第 0 帧 BL0/EL0 PTS 均为 0 配对正确；
  - 第 1 帧后 BL1(600.0417) 与 EL1(600.1251) 差 83.4ms 无法配对；EL2(600.0417) 到达时反而与 BL1 差 0 配对成功——从此 **BL[k] 持续与 EL[k+1] 错位合并**；
  - 硬件 DV 解码器收到不同 POC 的 BL/EL 残留层，输出雪花噪点并最终每 5 秒 timeout。
- 同时原实现把“第二个到达包的 PTS”（常为 EL 的偏移 PTS）写入 `Convert(..., pts)`、`CAMLCodec::AddData` 和元数据提交，时间轴也错；`m_last_added=false` 重试时未恢复上一帧时间戳。
- 同片源 MKV 已由封装端把 EL 合并为 type63、RPU 合并为 type62，不经过双轨配对，故正常。

### 2.2 TinyPPI 行透明 / 皮肤修改：grouplist 缺 itemgap 使用默认 5px 行距

- VideoOSD 的「更多」`grouplist id=70103` 与画质子列表 `70105` 未写 `<itemgap>`；Kodi `CGUIControlFactory` 默认 `buttonGap=5`。
- 9 行（含 TinyPPI）+ 8 个 5px 间隙 = 48 + 9×46 + 40 = 502px，超出 462px 玻璃底板 40px；第 9 行 TinyPPI 落到面板外、背景透明且被裁切。画质子列表 3 行同样溢出 10px。
- 16193 实屏截图（1920×1080）可见「更多」面板底部与 TinyPPI 行错位，符合该计算。

### 2.3 时间码：默认 mm:ss 灰字无底片

- OSD `$INFO[Player.Time]` / `$INFO[Player.Duration]` 对 2 分 28 秒片源显示 00:00 / 02:28，使用 `ThemeSecondaryVar` 灰字且无底片，在亮画面/花屏上难辨认，未明示到秒。

### 2.4 自检 FAIL2：项目包 sources.xml 缺空标签

- `packages/mediacenter/kodi/config/sources.xml` 已有 programs/files/games 空标签；
- 构建实际使用 `projects/Amlogic-ce/packages/mediacenter/kodi/config/sources.xml` 作为基础再合并，项目包版本缺这三个空标签，导致 `/usr/share/kodi/config/sources.xml` 缺项、首次启动出现 `CMediaSourceSettings tag missing`。

## 3. 修复

### 3.1 Kodi 补丁 122（`kodi-122-r238-dt-dl-dts-pairing.patch`，5 文件）

- `DVDVideoCodecAmlogic.cpp/.h`：
  - `DualLayerConvert` 改为优先按 **DTS** 配对（容差半帧），无 DTS 或队列积压 >=8 时按最早到达的异层包 FIFO 兜底；不再使用 PTS 配对。
  - 输出时间轴始终取 **BL** 的 PTS/DTS；`outPts/outDts` 贯穿 `Convert`（RPU PTS 注入/DoVi 元数据）、`FrameRateTracking`、`CAMLCodec::AddData`、`m_metadataSequencer.Commit`。
  - `m_last_added=false` 重试时恢复上次转换的 `m_last_pts/m_last_dts` 与缓冲区，不再误用新包时间戳。
  - 日志 `dlpair` 增加 `dtsMissMs`、`fifo` 计数，便于真机核验配对命中。
- `BitstreamConverter.cpp`：
  - `ExtractAnnexBHevcHeaders` 对 VPS/SPS/PPS 按 NAL 内容去重；测试 ISO extradata 从 176 字节（重复两遍）降为单份 88 字节，与正常 MKV 参数集一致。
- `CurlBuffer.cpp/.h`（FastVFS）：把顺序读每跨一个 2MB LRU 块都会触发的正常 lazy prune 日志（旧文案 `Read deadlock prevention`，beta92 日志共 326 行）从逐块 DEBUG 改为 `m_stat_lazy_prune` 计数，并在会话关闭摘要输出 `prune=N`；不再误报死锁、也不再刷日志，原有释放已消费前缀/唤醒 writer 的行为不变。
- 保留补丁 121 全量内容（Annex-B extradata 提取、FastVFS Stat 超时回退、emby 伪协议降噪）。
- FastVFS 内置 harness（`tools/fastvfs-harness/build_and_run_builtin.sh`）提取 101.50+109 后额外叠加补丁 122，覆盖 CurlBuffer 的 prune 计数改动。

### 3.2 皮肤 2.0.0~rc170

- `VideoOSD.xml`：`grouplist 70103` 与 `70105` 增加 `<itemgap>0</itemgap>`；9 行精确占满 48+9×46=462 高，3 行画质精确 48+3×46=186 高，TinyPPI 行回到玻璃底板内不再透明/裁切。
- `VideoOSD.xml`、`DialogSeekBar.xml`、`VideoFullScreen.xml`：播放时间/总时长改用 `hh:mm:ss` 格式（明示到秒）；VideoOSD 时间码增加 `SolidRect` 半透明深色底片（`ThemePanelNoFocusVar`）与 `ThemeBrightVar` 高对比字色。

### 3.3 TinyPPI 0002 补丁（轮询降噪）

- `resources/lib/web/server.py` 的 `log_message` 静默跳过 `GET /api/state` 200 健康轮询；其余请求/错误日志保持不变。

### 3.4 默认 sources.xml

- `projects/Amlogic-ce/packages/mediacenter/kodi/config/sources.xml` 补齐 programs/files/games 空默认标签，与基础包一致，不增加任何默认媒体源。

### 3.5 自检 v6.3 / dune-features 1.0.11

- 新增 20o：核验皮肤 VideoOSD itemgap=0 与 hh:mm:ss 时间码、`kodi.bin` 含 `dtsMissMs` 标记。
- 验收4 decoder timeout 只统计当前 `kodi.log`，`kodi.old.log` 仅在头部固件版本与当前版本一致时纳入，避免升级后旧版历史 timeout 误报。
- R232 默认 sources.xml 检查沿用 20l，现项目包已补齐。

## 4. 验证与复测

- 补丁 122 在 r237 五文件上 `patch -p1 --fuzz=0` 应用成功并逐字节还原。
- 实测 ISO 前 30 包：DTS 一一相等；离线按新规则模拟配对 100% 命中（FIFO=0、dtsMissMs=0），输出 PTS 恒为 BL PTS；首帧转换输出与正常 MKV 逐 NAL 对齐。
- 皮肤 rc170 XML 良构；`verify-skin-clean.py` / `kdk` 结果见下方复测记录。
- TinyPPI 0001/0002 在新鲜 2.13.0 tarball 上连续应用、`compileall` 与窗口 XML 良构通过。
- 本轮补充（FastVFS prune 降噪）：补丁 122 扩展为 5 文件后连续两轮在 r237 备份上零 fuzz 应用逐字节一致；`smoke-test-dune` 两轮均 `PASS=344 FAIL=0 SKIP=113`；`lint.sh` 两轮均 `FAIL=0 SKIP=1`；FastVFS harness 源码树已验证可叠加补丁 122（本机 libcurl 7.81 < 7.83，未运行原生 harness）。
- `scripts/smoke-test-dune`、`scripts/lint.sh -v` 连续两轮结果：
  - smoke-test-dune：见第 5 节实跑记录；
  - lint.sh -v：见第 5 节实跑记录。

## 5. 复测记录（本机实跑，连续两轮结果一致）

| 检查项 | 第 1 轮 | 第 2 轮 | 说明 |
|---|---|---|---|
| `bash scripts/smoke-test-dune` | `PASS=344 FAIL=0 SKIP=113` | `PASS=344 FAIL=0 SKIP=113` | SKIP 为未 WB 构建的镜像级判据；新增 R238 门禁通过 |
| `bash scripts/lint.sh -v` | `FAIL=0 SKIP=1` | `FAIL=0 SKIP=1` | Python 48、Shell、C cppcheck/clang-tidy/ASan+UBSan、kdk 全过；SKIP 仅缺 aarch64 交叉工具链 |
| `python3 scripts/verify-skin-clean.py` | PASS | PASS | include 58、media 150、字符串无死项、版本一致（rc170） |
| `bash scripts/verify-kdk --strict` | errors=0 warnings=0 | errors=0 warnings=0 | kdk 3.4.0 / Kodi omega |
| `skin_audit.py` + `skin_button_contract.py` | 全通过 / PASS 78 | 全通过 / PASS 78 | XML/info/var/include/texture/po/localize/version/focus 全 0 失败 |
| 补丁 122 在 r237 五文件上 `patch -p1 --fuzz=0` | 成功且逐字节一致 | 成功且逐字节一致 | 0 offset，0 .rej/.orig |
| TinyPPI 0001+0002 在新鲜 2.13.0 tarball | 应用 + compileall 通过 | 应用 + compileall + 8 个 XML 良构通过 | `server.py` / `monitor.py` / `settings.xml` 变更生效 |
| selftest mock（20o + 旧版日志隔离） | 20o 两项 PASS；旧版 kodi.old timeout 未计入 | 同左 | mock 根带 rc170 VideoOSD 与 dtsMissMs kodi.bin；验收4 为 PASS |
| cppcheck 修改文件专项 | 新增/修改行 0 告警 | 同左 | 含 CurlBuffer prune 计数改动；仅既有 HDR10PlusConvert/构造函数历史告警，非本轮代码 |
| g++ 抽取真实 `DualLayerConvert` 单测 | 8/8 帧正确配对、badPair=0、fifo=0；无 DTS 3/3 FIFO 通过 | 同左 | 使用实测 EL PTS 乱序模式；-Wall/-Wextra 无本轮代码告警 |

- 离线实测数据（Windows 侧，ffprobe/ffmpeg 对 ISO M2TS 与同源 MKV）：前 30 包 BL/EL DTS 逐个相等；原 PTS 配对从第 1 帧起错位（BL[1]+EL[2]），新 DTS 配对 30/30 正确、输出 PTS 恒为 BL PTS；首帧 Annex-B 合并输出与 MKV 转换结果逐 NAL 对齐，仅差 IDR 尾部补零（并入下一 4 字节 startcode）与两片源 RPU 尾部 23 字节元数据差异。
- 未执行项：真实 aarch64 交叉编译/镜像/真机验收需 WB 构建机执行（本机无基线 tar 与 compile_commands，compile_check_all.sh 按设计 SKIP）；beta93 需刷机后按 `docs/wb-followup-R238.md` 验收。

## 6. 源码审计补充：FastVFS 与硬解链路（R238 补丁 122 内）

本轮单独复核 FastVFS（FastCurlFile + CurlBuffer）与 Amlogic 硬解链路，未发现新的花屏/卡顿根因，但修掉 4 个可触发的边界缺陷（均并入补丁 122，不升版本）：

1. **FastVFS 延迟会话复用停顿 Worker 未唤醒**（`CurlBuffer.cpp::ResetForReuse`）：Worker 停在地塞/EOF 等待时，旧实现只清 `m_has_error/m_is_eof` 不清等待条件；若错误点或旧会话起点在 0，重开同一 URL 后 `Read` 认为 Worker 正在正常下载，可能一直等到 60 秒超时。修复：在锁内记录 `stalled_worker`，清状态后主动触发 `target=0` 的 reset 并唤醒 `m_cv_writer/m_cv_reader`；同时重置 `m_last_lru_block=-1`。
2. **FastVFS 签名 CDN 过期地址缓存不清理**（`CurlBuffer.cpp::DownloadRange`）：`401/403/404/410` 永久失败直接返回但没有 `ClearEffectiveUrl()`，导致后续 `FetchBlockDirect`/尾块预取持续打旧签名地址。修复：非 416 的永久拒绝先清 `m_effective_url`，下一次请求回原始 URL 重新获取 302 签名。
3. **BitstreamConverter 输出缓冲扩容失败状态不一致/缺 padding**（`BitstreamConverter.cpp`）：`BitstreamAllocAndCopy` 与 `AppendHEVCFillerNAL` 在 `EnsureOutputBufferCapacity` 失败时已提前增大 `*poutbuf_size`，会留下越界 size；且输出缓冲未额外分配/清零 `AV_INPUT_BUFFER_PADDING_SIZE`。修复：先校验 32 位/`INT_MAX` 溢出再扩，扩容成功后才更新 size；分配额外 padding 并在每次追加前清零尾部；`AnnexbToLenPrefixed` 增加空指针/非正长度保护；修正 `nal_total` 加法溢出。
4. **硬解缓冲对象成员未初始化**（`DVDVideoCodecAmlogic.h/.cpp`）：`CAMLVideoBuffer` 的 `m_codec/m_omxPts/m_amlDuration/m_bufferIndex` 补构造函数初始化；队列 `queuedPacket.size` 明确取 `packet.iSize`；元数据诊断 `m_lastCommitPts` 改用输出帧 `framePts`（EL 配对帧不记录偏移的 EL PTS）。

**硬解运行态检查（beta92 日志）**：所有测试片均选中 `CDVDVideoCodecAmlogic` 硬解（`am-h265`/`am-h264`，`vcodec_handle` 打开成功）；FEL ISO 识别为 `DOVI version 1.0 profile 7 el type 1`、芯片 `s6 FEL Supporter`、`dovi5` 驱动与 `FEL=yes` 已生效；dmesg 无 vdec/HEVC/DV/显示驱动异常，`vfm_map` 在播放时正确切到 `dvblpath`。4 条 decoder timeout 属补丁 122 修复的 BL/EL 错位配对，不是硬解未启用或内核拒绝。

**验证**：补丁 122 五文件在 r237 备份上 `patch -p1 --fuzz=0` 逐字节一致；FastVFS harness 源码树可叠加补丁 122（本机 libcurl 7.81<7.83 无法跑原生 harness）；`smoke-test-dune`、`lint.sh` 连续两轮均 0 FAIL；`cppcheck` 修改文件无本轮新告警；独立 C++ 用例验证输出容量扩容/padding/溢出拒绝。真实 aarch64 编译与真机硬解仍需 WB 构建 beta93 后确认。
