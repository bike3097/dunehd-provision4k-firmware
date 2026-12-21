# R195：v5.1 日志包复查报告与源码补漏

日期：2026-12-21  
复查对象：`dune-logs-v5.1-20261221_174716.tar.gz`（真机自检 v5.1，固件 `1.0.1R1beta71` / `BUILD_ID=c6076ba4889c33f1e7bc888d2306693194ab7237` / 皮肤 `2.0.0~rc153`）  
复查时源码：`coreelec-21-cpm` HEAD `33d787da90`（R194，目标版本 beta72 / 皮肤 rc155）  
关联：`docs/wb-followup-R192-iso-playback.md`、`docs/fix/patches/R192-iso-playback.patch`、`docs/wb-followup-R193.md`、`docs/wb-followup-R195.md`

## 一、结论摘要

- 日志包生成成功：16 个文件采集成功、10 个 MISS（均为未启用/未产生的可选日志，不是故障）；自检 **PASS=119 / WARN=2 / FAIL=0**。
- 两个自检 WARN 中，**1 个是真实问题**（`kodi-fs-maintain-boot.service` 203/EXEC），**1 个是自检误报**（皮肤 `VideoOSD.xml` 停止键已改为 `OsdMenuRow` 公共类传参，旧检查仍只搜 `id="70046"`）。
- `kodi.log` 共 606 行，含 **4 条 error + 8 条 warning**：4 条 error 中 1 条 UPower 无害噪声、3 条与 ISO 15037 播放异常同源；8 条 warning 中 4 条为 ISO/Emby 播放异常同源、4 条为上游/探测无害噪声。
- 日志核心故障仍是 **91 GB ISO 播放：无声音、OSD 导航被占用/打不开、卡顿、停止后重开失败**。R192 已在仓库改默认 `disc.playback=2` 并落地 FastVFS 403 刷新重试，Kodi C++ 补丁（PSR15 音频能力、跳过 ISO ActiveArea 扫描等）仍待 WB 合入重编；beta71 未生效。
- 本轮复查发现并修复 **4 项遗漏**：
  1. **R195** 发布说明 `DialogTextViewer` 每次 Kodi 启动重复弹：日志 `ce-debug_info` 的 `/storage/.config/boot.hint` 仍为 `UPDATE`，CoreELEC-settings 只在 `kodi-halt/poweroff/reboot` 经 `kodi-after` 消费，`systemctl restart kodi` 或异常断电不消费；R195 在 `service.py` 展示前写回 `OK`。
  2. **R195** 存量设备 `disc.playback=1` 升级后不会读新模板默认值：`cn-defaults-heal.py` 增加一次性迁移 1→2（保留用户手改 0/1，缺失补 2）。
  3. **R195** `kodi-fs-maintain-boot.service` 203/EXEC：`package.mk` 在 `post_install` 增加最终镜像兜底拷贝/赋权，service 改为 `/bin/sh /usr/bin/kodi-fs-maintain boot`；smoke 新增镜像脚本断言，selftest 新增文件维护服务检查。
  4. **R195** `dune-selftest.sh` 停止键检查兼容 `OsdMenuRow` 公共类并升级 **v5.2**；smoke mock 改为 rc155 include 结构并新增 R195 回归断言。
- beta72 仍未在云主机编出镜像；R192 C++ 补丁与 R195 需 WB 一起合入 clean build，真机复测后再闭环。

## 二、真实问题（按严重度）

### P1-1 ISO 播放异常（无声音 / 无法呼出 OSD 导航 / 卡顿 / 停止后重开失败）

日志时间线（2026-12-21）：

| 时间 | 日志现象 | 归因 |
|---|---|---|
| 17:43:10 | `Loading skin file: DialogTextViewer.xml`；`ce-debug_info` 中 `boot.hint=UPDATE` | 升级后发布说明弹窗，占用初始焦点；boot.hint 未被消费 |
| 17:46:05 | `warning Create - unsupported protocol(emby) in emby://play/15037.iso?mimetype=application%2foctet-stream` | 初始探测告警（无害，随后由 CEmbyFile 正常打开） |
| 17:46:05–08 | `EmbyService: resolved playback for 15037 (external-direct; container=strm; iso=yes)`、`FastVFS: opened size=91409088512 range=1 video=1 iso=1` | Emby 成功解析 91,409,088,512 字节 ISO |
| 17:46:08–11 | `audio capability PSR15 0x0001 from HDMI sink`；随后 45 次 `FastVFS: worker reset` | TV EDID 仅 PCM 2ch -> PSR15=0x0001；BD-J 菜单选到无音轨 playlist；ActiveArea 扫描整盘致反复读盘 |
| 17:46:21 | `Creating audio stream (codec id: 86019, channels: 6, sample rate: 48000, no pass-through)` | 有流但实际解码/输出异常（`codec_pause p->has_audio=0`、`decoder timeout - elf:[5002ms]`） |
| 17:46:56 | `error CAMLCodec::GetPicture ... decoder timeout - elf:[5002ms]` | 解码超时（R192 补丁目标） |
| 17:47:03 | `warning FastVFS: open failed url=http://192.168.1.9:5211/...1917 ...iso`、`error CEmbyFile: failed to open resolved stream for 15037` | 停止后重开命中 CDN 签名过期/缓存失效 |
| 17:47:03 | `error GetDirectory - Error getting udf://emby.../BDMV/STREAM`、`warning no scannable .m2ts under emby://play/15037.iso` | 二次打开失败后 ActiveArea 扫描找不到可扫 m2ts |

结论与源码状态：

- `disc.playback=1`（BD-J 菜单）+ PCM-only TV 的 PSR15=0x0001 共同触发无音轨/菜单态；R192 已把仓库默认 `projects/Amlogic-ce/devices/Amlogic-ng/kodi/guisettings.xml` 改为 `disc.playback=2`，并提交 C++ 补丁 `docs/fix/patches/R192-iso-playback.patch`（PSR15 固定、跳过 ISO ActiveArea 扫描、discSource 纳入 iso/img）。
- FastVFS 403 刷新重试已在 `tools/fastvfs-harness/src/CurlBuffer.cpp` + `kodi-101.50-builtin-fastvfs.patch`（R192）。
- **R195 补齐**：`cn-defaults-heal.py` 对存量设备 `disc.playback=1` 做一次性迁移到 2，并在每次启动补齐缺失节点为 2；后续用户手改 0/1 保留。
- **仍待 WB**：合入 R192 C++ 补丁并 clean 重编 Kodi；beta71 真机未生效，需 beta72 复测。

### P1-2 `kodi-fs-maintain-boot.service` 203/EXEC（真实服务失败）

- 证据：`journalctl.txt` 17:44:54 `Starting kodi-fs-maintain-boot.service... Main process exited, code=exited, status=203/EXEC ... Failed to start`；selftest `[WARN] systemd failed 单元 :: kodi-fs-maintain-boot.service`。
- 源码核查：`projects/Amlogic-ce/packages/mediacenter/kodi-fs-maintain/package.mk` 的 `makeinstall_target` 有拷贝+`chmod +x`，timer/service 安装、`enable_service kodi-fs-maintain-boot.timer` 均存在；但 beta71 构建日志只证明 `INSTALL kodi-fs-maintain` 跑了，不能证明镜像内 `/usr/bin/kodi-fs-maintain` 可执行存在（缺镜像文件断言，属门禁遗漏）。
- R195 修复（双重保障）：
  - `post_install` 在最终镜像安装阶段再次从 `${PKG_DIR}` 拷贝并 `chmod 0755 /usr/bin/kodi-fs-maintain`；
  - service `ExecStart=/bin/sh /usr/bin/kodi-fs-maintain boot`，不依赖脚本执行位/shebang；
  - `smoke-test-dune` 新增镜像 `/usr/bin/kodi-fs-maintain` 存在/可执行/`sh -n` 通过及 service 显式 `/bin/sh` 断言；
  - `dune-selftest.sh` v5.2 section 18 新增“文件维护服务”检查（脚本可执行+语法、service+timer 存在）。
- 真机根因（beta71 镜像内脚本实际是否缺失/权限为何丢失）需 WB 构建 beta72 后核对，若复测仍失败，请把镜像 `ls -l /usr/bin/kodi-fs-maintain`、`systemctl status kodi-fs-maintain-boot.service -l` 贴回交接单。

### P2-1 发布说明 `DialogTextViewer` 重复弹抢焦点

- 证据：`ce-debug_info.txt` 中 `/storage/.config/boot.hint` = `UPDATE`，`kodi.log` 17:43:10 加载 `DialogTextViewer.xml`；R192 真机在 `systemctl restart kodi` 后每次启动约 4 秒又弹，需手动 Back 才能操作 OSD。
- 根因：`service.coreelec.settings` 的 `service.py` 只在 `BOOT_HINT == 'UPDATE' and HAS_RNOTES` 时打开发布说明，从不消费 hint；`kodi-after` 只在 kodi-halt/poweroff/reboot 的 `ExecStartPre` 运行，`systemctl restart kodi` 或异常断电不会执行。
- R195 修复：新增 `CoreELEC-settings/scripts/patch-r195-release-hint.py`，在 `post_patch` 注入 `service.py`，展示前把 `/storage/.config/boot.hint` 写为 `OK`（幂等，含 `R195_RELEASE_HINT_CLEAR` 标记）；smoke 新增幂等/编译/写回断言。

### P2-2 存量 `disc.playback` 迁移遗漏

- 证据：日志 `guisettings.xml` 中 `disc.playback=1`；源码此前只在默认模板改为 2，没有存量用户迁移；`grep disc.playback` 仅命中默认模板和文档。
- R195 修复：`cn-defaults-heal.py` 新增 `MARKER_R195_DISC_PLAYBACK`，首次升级一次性把 `disc.playback=1` 改 2，之后保留用户手改 0/1；缺失节点每次启动补 2（避免回落简单菜单 0）；smoke 增加三种场景断言。

### P2-3 自检停止键误报（自检脚本问题，非皮肤问题）

- 证据：日志 selftest `[WARN] 皮肤播放页停止键 :: 更多浮层缺停止键`；但当前源码 `VideoOSD.xml` 已通过 `OsdMenuRow` 公共类传 `<param name="id" value="70046"/>` + `RunScript(script.dune-control,stop)`，R129/R180/R181/R194 功能存在。旧检查只搜 `id="70046"` 文本，smoke mock 也仍旧式 `<control id="70046">`，导致门禁误判 PASS 结构。
- R195 修复：`dune-selftest.sh` v5.2 同时接受旧式 `id="70046"` 与 `OsdMenuRow` 的 `content + name="id" value="70046"` + `dune-control,stop`；smoke mock 更新为 include 结构并新增“无 WARN”回归断言。

## 三、`kodi.log` 4 error + 8 warning 分类

| 类型 | 数量 | 原文/位置 | 判定 | 当前源码状态 |
|---|---:|---|---|---|
| error | 1 | `DBus error: org.freedesktop.DBus.Error.ServiceUnknown ... UPower`（17:43:03） | 无害：CoreELEC 无 upower 服务 | 不修，上游固定噪声 |
| error | 1 | `decoder timeout - elf:[5002ms]`（17:46:56） | 真实：ISO 解码超时 | R192 Kodi 补丁（待 WB 重编） |
| error | 1 | `CEmbyFile: failed to open resolved stream for 15037`（17:47:03） | 真实：停止后签名过期重开失败 | R192 FastVFS 403 重试（仓库已有，待 beta72 复测） |
| error | 1 | `GetDirectory - Error getting udf://emby.../BDMV/STREAM`（17:47:03） | 真实：重开失败后的二次目录扫描 | R192 ActiveArea/ISO discSource 补丁（待 WB） |
| warning | 1 | `JSONRPC: Could not parse type "Setting.Details.SettingList"`（17:43:05） | 无害：Kodi 启动 JSON-RPC 类型探测，随后解析成功 | 不修，上游噪声 |
| warning | 1 | `Create - unsupported protocol(emby) in emby://play/15037.iso?mimetype=...`（17:46:05） | 无害：初始探测走 DirectoryFactory 无 emby 分支；紧随 `CEmbyFile: playback path ...` 正常打开 | 可后续在 WB 补目录探测分支降噪，非阻断 |
| warning | 2 | `Create - unsupported protocol(emby) in emby://play/`（17:46:05 / 17:46:11） | 无害：Bluray 打开时对父目录探测 | 同上，非阻断 |
| warning | 2 | `unhandled libbluray event 34 [param 1]`（17:46:14 / 17:46:16） | 无害：libbluray 事件 34 未处理，上游常态 | 不修，非阻断 |
| warning | 1 | `FastVFS: open failed url=http://...1917...iso`（17:47:03） | 真实：403 过期签名 | R192 FastVFS 重试（仓库已有） |
| warning | 1 | `no scannable .m2ts under emby://play/15037.iso`（17:47:03） | 真实：ISO 扫描无结果 | R192 ActiveArea 跳过 ISO 扫描（待 WB） |

`dmesg.txt` 关键字命中 49 行全部属已知白名单（44 行启动噪声 + 5 行 WiFi 首载失败后自愈），无 panic/OOM/segfault/crash；`journalctl` 当前 boot 除 kodi-fs-maintain-boot 外无失败服务。

## 四、警告/自检 WARN 汇总

- selftest WARN 2：`systemd failed 单元 :: kodi-fs-maintain-boot.service`（真实，见 P1-2，R195 兜底+门禁）；`皮肤播放页停止键`（误报，见 P2-3，R195 修）。
- kodi.log 4 error + 8 warning：见上表，其中 6 条与 ISO 播放同一事件链，6 条为无害噪声。
- `boot-3.log`（历史 boot-1，非本轮）`M2=112.54s / M3=127.97s` 是旧日期历史慢启动记录；本轮最新 `boot-1.log`（源 `boot-4.log`）已恢复 `M1=9.33s / M2=12.41s / M3=26.43s / total=17.1s`，不构成当前故障。
- MTU 探测提示“网关不可达，跳过”：只读探测未改配置；eth0 未插网线、wlan0 正常，非故障。
- 日志 MISS 10 项：`kodi.old.log`、`kodi_crash.log`（无崩溃）、`dune-control.log`（本 boot 未走该动作）、旧自愈 `.old`、`aipq_preset`（未应用档位）、`dovi5.1.log`、`/storage/.config/dovi5.conf`（用 `/etc` 默认）、device-guard 状态与 model，均属可选文件未产生。

## 五、正常/无问题信息（日志已核验）

- **版本/升级**：beta71，`BUILD_ID` 与构建记录一致；`KERNEL.md5/SYSTEM.md5 OK`，beta68→beta71 升级写 boot 文件成功；`boot.status=OK`；`/flash` 只读、50% 占用；`/storage` 0%。
- **启动耗时**：最新 boot-4.log（报告内 boot-1.log）M1=9.33s、M2=12.41s、M3=26.43s，总 17.1s；无重启循环；历史 boot-2 为 M3=40.12s，历史 boot-1 为 127.97s（旧日期）。
- **网络**：wlan0 192.168.1.13，operstate=up，路由+DNS 192.168.1.1 正常；WiFi 首载 5 行 dhd 失败经 step0 硬件复位自愈，真 MAC 生效；国家码配置 `ccode=CN`/`country_list=CN` 到位（运行时 `country 00: DFS-UNSET` 为 Broadcom 已知假阳性）；eth0 down 未插线正常；MTU 均 1500。
- **硬件/内核**：S905X4 4 核、kernel 4.9.269、温度 41°C、MemAvailable 2,524,884/3,854,024 kB（65%）、无 kodi_crash/gdb 卡死；Mali/dovi/dovi5/FEL 前置齐全；AUCPU 固件 SHA 校验通过；无 OOM/panic/segfault。
- **音频策略**：TV EDID PCM-only，`audio-passthrough-policy` 正确设 passthrough=OFF、2.0 声道；热插拔 `applied ok=5 skip=3 fail=0`（3 个 skip 为 eac3/dtshd/truehd 隐藏项），非故障。
- **DV/VS10**：`dovi5.conf ENABLE=yes STRICT=yes FEL=yes DV_OUTPUT=auto HDR10_BYPASS=yes DESKTOP_DV=no`；`dovi5.ko unchanged and loaded`；电视不支持 DV 时 `TV not support DV, clr dv_vsif` 属预期；AI PQ 核心节点 5/5 存在，未写 preset（人工未应用）。
- **服务/自愈/皮肤/Kodi**：JSON-RPC pong、SSH 22、8080 鉴权正常；skin-selfheal / cn-defaults-heal / webserver-selfheal 完成；13 个自研 systemd 单元、10 个核心脚本齐全；guisettings v2 扁平 487 项无重复、zh_cn、24h、C 区 4、buffermode=4、guisound=0、skin.bluray rc153 加载；主题同步四项一致；无 focus failed / ProbeResolutions failed / customEmby 冲突；自检 119 PASS 覆盖版本/内核/网卡/蓝牙/AUCPU/Mali/dovi5/JSON-RPC/SSH/皮肤/确认框/Emby 符号与 0600 会话/12 条 DB 路径/5 次解析/日志脱敏扫描等。
- **Emby 同步与清理**：279 movies（101 ISO）、11 shows、192 episodes、1 favourite；清理扫描移除 0 stale show/movie、192 条历史重复 episode、293 个孤儿文件与 0 空路径；legacy path migration 0；sync-complete 后 playback cache 0 entries cleared；15037 解析 external-direct/strm/iso 正常，Stream 打开到 91 GB FastVFS 会话；均为正常且 R183/R184 清理逻辑已生效。
- **日志包内容**：16 文件齐全、manifest 完整，敏感信息扫描 kodi.log 无 api_key/X-Emby-Token/Authorization/accessToken；无 kodi_crash.log。

## 六、源码修复状态矩阵

| 项 | v5.1 日志/真机现象 | 当前源码（R194 HEAD） | 本轮 R195 | 结论 |
|---|---|---|---|---|
| ISO PSR15 无音轨/无声音 | PSR15 0x0001、选到无音轨 playlist | 默认 `disc.playback=2`；`docs/fix/patches/R192-iso-playback.patch`（WB 待合入） | 存量 1→2 迁移 | 仓库部分完成，待 WB clean build 复测 |
| ISO 卡顿/ActiveArea | 91GB ISO 45 次 reset、no scannable .m2ts | R192 C++ patch（WB 待合入） | 无 | 待 WB |
| 停止后 403 重开失败 | FastVFS open failed/CEmbyFile fail | FastVFS 403 重试已在仓库 | 无 | 待 beta72 复测 |
| OSD 导航被抢焦点 | kodi.log DialogTextViewer；boot.hint=UPDATE | 未修（仅 R192 观察） | service.py 消费 boot.hint | 已修代码，待重编 |
| kodi-fs-maintain-boot 203/EXEC | journal/selftest WARN | makeinstall 已有，缺门禁/兜底 | post_install 兜底+`/bin/sh`+selftest/smoke | 已加固，待 beta72 核对镜像 |
| 停止键自检误报 | selftest WARN | selftest 仍搜 id="70046"（v5.1） | selftest v5.2 兼容 include + smoke mock | 已修 |
| Emby 重复行/孤儿清理 | 192 episode + 293 orphan 清理 | R183/R184 已实现并生效 | 无 | 已正常，无需改 |
| WiFi 首载失败自愈 | 5 行 dhd 失败后 wlan0 up | 既有自愈生效 | 无 | 正常，无需改 |
| Emby unsupported protocol / libbluray event 34 / JSONRPC / UPower | kodi.log 6 条噪声 | 未处理（无害） | 无 | 记录为已知噪声，非阻断 |
| 日志包敏感信息 | guisettings 含 Emby 用户名/内网地址/默认 Web 口令，fw_printenv 含 MAC/序列号 | selftest 仅扫描 kodi.log 的 token | 无 | 需分发前脱敏（见下） |

## 七、R195 变更清单

- `projects/Amlogic-ce/packages/mediacenter/CoreELEC-settings/scripts/patch-r195-release-hint.py`（新增）+ `package.mk` post_patch 调用：发布说明展示前写 `/storage/.config/boot.hint=OK`。
- `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/cn-defaults-heal.py`：`disc.playback` 1→2 一次性迁移，缺失补 2，保留 0/1。
- `projects/Amlogic-ce/packages/mediacenter/kodi-fs-maintain/package.mk` + `system.d/kodi-fs-maintain-boot.service`：安装兜底与显式 `/bin/sh` 执行。
- `packages/addons/script/dune-features/scripts/dune-selftest.sh`：v5.2；停止键兼容 `OsdMenuRow`；新增文件维护服务检查。
- `scripts/smoke-test-dune`：R195 四组回归断言，R133 mock 改 rc155 include 结构。
- `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta72`：补充 R195 条目并更新 selftest v5.2。
- 交接：`docs/wb-followup-R195.md`（WB 构建/验收步骤，接续 R193 文档）。

## 八、未闭环/需 WB 处理

1. R192 Kodi C++ 补丁合入并 clean 重编 Kodi（beta72）；否则 ISO PSR15/ActiveArea 修复仍不生效。
2. beta72 构建后核对镜像 `/usr/bin/kodi-fs-maintain` 可执行、`kodi-fs-maintain-boot.service` 不再 failed，并用物理遥控复测 OSD 导航/声音/卡顿/停止重开。
3. 用存量 `/storage` 升级 beta72 验证 `disc.playback` 1→2、发布说明只弹一次；新刷机验证默认主电影。
4. 站点/发布页的 `dune-selftest.txt` 更新为 v5.2 并同步 SHA；beta72 镜像版本/发布说明一致。
5. 非阻断降噪候选：`unsupported protocol(emby)`（3 条）、`unhandled libbluray event 34`（2 条）、JSONRPC/UPower 噪声；如需彻底零警告可在后续 Kodi 补丁处理。
6. 日志包脱敏：当前打包包含 guisettings 明文默认 Web 口令、Emby 用户名/内网地址、fw_printenv 设备标识；建议 WB/发布流程在对外分享前脱敏，后续 selftest 可扩大扫描范围（本轮未改打包逻辑）。

## 九、本地门禁（提交前实际复跑）

| 门禁 | 结果 |
|---|---|
| `bash scripts/smoke-test-dune` | PASS=305 FAIL=0 SKIP=113（本机无镜像/target，113 条镜像级判据 SKIP） |
| `bash scripts/verify-kdk --strict` ×2 | 两次均 errors=0 warnings=0 muted=0，PASS |
| `python3 scripts/verify-skin-clean.py` | PASS（include 55 全使用、media 111 全引用、透明误用 0） |
| `python3 scripts/skin_button_contract.py` | PASS（78 checks） |
| `bash scripts/lint.sh -v` | FAIL=0 SKIP=1（Python/Shell/C/cppcheck/clang-tidy/ASan/kdk 通过；aarch64 交叉 ASan 因工具未装 SKIP） |
| 补丁/脚本自测 | R195 service.py 补丁幂等且 `py_compile -W error` 通过；`cn-defaults-heal.py` R195 迁移场景全通过；`dune-selftest.sh` `sh -n` 通过 |

## 十、R196 更正（后续两份测试日志复查）

后续用户上传的 `kodi.old.log` / `kodi.log`（beta71）显示同一批 `idEpisode=1..192` 在 19:59 再次被 `EmbyLibrary: removing duplicate episode row` 清理，证明 R195 第八节把“192 条重复 episode 清理”判为已正常自愈不成立。R196 根因定位为 `CleanupStale` 的 `GetEpisodesNav` 基础路径导致 `tvshowid` 被忽略、每个 show 枚举全库分集并误删，已在 `bb6ddd1d86` 修复（详见 `docs/fix/R196_log_followup_fixes.md` 与 `docs/wb-followup-R196.md`）；同时补齐 `DefaultBackground` include、FilteredMovies SQLite 锁重试/JSON-RPC 回退、FastVFS 尾块失败日志字节数。
