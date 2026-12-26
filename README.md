# DuneHD Pro Vision 4K / 腾讯极光 4 Pro 定制 CoreELEC 固件

面向 **腾讯极光 4 Pro（Dune HD Pro Vision 4K，Amlogic S905X4-J）** 的 CoreELEC 21 + Kodi 21.3 定制固件源码树。固件基于 CoreELEC / LibreELEC 构建体系，长期维护 OPPO UDP-203 风格皮肤 `skin.bluray`、FastVFS / 原生 Emby 播放链路、蓝光原盘与音频能力、系统工具及真机自检。

> 本 README 已替换为当前定制固件说明，不再沿用上游 CoreELEC 通用模板。固件仍遵循上游 GPLv2 许可与版权声明（见文末）。

## 当前版本

| 项目 | 当前值 |
|---|---|
| 固件版本 | `1.0.1R1beta102`（源码修复，未 WB 构建；R255：详情页「继续播放」条件改为 `ListItem.IsResumable`，与 Kodi 21.3 `GUIDialogVideoInfo` 的 `GetResumePoint().IsPartWay()` 一致——未播放/已看完隐藏、有断点显示并 `Play(true)` 从书签续播；皮肤升至 `2.0.0~rc175`；配套 DuneRemote v1.5.0 新增「历史播放」页签，电影/剧集/其他分类持久记录与断点续播，102/102 单元测试通过；详见 docs/fix/R255_resume_history.md、docs/wb-followup-R255.md、docs/fix/R255_checks_push_log.md、release-notes-1.0.1R1beta102。上一轮 `1.0.1R1beta101`（R254：Amlogic 4.9.269 内核稳定安全回填与热路径/网络默认参数优化——新增 `linux-12-r254-stable-security-backports.patch`（304 个 Linux 4.9 LTS 稳定提交、228 文件、+2534/-1102 行，覆盖 Bluetooth/AF_UNIX/AF_PACKET/ext4/UDF/CIFS/mm/BPF/ALSA/DVB/USB 等）、`linux-13-r254-irq-debug-static-key.patch`（debug_lockup 的 `irq_check_en` 改 static key，默认关闭时 `local_irq_*` 不再调用跟踪函数）；配置启用 `BPF_UNPRIV_DEFAULT_OFF`/`SLAB_FREELIST_RANDOM`/`STRICT_DEVMEM`，禁用 `DEVKMEM`/`SCHEDSTATS`/`DEBUG_ATOMIC_SLEEP`，默认 BBR+fq；Kodi 补丁仍 30 个；详见 docs/fix/R254_kernel_optimization.md、docs/wb-followup-R254.md、docs/fix/R254_upstream_backports.tsv）；上一轮 beta100/R253 播放热路径审计见 docs/fix/R253_player_hotpath_audit.md；上一版 beta99/R252 见 docs/fix/R252_screenshot_at_end_fix.md） |
| 分支 / 远端 | `coreelec-21-cpm` → `origin`（`dunehd-provision4k-firmware`） |
| Kodi | 21.3 Omega（CPM / Dolby Vision 兼容补丁） |
| Kodi 补丁序列 | `101.50 → 102 → 103 → 104 → 105 → 106 → 107 → 108 → 109 → 110 → 111 → 112 → 113 → 114 → 115 → 116 → 117 → 118 → 119 → 120 → 121 → 122 → 123 → 124 → 126 → dovi-cmv40-compat → 128 → 129 → 130 → 131`（共 30 个；129 R251 EOF 修复，130 R252 截屏帧尾抓帧修复，131 R253 播放热路径审计优化；R254 内核轮不改 Kodi 补丁，仍 30 个） |
| 皮肤 | `skin.bluray 2.0.0~rc175`（R255：DialogVideoInfo「继续播放」改用 `ListItem.IsResumable`，有断点显示并从 Kodi 书签续播，未播放/已看完隐藏；上一版 `2.0.0~rc174`：R249 MyVideoNav 返回主界面去除 180ms 关闭淡出等待，R250 移除底部导航自定义剧库入口恢复 7 槽×9 候选与原生视频库） |
| 系统脚本 / 插件 | `script.dune-control 1.0.17`（R250 槽位选择器移除剧库项，Emby 总开关保留）；`plugin.video.filteredmovies 1.6.8 + 0010`；`script.tinyppi 2.13.0`（补丁 0001 R249 原生 DV 元数据标签回退，2.7.6 旧版物理移除）；`dune-features 1.0.12`；`dune-selftest v6.4`（v5.7–v6.4 随 beta97 进入镜像） |

> 版本唯一来源：`projects/Amlogic-ce/devices/Amlogic-ng/options` 的 `DUNE_RELEASE_TAG`。发布说明为同目录 `release-notes-${DUNE_RELEASE_TAG}`；镜像 tag、`/etc/os-release`、`/etc/release-notes` 均由该值同步生成。
>
> 最新修复与 WB 总交接见 `docs/fix/R255_resume_history.md`、`docs/wb-followup-R255.md`、`docs/fix/R255_checks_push_log.md`、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta102`（R255：详情页「继续播放」条件改用 `ListItem.IsResumable` 与 Kodi 21.3 书签判定一致，皮肤 2.0.0~rc175 / 固件 1.0.1R1beta102；DuneRemote v1.5.0 历史播放与续播，APK `DuneRemote-v1.5.0.apk` SHA-256 `6029cfcfd91e0fe6708a97c5894a0e9583de6dc6ecb759ff58559a52a0cbab1e`；源码修复待 WB 构建）；上一轮 `docs/fix/R254_kernel_optimization.md`、`docs/wb-followup-R254.md`、`docs/fix/R254_checks_push_log.md`、`docs/fix/R254_upstream_backports.tsv`、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta101`（R254：Amlogic 4.9.269 内核 304 个上游稳定安全/稳定性提交回填 + debug_lockup 中断开关 static key 优化 + BPF/SLAB/STRICT_DEVMEM 加固与默认 BBR+fq，源码修复待 WB 构建）；上一轮 `docs/fix/R253_player_hotpath_audit.md`、`docs/wb-followup-R253.md`、`docs/fix/R253_checks_push_log.md`、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta100`（R253：播放热路径与 FastVFS/ActiveArea/EOF watchdog 审计优化，源码修复待 WB 构建）；上一轮 `docs/fix/R252_screenshot_at_end_fix.md`、`docs/wb-followup-R252.md`、`docs/fix/R252_checks_push_log.md`、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta99`（R252：参考 CoreELEC 22 截图源码改用帧尾回调抓帧修复截屏花屏）；上一轮 上一轮 `docs/fix/R251_wifi_lockup_and_eof_fix.md`、`docs/wb-followup-R251.md`、`docs/fix/R251_checks_push_log.md`、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta98`（R251：FEL ISO 片尾 20s 修复补丁 129 + WiFi DPC 线程化/CPU1 隔离/L1SS 关闭，源码修复待 WB 构建）；上一轮 `docs/fix/R250_remove_juku_entry.md`、`docs/wb-followup-R250.md`、`docs/fix/R249_log_review_fix.md`、`docs/wb-followup-R249.md`、`docs/fix/R249_checks_push_log.md`（R249：beta96 真机日志复查——TinyPPI 21.3 DV 元数据原生标签回退、删除 125/127 恢复单 Worker、补丁 128 缓存抖动守卫、皮肤 rc173 返回即时、27 补丁，beta97 已 WB 构建发布）、`docs/fix/BETA97_WB_BUILD_RECEIPT.md`（beta97 WB 干净解包构建、审计、门禁与产物 SHA256、真机验收单）、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta97`；上一轮 `docs/fix/BETA96_WB_BUILD_RECEIPT.md`（beta96 WB 审计加固、增量构建与发布回执）、`docs/fix/R248_log_review_fix.md`、`docs/wb-followup-R248.md`、`docs/fix/R248_checks_push_log.md`（R248 beta96）；上一轮 `docs/fix/R247_fastvfs_iso_parallel_prefetch.md`、`docs/wb-followup-R247.md`、`docs/fix/R247_checks_push_log.md`、`docs/fix/BETA95_WB_BUILD_RECEIPT.md`；上一轮 `docs/fix/R246_screenshot_corruption_fix.md`、`docs/fix/BETA94_WB_BUILD_RECEIPT.md`；更早见 `docs/fix/R244_audit_today.md`、`docs/wb-followup-R244.md` 及 `docs/fix/R243_volume_curve.md`、`docs/wb-followup-R243.md`、`docs/fix/R242_emby_juku_switch.md`、`docs/wb-followup-R242.md`、`docs/fix/R241_skin_ui_layout.md`、`docs/wb-followup-R241.md`、`docs/fix/R240_sqlite_audit_fix.md`、`docs/wb-followup-R240.md`、`docs/fix/R239_aipq_restore_search_plugin.md`、`docs/wb-followup-R239.md`、`docs/fix/R238_dt_dl_dts_pairing.md`、`docs/wb-followup-R238.md` 等历史交接单与 `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta93`。 |

## 主要特性

- **详情页续播与 DuneRemote 历史播放（R255）**：`DialogVideoInfo.xml` 的「继续播放」按钮（id=9）可见条件改为 `ListItem.IsResumable`，与 Kodi 21.3 `CGUIDialogVideoInfo::Update()` 的 `GetResumePoint().IsPartWay()` 一致：未播放/已看完隐藏，有书签显示并走原生 `Play(true)` 从断点续播；「播放」（id=8）仍从头播放。DuneRemote v1.5.0 媒体页新增「历史播放」页签，按电影/剧集/其他分类持久保存（最多 300 条），记录播放快照断点、同步 Kodi 视频库 `lastplayed`，点击条目续播（Kodi `Player.Open(resume=true)`，Emby/直链 `Player.Seek`），≥95% 清除续播点。
- **播放与缓存链路**
  - 内置 FastVFS（`vfs.stream.fast` 2.2.0 移植）：HTTP/HTTPS/Emby 视频流 Range 预读、2MB LRU、100MB RingBuffer、403 错误页隔离与签名刷新、URL 日志脱敏；命中 FastVFS 或 `emby://` 时在 `CFile::Open` 旁路 Kodi `CFileCache`，网络/Emby 播放只保留 FastVFS 一层缓存。
  - R222 / 补丁 113：物理删除 `CBlurayIsoCache`、`blurayisocache` 配置及已无调用方的 `IsFastVFS()` 判据；ISO 直接走底层文件流，不再叠加第二套 ISO 页缓存。ISO 随机元数据读与 Random/Range 直取逻辑保留；跳过阻塞尾块预取与 ISO/UDF ActiveArea 扫描。
  - 原生 Emby：登录、分页容错、播放地址解析、增量同步与 WebSocket 变化监听；`emby://` ISO 虚拟目录支持。
  - R253 / 补丁 131：播放器热路径审计优化——`FastVFSLog` 级别早退 + 栈缓冲 + 退出安全（`IsLoggingUp()`），删除每读/每块/每次 seek DEBUG 刷屏并补充 `X-Emby-Token`/`X-MediaBrowser-Token` 脱敏；`DeferredSessions` 驱逐/过期在锁外 Close/join；`CFastCurlFile::Stat` 校验同 URL；`ActiveAreaDetector` 手动比例原子化、稳定 L5 跳过周期扫描；`CVideoPlayer::IsWaitingForVideoDrainAtEof` 5 秒 watchdog 同时覆盖 decoder-only drain。
  - R254 内核：Linux 4.9.269 回填 304 个 4.9 LTS 稳定安全/稳定性提交；`irq_check_en` 开关 static key 化消除默认关中断热路径跟踪调用；启用非特权 BPF 默认关闭、SLAB freelist 随机化与 strict devmem，禁用 `/dev/kmem`，默认 BBR+fq 并关闭空闲慢启动（详见 `docs/fix/R254_kernel_optimization.md`）。
  - 蓝光/音频：PSR15 完整蓝光解码能力声明、Dolby Vision L5 字幕信号模式、TrueHD/EAC3 等音频与转码开关。
- **皮肤与交互**
  - `skin.bluray`：OPPO UDP-203 风格四主题（OPPO 蓝 / 黑金 / 银 / 红），主界面七项导航（含电视直播入口），音乐会/音乐视频归类到音乐，详情页、搜索、播放 OSD 与音量 0–100 线性百分比。
  - 公共类收口、死字符串/未引用资源门禁、KDK 严格校验。
- **插件与系统工具**
  - FilteredMovies：电影/剧集筛选、字幕/音轨选择、VS10 切换、片头片尾跳过、筛选预设；去 T9，保持 OPPO 统一 UI。
  - `dune-control`：服务/诊断/系统运维与主题扩展；设置备份恢复；Emby 增量同步控制。
  - TinyPPI 2.13.0：最后一个兼容 NG 21.3 / Kodi 21 的上游版本（`1cf129fa`），保留 Kodi 21 下限、`amdolby_vision` sysfs、VS10 原生 Action/全屏 fail-closed、HDR10→DV 合成元数据与 8099 默认开启；旧 2.7.6 补丁 0001–0006 与安装目录旧文件物理移除，开机清理脚本移除用户旧副本/旧 zip/旧备份。
  - 真机自检 `dune-selftest v6.4`：只读硬件/驱动/固件/服务/字体/ABI/焦点检测、beta82 六项真机验收只读证据（20i）、R228 日志复查与 R229/R235 TinyPPI 8099 默认/v2 迁移/监听回归（20j-6，用户主动关闭记 INFO 不误报 FAIL）、R231 默认图标/观看标签/点击回退补丁/贴图日志回归（20k）、R232 JSONRPC 枚举/libinput 重复键/默认 sources.xml 空标签回归（20l）、R235 TinyPPI 2.13.0 版本/内核适配/合成 DV/旧版残留清理核验（20m）、R236 4Pro DTB 节点/Avahi mDNS/Kodi Zeroconf/9090 绑定核验（20n）；验收4 排除 `CAMLCodec::OpenDecoder decoder timeout: 5s` 正常配置行及停播 CloseFile 2 秒内 flush 超时误报；20q 核验补丁 126 标记、无 emby://play 后台探测、视频并行预取日志与 OSD 时间对齐；20k 默认图标补齐 8 个 DefaultAddon*.png（41 个）。
  - R238 / 补丁 122：`DualLayerConvert` 按 BL/EL 的 DTS（解码顺序）配对并固定输出 BL 时间戳，修复 FEL 双轨 ISO 因 EL PTS 重排偏移导致相邻帧错位合并的雪花+5s decoder timeout；extradata 参数集去重；OSD「更多」/画质 grouplist 补 `itemgap=0` 修复 TinyPPI 行落到玻璃底板外透明/裁切；时间码改 `hh:mm:ss` 并加高对比底片；默认 `sources.xml` 补齐 programs/files/games。
  - R237 / 补丁 121：`BitstreamConverter` 识别 MPEG-TS/蓝光 ISO 的 Annex-B HEVC extradata，提取 VPS/SPS/PPS 写入解码器头（修复 DV Profile 7 双轨 ISO `Invalid hvcC` → `hints.extrasize(0)` → decoder timeout/花屏/卡顿）；`CurlBuffer` Stat HEAD 超时自动回退 GET 0-1；`FileFactory` 静默忽略 `video@emby://` / `music@emby://` 内嵌封面伪协议。
  - 截屏与关机加固：R230 补丁 114 在 AML 截屏前整屏透明清屏、强制全屏重绘并按 viewport 读取，避免播放/暂停截屏彩条与噪点；补丁 115/116 调整 Powerdown/Reboot 退出顺序、移除自持 shutdown delay inhibitor，并规避 XBPython 退出阶段 `_ctypes.so` 回调重入崩溃。
  - 其他：AI PQ 探测链路、PPPoE 备用拨号、开机自愈与关机/待机/重启链路加固。

## 仓库结构

| 路径 | 说明 |
|---|---|
| `projects/Amlogic-ce/devices/Amlogic-ng/` | 设备配置、`options` 版本单点、`release-notes-*` 与固件安装文件 |
| `projects/Amlogic-ce/packages/mediacenter/kodi/patches/` | Kodi 官方补丁序列（101.50–131 + dovi，共 30 个）；补丁以追加为主，R253 新增补丁 131（FastVFS 日志早退/热路径降噪/锁外回收、Stat URL 校验、ActiveArea 原子比例/L5 跳过、EOF watchdog）；R243 新增补丁 123 将音量曲线由 60dB 线性改为平方律（50%=-12dB，100%=0dB，0%静音）；R237 新增补丁 121（双轨 ISO Annex-B extradata、FastVFS Stat 超时回退、emby 伪协议降噪）；R234 仅修正补丁 101.50/102/109/113 中自研代码的静态告警细节与 hunk 行号（无新增补丁、无行为变更）；R231 补齐补丁 110 hunk 尾随上下文；R232 新增补丁 118 libinput 重复键探测降噪；R233 新增补丁 119 视频库分类目录/视频版本点击回退与补丁 120 截屏 `delete[]` |
| `projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/` | FilteredMovies 打包与 0001–0009 补丁 |
| `packages/mediacenter/kodi-theme-bluray/` | `skin.bluray` 源码、双语语言包、验证脚本（`verify/`） |
| `packages/addons/script/dune-control/` | `script.dune-control` 源码 |
| `packages/addons/script/dune-features/` | `dune-selftest.sh`、旧插件残留清理与固件配套脚本 |
| `scripts/` | 本地 CI、lint、smoke、皮肤审计、门禁脚本 |
| `tools/fastvfs-harness/` | FastVFS 独立引擎与内置层原生 harness（见 `tools/fastvfs-harness/README.md`） |
| `tools/emby-r146/` | Kodi 补丁单文件编译检查、Emby mock 单测（见 `tools/emby-r146/README.md`） |
| `docs/fix/` | 各轮修复/审计报告、WB 构建回执、历史补丁 |
| `docs/wb-followup-*.md` | 每轮 WB 交接单、构建回执与真机验收表 |

## 构建与发布

标准 CoreELEC 构建入口：

```bash
PROJECT=Amlogic-ce DEVICE=Amlogic-ng ARCH=arm make image
# 或按 WB 构建机流程：scripts/image release + mkimage
```

- 构建需要在 Linux x86_64 构建机上具备完整 CoreELEC 交叉工具链与依赖；本仓库开发/审计环境不包含交叉工具链，**实际 `kodi.bin`/镜像编译由 WB 构建机执行**。
- 补丁必须从干净 Kodi 基线（`e0614d7a6713369bbcfe42152223f1cdaec3dbf1`）按 `101.50 → 102 → … → 113 → 114 → 115 → 116 → 117 → … → 120 → 121 → dovi` 顺序 `patch -p1 --fuzz=0 --batch` 应用，确认无 `.rej/.orig` 后 clean 编译 Kodi。
- 增量构建若需更新 Kodi：删除旧 Kodi 解压目录与 `image/.stamps/kodi` 后重跑 release；其余包可复用 stamp（参见 `BETA74_WB_BUILD_RECEIPT.md`）。
- **不要重复应用 `docs/fix/patches/R192-iso-playback.patch`**：其 C++ 修复已并入补丁 109。
- 具体构建步骤、安装树校验、真机验收与回执表见当前交接单 `docs/wb-followup-R237.md`（beta92：新增补丁 121，必须删除旧 Kodi 解压目录与 `image/.stamps/kodi` 重编 `kodi.bin`；真机复测 16193/15054/15085 贼巢/贼巢2 ISO 与并发缩略图日志）；上一轮交接单 `docs/wb-followup-R236.md`（beta91：`AVAHI_DAEMON=yes`、DuneRemote v1.3.12 配套、自检 v6.2 20n；并合并 beta83–beta90 全部修复：R235 TinyPPI 2.13.0 升级/旧 2.7.6 清理、R234 审计、R233 补丁 119/120、R232 补丁 118、R231 补丁 117/皮肤 rc169、R230 补丁 114–116 等）；WB 构建事实（release 17m42s、mkimage 1m36s、两轮全量复测、`smoke` PASS=460、`compile_check_all` 43/43、产物 SHA256）与未闭环项见 `docs/fix/BETA91_WB_BUILD_RECEIPT.md`；上一轮交接单 `docs/wb-followup-R235.md`（beta90 口径）（beta90：TinyPPI 2.13.0 升级、旧 2.7.6 物理清理、8099 v2 迁移、自检 v6.1 20m，并合并尚未构建的 beta83–beta89 全部修复：R234 审计、R233 补丁 119/120、R232 补丁 118、R231 补丁 117/皮肤 rc169、R230 补丁 114–116 等）；历史交接单 `docs/wb-followup-R234.md`（beta89 口径）、`docs/wb-followup-R233.md`（beta88 口径）、`docs/wb-followup-R232.md`（beta87 口径）、`docs/wb-followup-R231.md`（beta86 口径）；beta82 构建历史（35/35、2/2 交叉编译检查、`ci-local` 11/11、`smoke` PASS=449、`audit-extra` 6/6、产物 SHA256）见 `docs/fix/BETA82_WB_BUILD_RECEIPT.md`。

### Kodi 补丁序列

| 顺序 | 补丁 | 用途 |
|---|---|---|
| 1 | `kodi-101.50-builtin-fastvfs.patch` | 内置 FastVFS（VFS 引擎、LRU/RingBuffer、日志脱敏） |
| 2 | `kodi-102-native-emby.patch` | 原生 Emby 协议、Emby 设置与同步支持 |
| 3 | `kodi-103-dv-l5-subtitle-signal-mode.patch` | Dolby Vision L5 字幕信号模式 |
| 4 | `kodi-104-fix-dovi-rpu-writen-uint64.patch` | DoVi RPU 写入类型修复 |
| 5 | `kodi-105-video-nav-info-click.patch` | 详情页/容器点击与导航修复 |
| 6 | `kodi-106-r203-concert-musicvideo.patch` | 音乐会/音乐视频归类（Emby musicvideo → 音乐） |
| 7 | `kodi-107-r207-concert-rules.patch` | 音乐会归类规则扩展 |
| 8 | `kodi-108-r209-volume-percent.patch` | 音量 OSD 0–100 线性百分比 `Player.VolumePercent` |
| 9 | `kodi-109-r211-fastvfs-iso-stream.patch` | FastVFS ISO 直取、R192 的 PSR15/ActiveArea/RenderManager 修复合入 |
| 10 | `kodi-110-r215-emby-fastvfs-playback.patch` | Emby/FastVFS 播放、黑边扫描跳过与日志降噪 |
| 11 | `kodi-111-r218-log-noise.patch` | UPower/JSONRPC 日志降噪 |
| 12 | `kodi-112-r221-single-fastvfs-arbiter.patch` | R221 判据收口历史补丁（其对象已被补丁 113 物理删除，仅保留 emby:// 旁路） |
| 13 | `kodi-113-r222-remove-duplicate-cache.patch` | 物理移除 `CBlurayIsoCache` 与重复缓存配置/判据，保留 FastVFS 单层缓存 |
| 14 | `kodi-114-r230-screenshot-aml-backbuffer.patch` | AML 截屏整屏清屏/强制全屏重绘、GL 错误检测与 `/dev/amvideocap0` 失败诊断 |
| 15 | `kodi-115-r230-powerdown-shutdown.patch` | 先保存退出码再 Powerdown/Reboot、失败回退 Stop，移除 Logind 自持 shutdown delay inhibitor |
| 16 | `kodi-116-r230-xbpythonshutdown.patch` | 退出阶段跳过 Python 主解释器 finalize，避免 ctypes 回调重入崩溃 |
| 17 | `kodi-117-r231-video-nav-click-fallback.patch` | 视频窗口 Action(Info) 对虚拟根/目录/播放列表/插件目录回退默认 OnSelect，修复点击无反应 |
| 18 | `kodi-118-r232-libinput-repeat-noise.patch` | libinput 重复键探测对 ENOSYS/ENOTTY/EINVAL 降噪，保留默认重复参数 |
| 19 | `kodi-119-r233-video-group-nav-fallback.patch` | 视频库分类/集合目录与视频版本条目回退默认 OnSelect，避免空详情页/点击被吞 |
| 20 | `kodi-120-r233-screenshot-delete-array.patch` | 截屏缓冲 ReleaseBuffer/缩略图析构 `delete` → `delete[]`，修复 new[]/delete 不匹配 |
| 21 | `kodi-121-r237-dt-dl-annexb-extradata.patch` | R237 双轨 DV 蓝光 ISO Annex-B extradata 保留 VPS/SPS/PPS；FastVFS Stat HEAD 超时回退；emby 伪协议降噪 |
| 22 | `kodi-122-r238-dt-dl-dts-pairing.patch` | R238 双轨 DV ISO 按 DTS 配对并输出 BL PTS（修复 FEL ISO 花屏/卡死）；Annex-B 参数集去重；FastVFS lazy prune 改为 close summary prune 计数、复用停顿 Worker 唤醒、签名 URL 过期清缓存；BitstreamConverter 输出缓冲溢出/padding 加固；硬解缓冲对象成员初始化；/api/state 轮询降噪在 TinyPPI 补丁 0002 |
| 23 | `kodi-123-r243-volume-curve.patch` | R243 音量平方律曲线（50%=-12dB，0%=-60dB 静音） |
| 24 | `kodi-124-r246-screenshot-capture-fix.patch` | R246 播放/暂停截屏花屏修复（全屏 DoRender + 状态恢复、视频层 BGR/去 pread/GET_FRAME 校验/预乘 alpha） |
| 25 | `kodi-126-r248-skip-emby-thumb-probe.patch` | R248 CVideoThumbLoader::LoadItemLookup 跳过 emby:// 后台流探测 |
| 26 | `kodi-128-r249-fix-cache-state-churn.patch` | R249 缓存状态 DONE→FULL 双队列 AcceptsData 守卫，消除 SetCaching 1/2/3/0 抖动循环 |
| 27 | `kodi-dovi-cmv40-compat.patch` | CPM / Dolby Vision CM v4.0 兼容 |
| 28 | `kodi-129-r251-fix-eof-render-drain-loop.patch` | R251 FEL ISO 片尾 EOF render-drain 超时后直接退出，修复 4×5s 重试 20 秒卡顿 |
| 29 | `kodi-130-r252-screenshot-at-end.patch` | R252 参考 CoreELEC 22 改用 `CAP_FLAG_AT_END` 帧尾回调抓视频层，修复 4K 10bit/DV 播/暂停截屏花屏 |
| 30 | `kodi-131-r253-player-hotpath-audit.patch` | R253 播放热路径审计优化：FastVFS 日志早退/降噪/锁外回收、Stat URL 校验、ActiveArea 原子比例 + L5 跳过周期扫描、EOF decoder-drain watchdog |

## 验证门禁

常用本地门禁（开发机无镜像/交叉工具链时部分步骤为 SKIP，属预期）：

```bash
bash scripts/lint.sh -v
bash scripts/verify-kdk --strict
python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py \
  --root packages/mediacenter/kodi-theme-bluray
python3 scripts/verify-skin-clean.py
python3 scripts/skin_button_contract.py
bash scripts/smoke-test-dune
python3 -B scripts/check-r219-dtb.py --selftest
bash tools/emby-r146/compile_check_all.sh          # 需基线 tar + compile_commands.json，缺失退出 3
bash tools/fastvfs-harness/build_and_run_builtin.sh  # 需 libcurl >= 7.83
bash tools/fastvfs-harness/build_and_run.sh
EMBY_SRC_DIR=<已打补丁 Kodi 源码> EMBY_RAPIDJSON_INCLUDE=<rapidjson/include> \
  bash tools/emby-r146/run_tests.sh
```

- beta101 最新修复（2026-12-26，源码修复，未 WB 构建）：R254 Amlogic 4.9.269 内核稳定安全回填与优化——`linux-12-r254-stable-security-backports.patch` 回填 304 个 Linux 4.9 LTS 稳定提交（297 零 fuzz + 7 适配，228 文件，+2534/-1102 行；含 Bluetooth L2CAP/SCO UAF、AF_UNIX GC/peercred UAF、ext4/UDF/CIFS 文件系统修复、mm anon_vma 双释放、BPF 计费与 unpriv 默认关闭、ALSA/DVB/USB/loop/mac80211 修复，提交清单 `docs/fix/R254_upstream_backports.tsv`）；`linux-13-r254-irq-debug-static-key.patch` 将 `debug_lockup` 的 `irq_check_en` 改 static key，默认关闭时不进入 `irq_trace_start/stop`；`linux.aarch64.conf` 启用 `BPF_UNPRIV_DEFAULT_OFF`/`SLAB_FREELIST_RANDOM`/`STRICT_DEVMEM`、禁用 `DEVKMEM`/`SCHEDSTATS`/`DEBUG_ATOMIC_SLEEP`、默认 BBR+fq；详见 docs/fix/R254_kernel_optimization.md、docs/wb-followup-R254.md、docs/fix/R254_checks_push_log.md；
- beta100 最新修复（2026-12-26，源码修复，未 WB 构建）：R253 在播播放器 / XBMC 播放链路系统性审计优化——补丁 131 `kodi-131-r253-player-hotpath-audit.patch`：FastVFS 日志级别早退与 512 字节栈缓冲（移除约 3.1 万行每读/每块/每次 seek DEBUG 刷屏）、Emby Token 头脱敏、退出阶段 `IsLoggingUp()` 防护；DeferredSessions 驱逐/过期锁外 Close/join 避免 UI 长阻塞；`CFastCurlFile::Stat` 同 URL 归属校验；ActiveArea 手动比例原子化与稳定 L5 跳过周期扫描；`IsWaitingForVideoDrainAtEof()` 5 秒 watchdog 覆盖 decoder-only drain；内置 Kodi 补丁 29→30；详见 docs/fix/R253_player_hotpath_audit.md、docs/wb-followup-R253.md、docs/fix/R253_checks_push_log.md；
- beta99 历史修复（2026-12-26，源码修复，未 WB 构建）：R252 截屏花屏根治——参考 CoreELEC 22 `aml-5.15.196-22.0` `ScreenshotAML.cpp` 的 `CAP_FLAG_AT_END` + `WAIT_MAX_MS` + `pread` 重试方案，补丁 130 `kodi-130-r252-screenshot-at-end.patch` 改为帧尾回调抓帧（避免 `AT_CURRENT` 直接读已回收 `cur_dispbuf` 导致的 4K 10bit/DV 花屏），显式 `GE2D_FORMAT_S24_RGB`、4×60ms 重试 + 暂停回退 `AT_CURRENT`、保留 R246 overlay 全屏重绘/校验/预乘混合并增加 8MiB 缓冲保护；内置 Kodi 补丁 28→29；详见 docs/fix/R252_screenshot_at_end_fix.md、docs/wb-followup-R252.md、docs/fix/R252_checks_push_log.md；
- beta98 历史修复（2026-12-26，源码修复，未 WB 构建）：R251 一次性处理 beta96 日志尾项——① 双层 DV FEL ISO 片尾卡顿：补丁 129 `kodi-129-r251-fix-eof-render-drain-loop.patch` 修改 `CVideoPlayer::IsWaitingForVideoDrainAtEof()` 超时分支 `return false;`，修复 `m_eofRenderWaitStart` 清零后仍返回 true 造成 `EOF render-drain wait` 5 秒超时重复 4 次（约 20 秒才回主界面）；② WiFi 彻底治理：`dhdpci.conf` 增加 `dhd_dpc_prio=0` 把 DHD DPC 从 tasklet/softirq 切为普通优先级 `[dhd_dpc]` 内核线程，`brcmfmac_sdio-firmware-aml/package.mk` 写入 `dpc_cpucore=1`/`l1ss=0`/`aspm=0` 关闭 PCIe L1SS/ASPM 并把 DPC 固定 CPU1，`smp-affinity.sh` 把 `dhdpcie:*` MSI 绑 CPU1 并将 vdec-0/hdmi_aocec/eth0/ir-meson 迁 CPU2、vdec-1/pre_di/xhci/afifo 迁 CPU3，消除 CPU1 `__do_softirq` 22s soft lockup 引发的 WiFi 假死与 SSH 断连；内置补丁共 28 个；详见 docs/fix/R251_wifi_lockup_and_eof_fix.md、docs/wb-followup-R251.md、docs/fix/R251_checks_push_log.md；
- beta97 历史修复（2026-12-25，已 WB 构建发布）：R250 按 beta94 实测反馈移除自定义「剧库」入口——Home.xml 恢复 7 槽×9 候选（HomeNavButton 70→63，删除 1164–1170 剧库按钮），影片/连续剧固定打开原生 Kodi 视频库；SkinSettings/Variables 恢复 10 项槽位并删除 31874 字符串；dune-control 1.0.17 槽位选择器移除「剧库」项 30651；Emby 总开关、补丁 102/119、MyVideoNav 海报 keep 与 rc173 返回即时全部保留，原版剧库插件可独立安装使用。同日 SSH 偶发重连失败核查：sshd 开机即监听 0.0.0.0:22 与 :22 且无重启/认证失败，21:29:18 会话 reset 与内核 CPU1 soft lockup/RCU stall、decoder reset 同刻，21:29:42 自动重连成功，属内核卡顿导致的暂时失联，非 sshd 配置问题（纳入 WB 内核排查）。详见 docs/fix/R250_remove_juku_entry.md、docs/wb-followup-R250.md。
- beta97 历史修复（2026-12-25，已 WB 构建发布）：R249 beta96 真机日志（dune-logs-v6.4-20261225_212949.tar.gz）复查与修复——① TinyPPI 2.13.0 补丁 0001：每次快照读取 Kodi 21.3 原生 `Player.Process(video.dovi.*)`/`video.hdr.*` 标签并按缺补缺（不依赖 `video.sidedata` 的 RPU 是否存在或可解析，不覆盖已解析字段），补齐 CM 版本、ST-SL、HDR10 MDL/CLL/FALL、L6、L1 PQ/Lum、L5 有效区域；② 物理删除补丁 125/127（115CDN 对同 URL 并发 Range 403，真机并行预取从未成功）恢复 FastVFS 单 Worker，清理 harness `large.iso/large.mkv`/`/stats` 死代码与门禁；③ 补丁 128：VideoPlayer DONE 非实时分支 SetCaching(FULL) 前要求音/视频队列均 AcceptsData，消除 decoder Reset 阻塞期间 SetCaching 1/2/3/0 约 466 次/24s 抖动；④ 皮肤 rc173：AnimWindowSlide 增加 out 参数，MyVideoNav 设 out=0，海报墙按返回主界面不再等 180ms 淡出（实测 Deinit 190/197ms）；⑤ 日志核查：WiFi 5G 无掉线/重关联，卡顿根因是 CPU1 soft lockup 22s（`__do_softirq`）+ decoder timeout/Reset 阻塞，属内核/解码器驱动问题，已写入 WB 交接；内置 Kodi 补丁共 27 个（编号补丁 26 个，含 126/128；另有 dovi-cmv40-compat 1 个）；详见 docs/fix/R249_log_review_fix.md、docs/wb-followup-R249.md；

- beta96 最新修复（2026-12-25，已 WB 构建发布）：R248 beta95 真机日志（dune-logs-v6.3-20261225_190922.tar.gz）一次性修复——① 补丁 126 `kodi-126-r248-skip-emby-thumb-probe.patch`：CVideoThumbLoader::LoadItemLookup 跳过 emby:// 路径，消除后台 BackgroundLoader 对 300 部影片逐个打开播放流探测（返回主界面等待线程 0.8~4.7 秒、播放期间多线程抢 115CDN 带宽、日志中软件 HEVC 探测与 67 条 CEmbyFile 错误）；② 补丁 127 `kodi-127-r248-fastvfs-video-parallel-prefetch.patch`：FastVFS 并行 Range 预取由仅 ISO 扩展到 >=64MB 且支持 Range 的 MKV/MP4/TS/ISO，日志 `video parallel prefetch active/degraded`；③ FilteredMovies 1.6.8 + 补丁 0010：Dialog.input 改位置参数修复搜索/预设键盘不弹，删除 MFG.IsRefreshing 条件 fade 修复筛选后海报墙空白；④ 皮肤 rc172：OSD 左右时间码与 148px 底片同 x/宽并居中，剧库槽位直达剧库分类、未安装回退原生剧集库（不再进插件管理页）；⑤ selftest v6.4/dune-features 1.0.12：41 个默认图标补 8 个 DefaultAddon*.png、decoder timeout 排除停播 flush 误报、新增 20q；内置补丁 26→28；⑥ 补丁 102 no Emby session 图片告警降 DEBUG；WB 审计加固四项（补丁 127 补 diff --git 头与 iso_direct_mode 扩至 m_is_video 消除预取/Worker 双连接重复下载、compile_check --no-backup-if-mismatch 消除合法偏移 .orig 误判、补丁 126 StartsWithNoCase），compile_check 46/46、harness 84/0、smoke 475/0/29、lint 0/0、kdk 0/0，产物 SHA256 见 `docs/fix/BETA96_WB_BUILD_RECEIPT.md`（详见 docs/fix/R248_log_review_fix.md、docs/wb-followup-R248.md、docs/fix/R248_checks_push_log.md）；
- beta95 最新修复（2026-12-25，已 WB 构建发布）：R247 蓝光原盘（4K UHD ISO）播放卡顿修复——复查 beta92/beta91 日志：95.9GB 4K 原盘单连接 115CDN 预读仅 4~6MB/s，低于约 11.4MB/s 平均码率，块间隔 3~5s 断档并触发 decoder timeout；新增补丁 125 `kodi-125-r247-fastvfs-iso-parallel-prefetch.patch`，对 >=64MB 的 Range ISO 在连续顺序读后启用 4 条 curl 连接、4MB 分块（2×2MB LRU 块）、48MB 窗口并行预取，Seek 通过 epoch 取消在途请求并重定位，3 次失败降级单连接 Worker，summary 输出 `prefetch_ok/prefetch_fail/prefetch_blocks/reseek`；MKV/小 ISO 路径不变；FastVFS harness 79 项断言（含 80MB 大 ISO 并发预取/Seek 重定位）通过；WB 审计加固三项（预取 Range 超时收紧、atomic acquire/release/acq_rel、单次直取失败不永久降级），compile_check 45/45、smoke 474/0/29、lint 0/0、kdk 0/0、harness 79/0，产物 SHA256 见 `docs/fix/BETA95_WB_BUILD_RECEIPT.md`（详见 docs/fix/R247_fastvfs_iso_parallel_prefetch.md、docs/wb-followup-R247.md、docs/fix/R247_checks_push_log.md）；
- beta94 历史修复（2026-12-25，已 WB 构建发布）：R246 截屏花屏修复——主界面截屏正常、播放/暂停截屏出现左侧彩条/灰白噪点/字幕错位重排；新增补丁 124（`ScreenshotSurfaceAML.cpp` 截屏期临时 `m_videoAsyncFullscreenOSD=0` + `FILL_VIEWPORT_ALWAYS` + RAII 恢复全部 GL 状态，绕开残留矩阵 worker FBO 合成；`ScreenshotAML.cpp` 显式 `GE2D_FORMAT_S24_BGR`、`pread` 改 `lseek+read`、`GET_FRAME` 校验宽高/格式不符即回退干净黑底+正确字幕、预乘 alpha 混合），内置补丁 24→25，compile_check 45/45、lint FAIL=0、smoke FAIL=0、verify-kdk 0/0（详见 docs/fix/R246_screenshot_corruption_fix.md、docs/fix/BETA94_WB_BUILD_RECEIPT.md）；
- beta93 最新修复（2026-12-25，已 WB 构建发布）：R245 并入 beta93（版本号不变）——补丁 102 `Connect()` 在 CONNECT_ONLY `curl_easy_perform` 成功后清空 `XFERINFOFUNCTION/XFERINFODATA` 消除临时 `std::function` 悬垂地址；`emby_writeback.py` 推送前与逐项循环内复查 `emby_disabled`，关闭即中止并保留 pending 队列；补丁 123 `PercentToGain`/`GainToPercent` 对 NaN/±Inf 显式兜底；顺带修正补丁 122 一处既有 hunk 偏移头（消除 `.orig` 使编译门禁恢复通过）；24/24 零 fuzz 与 git apply 双验证通过，lint FAIL=0 SKIP=0、smoke PASS=472 FAIL=0 SKIP=29、compile_check_all.sh exit 0（详见 docs/fix/R245_audit_fix.md）；
- beta93 最新审计（2026-12-25，源码，未 WB 构建）：R244 审计 R239–R243 全部源码，补丁 102 增补 Emby WebSocket curl 取消回调、R242/R244 测试纳入 lint 门禁（Python 51）、孤儿 SQL/槽位真值表/服务脚本回归通过；两轮 lint FAIL=0 SKIP=1、smoke PASS=354 FAIL=0 SKIP=113，详见 docs/fix/R244_audit_today.md、docs/wb-followup-R244.md；
- beta93 最新修复（2026-12-25，源码，未 WB 构建）：R243 音量曲线平方律映射（50%=-12.04dB，较旧 -30dB 幅度约 7.9 倍；代码/补丁 123/24 补丁门禁/两轮复测，详见 docs/fix/R243_volume_curve.md、docs/wb-followup-R243.md）；
- beta93 当前基线（2026-12-25，源码，未 WB 构建）：R240 SQLite 审计完成——Kodi 21 schema 131 字段逐项核对无错误，所有外部筛选值参数化/标识符白名单化、未发现可利用 SQL 注入；修复 FilteredMovies LIKE `%`/`_` 通配符语义与 title 排序、非法过滤回退 JSON-RPC（补丁 0009），Emby 回写库不可用不再误清收藏（`KodiLibraryReadError` 保留基线/队列），原生 Emby 孤儿清理保护 `videoversion` 多版本资产并把 `fileIds` 强制数字化，`kodi-fs-maintain` 对 activating/reloading/deactivating/maintenance 禁 VACUUM；R238 补丁 122 在 r237 五文件上连续两轮 `--fuzz=0` 应用逐字节一致；DTS 配对离线模拟 100% 命中、无 FIFO/dtsMiss；皮肤 rc170 `VideoOSD` 9 行精确 462 高、详情页搜索按钮关闭后启动 FilteredMovies 插件（禁用回退原生搜索）；`dune-selftest v6.3` 增加 20o/20p 及 AI PQ 运行态一致性检查；`picture-preset-restore.service` + aipq/vxp `--restore` 修复重启后档位丢失；TinyPPI 0001/0002 在新鲜 2.13.0 tarball 上两轮应用/compileall/XML 通过；两轮 `smoke-test-dune`/`lint.sh` 结果见 docs/fix/R239_aipq_restore_search_plugin.md，R240 两轮 `smoke-test-dune` 均 `PASS=351 FAIL=0 SKIP=112`、`lint.sh -v` 均 `FAIL=0 SKIP=1` 见 docs/fix/R240_sqlite_audit_fix.md；真实 aarch64 交叉编译、镜像与真机验收待 WB（见 docs/fix/R238_dt_dl_dts_pairing.md、docs/wb-followup-R239.md、docs/wb-followup-R240.md）。
- beta92 历史基线（2026-12-24，源码，未 WB 构建，已由 WB 构建并由用户刷入真机反馈）：补丁 121 在干净基线 + 101.50–120 重建树上连续两轮 `--fuzz=0` 应用通过（3 文件，0 offset，0 `.rej/.orig`）；`ExtractAnnexBHevcHeaders` 独立 g++ 用例通过；`smoke-test-dune` 两轮均 `PASS=343 FAIL=0 SKIP=113`；`lint.sh -v` 两轮均 `FAIL=0 SKIP=1`（SKIP 仅缺 aarch64 交叉 ASan 工具链）；`cppcheck` 专项对 3 文件新增代码 0 告警；真实 aarch64 交叉编译、镜像与真机验收待 WB。
- beta91 历史基线（2026-12-24）：连续两轮全量 aarch64 ASan+UBSan 全家桶复测（15 项命令）全绿；`lint.sh -v` FAIL=0 SKIP=0、`asan-aarch64.sh` EXIT=0、`audit-extra-scope.sh` FAIL=0 SKIP=0、`verify-kdk --strict` errors=0 warnings=0；`smoke-test-dune` PASS=460 FAIL=0 SKIP=29（SKIP 为无真机/外部依赖的既有构建机合理跳过项）；`ci-local.sh` 11/11 FAIL=0 SKIP=0；`compile_check_all.sh` 43/43、`compile_check_dvl5.sh` 2/2；FastVFS harness 内置 68/0、独立 42/0；Emby mock 单测 99/0；WB release 17m42s + mkimage 1m36s，产物已发布站点。
- R235 历史基线（2026-12-24）：连续两轮 `lint.sh -v` FAIL=0 SKIP=0（Python 48、Shell 含 dune-selftest/smoke、C、kdk；aarch64 交叉 ASan+UBSan 用 `/home/user/.local/crossroot` 临时 wrapper，8 组参数全过）；`smoke-test-dune` 两轮 PASS=341 FAIL=0 SKIP=113（SKIP 为未 WB 构建产物镜像级判据；新增 R235 20m 正/负 mock、仅 v1 迁移标记判 FAIL、旧 2.7.6 副本/旧 zip/旧备份清理 mock 与双补丁门禁）；TinyPPI 2.13.0 补丁在新鲜 tarball 两轮 `patch -p1` 15 文件成功、0 `.rej/.orig`、与合并树一致，`compileall`+XML 良构通过；Python stub 两轮 `ALL OK`（8099 迁移/关闭尊重，WebDashboard 18099 HTTP 200）；`compile_check_all.sh` 真实交叉编译、镜像与真机验收待 WB。
- R234 历史基线（2026-12-24）：`lint.sh -v` FAIL=0 SKIP=0（aarch64 交叉工具链、Ant 与 curl 8.11.1 审计环境已就绪，Python 48 项全过）；`verify-kdk --strict` errors=0 warnings=0；`verify-skin-clean.py` PASS（media 150 全部被引用，含 33 个运行时默认图标白名单）；`skin_audit.py` 全项 PASS；`skin_button_contract.py` PASS（78 checks）；21 个 Kodi 补丁在干净基线 `e0614` 上按序 `--fuzz=0` 应用 21/21、0 `.rej/.orig`；`audit-extra-scope.sh`（补 ruff/dtc/ant/filteredmovies 源码包后）FAIL=0 SKIP=0；`ci-local.sh` FAIL=0 SKIP=4（SKIP 为 compile-check-all/compile-check-dvl5 缺基线 tar/compile_commands 与系统 libcurl<7.83 的 fastvfs 脚本）；`smoke-test-dune` 复测环境（带 `EMBY_SRC_DIR`）`PASS=341 FAIL=0 SKIP=112`，干净环境 `PASS=340 FAIL=0 SKIP=113`（SKIP 为无构建产物镜像级判据；WB beta82 构建回执当时为 `PASS=449 FAIL=0 SKIP=29`）；`compile_check_all.sh` 本机缺基线 tar/compile_commands 按设计 SKIP exit 3，真实编译待 WB；FastVFS harness 独立 `PASS=42` / 内置 `PASS=68`（normal/ASan+UBSan/TSan 各三组均全过，TSan 临时 shim 仅测试环境）；Emby mock 单测 normal/ASan+UBSan/TSan 均 `PASS=99 FAIL=0`；连续两轮结果见 `docs/fix/R234_audit_retest_fix.md`。
- 完整构建后必跑 `scripts/ci-local.sh` 与 `compile_check_all.sh`；WB 构建回执中要求 `compile_check_all.sh` 真实 PASS（开发机缺依赖时 SKIP，不得当作通过）。

## 文档导航

- 最新一轮：`docs/fix/R254_kernel_optimization.md`（R254 Amlogic 4.9.269 内核安全回填、debug_lockup static key 热路径优化、BPF/SLAB/STRICT_DEVMEM 加固与 BBR+fq 默认参数）、`docs/wb-followup-R254.md`（beta101 WB 构建与真机验收交接）、`docs/fix/R254_checks_push_log.md`（两轮门禁与推送记录）、`docs/fix/R254_upstream_backports.tsv`（304 个上游稳定提交清单）、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta101`；上一轮：`docs/fix/R253_player_hotpath_audit.md`（R253 播放热路径审计优化）、`docs/wb-followup-R253.md`（beta100 WB 构建与真机验收交接）、`docs/fix/R253_checks_push_log.md`（两轮门禁与推送记录）、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta100`；上一轮 `docs/fix/R252_screenshot_at_end_fix.md`（R252 参考 CoreELEC 22 截图源码改用帧尾回调抓帧修复截屏花屏）、`docs/wb-followup-R252.md`（beta99 WB 构建与真机截屏验收交接）、`docs/fix/R252_checks_push_log.md`（两轮门禁与推送记录）、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta99`；上一轮 `docs/fix/R251_wifi_lockup_and_eof_fix.md`（R251 FEL ISO 片尾 20 秒修复与 WiFi DPC 线程化/CPU1 隔离/L1SS 关闭）、`docs/wb-followup-R251.md`（beta98 WB 构建与真机验收交接）、`docs/fix/R251_checks_push_log.md`（两轮门禁与推送记录）、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta98`；上一轮 `docs/fix/BETA97_WB_BUILD_RECEIPT.md`（beta97 WB 构建发布回执）、`docs/fix/R250_remove_juku_entry.md`（R250 移除自定义剧库入口与 SSH 偶发失联核查）、`docs/wb-followup-R250.md`（beta97 WB 交接补项）、`docs/fix/R249_log_review_fix.md`（R249 beta96 真机日志复查与修复）、`docs/wb-followup-R249.md`（beta97 WB 交接与真机验收单）、`docs/fix/R249_checks_push_log.md`（两轮复测与推送记录）、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta97`；上一轮 `docs/fix/BETA96_WB_BUILD_RECEIPT.md`、`docs/fix/R248_log_review_fix.md`、`docs/wb-followup-R248.md`、`docs/fix/R248_checks_push_log.md`、`projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta96`；更早 `docs/fix/BETA95_WB_BUILD_RECEIPT.md`、`docs/fix/R247_fastvfs_iso_parallel_prefetch.md`、`docs/wb-followup-R247.md`、`docs/fix/R247_checks_push_log.md`、`docs/fix/BETA94_WB_BUILD_RECEIPT.md`、`docs/fix/R246_screenshot_corruption_fix.md`；
- 上一轮：`docs/fix/BETA93_WB_BUILD_RECEIPT.md`（beta93 WB 构建发布、R245 审计修复、构建后门禁与产物 SHA256、剧库独立安装说明）、`docs/wb-followup-R244.md`（beta93 交接与真机验收总单，已回填 WB 回执）、`docs/fix/R245_audit_fix.md`（代码审计三项问题系统化定位与最小修复）；
- 最新一轮：`docs/fix/BETA91_WB_BUILD_RECEIPT.md`（beta91 WB 构建与发布回执、两轮全量 aarch64 ASan 复测、产物 SHA256 与站点同步）、`docs/fix/R227-R236_issue_summary_and_fixes.md`（beta83–beta91 问题总结与修复结果，22 项闭环）、`docs/fix/R236_aurora4pro_duneremote_compat.md`（4Pro 硬件复核与 DuneRemote v1.3.12 配套）、`docs/wb-followup-R236.md`（beta91 WB 交接与真机验收清单）；上一轮：`docs/fix/R235_tinyppi_2.13.0_upgrade.md`（R235 TinyPPI 2.7.6 → 2.13.0 升级、旧插件残留物理清理、8099 v2 迁移、Dune 补丁重建与两轮复测）、`docs/wb-followup-R235.md`（beta90 WB 构建与真机复测交接，合并尚未构建的 beta83–beta89）；上一轮：`docs/fix/R234_audit_retest_fix.md`（R234 全量源码/插件/原生 Emby 与 FastVFS 全家桶审计修复：lint 范围、Emby `accessMoved`、FastVFS 条件/遮蔽/分支、21 补丁零 fuzz、两轮 lint/audit-extra/ci-local/smoke/ASan/UBSan/TSan 复测）、`docs/wb-followup-R234.md`（beta89 WB 构建与真机复测交接，合并尚未构建的 R228–R234）；`docs/fix/R233_audit_retest_fix.md`（R233 R228–R232 审计复测与修复：补丁 119 视频库分类目录/视频版本点击回退、补丁 120 截屏 `delete[]`、selftest v6.0 TinyPPI 用户主动关闭 INFO 判定）、`docs/wb-followup-R233.md`（beta88 WB 构建与真机复测交接，合并尚未构建的 R228–R233）；更早：`docs/fix/R232_beta82_noise_cleanup.md`（R232 beta82 日志剩余 debug 噪声收口：补丁 118 libinput 重复键、默认 sources.xml 空标签、v5.9 20l、R230 文档计数修正）、`docs/wb-followup-R232.md`（beta87 WB 构建与真机复测交接，合并尚未构建的 R231/R230）；`docs/fix/R231_beta82_click_ui_fix.md`（R231 beta82 影片根页点击无反应/空观看标签/默认图标缺失根因与补丁 117、皮肤 rc169、v5.8 20k）、`docs/wb-followup-R231.md`（beta86 WB 构建与真机复测交接，合并尚未构建的 R230）；`docs/fix/R230_beta82_screenshot_shutdown_fix.md`（R230 beta82 截屏花屏/关机 crash 根因与补丁 114–116、v5.7 误报修复）、`docs/wb-followup-R230.md`（beta85 原交接单，已并入 beta86/beta87/beta88/beta89）；`docs/fix/R229_tinyppi_8099_dashboard.md`、`docs/wb-followup-R229.md`、`docs/fix/R228_beta82_v54_log_and_ui_fix.md`、`docs/wb-followup-R228.md`（beta83/beta84 未构建，由 beta85 起累计并入）、`docs/fix/R227_selftest_v54_acceptance.md`、`docs/fix/BETA82_WB_BUILD_RECEIPT.md`、`docs/fix/BETA82_六项真机验收表.md`（真机 v5.4 已执行，WARN 在 v5.5 修复）
- 上一轮：`docs/fix/R224_vfs_emby_addon_audit.md`（自研插件/原生 VFS·Emby/上游改动审计）、`docs/fix/R223_plugin_first_click_fix.md`（首次点击插件退回主页修复）、`docs/fix/R222_remove_duplicate_cache.md`（移除重复缓存）
- 上一轮：`docs/fix/BETA93_WB_BUILD_RECEIPT.md`（beta93 WB 构建发布、R245 审计修复、构建后门禁与产物 SHA256、剧库独立安装说明）、`docs/wb-followup-R244.md`（beta93 交接与真机验收总单，已回填 WB 回执）、`docs/fix/R245_audit_fix.md`（代码审计三项问题系统化定位与最小修复）；
- 最新一轮：`docs/fix/BETA91_WB_BUILD_RECEIPT.md`（beta91 WB 构建与发布回执、两轮全量 aarch64 ASan 复测、产物 SHA256 与站点同步）、`docs/fix/R227-R236_issue_summary_and_fixes.md`（beta83–beta91 问题总结与修复结果，22 项闭环）、`docs/fix/R236_aurora4pro_duneremote_compat.md`（4Pro 硬件复核与 DuneRemote v1.3.12 配套）、`docs/wb-followup-R236.md`（beta91 WB 交接与真机验收清单）；上一轮：`docs/fix/R235_tinyppi_2.13.0_upgrade.md`（R235 TinyPPI 2.7.6 → 2.13.0 升级、旧插件残留物理清理、8099 v2 迁移、Dune 补丁重建与两轮复测）、`docs/wb-followup-R235.md`（beta90 WB 构建与真机复测交接，合并尚未构建的 beta83–beta89）；上一轮：`docs/fix/R234_audit_retest_fix.md`（R234 全量源码/插件/原生 Emby 与 FastVFS 全家桶审计修复：lint 范围、Emby `accessMoved`、FastVFS 条件/遮蔽/分支、21 补丁零 fuzz、两轮 lint/audit-extra/ci-local/smoke/ASan/UBSan/TSan 复测）、`docs/wb-followup-R234.md`（beta89 WB 构建与真机复测交接，合并尚未构建的 R228–R234）；`docs/fix/R233_audit_retest_fix.md`（R233 R228–R232 审计复测与修复：补丁 119 视频库分类目录/视频版本点击回退、补丁 120 截屏 `delete[]`、selftest v6.0 TinyPPI 用户主动关闭 INFO 判定）、`docs/wb-followup-R233.md`（beta88 WB 构建与真机复测交接，合并尚未构建的 R228–R233）；更早：`docs/fix/R232_beta82_noise_cleanup.md`（R232 beta82 日志剩余 debug 噪声收口：补丁 118 libinput 重复键、默认 sources.xml 空标签、v5.9 20l、R230 文档计数修正）、`docs/wb-followup-R232.md`（beta87 WB 构建与真机复测交接，合并尚未构建的 R231/R230）；`docs/fix/R231_beta82_click_ui_fix.md`（R231 beta82 影片根页点击无反应/空观看标签/默认图标缺失根因与补丁 117、皮肤 rc169、v5.8 20k）、`docs/wb-followup-R231.md`（beta86 WB 构建与真机复测交接，合并尚未构建的 R230）；`docs/fix/R230_beta82_screenshot_shutdown_fix.md`（R230 beta82 截屏花屏/关机 crash 根因与补丁 114–116、v5.7 误报修复）、`docs/wb-followup-R230.md`（beta85 原交接单，已并入 beta86/beta87/beta88/beta89）；`docs/fix/R229_tinyppi_8099_dashboard.md`、`docs/wb-followup-R229.md`、`docs/fix/R228_beta82_v54_log_and_ui_fix.md`、`docs/wb-followup-R228.md`（beta83/beta84 未构建，由 beta85 起累计并入）、`docs/fix/R227_selftest_v54_acceptance.md`、`docs/fix/BETA82_WB_BUILD_RECEIPT.md`、`docs/fix/BETA82_六项真机验收表.md`（真机 v5.4 已执行，WARN 在 v5.5 修复）
- 上一轮：`docs/fix/R224_vfs_emby_addon_audit.md`（自研插件/原生 VFS·Emby/上游改动审计）、`docs/fix/R223_plugin_first_click_fix.md`（首次点击插件退回主页修复）、`docs/fix/R222_remove_duplicate_cache.md`（移除重复缓存）
- 更早：`docs/fix/R211_fastvfs_iso_stream.md`（ISO/MKV 缓存审计与修复）、`docs/fix/BETA74_WB_BUILD_RECEIPT.md`、`docs/fix/R210_skin_cleanup.md`、`docs/fix/R209_volume_osd_percent.md`、`docs/fix/BETA73_WB_BUILD_RECEIPT.md`
- 历史报告与交接单：`docs/fix/`、`docs/wb-followup-R1xx/R2xx.md`；历史构建原始日志、旧站点快照与过期规划稿不再入库（git 历史可追溯），当前构建事实以回执为准。
- 更早：`docs/fix/R211_fastvfs_iso_stream.md`（ISO/MKV 缓存审计与修复）、`docs/fix/BETA74_WB_BUILD_RECEIPT.md`、`docs/fix/R210_skin_cleanup.md`、`docs/fix/R209_volume_osd_percent.md`、`docs/fix/BETA73_WB_BUILD_RECEIPT.md`
- 历史报告与交接单：`docs/fix/`、`docs/wb-followup-R1xx/R2xx.md`；历史构建原始日志、旧站点快照与过期规划稿不再入库（git 历史可追溯），当前构建事实以回执为准。

## 维护约定与历史口径修订

- **历史文档只归档、不改写**：各 R 轮次报告与 `release-notes-1.0.1R1beta*` 记录当时版本事实；当前有效版本一律以 `options`、最新 `release-notes-<tag>` 与最新构建回执为准。R225 已清理大体积历史构建日志、旧站点快照和已失效的一次性规划稿，避免与当前交接单重复。
- 旧版根 README 是上游 CoreELEC 通用模板（论坛支持、捐赠说明等），不适用于本定制固件；本仓库问题排查以 `docs/` 内报告和交接单为准。
- 早期 `R22–R29_双包_SHA256校验清单.txt`、旧版 `docs/*rc129*` 文档与旧 beta（beta70–beta73 等）仅作历史留档，不代表当前镜像与 SHA；当前镜像 SHA 见最新构建回执。
- `docs/fix/patches/R192-iso-playback.patch` 为历史补丁，不再单独应用；其修复已包含在补丁 109 中。
- 固件维护范围以固件、皮肤、插件与系统脚本为主；DuneRemote APK 不随本仓库修改。界面/交互保持 OPPO 统一风格，不引入 T9 搜索。
- 可直接修复的源码问题直接修复并补门禁；需构建机/真机闭环的事项写入 `docs/wb-followup-RXXX.md` 并附完整回执表。

## 许可与致谢

本项目基于 [CoreELEC](https://coreelec.org) / [LibreELEC](https://libreelec.tv) 与 [Kodi](https://kodi.tv) 构建体系，包含众多上游开源项目代码。CoreELEC / LibreELEC / Kodi 及其上游代码版权归各自作者所有；上游代码与补丁沿用其原始许可（除非另有说明），本项目新增代码按 [GPLv2](https://www.gnu.org/licenses/gpl-2.0.html) 发布。完整版权信息请查阅源码文件头与 `licenses/` 目录。

> 历史版本组件口径（供审计追溯）：`2.0.0~rc170`（beta93 皮肤）、`dune-features 1.0.11`（beta95）、`dune-selftest v6.3`（beta95）、`2.0.0~rc171`（beta95 皮肤）、`plugin.video.filteredmovies 1.6.7 + 0009`（beta93/R240）、`共 24 个`（beta93 内置补丁数）、`共 26 个`（beta95 内置补丁数）。

## 历史口径索引（老门禁追溯用，均为历史版本事实）

- `R226_post_beta82_review.md`、`R229_tinyppi_8099_dashboard.md`、`wb-followup-R229.md`、`R230_beta82_screenshot_shutdown_fix.md`、`wb-followup-R230.md`、`R231_beta82_click_ui_fix.md`、`R232_beta82_noise_cleanup.md`、`R233_audit_retest_fix.md`、`R234_audit_retest_fix.md`、`R235_tinyppi_2.13.0_upgrade.md`、`wb-followup-R235.md`、`R236_aurora4pro_duneremote_compat.md`、`R237_dt_dl_iso_annexb_extradata.md`、`R238_dt_dl_dts_pairing.md`、`R239_aipq_restore_search_plugin.md`、`R240_sqlite_audit_fix.md`、`R241_skin_ui_layout.md`、`R242_emby_juku_switch.md`、`R243_volume_curve.md`、`R233_audit_retest_fix.md`、`wb-followup-R233.md`、`kodi-119-r233-video-group-nav-fallback.patch`、`kodi-120-r233-screenshot-delete-array.patch`、`R244_audit_today.md`、`R246_screenshot_corruption_fix.md`、`R247_fastvfs_iso_parallel_prefetch.md`、`R248_log_review_fix.md`、`R224_vfs_emby_addon_audit.md`（历史归档见 docs/fix/）。
- 历史组件版本：`dune-selftest v5.6`、`dune-selftest v5.7`、`dune-selftest v5.8`、`dune-selftest v5.9`、`dune-selftest v6.0`、`dune-features 1.0.6`、`dune-features 1.0.7`、`dune-features 1.0.8`、`1.0.1R1beta86`、`1.0.1R1beta87`、`1.0.1R1beta88`、`.dune_web_default_v2`、`2.7.6`、`1.0.1R1beta90`、`release-notes-1.0.1R1beta89`、`release-notes-1.0.1R1beta90`、`release-notes-1.0.1R1beta96`。
