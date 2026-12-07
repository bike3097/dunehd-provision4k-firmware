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
#   fip_display : framebuffer 名含 fip/vfd + /sys/class/display 面板节点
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

# FIP 显示屏：framebuffer/vfd 面板节点
detect_fip() {
  if exists_any /sys/class/display/fip /sys/class/display/vfd /dev/fb1 /sys/class/vfd; then
    echo "present"
  else
    echo "not_present"
  fi
}

# 本机指示：TCA6507 LED（4Pro 有）
detect_led() {
  if exists_any /sys/class/leds/led-blue /sys/bus/i2c/devices/0-0045; then
    echo "present"
  else
    echo "not_present"
  fi
}

ESS=$(detect_ess)
FIP=$(detect_fip)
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
    "led_indicator": "${LED}"
  },
  "present": {
    "ess_dac": $(json_val "$ESS"),
    "fip_display": $(json_val "$FIP"),
    "led_indicator": $(json_val "$LED")
  },
  "note": "ESS DAC/FIP 无硬件时返回 not_present，设置插件据此隐藏不可用项；led_indicator 为 4Pro 实际的 TCA6507 蓝灯能力。"
}
EOF
}

emit_probe() {
  log "ESS DAC / FIP 硬件探测："
  log "  ess_dac       = ${ESS}"
  log "  fip_display   = ${FIP}"
  log "  led_indicator = ${LED}  (4Pro TCA6507 蓝灯)"
  if [ "$ESS" = "not_present" ] && [ "$FIP" = "not_present" ]; then
    log "结论: 本机无 ESS DAC/FIP 硬件，相关设置项应隐藏（抽象层保留供未来硬件复用）。"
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
        led_indicator) [ "$LED" = "present" ] && exit 0 || exit 1 ;;
        *) log "未知能力: $2"; exit 2 ;;
      esac
      ;;
    -h|--help) sed -n '2,26p' "$0"; exit 0 ;;
    *) log "未知参数: $1"; shift ;;
  esac
done

emit_json
