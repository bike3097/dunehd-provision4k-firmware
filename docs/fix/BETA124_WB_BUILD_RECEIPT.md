# BETA124 WB 专属处理回执（R283/R284/R285/R287/R288/R289/R290 界面焦点与文字、开机竞态、退出状态与 IPTV 直播交互修复 + 增量编译发布）

> 版本：`1.0.1R1beta124`（分支 `coreelec-21-cpm`，远端合并最终 HEAD `9508215b73`，WB 提交后 HEAD `1d4eb37e2e` / 修正提交见推送记录）
> 构建机：WB 本地增量编译（builder 用户，`CCACHE_DISABLE=1`），日期 2027-01-01
> 对应交接：`docs/wb-followup-R283.md`、`docs/wb-followup-R284.md`、`docs/wb-followup-R285.md`、`docs/wb-followup-R287.md`、`docs/wb-followup-R288.md`、`docs/wb-followup-R289.md`、`docs/wb-followup-R290.md`、`docs/fix/BETA123_WB_BUILD_RECEIPT.md`

## 一、本轮范围（R283/R284/R285/R287/R288/R289/R290，相对 beta123）

拉取 GitHub 远端新增 7 个提交 `37e775fcaf`（R283）、`ab88aba756`（R284）、`eace0fedaa`（R285）、`dbe4295827`（R287+R288）、`8449275623`/`ef22cd3a73`（R289）、`9508215b73`（R290），按 7 份交接单升版 `1.0.1R1beta124` 做增量编译并发布。

| 项 | 内容 |
|---|---|
| R283（远端已提交） | `packages/mediacenter/kodi-theme-bluray/files/1080p/DialogSelect.xml` 的 `list id=3`（简表）与 `list id=6`（详表）各新增 3 条条件 `ondown`（`id8` → `id7` 取消 → `id5` 确定），与原有 `onright` 条件一致；不改任何 C++、Kodi 补丁、按钮 id 或坐标。解决 IPTV Simple Client「插件配置和设置」选择框遥控器下键到末项后回绕首项、到不了「取消」。 |
| R284（远端已提交） | `MyPVRChannels.xml`、`MyPVRRecordings.xml`、`MyPVRSearch.xml`、`MyPVRTimers.xml`、`MyPVRProviders.xml` 的 `scrollbar id=60` 新增 `<onleft>50</onleft><onright>50</onright>`，解列表 `id=50` `<onright>60</onright>` 把焦点交到滚动条后左右无反应、回不到列表与底部「返回」的死胡同。 |
| R285（远端已提交） | `MyPVRChannels.xml`、`MyPVRGuide.xml`、`MyPVRRecordings.xml`、`MyPVRTimers.xml` 底部 `grouplist id=20` 按钮宽度按 `Small` 字体 23px 实测文字宽重分配（「视图：切换视图」170→230px，留出 69px 余量；频道组 230→280、筛选 200→130、排序 170→190、升序 150→120、直播助手 200→170，整排含隐藏 radio 总宽 1430 ≤ 1470），消除「视图：切换…」省略号。 |
| R287（远端已提交） | 新增 `projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/dhd-wait-ready.sh`（0755，轮询 `/sys/module/dhdpci/initstate` 到 `live`，最长 15s 有界超时且超时也 `exit 0`，日志 `/storage/.kodi/temp/dhd-wait-ready.log` 100 行轮转 `.old`）、`dhd-wait-ready.service`（oneshot + RemainAfterExit，`TimeoutStartSec=25`，故意不写 `[Install]`）、`connman.service.d/10-dhd-wait-ready.conf`（`Wants=dhd-wait-ready.service`、`After=dhd-wait-ready.service`）。消除 beta123 boot #6 connmand 在 `dhd _dhd_register_if()` 注册 wlan0 窗口内 `dhd_open` 触发 NULL pointer Oops 阻塞 `Before=multi-user.target` 的竞态。 |
| R288（远端已提交） | `projects/Amlogic-ce/packages/mediacenter/kodi/system.d/kodi.service` 的 `ExecStop` 由 `/bin/kill -TERM $MAINPID` 改为 `ExecStop=-/bin/sh -c 'if [ -n "$$MAINPID" ]; then exec /bin/kill -TERM "$$MAINPID"; fi'`。beta123 真机播放 `emby://play/15044.iso` 9.54s 后 `Application.Quit`，Kodi 约 10.27s 优雅退出（无 15s 超时/SIGKILL），但 ExecStop 时 MAINPID 已空、裸 `/bin/kill` 报 `kill: you need to specify whom to kill` 且控制进程 status=1，服务被标 `Failed with result 'exit-code'`；条件包装在空时成功跳过、有 PID 时照常发 TERM。 |
| R289（远端已提交） | `skin.bluray` 新增 `PVRChannelNumberInput` 只读 include（`Includes.xml` 定义 `$INFO[PVR.ChannelNumberInput]`、Clock 62px、300×124 scrim 底 + 左侧 5px 强调条、`visible=!String.IsEmpty(PVR.ChannelNumberInput)`），`VideoFullScreen.xml` 全屏右上角 `x=1500 y=48` 引用，`MyPVRChannels.xml`/`MyPVRGuide.xml`/`DialogPVRChannelsOSD.xml` 顶部居中 `x=800 y=4` 引用；`projects/Amlogic-ce/packages/mediacenter/kodi/config/advancedsettings.xml` 新增 `<pvr><numericchannelswitchtimeout>1000</numericchannelswitchtimeout></pvr>`（默认 2000ms→1s，唯一完整频道号仍立即切台），未改 `guisettings.xml`。 |
| R290（远端已提交） | `packages/mediacenter/kodi-theme-bluray/keymaps/zz-bluray-playback.xml` 新增 `FullscreenLiveTV` 节：`<left>VolumeDown</left>`、`<right>VolumeUp</right>`、`<up>ChannelUp</up>`、`<down>ChannelDown</down>`，直播上下键直接切台（绕开 `confirmchannelswitch=true` 的 `NO_SWITCH` 预览需 OK 流程）、左右键调音量而非快进快退；`FullscreenVideo`/`VideoOSD` 不变，录像/回放/本地视频左右键仍是 `StepBack/StepForward`；不改 Kodi 核心、`guisettings.xml` 与数字键 `0` 的 Kodi 原生上一台切换特例。 |
| 门禁同步（远端已提交） | `scripts/smoke-test-dune` 补强 R127 断言并新增 R283/R284/R285/R287/R288/R289/R290 专项门禁（含 `dhd-wait-ready.sh` live/coming→live/缺失超时三条仿真路径）；`scripts/lint-scope.txt` 纳入 `dhd-wait-ready.sh`。 |
| 范围约束 | 不改任何 Kodi C++ 源码与 35 个 Kodi 内置补丁、R282 AVChange 可取消等待、R281 `kodi-waitonnetwork.service`、R280 两项启动日志清理、R277 `BdCloseWorker` 补丁、R279 虚拟环绕强化与预设迁移、DHD 103 overlay、内核 4.9.269、Image.lzo、DTB、ALSA 1.2.11、虚拟环绕插件与默认 stock 配置、`dune-selftest.sh`（保持 v6.12）。 |
| 版本同步（WB） | `options` 升 `DUNE_RELEASE_TAG=1.0.1R1beta124`；新增 `release-notes-1.0.1R1beta124`（R283/R284/R285/R287/R288/R289/R290 段 + beta123 及以下历史归档）；`scripts/smoke-test-dune` 当前版本断言同步，保留历史 release-notes 引用与历史文档名；README 当前版本行与回执指向更新。 |

## 二、重要口径

- 内核仍为 Amlogic **4.9.269**；Kodi 内置补丁 **35 个**（不变）；设备内核补丁 13 个、media_modules-aml 2 个；`CONFIG_DEBUG_ATOMIC_SLEEP=y`、`CONFIG_PANIC_TIMEOUT=5` 保留。
- 镜像内 `kodi.bin` 29,535,504 B，SHA256 `ccc93c4ac2aab318a29b6aa35688017643356a110e21437a5eddeb51c7009c51`。因 R288 修改的 `kodi.service` 归属 `kodi` 包，触发 `kodi.bin` 重新 stamp；与 beta123（`e74dc357509320345241079bc855cecb017a2645d56ba6dd36bf06025eaaf227`）**仅偏移 27231901–27231905 区间内的 4 字节内嵌构建时间戳不同**（`20270101113902` → `20270101144957`），功能字节完全等价，无 Kodi C++ 改动。
- `kodi-waitonnetwork.service` `611828cf…`、`vsurround.so` `d9bd88a0…`、`vsurround-ctl.sh` `8b6b438b…`、`vsurround.conf.sample` `85924c6d…`、`dune-control/default.py`、`90-alsa-restore.rules` `79febb58…`、`kodi.conf` `a59af3b7…`、`kodi.sh` `1f7c5370…`、`libasound.so.2.0.0` `473f5dda…`、`dune-selftest.sh` v6.12 `d4650154…`、`Image.lzo` `bfd1bc46…`、`dtb.img` `6dd0e3a0…` 与 beta123 完全一致；唯一 103 `dhdpci.ko`（`d18b81e6…`）不变；`smp-affinity.sh` 默认关闭与 `boot-trace.sh` 取证脚本保留。
- 对外更新日志为用户视角，不写编译/测试/补丁内部词；beta124 真机验收未执行，不冒充完成。

## 三、主机验证与 WB 增量编译执行记录

- 日志目录（WB 工作区相对路径）：`cache/beta124-build-20270101/`（`release.log`、`mkimage.log`、`image_checks.log`、`run_gates.sh` 与 16 项门禁日志）。
- 构建前门禁：35 补丁零 fuzz 与真实交叉编译通过；`smoke` `PASS=499 FAIL=0 SKIP=33`（beta124 镜像未生成，镜像级判据合理 SKIP）；`GATES FAILS=0`。
- `scripts/image release`：exit 0（13m 左右；皮肤 XML、device filesystem 与 kodi 包 systemd 文件重打包，Kodi 源码未改）；`scripts/image mkimage`：exit 0。
- 推送前 GitHub 远端追加 R289（`8449275623`/`ef22cd3a73`，交接单要求与 beta124 同包），本地提交 rebase 到 `ef22cd3a73` 后重跑门禁、重做 `scripts/image release`/`mkimage` 与站点增量再发布；推送过程中 GitHub 远端继续追加 R290（`9508215b73`，交接单同样要求与 beta124 同包），本地再次 rebase 并重跑全量门禁、重建镜像与站点增量发布；最终版本包含 R283/R284/R285/R287/R288/R289/R290 七项修复，35 个 Kodi 补丁与 Kodi C++ 源码均未改。
- **镜像内必检（`image_checks.log`，74 项 ALL PASS）**：
  - `/etc/os-release` `VERSION="1.0.1R1beta124"`、`/etc/release-notes` 首行为 beta124，含 R283/R284/R285/R287/R288/R289/R290 与 R282/R281/R280/R277+R278+R279、v6.12 口径。
  - **R283**：`DialogSelect.xml` 含 `R283` 注释，6 条条件 `ondown` 与列表 6 条条件 `onright` 完全一致。
  - **R284**：5 个 PVR XML 的 `scrollbar id=60` 均含 `R284` 注释与 `<onleft>50</onleft><onright>50</onright>`。
  - **R285**：4 个 PVR XML 含 `R285` 注释与 230px 按钮宽度；`MyPVRChannels.xml` 视图按钮 `id=2` 宽度 230，整排含 gap 总宽 1430 ≤ 1470。
  - **R287**：`dhd-wait-ready.sh` 存在且权限 0755、含 `[R287/beta124]`、15s 有界超时与 `exit 0`；`dhd-wait-ready.service` 含 `Type=oneshot`、`RemainAfterExit=yes`、非注释行无 `[Install]` 段；`connman.service.d/10-dhd-wait-ready.conf` 含 `Wants/After=dhd-wait-ready.service`。
  - **R288**：`kodi.service` 非注释行唯一 `ExecStop=-/bin/sh -c 'if [ -n "$$MAINPID" ]; then exec /bin/kill -TERM "$$MAINPID"; fi'`，不含裸 `/bin/kill -TERM $MAINPID`；保留 `TimeoutStopSec=15`、`Restart=always`、`RestartSec=2` 与 `[R276]`。
  - `kodi.bin` 与 beta123 功能字节等价（仅内嵌构建时间戳区间内字节差异），与构建产物及 tar 内 `target/SYSTEM` 解包一致；上述 R283/R284/R285/R287/R288/R289/R290 相关 14 个文件在 tar 内 `target/SYSTEM` 与镜像逐字节一致，`dhd-wait-ready.sh` 权限 `-rwxr-xr-x`。
  - **R289**：`Includes.xml` 含 `PVRChannelNumberInput` 定义与 `$INFO[PVR.ChannelNumberInput]`、`visible=!String.IsEmpty(PVR.ChannelNumberInput)`；`VideoFullScreen.xml`/`MyPVRChannels.xml`/`MyPVRGuide.xml`/`DialogPVRChannelsOSD.xml` 各含 R289 引用；`/usr/share/kodi/system/advancedsettings.xml` 含 `<numericchannelswitchtimeout>1000</numericchannelswitchtimeout>`；tar 内 `target/SYSTEM` 与镜像一致。
  - **R290**：`Includes.xml` 同包的 `/usr/share/kodi/system/keymaps/zz-bluray-playback.xml` 含 `FullscreenLiveTV` 节与 `left=VolumeDown`、`right=VolumeUp`、`up=ChannelUp`、`down=ChannelDown`，`FullscreenVideo` 节无 left/right 覆盖；tar 内 `target/SYSTEM` 与镜像一致。
  - R281/R280/R277/R279、selftest v6.12、`dune-control/default.py` 全部防回归通过。
  - **整个 SYSTEM 仅 1 份 `dhdpci.ko`**，路径 `usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko`，3,009,968 B，SHA256 `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67`，版本串 `103.20.56.42`；tar 内解包核验一致。
  - `AML-AUGESOUND.conf` 0 处 `vsurround`；`tar` 内 `target/SYSTEM.md5`（`87e634df4b9b046bbf680f3cf4143637`）、`target/KERNEL.md5`（`b7a048134ad6ec16886fd108dae4db15`）流式 md5 校验一致。

## 四、构建后门禁（WB 真实执行，无 SKIP）

| 门禁 | 结果 |
|---|---|
| `tools/emby-r146/compile_check_all.sh` | 35 内置补丁零 fuzz、真交叉编译检查通过（rc=0） |
| `python3 -m py_compile` / `python3 tools/dune-control-r272/test_vsurround_menu.py` | 通过 / 通过 |
| `packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh` | `vsurround host tests: all PASS` |
| `tools/fastvfs-harness/build_and_run_builtin.sh` | PASS=68 FAIL=0 |
| `scripts/smoke-test-dune` | PASS=509 FAIL=0 SKIP=29（含 R283/R284/R285/R287/R288/R289/R290 专项门禁与 R127 补强） |
| `scripts/lint.sh -v` / `scripts/verify-kdk --strict` | FAIL=0 SKIP=0；errors=0 warnings=0 muted=0 |
| `scripts/verify-skin-clean.py` / `scripts/skin_button_contract.py` | PASS / PASS（78 checks） |
| `packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py --root packages/mediacenter/kodi-theme-bluray` | 全部通过（focus 203 项失败 0） |
| `scripts/ci-local.sh` / `scripts/audit-extra-scope.sh` | FAIL=0 SKIP=0 |
| `scripts/check-r219-dtb.py --selftest` | OK（dtc 1.4.5 / 1.7.0） |
| `git diff --check` / 仓库 `.orig/.rej` 扫描（排除 `build.*`） | rc=0 / 0 项 |

`gates_summary.log` 汇总：`GATES FAILS=0`。

## 五、发布产物与站点上线回填（2027-01-01）

| 文件 | 大小（B） | SHA256 |
|---|---|---|
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta124.tar` | 274,339,840 | `f68c18ebb4ebc359388dd2989a00034bcec4f11e28ab4b0601efaafb60b38c6e` |
| `Dune-HD-Pro-Vision-4K_1.0.1R1beta124-Generic.img.gz` | 250,571,054 | `440a1a182404984c44d84be4cce1693c6a7e914bab3a5c1ee2ed9298ce71be4d` |
| 镜像内 `kodi.bin`（仅内嵌时间戳区间变化） | 29,535,504 | `ccc93c4ac2aab318a29b6aa35688017643356a110e21437a5eddeb51c7009c51` |
| 镜像内 `kodi.service`（R288） | 1,665 | `32b031c4d15024d6a343ba07954d6acd8a63b2d4d6855f7e4c047a50d07f55dc` |
| 镜像内 `dhd-wait-ready.sh`（R287，0755） | 2,559 | `e47ac6dddb652f837f1a6272a0aebf8f95b11de8d14cd4a3847d5622218f141f` |
| 镜像内 `dhd-wait-ready.service`（R287） | 855 | `faf8da70801f9eb4d0870262f5e46cd7b44b78b99c5c9f74fbab4b94f10b2c8f` |
| 镜像内 `connman.service.d/10-dhd-wait-ready.conf`（R287） | 248 | `775376967506a6fb45b560e41ccc97af5f466a98d167e72fad49d24c08c41e3c` |
| 镜像内 `DialogSelect.xml`（R283） | 8,995 | `1ba269092c1240c2b4f2b2adc8aa30a1de75b84964cf00710c9a5ac204fdd764` |
| 镜像内 `Includes.xml`（R289 定义） | 82,655 | `ceac9c69b67b57d106efde722eb1160a2ad7a2fb84e59ad59d40b033cb90c04d` |
| 镜像内 `VideoFullScreen.xml`（R289 引用） | 1,319 | `1c4a3cc2e14f06ccd1d689504481fcb1ef67dfeda53bcf5d7554a0210f6868e7` |
| 镜像内 `DialogPVRChannelsOSD.xml`（R289 引用） | 2,756 | `b0c14f9ae572e68bba3c8ad4aa11bcd45337f0714548ef02c73622889975fa9e` |
| 镜像内 `advancedsettings.xml`（R289 1000ms） | 437 | `1d04c0829aed3966dd965f5219dcc7879df6f373db69094cb368db94ecb238cc` |
| 镜像内 `MyPVRChannels.xml`（R284/R285/R289） | 11,702 | `83eb529fda72286784cc1d2ccbc3c55b59ebb89bc73c334b039172ab04ff9e16` |
| 镜像内 `kodi-waitonnetwork.service`（R281，不变） | 1,184 | `611828cf89f22427fd1e3ef4a42cb7d404baf9a0cb23c21a42892739447aa9a0` |
| 镜像内 `dhdpci.ko`（103.20.56.42，唯一） | 3,009,968 | `d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67` |
| 镜像内 `dune-selftest.sh` / 站点 `dune-selftest.txt`（v6.12） | 211,129 | `d46501544f3cd262e7df598bda998e6df44b64667d6472` |

- 站点（WB 工作区相对路径）`firmware-site`：发布页、对外更新日志 `DuneHD-ProVision4K-更新日志.md`（新增 beta124 用户视角章节、beta123 标历史版本）、真机回归矩阵（新增第 48 条 R283/R284/R285/R287/R288/R289/R290 累计验收）、`log-paths.html`、独立自检脚本 `dune-selftest.txt` 同步 beta124 / v6.12；beta123 旧包撤下（404），beta112 仍标注已撤下勿用。
- 线上校验：发布页、日志路径页、`dune-selftest.txt` 与 beta124 双包 HTTP 200，beta123 旧包 HTTP 404；线上首页显示 `1.0.1R1beta124`。

## 六、当前遇到的问题与后续如何处理（延续 R282 / R281 / R280）

1. **beta124 真机验收未执行（最高优先级）**：beta123 真机已暴露 R287（偶发重启不进桌面）与 R288（播放 ISO 后退出 `kodi.service` 被标 Failed），并已通过临时 bind mount 动态验证 R283/R284/R285；上述 7 项均需刷入 beta124 后按回归矩阵第 48 条与 7 份交接单正式复验，不得冒充完成。
2. **R282 播放后重启与 R281/R279 动态项一并复验**：按回归矩阵第 47 条复验播放《双子杀手》2160p TrueHD UHD ISO（15044）≥8 秒后重启 Kodi，4–8 秒 `Deactivated successfully`、无 `stop-sigterm timed out`/`SIGKILL`，并做空闲、普通 MKV（14605）、UHD ISO 与虚拟环绕开启态 UHD ISO 四种对照；冷启动后 `systemctl --failed` 为空、`kodi-waitonnetwork.service` 非 failed；`vsurround-ctl.sh status` 为 `standard width=2.00 ambience=0.70 bass_mono_hz=180 decor_delay_ms=14.0 gain=0.90`，PCM `S16_LE 2ch 48000 RUNNING` 且 maps 含插件（测试后按需恢复 `enable=0`）。
3. **R287 生效确认与 runtime 覆盖清理**：首次启动查看 `/storage/.kodi/temp/dhd-wait-ready.log` 应有 `OK: dhdpci initstate=live after ...ms; allow ConnMan start` 且早于 ConnMan 启动；连续多次重启（含升级后首次启动）`/flash/boot-trace/boot-N.log` 均有 `DESKTOP REACHED`、`kodi_FAILED=no`，`dmesg` 无 connmand NULL pointer Oops；`journalctl -b -u connman -u dhd-wait-ready` 顺序正确。若 `/storage/.config/system.d` 仍留有 beta123 时期的 `dhd-wait-ready.service`、`connman.service.d/10-dhd-wait-ready.conf`、`kodi.service.d/10-execstop-nonfatal.conf` 等 runtime 覆盖，验收后删除并 `systemctl daemon-reload`，改由 beta124 镜像内 vendor 文件生效。
4. **beta121 启动 M1→M2 偏慢待归因**：beta121 真机 `M1=23.38s / M2=25.34s` 较 beta119（16.57s）偏慢，尚未归因；R287 门控会略微推迟 ConnMan 启动（等待 dhdpci live 约数秒），真机复测时一并记录启动时间线，先取 journal 再定改动，不盲改 unit。
5. **103 模块已知副作用与 WiFi 长播风险（有意取舍）**：首载重试自愈链、133 行版本符号告警 + 1 次 `__local_bh_enable_ip` WARNING、`dhd_tcpack_suppress_set` 重复打印属无源码的 103 基线，selftest v6.12 仅在确认运行态 103 时有界 info 归类；`smp-affinity.sh` 默认关闭保留，需观察长播/高负载下 R251 WiFi soft lockup 风险是否回归。根治路径为独立驱动移植课题（以 101 同树源码修复 `dhdpcie_download_code_file` 后硬复位），非本轮范围。
6. **异常回退**：默认启动异常按 R268/R273/R274 回传 `dmesg`/`kodi.log`/`/flash/boot-trace/`；虚拟环绕异常菜单关闭或 SSH `vsurround-ctl.sh off --restart`。beta112 已撤下勿用，beta113 为稳定回退版。

## 七、真机验收清单（刷入 beta124 后逐项回填）

1. **R283 选择列表下键**：`Addon.OpenSettings(pvr.iptvsimple)` → 焦点在「选择对话框」列表，连按「下」到末项后再按一次应落到「取消」（不是回绕首项），按 OK 关闭弹窗；同窗口内「右」仍可直接到「取消」，左键返回列表，向上键回到列表；音轨/字幕 `list id=6` 长列表逐项滚动正常；抽查另一个使用 `DialogSelect` 的插件配置框。
2. **R284 滚动条焦点**：打开「电视频道」列表（10700），按「右」到滚动条后按「左」或「右」应回到频道列表，滚动条上「上/下」仍可翻页；频道列表末项再按「下」落到「组: …」→「返回」，按 OK 回主界面；录制/搜索/定时/提供商列表同样不卡滚动条。
3. **R285 底部工具条**：频道列表底部「组: … / 筛选 / 视图：切换视图 / 排序：编号 / 升序 / 直播助手」文字完整无省略号、不溢出；指南/录制/定时同样核对「视图：切换视图 / 排序：编号 / 升降序」。
4. **R287 开机门控**：`/storage/.kodi/temp/dhd-wait-ready.log` 有 `OK: dhdpci initstate=live ...; allow ConnMan start` 且早于 ConnMan 启动；连续多次重启 `boot-N.log` 均有 `DESKTOP REACHED`、`kodi_FAILED=no`；`dmesg` 无 connmand Oops；`journalctl -b -u connman -u dhd-wait-ready` 顺序正确；验收后清理 runtime 覆盖。
5. **R288 退出状态**：播放 UHD/蓝光 ISO（如 `emby://play/15044.iso`）数秒后 `Application.Quit` 或界面「重启 Kodi」，`journalctl -b -u kodi.service` 应为 `Deactivated successfully` 后自动拉起，不得出现 `kill: you need to specify whom to kill`、`Control process exited, code=exited, status=1/FAILURE`、`Failed with result 'exit-code'`；显式 `systemctl restart kodi.service` 退出 <15s、无 SIGKILL、无 kodi_crashlog；验收后清理 runtime 覆盖。
6. **自检与健康（含 R282/R281/R280/R279 防回归）**：`systemctl --failed --no-pager` 为空；`sh /usr/lib/coreelec/dune-selftest.sh --no-bundle` 无 `systemd failed 单元` 告警、`FAIL=0 WARN=0`；`kodi.log` 无 `asked to focus, but it can't`、无新 error、无 `kodi_crash.log`；`ls -l /dev/snd/controlC*` 正常、`/proc/$(pidof kodi.bin)/cmdline` 含 `--audio-backend=alsa`；`vsurround-ctl.sh status` 与 PCM 状态按第 2 条复验。
7. **R289 IPTV 数字键输入提示**：全屏直播按数字键（如 `1` 或 `1`+`3`）立刻显示大号数字（全屏右上角胶囊提示），单数字约 1 秒后自动切台，两位唯一频道号立即切台，全程无需按 OK；频道列表（10700）、EPG 指南（10708）、频道 OSD（10608）内按数字顶部居中显示已输入号码并超时清空；不遮挡播放信息条/页头标题/金色分隔线、不抢焦点；`kodi.log` 无 `invalid include` / `unresolved include` / `error evaluating` 与新 error。
8. **R290 IPTV 直播遥控键位**：全屏播放 IPTV 直播，上/下键直接切到上一台/下一台（无需按 OK），左/右键出现音量条并调音量、不再快进快退；播放录像/回放或本地视频时左/右键仍是快进/快退；OK 调出 OSD 后左/右键在 OSD 控件间导航不误触音量；单按 `0` 在最近两个频道间来回切换属 Kodi 原生行为，记录现象即可不作为缺陷。
9. **启动与 DHD/WiFi**：连续冷启动/重启 3 次进入主界面，`/flash/boot-trace/boot-<n>.log` 有 M1/M2/M3 与 `DESKTOP REACHED`；`dmesg | grep 'Dongle Host Driver, version' | tail -1` 为 `103.20.56.42`；`lsmod | grep dhdpci` 驻留；`wlan0` 可扫描/连接；`wifi-selfheal.log` 无 FAIL。
10. **边界**：回归矩阵第 48、47、46、45、44、43、42、41、40、39、38、37、36、35、34、33 条逐项通过，未测项标明未执行；103 已知基线不得当成新故障。
