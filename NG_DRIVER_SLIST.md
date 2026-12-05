# NG 4.9 驱动白名单与功能裁剪 — 腾讯极光4 Pro 精简

> 生成日期：2026-12-05
> 基线：`CoreELEC-cpm/`（cpm-code/CoreELEC master，内核 4.9）
> 依据：腾讯原厂 `vendor/modules.load`（66 模块）+ 社区 DTB（型号/WiFi/蓝牙/蓝灯已修）+ NE 时期已验证裁剪逻辑

## 1. 裁剪边界（先厘清，避免臆断）

用户要求"驱动白名单，有线做裁剪，包括功能裁剪"。执行时有一个潜在矛盾需说明：

- **社区 DTB 刚修好 WiFi/蓝牙/蓝灯** → 若把无线全关，DTB 修复白做。
- **"有线做裁剪"** → 网络以有线为主，第三方 USB WiFi 全家桶属于减肥对象。

**采用方案（可逆、不臆断）**：
1. **确定性裁剪**：第三方 USB WiFi（RTL/QCA/ATH/ssv/mt7668）、DVB/tuner、摄像头、冗余 BT 协议、USB 外设 —— 原厂 `modules.load` 里这些要么没有、要么非必需。
2. **保留有线**：`DWMAC_MESON` + `STMMAC`（内核默认 =y，确保 =y）。
3. **保留社区 DTB 的无线能力**：内核态 `BRCMFMAC`（原厂 `bcmdhd/dhdpci` 对应，社区 DTB WiFi 节点需要）默认开启；如需极致减肥设 `AURORA_NG_NO_WIFI=1` 关闭。
4. **蓝牙**：社区 DTB 修了蓝牙 → 保留 BT 核心/BREDR/RFCOMM/HIDP/BT_RTL/HCIBTUSB，只裁厂商专有 HCI 变体。

> 若"有线做裁剪"的本意是**彻底不要无线**（连 brcmfmac/BT 也关），把脚本环境变量 `AURORA_NG_NO_WIFI=1` 并在 options 保留段去掉 BT 即可 —— 一行开关，随时切换。

## 2. 腾讯原厂 66 模块分类（白名单依据）

| 类别 | 模块（原厂 modules.load） | 处置 |
|------|--------------------------|------|
| 解码 | `amvdec_*`（h264/h265/av1/vp9/mpeg/mjpeg 等 30+）、`decoder_common`、`video_framerate_adapter` | ✅ 内核态 `AMLOGIC_MEDIA_*` 保留（NG config 内置）|
| GPU | `mali.ko` | ✅ 保留 `gpu-aml` 包 |
| 有线 | 无独立 .ko（DWMAC 内核驱动）| ✅ 保留 `CONFIG_DWMAC_MESON` |
| 原厂 WiFi | `bcmdhd` / `dhd` / `dhdpci`（Broadcom）| ✅ 内核态 `BRCMFMAC` 保留（社区 DTB 需要）|
| 原厂 BT | `btmtksdio` / `rtk_btusb` / `sdio_bt` | 🟡 保留 BT 核心，裁专有变体 |
| 第三方 WiFi | `8189es/8723bu/8821cs/8822cs/8852bs/mlan/moal/ssv6x5x/wlan_mt*` 等 21 个 | ❌ 全部裁掉 |
| 编码 | `amvenc_multi` / `encoder` / `jpegenc` | ❌ 裁掉（蓝光机不编码）|
| 其他 | `firmware`/`media_clock`/`media_sync`/`vpu`/`aml_aucpu` 等 | ✅ 内核态或保留 |

## 3. 内核 config 裁剪（脚本：`build-custom/slim/amlogic-ng-slim.sh`）

实测 dry-run（用真实 NG config 拷贝）：**关闭 53 项 / 开启 4 项 / 跳过 15 项（不存在，不硬配）**。

| 组 | 关闭内容 | 实测 |
|----|---------|------|
| 保留/开启 | `DWMAC_MESON`/`STMMAC_ETH`/`DWMAC_GENERIC`（有线）+ `BRCMFMAC*`+`BRCMUTIL`（社区DTB WiFi，默认开）| 4 项开启 ✓ |
| 第三方 WiFi | ATH9K/ATH10K/RTL/MT76/ZD1201/RNDIS_WLAN 全家桶 | 已关 ✓ |
| DVB/tuner | `DVB_CORE`/`DVB_USB`+50 子项/`MEDIA_*_TV_SUPPORT`/`VIDEO_TUNER` | 已关 ✓ |
| 摄像头 | `MEDIA_CAMERA_SUPPORT`/`USB_VIDEO_CLASS`/`AMLOGIC_MEDIA_VIDEOCAPTURE` | 已关 ✓ |
| 冗余 BT | `BT_HCIUART` 各变体/`BT_MRVL`/`BT_ATH3K`/`BT_INTEL`/`BT_QCA` 等 | 已关 ✓ |
| USB 外设 | `USB_SERIAL`/`SND_USB_AUDIO`/`INPUT_JOYSTICK`/`INPUT_TOUCHSCREEN` | 已关 ✓ |
| **严格保留** | `DWMAC_MESON=y`/`STMMAC_ETH=y`/`DOLBYVISION=y`/`DOLBY_FW=y`/`MEDIA_MULTI_DEC=y` | 全仍 =y ✓ |

**防死配置机制**：脚本 `off_one`/`on_one` 只对 config 里**真实存在**的项操作，不存在的记录到 `.aurora-ng-skip.log` 并跳过（吸取 NE 时期 patch 死配置教训）。

**调用方式**：由 linux package.mk 的 `post_patch()` 调用，或手动：
```sh
sh build-custom/slim/amlogic-ng-slim.sh <PKG_BUILD> <path/to/.config>
```

## 4. options 裁剪（`CoreELEC-cpm/.../Amlogic-ng/options`，备份 `.bak`）

| 项 | 原值 | 新值 | 理由 |
|----|------|------|------|
| `ADDITIONAL_DRIVERS` | RTL8192/8188/8821/8822 + qca + ssv6xxx + mt7668 + smartchip + gpu-aml（16 项）| `gpu-aml media_modules-aml` | 原厂仅 Broadcom WiFi，第三方 USB WiFi 全裁 |
| `FIRMWARE` | misc+wlan+dvb+brcmfmac+rtkbt+qca（6 项）| `misc-firmware brcmfmac_sdio-firmware-aml` | 裁第三方/无 DVB |
| `ADDITIONAL_PACKAGES` | `tmate ffmpeg` | 空 | tmate 远程调试不需要；ffmpeg 由 Kodi 依赖带入 |
| `ENTWARE_SUPPORT` | yes | no | 蓝光机无需 opkg |
| `SUBDEVICES` | 10 个其他机型 | 空 | 型号级绑定，仅 4Pro |
| `DISTRONAME` | （无）| `Dune HD` | Kodi 设置显示 Dune HD（沿用 NE 成果）|

### 功能裁剪矩阵（发行版默认 → 覆盖后）

| 功能 | 默认 | 覆盖 | 类别 |
|------|------|------|------|
| `KODI_BLURAY_SUPPORT` | yes | **yes** | 保留（蓝光原盘/BD-J）|
| `KODI_OPTICAL_SUPPORT` | yes | **yes** | 保留（光盘）|
| `KODI_DVDCSS_SUPPORT` | yes | **yes** | 保留（加密盘）|
| `KODI_SAMBA_SUPPORT` | yes | **yes** | 保留（海报墙 NAS）|
| `KODI_NFS_SUPPORT` | yes | **yes** | 保留（海报墙 NAS）|
| `KODI_ALSA_SUPPORT` | yes | **yes** | 保留（音频）|
| `CEC_SUPPORT` / `AMREMOTE_SUPPORT` | yes | **yes** | 保留（遥控）|
| `KODI_AIRPLAY_SUPPORT` | yes | **no** | 裁（投屏）|
| `KODI_AIRTUNES_SUPPORT` | yes | **no** | 裁（投屏）|
| `KODI_UPNP_SUPPORT` | yes | **no** | 裁（DLNA）|
| `KODI_MYSQL_SUPPORT` | mariadb | **no** | 裁（共享媒体库）|
| `KODI_WEBSERVER_SUPPORT` | yes | **no** | 裁（Web 管理）|
| `KODI_PULSEAUDIO_SUPPORT` | yes | **no** | 裁（无用音频栈）|
| `AVAHI_DAEMON` | yes | **no** | 裁（mDNS）|
| `ATVCLIENT_SUPPORT` / `ISCSI_SUPPORT` | no | no | 保持关 |

## 5. 验证结果

| 验证项 | 结果 |
|--------|------|
| 脚本 shell 语法 | ✅ |
| 真实 config dry-run | ✅ 关 53 / 开 4 / 跳过 15 |
| 保留项（有线/DV/硬解）仍 =y | ✅ 5/5 |
| 裁剪项（ATH9K/DVB/摄像头/USBVideo）已关 | ✅ 4/4 |
| BRCMFMAC 成功开启 | ✅ |
| options shell 语法 | ✅ |
| options 10 项关键断言 | ✅ 10/10 |
| 已裁驱动包有效残留 | ✅ 0（仅注释说明）|
| device-guard / VS10 回归测试 | ✅ 9/9 + 9/9 |

## 6. 回滚

- `options.bak` = 裁剪前完整 options（`cp options.bak options` 即回滚）。
- config 精简脚本会自动备份 `.config.aurora-ng-orig`；跳过项明细在 `.aurora-ng-skip.log`。
- 脚本只改 options/config，不动 dovi.ko / 社区 DTB / 皮肤 / 门禁。

## 7. 仍待实机

- 有线网口：`ip link` 确认 eth0 UP、千兆协商（`ethtool eth0`）。
- 若启用社区 DTB WiFi：`ip link` 确认 wlan0、`nmcli` 扫描（需 brcmfmac 固件匹配）。
- 蓝牙：`bluetoothctl` 配对（保留 BT 核心时）。
- 这些判定命令见 `BOUNDARY_RESOLUTION.md` B4/B5。
