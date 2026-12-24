# BETA92 WB 构建与发布回执（R237 / 双轨 DV 蓝光 ISO Annex-B extradata 修复）

- 日期：2026-12-24
- 源码基线：`99ac8ebea6`（R237，合并自 GitHub `coreelec-21-cpm`），版本单点 `DUNE_RELEASE_TAG="1.0.1R1beta92"`
- 构建命令：`env CCACHE_DISABLE=1 PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release` / `mkimage`（`runuser -u builder`）
- 证据目录：`cache/incremental-beta92-20261224/`（`release.log`、`mkimage.log`、`gates.log`）

## 一、按交接单执行的增量编译

按 `docs/wb-followup-R237.md` §二 清理 Kodi 旧解压目录与 stamp 后重跑 release，使补丁 121 进入 `kodi.bin`：

- 物理删除 `build.DuneHD-Amlogic-ng.arm-21/build/kodi-e0614d7a6713369bbcfe42152223f1cdaec3dbf1`、`image/.stamps/kodi`、`.stamps/kodi`
- release 日志命中 `APPLY PATCH (common) ... kodi-121-r237-dt-dl-annexb-extradata.patch`，无 `.rej/.orig`
- release 编译耗时 **14m32s**（RELEASE_EXIT=0），mkimage 成功（MKIMAGE_EXIT=0）
- 未重编无关包，沿用 beta91 的 Avahi、TinyPPI 2.13.0 等既有产物；皮肤、内核/DTB、dune-control、dune-features、dune-selftest 未改

## 二、安装树与补丁 121 生效证据

`build.DuneHD-Amlogic-ng.arm-21/image/system` 逐项核对：

| 校验项 | 结果 |
|---|---|
| `/etc/os-release` 含 `1.0.1R1beta92` | PASS |
| `/etc/release-notes` 含 `dune-selftest v6.2`、`dune-features 1.0.10` | PASS |
| `kodi.bin` 含 `Annex-B extradata kept for dual-layer` | PASS（补丁 121 BitstreamConverter.cpp） |
| `kodi.bin` 含 `Stat HEAD timed out, fallback to GET 0-1` | PASS（补丁 121 CurlBuffer.cpp） |
| `/usr/sbin/avahi-daemon` 可执行 | PASS（继承 beta91/R236） |
| `script.tinyppi/addon.xml` 含 `2.13.0` | PASS（继承 R235） |

`kodi.bin` SHA-256：`4aba5fbdd10835611d50a546192228a9a454b90d6fdb925ef592a7250b7ae8e8`
（`ExtractAnnexBHevcHeaders` 为静态函数，release 构建符号已剥离，运行时行为由上述日志串与编译检查佐证）

## 三、门禁复测（编译后，11 项全绿）

| 门禁 | 结果 |
|---|---|
| `scripts/smoke-test-dune` | PASS=461 FAIL=0 SKIP=29（含 R237 静态门禁） |
| `scripts/ci-local.sh` | FAIL=0 SKIP=0 |
| `scripts/lint.sh -v` | FAIL=0 SKIP=0 |
| `scripts/audit-extra-scope.sh` | FAIL=0 SKIP=0 |
| `scripts/verify-kdk --strict` | errors=0 warnings=0 PASS |
| `scripts/check-r219-dtb.py --selftest` | PASS（dtc 1.4.5 / 1.7.0） |
| `tools/emby-r146/compile_check_all.sh` | 44/44 通过（二十二补丁含 121，零 fuzz / 零 .rej/.orig） |
| `tools/emby-r146/compile_check_dvl5.sh` | 2/2 通过 |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0 |
| `tools/fastvfs-harness/build_and_run.sh` | PASS=42 FAIL=0 |
| `tools/emby-r146/run_tests.sh` | PASS=99 FAIL=0 |

## 四、产物与站点发布

| 产物 | SHA-256 |
|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta92.tar` | `ad3df06e0e2040c6d60d6da2303e9fb72809927b89161ee1218bff63365a99e2` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta92-Generic.img.gz` | `e74a8c3dad949c5ed14a76b6444f380dfd71c9d89bf2a28bb0c1b9a46e20f60d` |
| `kodi.bin` | `4aba5fbdd10835611d50a546192228a9a454b90d6fdb925ef592a7250b7ae8e8` |

站点 `/workspace/firmware-site` 已同步：双包及 `.sha256` 上架、移除 beta91 旧包，`index.html`（下载区、交付表、内嵌更新日志新增 beta92 段、版本口径 1.0.1R1beta92=R237）、`log-paths.html`、`DuneHD-真机回归矩阵.md`（新增第 26 条，全部 26 条）均已更新；对外更新日志 `/workspace/DuneHD-ProVision4K-更新日志.md` 新增 beta92 用户视角段落（去 AI 味、无编译测试内容），beta91 归档。线上站点已实时生效（beta92.tar 与首页均可访问）。

## 五、未闭环项（真机验收）

beta92 尚未真机验证，按 `docs/wb-followup-R237.md` §三 与站点回归矩阵第 26 条执行：

1. 16193 / 15054 / 15085 贼巢、贼巢2（STRM 302 → ISO）双层杜比视界 ISO：不花屏、不卡、OSD 时间正常走字；`kodi.log` 无 `Invalid hvcC`、无 `decoder timeout`，出现 `Annex-B extradata kept for dual-layer` 且 `hints.extrasize(N)` N>0。
2. 并发缩略图扫描无 `Stat HTTP Error 28` / `open failed` / `CEmbyFile failed` / `video@emby` 伪协议告警；切字幕 seek 后无 `OutputPicture - timeout waiting for buffer`（观察项，若仍出现回传该时段完整日志）。
3. 同片源 MKV 与普通 HEVC TS 直播/录像回归正常起播；beta91 第 25 条功能无退化。
4. 抓取 `kodi.log`、`dune-control.log`、`dmesg` 与 `dune-selftest`（v6.2）输出回传。

beta91 的六项真机验收仍待执行；DuneRemote APK 按红线不在本仓库处理。
