# BETA103 WB 专属处理回执（beta98–beta103 累计构建与真机验收，待 WB 回填）

> **状态：待 WB 处理/待回填。** 上一份已完成的 WB 构建回执是 `docs/fix/BETA97_WB_BUILD_RECEIPT.md`（beta97，27 个 Kodi 补丁 / 皮肤 rc174）。beta98–beta102 均为源码推送、未 WB 构建；本次由 beta103 一次性累计并入并构建。

- 目标版本：`1.0.1R1beta103`（`DUNE_RELEASE_TAG` 单点）
- 源码分支/仓库：`coreelec-21-cpm` / `github-dune:bike3097/dunehd-provision4k-firmware.git`
- 源码基线提交：`cc04556d49`（`R256: CoreELEC 底层优化（zram/脏页回写/IO调度/TCP缓冲，beta103）`）；本回执与 README 的同步提交以远端分支 HEAD 为准（提交信息含 `BETA103 WB 专属回执`）
- 镜像内组件目标口径：皮肤 `2.0.0~rc175`、`script.dune-control 1.0.17`、`dune-features 1.0.12`、`dune-selftest v6.4`、TinyPPI `2.13.0`（0001+0002）、`plugin.video.filteredmovies 1.6.8 + 0001–0010`、Kodi 内置补丁 **30 个**、Amlogic 内核设备补丁 **9 个**、新增系统包 **zram**（默认启用 1GiB lz4）。
- 配套 App：DuneRemote `v1.5.0 (versionCode 29)`，`duneremote-app` 分支提交 `14d60123e1`，tag `DuneRemote-v1.5.0`；APK `DuneRemote/apk/DuneRemote-v1.5.0.apk`，2,401,996 字节，SHA-256 `6029cfcfd91e0fe6708a97c5894a0e9583de6dc6ecb759ff58559a52a0cbab1e`，v2 签名证书 SHA-256 `e74864fbf5df744852fdf2b0c6f697388d0fca27bc582a944dd8e9b8b2644a19`（与 v1.4.3 同证书，可覆盖安装）。

## 一、beta98–beta103 累计改动（相对 beta97）

| 版本/轮次 | 源码提交 | 改动摘要 | 必读文档 |
|---|---|---|---|
| beta98 / R251 | 见 git 历史 | 补丁 129：FEL ISO 片尾 EOF 20 秒卡住修复；WiFi 彻底修复：`ap6xxx-aml` `dhd_dpc_prio=0` 改 kthread DPC、`brcmfmac_sdio-firmware-aml` 的 `config.txt` 追加 `dpc_cpucore=1/l1ss=0/aspm=0`、`smp-affinity.sh` 将 CPU1 专供 WiFi，解码/HDMI/CEC/USB 移到 CPU2/3；Kodi 补丁 27→28 | `docs/wb-followup-R251.md`、`docs/fix/R251_wifi_lockup_and_eof_fix.md` |
| beta99 / R252 | 见 git 历史 | 补丁 130：截屏花屏修复，参考 CoreELEC 22 改 `CAP_FLAG_AT_END` 帧尾回调抓视频层、S24_RGB/pread/8MiB 缓冲保护；Kodi 补丁 28→29 | `docs/wb-followup-R252.md`、`docs/fix/R252_screenshot_at_end_fix.md` |
| beta100 / R253 | 见 git 历史 | 补丁 131：在播播放器/XBMC 热路径审计优化（FastVFS 日志级别早退/栈缓冲/脱敏、DeferredSessions 锁外关闭、Stat URL 校验、ActiveArea 手动比例原子化/L5 跳过、EOF decoder-drain watchdog）；Kodi 补丁 29→30 | `docs/wb-followup-R253.md`、`docs/fix/R253_player_hotpath_audit.md` |
| beta101 / R254 | `ff77f0c220` | Amlogic Linux **4.9.269** 安全/稳定性回填：新增内核补丁 12（精选 304 个 4.9 LTS 稳定提交，228 文件 +2534/-1102，297 clean +7 适配）、补丁 13（debug_lockup 的 `irq_check_en` static key 化）；内核配置启用 `BPF_UNPRIV_DEFAULT_OFF`/`SLAB_FREELIST_RANDOM`/`STRICT_DEVMEM`，禁用 `DEVKMEM`/`SCHEDSTATS`/`DEBUG_ATOMIC_SLEEP`，默认 BBR+fq；设备内核补丁 7→9 | `docs/wb-followup-R254.md`、`docs/fix/R254_kernel_optimization.md`、`docs/fix/R254_upstream_backports.tsv` |
| beta102 / R255 | `fb92ee1e75` | 皮肤 rc175：`DialogVideoInfo.xml` 的 id=9「继续播放」可见条件改为 `ListItem.IsResumable`，与 Kodi 21.3 原生书签判定一致（未播放/已看完隐藏，有断点显示并 `Play(true)` 从书签续播；id=8 仍从头播放、`defaultcontrol always="true">8`）；DuneRemote v1.5.0 新增「历史播放」页签、分类/断点续播/同步 Kodi 历史 | `docs/wb-followup-R255.md`、`docs/fix/R255_resume_history.md` |
| beta103 / R256 | `cc04556d49` | CoreELEC 系统层：zram 包纳入 `ADDITIONAL_PACKAGES` 默认启用（1GiB lz4、优先级 100、`vm.swappiness=100`/`page-cluster=0`，stop 恢复）；`vm.dirty_background_bytes=16MiB`/`vm.dirty_bytes=64MiB`/`expire=15s`；udev 对 eMMC/SD/USB 整盘设 `deadline`/`read_ahead_kb=512`/`nr_requests=128`；TCP 缓冲上限 16MiB（保留 BBR+fq） | `docs/wb-followup-R256.md`、`docs/fix/R256_coreelec_lowlevel.md` |

> 所有历史轮次文档均已入库；本表为累计执行索引，细节以各轮文档和源码为准。

## 二、重要口径：内核不是 4.9.337 整包升级

（WB 构建/验收前必须知悉，避免验收口径偏差）

- 当前仍为 **Amlogic 厂商 Linux 4.9.269** 内核树（`avdvplus/linux-amlogic`，`projects/Amlogic-ce/packages/linux/package.mk` 未改基线版本）；R254 没有把内核整体升级到 Linux 4.9.337。
- 4.9.269→4.9.337 的 68 个增量补丁直接套厂商树有 47 个 `.rej`（集中在 `arch/arm64/kernel`、`kernel/sched`、`f2fs`、`binder`、`random`、`xfrm/net` 等厂商改写区域）；在没有真机回归的前提下没有硬合并。
- R254 实际只从 4.9 LTS 稳定提交中精选回填 **304 个**到 `linux-12-r254-stable-security-backports.patch`（+ `linux-13-r254-irq-debug-static-key.patch`），覆盖已启用子系统的 UAF/越界/双释放/竞态等安全与稳定性修复，并加 BBR/fq 等参数；**不包含**厂商显示/HDMI/Dolby Vision/启动链路的专项修复，**不能据此承诺“防止卡屏、无法进系统”**。
- 真机 `uname -r` 预期仍是 `4.9.269`（带 R254 两个补丁的 4.9.269 树），不是 `4.9.337`。验收时不要以 `4.9.337` 作为通过标准；若真机出现卡屏/黑屏/无法进系统，请按独立内核/驱动问题记录完整证据（串口/照片、`dmesg`、`journalctl -b`、`kodi.log`、DTB/内核版本、触发片源与时间点）交 WB 另行排查，不混入本轮“通过/不通过”判定。
- 4.9 已 EOL；Spectre-BHB 等需大改 arm64 entry/errata/KVM 的缺口未包含；4.9.337 之后主线新 CVE 未包含。若后续要做完整 4.9.337 合并，必须单独立项做厂商树三方合并 + WB 真机启动/显示/解码/WiFi/蓝牙/存储回归。

## 三、WB 构建前置与干净解包要求

1. 拉取 `coreelec-21-cpm` 最新 HEAD，核对 `git log -2 --oneline` 包含 `cc04556d49` 及本回执提交，工作树干净。
2. **不要复用 beta97 的旧 Kodi 解包树/旧皮肤目录/旧内核构建结果**（自 beta97 以来 Kodi 补丁 27→30、皮肤 rc174→rc175、内核补丁 7→9 + 内核配置/BBR 变更、WiFi 驱动配置与固件 config.txt 变更）。按 beta97 干净解包流程至少删除并重建：
   - Kodi 解包目录及 `image/.stamps/kodi`、`image/.stamps/kodi-theme-bluray`、旧皮肤解包目录；
   - `ap6xxx-aml`、`brcmfmac_sdio-firmware-aml` 的旧解包/stamp（R251 改 `dhdpci.conf` 与 `config.txt`）；
   - 内核旧解包/stamp 或完整重跑内核重建，确保 `linux-12`/`linux-13` 与改后 `.config` 进镜像；
   - 确认 `zram` 新包被加入构建（`ADDITIONAL_PACKAGES` 已含 `zram`，无依赖项自动带入，必须显式构建）。
3. 执行 `runuser -u builder -- env CCACHE_DISABLE=1 PROJECT=Amlogic-ce DEVICE=Amlogic-ng scripts/image release` 与 `... scripts/image mkimage`（沿用 beta97 流程），记录 exit code、起止时间与日志目录。
4. 构建后先检查镜像内关键文件（不通过不得发布）：
   - `/etc/os-release` / `/etc/release-notes` 首行为 `1.0.1R1beta103`；
   - 皮肤 `skin.bluray/addon.xml` `version="2.0.0~rc175"`，`DialogVideoInfo.xml` id=9 含 `<visible>ListItem.IsResumable</visible>`；
   - `/usr/lib/kodi` 内置补丁计数 30（R251 129 / R252 130 / R253 131 编入 `kodi.bin`，以构建日志与 binary strings 核对）；
   - 内核设备补丁 9 个，内核配置含 `CONFIG_BPF_UNPRIV_DEFAULT_OFF=y`、`SLAB_FREELIST_RANDOM=y`、`STRICT_DEVMEM=y`、`DEFAULT_BBR=y`、`DEFAULT_TCP_CONG="bbr"`；
   - `/usr/lib/libreelec/zram-swap`、`/etc/zram.conf`（`ZRAM_SIZE_MB="1024"`、`ZRAM_ENABLED="yes"`、`ZRAM_SWAPPINESS="100"`、`ZRAM_PAGE_CLUSTER="0"`）、`zram-swap.service` 已 enable；
   - `/usr/lib/sysctl.d/vm.conf` 与 `network.conf` 新 4 行、`/usr/lib/udev/rules.d/40-r256-io-tuning.rules` 在镜像内；
   - `/usr/lib/modprobe.d/dhdpci.conf` 含 `dhd_dpc_prio=0`，WiFi 固件 `config.txt` 含 `dpc_cpucore=1`/`l1ss=0`/`aspm=0`。
5. DuneRemote v1.5.0 APK：确认 `duneremote-app` 分支 tag `DuneRemote-v1.5.0`/commit `14d60123e1` 的 APK SHA256 与第 0 节一致；发布到站点 APK 目录（若站点有 App 专区）并更新对应下载页；**APK 不打包进 CoreELEC 镜像**。

## 四、构建后门禁（WB 必须真实执行，不接受 SKIP 代替）

| 门禁 | 期望 | WB 实测/备注 |
|---|---|---|
| `bash tools/emby-r146/compile_check_all.sh` | exit 0，真实 PASS：30 个补丁干净基线零 `.rej/.orig`、全部编译检查通过（不得 SKIP） |  |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | RESULT PASS（顺序读/403/脱敏/取消等全过） |  |
| `bash scripts/smoke-test-dune` | exit 0；开发机最后两轮 `PASS=362 FAIL=0 SKIP=113`；WB 有镜像产物后 113 条镜像级判据应不再 SKIP，需记录最终 `PASS/FAIL/SKIP` |  |
| `bash scripts/lint.sh -v` | exit 0，`FAIL=0 SKIP=0`（WB 工具链齐全） |  |
| `bash scripts/verify-kdk --strict` | exit 0，`errors=0 warnings=0 muted=0` |  |
| `python3 scripts/verify-skin-clean.py --root packages/mediacenter/kodi-theme-bluray` | exit 0，PASS（media 158/include 58/版本一致） |  |
| `python3 scripts/skin_button_contract.py` | PASS (78 checks) |  |
| `python3 verify/skin_audit.py`（皮肤包内） | 全部通过（focus 203 失败 0） |  |
| 内核编译 | WB 正式工具链全量 `Image modules` exit 0；记录 Image/vmlinux 大小与 SHA256、改动文件无新增 warning/error |  |
| `scripts/ci-local.sh` | 按 WB 流程跑并记录结果（如有本机/环境 SKIP 项需注明原因） |  |

## 五、真机验收清单（刷入 beta103 后逐项回填）

### 5.1 启动、升级与基础健康

| # | 操作 | 通过标准 | 结果/证据 |
|---|---|---|---|
| 1 | beta97 覆盖升级（保留 `/storage`）或全新刷机 beta103 | 正常到桌面，版本 beta103、皮肤 rc175，无 bootloop/黑屏/无限重启；`systemctl --failed` 为空 |  |
| 2 | `dmesg` / journal | 无新增 oops/panic/RCU stall/soft lockup；已知平台白名单噪声按 selftest 归类 |  |
| 3 | 基础功能回归 | HDMI/DV/音频直通、Emby 登录/播放、FastVFS、遥控器/Keymap、SSH/8080 正常 |  |

### 5.2 R251（WiFi / FEL EOF）

| # | 操作 | 通过标准 | 结果/证据 |
|---|---|---|---|
| 4 | WiFi 5G 连续剧/高码率播放 ≥20 分钟，同时 SSH/遥控操作 | 不出现 `__do_softirq` soft lockup / RCU stall / 解码超时；SSH/CEC 不假死 |  |
| 5 | 检查 WiFi 配置与亲和性 | `dhd_dpc_prio=0` 生效；CPU1 专供 WiFi，CEC/解码/eth 在 CPU2/3；dmesg 无 L1SS/ASPM 启用 |  |
| 6 | FEL/ISO 片尾（含 20s 片尾场景） | 正常结束/返回，无 20s 渲染卡住 |  |

### 5.3 R252/R253（截屏 / 播放热路径）

| # | 操作 | 通过标准 | 结果/证据 |
|---|---|---|---|
| 7 | 播放/暂停中连续截屏 ≥5 次 | 无花屏/色条/噪点，截图文件正常；播放/OSD 无残留异常 |  |
| 8 | 4K 高码率 MKV/ISO 播放、快进快退、切片 ≥10 分钟 | 无 decoder timeout/卡顿；`kodi.log` 无 FastVFS DEBUG 刷屏；切片不卡 1s+；EOF 无 watchdog 触发 |  |
| 9 | 海报墙/详情页/字幕/音轨切换 | 界面响应正常，无新崩溃/ANR 迹象 |  |

### 5.4 R254（内核安全回填与参数）

| # | 操作 | 通过标准 | 结果/证据 |
|---|---|---|---|
| 10 | `uname -r`、`sysctl` | 仍为 `4.9.269`（**不是 4.9.337**）；`kernel.unprivileged_bpf_disabled=2`；`net.ipv4.tcp_congestion_control=bbr`；`tc qdisc show dev wlan0` 默认 fq |  |
| 11 | 长播/WiFi/SSH/存储回归 | 无新增 oops/warning；若出现卡屏/无法进系统，按独立问题附 dmesg/串口/复现步骤，不计为 R254 已修复项 |  |
| 12 | 回滚演练/确认 | 记录移除内核补丁或 sysctl 回退的恢复路径（见 R254 文档） |  |

### 5.5 R255（详情页续播 + DuneRemote v1.5.0）

| # | 操作 | 通过标准 | 结果/证据 |
|---|---|---|---|
| 13 | 未播放/播放 1–2 分钟停止/点击继续播放/点击播放/看完 ≥95% | 未播放隐藏；有书签显示且从断点续播；播放从头；看完隐藏；电影与分集一致 |  |
| 14 | 低进度（<0.5%）若可构造 | 仍显示「继续播放」（旧 PercentPlayed 会误隐藏） |  |
| 15 | 安装 DuneRemote v1.5.0 覆盖 v1.4.3 | 历史页签出现；电影/剧集/其他分类、筛选、进度条、续播时间正常；播放过即入库；点击从断点续播；≥95% 清续播点保留条目；重启/杀进程记录保留；同步按钮合并 Kodi 历史 |  |
| 16 | APK 校验 | SHA256/证书与本回执第 0 节一致 |  |

### 5.6 R256（zram / 脏页 / IO / TCP 缓冲）

| # | 操作 | 通过标准 | 结果/证据 |
|---|---|---|---|
| 17 | 启动后参数核对 | `lsmod|grep zram` 有输出；`/proc/swaps` 有 `/dev/zram0` 优先级 100；`comp_algorithm` 含 `[lz4]`；`disksize=1073741824`；`vm.swappiness=100`；`page-cluster=0` |  |
| 18 | 脏页/网络/队列参数 | `vm.dirty_background_bytes=16777216`、`dirty_bytes=67108864`、`dirty_expire_centisecs=1500`；`rmem_max/wmem_max=16777216`、`tcp_rmem=4096 131072 16777216`、`tcp_wmem=4096 16384 16777216`；`/sys/block/mmcblk0/queue/scheduler` 为 `[deadline]`、`read_ahead_kb=512`、`nr_requests=128` |  |
| 19 | 内存/IO 压力与播放 | 海报墙/Emby 扫描/连续播放切换不 OOM、不崩溃；播放/菜单无新增长卡顿；`/sys/block/zram0/mm_stat` 有活动但无异常；`systemctl --failed` 为空 |  |
| 20 | 关停/关闭开关 | `systemctl restart zram-swap`/正常关机重启后 zram 正常；`systemctl stop zram-swap` 后 swappiness 回 10、page-cluster 回 3；`/storage/.config/zram.conf` 写 `ZRAM_ENABLED="no"` 重启后不启用 zram 且 swappiness=10 |  |

## 六、发布产物与回填信息（WB 填写）

| 项目 | WB 回填 |
|---|---|
| 构建主机/操作人/日期 |  |
| 拉取提交/工作树状态 |  |
| release 日志路径、起止耗时、exit code |  |
| mkimage 日志路径、耗时、exit code |  |
| 内核编译日志路径/Image/modules 数量/告警数 |  |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta103.tar` 大小/SHA256 |  |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta103-Generic.img.gz` 大小/SHA256 |  |
| `DuneRemote-v1.5.0.apk` 站点发布校验（SHA256/大小/证书） |  |
| 站点 `index.html` / 回归矩阵 / 更新日志 / selftest 文件更新与线上 HTTP/HTTPS 校验 |  |
| 门禁表（第四节）实际结果（逐项 PASS/FAIL/SKIP + 证据路径） |  |
| 真机验收（第五节 #1–#20）实际结果 + 日志包名/路径 |  |
| 未闭环项/已知问题/回滚结论 |  |
| WB 最终结论（可发布 / 阻断项）与签名 |  |

## 七、回滚与边界

- 代码回滚：beta103 之前无 WB 构建版本，若 beta103 阻断可直接回退到已发布 beta97（`docs/fix/BETA97_WB_BUILD_RECEIPT.md` 对应提交/产物）；源码侧按各轮文档回滚对应改动（R251–R256）。
- 运行期快速隔离：zram 可在 `/storage/.config/zram.conf` 设 `ZRAM_ENABLED="no"` 后重启关闭；udev 调度可 `echo noop > /sys/block/mmcblk0/queue/scheduler` 并移除规则；R254 内核回滚见 `docs/fix/R254_kernel_optimization.md`；R255 皮肤回滚只需还原 `DialogVideoInfo.xml` 的 `<visible>` 条件。
- **明确不在本轮范围**：Linux 4.9.337 整包内核合并、arm64 Spectre-BHB 系列、厂商显示/HDMI/DV/启动链路的专项卡屏/不开机修复；这些需另立项目处理。
