#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later

LOG_DIR="/storage/.kodi/temp"
LOG="${LOG_DIR}/hdmi-recover.log"
LOG_ROTATED="${LOG_DIR}/hdmi-recover.1.log"
KODI_GUI_XML="/storage/.kodi/userdata/guisettings.xml"
PHY_CYCLE="/usr/bin/hdmi-phy-cycle"
LOG_MAX_BYTES=262144

rotate_log() {
  [ -f "$LOG" ] || return 0
  local size
  size=$(wc -c < "$LOG" 2>/dev/null)
  [ -n "$size" ] && [ "$size" -gt "$LOG_MAX_BYTES" ] 2>/dev/null && mv -f "$LOG" "$LOG_ROTATED"
}

# [R120 审计修复] Kodi 把 guisettings 里的 XML 特殊字符转义存储（& -> &amp; 等），
# Basic Auth 前须解码回原字符，否则含 & 的密码认证失败。&amp; 必须最后解，避免
# &amp;lt; 被二次解码成 '<'。仅处理 5 个命名实体，busybox sed 可用。
xml_unescape() {
  sed -e 's/&quot;/"/g' -e "s/&apos;/'/g" \
      -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&amp;/\&/g'
}

read_kodi_setting() {
  # 兼容 Kodi guisettings 两种写法：
  #   属性式 <setting id="X" value="Y" />
  #   文本式 <setting id="X">Y</setting>（允许值跨行）
  [ -r "$KODI_GUI_XML" ] || return 0
  awk -v key="$1" '
    !open && index($0, "<setting id=\"" key "\"") {
      line = $0
      if (match(line, /[[:space:]]value="[^"]*"/)) {
        v = substr(line, RSTART, RLENGTH)
        sub(/^[[:space:]]*value="/, "", v)
        sub(/"$/, "", v)
        print v
        exit
      }
      if (match(line, />[^<]*<\/setting>/)) {
        v = substr(line, RSTART + 1, RLENGTH - 11)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
        print v
        exit
      }
      if (line ~ />[[:space:]]*$/ && line !~ /\/>[[:space:]]*$/) {
        open = 1
        buf = line
        sub(/^[^>]*>/, "", buf)
        if (match(buf, /<\/setting>/)) {
          v = substr(buf, 1, RSTART - 1)
          gsub(/[[:space:]]+/, " ", v)
          gsub(/^ | $/, "", v)
          print v
          exit
        }
      }
      next
    }
    open {
      buf = buf " " $0
      if (match(buf, /<\/setting>/)) {
        v = substr(buf, 1, RSTART - 1)
        gsub(/[[:space:]]+/, " ", v)
        gsub(/^ | $/, "", v)
        print v
        exit
      }
    }
  ' "$KODI_GUI_XML" 2>/dev/null | xml_unescape
}

load_kodi_auth() {
  local port=8080 user="" pass=""
  if [ -r "$KODI_GUI_XML" ]; then
    local p
    p="$(read_kodi_setting services.webserverport)"
    [ -n "$p" ] && port="$p"
    if [ "$(read_kodi_setting services.webserverauthentication)" = "true" ]; then
      user="$(read_kodi_setting services.webserverusername)"
      pass="$(read_kodi_setting services.webserverpassword)"
    fi
  fi
  KODI_RPC="http://localhost:${port}/jsonrpc"
  if [ -n "$user" ] && [ -n "$pass" ]; then
    KODI_AUTH_USER="$user"
    KODI_AUTH_PASS="$pass"
  else
    KODI_AUTH_USER=""
    KODI_AUTH_PASS=""
  fi
}

kodi_notify() {
  # 凭据变量加引号传参，兼容密码含空格/特殊字符；空密码不传 -u
  if [ -n "${KODI_AUTH_USER:-}" ] && [ -n "${KODI_AUTH_PASS:-}" ]; then
    curl -s --max-time 2 -u "${KODI_AUTH_USER}:${KODI_AUTH_PASS}" -H 'Content-Type: application/json' \
      -d "{\"jsonrpc\":\"2.0\",\"method\":\"GUI.ShowNotification\",\"params\":{\"title\":\"HDMI\",\"message\":\"$1\",\"displaytime\":$2},\"id\":1}" \
      "$KODI_RPC" > /dev/null 2>&1
  else
    curl -s --max-time 2 -H 'Content-Type: application/json' \
      -d "{\"jsonrpc\":\"2.0\",\"method\":\"GUI.ShowNotification\",\"params\":{\"title\":\"HDMI\",\"message\":\"$1\",\"displaytime\":$2},\"id\":1}" \
      "$KODI_RPC" > /dev/null 2>&1
  fi
}

log_event() {
  mkdir -p "$LOG_DIR"
  rotate_log
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >> "$LOG"
}

load_kodi_auth
log_event "manual recovery invoked"

kodi_notify "Recovering HDMI..." 5000
sleep 0.3

"$PHY_CYCLE" || {
  log_event "FATAL: phy-cycle failed"
  exit 1
}

kodi_notify "HDMI recovered" 4000
log_event "manual recovery done"
