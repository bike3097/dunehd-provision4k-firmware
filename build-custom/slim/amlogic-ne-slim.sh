#!/bin/sh
# AmLogic-NE (5.4) 源码精简：仅保留腾讯极光4 Pro (A4111 / S905X4-J) 的 DTS/DTB 与驱动
#
# 由 CoreELEC linux package.mk 的 post_patch() 调用，入参 $1 = 内核源码构建目录 (PKG_BUILD)
# 作用对象：构建时下载的 linux-amlogic 内核源码树（非本仓库），每次 clean build 可重新生成。
#
# 设计原则：
#   1. DTS 白名单 = 目标 DTS + 递归依赖链（已通过实测 include 分析确认）
#   2. DTB 只编译/安装目标一个（sc2_s905x4_tencent_aurora4pro.dtb）
#   3. 驱动只关明确无用项，保留 WiFi / 有线 / PCIe / 解码 / DV 相关
#   4. 所有删除操作记录到精简日志，可审计

set -e

PKG_BUILD="$1"
[ -d "$PKG_BUILD" ] || { echo "[slim] 错误: 内核目录不存在: $PKG_BUILD" >&2; exit 1; }

# 本脚本所在目录（含项目 DTS 自包含副本）
SCRIPT_DIR="$(cd "$(dirname "$0")" 2>/dev/null && pwd)"

DTS_DIR="$PKG_BUILD/arch/arm64/boot/dts/amlogic"
DTS_MK="$DTS_DIR/Makefile"
LOG="$PKG_BUILD/.aurora_slim.log"
PROJ_DTS="$SCRIPT_DIR/sc2_s905x4_tencent_aurora4pro.dts"
TARGET_DTB="sc2_s905x4_tencent_aurora4pro.dtb"

log() { echo "[slim] $*" | tee -a "$LOG"; }
: > "$LOG"
log "开始精简 $(date '+%F %T')"
log "内核目录: $PKG_BUILD"

# ------------------------------------------------------------------
# 1. 集成项目 DTS 到内核源码树
# ------------------------------------------------------------------
if [ -f "$PROJ_DTS" ]; then
  cp -f "$PROJ_DTS" "$DTS_DIR/${TARGET_DTB%.dtb}.dts"
  log "已集成项目 DTS -> ${TARGET_DTB%.dtb}.dts"
else
  log "错误: 找不到项目 DTS，无法继续" >&2; exit 1
fi

# ------------------------------------------------------------------
# 2. DTS 白名单（目标 DTS + 递归依赖链，实测确认共 12 个）
# ------------------------------------------------------------------
cat > /tmp/aurora_dts_keep <<'EOF'
sc2_s905x4_tencent_aurora4pro.dts
sc2_s905x4_ugoos_x4.dts
sc2_s905x4_ugoos_am7.dts
sc2_s905x4_ah212_linux.dts
coreelec_sc2_common.dtsi
coreelec_common.dtsi
meson-sc2.dtsi
mesonsc2_drm.dtsi
partition_normal_linux.dtsi
firmware_system.dtsi
meson-ir-map.dtsi
mesong12a-bifrost.dtsi
EOF
KEEP_COUNT=$(grep -c . /tmp/aurora_dts_keep)
log "DTS 白名单: $KEEP_COUNT 个文件"

# ------------------------------------------------------------------
# 3. 精简内核 Makefile 的 dtb-y：只保留目标 DTB
# ------------------------------------------------------------------
if [ -f "$DTS_MK" ]; then
  cp -f "$DTS_MK" "$DTS_MK.aurora-orig" 2>/dev/null || :
  # 注释掉所有 dtb-y 条目，然后追加目标
  sed -i -E 's|^([[:space:]]*)(dtb-y[[:space:]]*\+=)|\1# \2|' "$DTS_MK"
  # 取消注释目标 DTB（若原 Makefile 已有同名条目）
  sed -i -E "s|^#[[:space:]]*(dtb-y[[:space:]]*\+=[[:space:]]*${TARGET_DTB})|\1|" "$DTS_MK"
  # 确保目标条目存在
  if ! grep -qE "^[[:space:]]*dtb-y[[:space:]]*\+=[[:space:]]*${TARGET_DTB}" "$DTS_MK"; then
    echo "dtb-y += $TARGET_DTB" >> "$DTS_MK"
  fi
  log "Makefile dtb-y 已精简为: $TARGET_DTB"
else
  log "警告: DTS Makefile 不存在 ($DTS_MK)"
fi

# ------------------------------------------------------------------
# 4. 删除非白名单 DTS / DTSI（保留目录结构与 Makefile）
# ------------------------------------------------------------------
removed=0
for f in "$DTS_DIR"/*.dts "$DTS_DIR"/*.dtsi; do
  [ -f "$f" ] || continue
  base=$(basename "$f")
  grep -qx "$base" /tmp/aurora_dts_keep && continue
  rm -f "$f" && removed=$((removed+1))
  echo "  - $base" >> "$LOG"
done
log "已删除非白名单 DTS/DTSI: $removed 个"

# ------------------------------------------------------------------
# 5. 驱动精简：通过 config 关闭无用驱动（在 .config 生成后由 post_patch 再调用本脚本的 config 部分）
#    此处定义函数供 package.mk 调用
# ------------------------------------------------------------------
cat > "$PKG_BUILD/.aurora_slim_config.sh" <<'CFGEOF'
#!/bin/sh
# =====================================================================
# 腾讯极光4 Pro (A4111 / S905X4-J) 内核驱动精简
# 白名单依据：原厂 vendor/modules.load + modules.alias（实机加载清单）
#   - WiFi: Broadcom PCIe (dhdpci, pci 14e4) -> brcmfmac + PCIE
#   - 蓝牙: MediaTek SDIO (btmtksdio) + Realtek USB (rtk_btusb)
#   - 有线: DWMAC_MESON + MESON_GXL_PHY (RGMII)
#   - 解码: AMLOGIC_MEDIA_* (内核内置 V4L/Multi/Codec)
#   - DV: dovi.ko 原厂自带 (odm.img)，内核态 DV 框架保留
#   - GPU: Mali (DRM panfrost/lima 或 amlogic mali)
# 关闭项依据：蓝光机无 tuner / 无摄像头 / 无编码 / 无第三方 WiFi 全家桶
# =====================================================================
CFG="$1"
[ -f "$CFG" ] || exit 0

setopt_off() {
  # 将 CONFIG_X=y / CONFIG_X=m / "# CONFIG_X is not set" 统一改为 "is not set"
  sed -i -E "s|^${1}=.*$|# ${1} is not set|" "$CFG"
}
setopt_on() {
  # 强制打开为 =y（对 brcmfmac pcie 等 4Pro 必需项）
  sed -i -E "s|^# ${1} is not set$|${1}=y|" "$CFG"
}

OFF_COUNT=0
off() { for opt in "$@"; do setopt_off "$opt"; OFF_COUNT=$((OFF_COUNT+1)); done; }

# --- 1. DVB / tuner / CAM（4Pro 无 tuner，蓝光播放不需要 DVB）---
off CONFIG_DVB_CORE CONFIG_DVB_NET CONFIG_DVB_USB CONFIG_DVB_STREAMING \
    CONFIG_DVB_DYNAMIC_MINORS CONFIG_DVB_MMAP \
    CONFIG_MEDIA_DIGITAL_TV_SUPPORT CONFIG_MEDIA_ANALOG_TV_SUPPORT \
    CONFIG_MEDIA_CONTROLLER_DVB CONFIG_TTPCI_EEPROM CONFIG_VIDEO_TUNER \
    CONFIG_DVB_CI CONFIG_DVB_CI_PCCARD

# --- 2. 摄像头 / USB 视频采集（蓝光机无摄像头）---
off CONFIG_MEDIA_CAMERA_SUPPORT CONFIG_USB_VIDEO_CLASS \
    CONFIG_USB_VIDEO_CLASS_INPUT_EVDEV CONFIG_VIDEO_PVRUSB2 \
    CONFIG_VIDEO_HDPVR CONFIG_VIDEO_USBVISION

# --- 3. 第三方 WiFi 全家桶（4Pro 仅 Broadcom PCIe，关闭 ATH/RTL/MT76）---
off CONFIG_ATH9K CONFIG_ATH9K_HW CONFIG_ATH9K_COMMON CONFIG_ATH9K_PCI \
    CONFIG_ATH9K_HTC CONFIG_ATH9K_HWRNG CONFIG_ATH10K CONFIG_ATH10K_SDIO \
    CONFIG_ATH10K_USB CONFIG_RTL8187 CONFIG_RTL_CARDS CONFIG_RTL8192CE \
    CONFIG_RTL8192SE CONFIG_RTL8192DE CONFIG_RTL8723AE CONFIG_RTL8723BE \
    CONFIG_RTL8188EE CONFIG_RTL8192EE CONFIG_RTL8821AE CONFIG_RTL8192CU \
    CONFIG_RTLWIFI CONFIG_RTLWIFI_PCI CONFIG_RTLWIFI_USB CONFIG_RTL8XXXU \
    CONFIG_RTL8XXXU_UNTESTED CONFIG_MT7601U CONFIG_MT76_CORE CONFIG_MT76_USB \
    CONFIG_MT76x02_LIB CONFIG_MT76x02_USB CONFIG_MT76x0_COMMON CONFIG_MT76x0U \
    CONFIG_MT76x2_COMMON CONFIG_MT76x2U CONFIG_USB_ZD1201 CONFIG_USB_NET_RNDIS_WLAN

# --- 4. 多余蓝牙协议栈（保留 BT 核心 + BT_RTL + BT_HCIBTUSB）---
off CONFIG_BT_HCIUART CONFIG_BT_HCIUART_SERDEV CONFIG_BT_BCM \
    CONFIG_BT_QCA CONFIG_BT_INTEL CONFIG_BT_MRVL CONFIG_BT_MRVL_SDIO \
    CONFIG_BT_HCIBCM203X CONFIG_BT_HCIBPA10X CONFIG_BT_HCIBFUSB \
    CONFIG_BT_HCIVHCI

# --- 5. 无用的 USB 外设 / 输入（蓝光机遥控器走红外/蓝牙，不用串口/手柄/触摸）---
off CONFIG_USB_SERIAL CONFIG_SND_USB_AUDIO CONFIG_INPUT_JOYSTICK \
    CONFIG_INPUT_TOUCHSCREEN

# --- 6. 4Pro 必需：打开 Broadcom PCIe WiFi 支持（原厂 dhdpci = pci 14e4）---
#     CoreELEC 用开源 brcmfmac 驱动，必须启用 PCIE 分支才能认 PCIe 网卡
setopt_on CONFIG_BRCMFMAC_PCIE

echo "[aurora-slim] 已关闭 ${OFF_COUNT} 个无用驱动 config；已开启 BRCMFMAC_PCIE"
CFGEOF
chmod +x "$PKG_BUILD/.aurora_slim_config.sh"
log "驱动精简配置脚本已生成: .aurora_slim_config.sh (对照腾讯 modules.load 精确白名单)"

log "精简完成，日志: $LOG"
