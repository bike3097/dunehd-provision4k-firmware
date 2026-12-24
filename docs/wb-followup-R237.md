# WB 交接单 — R237 / beta92（双轨 DV 蓝光 ISO Annex-B extradata 修复）

日期：2026-12-24  
仓库：`beta23-src`，分支 `coreelec-21-cpm`，源码目标 `1.0.1R1beta92`（未构建）。  
关联：`docs/fix/R237_dt_dl_iso_annexb_extradata.md`。

## 一、本轮改动（必须随镜像构建）

1. 新增 Kodi 补丁 `projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-121-r237-dt-dl-annexb-extradata.patch`（apply 顺序在 120 之后、`kodi-dovi-cmv40-compat.patch` 之前）：
   - `BitstreamConverter.cpp`：Annex-B HEVC extradata 提取 VPS/SPS/PPS 保留为解码器头，修复 DV Profile 7 双轨蓝光 ISO 无头导致 decoder timeout/花屏/卡顿；
   - `CurlBuffer.cpp`：FastVFS Stat HEAD 超时回退 GET 0-1；
   - `FileFactory.cpp`：静默忽略 `video@emby://` / `music@emby://` 内嵌封面伪协议。
2. `projects/Amlogic-ce/devices/Amlogic-ng/options`：`DUNE_RELEASE_TAG="1.0.1R1beta92"`。
3. `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta92`（新增，累积）。
4. `tools/emby-r146/compile_check_all.sh`：补丁列表新增 `P_R237`，改为二十二补丁口径。
5. `scripts/smoke-test-dune`：版本口径 beta92、22 补丁、R237 静态门禁。
6. `README.md`、`docs/fix/R237_dt_dl_iso_annexb_extradata.md`、本文件。
7. 未改皮肤、TinyPPI、dune-control、dune-features、dune-selftest、内核/DTB。

## 二、构建注意

- **必须删除旧 Kodi 解压目录与 `image/.stamps/kodi` 后重跑 release**，否则补丁 121 不会进入 `kodi.bin`。
- 预期 `compile_check_all.sh` 二十二补丁（含补丁 121）零 fuzz、零 .rej/.orig，编译文件包含 `BitstreamConverter.cpp`、`CurlBuffer.cpp`、`FileFactory.cpp`。
- 不需要重编无关包；沿用 beta91 的 Avahi、TinyPPI 2.13.0 等既有产物。

## 三、真机验收清单（beta92）

1. 播放 16193（双层杜比视界 FEL RPU_EL 测试 ISO）、15054、15085 贼巢/贼巢2（STRM 302 → ISO）：画面正常、不花屏、不卡顿；OSD 时间正常走字。
2. `kodi.log` 检查：
   - 无 `CBitstreamConverter::Open(bool): Invalid hvcC`；
   - ISO 打开出现 `CBitstreamConverter::Open Annex-B extradata kept for dual-layer (N bytes)`，`CAMLCodec::OpenDecoder hints.extrasize(N)` 且 N>0；
   - 全程无 `CAMLCodec::GetPicture ... decoder timeout`；
   - 切字幕 seek 后无 `OutputPicture - timeout waiting for buffer`（若仍出现请回传该时段完整日志）；
   - 并发缩略图扫描时无 `FastVFS: Stat HTTP Error 28`、`FastVFS: open failed`、`CEmbyFile: failed to open resolved stream`、`InputStream: Error opening`、`CreateLoader - unsupported protocol(video@emby)`；HEAD 超时场景应仅见 DEBUG `Stat HEAD timed out, fallback to GET 0-1`。
3. 同片源 MKV 与普通 HEVC TS 直播/录像回归：`hints.extrasize` 非 0、正常起播（Annex-B extradata 路径对非双轨 HEVC 同样生效）。
4. 抓取 `kodi.log`、`dune-control.log`、`dmesg` 与 `dune-selftest` 输出。

## 四、回滚

- 若补丁 121 引入异常，移除补丁文件并把 `compile_check_all.sh` 的 `P_R237` 去掉后按 beta91 重建 `kodi.bin`；或回刷 beta91 镜像。

## 五、WB 构建与发布状态回填（2026-12-24）

- **已构建并上线**：按 §二 清理 `build/kodi-e0614d7a6713369bbcfe42152223f1cdaec3dbf1` 与 `image/.stamps/kodi`、`/.stamps/kodi` 后重跑 release（14m32s）+ mkimage；补丁 121 已编译进 `kodi.bin`（`Annex-B extradata kept for dual-layer`、`Stat HEAD timed out, fallback to GET 0-1` 均在二进制中命中），`kodi.bin` SHA-256 `4aba5fbdd10835611d50a546192228a9a454b90d6fdb925ef592a7250b7ae8e8`。
- **产物**：升级包 `Dune-HD-Pro-Vision-4K_1.0.1R1beta92.tar` SHA-256 `ad3df06e0e2040c6d60d6da2303e9fb72809927b89161ee1218bff63365a99e2`；固件包 `-Generic.img.gz` SHA-256 `e74a8c3dad949c5ed14a76b6444f380dfd71c9d89bf2a28bb0c1b9a46e20f60d`。已同步发布站点、对外更新日志与真机回归矩阵（新增第 26 条）。
- **回执**：`docs/fix/BETA92_WB_BUILD_RECEIPT.md`。
- **真机验收**：§三 清单待执行，按同步后的站点回归矩阵第 26 条回传结果。
