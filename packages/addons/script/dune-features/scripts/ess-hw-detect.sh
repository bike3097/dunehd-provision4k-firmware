#!/bin/sh
# ============================================================
# ESS DAC / FIP 显示屏硬件探测抽象层
# ------------------------------------------------------------
# 目的：原厂 Dune HD 有 ESS DAC（音频）与 FIP 前面板显示屏，
#       但腾讯极光4 Pro（A4111/S905X4-J）无这两类硬件。
#       本工具提供统一探测接口：有硬件返回能力，无硬件明确返回 not_present，
#       供设置插件/未来硬件复用，避免"无硬件时伪造设置项"。
#
# 探测维度：
#   ess_dac : I2C 0x48/0x50 器件 + /proc/asound 声卡名含 ESS/SABRE/ES90xx
#   fip_display : framebuffer 名含 fip/vfd + /sys/class/display 面板节点（内置 FIP 遗留探测）
#   usb_vfd : [2026-12-07 4Pro 逆向新增] USB 外接 VFD（FD650/TM1628）
#             来源：4Pro Dune 移植 APK classes.dex 实锤节点：
#               /sys/devices/platform/fd650_dev/leds/fd650_dev/write
#               /sys/class/tm1628_leds/write
#             设备：VID 0x1a86(CH340/CH341) PID 0x5512/0x5523
#             4Pro 无内置 FIP，但支持 USB 外接 VFD 模块 → 探测这些节点
#   led_indicator : TCA6507 (I2C 0x45) 蓝灯 —— 4Pro 实际的"本机指示"能力
#
# 用法:
#   sh ess-hw-detect.sh --json     # 能力 JSON（默认）
#   sh ess-hw-detect.sh --probe    # 人类可读探测
#   sh ess-hw-detect.sh --has ess_dac   # 是否具备某能力（exit 0/1）
#
# 测试: SYSROOT 覆盖 /sys /proc 根做 mock
#   SYSROOT=/tmp/ess-mock sh ess-hw-detect.sh --probe
# ============================================================

SYSROOT="${SYSROOT:-}"
log() { echo "[ess] $*"; }

exists_any() {
  for p in "$@"; do
    [ -e "${SYSROOT}${p}" ] && return 0
  done
  return 1
}

grep_any() {
  pattern="$1"; shift
  for p in "$@"; do
    [ -r "${SYSROOT}${p}" ] && grep -qi "$pattern" "${SYSROOT}${p}" 2>/dev/null && return 0
  done
  return 1
}

# ESS DAC：I2C 器件地址 0x48/0x50 + 声卡名关键字
detect_ess() {
  i2c=0
  for a in 0-0048 0-0050 1-0048 1-0050; do
    exists_any "/sys/bus/i2c/devices/${a}" && i2c=1 && break
  done
  card=0
  grep_any 'ess\|sabre\|es90' /proc/asound/cards /proc/asound/pcm 2>/dev/null && card=1
  if [ "$i2c" -eq 1 ] && [ "$card" -eq 1 ]; then
    echo "present"
  elif [ "$i2c" -eq 1 ] || [ "$card" -eq 1 ]; then
    echo "partial"
  else
    echo "not_present"
  fi
}

# FIP 显示屏：仅认真正的 FIP/VFD 面板节点或 framebuffer 名称含 fip/vfd。
# [R262] 不再用 /dev/fb1 判定：Amlogic 4.9 在 4Pro（无内置 FIP 屏）也会注册
#   /dev/fb1，导致旧探测在 4Pro 上误报 fip_display=present。
detect_fip() {
  if exists_any /sys/class/display/fip /sys/class/display/vfd /sys/class/vfd; then
    echo "present"
    return
  fi
  for _fb in "${SYSROOT}"/sys/class/graphics/fb[0-9]*; do
    [ -r "${_fb}/name" ] || continue
    grep -qi 'fip\|vfd' "${_fb}/name" 2>/dev/null && { echo "present"; return; }
  done
  echo "not_present"
}

# USB 外接 VFD：4Pro APK 实锤的 FD650/TM1628 节点（外置模块插入后才出现）
detect_usb_vfd() {
  if exists_any \
    /sys/devices/platform/fd650_dev/leds/fd650_dev/write \
    /sys/devices/platform/fd650_dev/leds/fd650_dev/led_light \
    /sys/class/tm1628_leds/write; then
    echo "present"
  else
    echo "not_present"
  fi
}

# 本机指示：TCA6507 LED（4Pro 有；R258 起驱动注册 strip-red/green/blue LED class）
# [R262] 4Pro 的 TCA6507 挂在 I2C 控制器的动态总线号上（如 1-0045，不一定是 0-0045），
#   且 LED class 名是 strip-blue/strip-red/strip-green；旧探测只认 led-blue/0-0045，
#   导致真机上明明有 TCA6507 灯条却报 led_indicator=not_present。
detect_led() {
  if exists_any /sys/class/leds/led-blue \
    /sys/class/leds/strip-blue /sys/class/leds/strip-red /sys/class/leds/strip-green; then
    echo "present"
    return
  fi
  for _i2c in "${SYSROOT}"/sys/bus/i2c/devices/*-0045; do
    [ -e "$_i2c" ] && { echo "present"; return; }
  done
  echo "not_present"
}

ESS=$(detect_ess)
FIP=$(detect_fip)
USBVFD=$(detect_usb_vfd)
LED=$(detect_led)

json_val() { [ "$1" = "present" ] && echo "true" || echo "false"; }

emit_json() {
  cat <<EOF
{
  "schema": "dunehd-ess-hw-detect/v1",
  "platform": "aurora4pro-s905x4j",
  "capabilities": {
    "ess_dac": "${ESS}",
    "fip_display": "${FIP}",
    "usb_vfd": "${USBVFD}",
    "led_indicator": "${LED}"
  },
  "present": {
    "ess_dac": $(json_val "$ESS"),
    "fip_display": $(json_val "$FIP"),
    "usb_vfd": $(json_val "$USBVFD"),
    "led_indicator": $(json_val "$LED")
  },
  "note": "ESS DAC/内置 FIP 无硬件时返回 not_present 并隐藏；fip_display 仅在真实 FIP/VFD 节点或 framebuffer 名含 fip/vfd 时为 present（R262 修复 4Pro 上 /dev/fb1 误报）；usb_vfd 为 4Pro 逆向证实的 USB 外接 VFD 能力（FD650/TM1628，插入模块后出现）；led_indicator 为 4Pro 实际 TCA6507 灯条（strip-blue/red/green 或 I2C *-0045）。"
}
EOF
}

emit_probe() {
  log "ESS DAC / 显示硬件探测："
  log "  ess_dac       = ${ESS}          (4Pro 无 ESS 芯片，恒 not_present)"
  log "  fip_display   = ${FIP}          (内置 FIP，4Pro 无)"
  log "  usb_vfd       = ${USBVFD}       (USB 外接 VFD：FD650/TM1628，4Pro 逆向证实支持)"
  log "  led_indicator = ${LED}  (4Pro TCA6507 蓝灯)"
  if [ "$LED" = "present" ]; then
    log "本机指示: TCA6507 灯条 LED 已就绪（strip-blue/red/green）"
  fi
  if [ "$ESS" = "not_present" ] && [ "$FIP" = "not_present" ] && [ "$USBVFD" = "not_present" ]; then
    log "结论: 本机无 ESS DAC/内置 FIP，未检测到 USB VFD 模块；相关设置项隐藏（未插外接模块属正常）。"
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --json)   emit_json; exit 0 ;;
    --probe)  emit_probe; exit 0 ;;
    --has)
      case "$2" in
        ess_dac)       [ "$ESS" = "present" ] && exit 0 || exit 1 ;;
        fip_display)   [ "$FIP" = "present" ] && exit 0 || exit 1 ;;
        usb_vfd)       [ "$USBVFD" = "present" ] && exit 0 || exit 1 ;;
        led_indicator) [ "$LED" = "present" ] && exit 0 || exit 1 ;;
        *) log "未知能力: $2"; exit 2 ;;
      esac
      ;;
    -h|--help) sed -n '2,26p' "$0"; exit 0 ;;
    *) log "未知参数: $1"; shift ;;
  esac
done

emit_json
