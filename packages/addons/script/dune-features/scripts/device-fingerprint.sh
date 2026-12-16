#!/bin/sh
# ============================================================
# 设备指纹采集工具（腾讯极光4 Pro / Amlogic S905X4-J / CoreELEC）
# 目标：读取硬件唯一标识，生成规范化 JSON 与稳定 SHA256 指纹，
#       供 device-guard 设备绑定、设置插件"设备信息"页、后续遥控器 app 读取。
#
# 用法:
#   sh device-fingerprint.sh --json        # 输出完整指纹 JSON（默认）
#   sh device-fingerprint.sh --id          # 只输出 SHA256 指纹（16/64 位）
#   sh device-fingerprint.sh --probe       # 逐字段探测，人类可读
#   sh device-fingerprint.sh --short       # 只输出前16位短指纹
#
# 测试: 用 SYSROOT 覆盖读取根便于 mock（与 vs10-engine.sh 同范式）
#   SYSROOT=/tmp/fp-mock sh device-fingerprint.sh --json
#
# 字段来源（按稳定性排序，全部只读）：
#   soc_serial   /sys/bus/platform/devices/secure-monitor/serial  或 /proc/cpuinfo Serial
#   efuse_mac    /sys/bus/nvmem/devices/efuse0/nvmem (Amlogic efuse)
#   eth_mac      /sys/class/net/eth0/address
#   bt_mac       /sys/class/bluetooth 下第一个 hci 地址
#   emmc_cid     /sys/class/mmc_host/emmc/.../cid 或 /sys/block/mmcblk0/device/cid
#   board_model  设备树 compatible（/proc/device-tree/compatible）
# 指纹 = SHA256(按固定顺序拼接的非空字段)，字段全空时返回 0000...（不可绑定）
# ============================================================

SYSROOT="${SYSROOT:-}"
# 无效/不可绑定指纹哨兵（device-guard.sh 里须保持同一常量）
INVALID_ID="0000000000000000000000000000000000000000000000000000000000000000"

log() { echo "[fp] $*"; }

read_node() {
  # 读单个节点首行，去空白/控制符；不可读返回空
  [ -r "$1" ] && head -n1 "$1" 2>/dev/null | tr -d '\0\r\n\t ' || echo ""
}

first_existing() {
  # 依次尝试多个候选路径，返回第一个非空内容
  for p in "$@"; do
    v=$(read_node "${SYSROOT}${p}")
    [ -n "$v" ] && { echo "$v"; return 0; }
  done
  echo ""
}

# ---------- 各字段探测 ----------
get_soc_serial() {
  # 先查 secure-monitor serial 节点；/proc/cpuinfo 含大量其它行，
  # 不能塞进 first_existing（否则会先输出 "processor : 0"）。
  s=$(first_existing \
    /sys/bus/platform/devices/secure-monitor/serial \
    /sys/bus/platform/devices/firmware:secure-monitor/serial)
  [ -n "$s" ] && { echo "$s"; return 0; }
  # 退回 /proc/cpuinfo 的 Serial 行
  if [ -r "${SYSROOT}/proc/cpuinfo" ]; then
    s=$(awk '/^Serial/ {print $3; exit}' "${SYSROOT}/proc/cpuinfo" 2>/dev/null)
    [ -n "$s" ] && { echo "$s"; return 0; }
  fi
  echo ""
}

get_efuse_mac() {
  # nvmem 是二进制，不能用 read_node 取首行；逐候选路径检查可读性后用 od 读。
  for p in /sys/bus/nvmem/devices/efuse0/nvmem /sys/devices/platform/efuse/efuse0/nvmem; do
    if [ -r "${SYSROOT}${p}" ]; then
      od -x -A n -j 0x34 -N 6 "${SYSROOT}${p}" 2>/dev/null | tr -d ' \n' | cut -c1-12
      return 0
    fi
  done
  echo ""
}

get_eth_mac() {
  first_existing /sys/class/net/eth0/address
}

get_bt_mac() {
  d="${SYSROOT}/sys/class/bluetooth"
  [ -d "$d" ] || { echo ""; return 0; }
  for h in "$d"/hci*; do
    if [ -r "$h/address" ]; then
      a=$(read_node "$h/address")
      [ -n "$a" ] && { echo "$a"; return 0; }
    fi
  done
  # 部分内核在 /sys/class/bluetooth/hci0 下无 address，退回 unregister 日志不可靠，留空
  echo ""
}

get_emmc_cid() {
  first_existing \
    /sys/class/mmc_host/emmc/emmc0/cid \
    /sys/block/mmcblk0/device/cid
}

get_board_model() {
  # device-tree compatible 可能是 NUL 分隔多值，取第一个
  if [ -r "${SYSROOT}/proc/device-tree/compatible" ]; then
    tr '\0' '\n' < "${SYSROOT}/proc/device-tree/compatible" 2>/dev/null | head -n1 | tr -d '\r\n'
  else
    echo ""
  fi
}

collect() {
  SOC=$(get_soc_serial)
  EFUSE=$(get_efuse_mac)
  ETH=$(get_eth_mac)
  BT=$(get_bt_mac)
  EMMC=$(get_emmc_cid)
  BOARD=$(get_board_model)
}

# 稳定指纹：固定字段顺序 + 明确分隔符，避免拼接歧义
fingerprint_input() {
  printf '%s' "soc_serial=${SOC}|efuse_mac=${EFUSE}|eth_mac=${ETH}|bt_mac=${BT}|emmc_cid=${EMMC}|board_model=${BOARD}"
}

compute_id() {
  inp=$(fingerprint_input)
  # 全部关键字段为空 -> 不可绑定
  case "$inp" in
    "soc_serial=|efuse_mac=|eth_mac=|bt_mac=|emmc_cid=|board_model=") echo "$INVALID_ID"; return ;;
  esac
  if command -v sha256sum >/dev/null 2>&1; then
    printf '%s' "$inp" | sha256sum | awk '{print $1}'
  elif command -v sha256 >/dev/null 2>&1; then
    printf '%s' "$inp" | sha256
  else
    echo "unavailable"
  fi
}

json_escape() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

is_bindable() {
  case "$1" in ""|"$INVALID_ID"|unavailable) return 1 ;; *) return 0 ;; esac
}

emit_json() {
  ID=$(compute_id)
  SHORT=$(printf '%s' "$ID" | cut -c1-16)
  cat <<EOF
{
  "schema": "dunehd-device-fingerprint/v1",
  "fingerprint": "${ID}",
  "short": "${SHORT}",
  "fields": {
    "soc_serial": "$(json_escape "$SOC")",
    "efuse_mac": "$(json_escape "$EFUSE")",
    "eth_mac": "$(json_escape "$ETH")",
    "bt_mac": "$(json_escape "$BT")",
    "emmc_cid": "$(json_escape "$EMMC")",
    "board_model": "$(json_escape "$BOARD")"
  },
  "bindable": $(is_bindable "$ID" && echo true || echo false)
}
EOF
}

emit_probe() {
  log "设备指纹字段探测："
  log "  soc_serial = ${SOC:-<empty>}"
  log "  efuse_mac  = ${EFUSE:-<empty>}"
  log "  eth_mac    = ${ETH:-<empty>}"
  log "  bt_mac     = ${BT:-<empty>}"
  log "  emmc_cid   = ${EMMC:-<empty>}"
  log "  board_model= ${BOARD:-<empty>}"
  ID=$(compute_id)
  log "  fingerprint= ${ID}"
  log "  short      = $(printf '%s' "$ID" | cut -c1-16)"
  log "  bindable   = $(is_bindable "$ID" && echo yes || echo no)"
}

collect

while [ $# -gt 0 ]; do
  case "$1" in
    --json)   emit_json; exit 0 ;;
    --id)     compute_id; echo; exit 0 ;;
    --short)  ID=$(compute_id); printf '%s\n' "$(printf '%s' "$ID" | cut -c1-16)"; exit 0 ;;
    --probe)  emit_probe; exit 0 ;;
    -h|--help) sed -n '2,28p' "$0"; exit 0 ;;
    *) log "未知参数: $1"; shift ;;
  esac
done

emit_json
