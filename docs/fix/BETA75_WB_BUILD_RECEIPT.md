# beta75 构建回执（WB · R212/R213/R214，增量编译）

日期：2026-12-22
版本：`1.0.1R1beta75`
源码基线：`1c0686dcb2`（R214 源码；R212 源码 `ebc4074b22`，R213 docs `4e27965437`，docs 重写 `286518382c`；上一笔 WB beta74 发布提交 `3b783e154f`）
皮肤：`2.0.0~rc166`（不变） · dune-control：`1.0.14`（不变） · FilteredMovies：`1.6.7` + 补丁 `0007`（不变） · Kodi 补丁：`101.50→109+dovi`（不变） · dune-selftest：`v5.3`（R214 后 SHA `0d839cfb...48275`）
cache：`cache/incremental-beta75-20261222/`（清理清单 `cleanup-manifest.txt`，全套门禁日志在该目录）
构建方式：**增量编译**（重装 dune-features / opentee_linuxdriver / kodi 三个脚本包，其余包复用）

## 一、拉取与代码升级

- GitHub 官方 IP SSH 快进合并 4 个提交（`3b783e154f`→`1c0686dcb2`，无分叉）：
  - `286518382c` docs：重写 README 与 FastVFS/Emby 工具文档历史口径。
  - `ebc4074b22` R212：v5.2 日志降噪（device-guard STATUS_FALLBACK、dovi-loader vendor 守卫）+ selftest v5.3。
  - `4e27965437` R213：站点四页文案重写（生成 `docs/site/r213/index.html` 与 `log-paths.html` 成品）。
  - `1c0686dcb2` R214：无 EDID 字体兜底（aml-wait-for-dispcap.sh + kodi.sh）+ selftest 加 R214 检查 + smoke 断言。
- 版本单点 `options` 由 upstream 升至 `DUNE_RELEASE_TAG="1.0.1R1beta75"`；新增 `release-notes-1.0.1R1beta75`，首行 beta75、正文含 R212/R214。
- 代码升级落点：开机日志降噪（device-guard 只读阶段写失败、dovi-loader vendor 挂载报错）、无 EDID 时 Kodi 字体兜底（约 90s 后写 1080p60 disp_cap，EDID 恢复后自动清除重启）、selftest v5.3 降噪与新检查。Kodi 补丁与皮肤未改。
- DuneRemote v1.3.9 APK 按用户红线「只搞固件、不搞 APK」未处理（R214 交接单亦约定由用户自行提交 Release）。

## 二、增量编译清理策略

- 清理前证据留档 `cache/incremental-beta75-20261222/cleanup-manifest.txt`。
- 用户本轮要求「增量编译」：保留整个 `build.DuneHD-Amlogic-ng.arm-21` 构建树，只删除 dune-features / opentee_linuxdriver / kodi 三个包的 `image/.stamps/<pkg>/install_target`，强制这三个包重装。
- 依据：本轮改动均在脚本（device-guard.sh / dune-selftest.sh / dovi-loader.sh / kodi.sh / aml-wait-for-dispcap.sh），交接单明确「无需重编 kodi.bin」。
- 保留：其余 230+ 包 stamp 全部复用；`sources/` 与 ccache 保留。

## 三、编译

| 步骤 | 结果 |
|---|---|
| release 增量编译 | rc=0，14m52s，文件系统 236.08MB，无报错 |
| kodi.bin | **注意**：删 kodi 的 install_target stamp 后，build 系统重新走了一遍 kodi 的 configure/compile，kodi.bin SHA 由 beta74 的 `3e8b39d7...51cc8` 变为 `52d2949f...654a70`。补丁 109 五个关键字符串仍全部命中，ABI 门禁 PASS 且地址不变（`PersistSettings=0x12887d8`，与 beta74 一致）——说明代码逻辑未变，重编为同源码重建，非功能性变更。 |
| mkimage | rc=0，1m16s，生成 beta75 tar/img.gz/system/kernel |

补丁 109 五个关键字符串（`strings kodi.bin`）：全部命中——
`skip Bluray ISO cache` / `ISO direct-range mode active` / `skipping ISO/UDF active-area scan` / `full decoder set; HDMI sink aud_cap valid=` / `direct=%llu direct_fail=%llu`。

## 四、安装树/镜像校验

- `release-notes` 首行 `1.0.1R1beta75（皮肤 2.0.0~rc166，dune-control 1.0.14，dune-selftest v5.3）`，正文含 R212/R214 段。
- 脚本实际安装路径为 `/usr/lib/coreelec/`（非交接单 §一举例的 addons 路径），按实际路径核对：
  - `dune-selftest.sh`：`SELFTEST_VER="5.3"`，R214 检查 2 处，SHA `0d839cfb...48275`（与源码一致）。
  - `device-guard.sh`：`STATUS_FALLBACK` 5 处。
  - `dovi-loader`（`/usr/lib/coreelec/dovi-loader`）：vendor 守卫 3 处。
  - `aml-wait-for-dispcap.sh`：`FALLBACK_MARK` 5 处（R214 无 EDID 兜底）。
  - skin rc166、dune-control 1.0.14、FilteredMovies 0007、音量 `$INFO[Player.VolumePercent]%` 均未回退。
- **selftest SHA 差异说明**：交接单 R212/R213 写的 v5.3 SHA 是 `9ccc348e...664309`（R212 阶段）；R214 又加了「disp_cap 兜底 R214」检查，源码 SHA 变为 `0d839cfb...48275`。站点分发与页面标注统一采用 R214 后的实际值 `0d839cfb...48275`，三处（源码 / 安装树 / 站点文件）一致。

## 五、构建后门禁（全绿）

| 门禁 | 结果 |
|---|---|
| compile_check_all | rc=0，七补丁（101.50→109）零 fuzz，受检 C/C++ 文件全过 |
| verify-kdk --strict | errors=0 warnings=0 muted=0 PASS |
| skin_audit.py | 全部通过（focus 203 项失败 0） |
| verify-skin-clean.py | PASS（字符串无死项、版本一致、include 58 / media 117、kdk-ignore 0） |
| skin_button_contract.py | PASS 78 checks |
| smoke-test-dune | **PASS=438 FAIL=0 SKIP=29**（R212/R214 新断言已纳入；beta74 为 436） |
| lint.sh -v ×2 | FAIL=0 SKIP=0（含 aarch64 ASan 8 组） |
| asan-aarch64.sh ×2 | PASS 8 组参数 |
| verify-kodi-bin.py（ABI） | PASS `PersistSettings=0x12887d8`（与 beta74 一致） |

门禁异常闭环：本轮按「先 mkimage 再 smoke」顺序执行，未出现 beta73/beta74 那次 smoke「固件包缺失」的 FAIL。lint 用系统默认 sysroot，未复现误传 `AARCH64_SYSROOT` 的环境问题。

## 六、产物与发布

| 产物 | 大小 | SHA-256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta75.tar` | 258M | `af9bad1a33e40972df822ca51a1cc333394e7fd97128cdd4208597f650d4d0ea` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta75-Generic.img.gz` | 236M | `8db9208d3f52e5cd69637e08f88a98174f40c286df2de1a0d53d5046d43d8d01` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta75.system` | 237M | — |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta75.kernel` | 19M | — |

发布同步（2026-12-22）：
- **站点源切换**：R213 交接单产出重写稿 `docs/site/r213/index.html` / `log-paths.html`（去口语化、历史状态统一、去明文弱口令、v5.3、矩阵 22 条、dovi5 路径修正）。本轮以该稿为基底升级为 beta75 发布版，覆盖站点 `index.html` / `log-paths.html`。
- **站点 beta75 升级**：标题/hero/下载链接/SHA/交付表/更新日志/功能总览/决策树/日志路径全部 beta75；`beta75=R212/R214` 口径；#highlights 新增 beta75 段、beta74 改历史；写入实际镜像 SHA；selftest SHA 统一为 `0d839cfb...48275`。
- **自检脚本分发**：站点 `dune-selftest.txt` 替换为源码 v5.3（R214 后），SHA 实算 `0d839cfb...48275`，与页面标注一致。
- **镜像包入下载区**：tar / img.gz / 各自 .sha256 复制到站点，SHA 三方一致（构建产物 / 站点文件 / 页面）。
- **build.py**：R213 之前的旧生成器，运行会覆盖静态稿，已在文件头加显著说明「保留存档、发布前勿执行」，站点源以 R213 静态 HTML 为准。
- **更新日志** `/workspace/DuneHD-ProVision4K-更新日志.md`：新增 beta75 段（用户视角、去 AI 味，讲开机日志/字体/自检，不写补丁与编译细节），beta74 归档；顶部版本口径与版本对应关系同步。
- **真机回归矩阵** `DuneHD-真机回归矩阵.md`：扩到 23 条，新增第 23 条 R212/R214 验收。
- 发布一致性核验：站点 index/log-paths 无 `beta74`/`v5.2`/旧 selftest SHA/`fa2d0ae5`/`全部 20 条`/`设计红线延续` 等旧口径；五个 tab 锚点齐全、sharecode 外链保留、内联 JS `node --check` 通过。rc138 仅存于 beta61 历史章节（当时皮肤升级事实），非当前口径。

## 七、范围补充说明

- 本轮按用户指令完成：拉取最新 → 按文档处理 R212/R213/R214 → 增量编译 → 发布上线 → 回执 → 推送源码。
- **DuneRemote v1.3.9 APK 未处理**（用户红线：只搞固件、不搞 APK；R214 交接单约定用户自行提交 Release）。
- **未改 Kodi 补丁序列 / 皮肤 / dune-control / FilteredMovies**（本轮为脚本与站点变更）。
- 真机验收待用户执行：重点交接单 §二与矩阵第 23 条——启动日志无 device-guard/dovi-loader 报错、`Loaded 12 TTF` 无 `ProbeResolutions failed`、无 EDID 场景约 90s 后字体兜底且接电视后自动清除、selftest v5.3 无 FAIL（WiFi CN/字体/旧日志跳过），以及 R211 ISO/MKV（矩阵第 22 条）与 R209/R210、beta72 回归。

> 本回执为构建事实记录，重要决策请经专业人员核验；固件为 beta 版，稳定后再发布 1.0.1R1。
