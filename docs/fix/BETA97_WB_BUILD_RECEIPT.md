# beta97（1.0.1R1beta97）WB 干净解包构建、审计与发布回执

日期：2026-12-25
执行方：WB（本机沙箱 `/workspace/blu-ray-player-system-backup/CoreELEC-cpm`，builder 用户构建）
分支：`coreelec-21-cpm`（`dunehd-provision4k-firmware`）
对外版本：`1.0.1R1beta97`（`DUNE_RELEASE_TAG` 单点，由 R249+R250 并入同一版本，beta96 已发布不复用）
镜像内组件口径：皮肤 `skin.bluray 2.0.0~rc174`、`script.dune-control 1.0.17`、`dune-features 1.0.12`、`dune-selftest v6.4`、TinyPPI `2.13.0`（补丁 0001 R249 原生 DV 元数据回退 + 0002）、`script.module.sidedata 1.6.0`（含 aarch64 `libdovi.so`）、`plugin.video.filteredmovies 1.6.8`（补丁 0001–0010）；Kodi 内置补丁 27 个（101.50 + 102~124 + 126 + 128 + dovi-cmv40-compat，删除 125/127，新增 128）。

## 一、拉取与代码审计（系统化问题定位 + 审计专家）

拉取 GitHub 远端 `8797c9dc6a..417a5c4dc9`（4 提交，38 文件：R249、R250 及两份复测推送记录），快进合并，Gitee 与本地原有 HEAD 一致。

按 `docs/wb-followup-R249.md`、`docs/wb-followup-R250.md` 文档要求执行独立源码级审计，结论：**无阻断项，可进入构建（前提：按要求干净解包）**。审计核实并交接的要点：

| 级别 | 事项 | 证据链 | 处置 |
|---|---|---|---|
| 重要 | 旧构建树残留 beta96 并行预取代码与 `.orig` | `build.DuneHD-Amlogic-ng.arm-21/build/kodi-e0614.../CurlBuffer.cpp` 含 `video parallel prefetch active` 3 处、`CurlBuffer.h` 含 `m_parallel_prefetch_conns=4`，另有 `CurlBuffer.cpp.orig`/`VideoThumbLoader.cpp.orig`；TinyPPI `dvinfo.py` 无 `_NATIVE_LABELS`；`VideoPlayer.cpp` 无补丁 128 守卫 | 按文档要求物理删除旧 Kodi 解包目录与 `.stamps/kodi`、旧 `kodi-addon-tinyppi` 解包目录与 stamp、旧皮肤 rc172 目录与 `.stamps/kodi-theme-bluray`、`.stamps/dune-control` 及镜像内旧三插件目录，从干净基线重建 |
| 重要 | 文档「本机缺 Kodi 基线 tar / compile_check SKIP」与 WB 环境冲突 | `sources/kodi/kodi-e0614...tar.gz`、`build.../kodi-e0614.../.armv8a-.../compile_commands.json`、aarch64-gcc/qemu/libcurl 8.5.0 均存在 | 以 WB 真跑数字为准（见第三节），文档保留开发机历史口径并明确 WB 已实跑 |
| 重要 | 补丁顺序文档与门禁不一致 | `docs/wb-followup-R249.md:20` 写 `126→128→dovi-cmv40-compat`，而 `compile_check_all.sh` 与 `smoke-test-dune` 实际为 `126→dovi→128`；dovi 补丁仅改 `BitstreamConverterDoVi.cpp`，按现序零 fuzz、46/46 通过 | 无构建影响，统一口径为实际门禁顺序 |
| 重要 | 真机卡顿内核根因未消除（本仓库无内核源码） | beta96 dmesg：CPU1 `__do_softirq` soft lockup 22s、RCU stall、`CAMLCodec::Reset` ioctl 阻塞；SSH 偶发失联同一时刻 | 补丁 128 仅消除缓存状态抖动，内核 CPU1 soft lockup / decoder reset 由 WB 在 `linux-amlogic` 内核/驱动侧排查（见 `docs/wb-followup-R249.md` §3、`docs/fix/R250_remove_juku_entry.md` §二） |

补丁 128 `AcceptsData()` 守卫、TinyPPI 0001 的 34 个原生标签与 `GUIInfoManager.cpp:1249-1313` 一一对应、`^CMv\s*(\d+(?:\.\d+)?)` 与日志 `CMv4.0 2-0 1-L8` 匹配、只补缺失字段不覆盖已有 RPU；皮肤 rc174 保留 R249 `AnimWindowSlide` `out` 参数与 `MyVideoNav.xml` `out=0`，彻底移除 juku/1164–1170/#31874/#30651/act3/cond3；以上均审计通过。

## 二、干净解包与固件构建

删除构建残留（447M 旧 Kodi 解包树及 `.orig`、旧 TinyPPI 解包树、旧皮肤 rc172 目录、对应 stamps 与镜像内旧插件目录）后执行：

`runuser -u builder -- env CCACHE_DISABLE=1 PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release` → `... scripts/image mkimage`

结果：release exit=0（干净解包全量重编约 18 分钟，含 Kodi、TinyPPI 2.13.0、皮肤 rc174、dune-control 1.0.17），mkimage exit=0（1m16s）。证据日志在 `/workspace/cache/beta97-build-20261225/`（`compile_check.log`、`compile_check_final.log`、`release.log`、`mkimage.log`、`smoke.log`、`lint.log`、`verify-kdk.log`）。

> 说明：干净解包后 Kodi 主编译数据库尚未生成时，`compile_check_all.sh` 曾误匹配 `kodi-platform` 的 `compile_commands.json` 报 3 个缺 cmake 生成头的假失败；Kodi 编译数据库与生成头重建后按字母序优先匹配主 Kodi 数据库，复跑为真实 PASS（46/46）。

## 三、构建后全量门禁与静态核对（最终树实测）

| 门禁/核对项 | 实测结果 |
|---|---|
| `bash tools/emby-r146/compile_check_all.sh` | exit 0，真实 PASS（非 SKIP）：27 补丁干净基线零 `.rej/.orig`，`compile_commands.json`（1542 条）真实交叉 flags 编译 **46/46 通过、0 FAIL** |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | `RESULT PASS=68 FAIL=0`（R211 单 Worker 顺序读、403 刷新重试、日志脱敏用例全过，无并行预取死代码） |
| `bash scripts/smoke-test-dune` | exit 0，`PASS=474 FAIL=0 SKIP=29`（含 R249 正向断言块 PASS：TinyPPI 原生标签回退、删 125/127、补丁 128、rc174、27 补丁/beta97） |
| `bash scripts/lint.sh -v` | exit 0，`FAIL=0 SKIP=0` |
| `bash scripts/verify-kdk --strict` | exit 0，`errors=0 warnings=0 muted=0` |
| `python3 scripts/verify-skin-clean.py --root packages/mediacenter/kodi-theme-bluray` | exit 0，PASS（include 58、media 158、版本一致） |
| `python3 scripts/skin_button_contract.py` | PASS (78 checks) |
| `python3 verify/skin_audit.py`（皮肤包目录内） | 结论：全部通过（focus 203 项失败 0） |
| `python3 -B tools/dune-control-r242/test_emby_switch.py` | PASS（10 项槽位、Emby 开关保留、Home 63 按钮无剧库引用、补丁 102/119 保留） |
| `python3 -B tools/dune-r244/test_audit_today.py` | PASS（7 槽×9 候选、无 1164–1170、影片/连续剧固定 videodb） |
| `/etc/os-release` 与 `/etc/release-notes` 首行 | `VERSION="1.0.1R1beta97"`；`DuneHD / Tencent Aurora 4Pro 固件 1.0.1R1beta97（皮肤 2.0.0~rc174，dune-control 1.0.17，dune-features 1.0.12，dune-selftest v6.4）` |
| `kodi.bin` 与打包一致性 | 安装树 `/usr/lib/kodi/kodi.bin` SHA256 `a6694c9ce0026b94e9c68848dd34b8d2aaffe58904b38b3ee6ff2791b0040f1b`；构建树 `CurlBuffer.cpp` 含 `video parallel prefetch active` **0 处**、`VideoPlayer.cpp` 含 `m_VideoPlayerAudio->AcceptsData()` 10 处；最终 `.tar` 内 `target/SYSTEM.md5` 与 `target/KERNEL.md5` 在包根 `md5sum -c` OK，解出 squashfs 内 `kodi.bin` SHA256 与安装树逐字节一致，`strings` 含 `CVideoThumbLoader: skip emby:// stream probe (R248)`、无 `parallel prefetch active` |
| TinyPPI 产物 `dvinfo.py` 回退函数 grep 证据 | 镜像内 `/usr/share/kodi/addons/script.tinyppi/resources/lib/info/dvinfo.py` 含 `_NATIVE_LABELS`/`_apply_native_kodi21`/`_read_native_labels` 共 **7 处匹配**（tar 内 squashfs 解出同文件 `_apply_native_kodi21` 2 处），`_sidedata_has_rpu` 0 处；`python3 -m py_compile` 通过；`script.module.sidedata` 的 `lib/sidedata/native_libs/aarch64/libdovi.so`（725,480 字节）在镜像内 |
| 皮肤 rc174 与 dune-control 1.0.17 | 镜像内 `skin.bluray/addon.xml` `version="2.0.0~rc174"`、`Includes.xml` 含 `<param name="out">180</param>`、`MyVideoNav.xml` 含 `<param name="out" value="0"/>`；`script.dune-control/addon.xml` `version="1.0.17"` |

## 四、发布产物与站点上线核对

发布目录 `/workspace/firmware-site`（线上 `https://a306768c82f888957.app.workbuddy.host/?sharecode=VJLRPHHBVY`），beta96 旧包及其 `.sha256` 已从站点删除（线上 404）。

| 产物 | 大小（字节） | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta97.tar` | 273,428,480 | `a05ae56bf7a03a0431b79d993c30c5b122748c456423de5d65dc2ab9574544e1` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta97-Generic.img.gz` | 249,716,361 | `1952dc8571515a0a469ea2cf84e1119758e251c2108e863b541fb136d3b025db` |
| `dune-selftest.txt`（自检 v6.4，未变） | 188,827 | `669aa288fae409650770af93b8c2597d58b873968ae726800c3d1400ecf26b6b` |

同步更新：
- `index.html`：标题/版本徽标/下载链接与 SHA256 改 beta97，新增 beta97 亮点区块、beta96 标历史版本，回归矩阵表补齐第 31 条（行号 1–31 连续）并注明第 29/30 条并行预取断言自 beta97 起不再适用；
- `log-paths.html`：版本、自检脚本路径与 R249/R250 脚本核对口径同步至 beta97 / v6.4；
- `DuneHD-真机回归矩阵.md`（站点）：新增第 31 条（beta97 R249/R250 日志复查修复验收），标题/判定统一 31 条；
- `/workspace/DuneHD-ProVision4K-更新日志.md`：新增 beta97 用户视角段落（不含编译/测试/补丁内部词），beta96 标历史版本，交付表当前包与 SHA256 更新。
- 线上实测（HTTPS + Range）：beta97 `.tar` / `.img.gz` 及各自 `.sha256`、`index.html`、`log-paths.html`、`DuneHD-真机回归矩阵.md`、`dune-selftest.txt` 全部 200 且字节数与本地一致；beta96 双包 GET 返回 404。

## 五、剧库独立交付说明（不进镜像）

按 R250 实测反馈，固件与皮肤不再提供自定义「剧库」快捷入口；原版 `plugin.video.juku 0.81.6 clean` 独立安装、不打包进固件，也不要安装仓库包。推荐包名 `plugin.video.juku-0.81.6-linux-arm64-clean.zip`，SHA256 `bb451293e08e81e61f6abe383c24da87daab3215ae66c3c91c65515483cc3b8a`（用户侧通过 Kodi「从 zip 安装」单独安装，安装前自行核对 SHA256）。

## 六、未闭环项（需用户真机执行，已在回归矩阵第 31 条及 `docs/wb-followup-R249.md` §4 列出）

源码编译与门禁通过不代表真机表现，以下必须刷入 beta97 后真机验证：
1. 播放 4K Dolby Vision Profile 5 MKV 打开 TinyPPI「播放器处理信息」：CM 版本显示 `CMv4.0`（或片源实际版本）不再「不适用」，L1 Lum `0 | 1001 | 32` 附近非全 0、L1 PQ 非 `010`、L5 有效区域非 `010`、L6 有实际 MaxCLL/FALL；带静态 HDR10 元数据的片源 MDL/CLL/FALL 正常显示实际 cd/m² 数值；
2. 播放 4K MKV/ISO（≥64MB）连续 ≥10 分钟并快进/快退：无 `video parallel prefetch active`、无 4 路 `HTTP 403 (permanent)`，FastVFS 为单 Worker 顺序读；无 40ms 级 `SetCaching 1→2→3→0` 高频循环；
3. 海报墙停留 ≥30 秒按返回回主界面重复 3 次：无 1 秒以上卡顿，`Window Deinit(MyVideoNav)` 到 Init(Home) 间隔明显缩短；底部导航任意槽打开选择框为 10 项（无「剧库」），主页无剧库入口，影片/连续剧直接进 `videodb://movies/titles/` 与 `videodb://tvshows/titles/`；旧设备 `home.slotN=juku` 按默认按钮显示，重选一次槽位即恢复；
4. 自检 v6.4 `FAIL=0`；回归第 30/29/28 条无退化（第 29/30 条中的并行预取断言自 beta97 起不再适用）；
5. 内核侧待排查：WiFi 5G 连续剧播放若仍卡，连同 `dmesg`、`journalctl`、`kodi.log` 回传，供 WB 在 `linux-amlogic` 内核/驱动侧核查 CPU1 `__do_softirq` soft lockup、RCU stall 与 `codec_reset` ioctl 阻塞（beta96 日志包名 `dune-logs-v6.4-20261225_212949.tar.gz`）。
