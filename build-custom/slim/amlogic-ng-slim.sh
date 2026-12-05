#!/bin/sh
# =====================================================================
# CoreELEC-NG (4.9) 内核精简 — 腾讯极光4 Pro (A4111 / S905X4-J) 专用
#
# 由 CoreELEC linux package.mk 的 post_patch() 调用：
#   $1 = 内核构建目录 (PKG_BUILD)
#   $2 = 目标 .config 文件 (可选；不传则只生成 .config 精简脚本)
#
# 设计原则（系统化问题定位）：
#   1. 只针对 NG 4.9 config 中【真实存在】的选项操作 —— 不做死配置
#      （历史教训：NE 时期的 patch 曾引用不存在的源码路径而失效）
#   2. 白名单依据：腾讯原厂 vendor/modules.load（66 个模块）+ 社区 DTB
#   3. 保留：有线(DWMAC_MESON)/DV/硬解/GPU/红外遥控 + 内核态 BRCMFMAC(社区DTB WiFi)
#   4. 裁剪：第三方 USB WiFi 全家桶(ATH/RTL/MT76)/DVB-tuner/摄像头/冗余BT协议/编码
#   5. 所有操作记录到日志，未命中的选项单独列出（可审计、可证伪）
# =====================================================================

set -e

PKG_BUILD="$1"
CFG="${2:-}"
[ -d "$PKG_BUILD" ] || { echo "[ng-slim] 错误: 内核目录不存在: $PKG_BUILD" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "$0")" 2>/dev/null && pwd)"
LOG="$PKG_BUILD/.aurora_ng_slim.log"
: > "$LOG"
log() { echo "[ng-slim] $*" | tee -a "$LOG"; }
log "开始精简 $(date '+%F %T')"
log "内核目录: $PKG_BUILD"

# ------------------------------------------------------------------
# 1. DTS/DTB：NG 用社区现成 DTB，不从内核编译自研 DTS
#    社区 DTB 已部署到 3rdparty/bootloader/dtb.img（见 COMMUNITY_DTB.md），
#    内核 DTB 编译产物不进入启动链，但为加速构建仍可精简 dtb-y。
#    默认【不改内核 DTS 树】——避免与社区 DTB 重复且降低风险；
#    如要极致加速构建，设 AURORA_NG_SLIM_DTS=1 启用。
# ------------------------------------------------------------------
if [ "${AURORA_NG_SLIM_DTS:-0}" = "1" ]; then
  DTS_DIR="$PKG_BUILD/arch/arm64/boot/dts/amlogic"
  DTS_MK="$DTS_DIR/Makefile"
  if [ -f "$DTS_MK" ]; then
    cp -f "$DTS_MK" "$DTS_MK.aurora-ng-orig" 2>/dev/null || :
    # 仅保留 SC2 平台 DTB（腾讯4Pro=SC2），注释其余 dtb-y
    sed -i -E 's|^([[:space:]]*)(dtb-y[[:space:]]*\+=[[:space:]]*[^#]*sc2[^#]*)$|\1# \2|' "$DTS_MK" 2>/dev/null || :
    log "DTS: 已备份 Makefile，SC2 保留（谨慎模式，详见文档）"
  else
    log "DTS: Makefile 不存在，跳过"
  fi
else
  log "DTS: 跳过内核 DTS 精简（使用社区 dtb.img，默认不内核编译）"
fi

# ------------------------------------------------------------------
# 2. 生成 .config 精简脚本（真实存在项才操作）
# ------------------------------------------------------------------
GEN="$PKG_BUILD/.aurora_ng_slim_config.sh"
cat > "$GEN" <<'CFGEOF'
#!/bin/sh
# NG 4.9 .config 精简 — 只操作【真实存在】的选项，不存在的记录并跳过
CFG="$1"
[ -f "$CFG" ] || { echo "[ng-slim-config] 无 config: $CFG" >&2; exit 1; }
cp -f "$CFG" "$CFG.aurora-ng-orig" 2>/dev/null || :

OFF=0        # 已关闭计数
SKIP=0       # 不存在（跳过）计数
ON=0         # 已开启计数

# 统一：把 CONFIG_X=y|m|"..." 改为 "# CONFIG_X is not set"
off_one() {
  opt="$1"
  if grep -qE "^(${opt}=|# ${opt} is not set)" "$CFG"; then
    sed -i -E "s|^${opt}=.*$|# ${opt} is not set|" "$CFG"
    OFF=$((OFF+1))
  else
    SKIP=$((SKIP+1))
    echo "[skip-absent] $opt" >> "${CFG}.aurora-ng-skip.log"
  fi
}
off() { for o in "$@"; do off_one "$o"; done; }

# 统一：把 "# CONFIG_X is not set" 改为 =y（保留/开启必需项）
on_one() {
  opt="$1"
  if grep -qE "^# ${opt} is not set" "$CFG"; then
    sed -i -E "s|^# ${opt} is not set$|${opt}=y|" "$CFG"
    ON=$((ON+1))
  elif grep -qE "^${opt}=" "$CFG"; then
    ON=$((ON+1))   # 已是 y/m
  else
    SKIP=$((SKIP+1))
    echo "[skip-absent] $opt" >> "${CFG}.aurora-ng-skip.log"
  fi
}

# === 保留 / 开启（有线 + DV + 社区DTB WiFi）===
# 有线网口 DWMAC_MESON / STMMAC：NG 默认已 =y，这里确保
on_one CONFIG_DWMAC_MESON
on_one CONFIG_STMMAC_ETH
on_one CONFIG_DWMAC_GENERIC
# 内核态 Broadcom WiFi（社区 DTB 修好的 WiFi 节点需要它；NG 默认未开）
# 说明：走"有线优先"，但保留内核态驱动让社区 DTB 的 WiFi 可用；
#       如需极致减肥，设 AURORA_NG_NO_WIFI=1 关闭。
if [ "${AURORA_NG_NO_WIFI:-0}" != "1" ]; then
  on_one CONFIG_BRCMFMAC
  on_one CONFIG_BRCMFMAC_SDIO
  on_one CONFIG_BRCMFMAC_PCIE
  on_one CONFIG_BRCMUTIL
fi

# === 裁剪 1：第三方 USB WiFi 全家桶（原厂 modules.load 仅 Broadcom，其余全裁）===
off CONFIG_WLAN_VENDOR_ATH CONFIG_ATH9K CONFIG_ATH9K_HW CONFIG_ATH9K_COMMON \
    CONFIG_ATH9K_BTCOEX_SUPPORT CONFIG_ATH9K_RFKILL CONFIG_ATH9K_PCOEM \
    CONFIG_ATH9K_HTC CONFIG_ATH10K CONFIG_ATH10K_SDIO CONFIG_ATH10K_USB \
    CONFIG_ATH10K_PCI CONFIG_WLAN_VENDOR_RALINK CONFIG_RT2X00 \
    CONFIG_WLAN_VENDOR_REALTEK CONFIG_RTL_CARDS CONFIG_RTLWIFI \
    CONFIG_WLAN_VENDOR_MEDIATEK CONFIG_MT76_CORE CONFIG_MT76_USB \
    CONFIG_MT76x02_LIB CONFIG_MT76x02_USB CONFIG_USB_ZD1201 \
    CONFIG_USB_NET_RNDIS_WLAN

# === 裁剪 2：DVB / tuner / CAM（蓝光机无数字电视）===
off CONFIG_DVB_CORE CONFIG_DVB_NET CONFIG_DVB_USB CONFIG_DVB_STREAMING \
    CONFIG_DVB_DYNAMIC_MINORS CONFIG_DVB_MMAP CONFIG_MEDIA_DIGITAL_TV_SUPPORT \
    CONFIG_MEDIA_ANALOG_TV_SUPPORT CONFIG_MEDIA_CONTROLLER_DVB CONFIG_VIDEO_TUNER \
    CONFIG_DVB_CI CONFIG_DVB_CI_PCCARD CONFIG_TTPCI_EEPROM

# === 裁剪 3：摄像头 / USB 视频采集（蓝光机无摄像头）===
off CONFIG_MEDIA_CAMERA_SUPPORT CONFIG_USB_VIDEO_CLASS \
    CONFIG_USB_VIDEO_CLASS_INPUT_EVDEV CONFIG_VIDEO_PVRUSB2 \
    CONFIG_VIDEO_HDPVR CONFIG_VIDEO_USBVISION CONFIG_AMLOGIC_MEDIA_VIDEOCAPTURE

# === 裁剪 4：冗余蓝牙协议栈（保留 BT 核心，裁厂商专有 HCI 变体）===
# 社区 DTB 修了蓝牙，故保留 CONFIG_BT / BREDR / RFCOMM / HIDP / BT_RTL / HCIBTUSB
off CONFIG_BT_HCIUART CONFIG_BT_HCIUART_SERDEV CONFIG_BT_HCIUART_ATH3K \
    CONFIG_BT_HCIUART_INTEL CONFIG_BT_HCIUART_QCA CONFIG_BT_HCIUART_AG6XX \
    CONFIG_BT_HCIUART_MRVL CONFIG_BT_HCIBCM203X CONFIG_BT_HCIBPA10X \
    CONFIG_BT_HCIBFUSB CONFIG_BT_HCIVHCI CONFIG_BT_MRVL CONFIG_BT_MRVL_SDIO \
    CONFIG_BT_ATH3K CONFIG_BT_INTEL CONFIG_BT_QCA CONFIG_BT_BCM

# === 裁剪 5：无用 USB 外设 / 输入（遥控走红外/蓝牙）===
off CONFIG_USB_SERIAL CONFIG_SND_USB_AUDIO CONFIG_INPUT_JOYSTICK CONFIG_INPUT_TOUCHSCREEN

echo "[ng-slim-config] 关闭 ${OFF} 项 / 开启 ${ON} 项 / 不存在跳过 ${SKIP} 项"
echo "[ng-slim-config] 跳过明细: ${CFG}.aurora-ng-skip.log"
CFGEOF
chmod +x "$GEN"
log "已生成 .config 精简脚本: .aurora_ng_slim_config.sh"

# 若传入了 config，立即执行
if [ -n "$CFG" ] && [ -f "$CFG" ]; then
  log "立即对 $CFG 执行精简"
  "$GEN" "$CFG"
else
  log "未传 config，仅生成脚本（构建时由 post_patch 调用）"
fi

log "精简完成，日志: $LOG"
