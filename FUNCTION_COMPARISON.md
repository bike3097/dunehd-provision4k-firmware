# 功能对比文档：腾讯极光4 Pro 原厂固件 ↔ Dune 蓝光机 ↔ 精简定制 CoreELEC

> ⚠️ **基线变更注记（2026-12-05）**：文中 `CoreELEC-src/...`（NE 5.4 源码树内副本）已删除；当前基线为 `CoreELEC-cpm/`（内核4.9）。精简逻辑的可复现副本在 `build-custom/`、`board/`、`skin.dunehd/`、`scripts/` 等独立目录（未受影响）。NE 独占定制存档见 `backup/ne-custom-archive/`。

> **生成日期**：2026-12-05
> **定制目标**：CoreELEC 21.3-Omega（Amlogic-ne / Kernel 5.4.210），仅腾讯极光4 Pro（A4111 / S905X4-J / ohm）可用
> **精简原则**：驱动以**腾讯原厂 `modules.load` 实际加载清单**为保留白名单；功能以 **Dune HD 蓝光机固件功能集**为对齐基准
> **数据来源**：`backup/tencent_firmware/partitions/`（腾讯原厂解包）、`backup/extracted/`（Dune 解包）、`BLURAY_COREELEC_DEV.md`（开发文档）

---

## 一、总览对比

| 维度 | 腾讯极光4 Pro 原厂 | Dune HD Pro Vision 4K | 精简定制 CoreELEC |
|------|------------------|----------------------|------------------|
| 系统 | Android 11 (Amlogic ohm) | Android 11 (Amlogic ohm) | CoreELEC 21.3 / Kodi 21 |
| 内核 | 5.4.61（厂商树） | 5.4.61（厂商树） | 5.4.210（linux-amlogic） |
| 内核模块 | 48 个 `.ko`（modules.load）+ dovi.ko | 71 个 `.ko`（全家桶） | 内核内置 + 少量外挂驱动 |
| UI 框架 | 腾讯 Launcher（Android） | Dune PHP 私有框架 | Kodi + `skin.dunehd` 仿制皮肤 |
| 蓝光导航 | 无（腾讯是 IPTV 盒子） | 有（BD-J / libbluray） | 有（libbluray + BD-J） |
| 设备绑定 | 无 | 无 | **型号级硬件锁（DTB + 门禁）** |

> **关键结论**：腾讯原厂固件本身**不带蓝光导航**（它是 IPTV 盒子），蓝光播放能力来自 Dune 固件的参考设计；定制版以腾讯硬件驱动为底座、Dune 功能为上层，二者融合。

---

## 二、驱动级对比（核心）

### 2.1 腾讯原厂 48 个开机加载模块（`modules.load` 实锤）逐项处置

| 分类 | 模块（原厂） | 数量 | 定制版处置 | 依据 |
|------|------------|------|-----------|------|
| 视频解码 | `amvdec_*`（av1/h264/h265/vp9/mpeg/mjpeg…）、`decoder_common`、`media_clock`、`media_sync`、`video_framerate_adapter`、`amlogic_fbc_lib`、`hdr10_tmo_alg` | 32 | **保留**（内核内置 `CONFIG_AMLOGIC_MEDIA_V4L_DEC/MULTI_DEC/CODEC_MM`） | 蓝光播放核心；CoreELEC 用内核内置实现，非 `.ko` |
| 视频编码 | `amvenc_multi`、`jpegenc`、`encoder` | 3 | **裁剪** | 播放器不编码；开发文档 §2.2/§6.1 |
| WiFi | `dhdpci`（Broadcom PCIe，PCI ID 14e4） | 1 | **保留**（开启 `CONFIG_BRCMFMAC` + `CONFIG_BRCMFMAC_PCIE=y`） | 4 Pro 唯一 WiFi；原厂 modules.alias 实锤 |
| 蓝牙 | `btmtksdio`、`btmtk_usb`、`rtk_btusb`、`sdio_bt` | 4 | **保留**（`CONFIG_BT_RTL` + `BT_HCIBTUSB`，MediaTek SDIO 走内核） | 遥控器/音频 |
| GPU/显示 | `mali`、`vpu` | 2 | **保留**（`gpu-aml` 驱动包 + Amlogic DRM） | 4K 输出 |
| DVB 数字电视 | `dvb_demux`、`ci`、`aml_hardware_dmx` | 3 | **裁剪** | 4 Pro 无 tuner；开发文档 §6.1 |
| 系统/其他 | `aml_chcon`、`firmware`、`leds-tca6507`、`stream_input` | 4 | **保留**（`CONFIG_LEDS_TCA6507` 等） | 按键 LED / 固件加载 / 解码依赖 |
| Dolby Vision | `dovi.ko`（在 **odm.img**，不在 modules.load） | 1 | **保留**（原厂自带，无需从 Dune 移植） | 本次新发现，纠正旧文档 |

### 2.2 内核 config 精简（源码级，共关闭 67 项）

| 精简组 | 代表项 | 关闭理由 |
|--------|--------|---------|
| DVB / tuner / CAM | `DVB_CORE`、`DVB_NET`、`MEDIA_DIGITAL_TV_SUPPORT`、`MEDIA_CONTROLLER_DVB` | 无 tuner |
| 摄像头 / 采集 | `MEDIA_CAMERA_SUPPORT`、`USB_VIDEO_CLASS`、`VIDEO_PVRUSB2` | 蓝光机无摄像头 |
| 第三方 WiFi 全家桶 | `ATH9K`/`ATH10K`、`RTL8187`/`RTL8192*`/`RTL8XXXU`、`MT7601U`/`MT76x*`、`USB_ZD1201` | 4 Pro 只用 Broadcom PCIe |
| 多余蓝牙 | `BT_HCIUART`、`BT_MRVL`、`BT_BCM`、`BT_QCA`、`BT_INTEL` | 保留 RTL + USB 即可 |
| 无用 USB 外设 | `USB_SERIAL`、`SND_USB_AUDIO`、`INPUT_JOYSTICK`、`INPUT_TOUCHSCREEN` | 遥控器走红外/蓝牙 |
| **开启项** | `CONFIG_BRCMFMAC_PCIE=y` | 4 Pro PCIe WiFi 必需，原厂默认关闭 |

**4 Pro 必需项保护清单（脚本实测保留）**：`BRCMFMAC`、`DWMAC_MESON`、`MESON_GXL_PHY`、`AMLOGIC_MEDIA_V4L_DEC`、`AMLOGIC_MEDIA_MULTI_DEC`、`AMLOGIC_MEDIA_CODEC_MM`、`LEDS_TCA6507`、`BT_RTL`、`BT_HCIBTUSB`。

### 2.3 附加驱动包精简（options 覆盖）

| 项 | 原默认 | 定制后 | 说明 |
|----|--------|--------|------|
| 附加驱动 | gpu-aml、openvfd、media_modules、wifi_dummy、ap6xxx、uwe5631、RTL8812AU/8822BU/CS/CU、RTL8851BU/8852BS、RTL8152、RTL8723DS、w1（共 15 项） | `gpu-aml media_modules-aml`（2 项） | 只留 Mali GPU + 硬解加载服务 |
| Firmware | misc、wlan、dvb、brcmfmac_sdio、rtkbt、qca | 去掉 `dvb-firmware`、`qca-firmware-aml` | 无 tuner / 无高通芯片 |
| 附加包 | tmate、parse-android-dynparts、inject_bl301、ceemmc、megatools 等 | 去掉 tmate、parse-android-dynparts | 远程调试/安卓分区工具不需要 |

---

## 三、功能级对比（对齐 Dune 蓝光机）

### 3.1 Dune 固件功能集 vs 定制版

| 功能 | Dune 原厂实现 | 定制版实现 | 状态 |
|------|-------------|-----------|------|
| 主界面（3×2 大图标） | PHP 框架 + `.aai` 私有图标 | Kodi `skin.dunehd` + 转换 PNG（824 个图标） | ✅ 素材 1:1 |
| 海报墙 | Dune UI + `.aai` | Kodi 视频库 + `MyVideoNav.xml` | ✅ 布局仿制 |
| 播放页 OSD | Dune OSD | `VideoFullScreen.xml` | ✅ |
| 播放详情页 | Dune 信息页 | `DialogVideoInfo.xml` | ✅ |
| 蓝光导航 / BD-J | `bluco.jar` + libbluray 补丁 | Kodi `libbluray`（`KODI_BLURAY_SUPPORT=yes`）；BD-J 菜单需 JRE（`jre.zulu` addon，**默认不打包**，见 §5.2） | ⚠️ 原盘播放可用，交互菜单待启用 JRE |
| Dolby Vision FEL | `dovi.ko` + `dovi_fw.bin` | 内核原生 DV（`CONFIG_AMLOGIC_MEDIA_ENHANCEMENT_DOLBYVISION=y` + `CONFIG_DOLBY_FW=y`）；Android `dovi.ko` vermagic 5.4.61 与内核 5.4.210 不符，默认不加载 | ✅ 换源（内核原生，非 dovi.ko）|
| **VS10 转换/直通** | Dune 私有 VS10 处理 | `scripts/vs10-engine.sh`：按片源×电视能力决策 DV直通/转HDR10/转SDR/bypass（复刻 cpm AMLUtils 逻辑）；内核节点实机确认 | 🟡 引擎已实现，节点依赖实机（见 `VS10_ENGINE.md`）|
| Dolby MS12 音频 | `libdolbyms12.so`（实测 1 字节占位） | 内核 DV 音频 + Kodi 音频 | ⚠️ 占位文件无内容 |
| 开机画面 | Dune logo | `boot-logo-1080.bmp.gz` + `oemsplash.png`（Dune logo 合成） | ✅ |
| 内置皮肤 | Silver/Air 皮肤 | **已移除** Estuary，只用 `skin.dunehd` | ✅ 减肥 |

### 3.2 Kodi 功能开关（设备 options 覆盖，共 17 项）

| 功能 | 默认值 | 定制值 | 理由 |
|------|--------|--------|------|
| 蓝光支持 `KODI_BLURAY_SUPPORT` | yes | **yes** | 核心 |
| 光驱 `KODI_OPTICAL_SUPPORT` | yes | **yes** | 原盘 |
| 加密 DVD `KODI_DVDCSS_SUPPORT` | yes | **yes** | 原盘 |
| SMB/NFS（海报墙读 NAS） | yes | **yes** | 片源 |
| HDMI-CEC `CEC_SUPPORT` | yes | **yes** | 电视遥控联动 |
| AirPlay / AirTunes | yes | **no** | 投屏不需要 |
| UPnP/DLNA | yes | **no** | 不需要 |
| MySQL 共享库 | mariadb | **no** | 单机构建 |
| Web 管理界面 | yes | **no** | 不需要 |
| mDNS `AVAHI_DAEMON` | yes | **no** | 不需要 |
| PulseAudio | yes | **no** | 仅需 ALSA |
| Entware 包管理 | yes | **no** | 节省空间 |
| 其他机型 subdevice | Khadas_VIM4/VIM1S | **清空** | 设备绑定 |

---

## 四、设备绑定（硬约束）

| 层级 | 机制 | 本轮状态 |
|------|------|---------|
| DTB 层 | 镜像只内置 `sc2_s905x4_tencent_aurora4pro.dtb`，Generic 默认 DTB 指向它 | ✅ 已做 |
| 驱动层 | 只保留 4 Pro 硬件驱动，其他盒子缺 DTB/驱动无法启动 | ✅ 已做（本轮强化） |
| subdevice 层 | 清空 Khadas 等机型 | ✅ 已做（本轮） |
| L2/L3 门禁 | initramfs / 内核硬件指纹校验 | ⏳ Phase 3（需实机采集指纹） |
| L1 U-Boot + 签名 | 最高强度防替换 | ⏳ Phase 3（已决策启用） |

---

## 五、瘦身与风险清单

### 5.1 预期瘦身效果

| 指标 | 精简前 | 精简后 | 说明 |
|------|--------|--------|------|
| 内核 config 启用驱动 | 基线 | -67 项 | 关闭 DVB/全家桶 WiFi/摄像头等 |
| 附加驱动包 | 15 项 | 2 项 | 去掉 13 个 USB WiFi/其他 |
| Kodi 网络服务 | 默认全开 | 关 9 项 | 投屏/DLNA/Web/DB 等 |
| 开机加载 `.ko` | 安卓 48 个 | 内核内置为主 | 解码改内核态 |

### 5.2 需实机验证的风险点

1. **PCIe WiFi**：CoreELEC 开源 `brcmfmac` + `CONFIG_BRCMFMAC_PCIE=y` 能否驱动 4 Pro 的 Broadcom PCIe 网卡（原厂用私有 `dhdpci.ko`）——需实机确认；若不行，退回外挂 `dhdpci.ko` + 对应 firmware。
2. **Dolby Vision FEL**：内核已内置原生 DV（`CONFIG_AMLOGIC_MEDIA_ENHANCEMENT_DOLBYVISION=y`），原厂 Android `dovi.ko`（5.4.61）与内核 5.4.210 vermagic 不符且 `CONFIG_MODVERSIONS=y`，**默认不加载该模块**；FEL 是否生效需实机播放双层片验证（见 `BOUNDARY_RESOLUTION.md` B2）。
3. **网口**：项目 DTS 的 `&ethmac` 同时有 `internal_phy=<2>` 和 `phy-handle`，千兆是否可用需实机确认。
4. **BD-J 菜单**：libbluray 原盘播放可用；**交互菜单需 JRE**，源码已有 `jre.zulu`（"JRE for BD-J menus"，约 50MB）。因与"减肥"核心诉求冲突，默认不打包；如需完整 BD-J 菜单，实机按需启用（方法见 `BOUNDARY_RESOLUTION.md` B8）。Dune 私有 `bluco.jar` 无法直接复用。

---

## 六、改动文件索引

| 文件 | 改动 |
|------|------|
| `build-custom/slim/amlogic-ne-slim.sh` | 内核 config 精简（67 项关闭 + PCIe 开启） |
| `CoreELEC-src/.../packages/linux/slim/amlogic-ne-slim.sh` | 同上（源码树内生效副本） |
| `CoreELEC-src/.../Amlogic-ne/options` | 驱动包/firmware/Kodi 功能/subdevice 精简 |
| `CoreELEC-src/.../Amlogic-ne/options.aurora-orig` | 原始 options 备份（可回退） |
| `build-custom/config/Amlogic-ne.options` | options 精简版备份 |
| `CoreELEC-src/.../Amlogic-ne/bootloader/dtb.conf.aurora-orig` | 原 dtb.conf 备份 |
| `backup/tencent_firmware/` | 腾讯原厂固件解包（驱动白名单来源） |

### 6.1 本轮追加（其他功能架构 + 死配置修复）

| 文件 | 改动 |
|------|------|
| `OTHER_FUNCTIONS.md` | 新增：五层架构、保留/裁剪矩阵、设备绑定横切、瘦身统计 |
| `build-custom/patches/01~03-*.patch` | 三处死补丁重写为针对 CoreELEC 21.3 真实路径的可应用补丁（`git apply --reverse --check` 通过） |
| `CoreELEC-src/.../kodi/package.mk` | 设备级 addon 精简（在线仓库/屏保/天气），备份 `.aurora-orig` |
| `CoreELEC-src/.../kodi/config/guisettings.xml` | 默认皮肤 `skin.dunehd`，备份 `.aurora-orig` |
| `CoreELEC-src/.../bootloader/subdevice_config.sh` | Generic 分支设 `DEVICE_BOOT_LOGO`，备份 `.aurora-orig` |
| `CoreELEC-src/distributions/CoreELEC/splash/Amlogic-ne/` | Dune 风格开机 logo + splash |
| `CoreELEC-src/.../packages/mediacenter/skin.dunehd/` | 新增皮肤 package（编译进镜像） |
| `extra/` + `extra/_removed/` + `extra/README.md` | 驱动白名单：移出 8822cs + 3 个编码驱动 |
| `device-guard/`（全套） | 设备绑定骨架：schema/allowlist/采集/门禁/测试 |

> 所有改动均可回退（保留 `.aurora-orig` 备份），且精简脚本在 clean build 时自动重新生成，不污染上游源码树。
> 老文档 `FIRMWARE_COMPARISON.md` 中"dovi.ko 还没搜/boot 加密"的记录已被 `backup/README.md` 纠正。
