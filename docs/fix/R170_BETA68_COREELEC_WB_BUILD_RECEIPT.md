# beta68 / R170 CoreELEC 源码交接与 WB 编译回执

日期：2026-12-20  
移交对象：WB（构建机 + 发布站点 + 真机验收）  
移交方：当前开发/审计环境（无交叉构建镜像、无真机）

## 一、结论（先看这里）

- **CoreELEC 源码：已修复、已提交、已推送**。远端 `coreelec-21-cpm` 当前基线为 `88ed7be259`（R170）；本回执文档随后作为独立 docs 提交推送，以远端 HEAD 为准。
- **DuneRemote App：已修复、源码已推送、Release APK 已构建并发布到 GitHub 二进制目录**。源码在远端分支 `duneremote-app`，最新提交 `42f2340a66`，标签 `DuneRemote-v1.3.5`；版本 `1.3.5 (17)`，APK 与更新日志见 `DuneRemote/apk/`（第三节）。
- **请 WB 执行**：拉取 `coreelec-21-cpm` 最新提交 → 清理并重新编译 beta68 固件（Kodi 补丁与 `skin.bluray` 均已更新，不能沿用 R165 的 beta68 旧镜像/旧 SHA）→ 跑完构建后门禁 → 归档产物 SHA 与原始日志 → 更新发布站点与更新日志 → 按第五节真机验收。
- **注意**：DuneRemote APK 是独立 Android 应用，当前 CoreELEC 源码树没有把 APK 打包进固件镜像；**APK 与更新日志已推送到 GitHub 二进制目录 `DuneRemote/apk/`（`duneremote-app` 分支，标签 `DuneRemote-v1.3.5`），WB 发布站不需要再挂出 App APK**。

## 二、源码与提交信息

### 2.1 CoreELEC 固件仓库

- 仓库：`github-dune:bike3097/dunehd-provision4k-firmware.git`（GitHub `bike3097/dunehd-provision4k-firmware`）
- 分支：`coreelec-21-cpm`
- 已推送基线：`88ed7be259f62e2a8bc23d96c16ba5f824c761df` — `fix(R170): Emby 边车路径校验 + 皮肤未启用插件兜底（rc142）`
- 相关文档提交：`5e003907f5`（新增回执）、`2b5b363e97`（更新 App v1.3.4）、`6d98652f19`（WB 回填构建结果与门禁日志）、`36948f9aed`（合并远端回执与本地更新）、`9b79d1503d`（文档一致性修正）；当前远端 HEAD 以 `git ls-remote origin refs/heads/coreelec-21-cpm` 为准。
- 自上次 WB beta68 构建（R165 合并后构建，基线 `96a55a4ba4` 左右）以来的源码变更：
  - `d839588442` R166：移除 `EmbyFile.cpp` 未使用的 `ToLower`，消除编译警告；
  - `aacb9055e7` R167：Emby/Jellyfin addon Python 全家桶修复并纳入门禁；
  - `d0be55036e` R168：新增 Emby 独立设置菜单与同步/扫描实时进度；
  - `a24066a3c1` R169：Emby `WatchServerScan` 并发/状态覆盖修复 + kdk 皮肤全量清零（rc141，muted 531→6）；
  - `88ed7be259` R170：Emby 边车路径校验（拒绝 `.Vprj/.edl/.txt/.chapters.xml` 等，避免 PlaybackInfo 500 噪声）+ 皮肤 `System.HasAddon` 全部改 `System.AddonIsEnabled` 并补原生兜底（rc142）。

### 2.2 DuneRemote App 仓库

- 仓库：同上；分支：`duneremote-app`
- 最新提交：`42f2340a66` — `Fix DuneRemote v1.3.5 current-session log export and publish APK`（标签 `DuneRemote-v1.3.5`；包含前序 `e7147964d1` 的 v1.3.4 与 `0abefa72c1` 的 v1.3.3 全部修复与完整源码）
- 提交内容：`DuneRemote/` 完整源码（含 `app/libs/json-20240303.jar`、`config/detekt/detekt.yml`、全部测试、`README.md`、`docs/` 报告与 `apk/`：APK + `CHANGELOG.md`），不含 keystore/签名密钥/构建产物。
- 已在干净 worktree（`origin/duneremote-app` @ `42f2340a66`）执行 `:app:testDebugUnitTest :app:detekt`：**BUILD SUCCESSFUL**，**58/58** 个测试全部通过（0 fail / 0 skip），Detekt **0 issues**。
- 本轮 App 修复摘要：
  1. `LocalLogWriter` 并发计数竞态：先 `pending++` 再入队、失败回滚，修复 `flush/stop` 提前返回丢日志；
  2. 主线程启动/日志阻塞：移除 `onCreate`/构造器 `mkdirs`，写线程才建目录；`write()` 只入队轻量 `LogRecord`，时间格式化/堆栈展开/落盘全部移到写线程；
  3. 补充测试：1200 条并发日志完整性、4000 个并发请求 ID 唯一连续、BlockHound 日志启动/入队与监控页流程用例；
  4. v1.3.4 日志改为 Kodi 风格：每次进程启动把上一次 `dune-remote.log` 归档为 `dune-remote.old.log`，重新生成新的 `dune-remote.log`；运行中超过 2 MB 也滚动归档为 old（只保留一份 old）；启动时清理旧版 `dune-remote.log.1`~`.N`；
  5. **v1.3.5 修复日志分享/导出误发 old 日志**：`LogExport` 改为 `ACTION_SEND` 单文件，只发送当前会话 `dune-remote.log`（`ClipData` + 读权限），old 日志保留本地不随分享；设置页大小改为当前日志；新增回归测试。
- App 质量门禁：单测 **58/58 PASS**；Detekt **0 issues**；LintDebug 任务成功 0 issue；Release 构建成功，APK v2 签名验证通过。

## 三、App 配套产物（已由本机产出并推送到 GitHub 二进制目录）

| 项目 | 值 |
|---|---|
| APK 文件 | `DuneRemote-v1.3.5.apk`（GitHub：`duneremote-app` 分支 `DuneRemote/apk/DuneRemote-v1.3.5.apk`，标签 `DuneRemote-v1.3.5`） |
| 版本 | package `com.dunehd.remote`，versionCode `17`，versionName `1.3.5`，minSdk 26 / targetSdk 37 |
| 大小 / 签名 | 2,259,576 字节（约 2.2 MB）；APK Signature Scheme v2 验证通过；证书 CN=Dune Remote（SHA-256 `e74864fbf5df744852fdf2b0c6f697388d0fca27bc582a944dd8e9b8b2644a19`） |
| APK SHA-256 | `38e778eded9981e1671c0a40b89e6addd5318fc9ddcdd88584348fcfc7d7f741` |
| 更新日志 | `DuneRemote/apk/CHANGELOG.md`（GitHub 二进制目录内，含 v1.3.5 及历史版本说明） |
| App 详细报告 | `DuneRemote/docs/v1.3.5-日志分享导出仅当前会话修复报告.md`（并保留 v1.3.4/v1.3.3 报告，均在 `duneremote-app` 分支） |
| 分发方式 | **GitHub 二进制目录分发，不需要 WB 网站挂出 APK** |

> 若 WB 自行从 `duneremote-app` 重编 App APK，请核对 versionCode 17 / versionName 1.3.5，并确认使用发布签名；本机已构建产物可直接作为发布候选。

## 四、WB 编译 beta68 操作清单与验收口径

### 4.1 拉取与核对源码

```bash
git fetch origin coreelec-21-cpm
git checkout coreelec-21-cpm
git pull --ff-only origin coreelec-21-cpm
git log -5 --oneline --decorate
```

确认 HEAD 包含：
- `88ed7be259 fix(R170): Emby 边车路径校验 + 皮肤未启用插件兜底（rc142）`
- 本回执 docs 提交（标题 `docs(R170): add beta68 CoreELEC WB build receipt`）

如果构建工作区有旧 build/stamps/sysroot 缓存，请按既有 WB 流程 **clean 重建 Kodi 包与皮肤包**（至少清理 `kodi` 的 build/stamps/sysroot 中旧 `kodi.bin` 与已解包补丁，避免 R170 补丁未生效）。

### 4.2 本轮构建必须覆盖的变更

| 组件 | 变更 | 构建检查点 |
|---|---|---|
| Kodi 21 + `kodi-102-native-emby.patch` | R166 移除 ToLower；R169 `EmbyService` StopServerScanWatcher；R170 `NormalizeEmbyPlayItemId` + `ClassifyEmbyPath`/`CEmbyFile::Open` 校验（EmbyFile.cpp hunk 342 行） | `patch` 应用 **0 fuzz**；构建日志出现 `Emby/EmbyFile.cpp.o`、`EmbyService.cpp.o` 实际编译；产物含 `CEmbyFile::Stat`、`CEmbyFile::Exists` 及字符串 `ignoring non-playable Emby path`；ABI 门禁 PASS（按 R164 口径归档） |
| 皮肤 `kodi-theme-bluray` | R169 kdk 清零（rc141）；R170 全皮肤 `System.AddonIsEnabled` + 原生兜底（rc142） | 镜像内 `addon.xml` 版本为 `2.0.0~rc142`；皮肤包实际重打包，不能沿用旧 rc141/rc140 产物 |
| Emby/Jellyfin addon Python 脚本 | R167 Python 全家桶修复 | 进入镜像/安装包；`scripts/lint.sh -v` Python 项通过 |
| 默认配置/服务/脚本 | R168 Emby 独立设置菜单、同步/扫描进度相关（若构建包含配置/脚本/皮肤） | 启动后设置页出现 6 分类与 Emby 独立菜单；扫描时进度实时刷新 |

### 4.3 构建命令与构建后门禁

构建命令沿用 WB 现有 beta68 流程（参考上一份回执 `docs/audit-R165-merge-and-rebuild-20261219.md` 的 `scripts/image release` + `scripts/image mkimage`，完整 clean build），本回执不改变构建入口。要求保存原始输出日志到 WB 日志目录或 `docs/fix/logs/`。

构建完成后在构建机执行并归档：

| 命令 | 通过口径 |
|---|---|
| `bash tools/emby-r146/compile_check_all.sh` | 不能 0/0 假通过；按脚本输出要求全部通过（R165 为 16/16；R170 构建机实测 **19/19**），归档原始日志 |
| `bash scripts/lint.sh -v` | 构建机（有 aarch64 工具链）期望 **FAIL=0 SKIP=0**；本机无交叉工具链时结果为 FAIL=0 SKIP=1 |
| `bash scripts/verify-kdk` | kdk 3.4.0 / Kodi omega / skin.bluray：**errors=0 warnings=0 muted=6 PASS** |
| `python3 scripts/skin_button_contract.py` | **PASS（78 checks）** |
| `bash scripts/smoke-test-dune` | 源码基线 **PASS=285 FAIL=0 SKIP=112**（112 为无镜像的镜像级判据）；有镜像构建产物后这些镜像级项应尽量全部 PASS，若仍 SKIP 必须逐条注明原因，并归档完整日志 |
| `bash tools/emby-r146/run_tests.sh` | Emby 单测期望 **PASS=70 FAIL=0**（R169 基线值；以脚本实际输出为准并归档） |

### 4.4 镜像产物与发布站

1. 归档 `target/*.tar`、`*.img.gz` 的文件大小与 SHA-256，并归档 `run` 日志、smoke 日志、kodi 编译日志。
2. **禁止沿用 R165 的 beta68 哈希**：上次 beta68（R165 基线）产物 tar `5fef3dc12c43e87dffb5ebab2323f4852e7bdfc80dae7dc3fc24708596ae5e3b` / img.gz `d62870617d215e4e979e30270c862a364e8d70853d701bbfd4f861460188166e` 不包含 R166–R170 修复，必须重新构建并替换发布站 SHA 与下载链接。
3. 检查镜像 SYSTEM 内 `os-release` 为 `VERSION="1.0.1R1beta68"`（或 WB 当前 beta68 版本标签），皮肤 `2.0.0~rc142`，Kodi `kodi.bin` 新符号/新字符串存在。
4. 更新站点 `build.py`/`index.html`/更新日志：补充 beta68 相对 beta67 的 R166–R170 变更说明；**配套 App v1.3.5 APK 已由 GitHub 二进制目录 `DuneRemote/apk/` 分发，WB 站点无需挂出**。
5. 保留 `selftest` 版本与 SHA 一致；线上 tar 流式 SHA 与本地一致。

## 五、真机验收（WB / 用户侧）

### 5.1 beta68 固件

1. 设置页：6 分类布局正常，Emby 独立设置菜单可进入；登录/同步/扫描进度展示正常；扫描运行中再触发登录/同步时，进度不被旧 watcher 覆盖。
2. 播放 Emby 片源（如 `14523`）：日志不再出现成组 `PlaybackInfo failed for 14523.Vprj/.edl/.txt/.chapters.xml` / `failed to resolve Emby playback URL for ...`；`.iso` 与纯 itemId 播放保持正常。
3. 皮肤禁用 `script.dune-control` 或 `plugin.video.filteredmovies` 后按 OSD 对应按键：无 `ExecuteAsync - Not executing non-existing script` 报错，上一集/下一集/选集/停止/字幕/音轨回退原生动作可用。
4. kdk 皮肤中文/英文字体正常，无 `Fontset not found`；slider/progress/壁纸预览等 R169 修复项样式无异常；R167 Emby/Jellyfin addon Python 功能无回归。
5. 检查 `/storage/.kodi/temp/kodi.log` 与 `journalctl -b -u kodi` 无本次修复引入的新错误。

### 5.2 DuneRemote v1.3.5 App

1. 连接 beta68 盒子，长视频/大 ISO（>5 秒打开）不再误报 `Player.Open` 超时；`playeridle`/起播后状态正确。
2. 切到非监控 Tab 或后台后，不再 1.5 秒持续拉 36 个 labels/TinyPPI；回到监控页恢复刷新；播放中/空闲节奏正常。
3. 断开 9090 WebSocket 后指数退避（2→4→8→16→30 秒），仅首次 WARN；冷启动连接失败后可自动重连，重连成功关闭错误提示。
4. 日志归档与导出：完全退出并重新打开 App 后，`dune-remote.log` 只含本次启动日志、`dune-remote.old.log` 保存上一次启动日志，旧版 `.1`~`.3` 编号备份已清理；点击「导出运行日志」**只发送当前会话 `dune-remote.log`**（不是上一份 old），本地 old 保留备用；确认日志完整（不再因 `pending` 竞态丢尾日志），连续操作/切后台/退出无卡死、无 ANR。
5. 真机 LeakCanary/Shark：安装 Debug 包可运行 LeakCanary 检查；需要 HPROF 堆分析时导出 Android HPROF 后执行 `./gradlew :app:sharkAnalyze -Pheap=/path/to/heap.hprof`（本环境无设备，未做运行期堆分析）。

## 六、WB 回执填写栏（编译完成后回填）

| 项 | WB 填写 |
|---|---|
| 构建机 / 时间 | WB 构建机 / 2026-12-20 13:21–13:41 CST |
| 拉取的 `coreelec-21-cpm` commit | `5e003907f5`（含 R166–R170 全部提交；与源码基线 `88ed7be259` 相比其后仅为 docs/回执提交，固件源码一致） |
| `scripts/image release` RC / `mkimage` RC | 0 / 0（327/327 DONE，0 FAILED，CCACHE_DISABLE=1） |
| Kodi 补丁应用（0 fuzz）/ `EmbyFile.cpp.o` 编译 | 0 fuzz、无 `.rej`；`EmbyFile.cpp.o`/`EmbyService.cpp.o`/`GUIDialogEmby.cpp.o` 实际编译；R166 的 `ToLower defined but not used` 警告已消失（0 次） |
| `compile_check_all.sh` 结果 | 19/19 通过 |
| `lint.sh -v` 结果（FAIL/SKIP） | FAIL=0 SKIP=0 |
| `verify-kdk` 结果（errors/warnings/muted） | errors=0 warnings=0 muted=6 PASS |
| `skin_button_contract.py` 结果 | PASS（78 checks） |
| `smoke-test-dune` 结果（PASS/FAIL/SKIP 及 SKIP 原因） | PASS=402 FAIL=0 SKIP=29；明细见 `docs/fix/logs/R170/smoke.log`：28 条为 bluray 皮肤不依赖 skinshortcuts/角标自带等合理 SKIP，1 条为未提供 `DUNE_FM_TARBALL` 源码包归档跳过；R168/R169/R170 断言全 PASS |
| `run_tests.sh` 结果 | PASS=70 FAIL=0 |
| 镜像 tar SHA-256 / 字节数 | `0266ffac6a88ca60567d0b0c7d7f694b1504dc7e4526c59f95bbf2f8f6fb8955` / 270561280 |
| 镜像 img.gz SHA-256 / 字节数 | `079a4b081c9ac59fad240b18992b5c4f0aaa921e7d5c1c4b92b24dc098d2f35d` / 247125672 |
| `kodi.bin` 符号/字符串校验 | ABI 门禁 PASS（PersistSettings=0x12866c0 size=2576, D2=0x12895d8 size=1328，不同址非零）；产物内 `CEmbyFile::Stat`/`CEmbyFile::Exists`/`GetLibraryScanStatus` 符号与 `ignoring non-playable Emby path` 字符串存在；MD5 `9c4361de…`（与 R165 `6f9b4e0b…` 不同） |
| 皮肤版本 `2.0.0~rc142` 校验 | 镜像内 `addon.xml` version=`2.0.0~rc142`；`customEmby.xml` 存在；`AddonIsEnabled` 6 处；无 `System.HasAddon` 残留 |
| 站点/更新日志/App 分发 | 站点 build.py 两个产物 SHA 已替换、index.html 已重生成、线上流式 SHA 回读一致；更新日志 beta68 段补 R166–R170 用户视角说明（Emby 菜单/进度/边车校验/皮肤兜底）；**App v1.3.5 APK 与更新日志已推送 GitHub 二进制目录 `DuneRemote/apk/`（`duneremote-app` @ `42f2340a66`，标签 `DuneRemote-v1.3.5`），WB 站点无需挂出** |
| 真机验收结论与遗留问题 | 构建机无法覆盖，需用户真机按第五节验收（Emby 菜单/进度/边车日志/皮肤兜底/字体）；遗留：B3 片目 15037 probing、B4-1/2 无害告警与裸 IP 端口，见 R170 修复文档第四节 |

补充门禁归档：`compile_check_dvl5.sh` 2/2、`fastvfs-harness` 36/36，原始日志见 `docs/fix/logs/R170/`（含 `release-build.log`）。

## 七、限制说明（不虚报）

- 本机无 CoreELEC 交叉工具链与构建镜像，无法产出/验证固件镜像；本机离线结果：`lint.sh -v` FAIL=0 SKIP=1、`smoke-test-dune` PASS=285 FAIL=0 SKIP=112、`verify-kdk` errors=0 warnings=0 muted=6 PASS、`skin_button_contract.py` PASS 78 checks。
- 本机无 Android 真机/AVD：DuneRemote v1.3.5 已完成 **58/58** 单测、Detekt 0、LintDebug 0 issue、Release 构建与 v2 签名校验；真机运行期验证（包括日志导出当前会话、LeakCanary 报告与 Shark HPROF 分析）由 WB/用户侧完成。
- LitmusKt 仍为实验性 GitHub 项目、无 Maven 制品，本轮 App 并发门禁由 Lincheck 2.39 + 并发压力用例承担，详见 `DuneRemote/docs/v1.3.3-最后一次全家桶复测与修复报告.md` 与 `DuneRemote/docs/v1.3.4-日志按启动归档-old修复报告.md`、`DuneRemote/docs/v1.3.5-日志分享导出仅当前会话修复报告.md`。
