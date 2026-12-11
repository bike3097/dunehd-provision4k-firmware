#!/bin/sh

# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro][R48] WiFi 自愈 —— 修复 PCIe dongle probe 早期失败导致 wlan0 消失
#
# 背景（2026-12-11 真机日志 boot-trace.zip 系统化定位结论）：
#   BCM43752A2/AP6275P 走外挂 dhdpci.ko。内核 module_init 时若 PCIe dongle
#   尚未上电就绪，dhdpcie_probe_attach 会失败，驱动自身仅重试 2 次、间隔
#   200ms（日志 7.716s→7.924s→8.132s），随后 "Failed to load driver max
#   retry reached" 放弃，wlan0 永不注册——即用户所见"WiFi 没了，蓝牙在"。
#   同机另一次启动 dhd 在 9.913s（晚约 2.2s）加载则完整成功并注册 wlan0，
#   证明硬件/固件/国家码均正常，纯属上电时序竞态。
#   （CN 国家码改动、DTB clock 差异均已由 dmesg 逐行排除，非本故障根因。）
#
# 处理（最小、可回滚、只补一次时序窗口）：
#   Kodi 起来后延迟 DELAY_START 秒，检查 wlan0 是否注册：
#     - 已注册 -> 写一行 OK 日志，退出（绝大多数正常启动走此路径，零副作用）。
#     - 未注册 -> 有界重试：rmmod+modprobe dhdpci，每次等待后复查；
#       最多 MAX_TRY 次，间隔递增，给 dongle 充分上电时间。
#     全部失败仅记录 FAIL 日志供送检，不反复拉起、不改任何网络配置。
# 安全：模块名固定白名单（dhdpci）；不 eval；不写系统分区；日志仅在 /storage。

LOG_DIR=/storage/.kodi/temp
LOG_FILE="$LOG_DIR/wifi-selfheal.log"
MODULE=dhdpci
IFACE=wlan0

# 首次启动延迟：覆盖日志中失败段(7.7s)与成功段(9.9s)之后，留足余量。
DELAY_START=15
MAX_TRY=3
RETRY_WAIT=4

log() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >> "$LOG_FILE" 2>/dev/null
}

mkdir -p "$LOG_DIR" 2>/dev/null

# 已是旧日志名则轮换，避免无限增长（最多保留一份 .old）
if [ -f "$LOG_FILE" ]; then
  lines=$(wc -l < "$LOG_FILE" 2>/dev/null | tr -d ' ')
  case "$lines" in
    ''|*[!0-9]*) lines=0 ;;
  esac
  if [ "$lines" -gt 200 ]; then
    mv -f "$LOG_FILE" "$LOG_FILE.old" 2>/dev/null
  fi
fi

log "=== wifi-selfheal start: delay ${DELAY_START}s, iface=$IFACE, module=$MODULE ==="

sleep "$DELAY_START"

# wlan0 已存在 -> 正常，无需动作
if [ -d "/sys/class/net/$IFACE" ]; then
  log "OK: $IFACE already present at first check, no action"
  exit 0
fi

log "WARN: $IFACE absent after ${DELAY_START}s (dhdpcie_probe_attach likely failed early)"

i=1
while [ "$i" -le "$MAX_TRY" ]; do
  log "try $i/$MAX_TRY: reload $MODULE"

  # 模块可能处于半初始化失败态，先卸后载；失败均忽略（可能本就未驻留）
  rmmod "$MODULE" 2>/dev/null
  sleep 1
  modprobe "$MODULE" 2>>"$LOG_FILE"

  # 等待枚举：轮询 sysfs，最多 RETRY_WAIT 秒
  w=0
  while [ "$w" -lt "$RETRY_WAIT" ]; do
    if [ -d "/sys/class/net/$IFACE" ]; then
      MAC=$(cat "/sys/class/net/$IFACE/address" 2>/dev/null)
      log "OK: $IFACE appeared on try $i (MAC=$MAC), self-heal succeeded"
      exit 0
    fi
    sleep 1
    w=$((w + 1))
  done

  log "try $i failed: $IFACE still absent"
  i=$((i + 1))
done

# 全部失败：仅记录，不反复拉起。保留 dmesg 片段供送检。
log "FAIL: $IFACE absent after $MAX_TRY reloads - likely dongle power/PCIe enum hw issue"
dmesg 2>/dev/null | grep -iE 'dhdpcie|probe_attach|Firmware up|Register interface|PCI_PROBE' | tail -n 20 >> "$LOG_FILE" 2>/dev/null
exit 0
