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
#   sh device-guard.sh --enroll          # 注册当前设备指纹到 allowlist（已注册则幂等）
#   sh device-guard.sh --enrolled        # 当前设备是否已注册（exit 0=已注册 1=未注册）
#   sh device-guard.sh --check           # 校验当前指纹（服务调用）
#   sh device-guard.sh --status          # 打印当前状态
#   sh device-guard.sh --reset           # 清除 allowlist（重新注册）
# 测试: SYSROOT 覆盖读写根 + FINGERPRINT_BIN 覆盖指纹工具路径
#   SYSROOT=/tmp/guard-mock sh device-guard.sh --enroll
#
# 状态文件（均在 /flash 持久化分区，掉电不丢）：
#   /flash/device-guard/allowlist.json   已注册指纹白名单
#   /flash/device-guard.status           最近一次校验状态（文本，Kodi 可读）
#   /flash/device-guard.model            最近一次机型白名单校验（[R51] dtb model 软门禁）
#
# [R51/beta11] 机型门禁（dtb model 白名单，软告警不阻断）：
#   校验 /proc/device-tree/model 是否为 Target 4Pro 机型。真机实测值为
#   "Tencent Aurora Box 4pro (CoreELEC NG)"。匹配关键字即 OK；不匹配只写
#   model 状态 + 日志（MISMATCH），绝不锁机/阻断启动——与指纹软门禁同原则。
# ============================================================

SYSROOT="${SYSROOT:-}"
GUARD_DIR="${SYSROOT}/flash/device-guard"
ALLOWLIST="${GUARD_DIR}/allowlist.json"
STATUS="${SYSROOT}/flash/device-guard.status"
MODEL_STATUS="${SYSROOT}/flash/device-guard.model"
FP_BIN="${FINGERPRINT_BIN:-$(dirname "$0")/device-fingerprint.sh}"
# 与 device-fingerprint.sh 的 INVALID_ID 保持一致
INVALID_ID="0000000000000000000000000000000000000000000000000000000000000000"

# [R51] 机型白名单关键字（大小写不敏感）。真机 dtb model = "Tencent Aurora Box 4pro (CoreELEC NG)"。
# 也接受 Pro Vision 4K / S905X4-J 等别名，避免不同 dtb 文案误报。
MODEL_ALLOW="Tencent Aurora Box 4pro|Pro Vision 4K|S905X4-J|Aurora 4 Pro"

log() { echo "[guard] $*"; }

# 调用指纹工具取 id（透传 SYSROOT 给子进程）
get_id() {
  if [ ! -r "$FP_BIN" ]; then
    echo ""
    return
  fi
  SYSROOT="${SYSROOT}" sh "$FP_BIN" --id 2>/dev/null | tr -d '\r\n'
}

# 当前设备指纹是否已经在 allowlist 中（指纹变化/allowlist 损坏都不算已注册）
is_enrolled() {
  [ -s "$ALLOWLIST" ] || return 1
  ID=$(get_id)
  [ -n "$ID" ] && [ "$ID" != "$INVALID_ID" ] && [ "$ID" != "unavailable" ] || return 1
  grep -qF "\"${ID}\"" "$ALLOWLIST" 2>/dev/null
}

# [R212] /flash 在启动早期由 init 以 ro 挂载，device-guard 又排在 boot-trace 前。
#   直接重定向到 /flash 会在 journalctl 留下 "Read-only file system" 噪声，且
#   status/model 文件实际没写出来。优先写 /flash（持久化）；不可写时退化到
#   /run（本次启动可读，重启即失，仅诊断用），不再向 stderr 打错误。
FALLBACK_DIR="${SYSROOT}/run"
STATUS_FALLBACK="${FALLBACK_DIR}/device-guard.status"
MODEL_FALLBACK="${FALLBACK_DIR}/device-guard.model"

write_status() {
  # $1=状态 $2=描述
  _line="$(printf '%s|%s|%s' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" "$2")"
  if mkdir -p "${SYSROOT}/flash" 2>/dev/null && ( : >> "$STATUS" ) 2>/dev/null; then
    printf '%s\n' "$_line" > "$STATUS" 2>/dev/null || true
  else
    mkdir -p "$FALLBACK_DIR" 2>/dev/null || true
    printf '%s\n' "$_line" > "$STATUS_FALLBACK" 2>/dev/null || true
  fi
  log "状态: $1 - $2"
}

# [R216] /flash 运行时通常为 ro（boot-trace 只在取证窗口临时 remount rw）。
#   --enroll/--reset 需要持久写 /flash/device-guard/allowlist.json，必须在真实系统
#   （SYSROOT 为空）临时 remount rw，写完后立即恢复 ro；SYSROOT mock 模式绝不调用 mount。
FLASH_REMOUNTED=0
flash_is_ro() {
  awk '$2 == "/flash" {
    n = split($4, a, ",")
    for (i = 1; i <= n; i++) if (a[i] == "ro") { found = 1 }
  } END { exit(found ? 0 : 1) }' /proc/mounts 2>/dev/null
}
flash_begin_rw() {
  [ -n "$SYSROOT" ] && return 0
  flash_is_ro || return 0
  if mount -o remount,rw /flash 2>/dev/null; then
    FLASH_REMOUNTED=1
    return 0
  fi
  log "错误: /flash 为只读且重新挂载为可写失败，无法写入 allowlist"
  return 1
}
flash_end_rw() {
  if [ "$FLASH_REMOUNTED" = "1" ]; then
    sync 2>/dev/null || true
    if ! mount -o remount,ro /flash 2>/dev/null; then
      log "警告: 写入完成但恢复 /flash 只读失败"
    fi
  fi
  FLASH_REMOUNTED=0
}

do_enroll() {
  ID=$(get_id)
  if [ -z "$ID" ] || [ "$ID" = "$INVALID_ID" ] || [ "$ID" = "unavailable" ]; then
    log "错误: 无法采集有效指纹，注册中止"; return 1
  fi
  if is_enrolled; then
    log "设备已注册，无需重复注册: ${ID}"
    write_status ENROLLED "$ID"
    return 0
  fi
  flash_begin_rw || return 1
  mkdir -p "$GUARD_DIR" 2>/dev/null
  _tmp="${ALLOWLIST}.tmp.$$"
  if ! cat > "$_tmp" <<EOF
{
  "schema": "dunehd-device-guard-allowlist/v1",
  "enrolled_at": "$(date '+%Y-%m-%dT%H:%M:%S%z')",
  "fingerprints": ["${ID}"]
}
EOF
  then
    rm -f "$_tmp" 2>/dev/null
    flash_end_rw
    log "错误: 写入 allowlist 失败: $ALLOWLIST"
    return 1
  fi
  sync 2>/dev/null || true
  if ! mv -f "$_tmp" "$ALLOWLIST" 2>/dev/null; then
    rm -f "$_tmp" 2>/dev/null
    flash_end_rw
    log "错误: 写入 allowlist 失败: $ALLOWLIST"
    return 1
  fi
  sync 2>/dev/null || true
  log "已注册设备指纹: ${ID}"
  if python3 -m json.tool "$ALLOWLIST" >/dev/null 2>&1; then
    log "allowlist JSON 合法"
  else
    log "警告: 无 python3 或 JSON 非法，跳过 JSON 校验"
  fi
  write_status ENROLLED "$ID"
  flash_end_rw
  return 0
}

# [R51] 机型白名单校验（软门禁：只记录，不阻断）
get_model() {
  m=$(tr -d '\000\r\n' < "${SYSROOT}/proc/device-tree/model" 2>/dev/null) || m=""
  [ -n "$m" ] || m=$(tr '\0' '\n' < "${SYSROOT}/proc/device-tree/compatible" 2>/dev/null | head -n1 | tr -d '\r\n') || m=""
  printf '%s' "$m"
}

write_model_status() {
  _line="$(printf '%s|%s|%s' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" "$2")"
  if mkdir -p "${SYSROOT}/flash" 2>/dev/null && ( : >> "$MODEL_STATUS" ) 2>/dev/null; then
    printf '%s\n' "$_line" > "$MODEL_STATUS" 2>/dev/null || true
  else
    mkdir -p "$FALLBACK_DIR" 2>/dev/null || true
    printf '%s\n' "$_line" > "$MODEL_FALLBACK" 2>/dev/null || true
  fi
}

check_model() {
  MODEL=$(get_model)
  if [ -z "$MODEL" ]; then
    write_model_status UNKNOWN "dtb model unavailable"
    log "机型门禁: 读不到 dtb model（观察，不阻断）"
    return 0
  fi
  # grep -iE 匹配白名单任一关键字
  if printf '%s' "$MODEL" | grep -qiE "$MODEL_ALLOW"; then
    write_model_status OK "$MODEL"
    log "机型门禁: OK ($MODEL)"
  else
    write_model_status MISMATCH "$MODEL not in [${MODEL_ALLOW}] (soft, no lock)"
    log "警告: 机型不匹配 ($MODEL)，软门禁不阻断启动"
  fi
  return 0
}

do_check() {
  check_model  # [R51] 机型白名单软校验（在指纹校验前，独立记录）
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
  elif [ -r "$STATUS_FALLBACK" ]; then
    cat "$STATUS_FALLBACK"
  else
    echo "NOT_INITIALIZED|no status file yet"
  fi
  # [R51] 机型门禁状态单独一行，便于 Kodi/自检读取
  if [ -r "$MODEL_STATUS" ]; then
    echo "MODEL=$(cat "$MODEL_STATUS")"
  elif [ -r "$MODEL_FALLBACK" ]; then
    echo "MODEL=$(cat "$MODEL_FALLBACK")"
  else
    echo "MODEL=NOT_CHECKED"
  fi
  if is_enrolled; then
    echo "ENROLLED=yes ID=$(get_id | cut -c1-16)"
  else
    echo "ENROLLED=no"
  fi
}

do_reset() {
  flash_begin_rw || return 1
  rm -f "$ALLOWLIST" "$STATUS" "$MODEL_STATUS" "$STATUS_FALLBACK" "$MODEL_FALLBACK" 2>/dev/null
  _rc=$?
  flash_end_rw
  if [ "$_rc" -ne 0 ]; then
    log "错误: 清除 allowlist 失败"
    return 1
  fi
  log "已清除 allowlist 与状态（设备回到观察模式）"
  return 0
}

while [ $# -gt 0 ]; do
  case "$1" in
    --enroll) do_enroll; exit $? ;;
    --enrolled) is_enrolled; exit $? ;;
    --check)  do_check;  exit $? ;;
    --status) do_status; exit 0 ;;
    --reset)  do_reset;  exit 0 ;;
    -h|--help) sed -n '2,30p' "$0"; exit 0 ;;
    *) log "未知参数: $1"; shift ;;
  esac
done

# 默认：校验
do_check
