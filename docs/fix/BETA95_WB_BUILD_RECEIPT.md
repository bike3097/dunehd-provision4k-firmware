# beta95（1.0.1R1beta95）WB 代码审计、R247 修复与发布回执

日期：2026-12-25
执行方：WB（本机沙箱 `/workspace/blu-ray-player-system-backup/CoreELEC-cpm`，builder 用户构建）
分支：`coreelec-21-cpm`（`dunehd-provision4k-firmware`）
对外版本：`1.0.1R1beta95`（`DUNE_RELEASE_TAG` 单点升至 beta95，beta94 已发布不复用）
镜像内组件口径：皮肤 `skin.bluray 2.0.0~rc171`、`script.dune-control 1.0.16`、`dune-features 1.0.11`、`dune-selftest v6.3`、TinyPPI `2.13.0`、`plugin.video.filteredmovies 1.6.7`（补丁 0001–0009），Kodi 内置补丁 26 个（25→26，新增补丁 125）。

## 一、拉取与代码审计（系统化问题定位 + 审计专家）

拉取 GitHub 远端 `9dba14f0e6..9c99eb6259`（2 提交，14 文件，R247 / beta95 FastVFS ISO 多连接并行预取）并快进合并；Gitee 与本地原有 HEAD 一致。

独立源码审计结论：**无阻断项，可进入构建**；26 补丁在干净 Kodi 21.3 基线上 `--fuzz=0` 零 `.rej/.orig`。按系统化定位逐条核实审计提出的 3 处真机风险并移交开发工程师专家做最小修复（仅改补丁 125 与三份 R247 文档，未升版本、未改补丁数/门禁断言）：

| 风险 | 证据链 | 最小修复 |
|---|---|---|
| `Close()` 同步 join 4 线程阻塞 GUI | 补丁 125 `Close()` 首行 `StopPrefetch()`；101.50 `DeferredSessions::Put`/`CleanupLoop` 持 `m_mutex` 调 `Close()`；`DownloadRange` 沿用 `CURLOPT_TIMEOUT=20s` | 仅对 `cancel != nullptr`（并行预取）收紧 `CONNECTTIMEOUT=3s`、`LOW_SPEED_LIMIT=1`、`LOW_SPEED_TIME=3s`、`TIMEOUT=5s`，join 上限约 5s；普通 Worker 20s/12s 不变 |
| ARM 弱内存序误降级 | stop/epoch 的读取与 `fetch_add` 全为 `relaxed`，可能读到旧 epoch 把取消 chunk 计入失败 | 22 处精确改为 `acquire`/`release`/`acq_rel`；统计计数保持 `relaxed` |
| 单次直取失败即永久降级、线程常驻 | 补丁 +502/+509 首次 `FetchBlockDirect` 失败即 `DegradePrefetch`；降级不置 `m_prefetch_active=false`，4 线程 100ms 轮询常驻并各持 curl handle | 两处改为 WARNING 后落回单连接 Worker 兜底；`PrefetchThread` 在 `!active || degraded` 时 `break` 退出并 `curl_easy_cleanup`（避免自 join 死锁）；降级仍仅由 `fails >= 3` 触发 |

同步修正文档口径：chunk 失败「不写入该 chunk 的 LRU 块」、join 上限与 DeferredSessions 淘汰路径说明、开发机/WB 构建机工具链口径。

## 二、固件增量构建（单轮，最终发布包）

命令（builder 用户，CCACHE_DISABLE=1）：
`PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release` → `... scripts/image mkimage`

结果：release exit=0，mkimage exit=0，用时约 14m47s；26 补丁干净解包编译通过，变更包重编重打。证据日志在 `/workspace/cache/beta95-build-20261225/`（`release.log`、`mkimage.log`、`compile_check_beta95.log`、`smoke.log`、`lint.log`、`verify-kdk.log`）。

## 三、构建后全量门禁与静态核对（最终树实测）

| 门禁/核对项 | 实测结果 |
|---|---|
| `bash tools/emby-r146/compile_check_all.sh` | exit 0，真实 PASS（非 SKIP）：26 补丁干净应用，`compile_commands.json` 真实交叉 flags 编译 **45/45 通过**，含 `CurlBuffer.cpp` |
| `bash scripts/lint.sh -v` | exit 0，`FAIL=0 SKIP=0` |
| `bash scripts/smoke-test-dune` | exit 0，`PASS=474 FAIL=0 SKIP=29`（含 R247 正向断言块 PASS；29 项 SKIP 为 bluray 皮肤合理跳过与未传 `DUNE_FM_TARBALL`） |
| `bash scripts/verify-kdk` | exit 0，`errors=0 warnings=0 muted=0` |
| `python3 scripts/verify-skin-clean.py --root packages/mediacenter/kodi-theme-bluray` | exit 0，皮肤清理门禁 PASS |
| `tools/fastvfs-harness/build_and_run_builtin.sh`（修复后补丁链） | `RESULT PASS=79 FAIL=0`（`max_active=9`） |
| `/etc/os-release` 与 `/etc/release-notes` 首行 | `VERSION="1.0.1R1beta95"`；release-notes 首行 `DuneHD / Tencent Aurora 4Pro 固件 1.0.1R1beta95（皮肤 2.0.0~rc171，dune-control 1.0.16，dune-features 1.0.11，dune-selftest v6.3）` |
| `kodi.bin` 与打包一致性 | 安装树 `/usr/lib/kodi/kodi.bin` SHA256 `42d48d99af7e02b2fb9be7310cf958faeef40017d6e361c1e2350373a8a6e9c1`；构建树源码含 `kPrefetchChunkBlocks` 与 `CURLOPT_XFERINFOFUNCTION`；最终 `.tar` 内 `target/SYSTEM.md5` 与 `target/KERNEL.md5` 在包根 `md5sum -c` OK，解出 squashfs 内 `kodi.bin` SHA256 与安装树逐字节一致，`strings` 含 `ISO parallel prefetch active conns=%d chunk=%lldMB window=%lldMB` 等 R247 日志 |

## 四、发布产物与站点上线核对

发布目录 `/workspace/firmware-site`（线上 `https://a306768c82f888957.app.workbuddy.host/?sharecode=VJLRPHHBVY`），beta94 旧包及其 `.sha256` 已从站点删除。

| 产物 | 大小（字节） | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta95.tar` | 273,418,240 | `8c2243389d3cb27732b0c90ed7c2723dc28ed46359b13072e6095db982a4b4d9` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta95-Generic.img.gz` | 249,710,116 | `e063b2eb3d3faf4dc112571ac60c34df6dce92c77d3973686f050ae780bad21c` |
| `dune-selftest.txt`（自检 v6.3，beta95 未改自检脚本） | 184,834 | `8c4d4b0ed8ea9fa84ceafa148d1c45429c726f934757d0e0af29bca3408eca7d` |

同步更新：
- `index.html`：标题/版本徽标/下载链接与 SHA256 改 beta95，新增 beta95 亮点区块、beta94 标历史版本，回归矩阵表补齐第 29 条（行号 1–29 连续）；
- `log-paths.html`：版本、路径核对范围同步至 beta95/R247；
- `DuneHD-真机回归矩阵.md`（站点）：新增第 29 条（beta95 4K 蓝光原盘 ISO 并行预取验收），标题/判定统一 29 条；
- `/workspace/DuneHD-ProVision4K-更新日志.md`：新增 beta95 用户视角段落（不含编译/测试/补丁内部词），beta94 标历史版本，交付表当前包与 SHA256 更新。
- 线上实测（HTTPS + Range）：beta95 `.tar` / `.img.gz` 及各自 `.sha256`、`index.html`、`log-paths.html`、`DuneHD-真机回归矩阵.md`、`dune-selftest.txt` 全部 200 且字节数与本地一致；beta94 双包 GET 返回 404。

## 五、剧库独立交付说明（不进镜像）

剧库插件 `plugin.video.juku 0.81.6 clean` 独立安装、不打包进固件，也不要安装仓库包。推荐包名 `plugin.video.juku-0.81.6-linux-arm64-clean.zip`，SHA256 `bb451293e08e81e61f6abe383c24da87daab3215ae66c3c91c65515483cc3b8a`（用户侧通过 Kodi「从 zip 安装」单独安装，安装前自行核对 SHA256）。

## 六、未闭环项（需用户真机执行，已在回归矩阵第 29 条列出）

源码编译与门禁通过不代表真机 95.9GB 原盘播放吞吐与弱网表现，以下必须刷入 beta95 后真机验证：
1. Emby → STRM 302 打开 `贼巢 (2018) 2160p TrueHD Atmos.bluray.iso` 连续播放 ≥10 分钟；
2. `kodi.log` 出现 `FastVFS: ISO parallel prefetch active conns=4 chunk=4MB window=48MB`，关闭后 summary 含 `prefetch_ok>0 prefetch_fail=0 prefetch_blocks>0`，无 `decoder timeout` / `AMLCodec::Reset` / `ISO parallel prefetch degraded`；
3. 快进到约 60 分钟、快退到约 10 分钟各继续 ≥2 分钟，出现 `reseek>0` 且画面继续正常；
4. 1080p ISO 与 `黑鹰坠落 2160p TrueHD Atmos.mkv` 各 ≥3 分钟不出现并行预取启用行、行为与 beta94 一致；暂停/继续与退出回海报墙正常；自检 v6.3 真机 `FAIL=0`，回归第 28/27/26 条无退化。
