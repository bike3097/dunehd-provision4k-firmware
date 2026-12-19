#!/bin/sh
# ============================================================
# dune-rollback 配置级一键回滚（腾讯极光4 Pro / CoreELEC）
# [R51/beta11] 豆包 P2-10：补齐"回滚上一版"入口。
#
# 设计原则（重要）：
#   * 只回滚"配置"，不动 OTA / 刷机 / 内核 / 二进制，绝不变砖。
#   * 所有写操作必须显式带 --confirm；不带则只预览（dry-run），防误触。
#   * 每次写前把原文件备份为 *.rollback.bak，可用 --restore 一键还原。
#   * 全部本地文件操作，无网络、无外部依赖；SYSROOT 可覆盖读写根便于测试。
#
# 用法:
#   sh dune-rollback.sh --status            # 显示当前版本与可回滚项状态
#   sh dune-rollback.sh --dovi5-off         # 预览：把 dovi5 ENABLE 改 no
#   sh dune-rollback.sh --dovi5-off --confirm# 执行回滚（内核原生 DV）
#   sh dune-rollback.sh --dovi5-loose --confirm  # STRICT 回退宽松(R49行为)
#   sh dune-rollback.sh --restore           # 预览：还原上次备份
#   sh dune-rollback.sh --restore --confirm # 执行还原
# 测试: SYSROOT=/tmp/rb-mock sh dune-rollback.sh --status
# ============================================================

SYSROOT="${SYSROOT:-}"
DOVI_CONF="${SYSROOT}/storage/.config/dovi5.conf"
DOVI_BAK="${DOVI_CONF}.rollback.bak"
OS_RELEASE="${SYSROOT}/etc/os-release"

CONFIRM=no
ACTION=""

log() { echo "[rollback] $*"; }

# 读取 KEY=VALUE（支持可选引号），空则返回 default
get_conf() {
  f="$1"; key="$2"
  [ -f "$f" ] || { printf '%s' "$3"; return; }
  v=$(sed -n 's/^[[:space:]]*'"$key"'[[:space:]]*=[[:space:]]*"\{0,1\}'"'"'\{0,1\}\([A-Za-z0-9_-]*\).*/\1/p' "$f" | tail -1)
  [ -n "$v" ] && printf '%s' "$v" || printf '%s' "$3"
}

# 设置 KEY=VALUE（保留其他行；若缺失则追加）
set_conf() {
  f="$1"; key="$2"; val="$3"
  [ -f "$f" ] || return 1
  if grep -q '^[[:space:]]*'"$key"'[[:space:]]*=' "$f"; then
    sed -i 's/^\([[:space:]]*'"$key"'[[:space:]]*=[[:space:]]*\).*/\1'"$val"'/' "$f" 2>/dev/null || return 1
  else
    printf '\n%s=%s\n' "$key" "$val" >> "$f" 2>/dev/null || return 1
  fi
  return 0
}

backup() {
  f="$1"; dst="$2"
  [ -f "$f" ] || return 0
  cp -f "$f" "$dst" 2>/dev/null || { log "备份失败: $f -> $dst"; return 1; }
  log "已备份: $f -> $dst"
  return 0
}

# 出厂默认配置在 /etc/dovi5.conf，/storage/.config/dovi5.conf 可不存在（仅用户覆盖项）。
# 回滚写操作需要落盘用户覆盖项，缺失时创建空文件并写入目标键即可。
ensure_conf() {
  [ -f "$DOVI_CONF" ] && return 0
  mkdir -p "$(dirname "$DOVI_CONF")" 2>/dev/null || return 1
  : > "$DOVI_CONF" 2>/dev/null || return 1
  chmod 600 "$DOVI_CONF" 2>/dev/null || true
  log "未发现用户配置，已创建: $DOVI_CONF"
  return 0
}

do_status() {
  VER=$(sed -n 's/^VERSION="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$OS_RELEASE" 2>/dev/null | head -1)
  [ -n "$VER" ] || VER=$(grep -m1 '^VERSION=' "$OS_RELEASE" 2>/dev/null | cut -d= -f2 | tr -d '"')
  echo "当前版本: ${VER:-unknown}"
  echo "dovi5.conf 存在: $([ -f "$DOVI_CONF" ] && echo yes || echo no)"
  echo "  ENABLE = $(get_conf "$DOVI_CONF" ENABLE '(默认yes)')"
  echo "  STRICT = $(get_conf "$DOVI_CONF" STRICT '(默认yes)')"
  echo "回滚备份: $([ -f "$DOVI_BAK" ] && echo "存在 ($(stat -c %y "$DOVI_BAK" 2>/dev/null))" || echo 无)"
  echo "可回滚动作: --dovi5-off | --dovi5-loose | --restore（写操作需 --confirm）"
}

guard_confirm() {
  if [ "$CONFIRM" != "yes" ]; then
    log "预览模式（未加 --confirm，不写入）。确认执行请追加 --confirm"
    return 1
  fi
  return 0
}

do_dovi5_off() {
  if ! guard_confirm; then
    log "将把 $DOVI_CONF 的 ENABLE 设为 no（DV 回到内核原生，不加载 blob）"
    return 0
  fi
  if [ -f "$DOVI_CONF" ]; then
    backup "$DOVI_CONF" "$DOVI_BAK" || return 1
  fi
  ensure_conf || { log "错误: 无法创建 $DOVI_CONF"; return 1; }
  set_conf "$DOVI_CONF" ENABLE no || { log "写入失败"; return 1; }
  log "已回滚: ENABLE=no（重启或 systemctl restart dovi5-apply 生效）"
  return 0
}

do_dovi5_loose() {
  if ! guard_confirm; then
    log "将把 $DOVI_CONF 的 STRICT 设为 no（回退 R49 宽松校验行为）"
    return 0
  fi
  if [ -f "$DOVI_CONF" ]; then
    backup "$DOVI_CONF" "$DOVI_BAK" || return 1
  fi
  ensure_conf || { log "错误: 无法创建 $DOVI_CONF"; return 1; }
  set_conf "$DOVI_CONF" STRICT no || { log "写入失败"; return 1; }
  log "已回滚: STRICT=no（宽松校验，重启生效）"
  return 0
}

do_restore() {
  if ! guard_confirm; then
    log "将用 $DOVI_BAK 还原 $DOVI_CONF"
    return 0
  fi
  [ -f "$DOVI_BAK" ] || { log "错误: 无备份可还原 ($DOVI_BAK 不存在)"; return 1; }
  cp -f "$DOVI_BAK" "$DOVI_CONF" 2>/dev/null && { log "已还原: $DOVI_CONF <- $DOVI_BAK"; return 0; }
  log "还原失败"; return 1
}

while [ $# -gt 0 ]; do
  case "$1" in
    --status)       ACTION=status ;;
    --dovi5-off)    ACTION=dovi5-off ;;
    --dovi5-loose)  ACTION=dovi5-loose ;;
    --restore)      ACTION=restore ;;
    --confirm)      CONFIRM=yes ;;
    -h|--help)      sed -n '2,22p' "$0"; exit 0 ;;
    *) log "未知参数: $1" ;;
  esac
  shift
done

case "$ACTION" in
  status)      do_status ;;
  dovi5-off)   do_dovi5_off ;;
  dovi5-loose) do_dovi5_loose ;;
  restore)     do_restore ;;
  *)           do_status ;;
esac
exit $?
