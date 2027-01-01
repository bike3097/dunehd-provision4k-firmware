#!/bin/sh

# SPDX-License-Identifier: GPL-2.0-or-later
# [DuneHD][R287/beta124] 开机启动竞态修复：ConnMan 等 dhdpci 模块 init 完成后再启动
#
# 背景（2027-01-01 beta123 boot #6 真机日志）：
#   connmand 在 DHD 驱动 _dhd_register_if() 注册 wlan0 的窗口内抢先
#   dhd_open() -> wl_ext_autochannel -> dhd_get_pub，触发 NULL pointer
#   Oops（virtual address 0x8c0）；connmand 死亡/卡在 rtnl 锁后
#   Type=dbus 的 connman.service 永不就绪，multi-user/graphical/kodi
#   整条启动链被阻塞，表现“偶尔重启不进桌面，再手动重启一次才进”。
#
# 修复：connman.service 通过 Wants/After 本单元；本脚本轮询
#   /sys/module/dhdpci/initstate，等到模块 init 完成变为 live 再放行
#   ConnMan 启动（最长 15s 有界兜底，超时绝不阻塞开机）。
#   正常开机 dhdpci 约在 up 9.7~11.5s 完成 init，只比旧流程晚数秒；
#   同时 wifi-selfheal 的 15s 延迟仍在其后，两套逻辑互不冲突。
# 安全：只读 /sys/module/dhdpci/initstate；不写系统分区、不操作网络接口、
#   不 eval；超时写日志后 exit 0，保证最坏情况也能继续开机。

LOG_DIR="${DHD_WAIT_LOG_DIR:-/storage/.kodi/temp}"
LOG_FILE="$LOG_DIR/dhd-wait-ready.log"
SYS_MOD="${DHD_WAIT_SYSFS:-/sys/module}"
MODULE=dhdpci
TIMEOUT="${DHD_WAIT_TIMEOUT:-15}"

log() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >> "$LOG_FILE" 2>/dev/null
}

mkdir -p "$LOG_DIR" 2>/dev/null

# 日志轮转，避免每次启动追加导致无限增长（最多保留一份 .old）
if [ -f "$LOG_FILE" ]; then
  lines=$(wc -l < "$LOG_FILE" 2>/dev/null | tr -d ' ')
  case "$lines" in
    ''|*[!0-9]*) lines=0 ;;
  esac
  if [ "$lines" -gt 100 ]; then
    mv -f "$LOG_FILE" "$LOG_FILE.old" 2>/dev/null
  fi
fi

case "$TIMEOUT" in
  ''|*[!0-9]*) TIMEOUT=15 ;;
esac
[ "$TIMEOUT" -gt 0 ] || TIMEOUT=15
LIMIT=$((TIMEOUT * 10))

log "=== dhd-wait-ready start: module=$MODULE timeout=${TIMEOUT}s ==="

i=0
while [ "$i" -lt "$LIMIT" ]; do
  state=""
  [ -r "$SYS_MOD/$MODULE/initstate" ] && state=$(cat "$SYS_MOD/$MODULE/initstate" 2>/dev/null)
  if [ "$state" = "live" ]; then
    log "OK: $MODULE initstate=live after $((i * 100))ms; allow ConnMan start"
    exit 0
  fi
  sleep 0.1
  i=$((i + 1))
done

state=""
[ -r "$SYS_MOD/$MODULE/initstate" ] && state=$(cat "$SYS_MOD/$MODULE/initstate" 2>/dev/null)
log "WARN: $MODULE not live after ${TIMEOUT}s (initstate=${state:-missing}); continue boot so ConnMan/desktop are not blocked"
exit 0
