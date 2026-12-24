# R236：腾讯极光 4 Pro 硬件复核与 DuneRemote 遥控器配套兼容性报告

日期：2026-12-24  
目标固件：`1.0.1R1beta91`（`dune-features 1.0.10`，`dune-selftest v6.2`，`skin.bluray 2.0.0~rc169`，Kodi 21.3 + 21 个内置补丁）  
配套 App：DuneRemote `v1.3.12`（versionCode 24）  
范围：腾讯极光 4 Pro 硬件/设备树/驱动匹配检查；DuneRemote 与固件协议、默认配置、发现链路、权限与版本文档匹配检查；发现项修复与离线复测。  
边界：本轮没有 WB 构建机与真机环境；**Avahi/Kodi 编译结果、手机扫描与真机遥控链路需 WB 构建 beta91 后真机验收**，本文严格区分“已静态/离线验证”与“待真机验证”。

## 一、结论摘要

1. **4 Pro 硬件适配已成型，无新增 DTB/驱动缺口**：固件使用 `sc2_s905x4_tencent_aurora4pro.dtb`（`Tencent Aurora Box 4pro (CoreELEC NG)`），S905X4-J/4GB、千兆 DWMAC+RTL8211F、PCIe BCM43752A2/AP6275P WiFi（`ap6xxx-aml/dhdpci`）、UART BCM4362A2 蓝牙（`BCM4362A2.hcd` + `hciattach /dev/ttyS1`）、TCA6507 灯条（`aurora4pro-led`）、GPIO 电源/配对键、HDMI CEC、dovi5/VS10 节点与驱动配置一致。
2. **发现链路存在真实错配并已修复**：固件此前 `AVAHI_DAEMON="no"`，Kodi 以无 Zeroconf 方式编译，既不广播 `_xbmc-jsonrpc-h._tcp` / `_xbmc-jsonrpc._tcp`；而 Kodi 的 UPnP 服务器默认关闭，导致 DuneRemote 的“扫描局域网设备”（mDNS + SSDP）在出厂默认状态下扫描为空。beta91 恢复 `AVAHI_DAEMON="yes"`，让 Kodi 重新编译 Zeroconf 并随 8080 Web 服务发布 mDNS 服务记录。
3. **Android 17 权限缺口（App 侧）已修复**：DuneRemote `targetSdk=37`，Android 17 起访问局域网必须持有 `android.permission.ACCESS_LOCAL_NETWORK` 运行时权限；v1.3.11 及以前未声明、未申请，在 Android 17 手机上 HTTP/WebSocket/TinyPPI/Emby/SSDP/mDNS 都会被系统拦截。v1.3.12 已在 Manifest 声明并在启动时按 API 37 门禁申请，拒绝时给出提示并落日志。
4. **其余协议/默认配置对齐**：8080 默认开启 + Basic Auth `kodi/kodi`（R137 口径）、8099 TinyPPI 2.13.0 默认开启 + v2 迁移（R235）、TinyPPI `/api/hello` `/api/state` 字段实测未变、Emby 直连与 Kodi `Player.Open`、关机 `System.Shutdown`（R230 链路）、PVR `pvr.iptvsimple` 均匹配；App 文档已移除“CoreELEC R58 默认关闭 Web 服务”等过时口径并更新为 v1.3.12。
5. **保留的默认行为（非故障，需知情）**：9090 JSON-RPC TCP 默认仅监听 `127.0.0.1`（`services.esallinterfaces=false`），DuneRemote 自动回退 HTTP 轮询；WOL 需在 `config.ini` 显式 `wol=1` 且硬件支持，默认未开；原厂蓝牙遥控需在 CoreELEC「设置 → 蓝牙」重新配对；红外接收器无 keymap（原厂遥控走蓝牙，不影响原厂使用）；LED 仅默认蓝灯常亮，无 Android 端多色呼吸灯逻辑。

## 二、腾讯极光 4 Pro 硬件匹配矩阵

| 硬件项 | 设备树 / 驱动证据 | 固件配置与结论 |
|---|---|---|
| SoC / CPU | `model = Tencent Aurora Box 4pro (CoreELEC NG)`；`compatible` 含 `amlogic,sc2` / `s905x4`；4×Cortex-A53 | `TEE_SOC="S905X4"`；内核 4.9.269（与 DV/vermagic 基线一致）；PASS |
| 内存 | DTB memory 节点合计约 0xf8000000（128MB + 0xf1000000），可用约 3856MB | 对应 4GB 版本；自检 section 1/3 已读型号与内存，PASS |
| 存储 | eMMC / SD 节点完整；CoreELEC 使用 DUNEHD 卷标 | 既有自检与启动日志正常；PASS |
| 有线网 | `ethernet@ff3f0000`（Amlogic SC2 DWMAC，外部 PHY）；内核 `CONFIG_STMMAC_ETH`/`CONFIG_MESON_DW_MAC` | 实测 R212/R123 日志 eth0 正常，千兆 PHY RTL8211F；PASS |
| WiFi | `pcieA@f5000000` 下 `wifi` 节点；`wifi-enable-gpios = 0x38`；PCIe `14e4:449d` | `ap6xxx-aml` 提供 `dhdpci.ko` + `brcmfmac_sdio-firmware-aml` 提供 BCM43752A2 nvram/固件；`CONFIG_BRCMFMAC is not set` 是有意选择；R212 实测 wlan0 up；PASS（本轮未改驱动） |
| 蓝牙 | `bt-dev`，UART `ttyS1`（`serial@fe080000`）；`CONFIG_BT_HCIUART/BRCM`、`CONFIG_BT_HIDP`、`CONFIG_UHID` | `hciattach bcm43xx` + `BCM4362A2.hcd`；R123/R212 实测 `hci0` UP；原厂蓝牙遥控走 HIDP/UHID，PASS |
| 原厂遥控器 | `gpio_keypad`（盒体电源/配对键 `key_code 0x258`）+ BlueZ | BlueZ/CoreELEC 设置蓝牙配对；刷机后需重新配对原厂蓝牙遥控（配对按 OK+返回/设置页添加），PASS（待真机复核） |
| 红外 / 红外遥控 | `meson-ir`、`meson-remote`；`remote-config` 支持 `/flash/remote.conf` | 无 `custom_maps`，默认无红外 keymap；原厂遥控为蓝牙语音遥控，不构成原厂遥控兼容问题；第三方红外遥控需另配 `remote.conf`（保留限制） |
| 灯条 / 状态灯 | `tca6507@45` 下 `led-red/green/blue`；gpio-leds `net_red`/`net_blue` | `aurora4pro-led` 加载 TCA6507 模块；DTB 仅 `led-blue` 默认点亮，无多色状态管理（限制，非阻断） |
| 视频 / 杜比视界 | Mali-G31；`dovi5-prepare` + 4Pro 自带 DV blob + `dv_compat_shim` | R212/R219/R230 已验证 dovi5/VS10 链路；PASS |
| 音频 / HDMI | HDMI TX、CEC `aocec`、`aud_cap` 节点 | `audio-hotplug.py` + passthrough 策略；`PULSEAUDIO_SUPPORT=no` 走 ALSA（与蓝牙遥控无关）；PASS |
| 电源 / 关机 | `gpio_keypad`；R230 关机补丁 114–116 + `System.Shutdown` | DuneRemote 电源键调用 `System.Shutdown`，与 beta85+ 关机链路匹配；PASS（待真机复核） |

> 说明：硬件项来自对仓库内出厂 DTB `3rdparty/bootloader/sc2_s905x4_tencent_aurora4pro.dtb` 的属性解析、`projects/Amlogic-ce/devices/Amlogic-ng/options` 与 `linux/linux.aarch64.conf` 的静态核对，以及 R123/R212 真机日志既有证据；本轮未新增硬件驱动或修改 DTB。

## 三、DuneRemote（v1.3.12）与固件（beta91）兼容矩阵

| 功能 | 固件侧默认/实现 | App 侧实现 | 结论 / 修复 |
|---|---|---|---|
| Kodi HTTP JSON-RPC 8080 | beta62+/R137 起默认 `services.webserver=true`、`authentication=true`、`kodi/kodi`；`webserver-selfheal.py` 开机补齐 | 默认 `http://ip:8080/jsonrpc` + Basic Auth | 对齐；App README 去掉“R58 默认关闭”旧说法 |
| Kodi WebSocket 9090 | `services.esenabled=true` 但 `services.esallinterfaces=false`：仅绑定 127.0.0.1；无独立认证 | 先试 `ws://ip:9090/jsonrpc`，失败 WARN 后指数退避并回退 HTTP 轮询 | 匹配；默认不放开 9090，避免无认证控制接口暴露到局域网；需实时推送时用户可在 Kodi 设置中开启 |
| 局域网发现 | beta90 及以前 `AVAHI_DAEMON=no` + Kodi UPnP 服务器默认关闭；beta91 改 `AVAHI_DAEMON=yes`，Kodi 编译 Zeroconf，随 8080 发布 `_xbmc-jsonrpc-h._tcp`、9090 发布 `_xbmc-jsonrpc._tcp` | `NsdManager` 查 `_xbmc-jsonrpc-h._tcp` / `_xbmc-jsonrpc._tcp` 双服务；同时发 SSDP M-SEARCH 并校验 Kodi/XBMC 描述 | **已修**：beta91 恢复 Avahi；App 无需改动；无 Avahi/旧镜像仍可手输 IP |
| Android 17 局域网权限 | 不涉及 | `targetSdk=37`，v1.3.11 未声明 `ACCESS_LOCAL_NETWORK` | **已修**：v1.3.12 声明并在 API≥37 启动时申请，拒绝时 Toast + 日志；Android 16 及以下不触发 |
| TinyPPI 8099 | R235：`script.tinyppi 2.13.0`，`web_enabled` 默认 true，`.dune_web_default_v2` 强制迁移一次；令牌只对读接口按 `web_auth_read` 校验，`/api/hello` 免鉴权 | `TinyPpiClient` 访问 `/api/hello`、`/api/state`，`X-TinyPPI-Token` 读接口；401 时转大写重试；解析 `playing/paused/title/hdr_type/effective/output_type/vs10/metrics/groups/metadata` | 对齐：对照 2.13.0 源码 `_state_payload`、`_groups`、snapshot 字段确认结构未变；注释对齐 2.13.0 |
| 监控 InfoLabels / 截屏 / 播放控制 | Kodi 21.3 + R228/R230/R231/R233 补丁 | `XBMC.GetInfoLabels`、`GUI.ActivateWindow(home)`、`Input.*`、`Player.*`、`Playlist.*`、`System.Shutdown`、JSON-RPC 截屏 | 对齐 Kodi 21.3 源码 (`ActionTranslator`/`PVROperations`/`PlayerOperations`) 与本固件补丁；无变更 |
| Emby 直连与播放 | 内置 Emby 服务端 + 原生 Emby/FastVFS | 直接调用 Emby REST `/Users/AuthenticateByName`、`/Users/{id}/Items`、`/PlaybackInfo`，再经 Kodi `Player.Open` 下发 URL | 对齐；不依赖插件，视频经 Kodi 播放链路；本轮未改 |
| PVR / 直播 | `pvr.iptvsimple` 预装；`channelgroupid=alltv` | `PVR.GetChannels` / `GetChannelGroupMembers` / `GetBroadcasts` / `GetTimers` / `AddTimer` / `DeleteTimer` | 对齐 Kodi 21 JSON-RPC schema；需用户在 IPTV 源配置后使用 |
| WOL | `config.ini` 中 `wol` 默认注释；需 `wol=1` | 发送 Magic Packet（需填写 MAC） | **保留限制**：默认未启用，真机是否支持需 WB/用户验证；不影响遥控关机 |
| 应用版本/品牌 | 固件 DTB 为腾讯极光 4 Pro，镜像名保留 Dune 历史兼容 | v1.3.11 副标题仅写 Dune HD Pro Vision 4K，README 最新版本写 v1.3.10 | **已修**：v1.3.12 副标题改为“腾讯极光 4 Pro / Dune HD”，README/CHANGELOG/APK 目录升到 1.3.12 |

## 四、修复清单

### 固件（R236 / beta91）
1. `projects/Amlogic-ce/devices/Amlogic-ng/options`
   - `AVAHI_DAEMON="no"` → `AVAHI_DAEMON="yes"`（附 R236 注释：Kodi Zeroconf 发布双 mDNS 服务，匹配 DuneRemote 局域网扫描）。
   - `DUNE_RELEASE_TAG` `1.0.1R1beta90` → `1.0.1R1beta91`。
2. `packages/addons/script/dune-features/scripts/dune-selftest.sh`
   - 版本 `6.1` → `6.2`；新增 **20n**（只读）：
     - 4Pro 设备树型号与 7 个关键硬件节点（`ethernet@ff3f0000`、`pcieA@f5000000`、`bt-dev`、`wifi`、`gpio_keypad`、`meson-ir`、`tca6507@45`）缺失即 FAIL；
     - Avahi 打包/运行状态/`avahi.disabled` 用户主动禁用；
     - `kodi.bin` 是否编入 `_xbmc-jsonrpc-h._tcp`（Zeroconf 发布串）；
     - `/proc/net/tcp` 9090 绑定：`0.0.0.0` PASS、`127.0.0.1` INFO 说明 App 回退 HTTP 轮询、未监听 INFO。
3. `packages/addons/script/dune-features/package.mk`
   - `PKG_VERSION` `1.0.9` → `1.0.10`。
4. `projects/Amlogic-ce/devices/Amlogic-ng/release-notes-1.0.1R1beta91`（新增，累积继承 beta90 及全部历史）
5. `scripts/smoke-test-dune`：升版本断言 beta91/6.2/1.0.10，新增 R236 静态门禁与 20n mock 行为测试（4Pro DTB+Avahi+Zeroconf+127.0.0.1:9090）。
6. `README.md`、`docs/wb-followup-R236.md`、本报告。

### DuneRemote（v1.3.12 / versionCode 24）
1. `app/src/main/AndroidManifest.xml`：声明 `android.permission.ACCESS_LOCAL_NETWORK`。
2. `app/src/main/java/com/dunehd/remote/MainActivity.kt`：`Build.VERSION.SDK_INT >= 37` 且未授权时通过 `ActivityResultContracts.RequestPermission` 申请；拒绝时 Toast 提示并记录 `UI` 日志；授权结果记录日志。
3. `app/src/main/res/values/strings.xml`、`values-en/strings.xml`：新增拒绝提示中英文；副标题改为“腾讯极光 4 Pro / Dune HD”。
4. `TinyPpiParser.kt`：注释对齐 2.13.0 字段兼容结论（无行为改动）。
5. `README.md`、`docs/开发文档.md`、`apk/CHANGELOG.md`、`apk/README.md`：更新目标机型、beta90+/beta91 默认配置、TinyPPI 2.13.0 说明、Android 17 权限与版本/APK 信息。
6. `app/build.gradle.kts`：`versionCode 24` / `versionName 1.3.12`。

## 五、验证记录（两轮）

| 验证项 | 第一轮 | 第二轮 | 说明 |
|---|---|---|---|
| `bash scripts/smoke-test-dune` | PASS（PASS=342 FAIL=0 SKIP=113） | PASS（PASS=342 FAIL=0 SKIP=113） | 源码树无镜像产物，镜像级判据 SKIP 属预期；两轮均含 R236 静态门禁与 20n mock |
| `bash scripts/lint.sh -v` | PASS（FAIL=0 SKIP=1） | PASS（FAIL=0 SKIP=1） | Python（py_compile/pyflakes/flake8/pylint/black/mypy）、Shell（bash/dash -n + shellcheck）、C（cppcheck/clang-tidy/ASan+UBSan 8 组）、kdk 全部通过；唯一 SKIP 为本机未装 aarch64-linux-gnu-gcc/qemu-aarch64 的交叉 ASan |
| `./gradlew :app:detekt :app:lintDebug :app:testDebugUnitTest` | PASS（76/76，Detekt 0，Lint 0） | PASS（76/76，Detekt 0，Lint `No issues found.`） | JUnit + Lincheck + BlockHound；Detekt/Lint 0 issue |
| `./gradlew :app:assembleRelease` + `aapt2 dump permissions` | PASS（v2 签名，产物 2,305,616 字节，SHA-256 `da688f4e…7a`） | PASS（增量构建 `BUILD SUCCESSFUL`，哈希一致，v2 签名与权限复验通过） | Manifest 含 `ACCESS_LOCAL_NETWORK`，`apksigner verify` 通过，`apk/DuneRemote-v1.3.12.apk` 已同步 |
| 20n mock（smoke 内） | PASS（4Pro 节点/Avahi/Zeroconf/9090 文本断言全通过） | PASS（同左） | 验证 20n 对 4Pro 节点/Avahi/Zeroconf/9090 的判定文本；修复 mock 传参（`--sysroot/--out/--no-bundle`）与断言匹配实际报告格式 |

> 复测期间一并修复的门禁脚本自身问题：`scripts/smoke-test-dune` 的 R236 mock 补齐 `proc/net` 目录并用命令行参数驱动 selftest、断言匹配 `9090 JSON-RPC TCP` 实际文本；`dune-selftest.sh` 20n 将中文引号改为「」以通过 shellcheck SC1111；`release-notes-1.0.1R1beta91` 补充 DuneRemote `ACCESS_LOCAL_NETWORK` 说明。

## 六、未闭环 / 真机待验收

| 项 | 原因 / 下一步 |
|---|---|
| beta91 WB 构建 | 本机无交叉工具链与镜像构建环境；`AVAHI_DAEMON=yes` 会触发 Kodi 重新编译 Zeroconf 并新增 avahi/nss-mdns/openldap 等依赖，需 WB 干净重建 Kodi 与镜像并校验安装树（`/usr/sbin/avahi-daemon`、`/usr/share/services/avahi.conf`、`/etc/avahi/avahi-daemon.conf`）。 |
| Avahi/Kodi Zeroconf 真机 | 升级 beta91 后 `systemctl status avahi-daemon`、`kodi.log` 无 zeroconf 报错，DuneRemote 扫描能发现设备；对照 `dune-selftest v6.2` 20n。 |
| 手机 Android 17 权限弹窗 | 需 Android 17 真机确认弹窗文案与授权后扫描/连接；Android 12–16 不弹窗、原有行为不变。 |
| 原厂蓝牙遥控重新配对 | 刷机后进入 CoreELEC「设置 → 蓝牙」配对原厂遥控（OK+返回或添加设备），确认方向/OK/返回/主页/音量键可用；如个别键无响应，采集 `evtest` / `dmesg` 后补 keymap（红外无 keymap 属已知）。 |
| 9090 WebSocket 真机 | 默认仍仅 127.0.0.1；如需实时推送，Kodi 开启“允许其他系统上的程序控制”后复测；不开启时 App 日志应显示回退 HTTP 轮询且功能正常。 |
| WOL | 如需远程开机，在 `config.ini` 增加 `wol=1` 并做关机后 Magic Packet 真机验证；本轮未默认开启。 |
| LED 多色 | 当前仅蓝灯常亮；RGB 状态联动需要用户态守护脚本，本轮未扩展。 |
| 8080/TinyPPI 端口扫描 | 真机 `ss -ltnp` 确认 8080、8099；手机连上后检查 TinyPPI 卡与 Emby 播放。 |

## 七、复查是否遗漏

- 硬件：DTB 关键节点、options 驱动包、kernel 配置、BT/WiFi/音频/DV/CEC/灯条、原厂蓝牙遥控、IR/第三方遥控边界、WOL、LED 多色均已列出；无未核对的核心硬件项。**“原厂遥控器实体按键逐一验证”与“WOL 实体唤醒”是仅能真机完成的两项**。
- App：26 个 JSON-RPC 方法、发现、TinyPPI、Emby、PVR、截屏、关机、日志、权限、README/APK 版本已核对；未发现漏掉的协议不匹配。
- 未改固件 DTB/内核驱动/TinyPPI/Emby 业务代码：避免在本轮引入无法本机编译验证的 ABI/Kodi C++ 变更；`AVAHI_DAEMON` 是构建开关变更，需 WB 重建 Kodi。
