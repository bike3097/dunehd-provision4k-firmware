#!/bin/sh
# ============================================================
# device-guard 设备绑定校验（腾讯极光4 Pro / CoreELEC）
# 目标：用 device-fingerprint.sh 的指纹校验设备身份，防止固件被拷到别的机器。
#
# 设计原则（重要）：
#   * 软门禁：校验失败只写状态 + 记录日志 + 可选 Kodi 通知，绝不阻断启动/锁死设备。
#     指纹字段可能因刷机/换 eMMC 变化，硬锁会导致"进不去桌面"，故不采用。
#   * 未注册（无 allowlist）时处于"观察模式"，不告警，等待 --enroll。
#   * 全部只读硬件 + 本地状态文件，无网络、无外部依赖。
#
# 用法:
#   sh device-guard.sh --enroll          # 注册当前设备指纹到 allowlist
#   sh device-guard.sh --check           # 校验当前指纹（服务调用）
#   sh device-guard.sh --status          # 打印当前状态
#   sh device-guard.sh --reset           # 清除 allowlist（重新注册）
# 测试: SYSROOT 覆盖读写根 + FINGERPRINT_BIN 覆盖指纹工具路径
#   SYSROOT=/tmp/guard-mock sh device-guard.sh --enroll
#
# 状态文件（均在 /flash 持久化分区，掉电不丢）：
#   /flash/device-guard/allowlist.json   已注册指纹白名单
#   /flash/device-guard.status           最近一次校验状态（文本，Kodi 可读）
# ============================================================

SYSROOT="${SYSROOT:-}"
GUARD_DIR="${SYSROOT}/flash/device-guard"
ALLOWLIST="${GUARD_DIR}/allowlist.json"
STATUS="${SYSROOT}/flash/device-guard.status"
FP_BIN="${FINGERPRINT_BIN:-$(dirname "$0")/device-fingerprint.sh}"

log() { echo "[guard] $*"; }

# 调用指纹工具取 id（透传 SYSROOT 给子进程）
get_id() {
  if [ ! -r "$FP_BIN" ]; then
    echo ""
    return
  fi
  SYSROOT="${SYSROOT}" sh "$FP_BIN" --id 2>/dev/null | tr -d '\r\n'
}

write_status() {
  # $1=状态 $2=描述
  mkdir -p "${SYSROOT}/flash" 2>/dev/null
  printf '%s|%s|%s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" "$2" > "$STATUS" 2>/dev/null
  log "状态: $1 - $2"
}

do_enroll() {
  ID=$(get_id)
  [ -z "$ID" ] || [ "$ID" = "0000000000000000000000000000000000000000000000000000000000000000" ] && {
    log "错误: 无法采集有效指纹，注册中止"; return 1;
  }
  mkdir -p "$GUARD_DIR" 2>/dev/null
  cat > "$ALLOWLIST" <<EOF
{
  "schema": "dunehd-device-guard-allowlist/v1",
  "enrolled_at": "$(date '+%Y-%m-%dT%H:%M:%S%z')",
  "fingerprints": ["${ID}"]
}
EOF
  log "已注册设备指纹: ${ID}"
  python3 -m json.tool "$ALLOWLIST" >/dev/null 2>&1 && log "allowlist JSON 合法" || log "警告: 无 python3，跳过 JSON 校验"
  write_status ENROLLED "$ID"
  return 0
}

do_check() {
  # 未注册 -> 观察模式，不告警
  if [ ! -s "$ALLOWLIST" ]; then
    write_status OBSERVE "no allowlist, enrollment pending"
    return 0
  fi
  ID=$(get_id)
  [ -z "$ID" ] && { write_status ERROR "fingerprint unavailable"; return 0; }
  # 从 allowlist 提取指纹（不依赖 python，兼容 grep/cut）
  if grep -q "\"${ID}\"" "$ALLOWLIST" 2>/dev/null; then
    write_status OK "$ID"
  else
    # 软门禁：只记录，不阻断
    write_status MISMATCH "current=${ID} not in allowlist (soft, no lock)"
    log "警告: 指纹不匹配（软门禁，不阻断启动）"
  fi
  return 0
}

do_status() {
  if [ -r "$STATUS" ]; then
    cat "$STATUS"
  else
    echo "NOT_INITIALIZED|no status file yet"
  fi
}

do_reset() {
  rm -f "$ALLOWLIST" "$STATUS" 2>/dev/null
  log "已清除 allowlist 与状态（设备回到观察模式）"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --enroll) do_enroll; exit $? ;;
    --check)  do_check;  exit $? ;;
    --status) do_status; exit 0 ;;
    --reset)  do_reset;  exit 0 ;;
    -h|--help) sed -n '2,30p' "$0"; exit 0 ;;
    *) log "未知参数: $1"; shift ;;
  esac
done

# 默认：校验
do_check
