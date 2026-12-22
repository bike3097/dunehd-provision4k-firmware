# beta74 构建回执（WB · R211，增量编译）

日期：2026-12-22
版本：`1.0.1R1beta74`
源码基线：`ee99d36b24`（R211 docs；R211 源码 `cce937e4f5`；上一笔 WB beta73 发布提交 `78f3e0ae9b`）
皮肤：`2.0.0~rc166`（不变） · dune-control：`1.0.14`（不变） · FilteredMovies：`1.6.7` + 补丁 `0007`（不变） · Kodi 补丁：`101.50→102→103→104→105→106→107→108→109→dovi-cmv40-compat`（新增 109 FastVFS ISO 直取） · dune-selftest：`v5.2`（SHA 不变）
cache：`cache/incremental-beta74-20261222/`（清理清单 `cleanup-manifest.txt`，全套门禁日志在该目录）
构建方式：**增量编译**（只重编 kodi 主包，其余 233 个包 stamp 复用；非全量 clean build）

## 一、拉取与代码升级

- GitHub 官方 IP SSH 快进合并 2 个提交（`78f3e0ae9b`→`ee99d36b24`，无分叉）：
  - `cce937e4f5` R211：新增 Kodi 补丁 109（`kodi-109-r211-fastvfs-iso-stream.patch`，7 文件）+ FastVFS harness 回归 + compile_check/smoke 扩展为七补丁/beta74。
  - `ee99d36b24` docs：R211 修复报告与 WB 交接单。
- 代码升级落点：消除蓝光 ISO 播放的 FastVFS + Kodi 内置 `CBlurayIsoCache` 双层缓存、ISO 起播 0.5–1s 阻塞尾预取与大量 worker reset、ActiveAreaDetector 第二路 FastVFS 扫描卡顿，并把 R192 的 PSR15 音频能力 / ActiveArea 跳过 / RenderManager discSource 修复正式并入官方补丁序列；MKV 与非 FastVFS 源行为不变。
- 版本单点 `options` 由 upstream 升至 `DUNE_RELEASE_TAG="1.0.1R1beta74"`；新增 `release-notes-1.0.1R1beta74`，首行 beta74、正文含 R211/R209/R210 说明。
- 未重复应用 R192 旧补丁（交接单 §一.2 明确禁止），仅按 101.50→109→dovi 序列执行。

## 二、增量编译清理策略（关键）

- 清理前证据留档 `cache/incremental-beta74-20261222/cleanup-manifest.txt`。
- 用户本轮要求「增量编译」：保留整个 `build.DuneHD-Amlogic-ng.arm-21` 构建树，只删除 kodi 主包旧解压目录 `build/kodi-e0614d7a6713369bbcfe42152223f1cdaec3dbf1`（446M）与其 stamp `image/.stamps/kodi`，强制 kodi 从干净基线重新解包并应用全套补丁。
- 依据：补丁 109 改到 `DVDInputStreamFile/Bluray`、`ActiveAreaDetector`、`RenderManager`、`StreamFast/CurlBuffer` 等二进制代码，交接单明确要求 clean 重编 `kodi.bin`、禁止复用 beta73 产物。
- 保留：其余 233 个包 stamp 全部复用（含皮肤 rc166、dune-control 1.0.14、FilteredMovies 0007、selftest v5.2）；`sources/` 基线 tar `kodi-e0614...tar.gz`（40M）保留；ccache 保留。
- 效果：比全量 clean build（beta73 1h35m）显著加快，release 增量仅 15m24s。

## 三、编译

| 步骤 | 结果 |
|---|---|
| release 增量编译 | rc=0，15m24s，文件系统 236.08MB；补丁按序应用 101.50→109→dovi-cmv40-compat，零 fuzz、零 `.rej`/`.orig` |
| kodi.bin | 从干净基线重编，SHA256 `3e8b39d7...51cc8`（beta73 为 `dc759789...651b`，**确认重编、未复用**）；含 109 五个关键字符串 |
| mkimage | rc=0，1m20s，生成 beta74 tar/img.gz/system/kernel |

补丁 109 五个关键字符串（`strings kodi.bin`）：全部命中——
`skip Bluray ISO cache` / `ISO direct-range mode active` / `skipping ISO/UDF active-area scan` / `full decoder set; HDMI sink aud_cap valid=` / `direct=%llu direct_fail=%llu`。

## 四、安装树/镜像校验

- `release-notes` 首行 `1.0.1R1beta74（皮肤 2.0.0~rc166，dune-control 1.0.14，dune-selftest v5.2）`，正文含 R211 段，与版本单点 `DUNE_RELEASE_TAG` 一致。
- skin rc166（本轮未改皮肤文件，复用 beta73 产物）；`DialogVolumeBar.xml` 仍为 `$INFO[Player.VolumePercent]%`（R209 能力不回退）。
- dune-control 1.0.14、FilteredMovies 0007、selftest v5.2 沿用 beta73 产物，未回退。
- 镜像内 kodi.bin ABI 门禁 `PersistSettings=0x12887d8`（beta73 为 `0x1288d40`；补丁 109 改动代码结构，地址变化符合预期）。

## 五、构建后门禁（全绿）

| 门禁 | 结果 |
|---|---|
| compile_check_all | rc=0，七补丁（含 109）零 fuzz，受检 C/C++ 文件全过 |
| verify-kdk --strict | errors=0 warnings=0 muted=0 PASS |
| skin_audit.py | 全部通过（focus 203 项失败 0） |
| verify-skin-clean.py | PASS（字符串无死项、版本一致、include 58 / media 117、kdk-ignore 0） |
| skin_button_contract.py | PASS 78 checks |
| smoke-test-dune | PASS=436 FAIL=0 SKIP=29（beta74 新增 33d/30u 断言已纳入；beta73 为 434） |
| lint.sh -v ×2 | FAIL=0 SKIP=0（含 aarch64 ASan 8 组） |
| asan-aarch64.sh ×2 | PASS 8 组参数 |
| FastVFS harness 内置 | PASS=68 FAIL=0（含 ISO 直取、延迟 Worker、远端随机块直取不 reset、MKV 尾预取保留等断言） |
| FastVFS harness 独立 | PASS=42 FAIL=0 |
| verify-kodi-bin.py（ABI） | PASS `PersistSettings=0x12887d8` |

门禁异常闭环：smoke 首跑出现 1 项 FAIL「固件包缺失」——mkimage 前跑，镜像尚未生成；mkimage 后重跑即 PASS=436 FAIL=0。非代码问题。本轮 lint 直接用系统默认 sysroot（`/usr/aarch64-linux-gnu`），未复现 beta73 那次误传 `AARCH64_SYSROOT` 的环境问题。

## 六、产物与发布

| 产物 | 大小 | SHA-256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta74.tar` | 258M | `6d5af90c1a45a3c6ff2b799e48f4709a530fde3f35052a7ffb536f44f4ee612c` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta74-Generic.img.gz` | 236M | `b154e3ac29ad3a61dfcc730e5ccf093664555eb0aae4a7b2d8eb21a68fb26ac8` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta74.system` | 237M | — |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta74.kernel` | 19M | — |

发布同步（2026-12-22）：
- **站点** `/workspace/firmware-site`：下载链接、tar/img.gz SHA、标题、徽章、日期、日志路径全部 beta74；`index.html` / `log-paths.html` 重生成；beta73 旧下载链接与旧 SHA 均为 0；selftest v5.2 描述与 SHA 保持（脚本未升级）。
- **镜像包入下载区**：tar / img.gz / 各自 .sha256 复制到站点，SHA 三方一致（构建产物 / 站点文件 / 页面）。
- **更新日志** `/workspace/DuneHD-ProVision4K-更新日志.md`：新增 beta74 段（用户视角、去 AI 味，讲打开快/播放顺/该出声，不写补丁与编译细节），beta73 归档；顶部版本口径、beta67/beta58 提示、版本对应关系同步。
- **真机回归矩阵** `DuneHD-真机回归矩阵.md`：扩到 22 条，新增第 22 条 R211 ISO/MKV 验收。

## 七、范围补充说明

- 本轮按用户指令完成：拉取最新 → 增量编译 → 发布（站点/更新日志/矩阵）→ 回执 → 推送源码。
- **未处理 DuneRemote APK**（用户红线：只搞固件、不搞 APK）。
- **未改 selftest v5.2**（脚本本轮未升级，SHA 与检查项不变）。
- 真机验收待用户执行：重点交接单 §二 第 2–6 条——ISO 双层缓存消除（日志出现 `skip Bluray ISO cache`、无 `CBlurayIsoCache` 统计）、起播加速（39/59/91GB ISO 对比旧 4.5–7.8s、出现 `ISO direct-range mode active`、无 `tail prefetch ok mode=iso`）、播放不卡顿（无第二路 ActiveArea FastVFS、批量 worker reset 明显下降）、PSR15 有声（`full decoder set; HDMI sink aud_cap valid=`）、MKV 回归（保留 `tail prefetch ok mode=mkv/video`），以及 R209/R210/beta72 回归矩阵（矩阵第 21、22 条）。

> 本回执为构建事实记录，重要决策请经专业人员核验；固件为 beta 版，稳定后再发布 1.0.1R1。
