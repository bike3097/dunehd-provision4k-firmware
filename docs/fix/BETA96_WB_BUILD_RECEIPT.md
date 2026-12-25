# beta96（1.0.1R1beta96）WB 代码审计、R248 修复与发布回执

日期：2026-12-25
执行方：WB（本机沙箱 `/workspace/blu-ray-player-system-backup/CoreELEC-cpm`，builder 用户构建）
分支：`coreelec-21-cpm`（`dunehd-provision4k-firmware`）
对外版本：`1.0.1R1beta96`（`DUNE_RELEASE_TAG` 单点升至 beta96，beta95 已发布不复用）
镜像内组件口径：皮肤 `skin.bluray 2.0.0~rc172`、`script.dune-control 1.0.16`、`dune-features 1.0.12`、`dune-selftest v6.4`、TinyPPI `2.13.0`、`plugin.video.filteredmovies 1.6.8`（补丁 0001–0010），Kodi 内置补丁 28 个（26→28，新增补丁 126、127）。

## 一、拉取与代码审计（系统化问题定位 + 审计专家）

拉取 GitHub 远端 `4647548837..53e5e65bd9`（2 提交，35 文件，R248 / beta96 beta95 真机日志复查一次性修复）并快进合并；Gitee 与本地原有 HEAD 一致。

独立源码审计发现 **2 项阻断 + 1 项重要真机风险 + 1 项改进**，按系统化定位逐条核实证据链后移交开发工程师专家做最小修复（仅改补丁 126/127、`compile_check_all.sh` 与三份 R248 文档，未升版本、未改 28 补丁数与门禁版本/补丁数断言）：

| 级别 | 问题 | 证据链 | 最小修复 |
|---|---|---|---|
| 阻断 | 补丁 127 缺 `diff --git` 头，harness 未加载该补丁 | `tools/fastvfs-harness/gen_builtin_test_tree.py:82` 按 `text.split("diff --git ")` 分块；修复前 `RESULT PASS=81 FAIL=3`（R248 large.mkv active/prefetch_ok 全 FAIL），补头后 84/0 | 为 CurlBuffer.cpp / CurlBuffer.h 两处各补标准 `diff --git` 头，保留原 `---/+++` 行 |
| 阻断 | `compile_check_all.sh` 把合法偏移产生的 `.orig` 备份当失败 | 补丁 126 hunk offset +1、127 offset +7，GNU patch 默认 `--backup-if-mismatch` 生成 2 个 `.orig`（无 `.rej`），`REJ` 统计误报 FAIL | 全部 28 处 `patch -p1 --fuzz=0 --batch` 追加 `--no-backup-if-mismatch`，保留 `patch -p1 --fuzz=0 --batch` 子串与 `REJ` 对 `.rej/.orig` 的统计（兼容 smoke 精确断言） |
| 重要 | 非 ISO 大视频预取与 Worker 双连接重复下载 | 补丁 127 已把 `IsParallelPrefetchEligible()` / `iso_prefetch_eligible` 从 `m_is_iso` 扩至 `m_is_video`，但 `CurlBuffer.cpp:3807` 的 `iso_direct_mode` 仍仅 `m_is_iso`，MKV/MP4/TS 启动 4 条预取连接却不消费预取块，单连接 Worker 仍并行下载相同区间，115CDN 并发升至 5~6 路 | 补丁 127 新增 hunk 将 `iso_direct_mode` 门控改为 `m_is_video && (m_is_iso \|\| IsParallelPrefetchEligible())`；保留两条 `ISO direct-range` 日志字符串与 R247 全部 acquire/release 内存序 |
| 改进 | 补丁 126 `emby://` 匹配大小写敏感 | Emby VFS 用 `StartsWithNoCase` | 改 `StringUtils::StartsWithNoCase` |

同步修正三份 R248 文档中「本机缺 Kodi 基线 tar / libcurl 7.81 / aarch64 工具链 / harness 未跑通 / compile_check SKIP」等与 WB 构建机实际环境不符的表述，保留开发机历史门禁数字并明确标注环境。

## 二、固件增量构建（单轮，最终发布包）

命令（builder 用户，CCACHE_DISABLE=1）：
`PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release` → `... scripts/image mkimage`

结果：release exit=0（约 12m35s），mkimage exit=0（约 1m18s）；重编 kodi.bin、FilteredMovies 1.6.8（补丁 0001–0010）、skin.bluray rc172、dune-features 1.0.12（含 selftest v6.4）。证据日志在 `/workspace/cache/beta96-build-20261225/`（`compile_check.log`、`release.log`、`mkimage.log`、`smoke.log`、`lint.log`、`verify-kdk.log`）。

## 三、构建后全量门禁与静态核对（最终树实测）

| 门禁/核对项 | 实测结果 |
|---|---|
| `bash tools/emby-r146/compile_check_all.sh` | exit 0，真实 PASS（非 SKIP）：28 补丁干净应用零 `.rej/.orig`，`compile_commands.json` 真实交叉 flags 编译 **46/46 通过** |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | `RESULT PASS=84 FAIL=0`（含 R248 large.mkv 80MB 启用 `video parallel prefetch active`、`prefetch_ok>0 prefetch_fail=0`，`max_active=9`） |
| `bash scripts/smoke-test-dune` | exit 0，`PASS=475 FAIL=0 SKIP=29`（含 R248 正向断言块 PASS；29 项 SKIP 为 bluray 皮肤合理跳过与未传 `DUNE_FM_TARBALL`） |
| `bash scripts/lint.sh -v` | exit 0，`FAIL=0 SKIP=0` |
| `bash scripts/verify-kdk --strict` | exit 0，`errors=0 warnings=0 muted=0` |
| `python3 scripts/verify-skin-clean.py --root packages/mediacenter/kodi-theme-bluray` | exit 0，皮肤清理门禁 PASS（media 158） |
| `python3 scripts/skin_button_contract.py` | PASS (78 checks) |
| `python3 verify/skin_audit.py`（皮肤包目录内） | 结论：全部通过 |
| `bash scripts/verify-addon-filteredmovies --tarball <上游原始 tar>` | metadata / Python AST / pyflakes / flake8 / black / mypy / kdk 全 PASS；pylint W0201 为 pylint 4.1.3 对旧 `window_handler.py` 的工具版本差异（历史已知，未改 pylintrc 掩盖） |
| `/etc/os-release` 与 `/etc/release-notes` 首行 | `VERSION="1.0.1R1beta96"`；release-notes 首行 `DuneHD / Tencent Aurora 4Pro 固件 1.0.1R1beta96（皮肤 2.0.0~rc172，dune-control 1.0.16，dune-features 1.0.12，dune-selftest v6.4）` |
| `kodi.bin` 与打包一致性 | 安装树 `/usr/lib/kodi/kodi.bin` SHA256 `7d29c3fe3d8f4e04e4d6c3088eeb232fcccca062084ca5ceafef24f4134ad79c`；构建树源码含 `IsParallelPrefetchEligible` 与 `skip emby:// stream probe`；最终 `.tar` 内 `target/SYSTEM.md5` 与 `target/KERNEL.md5` 在包根 `md5sum -c` OK，解出 squashfs 内 `kodi.bin` SHA256 与安装树逐字节一致，`strings` 含 `CVideoThumbLoader: skip emby:// stream probe (R248)`、`FastVFS: video parallel prefetch active conns=%d chunk=%lldMB window=%lldMB url=%s`、`video parallel prefetch degraded` 等 R248 日志 |

## 四、发布产物与站点上线核对

发布目录 `/workspace/firmware-site`（线上 `https://a306768c82f888957.app.workbuddy.host/?sharecode=VJLRPHHBVY`），beta95 旧包及其 `.sha256` 已从站点删除。

| 产物 | 大小（字节） | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta96.tar` | 273,428,480 | `d2beddb3d29d6f6696f64332a1e3da549e4d0f50efeee4ad000effbbb9839a16` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta96-Generic.img.gz` | 249,717,873 | `1bbb9355577491b98e9cb083942791b5d8cd49bf7160489adf610954de6c758c` |
| `dune-selftest.txt`（自检 v6.4） | 188,827 | `669aa288fae409650770af93b8c2597d58b873968ae726800c3d1400ecf26b6b` |

同步更新：
- `index.html`：标题/版本徽标/下载链接与 SHA256 改 beta96，新增 beta96 亮点区块、beta95 标历史版本，自检区更新至 v6.4，回归矩阵表补齐第 30 条（行号 1–30 连续）；
- `log-paths.html`：版本、自检脚本路径与 SHA256 同步至 beta96 / v6.4 / R248；
- `DuneHD-真机回归矩阵.md`（站点）：新增第 30 条（beta96 R248 日志复查修复验收），标题/判定统一 30 条，自检 v6.4 SHA256 同步；
- `/workspace/DuneHD-ProVision4K-更新日志.md`：新增 beta96 用户视角段落（不含编译/测试/补丁内部词），beta95 标历史版本，交付表当前包与 SHA256 更新。
- 线上实测（HTTPS + Range）：beta96 `.tar` / `.img.gz` 及各自 `.sha256`、`index.html`、`log-paths.html`、`DuneHD-真机回归矩阵.md`、`dune-selftest.txt` 全部 200 且字节数与本地一致；beta95 双包 GET 返回 404。

## 五、剧库独立交付说明（不进镜像）

剧库插件 `plugin.video.juku 0.81.6 clean` 独立安装、不打包进固件，也不要安装仓库包。推荐包名 `plugin.video.juku-0.81.6-linux-arm64-clean.zip`，SHA256 `bb451293e08e81e61f6abe383c24da87daab3215ae66c3c91c65515483cc3b8a`（用户侧通过 Kodi「从 zip 安装」单独安装，安装前自行核对 SHA256）。

## 六、未闭环项（需用户真机执行，已在回归矩阵第 30 条列出）

源码编译与门禁通过不代表真机表现，以下必须刷入 beta96 后真机验证：
1. 海报墙停留 ≥30 秒按返回回主界面重复 3 次，无 1 秒以上卡顿，`kodi.log` 出现 `CVideoThumbLoader: skip emby:// stream probe (R248)`、无 `LoadItemLookup.*emby://play` 与后台 `CEmbyFile: playing Emby item` 刷屏；
2. 4K MKV/MP4/TS 各 ≥5 分钟与 4K UHD ISO ≥5 分钟并快进/快退各 1 次，出现 `FastVFS: video parallel prefetch active conns=4 chunk=4MB window=48MB`，summary `prefetch_ok>0 prefetch_fail=0`，无 `parallel prefetch degraded` / `decoder timeout`，`reseek>0`；若遇 115CDN 限流触发 degraded 请回传完整日志评估；
3. 筛选页搜索与年份/时长预设立即弹键盘、筛选后计数与海报墙同显且重置恢复；VideoOSD 左右时间码居中完整到秒；未启用剧库时点底部「剧库」进 `videodb://tvshows/titles/`、无 `Init AddonBrowser`；
4. 自检 v6.4 无缺失 `DefaultAddon*.png` 告警、20q 全 PASS、停播后 `CloseFile` 2 秒内 timeout 不再计 FAIL；回归第 29/28/27 条无退化。
