#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro R65/R67] 手工复位阶梯 —— 在盒子上直接跑，不用刷镜像
# 用法:  sh wifi-reset-ladder.sh          # 依次尝试 5 级（0=厂商电源复位 ... 4=remove+rescan）
#        sh wifi-reset-ladder.sh pulse    # 额外做一次 WL_REG_ON 低->高脉冲（R67 起仅作取证用，
#                                          # 脚号被 aml_wifi 独占，正常不会出现该 debugfs 条目）
# 说明: 与 /usr/lib/libreelec/wifi-selfheal.sh 的阶梯同口径，区别只是不等待、逐级打印。
#       任何一级让 wlan0 出现即退出；全程只碰 PCIe/模块，不改网络配置。

IFACE=wlan0
PCI_VENDOR_DEVICE="14e4:449d"
KO_EXTRA=/storage/.config/extra/dhdpci.ko

say() { echo "[$(date '+%H:%M:%S')] $*"; }

find_bdf() {
  _vid="0x${PCI_VENDOR_DEVICE%:*}"
  _did="0x${PCI_VENDOR_DEVICE#*:}"
  for d in /sys/bus/pci/devices/*; do
    [ -r "$d/vendor" ] || continue
    if [ "$(cat "$d/vendor" 2>/dev/null)" = "$_vid" ] && \
       [ "$(cat "$d/device" 2>/dev/null)" = "$_did" ]; then
      basename "$d"; return 0
    fi
  done
  return 1
}

find_pcie_host() {
  for d in /sys/bus/platform/devices/*pcie*; do
    [ -e "$d" ] || continue
    [ -e "$d/driver" ] || continue
    basename "$d"; return 0
  done
  return 1
}

have_iface() { [ -d "/sys/class/net/$IFACE" ]; }

report() {
  if have_iface; then
    say "OK: $IFACE 已出现 (MAC=$(cat /sys/class/net/$IFACE/address 2>/dev/null))"
    exit 0
  fi
}

if have_iface; then
  say "wlan0 本来就存在，无需复位：$(cat /sys/class/net/$IFACE/operstate 2>/dev/null)"
  exit 0
fi

say "当前 gpio_wl_reg_on: $(dmesg 2>/dev/null | grep -i 'gpio_wl_reg_on=' | tail -n 1)"
BDF=$(find_bdf) || true
say "BDF=${BDF:-none}  host=$(find_pcie_host 2>/dev/null)"

# ---- 0) 厂商电源硬复位 /dev/wifi_power（R67 首选） ----
# aml_wifi 独占 GPIOX_6(power_on_pin)，并导出 _IO('m',3)：
#   pci_remove() -> 供电低 200ms -> 高 200ms -> 整条 PCIe 总线 rescan
# 这是软重启唯一能拿到“真实低电平脉冲”的入口，不需要 DTB。
if [ -e /dev/wifi_power ] && command -v python3 >/dev/null 2>&1; then
  say "step 0: /dev/wifi_power ioctl WIFI_POWER_UP(0x6d03)"
  python3 - <<'PY' 2>&1 | sed 's/^/    /'
import fcntl, os, sys, time
try:
    fd = os.open("/dev/wifi_power", os.O_RDWR)
except OSError as e:
    print("open failed: %s" % e); sys.exit(3)
try:
    fcntl.ioctl(fd, 0x6d03, 0)
    print("ioctl ok, power cycled + bus rescanned")
except OSError as e:
    print("ioctl failed: %s" % e); sys.exit(3)
finally:
    os.close(fd)
PY
  sleep 5; report
else
  say "step 0: 跳过（/dev/wifi_power 不存在或无 python3）"
fi

# ---- 1) FLR ----
if [ -n "$BDF" ]; then
  say "step 1: FLR $BDF"
  echo 1 > "/sys/bus/pci/devices/$BDF/reset" 2>/dev/null
  sleep 5; report
fi

# ---- 2) 主机控制器 unbind/rebind ----
HOST=$(find_pcie_host 2>/dev/null)
if [ -n "$HOST" ]; then
  DRVDIR=$(readlink -f "/sys/bus/platform/devices/$HOST/driver" 2>/dev/null)
  if [ -n "$DRVDIR" ] && [ -w "$DRVDIR/unbind" ]; then
    say "step 2: $HOST unbind/rebind ($(basename "$DRVDIR"))"
    echo "$HOST" > "$DRVDIR/unbind" 2>/dev/null
    sleep 2
    echo "$HOST" > "$DRVDIR/bind" 2>/dev/null
    sleep 3
    echo 1 > /sys/bus/pci/rescan 2>/dev/null
    sleep 5; report
  else
    say "step 2: 跳过（无可写驱动目录）"
  fi
else
  say "step 2: 跳过（未找到 PCIe 主机控制器）"
fi

# ---- 3) 模块卸载/重载 ----
say "step 3: rmmod + 重新加载 dhdpci"
modprobe -r dhdpci 2>/dev/null || rmmod dhdpci 2>/dev/null
sleep 2
if ! modprobe dhdpci 2>/dev/null; then
  if [ -f "$KO_EXTRA" ]; then
    insmod "$KO_EXTRA" 2>&1 | sed 's/^/    /'
    say "已用 $KO_EXTRA 加载"
  else
    say "WARN: 既无 modprobe dhdpci 也无 $KO_EXTRA"
  fi
fi
sleep 5
echo 1 > /sys/bus/pci/rescan 2>/dev/null
sleep 3; report

# ---- 4) remove + rescan ----
i=1
while [ "$i" -le 3 ]; do
  BDF=$(find_bdf) || { say "step 4: 总线上找不到 $PCI_VENDOR_DEVICE"; break; }
  say "step 4.$i: remove+rescan $BDF"
  echo 1 > "/sys/bus/pci/devices/$BDF/remove" 2>/dev/null
  sleep 2
  echo 1 > /sys/bus/pci/rescan 2>/dev/null
  sleep 5; report
  i=$((i + 1))
done

# ---- 可选：WL_REG_ON 脉冲（脚号必须先确认，不猜）----
if [ "$1" = "pulse" ]; then
  say "pulse: 从 debugfs 找 WL_REG_ON 脚号"
  NUM=$(cat /sys/kernel/debug/gpio 2>/dev/null | grep -i "WL_REG_ON" | head -n 1 \
        | sed -n 's/.*gpio-\([0-9]\{1,\}\).*/\1/p')
  if [ -z "$NUM" ]; then
    say "pulse: debugfs 里没有 WL_REG_ON 条目（驱动未 request 该脚）——先确认 DTB 是否已生效"
  else
    say "pulse: gpio=$NUM，断电 200ms 再上电"
    modprobe -r dhdpci 2>/dev/null
    echo "$NUM" > /sys/class/gpio/export 2>/dev/null
    echo out > "/sys/class/gpio/gpio$NUM/direction" 2>/dev/null
    echo 0 > "/sys/class/gpio/gpio$NUM/value" 2>/dev/null
    sleep 0.2
    echo 1 > "/sys/class/gpio/gpio$NUM/value" 2>/dev/null
    sleep 0.3
    echo "$NUM" > /sys/class/gpio/unexport 2>/dev/null
    modprobe dhdpci 2>/dev/null || insmod "$KO_EXTRA" 2>/dev/null
    sleep 5; report
  fi
fi

say "FAIL: 四级阶梯全过完，wlan0 仍未出现"
dmesg 2>/dev/null | grep -iE 'dhdpcie|probe_attach|PCI_PROBE|gpio_wl_reg_on' | tail -n 15
exit 1
