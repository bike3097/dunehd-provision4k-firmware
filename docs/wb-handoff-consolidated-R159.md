# WB 统一待办交接汇总（R145–R159 整合版）

日期：2026-12-19

交接对象：WorkBuddy（构建机 + 真机）

代码基线：`coreelec-21-cpm` 分支 `60ac212a64`（含 R156/R157/R158/R159 修复，工作区另有本汇总文档提交）

整合来源：`docs/wb-full-sweep-handoff.md`、`docs/wb-test-fix-R145-fastvfs.md`、`docs/wb-handoff-R147-native-emby.md`、`docs/wb-handoff-R153-known-issues.md`、`docs/fix/R156_QUICK_OP_FREEZE_AUDIT.md`、`docs/fix/R157_FULL_SOURCE_AUDIT_FIX.md`、`docs/fix/R158_WIZARD_SSH_SMB_LAYOUT.md`、`docs/fix/R159_UPSTREAM_SOURCE_AUDIT.md`

> 本文件是交给 WB 的唯一执行总入口；旧文档保留作细节参考。若旧文档与本文件冲突，以本文件为准，尤其是 **R151 缓存策略已取代旧 `filecache.buffermode=3` 要求**（现默认 `4`，FastVFS 命中 URL 自动旁路 Kodi `CFileCache`）。

---

## 0. 执行摘要与状态口径

### 0.1 本地已完成并提交（WB 只需纳入构建与验收）

| 轮次 | 本地修复/交付 | 本地验证 |
|---|---|---|
| R145 / R150 / R151 | 原生内置 FastVFS 2.2.0；SMB/NFS 保留 Kodi 原生缓存；默认 `filecache.buffermode=4`；FastVFS eligible URL 在 `CFile::Open` 清 `READ_CACHED` 旁路 `CFileCache`；旧 R145 强制值 `3` 一次性迁回 `4` | harness 36/36、内置 26/26；真机待验 |
| R146–R149 | 原生 Emby（非 APK/插件）登录、同步、详情页、收藏/续播、STRM 302/ISO；清密码、分页/溢出/UB/析构等修复；mock 单测固化 | Emby 离线单测 54/54；真机待验 |
| R152 | Kodi 21 `guisettings.xml` v2 扁平格式；默认中文、按键音关、C 区码 4、8080；开机/关机/待机 systemd 顺序修复 | 模板/静态/smoke 通过；真机待验 |
| R154 / R155 | `compile_check_all.sh` 接入；`compile_check.py` 拒绝 0/0 假通过；smoke 34b 回归 | 本机离线通过；构建机 16/16 为 WB 自报，待归档复核 |
| R156 | 快速连续操作卡死修复：皮肤高频 `Skin.SetString` 改窗口内存属性；`script.dune-control` 1.0.7 增加 `flock` 单实例锁、同类命令防抖、停播等待 3s→2s、停播不再写 `guisettings.xml` | smoke 通过；真机快速操作待验 |
| R157 | 自研源码审计修复 4 项：SSH 设置界面关闭后重启不反弹；`dune-rollback.sh` 缺配置可回滚且真实返回码；`dv-tune.sh` dry-run 保存偏好不写 sysfs；`kodi-tmpfs-log` 默认环境文件统一为 `/run/kodi-tmpfs-log.env` | smoke 34c 通过；真机待验 |
| R158 | 首次刷机向导 SSH/SMB 单选按钮补齐字体/白色/`aligny=center`，修复文字偏上 | 真实上游 XML 打补丁良构；真机屏幕待验 |
| R159 | 上游源码审计：CoreELEC-settings `RequestPasskey`/`AuthorizePush` 补 `reply` 形参；`oe.py`/`connman.py`/`system.py` 无效转义 raw 化；media_modules `gw` 与 VIN/V4L2 由本地配置规避 | 真实上游源码打补丁幂等、`compileall -W error` 通过；lint/smoke 通过 |

当前本地基线：`bash scripts/lint.sh -v` 为 `FAIL=0 SKIP=1`（仅 aarch64 交叉 ASan 工具链缺失）；`./scripts/smoke-test-dune` 为 `PASS=262 FAIL=0 SKIP=112`（112 条为无镜像产物时的镜像级 SKIP）。

### 0.2 重要版本边界

- **beta65 已包含 R149–R154 代码**；R155 仅为门禁工具/文档；**R156、R157、R158、R159 尚未进入 beta65 镜像，必须重新完整构建下一版镜像（beta66 或后续版本）才能真机验收。**
- WB 在 beta65 发布说明中自报的构建/符号/`16/16`/smoke 结果，本机无构建产物与 Kodi 基线 tar，**尚未独立复核**，仍需按 P0-02 归档原始日志与产物校验值。
- 本机不具备完整 ARM 构建目录、镜像产物与真机；所有“通过”均为静态/离线/harness/mock 级，不替代构建机与真机签收。

---

## 1. WB 待办总表

### 1.1 P0：必须完成，未闭环不得签收

| ID | 事项 | 现状 / 证据 | WB 动作与验收标准 |
|---|---|---|---|
| **P0-01** | **设备启动与黑屏/无法进入系统定性** | 历史 `boot-1.log` 仅见 `kernel=4.9.269 ... Thu Dec 17 17:51:46 CST 2026`、`kodi_alive=0 crashes=0 boot_status=OK`，时间窗对应 beta58/R141（R142 SQLite SONAME 前），不能作为 beta64/beta65 回归证据；用户反馈当前设备不可操作，R152 等真机验证被阻塞 | 1) 用最新版镜像在可恢复设备复现，保留串口/TTL 与恢复介质；2) 若仍不能进桌面，采集 `journalctl -b -u kodi`（含 `kodi.bin` 动态库错误）、`dmesg`、`/storage/.kodi/temp/kodi.log`、`/etc/os-release`、`uname -a`；3) 若 `libsqlite3.so` 路径错误复现，核对 `--soname=legacy` 与 `readelf -d kodi.bin`；4) 记录全新刷机与 OTA 两条路径都能进入桌面。不能复用旧 beta58 日志。 |
| **P0-02** | **下一版完整构建与构建证据归档（含 R156–R159）** | 本机无构建目录/镜像产物；`smoke-test-dune` 112 条镜像级判据仍 SKIP；`compile_check_all.sh` 本机因缺 `sources/kodi/kodi-e0614*.tar.gz`/`compile_commands.json` 为 exit 3 SKIP | 1) 拉取最新 `coreelec-21-cpm`，执行 `make clean` 与完整 `scripts/image release` + `scripts/image mkimage`，编译 0 error；2) 构建日志必须出现 R159 `post_patch` 的 `[R159] ... 已修复` 且无 `[R159][WARN]`；3) 执行 `bash tools/emby-r146/compile_check_all.sh`，要求 `16/16 通过` 且 exit 0（受检 C/C++ 跳过或 0/0 会直接 exit 1）；4) 归档构建日志、镜像 tar/img.gz sha256/大小、补丁零 fuzz 日志、`compile_check_all` 原始输出；5) 有镜像后重跑 `bash scripts/smoke-test-dune`，镜像级判据必须实际执行，SKIP 仅允许平台不可执行项并逐条注明原因；6) 归档 `lint.sh` 的 `SKIP=1` 具体原因（预期 aarch64 工具链）。 |
| **P0-03** | **新镜像默认配置 / OTA / 开关机 / 待机真机验收（R152，含 R151 缓存策略）** | R152 改为 Kodi 21 v2 扁平格式并加双自愈，真机未验；旧文档 `buffermode=3` 口径已作废 | 按旧 `docs/fix/R152_DEFAULTS_AND_POWER_AUDIT.md` §6 逐项打勾：全新刷机与 OTA 保留 `/storage` 两路径；`locale.language=resource.language.zh_cn`、`use24hourclock`、`audiooutput.guisoundmode=0`、`bluray.playerregion=4`、`filecache.buffermode=4`、`services.webserver` 8080 及改密保留；用户手改语言/按键音/缓存/区码保留；旧区码 3 自动纠正；`guisettings.xml` v2 扁平 24 项；`skin-selfheal.log` 与 marker 检查；`kodi-data-ram` 关机回写、`kodi-tmpfs-log` 落盘、多次重启/待机唤醒 Wi-Fi 与音频无 `snd_pcm_writei -77`；保存 `systemd-analyze blame/critical-chain` 与 `journalctl -b`。 |
| **P0-04** | **R156 快速操作卡死修复真机长稳验收** | 源码修复与 mock 回归已过；无真机 key repeat 频率与真实卡死日志 | 用下一版镜像执行：1) 主页快速左右切换 30 秒，不卡顿且背景跟随焦点切换；2) 设置页快速上下切换分类 30 次，右侧面板实时联动；3) 播放剧集时快速连按 `返回/上一集/下一集/停止/OSD 返回`，不弹多个选集框、不卡死；4) Emby 后台同步中，主页+播放页快速混合操作 10 分钟；5) 若仍卡死，取回脱敏后的 `kodi.log`、`dune-control.log`、`journalctl -b`、`dmesg`，记录最后操作路径、播放源与是否扫库。 |
| **P0-05** | **R157 / R158 / R159 新修复专项真机验收** | 四项 R157、R158 向导 UI、R159 CoreELEC-settings 补丁均只做离线/源码级验证 | 1) **R157**：设置界面关闭 SSH→重启→SSH 仍关闭；重新开启→重启可连接；自定义 `sshd.conf` 保留；无用户配置时 `dune-rollback.sh --dovi5-off --confirm` 成功；无备份 `--restore --confirm` 返回非 0；`dv-tune.sh --preset` 不带 `--apply` 重启/查询仍保留偏好且未写 sysfs；触发 `kodi-tmpfs-log` 开关确认使用 `/run/kodi-tmpfs-log.env` 且不破坏 `/run/libreelec/kodi.conf`；2) **R158**：全新刷机进入向导 SSH/SMB 页，两单选按钮文字在 75px 方框内垂直居中、选中/未选中正常、点击切换正常；3) **R159**：确认构建日志 R159 补丁生效；若设备有蓝牙/OBEX 场景，分别验证 passkey 配对与文件推送授权无 `TypeError`/`NameError`。 |
| **P0-06** | **原生 Emby 真机全链路验收** | R146–R149 仅有静态/离线 mock/补丁应用；R147 §2 全表、R148 三处真机验证、R149 运行时数据库/GUI 集成均未验证 | 按 `docs/wb-handoff-R147-native-emby.md` §1.4、§2 与 `docs/audit-R148-emby-followup-fixes.md` §四执行：登录成功/401/连不上/无 scheme/子路径/HTTPS；小库与大库同步（通知≤6 条、stale 清理、断网、同步中关机、二次同步不翻倍）；详情页/季图/分集/HDR-DV 角标/音轨信息；直连 MP4、MKV 4K HDR、DV/FEL、STRM 302 连续播放≥2 次、单文件 ISO、断点续播、Emby 离线 8s 内提示、4K ≥60 分钟无 OOM；收藏/退出清理/重启自动同步；R148 三项（master lock 收藏保留、输入密码不点登录退出不落盘、忽略 StartIndex 不重复入库）；OTA 前写明文→升级后 `emby.password` 为空且日志出现一次 `EmbyService: removed stored Emby password from settings`，重启仍为空并自动同步。 |
| **P0-07** | **原生 FastVFS 真机与缓存策略验收** | 独立/内置 harness 通过；真实 ARM 链接、libbluray/UDF ISO、HTTPS、插件存在/禁用、弱网、长播内存、日志脱敏未验 | 按 `docs/wb-test-fix-R145-fastvfs.md` §P0-3/P0-4/P1 执行，但缓存口径以 R151 为准：旧 `vfs.stream.fast` 插件卸载或停用/仍启用两种状态下，内置 FastVFS 都接管 STRM/302/ISO 视频请求；日志出现 `FastVFS:` 与 `File::Open - FastVFS eligible URL bypasses Kodi CFileCache`；SMB/NFS 本地 NAS 仍走 Kodi 原生 `CFileCache`；`filecache.buffermode` 默认 4，用户手改 3 保留；STRM→302→ISO 起播/目录/章节/非对齐 Seek/切集/暂停；MKV/MP4；无 Range 降级；403/5xx 不污染缓存；弱网断流恢复；连续 2 小时或 5 集以上无死机/OOM；运行日志 `kodi.log` 不含 `api_key=`、`Authorization:`/`Cookie:` 值、带账号密码 URL。 |

### 1.2 P1：需确认、修复或补检测

| ID | 事项 | 现状 / 证据 | WB 动作与验收标准 |
|---|---|---|---|
| **P1-01** | **Emby token 以 `api_key=` 拼在播放 URL 的日志泄漏风险** | `EmbyClient.cpp:404` 与 `EmbyService.cpp:527` 将 accessToken 作为 query 拼进 URL；FastVFS 有脱敏，但播放 URL 若未走 FastVFS 落入 Kodi `CCurlFile`，`CURL::GetRedacted()` 不截 query，token 可能进 `kodi.log` | 真机全播放流程后自动扫描脱敏日志：不得含 `api_key=`、`X-Emby-Token`、`X-MediaBrowser-Token`、`Authorization:`、用户密码、`emby_session.json` 内容、外部 302 签名参数（`sign=`/`expires=` 等）；若发现泄漏，改为 header 或确保全部 Emby 流走 FastVFS 脱敏，并补 smoke/日志回归断言。 |
| **P1-02** | **`audiooutput.channels=2` 口径不一致** | 模板保留 `2`（Kodi 21 枚举 2=2.1，默认 1=2.0），`webserver-selfheal.py` 在 PCM-only sink 下写 `1`（2.0）；v2 扁平格式激活后需真机确认 | 分别在 PCM-only 电视与支持压缩格式的功放测试：实际声道、无 `-77` 报错、无爆音/无声；与产品/历史 R33 约定对齐后统一模板与 selfheal；若改口径同步更新 `smoke-test-dune` 断言并说明原因。 |
| **P1-03** | **第三方 `StreamFast` / `tinyxml2` 静态告警** | `tinyxml2.h` 有 `uninitMemberVar`、`invalidPrintfArgType_sint`（3 个模板实例）；`CurlBuffer.cpp` 有若干 style/inconclusive（`m_write_paused` 恒真、变量遮蔽、可 const） | WB/上游评估：能安全局部修正则修并回归 harness；不确定语义的告警记录基线并保留，不得为清告警破坏缓存暂停/恢复逻辑。 |
| **P1-04** | **全仓第三方 Python/Shell 历史告警** | 全仓 313 个 py 编译 0 错 0 警告，但全仓 pyflakes 约 84 行历史告警（docker/browser/sundtek 等 addon）；全仓 shellcheck 约 85 条上游脚本 warning；`genbuildplan.py`/`pkgbuilder.py` 未强行 black/pylint/mypy | 维持自研 lint-scope；WB 如治理，单独分支按上游 addon 分批评估/格式化，不与固件功能修复混在同一提交。 |
| **P1-05** | **构建机 / 本机门禁环境缺口** | 本机缺 aarch64 交叉 ASan 工具链导致 `lint.sh SKIP=1`；默认宿主 libcurl 7.81（需 ≥7.83 或静态 8.6.0）；缺 `ANT_BIN/ANT_HOME`、Kodi 基线 tar、`compile_commands.json` 会使 `ci-local.sh` 的 harness/builtin/emby/compile-check-all/ant 记 SKIP | 构建机配齐环境后运行 `bash scripts/asan-aarch64.sh` 要求 8 组参数 PASS；运行 `ci-local.sh` 确认 fastvfs-harness、fastvfs-builtin、emby、compile-check-all、ant 不再 SKIP；若仍有 SKIP 逐项说明原因；构建机 `lint.sh` 归档 `SKIP` 明细。 |
| **P1-06** | **R157 风险：`kodi-data-ram-sync.sh` 在线同步 SQLite 中间态** | 运行期 `rsync -a --delete "$d/" "$dst/"` 可能同步正在写入的 `Database/*.db*`；关机路径已保证先停 Kodi 再同步，风险在运行期强制 sync timer/vdec settle | 真机验证在线同步后 `Database/` 完整性（`PRAGMA integrity_check`）；若要根治，后续改为运行期跳过 `Database/*.db*`，或使用 `sqlite3 .backup`/停 Kodi 后同步。 |
| **P1-07** | **R157 风险：`dovi-loader.sh` 老/新 DV 模块可能双加载** | 老 `dovi.ko` `insmod` 成功后仅 `break` 当前循环，之后仍尝试 `dovi5.ko`；模块名不同存在共存/优先级不确定风险 | 在支持老 `dovi.ko` 的机器确认 `lsmod` 实际加载情况、DV 播放/待机恢复表现，再决定是否成功后早退或显式卸载另一模块。 |
| **P1-08** | **R159 上游：`media_modules-aml` `avs_multi.c:2063` 未声明变量 `gw`** | `avdvplus/media_modules-aml @097866c9` 的 `drivers/frame_provider/decoder/avs_multi/avs_multi.c:2063` 在 `#ifdef AVSP_LONG_CABAC` 下使用未声明 `gw`；一旦 `CONFIG_AMLOGIC_AVSP_LONG_CABAC=y` 即编译失败。本地 `linux.aarch64.conf` 已禁用该配置规避 | WB 同步上游修复 `avs_multi.c` 硬件上下文引用后再开启 `CONFIG_AMLOGIC_AVSP_LONG_CABAC`；未修复前保持本地配置 `# CONFIG_AMLOGIC_AVSP_LONG_CABAC is not set`。 |
| **P1-09** | **R159 上游：Amlogic VIN / V4L2 配置兼容** | bxy X10.5 开启 `CONFIG_AMLOGIC_MEDIA_VIN=y`、`TVIN/VDIN/VIUIN=y`；本地 4.9 基线 `V4L2=m`、`VIDEOBUF2_*=m`，本地注释记录 `=y` 链接失败、`=m` MODPOST 符号未导出；bxy 同版本也为 `V4L2=m` | WB 统一 V4L2/VIDEOBUF2 与 VIN 的 `y/m` 组合并做 aarch64 全链路编译验证；未统一前本地保持 VIN not set。 |
| **P1-10** | **R159 上游：CoreELEC-settings `reply` 形参与无效转义同步上游** | 本地 R159 构建期补丁已修 `dbus_bluez.py`、`dbus_obex.py` 的 `reply` 参数及 `oe.py`/`connman.py`/`system.py` 的 SyntaxWarning；上游 `avdvplus/service.coreelec.settings @53345322` 仍未修 | WB 将两项修复同步上游仓库，避免后续 pin 升级丢失；本地构建日志确认 R159 patch 生效；上游合并后评估是否移除本地重复补丁（移除前必须有上游 pin 升级与回归证据）。 |
| **P1-11** | **R159 第三方源完整性：缺 SHA256 与 `ghfast.top` 单点风险** | 1047 个 `package.mk` 含 URL、952 个带 SHA256；仅 3 个带版本外部 URL 无字面 SHA256，其中目标设备相关为 `projects/Amlogic-ce/packages/addons/driver/dvb-latest/package.mk`（`git.linuxtv.org/media_build.git`，`PKG_VERSION=0f25e6fb...`）；592 个 URL 经 `ghfast.top`，本次审计环境 `ghfast.top` DNS 解析失败、github.com 直连可用 | 为 `dvb-latest` 补 pin/SHA256 或归档校验；确认 `ghfast.top` 不可用时的直连/备用镜像回退策略，避免清理构建失败；Amlogic-ne 两个无 SHA URL 非目标设备，如不构建可记录原因。 |
| **P1-12** | **R159 `libbluray` 警告与 X10.6 HLS 新补丁真实验证** | libbluray 1.5.0 + 本地 41 补丁 meson/ninja 73/73 构建成功，仅 `mpls_parse.c:1265 ignoring return value of bs_seek_byte`；X10.6 `ffmpegdirect-001-open-ffmpeg-streams-once.patch` 与 FFmpeg `0012-avformat-hls-...` 仅静态阅读，无真实网络/构建回归 | 在真实 X10.6 配置与网络 HLS/ffmpegdirect 流下回归起播/切集/断流；评估 `mpls_parse.c:1265` 返回值处理并反馈上游，未确认影响前不阻塞。 |
| **P1-13** | **R157 升级边界：SSH 首次升级首启恢复默认开启** | 升级前若用户已在设置界面关闭 SSH，设备上既无 `sshd.conf` 也无 `sshd.default-created` 标记，第一次升级启动可能按“首次初始化”恢复一次默认开启；之后关闭可持久生效 | WB/产品确认该一次性恢复是否可接受；若不可接受，在 OTA/升级脚本预置 `sshd.default-created` 标记或改为仅全新刷机首次启动自动开启；真机按 P0-05 验证。 |

### 1.3 P2：可排期优化 / 边界记录

| ID | 事项 | 说明与建议 |
|---|---|---|
| **P2-01** | `kodi.target` 仍 `Requires/After=network-online.target` | R152 已解除 `kodi.service`/`kodi-autostart.service` 顺序阻塞，但目标 active 仍可能等网络等待；若要压缩开机时间，单独评估修改并补开机时序回归。 |
| **P2-02** | 待机恢复 `wifi.power` 固定 `sleep 5` | 上游 sleep hook 逻辑；真机记录唤醒到 Wi-Fi 可用耗时，确认可缩短后再改，不贸然调整。 |
| **P2-03** | `kodi-config` 与 `skin-selfheal` 双调用 Python 自愈 | 两处均调用 `cn-defaults-heal.py`/`webserver-selfheal.py`；幂等但可能重复追加 `audio-passthrough-policy.log`，HDMI `aud_cap` 未就绪时每次最多重试 2s；可加“本次开机已执行/--if-needed”或日志去重。 |
| **P2-04** | Emby 功能边界与检测缺口 | 已知边界：仅单文件 ISO（目录型 BDMV 不支持）；ISO 依赖服务端 `Content-Length`（chunked 会失败）；全量同步无增量、不回写播放进度；不导入 BoxSet；`emby://series/` 仅父路径；登录屏模式下服务不自动启动；同 id 多版本只保留一条。检测缺口：ISO 长度前置自检、大库同步性能基线、`emby://`+FastVFS 组合 harness；mock 单测 54 条已在 `tools/emby-r146` 固化，WB 确保在构建机/CI 保持通过。 |
| **P2-05** | 历史日志中的非固件确定性问题 | 用户 `advancedsettings.xml` 的 `curlclienttimeout=5` 导致本地 Emby 转发超时（建议改 30 或删除）；ALSA 暂停恢复 `snd_pcm_writei -77` 间歇问题；第三方皮肤 `skin.confluence.minsk` 不兼容与用户直放脚本告警属环境/用户配置问题；CoreELEC-settings 蓝牙 D-Bus 历史 `NotImplementedError`（R159 已修对应 `reply` 签名，仍建议真机复核）。 |
| **P2-06** | 其他 `DefaultDependencies=no` 诊断单元未补 shutdown conflict | `boot-trace.service` 等诊断类单元未逐一变更，当前不影响功能；如需统一 shutdown 行为可后续处理。 |
| **P2-07** | R157 低风险：音频格式映射重复维护 | `audio-hotplug.py` 与 `webserver-selfheal.py` 各自维护 `FORMAT_SETTINGS`，后续易漂移；可抽公共配置或加一致性测试。 |
| **P2-08** | R159 低风险：Amlogic-ne 非目标设备无 SHA URL | `projects/Amlogic-ce/devices/Amlogic-ne/.../linux/package.mk` 与 `.../mediacenter/kodi/package.mk` 无字面 SHA256；非 Amlogic-ng 目标设备，如不构建在报告记录原因即可。 |

---

## 2. 分阶段执行流程（WB 按顺序执行）

> 要求：每阶段保存原始输出到 WB 日志目录或 `docs/fix/`；每问题单独 commit；不得删除/放宽断言或把失败记为 SKIP。

### Phase 0 — 基线冻结与复现

```bash
git fetch origin coreelec-21-cpm
git checkout coreelec-21-cpm && git pull --ff-only
git log -1 --oneline        # 应包含 60ac212a64 及本汇总文档提交
bash scripts/lint.sh -v
bash scripts/smoke-test-dune
```

出口：基线 commit、lint/smoke 汇总、设备启动失败原始证据（P0-01，必须为新版日志）归档；明确失败场景与预期。

### Phase 1 — 构建下一版镜像与归档证据（P0-02）

1. `make clean` 后执行 `scripts/image release` + `scripts/image mkimage`，确认 0 error；检查构建日志中 R159 `post_patch` 无 WARN。
2. `bash tools/emby-r146/compile_check_all.sh` 要求 `16/16 通过` 且 exit 0。
3. 检查 `kodi.bin` 符号（`CFastCurlFile`/`FastVFS:`/`CEmbyService`/`emby://`/`removed stored Emby password from settings`/`curl_easy_header`）与 `DT_NEEDED libsqlite3.so.0`；归档镜像 sha256/大小、构建日志、补丁零 fuzz 输出。
4. 有镜像后重跑 smoke，镜像级判据不得 SKIP（平台不可执行项逐条说明）；运行 `ci-local.sh`（配好 libcurl/ANT）确认无意外 SKIP。

### Phase 2 — 静态/离线门禁与单测（每次修复后重跑）

```bash
bash scripts/lint.sh -v
bash scripts/smoke-test-dune
bash scripts/asan-aarch64.sh
CURL_CFLAGS="-I<curl>=7.83/include" CURL_LIBS="<curl>/lib/libcurl.a -lz -lzstd -lbrotlidec -lbrotlicommon -lssl -lcrypto" \
  bash tools/fastvfs-harness/build_and_run.sh
CURL_CFLAGS="-I<curl>=7.83/include" CURL_LIBS="<curl>/lib/libcurl.a -lz -lzstd -lbrotlidec -lbrotlicommon -lssl -lcrypto" \
  bash tools/fastvfs-harness/build_and_run_builtin.sh
EMBY_SRC_DIR=<patched-kodi-src> EMBY_RAPIDJSON_INCLUDE=<rapidjson-include> \
  bash tools/emby-r146/run_tests.sh
```

出口：lint `FAIL=0`（构建机应含 8 组 aarch64 ASan PASS）；smoke `FAIL=0`；harness 36/36、builtin 26/26、emby 54/54；新增行为同步补回归断言。

### Phase 3 — 设备恢复、默认配置与电源链路（P0-01、P0-03、P0-04）

1. 先恢复可 boot 设备；用新版镜像分别测试全新刷机与 OTA（保留 `/storage`），保存串口/内核/journal/kodi 日志；不能进桌面立即停止并采集 P0-01 证据。
2. 按 R152 清单验证默认中文、按键音关、C 区码 4、8080 `kodi/kodi` 与改密保留、用户手改保留、v2 扁平结构、旧区码纠正、缓存默认 4、关机回写、tmpfs 日志、重启/待机 Wi-Fi/音频。
3. 执行 R156 快速操作稳定性、R157 四项修复、R158 向导 UI、R159 蓝牙/OBEX（可用时）。

### Phase 4 — Emby / FastVFS 真机功能与安全（P0-06、P0-07、P1-01）

1. 按 R147 §1.4/§2、R148 §四、R145 §P0-3/P0-4/P1 执行，但 FastVFS 缓存按 R151 口径验证。
2. 每条记录设备/固件版本、输入、预期、实际、脱敏日志关键行；播放类记录起播耗时、Seek、内存/耗时。
3. 采集 `kodi.log` 后先脱敏，再扫描敏感信息；确认 `FastVFS:`、`bypasses Kodi CFileCache`、`resolved playback`、`removed stored Emby password` 等证据行。

### Phase 5 — 上游问题处理与签收（P1/P2）

1. 逐项处理 P1-02~P1-13：修复能复现/确认的问题，不能立即修复的给出风险接受记录；上游问题同步 WB 上游仓库或提交上游 issue。
2. 每个修复 commit 重跑 Phase 2；涉及镜像变更重跑 Phase 1/3/4 相关项。
3. 更新 `docs/` 与 `smoke-test-dune` 回归断言，`git diff --check` 干净，提交/推送。

**签收出口**：P0 全部关闭；P1 要么关闭要么有经确认的风险接受记录；P2 有排期或明确保留说明；构建日志、产物校验、lint/smoke/ci-local/harness/emby 汇总、真机清单与脱敏日志归档完成。

---

## 3. 真机验收命令速查

```bash
# 默认配置 / 格式（设备 SSH）
cat /storage/.kodi/userdata/guisettings.xml
grep -nE 'locale.language|use24hourclock|guisoundmode|playerregion|webserver|buffermode' \
  /storage/.kodi/userdata/guisettings.xml
grep -iE 'resource.language|unable to read value of setting' /storage/.kodi/temp/kodi.log
cat /storage/.kodi/temp/skin-selfheal.log

# 开机 / 关机链路
systemd-analyze blame | head -30
systemd-analyze critical-chain kodi.service
journalctl -b -u kodi -u skin-selfheal -u kodi-data-ram-setup -u kodi-tmpfs-log-setup --no-pager

# 8080 / Emby / FastVFS 日志（先确认脱敏再外发）
curl -sS -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8080/
grep -n 'EmbyLibrary: sync complete\|resolved playback\|removed stored Emby password' /storage/.kodi/temp/kodi.log
grep -n 'FastVFS\|bypasses Kodi CFileCache' /storage/.kodi/temp/kodi.log

# 快速操作卡死取证
ls -l /storage/.kodi/temp/kodi.log /storage/.kodi/temp/log/dune-control.log
journalctl -b > /tmp/journal-boot.log
dmesg > /tmp/dmesg.log
```

---

## 4. 旧文档口径映射（避免重复/冲突）

| 旧文档 | 本文件中的口径 |
|---|---|
| `docs/wb-full-sweep-handoff.md` | 历史全量检查记录；其中 `filecache.buffermode=3`、旧 smoke 计数、旧 commit 已过时，按本文件 P0-07/P1 执行。 |
| `docs/wb-test-fix-R145-fastvfs.md` | 保留 FastVFS 功能/安全验收细节；第四节 `buffermode=3 强制项` 已被 R151 取代（现默认 4 + FastVFS 自动旁路，用户手改 3 保留）。 |
| `docs/wb-handoff-R147-native-emby.md` | §7.1 构建机侧已完成项仍有效；§7.2 中“mock 客户端离线单测未做”已由 R153 完成（`tools/emby-r146` 54/54）；§1.4、§2 真机与 §3.4/§3.6/§3.7 检测缺口仍按本文件 P0-06/P2-04 执行。 |
| `docs/wb-handoff-R153-known-issues.md` | R152/P0-P2 的详细清单与阶段流程来源；其 P0/P1/P2 编号已映射到本文件总表，其中 beta65 自报结果仍标注“WB 自报、待归档复核”。 |
| `docs/fix/R156–R159_*.md` | 代码修复证据与残留风险详情；WB 执行项已汇总到本文件 P0-02~P0-05、P1-08~P1-13。 |

---

## 5. 回报格式

- 每个修复单独 commit，标题写明 `fix(fastvfs):` / `fix(emby):` / `fix(kodi):` / `fix(upstream):` 等，并关联本文件 ID（如 `P1-08`）。
- 附：构建日志（错误数、产物 sha256/大小）、`compile_check_all.sh` 原始输出、`lint.sh`/`smoke-test-dune`/`ci-local.sh` 汇总、harness `PASS/FAIL`、Emby mock 结果。
- 真机日志先脱敏（去除 `api_key=`、`Cookie`、`Authorization`、账号密码、302 签名参数）再提交；记录复现步骤、预期/实际、日志关键行。
- 若某项按预期保留不修，在本文件对应 ID 勾选并注明原因与风险接受人；P0 未全部关闭前不得标记交接关闭。