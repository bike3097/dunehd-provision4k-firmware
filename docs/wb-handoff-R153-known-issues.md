# WB 交接报告：已解决 / 未解决问题清单与分阶段修复复测流程（R153–R155 更新版）

日期：2026-12-19（R154/R155 增量复核更新；R153 初版基于 `fa7ac6080d`）
当前代码基线：`coreelec-21-cpm` 分支 `dfd9fccba4`（R154 / `1.0.1R1beta65`）＋ R155 门禁补强（`fix(ci): R155 ...`，详见 `docs/audit-R154-R155-beta65-followup.md`）
范围：汇总 R143–R152 检测修复结论，并复核 WB 新提交的 R154（`compile_check_all.sh` / ci-local / lint-scope / smoke）与 beta65 版本/发布说明；交接 WB 在构建机/真机继续处理。本轮同时按 **dev-expert（编程专家 2.1.0）六步闭环 + dev-god（编程大神 1.2.4）代码审查** 执行离线复测。
说明：本机无完整 CoreELEC ARM 构建目录/镜像产物，且设备当前不可操作；所有“已通过”均指实际执行过的宿主/静态/harness 级验证，真机与镜像级验证明确列为未解决/待 WB 项。WB 在 beta65 发布说明中自报的构建机结果已在文中标注“WB 自报、本机未独立复核”。

---

## 0. 执行摘要

- **已闭环（源码/离线级）**：默认配置/自愈链路（R143/R152）、原生 FastVFS 2.2.0 与双重缓存旁路（R145/R150/R151）、原生 Emby 功能与 R146–R149 审计修复、开机/关机 systemd 顺序修复（R152）；R154 构建后门禁 `compile_check_all.sh` + R155 拒绝 0/0 假通过与受检 C/C++ 跳过加固。
- **R154/beta65 进展**：已拉取 `8bd0cd2b75`（R154 门禁）与 `dfd9fccba4`（beta65 版本/发布说明）。WB 在 beta65 发布说明中自报：双补丁在权威基线 `e0614...` 零 fuzz 应用（rej=0）、fresh 源码交叉编译检查 `16/16`、`kodi.bin` 符号与 `DT_NEEDED libsqlite3.so.0` 校验通过、`smoke PASS=366 FAIL=0 SKIP=30`；本机无构建产物/基线 tar，无法独立复核这些构建机结果，已保留为 P0-2 待验证证据。
- **本轮复测结果**：当前基线 `dfd9fccba4` + R155 门禁补强，工作区修改仅限工具/测试/文档；`lint.sh` `FAIL=0 SKIP=0`（含 Python/Shell/C/cppcheck/clang-tidy/宿主+aarch64 ASan/kdk）；`smoke-test-dune` `PASS=251 FAIL=0 SKIP=112`；FastVFS 独立 harness `36/36`、内置 harness `26/26`、Emby 离线单测 `54/54` 全通过；新增 smoke 34b 验证 `compile_check.py` 对缺失源码/0 编译返回 1、正常样本 `1/1` 通过。
- **未闭环（必须 WB 接手）**：P0-1 设备无法进入系统/当前不可操作（`boot-1.log` 证据指向旧 beta58/R142 窗口，需 beta65 真机新日志重新定性）；P0-2 完整镜像/构建日志/产物校验待归档复核（WB 自报 beta65 已构建）；P0-3~P0-5 的 R152 默认配置/OTA/开关机/待机、Emby、FastVFS 真机验收全部尚未完成；P1/P2 项见 §2。
- **交接原则**：先恢复设备与构建产物，再按 §4 的 Phase 0–5 逐阶段推进；每个修复单独 commit，必须附构建/测试/脱敏日志证据；不得通过放宽断言或跳过失败项获得“通过”。

---

## 1. 已解决问题（按轮次汇总）

| 轮次 | 问题/根因 | 修复内容与落点 | 验证状态 |
|---|---|---|---|
| R143 / R144 | 刷机后默认值自愈被旧标记永久跳过；Emby 进度对话框空白/弹窗体验问题 | 重写 `cn-defaults-heal.py` 首次强制 + 后续 default-only 自愈；皮肤 `DialogProgress.xml`/`DialogExtendedProgressBar.xml` 改为右上角通知条式；`skin-selfheal.sh` 串联自愈 | 离线 smoke 已通过；历史真机日志确认中文/字体生效 |
| R145 / R150 | 无插件原生 FastVFS 需求；旧插件依赖、URL 脱敏、ISO 预取/Seek、并发与错误响应处理不足 | 内置 `CFastCurlFile`/`StreamFast`（2.2.0）移植入 `kodi-101.50-builtin-fastvfs.patch`；URL 脱敏、403/5xx 不污染缓存、延迟会话复用、Seek/Range/ISO 虚拟路径；新增独立 harness 与内置层 harness | 独立 harness `36/36`、内置 harness `26/26`（本轮复跑通过）；真机待验收 |
| R146–R149 | 原生 Emby（非 APK/非插件）登录、同步、详情页/图片、收藏/续播、STRM 302/ISO 播放；Emby 密码明文落盘、退库残留、分页重复、通知堆积、外部 302 缓存过期、数字解析溢出/UB、析构虚调用、JSON 拼接等 | 内置 `xbmc/filesystem/Emby/*` 与 `FileFactory/Application/Settings/MediaSettings/settings.xml/strings.po` 接入（`kodi-102-native-emby.patch`）；R147/R148/R149 逐项修复；`tools/emby-r146` 固化 mock 单测 54 条；`compile_check.py` 覆盖补丁全部改动 cpp | 离线单测 `54/54` 通过；补丁零 fuzz 应用/单文件语法检查历史通过（本轮 `compile_check.py` 因无 `compile_commands.json` 阻断，见 §2）；真机待验收 |
| R151 | 默认关闭 Kodi 缓存误伤 NAS；FastVFS 与 Kodi `CFileCache` 双重缓存 | 默认恢复 `filecache.buffermode=4`；`File.cpp` 在 `CFile::Open` 对 FastVFS eligible URL 自动清除 `READ_CACHED` 旁路 `CFileCache`；旧 R145 强制值 `3` 一次性迁回 `4`，之后尊重用户手改 | smoke 与 harness 通过（本轮复跑通过）；真机缓存旁路日志待验证 |
| R152 | 刷机仍英文/按键音未关：旧 `guisettings.xml` 的分组 `<locale><setting id=... value=...>` 不被 Kodi 21 `LoadSetting()` 读取；蓝光区码 `3` 非法；首次启动 marker 被提前烧掉；R90 改错包路径；关机 RAM/tmpfs 同步缺 shutdown 顺序 | 新增 `guisettings_v2.py` 统一 v2 扁平归一化/原子写；模板改为 24 个根直接子 `<setting id="...">文本值</setting>`；`playerregion=4` 并纠正非法 `3`；`cn-defaults-heal.py`/`webserver-selfheal.py` 无目标不写 marker；`kodi-config` 复制模板后再跑双自愈；修正项目级 `kodi.service`/`kodi-autostart.service`/`kodi-waitonnetwork.service`；补齐 `skin-selfheal.service`、`kodi-data-ram-setup.service`、`kodi-tmpfs-log-setup.service` 的 shutdown 顺序 | `smoke-test-dune` `PASS=250 FAIL=0 SKIP=112`；Python/Shell/静态全通过；真机默认值/OTA/开关机待验收 |
| 质量门禁 | 门禁覆盖不足/测试脚本旧格式断言 | `smoke-test-dune` 增加 R152 v2 格式/无目标不写 marker/非法区码/镜像 `xml_merge`/单元顺序断言；`lint-scope.txt` 登记 `guisettings_v2.py`；`ci-local.sh` 接入 fastvfs-builtin 等 | 本轮复跑见 §3 |
| R154 / beta65（WB 提交） | 构建后门禁缺 fresh 源码双补丁编译检查；beta65 需把 R149–R154 首次编入产物 | 新增 `tools/emby-r146/compile_check_all.sh` 接入 `ci-local.sh`/`lint-scope.txt`/smoke；`DUNE_RELEASE_TAG` 升 `1.0.1R1beta65` 并新增 `release-notes-1.0.1R1beta65` | WB 自报构建机 `16/16`、smoke `366/0/30`、符号/sqlite 校验通过；本机无构建目录/tar 未独立复核，见 §3 |
| R155（本轮审计修复） | `compile_check.py` 在所有受检 C/C++ 被跳过或 `0/0` 时仍返回 0（假通过）；`compile_check_all.sh` 默认把目标文件写进仓库 `build/emby_r146_obj`；smoke 未断言脚本零 fuzz/双补丁/临时 outdir/0-0 拒绝 | `compile_check.py` 对受检 C/C++ 跳过、0 条编译成功均返回 1；`compile_check_all.sh` 增加 `--outdir "$TMP/obj"`；smoke 33 增加脚本契约断言，新增 34b 功能回归（缺失源码拒绝 + 正常 1/1）；README/lint.sh 注释同步 | 本机实测：lint/smoke 通过（smoke 新增 34b PASS）；不改镜像产物，不递增 beta 版本 |

---

## 2. 当前未解决问题 / 已知问题（交 WB）

> 优先级按对发布与真机可用性的影响划分：P0 阻塞发布/验收，P1 需在真机或构建验证中确认并处理，P2 可排期优化。问题编号用于 WB 回报与提交信息引用。

### P0（必须 WB 处理，未闭环不得签收）

| ID | 问题 | 现状/证据 | WB 动作与验收标准 |
|---|---|---|---|
| P0-1 | **设备无法进入系统 / 当前不可操作（需用 beta65 新日志重新定性）** | 用户反馈当前不可操作；附件 `boot-1.log` 仅含 `kernel=4.9.269 ... Thu Dec 17 17:51:46 CST 2026`、`kodi_alive=0 crashes=0 boot_status=OK`，无版本字段；该内核构建时间落在 beta58/R141（R142 SQLite SONAME 修复前），与 `docs/fix/R142_SQLITE_SONAME_REGRESSION.md` 的无法启动现象时间窗吻合，不能直接证明是 beta64/beta65 回归。WB 已在 beta65 发布说明中注明“boot-1.log 指向旧 beta58 命中 R142”；R152/R151 真机验证仍被阻塞 | 1) 先用 beta65（`dfd9fccba4`）镜像在可恢复设备复现，保留串口/TTL 与恢复介质；2) 若仍不能进桌面，重新采集 `journalctl -b -u kodi`（必含 `kodi.bin` 动态库加载错误）、dmesg、`/storage/.kodi/temp/kodi.log`、`/etc/os-release`、`uname -a`，不要复用旧 beta58 日志；3) 若 `libsqlite3.so` 绝对路径错误复现，检查 `--soname=legacy` 与 `readelf -d kodi.bin`；否则对比 beta63/beta65 的启动单元与 `guisettings.xml` 加载；4) beta65 通过后记录干净刷机与 OTA 两条路径均能进入桌面。 |
| P0-2 | **最新产物/构建日志需独立复核（WB 自报 beta65 已构建）** | 本审计环境仍无 `sources/kodi/kodi-e0614*.tar.gz`、`build.DuneHD-Amlogic-ng.arm-21/image` 与 `target/*.tar`：本轮 smoke 112 条镜像级判据仍 SKIP；`compile_check_all.sh` 本机 exit 3 SKIP。WB 在 beta65 发布说明中自报：两补丁零 fuzz、fresh 源码编译 `16/16`、`kodi.bin` 含 `CFastCurlFile`/`CEmbyService`/`emby://`/清密与脱敏标记、`DT_NEEDED libsqlite3.so.0`、`smoke PASS=366 FAIL=0 SKIP=30`、lint `FAIL=0 SKIP=1`；本机无法独立复现这些结果 | 1) WB 归档 beta65 构建日志、镜像 tar/img.gz sha256/大小、`patch` 零 fuzz 日志与 `compile_check_all.sh` 的 `16/16` 原始输出；2) 在构建机执行 `bash tools/emby-r146/compile_check_all.sh`（R154 已接入 `ci-local.sh` 的 `compile-check-all`；R155 已保证 0/0/跳过会失败，不能只看 exit 0）；3) 有镜像后重跑 `scripts/smoke-test-dune`，镜像级 112 条不得 SKIP（WB 自报 30 条 SKIP 需逐条注明原因）；4) 核对镜像模板 `/usr/share/kodi/config/guisettings.xml` 为 v2 扁平 24 项、`bluray.playerregion=4`、`audiooutput.guisoundmode=0`、`filecache.buffermode=4`、`services.webserverpassword=kodi`；5) 在真机启动前不以发布说明代替实测。 |
| P0-3 | **R152 默认配置 / 首次启动 / OTA / 开关机 / 待机真机未验收** | 代码改为 Kodi 21 v2 扁平格式并加双自愈，但设备不可操作；无法确认真机实际加载中文、按键音关闭、C 区、8080 登录与关机 RAM/tmpfs 落盘 | 按 §5 的 R152 真机清单执行并保存脱敏日志：全新刷机、OTA 保留 `/storage`、用户手改保留、8080 `kodi/kodi` 及改密保留、`KDR_ENABLE=1` 关机后 RAM/Database 回写、`kodi-tmpfs-log` 日志落盘、重启/待机 Wi-Fi 约 5s 恢复/音频无 `snd_pcm_writei -77`；检查 `skin-selfheal.log`、`systemd` 单元 stop 日志、`kodi.log` 无 `unable to read value of setting`。 |
| P0-4 | **原生的 Emby 真机全链路未验收** | R146–R149 仅做静态/离线 mock 与补丁应用；R147 §2 清单、R148 三处真机验证、R149 的 `EmbyLibrary/EmbyService` 数据库/GUI 集成运行时均未验证 | 按 `docs/wb-handoff-R147-native-emby.md` §2 全表执行：登录/错误提示/子路径/HTTPS、小库与大库同步、详情页/海报/季图、直连 MP4/MKV/4K HDR/DV/STRM 302 连续两次/单文件 ISO/断点续播、收藏与退出清理、重启自动同步；另验证 §1.4 OTA `emby.password` 清理与日志 `EmbyService: removed stored Emby password from settings`；R148 三项：master lock 下收藏保留、输入密码不点登录退出不落盘、忽略 `StartIndex` 不重复入库。 |
| P0-5 | **原生 FastVFS 真机与真实内容未验收** | 独立/内置 harness 已过，但真实 Kodi ARM 链接、libbluray/UDF ISO、HTTPS/TLS、插件存在/不存在、弱网断流、内存/日志未验证 | 按 `docs/wb-test-fix-R145-fastvfs.md` §P0-3/P0-4/P1：旧 `vfs.stream.fast` 插件启用/禁用两种状态均应由内置接管；验证 `FastVFS:` 日志、`File::Open - FastVFS eligible URL bypasses Kodi CFileCache` 日志、STRM→302→ISO 章节/非对齐 Seek/切集/暂停、无 Range 降级、403/5xx 不污染缓存、2 小时以上长播内存稳定；确认 `kodi.log` 不含 `api_key=`/`Authorization:`/`Cookie:`/带账号密码 URL。 |

### P1（需确认/修复/补检测）

| ID | 问题 | 现状/证据 | WB 动作与验收标准 |
|---|---|---|---|
| P1-1 | **Emby token 以 `api_key=` 拼在播放 URL 的残留泄漏风险** | `EmbyClient.cpp:404` 与 `EmbyService.cpp:527` 会以 query 追加 accessToken；FastVFS 路径有 URL 脱敏与 query 截断，但若播放 URL 未走 FastVFS 落入 Kodi 自身 `CCurlFile`，`CURL::GetRedacted()` 不截 query，token 可能进 `kodi.log`（R147 §7.1 如实记录） | 真机全播放流程后对脱敏日志做自动扫描，断言不含 `api_key=`、`X-Emby-Token`、`X-MediaBrowser-Token`、`Authorization:`、用户密码、外部 302 签名参数；若发现泄漏，优先改为 header 或确保所有 Emby 流路径走 FastVFS 脱敏，并补 smoke/日志测试固化。 |
| P1-2 | **`audiooutput.channels=2` 口径不一致** | 模板按 R33 冒烟契约保留 `2`（Kodi 21 枚举 `2`=2.1，默认 `1`=2.0），`webserver-selfheal.py` 在 PCM-only sink 下写 `1`（2.0）；v2 扁平格式激活模板后该值才真正生效，需真机确认声道布局与是否引入 PCM fd 竞态回归 | 真机分别测试 PCM-only 电视与支持压缩格式的功放：确认实际声道、无 `-77` 报错、无爆音/无声；与产品/历史 R33 约定对齐后统一模板与 selfheal，若改口径必须同步更新 `smoke-test-dune` 断言并说明原因。 |
| P1-3 | **第三方 `StreamFast`/`tinyxml2` 静态告警未处理** | `tinyxml2.h` cppcheck `uninitMemberVar`/`invalidPrintfArgType_sint`（3 个模板实例）；`CurlBuffer.cpp` 若干 style/inconclusive（`m_write_paused` 恒真、遮蔽、可 const）；R145/R150 记录属上游语义，未强改 | WB/后续按上游 2.2.0 行为评估：能局部安全修正则修并回归 harness；不能确认语义的告警在报告注明基线并保留，不得为清告警破坏缓存暂停/恢复逻辑。 |
| P1-4 | **全仓第三方 Python/Shell 既有告警未纳入自研 lint-scope** | 全仓 313 个 py 编译 0 错 0 警告，但全仓 pyflakes 约 84 行历史告警（docker/browser/sundtek 等上游 addon）；全仓 shellcheck 约 85 条上游脚本 warning；`genbuildplan.py/pkgbuilder.py` 未强行 black/pylint/mypy | 维持自研门禁；WB 如要治理，单独分支按上游 addon 分批评估/格式化，避免与固件功能修复混在同一提交。 |
| P1-5 | **环境/门禁缺口与本地 SKIP** | 当前宿主系统 libcurl 7.81，`ci-local.sh` 默认 fastvfs-harness/builtin/emby 步骤记 SKIP；本机无 `ant`/JAVA_HOME 导致 ant SKIP、无 Kodi 基线 tar/build 目录导致 `compile-check-all` SKIP；手动编译静态 curl 8.6 后 FastVFS 两项通过，Emby 手动指定 `kodi-r148` 后通过。R154 已把 `compile_check_all.sh` 接入 `ci-local.sh`/`lint-scope`/smoke；R155 修掉 `compile_check.py` 0/0 假通过与受检 C/C++ 跳过仍返回 0 的问题 | 构建机配置 `libcurl >= 7.83`（或传 `CURL_CFLAGS`/`CURL_LIBS`）、`ANT_BIN/ANT_HOME`、`sources/kodi/kodi-e0614*.tar.gz` 与完整 Kodi 构建目录，使 `ci-local.sh` 的 fastvfs-harness/builtin/emby/compile-check-all/ant 不再 SKIP；确认 beta65 构建机 lint `SKIP=1` 是否为 ant 等已知缺依赖并归档原因。 |

### P2（可排期优化 / 已知边界记录）

| ID | 问题 | 说明与建议 |
|---|---|---|
| P2-1 | `kodi.target` 仍 `Requires/After=network-online.target` | R152 已解除 `kodi.service`/`kodi-autostart.service` 顺序阻塞，但系统目标 active 仍可能等网络等待（最长由配置或 `WAIT_NETWORK_TIME=3` 兜底）；若后续要压缩开机时间，单独评估修改 `kodi.target` 并补开机时序回归。 |
| P2-2 | 待机恢复 `wifi.power` 固定 `sleep 5` | 上游 sleep hook 逻辑；真机记录唤醒到 Wi-Fi 可用耗时，确认是否可缩短并做回归，不贸然改动。 |
| P2-3 | `kodi-config` 与 `skin-selfheal` 双调用 Python 自愈 | 两处均调用 `cn-defaults-heal.py`/`webserver-selfheal.py`；幂等但可能重复追加 `audio-passthrough-policy.log`，若 HDMI `aud_cap` 未就绪时每次 `read_aud_cap()` 最多重试 2s。可后续加“本次开机已执行/ --if-needed”或日志去重优化（非阻塞）。 |
| P2-4 | Emby 功能边界与测试缺口 | 已知限制：仅单文件 ISO（目录型 BDMV 不支持）；ISO 依赖服务端 `Content-Length`（chunked 会失败）；全量同步无增量、不回写播放进度到 Emby；不导入 BoxSet；`emby://series/` 仅父路径；登录屏模式下服务不自动启动；同 id 多版本只保留一条。检测缺口：`emby://`+FastVFS 组合 harness、ISO 长度前置自检、大库同步性能基线、日志敏感信息自动断言尚未补齐（详见 R147 §3.2/§3.4/§3.6/§3.7）。 |
| P2-5 | 历史日志中的非固件确定性问题 | R143 日志分析：用户 `advancedsettings.xml` 的 `curlclienttimeout=5` 导致本地 Emby 转发超时（建议用户改 30 或删除该项）；ALSA 暂停恢复 `snd_pcm_writei -77` 间歇问题（需真机 dmesg 复核）；CoreELEC-settings 蓝牙 D-Bus `NotImplementedError`（低优先级）；第三方皮肤 `skin.confluence.minsk` 不兼容与用户直放脚本告警属环境/用户配置问题。 |
| P2-6 | 其他 `DefaultDependencies=no` 诊断单元未补 shutdown conflict | `boot-trace.service` 等诊断类单元未逐一变更，当前不影响功能；如需统一 shutdown 行为可后续处理。 |

---

## 3. 编程专家 / 编程大师复测记录（R153–R155）

调用技能：`/home/user/.doubao/agent_mode/workspace/.user_skills/dev-expert/SKILL.md`（编程专家 2.1.0，GPL-3.0-or-later；作者 智慧&半岛-www.52yuer.cn）与 `/home/user/.doubao/agent_mode/workspace/.user_skills/dev-god/SKILL.md`（编程大神 1.2.4）。
执行路径：dev-expert Step 1 分析/路由 → Step 2 方案与安全门禁 → Step 3 执行（R153 只读审计；R154/R155 按用户“检查并完成相关内容”要求修复门禁脚本与测试、更新文档）→ Step 4 验证 → Step 5 SELF-AUDIT/交付 → Step 6 复盘记录；同时按 dev-god 代码审查规则复核 WB 新提交 diff，未发现 beta65 发布说明与版本标签不一致，发现并修复 `compile_check.py` 0/0 假通过等门禁缺陷（详见 `docs/audit-R154-R155-beta65-followup.md`）。

### 3.1 环境与基线

- 仓库：`/home/user/Doubao/chats/38459604496519170/beta23-src`
- 分支/HEAD：`coreelec-21-cpm` / `dfd9fccba4`（`git pull --ff-only` 合入 WB `8bd0cd2b75` R154 与 `dfd9fccba4` beta65）；本轮 R155 门禁补强为本工作区未提交改动（提交后以实际 commit 为准）
- 工具：Python 3.12、g++ 11、cppcheck 2.13.0、clang-tidy 14.0.0、kdk 3.4.0、shellcheck、aarch64 gcc 11.4 交叉 root + qemu-aarch64；为运行 FastVFS harness 临时编译静态 libcurl 8.6.0 到 `/tmp/curl86`（仅测试环境，不入库）

### 3.2 实测命令与结果

| 检查项 | 命令/环境 | 结果 |
|---|---|---|
| 代码基线 | `git fetch origin coreelec-21-cpm` + `git status --porcelain` | 拉取到 `8bd0cd2b75`（R154）与 `dfd9fccba4`（beta65）；当前基线 `dfd9fccba4` |
| 全量静态门禁 | `PATH=/home/user/.local/crossbin:$PATH AARCH64_SYSROOT=/home/user/.local/crossroot/usr/aarch64-linux-gnu bash scripts/lint.sh -v` | `FAIL=0 SKIP=0`；Python 23 文件 `py_compile/pyflakes/flake8/pylint/black/mypy` 全过；Shell `bash -n/dash -n/shellcheck` 全过；C `cppcheck/clang-tidy/host ASan+UBSan 8 组/aarch64 cross+qemu ASan 8 组` 全过；kdk `errors=0 warnings=0 muted=513 PASS` |
| 全量冒烟 | `bash scripts/smoke-test-dune` | `PASS=251 FAIL=0 SKIP=112`；112 条均因无镜像产物 SKIP（非失败）；新增 34b `compile_check` 0/0 拒绝与正常编译回归 PASS |
| 本地 CI 汇总 | `PATH=... AARCH64_SYSROOT=... bash scripts/ci-local.sh` | `FAIL=0 SKIP=5`：lint/aipq-bench/skin-audit/asan-aarch64/smoke PASS；默认环境 fastvfs-harness/fastvfs-builtin/emby/compile-check-all/ant 记 SKIP（前三项已按下表手动补环境执行） |
| FastVFS 独立 harness | `CURL_CFLAGS="-I/tmp/curl86/include" CURL_LIBS="/tmp/curl86/lib/libcurl.a -lz -lssl -lcrypto" bash tools/fastvfs-harness/build_and_run.sh` | `PASS=36 FAIL=0`，退出码 0 |
| FastVFS 内置层 harness | 同上 `build_and_run_builtin.sh` | `PASS=26 FAIL=0`，退出码 0 |
| Emby 离线单测 | `EMBY_SRC_DIR=/home/user/audit-kodi/kodi-r148 EMBY_RAPIDJSON_INCLUDE=/home/user/audit-kodi/deps-headers/rapidjson/include bash tools/emby-r146/run_tests.sh` | `PASS=54 FAIL=0`，退出码 0 |
| 构建后编译门禁 | `bash tools/emby-r146/compile_check_all.sh` | 本机 exit 3 SKIP（无权威 Kodi 基线 tar / `compile_commands.json`）；WB 在 beta65 发布说明中自报构建机 fresh 源码 `16/16` 通过（本机未独立复核） |
| compile_check 假通过回归 | `python3 -B` smoke 34b（临时 build/src/compile_commands + 缺失源码 patch + 正常 cpp） | 缺失源码返回 exit 1 并打印拒绝 0/0；正常样本 `1/1 通过` exit 0；已纳入脚本回归 |
| Emby 补丁编译检查（直接） | `python3 tools/emby-r146/compile_check.py --kodi-src /home/user/audit-kodi/kodi-r148` | 仍因缺少 `compile_commands.json` exit 2（环境阻塞）；需 WB 构建后通过 `compile_check_all.sh` 覆盖 16 个 cpp |
| R152 模板合并校验 | `xml_merge.py config/guisettings.xml device/guisettings.xml` + ET 解析 | 直接子 `<setting>` 24 个，嵌套 setting 0，`locale.language=resource.language.zh_cn`、`audiooutput.guisoundmode=0`、`bluray.playerregion=4`、`filecache.buffermode=4`、`services.webserverpassword=kodi` |
| `kodi-config` 语法/静态 | `sh -n` + `shellcheck -S warning projects/.../scripts/kodi-config` | 通过，无告警 |
| 修改单元语法 | `systemd-analyze verify` 6 个单元 | 无语法告警；仅提示宿主缺少 `/usr/lib/kodi/kodi.sh`、`/usr/lib/coreelec/*.sh` 等目标机路径（预期） |
| 工作区检查 | `git diff --check` | 通过（exit 0） |

### 3.3 dev-expert SELF-AUDIT / 未验证项披露

- **已实际验证**：当前基线 `dfd9fccba4` + R155 改动的源码静态门禁、Python/Shell 全家桶、C/aarch64 ASan、kdk、smoke 离线 251 项（含 34b compile_check 0/0 拒绝回归）、FastVFS 独立 36/36 与内置层 26/26、Emby 离线 54 项、R152 模板 v2 结构、systemd 单元语法。
- **未验证（外部阻塞，不虚报）**：完整 ARM 交叉编译与镜像构建产物、镜像级 112 条 smoke 断言、`compile_check_all.sh` 的构建机 16/16（WB 发布说明自报值，本机无 tar/build 目录无法独立复核）、所有真机行为（开机/默认配置/OTA/关机/待机/Emby/FastVFS）、真实 Emby/HTTPS/弱网/长播内存、日志运行期脱敏扫描。
- **R155 修复与未改边界**：修复 `compile_check.py` 受检 C/C++ 跳过/0 编译仍返回 0 的假通过、`compile_check_all.sh` 目标文件隔离到临时目录、smoke 契约断言；仅改测试/门禁工具与文档，不触碰 Kodi 补丁、镜像内容、版本号或发布说明，beta65 产物不受影响。
- **结论口径**：不能把离线通过或 WB 发布说明自报表述为真机通过；P0-1~P0-5 未关闭前，本版本不具备“可发布签收”条件。

---

## 4. 分阶段修复测试流程（交给 WB 执行）

> 要求：每阶段结束保存命令原始输出到 `docs/fix/` 或 WB 日志目录；发现问题按“一问题一 commit”修复并补测试；不允许通过删除/放宽断言来消除失败。

### Phase 0 — 基线冻结与问题复现（WB 构建机/真机）

**入口**：拿到最新 `coreelec-21-cpm` `dfd9fccba4`（beta65，含 R154）或后续 R155/修复提交。
**动作**：
```bash
git fetch origin coreelec-21-cpm
git checkout coreelec-21-cpm && git pull --ff-only
git log -1 --oneline
bash scripts/lint.sh -v
bash scripts/smoke-test-dune
```
**出口**：基线 commit、lint/smoke 汇总、设备启动失败原始证据（P0-1，若仍失败须为 beta65 新日志而非旧 `boot-1.log`）已归档；明确复现失败场景与预期。

### Phase 1 — 构建机编译、补丁与镜像验证（先做，优先级 P0-2）

**动作**：
1. 在构建机执行 `bash tools/emby-r146/compile_check_all.sh`（缺基线 tar/build 会 exit 3 SKIP，不可当作通过）；脚本会从 `sources/kodi/kodi-e0614*.tar.gz` 解出干净基线，依次 `patch -p1 --fuzz=0 --batch` 应用 FastVFS/Emby 补丁，校验无 `.rej/.orig`，再用真实 `compile_commands.json` 检查全部 16 个 cpp（临时 outdir，不污染仓库）。要求输出 `16/16 通过` 且 exit 0；若出现受检 C/C++ 跳过或 0/0，R155 起直接 exit 1。
2. 完整重编 `scripts/image release` + `scripts/image mkimage`，确认编译 0 error；检查 `kodi.bin` 符号、sqlite soname、`/usr/share/kodi/config/guisettings.xml` v2 扁平 24 项与关键默认值，并归档构建日志、产物 sha256/大小。
3. 有镜像后重跑 `bash scripts/smoke-test-dune`，要求镜像级 112 条不再 SKIP（WB 自报 beta65 为 `PASS=366 FAIL=0 SKIP=30`，需归档原始日志并逐条说明 30 条 SKIP 是否符合预期）；运行 `scripts/ci-local.sh`（配置 `CURL_CFLAGS/CURL_LIBS`、`ANT_BIN`）确认 `compile-check-all` 不再 SKIP、无意外 SKIP。
**出口**：构建日志 + 镜像 sha256/大小 + 补丁应用日志 + smoke 完整 `PASS/FAIL/SKIP` + `compile_check_all.sh` 16/16 全通过；失败则进入 Phase 2 修复回路。

### Phase 2 — 静态/离线门禁与单测回归（每轮修复后都执行）

**动作**：
```bash
bash scripts/lint.sh -v
bash scripts/smoke-test-dune
CURL_CFLAGS="-I<curl>=7.83/include" CURL_LIBS="<curl>/lib/libcurl.a -lz -lssl -lcrypto" \
  bash tools/fastvfs-harness/build_and_run.sh
CURL_CFLAGS="-I<curl>=7.83/include" CURL_LIBS="<curl>/lib/libcurl.a -lz -lssl -lcrypto" \
  bash tools/fastvfs-harness/build_and_run_builtin.sh
EMBY_SRC_DIR=<patched-kodi-src> EMBY_RAPIDJSON_INCLUDE=<rapidjson-include> \
  bash tools/emby-r146/run_tests.sh
```
**出口**：`lint FAIL=0 SKIP=0`；smoke `FAIL=0`（镜像存在时 SKIP 仅允许平台不可执行项且需说明）；harness 36/36、builtin 26/26、emby 54/54；若修复新增行为，必须同步增补 smoke/单测回归断言。

### Phase 3 — 设备恢复与基础配置/电源链路验收（P0-1、P0-3）

**动作**：
1. 先恢复可 boot 的 beta63 或干净恢复介质；用最新 HEAD 镜像分别测试全新刷机与 OTA（保留 `/storage`），保存串口/内核/journal/kodi 日志；若不能进桌面，立即停止后续测试并按 P0-1 采集证据。
2. 按 `docs/fix/R152_DEFAULTS_AND_POWER_AUDIT.md` §6 逐项打勾：中文/24h/按键音关/C 区/Advanced/8080 `kodi/kodi`/改密保留/用户手改语言/按键音/buffermode/区码保留/旧区码 3 纠正；`guisettings.xml` v2 扁平检查；`skin-selfheal.log` 与 marker 检查。
3. 启用 `kodi-data-ram` 做关机→重新挂载检查 userdata/Database 回写；检查 `kodi-tmpfs-log-setup` stop 落盘；多次重启、待机→唤醒 Wi-Fi 与音频无 `snd_pcm_writei -77`；保存 `systemd-analyze blame/critical-chain` 与 `journalctl -b -u kodi -u skin-selfheal -u kodi-data-ram-setup -u kodi-tmpfs-log-setup`。
**出口**：P0-1 关闭（或给出根因+修复 commit）；R152 清单全部有实际结果；任何配置未生效项复现步骤+日志入 issue。

### Phase 4 — Emby / FastVFS 真机功能与安全回归（P0-4、P0-5、P1-1）

**动作**：
1. 按 `docs/wb-handoff-R147-native-emby.md` §1.4、§2 与 `docs/audit-R148-emby-followup-fixes.md` §四逐项执行；按 `docs/wb-test-fix-R145-fastvfs.md` §P0-3/P0-4/P1 逐项执行。
2. 每条测试记录：设备/固件版本、输入、预期、实际、脱敏日志关键行；播放类记录起播耗时、Seek、内存/耗时。
3. 采集 `kodi.log` 后先执行脱敏检查，再提交；重点确认 `FastVFS:`、`bypasses Kodi CFileCache`、`resolved playback`、`removed stored Emby password` 等日志证据。
**出口**：P0-4/P0-5 清单全部打勾；P1-1 运行期日志扫描 0 泄漏（或已修复并补回归）；发现缺陷单独 commit 修复并重跑 Phase 2。

### Phase 5 — 收口、复审与发布签收

**动作**：
1. 针对每个修复 commit 重跑 Phase 2 全套；有镜像变更重跑 Phase 1/3/4 相关项。
2. 更新 `docs/` 与 `scripts/smoke-test-dune` 回归断言；`git diff --check` 干净；提交/推送 `coreelec-21-cpm`。
3. 提交回报格式：commit 列表 + 每项变更摘要 + 构建日志（错误数、产物 sha256）+ lint/smoke/ci-local/harness/emby 汇总 + 真机清单勾选与脱敏日志片段 + 未关闭风险。
**出口**：所有 P0 关闭；P1 要么关闭要么有经确认的风险接受记录；文档与代码同步；WB 回报归档后本轮交接关闭。

---

## 5. 真机验收命令速查（R152 & 排障）

```bash
# 默认配置/格式检查（设备 SSH）
cat /storage/.kodi/userdata/guisettings.xml
grep -nE 'locale.language|use24hourclock|guisoundmode|guisoundvolume|playerregion|webserver|buffermode' \
  /storage/.kodi/userdata/guisettings.xml
grep -iE 'resource.language|unable to read value of setting' /storage/.kodi/temp/kodi.log
cat /storage/.kodi/temp/skin-selfheal.log
ls -l /storage/.config/.cn-defaults-r143-selfheal-v2 /storage/.config/.cn-defaults-r151-cache-default

# 开机/关机链路
systemd-analyze blame | head -30
systemd-analyze critical-chain kodi.service
journalctl -b -u kodi -u skin-selfheal -u kodi-data-ram-setup -u kodi-tmpfs-log-setup --no-pager

# 8080 与 Emby 日志（先确认脱敏再外发）
curl -sS -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8080/
grep -n 'EmbyLibrary: sync complete\|resolved playback\|removed stored Emby password' /storage/.kodi/temp/kodi.log
grep -n 'FastVFS\|bypasses Kodi CFileCache' /storage/.kodi/temp/kodi.log
```

---

## 6. 附：本轮交付物与变更边界

- 新增/更新：`docs/wb-handoff-R153-known-issues.md`（本文件，已更新 R154/beta65/R155 状态）、`docs/audit-R154-R155-beta65-followup.md`（R154/beta65 源码与文档审计、R155 门禁修复证据）。
- 代码（仅门禁工具/测试，不入镜像）：`tools/emby-r146/compile_check.py`（拒绝 0/0 与受检 C/C++ 跳过假通过）、`tools/emby-r146/compile_check_all.sh`（临时 outdir 隔离）、`scripts/smoke-test-dune`（R154 契约断言 + 34b 回归）、`scripts/lint.sh`（过期计数注释）、`tools/emby-r146/README.md`。
- 未改：Kodi 补丁、`options` 版本标签（`1.0.1R1beta65`）、`release-notes-1.0.1R1beta65` 与任何镜像打包内容；无需递增 beta 版本或重刷 beta65 产物。
- 测试环境临时依赖：`/tmp/curl86` 静态 curl 8.6.0 仅用于本轮 harness 复测，不进入仓库/镜像。
- 交付对象：WorkBuddy（构建机 + 真机）；问题编号 P0-1~P0-5 / P1-1~P1-5 / P2-1~P2-6 可直接用于 commit message 与回执逐项勾选。