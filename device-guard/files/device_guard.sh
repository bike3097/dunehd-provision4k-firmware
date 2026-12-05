#!/bin/sh
# ============================================================
# Aurora4Pro 设备绑定门禁 — 核心校验逻辑（L2 initramfs / L4 autostart 共用）
# 设计：单一可信来源，四层共用同一 allowlist 与比对逻辑
#
# 用法:
#   sh device_guard.sh <allowlist路径>        # 校验，成功 exit 0，失败 exit 1
#   sh device_guard.sh <allowlist路径> --verbose  # 输出详细日志
#
# 可信根：eMMC manfid/name（出厂固化，不可覆盖）+ Broadcom PCIe VID:DID（硬件枚举）
# 不使用 DTB model 作为唯一依据（可被 dtb.img 覆盖）
#
# 注意：本脚本实现型号级绑定（默认）。个体级（eMMC CID/eFuse/MAC）需实机
#       采集后扩展 check_unit_scope() 函数，架构不变。
# ============================================================

ALLOWLIST="${1:-/etc/device-guard/allowlist.json}"
VERBOSE="${2:-}"
LOG_TAG="device-guard"

dg_log() {
  [ "$VERBOSE" = "--verbose" ] && echo "[$LOG_TAG] $*" >&2
  logger -t "$LOG_TAG" "$*" 2>/dev/null || :
}

read_safe() {
  [ -r "$1" ] && head -n1 "$1" | tr -d '\0\r\n' || echo "UNREADABLE"
}

# 未采集占位判定：allowlist 里的 TODO 模板值/UNREADABLE/UNSET/空 均视为"开发态未采集"，
# 必须跳过比对，否则 TODO 字符串会被当成期望值与真实硬件值比对，导致目标机也被误锁死。
is_unset() {
  case "$1" in
    ""|UNREADABLE|UNSET|TODO|"TODO:"*) return 0 ;;
    *) return 1 ;;
  esac
}

# 从 allowlist JSON 提取某字段的值（简化解析：grep + sed，不依赖 jq）
# 注意：allowlist 是编译进只读启动链的简单 JSON，格式可控
json_get() {
  local key="$1"
  sed -n "s/.*\"${key}\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" "$ALLOWLIST" | head -n1
}

# 从 allowlist 提取 binding_scope
json_get_scope() {
  sed -n "s/.*\"binding_scope\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" "$ALLOWLIST" | head -n1
}

dg_fail() {
  dg_log "校验失败: $1 — 设备未授权，阻断启动（非 A4111）"
  return 1
}

# ---------- 型号级校验（默认）----------
check_model_scope() {
  # eMMC 厂商 ID（可信根：出厂固化）
  local expect_manfid actual_manfid
  expect_manfid=$(json_get emmc_manfid)
  actual_manfid=$(read_safe /sys/block/mmcblk0/device/manfid)
  dg_log "eMMC manfid: expect=${expect_manfid} actual=${actual_manfid}"
  if is_unset "$expect_manfid"; then
    dg_log "allowlist eMMC manfid 未采集（TODO 占位），跳过（开发态）"
  elif [ "$actual_manfid" != "$expect_manfid" ]; then
    dg_fail "eMMC manfid 不匹配"; return 1
  fi

  # eMMC 型号名（可信根）
  local expect_name actual_name
  expect_name=$(json_get emmc_name)
  actual_name=$(read_safe /sys/block/mmcblk0/device/name)
  dg_log "eMMC name: expect=${expect_name} actual=${actual_name}"
  if is_unset "$expect_name"; then
    dg_log "allowlist eMMC name 未采集（TODO 占位），跳过（开发态）"
  elif [ "$actual_name" != "$expect_name" ]; then
    dg_fail "eMMC name 不匹配"; return 1
  fi

  # Broadcom PCIe WiFi VID:DID（硬件枚举，其他盒子是 SDIO RTL，物理不同）
  local expect_pcie actual_pcie
  expect_pcie=$(json_get pcie_bcm_vid_did)
  actual_pcie=$(lspci -nn 2>/dev/null | grep -i '14e4' | grep -oE '[0-9a-fA-F]{4}:[0-9a-fA-F]{4}' | head -n1)
  dg_log "PCIe BCM VID:DID: expect=${expect_pcie} actual=${actual_pcie}"
  if is_unset "$expect_pcie"; then
    dg_log "allowlist PCIe VID:DID 未采集（TODO 占位），跳过（开发态）"
  elif [ "$actual_pcie" != "$expect_pcie" ]; then
    dg_fail "PCIe WiFi 不匹配（非 BCM43752）"; return 1
  fi

  return 0
}

# ---------- 个体级校验（预留，需实机采集后启用）----------
check_unit_scope() {
  dg_log "个体级绑定未启用（当前为型号级），跳过"
  return 0
  # TODO(实机): 扩展 eMMC CID SHA256 / eFuse Chip ID / MAC SHA256 比对
  # 示例（需用 sha256sum，initramfs 里可能需 busybox 支持）:
  #   local cid_sha actual_sha
  #   cid_sha=$(json_get emmc_cid_sha256)
  #   actual_sha=$(cat /sys/block/mmcblk0/device/cid | tr -d '\r\n' | sha256sum | cut -d' ' -f1)
  #   [ "$actual_sha" = "$cid_sha" ] || dg_fail "eMMC CID 不匹配"
}

# ---------- 主流程 ----------
main() {
  if [ ! -f "$ALLOWLIST" ]; then
    dg_log "警告: allowlist 不存在 ($ALLOWLIST)，开发态放行"
    return 0
  fi

  local scope
  scope=$(json_get_scope)
  dg_log "绑定粒度: ${scope:-model}"

  check_model_scope || return 1
  [ "$scope" = "unit" ] && { check_unit_scope || return 1; }

  dg_log "校验通过: 设备为授权的腾讯极光4 Pro (A4111)"
  return 0
}

main "$@"
