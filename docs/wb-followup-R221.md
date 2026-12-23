# R221 交接单：蓝光 ISO 双层缓存判据单一权威化（beta81）

日期：2026-12-23  
目标版本：`1.0.1R1beta81`  
开发侧产出：`kodi-112-r221-single-fastvfs-arbiter.patch`、`docs/fix/R221_dual_cache_arbiter.md`、`docs/fix/BETA81_WB_BUILD_RECEIPT.md`  
关联：`docs/wb-followup-R215.md`、`docs/fix/R211_fastvfs_iso_stream.md`

## 一、本轮解决什么

beta75 真机 `CAMLCodec::GetPicture decoder timeout - elf:[6866ms]` 伴随 `CBlurayIsoCache` 双层缓存 churn（2875 次预取/2634 次淘汰）。R211/R215 已把 Emby ISO 旁路了 `CBlurayIsoCache`，但判据分散在 3 处且逐层硬编码，新增包装层即漏判复发。R221 把判据收敛为单一权威来源（递归穿透 `CFileCache`/`CEmbyFile` 包装链），并在创建 `CBlurayIsoCache` 前二次复核，结构上杜绝 FastVFS 路径叠加第二套 ISO 缓存。

## 二、真机验收矩阵（移交豆包执行）

| 项目 | 操作 | 通过判据 |
|---|---|---|
| Emby ISO 单层缓存 | 播放 Emby 4K UHD ISO（含 F1 等），抓取 `kodi.log` | 出现 `CDVDInputStreamBluray::OpenStream - skip Bluray ISO cache: FastVFS already buffers source` 与 `ISO direct-range mode active`；**不得**出现 `enable Bluray ISO cache` / `CBlurayIsoCache::Start` / `CBlurayIsoCache::LogStats` |
| decoder timeout 闭环 | 连续播放 UHD ISO ≥3 分钟，含音轨切换 | 不再出现 `CAMLCodec::GetPicture decoder timeout` / `OutputPicture timeout`；若仍复现，附播放后立即采集的 `dmesg`、debug 级 `kodi.log`、操作时序（转解码/显示链路定位，不再归因 VFS 缓存） |
| Emby MKV 单会话 | 播放 MKV 并拖动 | 同一次播放仅一条 `FastVFS: opened`，无第二条黑边扫描会话与批量 worker reset |
| 本地/SMB ISO 无回归 | 抽测本地 USB 或 SMB ISO | 可正常播放；`CBlurayIsoCache` 保留给非 FastVFS 源，行为不变 |
| beta76–beta80 累积回归 | 按 R215–R219 交接单逐项 | 全部通过；异常按对应交接单回退 |

## 三、回退方法

- 若 beta81 出现播放异常，可直接回退到 beta80 固件（家庭升级保留用户数据）；R221 仅改 VFS 判据，不涉及 DTB、驱动、校正参数或用户数据格式。
- 回退后若需重新定位，按 `docs/fix/R221_dual_cache_arbiter.md` §二证据链采集日志。

## 四、WB 构建回填（2026-12-23，beta81）

- 补丁 112 零 fuzz 应用，10 补丁序列 34/34 真实交叉 flags 编译检查通过；两遍全家桶 20/20 全绿；`ci-local.sh` 11/11 PASS；`smoke-test-dune` PASS=444 FAIL=0 SKIP=29（含 R221 断言）。
- 增量编译仅清 kodi stamp+解压树，release rc=0（16m03s）、mkimage rc=0（1m21s）；`kodi.bin` SHA `0e0d6130...f0c`，含 `CDVDInputStreamFile::IsFastVFS()` 与 `XFILE::CEmbyFile::GetInnerFile()` 符号；ABI `PersistSettings=0x1288d70` PASS。
- 镜像：`1.0.1R1beta81.tar` SHA `4320e367...c0db`、`1.0.1R1beta81-Generic.img.gz` SHA `cee21039...40b5`；`dtb.img` 沿用 R219 `a269f5ad...0553`。
- 完整事实见 `docs/fix/BETA81_WB_BUILD_RECEIPT.md`；编译/门禁/两遍复测证据缓存于 `cache/incremental-beta81-20261223/`。真机验收移交豆包执行（见 §二）。
