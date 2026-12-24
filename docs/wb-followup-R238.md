# WB 交接：R238 / beta93（双轨 DV ISO DTS 配对、OSD TinyPPI 行与时间码）

> 2026-12-25 追加：R239 已并入同一待构建 beta93（AI PQ/VXP 开机恢复服务、详情页搜索进入 FilteredMovies 插件），请以 `docs/wb-followup-R239.md` 为准一并验收；下文保留 R238 内容。

## 一、本轮改动清单

1. Kodi 补丁新增 `kodi-122-r238-dt-dl-dts-pairing.patch`（第 22 个，随后 dovi-cmv40 第 23 个）：
   - `DVDVideoCodecAmlogic.cpp/.h`：DualLayerConvert 按 DTS 配对（FIFO 兜底），输出 BL PTS/DTS；重试帧恢复上次时间戳；dlpair 日志增加 dtsMissMs/fifo。
   - `BitstreamConverter.cpp`：Annex-B VPS/SPS/PPS 去重。
2. 皮肤 `2.0.0~rc170`：
   - `VideoOSD.xml` 的 grouplist 70103/70105 补 `itemgap=0`（修复 TinyPPI 行落到 462 高玻璃底板外透明/裁切）；
   - `VideoOSD.xml` / `DialogSeekBar.xml` / `VideoFullScreen.xml` 时间码改 `hh:mm:ss`，OSD 时间码加深色底片与高对比字色。
3. TinyPPI 补丁 `0002-dune-web-dashboard-and-settings.patch`：`web/server.py` 跳过 `GET /api/state` 200 轮询日志。
4. `projects/Amlogic-ce/packages/mediacenter/kodi/config/sources.xml` 补齐 programs/files/games 空标签。
5. `dune-features 1.0.11` / `dune-selftest v6.3`：新增 20o；decoder timeout 只统计当前版本日志。
6. 版本：`DUNE_RELEASE_TAG=1.0.1R1beta93`；release notes `release-notes-1.0.1R1beta93`；README、编译检查脚本与 smoke 门禁同步 23 补丁/beta93/rc170/v6.3/1.0.11。

## 二、WB 构建要求

- 必须删除旧 Kodi 解压目录与 `image/.stamps/kodi` 后重编 `kodi.bin`，确保补丁 122 编入（自检 20o 会检查 `kodi.bin` 含 `dtsMissMs`）。
- 重打包 skin.bluray rc170、dune-features 1.0.11、TinyPPI（0001+0002 重新应用）、默认 `/usr/share/kodi/config/sources.xml`。
- 干净基线补丁顺序：101.50→102→…→121→122→dovi-cmv40，`--fuzz=0` 共 23 个补丁；`tools/emby-r146/compile_check_all.sh` 已加入 `P_R238`。
- 构建机执行 `compile_check_all.sh` 应真实 PASS（本机无基线 tar/compile_commands 为 SKIP，不等于通过）。

## 三、真机验收清单（beta93 刷机后）

1. 播放 `双层杜比视界FEL RPU_EL测试.iso`（16193）与 `贼巢 (2018) 2160p TrueHD Atmos.bluray.iso` 全程 2–3 分钟：无花屏/雪花/绿竖条，画面持续推进，进度条时间每秒前进，无 `CAMLCodec::GetPicture ... decoder timeout`。
2. 播放时打开 OSD「更多」：确认第 9 行 TinyPPI 完整位于玻璃面板内、有暗色底与边框、焦点高亮正常；画质三档子面板不溢出。
3. 确认 OSD 左下/右下时间码显示 `hh:mm:ss`（含秒）且深色底片上清晰可读；拖动进度条时间码同步到秒。
4. 复跑 `dune-selftest`（v6.3）：期望 FAIL=0；重点确认 20o（R238 补丁/皮肤）、20l（默认 sources.xml 含 programs/files/games）、验收4（无真实 decoder timeout）。
5. 抓取新日志包回传：包含 `kodi.log`、`dune-selftest` 输出、OSD 实屏截图（更多菜单+时间码）。

## 四、已知说明

- beta92 已由 WB 构建并由用户刷入真机，回传日志确认 R237 补丁 121 消除了 `Invalid hvcC`/Stat 超时/伪协议告警，但暴露出双轨 PTS 错位配对根因；beta93 在本机完成源码/静态/离线模拟门禁，未 WB 构建，最终结论以 beta93 真机验收为准。
- `kodi.log` 中带菜单 ISO 打开时 `[h264] non-existing PPS 0 referenced` 36 行为 FFmpeg 中段探测一次突发，非主片 DV 解码链路，不影响播放；若后续确认可另加降噪。
