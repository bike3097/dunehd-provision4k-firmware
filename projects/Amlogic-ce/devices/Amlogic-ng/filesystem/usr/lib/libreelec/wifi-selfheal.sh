#!/bin/sh

# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro][R55/beta14] WiFi 自愈 —— 配合 allow_delay_fwdl=1 治本
#
# 背景（2026-12-12 真机日志 214310 系统化定位结论）：
#   BCM43752A2/AP6275P (PCIe 14e4:449d) 走外挂 dhdpci.ko。dhd 在开机 ~7.6s
#   加载，撞上 dongle RAM/ARM core 未 ready 窗口 -> NVRAM 写入读回 0xFF ->
#   dhd_bus_start 失败；驱动默认 allow_delay_fwdl=FALSE 时直接 break 放弃。
#   历史铁证：同机 9.9s 加载即成功（[wlan0] wl_cfg80211_up），属时序竞态，
#   非硬件损坏、非固件回归、非国家码/DTB。WL_REG_ON=-1，无独立 GPIO 可复位。
#
# [R55 治本] dhdpci.conf 新增 allow_delay_fwdl=1（驱动内建机制，见源码）：
#   - dhd_pcie_linux.c:2126 首次 dhd_bus_start 失败不再 break，继续注册 wlan0；
#   - dhd_linux.c:5847 当 busstate=DOWN/LOAD 且 allow_delay_fwdl 时，
#     任何 IOCTL/打开接口都会重新发起 dhd_bus_start（此时 dongle 已 ready）。
#   -> 因此本脚本的职责从"盲目 rescan"升级为"主动 up 触发延迟重载 + rescan 兜底"。
#
# 处理（最小、可回滚、有界）：
#   延迟 DELAY_START 秒后：
#     1) wlan0 不存在 -> 有界 PCIe remove+rescan（保留原路径，MAX_TRY 次）。
#     2) wlan0 存在但 operstate=down/addr-assign -> ip link set up 主动触发
#        dhd_open -> dhd_bus_start 延迟重载；轮询等待 up，成功即退出。
#     3) 仍失败仅记录 FAIL + dmesg 片段供送检，不反复拉起、不改网络配置。
# 安全：PCIe BDF 由 vendor/device 白名单(14e4:449d)匹配；不 eval；不写系统分区；
#       up 动作仅作用于本脚本确定的 wlan0，不改 IP/DHCP（由 connman 接管）。

LOG_DIR=/storage/.kodi/temp
LOG_FILE="$LOG_DIR/wifi-selfheal.log"
IFACE=wlan0
PCI_VENDOR_DEVICE="14e4:449d"   # BCM43752A2 / AP6275P WiFi6

# 首次启动延迟：覆盖 dhdpci 自动加载窗口，留足余量。
DELAY_START=15
MAX_TRY=3
RETRY_WAIT=5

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

log "=== wifi-selfheal start: delay ${DELAY_START}s, iface=$IFACE, method=delayed-fwdl+rescan ==="

sleep "$DELAY_START"

# 记录治本参数是否生效，供送检判据
ADF="NA"
for pf in /sys/module/dhdpci/parameters/allow_delay_fwdl \
          /sys/module/bcmdhd/parameters/allow_delay_fwdl \
          /sys/module/dhd/parameters/allow_delay_fwdl; do
  [ -r "$pf" ] && { ADF=$(cat "$pf" 2>/dev/null); break; }
done
log "info: allow_delay_fwdl=$ADF (1=治本延迟重载生效; NA=模块未驻留/参数不可读)"

# [R55 核心] wlan0 已存在 -> allow_delay_fwdl 路径：驱动已注册接口但 bus 可能仍 DOWN。
# 主动 up 一次，触发 dhd_open -> dhd_bus_start 重新下载固件（此时 dongle 已 ready）。
# 注意：WiFi 未关联 AP 时 operstate=down 属正常，不据此判失败；up 动作幂等，connman 亦会做。
if [ -d "/sys/class/net/$IFACE" ]; then
  MAC=$(cat "/sys/class/net/$IFACE/address" 2>/dev/null)
  OP=$(cat "/sys/class/net/$IFACE/operstate" 2>/dev/null)
  log "OK: $IFACE present at first check (operstate=$OP, MAC=$MAC), allow_delay_fwdl path"
  if command -v ip >/dev/null 2>&1; then
    ip link set "$IFACE" up 2>/dev/null
    log "info: ip link set $IFACE up -> trigger dhd_open/dhd_bus_start delayed reload"
    # [R57 审计] 原实现直接 grep 整个 dmesg 历史缓冲，"Register interface" 在首次
    # 加载时必然已存在 -> 几乎必定假阳性命中并误报 "delayed reload succeeded"。
    # 改为记录当前行数基线，只扫描 forced up 之后的新增行，杜绝历史行误判。
    DMARK=$(dmesg 2>/dev/null | wc -l | tr -d ' ')
    case "$DMARK" in ''|*[!0-9]*) DMARK=0 ;; esac
    w=0
    while [ "$w" -lt "$RETRY_WAIT" ]; do
      if dmesg 2>/dev/null | tail -n "+$((DMARK + 1))" | grep -qiE 'Firmware up|wl_cfg80211_up|Register interface'; then
        log "OK: fresh firmware up observed after forced up (baseline line $DMARK), delayed reload succeeded"
        exit 0
      fi
      sleep 1
      w=$((w + 1))
    done
    log "info: no fresh 'Firmware up' line after forced up (baseline line $DMARK); interface registered, leave link control to connman"
  else
    log "WARN: 'ip' command missing, cannot trigger delayed fwdl reload"
  fi
  # 最终 operstate 复核：即使未见新日志，也记录接口当前状态供送检
  OP_FINAL=$(cat "/sys/class/net/$IFACE/operstate" 2>/dev/null)
  log "info: final $IFACE operstate=$OP_FINAL (up 表示已就绪; down 未关联AP亦可能正常)"
  exit 0
fi

log "WARN: $IFACE absent after ${DELAY_START}s (dhdpcie probe_attach failed; allow_delay_fwdl=$ADF)"

# 记录内核模块策略供送检（EPERM 根因判据），不影响 rescan 流程。
MD=$(cat /proc/sys/kernel/modules_disabled 2>/dev/null || echo 0)
log "info: modules_disabled=$MD (rescan path does not need init_module)"

# 定位 PCIe BDF：从 sysfs 的 vendor/device 精确匹配 14e4:449d
find_bdf() {
  _vid="0x${PCI_VENDOR_DEVICE%:*}"
  _did="0x${PCI_VENDOR_DEVICE#*:}"
  for d in /sys/bus/pci/devices/*; do
    [ -r "$d/vendor" ] || continue
    v=$(cat "$d/vendor" 2>/dev/null)
    dev=$(cat "$d/device" 2>/dev/null)
    if [ "$v" = "$_vid" ] && [ "$dev" = "$_did" ]; then
      basename "$d"
      return 0
    fi
  done
  return 1
}

i=1
while [ "$i" -le "$MAX_TRY" ]; do
  BDF=$(find_bdf)
  if [ -z "$BDF" ]; then
    log "try $i/$MAX_TRY: PCIe device $PCI_VENDOR_DEVICE not found on bus (hw/power ?)"
    break
  fi

  log "try $i/$MAX_TRY: PCIe remove+rescan $BDF (retrigger dhdpcie_pci_probe)"
  echo 1 > "/sys/bus/pci/devices/$BDF/remove" 2>/dev/null
  sleep 1
  echo 1 > /sys/bus/pci/rescan 2>/dev/null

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

  log "try $i failed: $IFACE still absent after rescan $BDF"
  i=$((i + 1))
done

# 全部失败：仅记录，不反复拉起。保留 dmesg 片段供送检。
log "FAIL: $IFACE absent after $MAX_TRY PCIe rescans - dongle not ready (hw power/reset); cold-boot + hw check advised"
dmesg 2>/dev/null | grep -iE 'dhdpcie|probe_attach|Firmware up|Register interface|PCI_PROBE|ARM core reset|NVRAM' | tail -n 20 >> "$LOG_FILE" 2>/dev/null
exit 0
