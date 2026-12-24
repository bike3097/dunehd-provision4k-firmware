# R237：双轨杜比视界蓝光 ISO（STRM 302）花屏/卡顿修复与日志噪声清理（beta92）

## 背景与真机现象

用户反馈 beta91 真机播放 ISO 格式的 STRM 302 片源“依旧花屏、播放卡”，截图 1920×1080 为全屏雪花噪点 + 左侧绿色竖条，OSD 停在 00:00。SSH 已登录 CoreELEC（192.168.1.13），拉取 `kodi.log`（45,382 行，18:44–19:04）、`dune-control.log`（182 行）与 `dmesg` 全量分析。

## 日志分类（17 ERROR + 7 WARNING，无遗漏类别）

| 类别 | 数量 | 位置/片源 | 结论与处置 |
|---|---|---|---|
| `CAMLCodec::GetPicture decoder timeout - elf:[5001~5079ms]` | 11 | 16193（FEL RPU_EL 测试 ISO）、15054、15085 贼巢2、15085 贼巢，全部 4K UHD DV Profile 7 双轨蓝光 ISO | **根因已修复（补丁 121）** |
| `FastVFS: Stat HTTP Error 28`（Operation too slow / Broken pipe）+ `open failed` WARNING + `CEmbyFile failed` + `InputStream Error opening` | 各 3 条 | 18:54:47 并发缩略图探测 16190/16191/16192 | **已修复（补丁 121：HEAD 超时回退 GET 0-1）**；原依赖 Kodi 重试 PlaybackInfo 才成功 |
| `CreateLoader - unsupported protocol(video@emby)` + `CTexture Load failed` | 各 3 条 | 16190/16191/16192 内嵌封面探测到 EOF | **已修复（补丁 121：静默忽略 emby 伪协议）**，与点播解码无关 |
| `OutputPicture - timeout waiting for buffer` | 1 | 18:51:22.395，15054 ISO 播放中切字幕触发 seek（Reset #2 ok_total=1056） | **观察项**：解码恢复后真机复核，暂不放松解码超时 |
| `dune-control.log` | 0 ERROR/WARN | 182 行仅 VXP/AIPQ 菜单切换与档位应用 | 正常 |
| `dmesg` | — | HEVC-stbuf / DOLBY vout_notify 正常；WiFi dhd 初始化失败 | 设备无对应 WiFi 驱动，与播放无关 |

正常对照：同为 DV Profile 7（含 EL type 1/2）的 MKV（16188 FEL RPU_EL 测试.mkv、16194、14830）及 18:55 后多集 MKV 播放正常、无 decoder timeout。

## 根因链（Kodi 源码 + 日志双重确认）

1. `DVDDemuxFFmpeg::AddStream` 识别 EL PID 0x1015，设置 `m_dv_dual_stream=true`，把 BL 标记 `hdr_type=DOLBYVISION / is_dual_track=true`，丢弃 EL stream；日志 `DV dependency-layer EL (stream 1, PID 0x1015), combining BL 0 + EL`。
2. ISO 的 `hints.extradata` 来自 FFmpeg MPEG-TS/Bluray BL 流，为 Annex-B 参数集（日志 `extra_size:176/114/115/722`，起始 `00 00 00 01`）。
3. `CBitstreamConverter::Open(true)` 的 HEVC `m_to_annexb` 分支只用 `in_extradata[0] || in_extradata[1] || in_extradata[2] > 1` 判 hvcC；Annex-B 头 `00 00 00 01` / `00 00 01` 全不满足，打印 `Invalid hvcC` 并返回 false，`m_extraData` 为空。
4. 日志铁证：每个 ISO 打开前 `DVDVideoCodecAmlogic::Open - codec 173 profile:2 extra_size:176` 紧接 `CBitstreamConverter::Open(bool): Invalid hvcC`，随后 `CAMLCodec::OpenDecoder ... hints.extrasize(0)`。
5. `CDVDVideoCodecAmlogic::Decode` 调 `DualLayerConvert` 按 PTS 配对 BL/EL 包；`CBitstreamConverter::Convert(BL,EL,pts)` 在 `!m_convert_bitstream` 路径用 `AnnexbToLenPrefixed()` 输出 4 字节长度前缀帧、EL 打包为 `HEVC_NAL_UNSPEC63`。因 extradata 为空，`CAMLCodec::OpenDecoder`/`pre_header_feeding`/`hevc_write_header` 未向解码器写 VPS/SPS/PPS，Amlogic FEL 解码器收到无参数集头的长度前缀帧后无输出，每 5 秒 decoder timeout 并 Reset，画面停在雪花/未初始化缓冲。
6. MKV 正常的原因：hvcC extradata 进入 `BitstreamConvertInitHEVC` 提取出 Annex-B VPS/SPS/PPS（日志 MKV `hints.extrasize(89)`），解码器有头可解。

## 修复内容（补丁 121）

新增 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-121-r237-dt-dl-annexb-extradata.patch`（修改 3 个文件，+77 行，不改动既有补丁 hunk）：

1. `xbmc/utils/BitstreamConverter.cpp`
   - 新增 `ExtractAnnexBHevcHeaders()`：识别 `00 00 01` / `00 00 00 01` 起始码，遍历 NAL，仅提取 HEVC VPS(32)/SPS(33)/PPS(34)，统一重写为 4 字节起始码，去掉尾部零填充与 SEI 等非参数集 NAL。
   - `Open(bool)` HEVC `m_to_annexb` 分支先判 Annex-B：提取成功将干净参数集头写入 `m_extraData`，返回 true 且保持 `m_convert_bitstream=false`；提取为空则整段透传原始 Annex-B extradata。不再落入 `Invalid hvcC`。
   - 结果：`GetExtraSize()>0` 回写 `m_hints.extradata`，`hevc_write_header` 先写 Annex-B VPS/SPS/PPS，与 MKV 正常路径一致；`m_nalLengthSize` 保持 0，`AMLLatchHevcDoviRpu/Sei` 走已支持的 Annex-B 扫描分支。
2. `xbmc/filesystem/StreamFast/CurlBuffer.cpp`（FastVFS Stat）
   - HEAD 探测 `res == CURLE_OPERATION_TIMEDOUT` 且非敏感文件时 `need_fallback=true`，走既有 GET `Range: 0-1` 探测（12s 读超时）。避免并发缩略图探测 115 302 低速超时时直接 `open failed`。
3. `xbmc/filesystem/FileFactory.cpp`
   - 缩略图线程对 `emby://` 片源做内嵌封面探测生成的 `video@emby://` / `music@emby://` 伪协议（emby VFS 无对应加载器）静默返回 `nullptr`，消除 WARNING 噪声。

## 验证（当前离线环境）

- 干净基线重建 `e0614d7a6713369bbcfe42152223f1cdaec3dbf1 + 101.50→102→…→120` 后，新补丁 `patch -p1 --fuzz=0 --batch` dry-run 成功：3 个文件全部干净匹配，0 offset / 0 fuzz。
- 独立 g++ 编译验证 `ExtractAnnexBHevcHeaders`：混合 4/3 字节起始码 + SEI 干扰 + 尾零 → 仅输出 VPS/SPS/PPS（21 字节）；仅 3 字节起始码无 VPS → 输出 SPS+PPS（14 字节）；无起始码输入返回 false。
- 日志 17 ERROR + 7 WARNING 全部有归属：补丁 121 覆盖 11 条 decoder timeout + 9 条 FastVFS/Emby 并发打开错误 + 3 条伪协议 WARNING；1 条 OutputPicture timeout 列为真机观察项。
- 未改皮肤、TinyPPI、dune-control、内核/DTB；`dune-features 1.0.10`、`dune-selftest v6.2`、`skin.bluray 2.0.0~rc169` 保持。
- 连续两轮本地门禁（环境：无 `sources/kodi` 基线 tar、无 `compile_commands.json` 构建树、无 aarch64 交叉工具链 PATH）：
  - `scripts/smoke-test-dune`：两轮均 `PASS=343 FAIL=0 SKIP=113`（新增 R237 门禁 1 项；SKIP 为无镜像产物的既有镜像级判据）。
  - `scripts/lint.sh -v`：两轮均 `FAIL=0 SKIP=1`（Python 48、Shell、C cppcheck/clang-tidy/host ASan+UBSan 8 组全过；SKIP=1 仅 aarch64 交叉 ASan 工具链未安装）。
  - `cppcheck 2.13.0 --enable=warning,performance,portability --inconclusive` 专项检查补丁 121 的 3 个源文件：自研改动 0 告警；输出仅 Kodi 既有 `HDR10PlusConvert.h` 第三方/上游 `uninitMemberVar`。
  - 干净基线 + 101.50–120 重建树连续两次 `patch -p1 --fuzz=0 --batch` 应用补丁 121 成功，0 `.rej/.orig`。
  - `compile_check_all.sh` 已纳入 `P_R237`（22 补丁），本机缺 tar/构建目录按设计 SKIP exit 3，真实交叉编译由 WB 执行。

## 覆盖边界与真机验收

- 本机无 `sources/kodi` 权威 tar 与 `compile_commands.json` 构建目录，未执行真实 aarch64 交叉编译与镜像构建；`compile_check_all.sh` 已更新为 22 补丁（SKIP exit 3 until WB full tree）。
- 需 WB 删除旧 Kodi 解压目录与 `image/.stamps/kodi` 后重新 release；真机复测 16193/15054/15085 贼巢两片：画面正常、无 decoder timeout、日志无 `Invalid hvcC`、`hints.extrasize` 非 0；并复核并发缩略图扫描无 `Stat HTTP Error 28`/`open failed`/`video@emby` 警告、切字幕 seek 后无 `OutputPicture timeout`。
