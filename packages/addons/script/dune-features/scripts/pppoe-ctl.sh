#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# [R78] PPPoE 备用宽带拨号控制脚本（pppd 2.4.9 + pppoe.so）
#
# 配置: $SYSROOT/storage/.config/pppoe/pppoe.conf (0600)
# 运行时选项: $SYSROOT/run/pppoe/pppd-options.conf (0600，含密码，不落日志)
# 密码不会出现在命令行参数；pppd 通过 file 读取运行时选项。
# 测试可注入 SYSROOT / PPPD_BIN / SYSTEMCTL_BIN / PPPOE_PLUGIN。

set -u

SYSROOT="${SYSROOT:-}"
SYSROOT="${SYSROOT%/}"
CONF_DIR="$SYSROOT/storage/.config/pppoe"
CONF="$CONF_DIR/pppoe.conf"
RUN_DIR="$SYSROOT/run/pppoe"
RESOLV_CONF="$SYSROOT/run/libreelec/resolv.conf"
PPPD_BIN="${PPPD_BIN:-/usr/sbin/pppd}"
SYSTEMCTL_BIN="${SYSTEMCTL_BIN:-systemctl}"
PPPOE_PLUGIN="${PPPOE_PLUGIN:-}"
PPPOE_IFACE=""
PPPOE_USER=""
PPPOE_PASSWORD=""
PPPOE_ENABLED=0
PPPOE_MTU=1492

usage() {
  cat <<'USAGE'
Usage: pppoe-ctl.sh --status
       pppoe-ctl.sh --connect
       pppoe-ctl.sh --disconnect
       pppoe-ctl.sh --run
       pppoe-ctl.sh --ip-up <iface>
       pppoe-ctl.sh --ip-down <iface>
USAGE
}

load_config() {
  PPPOE_IFACE=""
  PPPOE_USER=""
  PPPOE_PASSWORD=""
  PPPOE_ENABLED=0
  PPPOE_MTU=1492
  [ -f "$CONF" ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      ''|'#'*) continue ;;
    esac
    case "$line" in
      *=*) ;;
      *) continue ;;
    esac
    key="${line%%=*}"
    val="${line#*=}"
    case "$key" in
      PPPOE_ENABLED) PPPOE_ENABLED="$val" ;;
      PPPOE_IFACE) PPPOE_IFACE="$val" ;;
      PPPOE_USER) PPPOE_USER="$val" ;;
      PPPOE_PASSWORD) PPPOE_PASSWORD="$val" ;;
      PPPOE_MTU) PPPOE_MTU="$val" ;;
    esac
  done < "$CONF"
  return 0
}

validate_config() {
  [ -n "$PPPOE_IFACE" ] && [ -n "$PPPOE_USER" ] && [ -n "$PPPOE_PASSWORD" ] || return 1
  [ "${#PPPOE_USER}" -le 255 ] && [ "${#PPPOE_PASSWORD}" -le 255 ] || return 1
  printf '%s' "$PPPOE_IFACE" | grep -Eq '^[A-Za-z0-9_.:-]{1,15}$' || return 1
  case "$PPPOE_MTU" in
    ''|*[!0-9]*) PPPOE_MTU=1492 ;;
  esac
  if [ "$PPPOE_MTU" -lt 576 ] || [ "$PPPOE_MTU" -gt 1492 ]; then
    PPPOE_MTU=1492
  fi
  return 0
}

escape_pppd() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/#/\\#/g'
}

find_plugin() {
  if [ -n "$PPPOE_PLUGIN" ]; then
    [ -f "$PPPOE_PLUGIN" ] || return 1
    printf '%s\n' "$PPPOE_PLUGIN"
    return 0
  fi
  for p in "$SYSROOT"/usr/lib/pppd/*/pppoe.so \
           "$SYSROOT"/usr/lib/pppd/*/rp-pppoe.so \
           "$SYSROOT"/usr/lib/pppd/pppoe.so; do
    [ -f "$p" ] || continue
    printf '%s\n' "${p#"$SYSROOT"}"
    return 0
  done
  return 1
}

set_enabled() {
  want="$1"
  [ -f "$CONF" ] || return 1
  tmp="$CONF.tmp.$$"
  found=0
  : > "$tmp" || return 1
  chmod 600 "$tmp" 2>/dev/null || true
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      PPPOE_ENABLED=*)
        printf 'PPPOE_ENABLED=%s\n' "$want" >> "$tmp"
        found=1
        ;;
      *)
        printf '%s\n' "$line" >> "$tmp"
        ;;
    esac
  done < "$CONF"
  if [ "$found" = "0" ]; then
    printf 'PPPOE_ENABLED=%s\n' "$want" >> "$tmp"
  fi
  chmod 600 "$tmp" 2>/dev/null || true
  mv "$tmp" "$CONF" || {
    rm -f "$tmp"
    return 1
  }
  chmod 600 "$CONF" 2>/dev/null || true
  return 0
}

service_ctl() {
  action="$1"
  command -v "$SYSTEMCTL_BIN" >/dev/null 2>&1 || {
    echo "systemctl 不可用: $SYSTEMCTL_BIN" >&2
    return 1
  }
  "$SYSTEMCTL_BIN" "$action" pppoe.service
}

cmd_connect() {
  load_config || {
    echo "PPPoE 未配置，请先配置账号" >&2
    return 1
  }
  validate_config || {
    echo "PPPoE 配置无效（账号/密码/网口）" >&2
    return 1
  }
  if [ ! -d "$SYSROOT/sys/class/net/$PPPOE_IFACE" ]; then
    echo "网口不存在: $PPPOE_IFACE" >&2
    return 1
  fi
  set_enabled 1 || {
    echo "无法更新 PPPoE 配置状态" >&2
    return 1
  }
  service_ctl restart || return 1
  echo "PPPoE 拨号已启动（网口 $PPPOE_IFACE，账号 $PPPOE_USER）"
  return 0
}

cmd_disconnect() {
  if [ -f "$CONF" ]; then
    set_enabled 0 || {
      echo "无法更新 PPPoE 配置状态" >&2
      return 1
    }
  fi
  service_ctl stop || return 1
  echo "PPPoE 已断开（保留配置，自动拨号已关闭）"
  return 0
}

cmd_status() {
  if ! load_config; then
    echo "PPPoE 状态: 未配置"
    return 0
  fi
  if validate_config; then
    echo "PPPoE 状态: 已配置"
  else
    echo "PPPoE 状态: 配置不完整"
  fi
  echo "网口: $PPPOE_IFACE"
  echo "账号: $PPPOE_USER"
  if [ "$PPPOE_ENABLED" = "1" ]; then
    echo "自动拨号: 开启"
  else
    echo "自动拨号: 关闭"
  fi
  ppp_if=""
  for d in "$SYSROOT"/sys/class/net/ppp*; do
    [ -e "$d" ] || continue
    ppp_if="${d##*/}"
    break
  done
  if [ -z "$ppp_if" ]; then
    echo "连接: 未连接（无 ppp 接口）"
    return 0
  fi
  ip_addr=""
  if command -v ip >/dev/null 2>&1; then
    ip_addr=$(ip -4 addr show dev "$ppp_if" 2>/dev/null \
      | sed -n 's/.*inet \([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)\/.*/\1/p' \
      | head -n 1)
  fi
  if [ -n "$ip_addr" ]; then
    echo "连接: 已连接（$ppp_if IP=$ip_addr）"
  else
    echo "连接: 拨号中/接口已建立但未获取 IP（$ppp_if）"
  fi
  return 0
}

cmd_run() {
  load_config || exit 0
  [ "$PPPOE_ENABLED" = "1" ] || exit 0
  validate_config || {
    echo "PPPoE 配置无效，拒绝启动" >&2
    exit 1
  }
  [ -d "$SYSROOT/sys/class/net/$PPPOE_IFACE" ] || {
    echo "网口不存在: $PPPOE_IFACE" >&2
    exit 1
  }
  if [ -z "$SYSROOT" ]; then
    if command -v modprobe >/dev/null 2>&1; then
      modprobe ppp_generic >/dev/null 2>&1 || true
      modprobe pppoe >/dev/null 2>&1 || true
    fi
    if command -v ip >/dev/null 2>&1; then
      ip link set dev "$PPPOE_IFACE" up >/dev/null 2>&1 || true
    fi
  fi
  if [ ! -x "$PPPD_BIN" ]; then
    found_pppd=$(command -v pppd 2>/dev/null || true)
    [ -n "$found_pppd" ] && PPPD_BIN="$found_pppd"
  fi
  [ -x "$PPPD_BIN" ] || {
    echo "pppd 不可用: $PPPD_BIN" >&2
    exit 1
  }
  plugin=$(find_plugin) || {
    echo "pppoe.so 插件不可用" >&2
    exit 1
  }
  # pppd 的 pid/tdb/临时 resolv 在 /run/ppp（见 ppp-02-runtime-paths.patch）
  mkdir -p "$SYSROOT/run/ppp" "$RUN_DIR" || exit 1
  chmod 700 "$RUN_DIR" 2>/dev/null || true

  if [ -f "$RESOLV_CONF" ] && [ ! -e "$RUN_DIR/resolv.before" ]; then
    if cat "$RESOLV_CONF" > "$RUN_DIR/resolv.before" 2>/dev/null; then
      chmod 600 "$RUN_DIR/resolv.before" 2>/dev/null || true
    else
      rm -f "$RUN_DIR/resolv.before"
    fi
  fi

  user_esc=$(escape_pppd "$PPPOE_USER")
  pass_esc=$(escape_pppd "$PPPOE_PASSWORD")
  opts="$RUN_DIR/pppd-options.conf"
  (
    umask 077
    {
      printf 'plugin "%s"\n' "$plugin"
      printf '%s\n' "$PPPOE_IFACE"
      printf 'noauth\nhide-password\n'
      printf 'user "%s"\n' "$user_esc"
      printf 'password "%s"\n' "$pass_esc"
      printf 'mtu %s\nmru %s\n' "$PPPOE_MTU" "$PPPOE_MTU"
      printf 'persist\nmaxfail 0\nholdoff 10\n'
      printf 'defaultroute\nreplacedefaultroute\nusepeerdns\n'
      printf 'ip-up-script /usr/lib/coreelec/pppoe-ip-up.sh\n'
      printf 'ip-down-script /usr/lib/coreelec/pppoe-ip-down.sh\n'
      printf 'linkname pppoe\n'
      printf 'lcp-echo-interval 10\nlcp-echo-failure 3\n'
      printf 'logfd 2\n'
    } > "$opts"
  ) || exit 1
  chmod 600 "$opts" 2>/dev/null || true

  echo "PPPoE starting iface=$PPPOE_IFACE user=$PPPOE_USER plugin=$plugin" >&2
  exec "$PPPD_BIN" nodetach file "$opts"
}

cmd_ip_up() {
  iface="${1:-ppp0}"
  if [ -z "${DNS1:-}" ] && [ -z "${DNS2:-}" ]; then
    echo "PPPoE $iface up (peer did not provide DNS)" >&2
    return 0
  fi
  mkdir -p "$SYSROOT/run/libreelec" "$SYSROOT/run/connman" "$RUN_DIR" 2>/dev/null || true
  tmp="$RUN_DIR/resolv.tmp.$$"
  (
    umask 022
    {
      if [ -n "${DNS1:-}" ]; then
        printf 'nameserver %s\n' "$DNS1"
      fi
      if [ -n "${DNS2:-}" ]; then
        printf 'nameserver %s\n' "$DNS2"
      fi
    } > "$tmp"
  ) || {
    rm -f "$tmp"
    echo "PPPoE 无法生成 DNS 临时文件" >&2
    return 1
  }
  # Use cat > to follow /run/libreelec/resolv.conf symlink (do not replace it).
  if ! cat "$tmp" > "$RESOLV_CONF" 2>/dev/null; then
    rm -f "$tmp"
    echo "PPPoE 无法写入 DNS 配置: $RESOLV_CONF" >&2
    return 1
  fi
  rm -f "$tmp"
  echo "PPPoE $iface DNS updated: ${DNS1:-} ${DNS2:-}" >&2
  return 0
}

cmd_ip_down() {
  iface="${1:-ppp0}"
  backup="$RUN_DIR/resolv.before"
  if [ -f "$backup" ]; then
    if cat "$backup" > "$RESOLV_CONF" 2>/dev/null; then
      rm -f "$backup"
      echo "PPPoE $iface down; DNS restored" >&2
    else
      echo "PPPoE $iface down; failed to restore DNS" >&2
      return 1
    fi
  else
    echo "PPPoE $iface down; no DNS backup" >&2
  fi
  return 0
}

case "${1:-}" in
  --status) cmd_status ;;
  --connect) cmd_connect ;;
  --disconnect) cmd_disconnect ;;
  --run) cmd_run ;;
  --ip-up)
    shift
    cmd_ip_up "${1:-ppp0}"
    ;;
  --ip-down)
    shift
    cmd_ip_down "${1:-ppp0}"
    ;;
  --help|-h) usage ;;
  *)
    usage >&2
    exit 2
    ;;
esac
