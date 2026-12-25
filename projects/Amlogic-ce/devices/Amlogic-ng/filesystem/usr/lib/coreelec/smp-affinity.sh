#!/bin/sh

# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2018-present Team CoreELEC (https://coreelec.org)

# R251: CPU1 专供 WiFi（dhdpcie MSI IRQ + dhd DPC kthread + RX NAPI 默认 CPU1），
#   把原本挤在 CPU1 的 vdec-0 / hdmi_aocec / pre_di 迁到 CPU2/CPU3，避免 4K
#   播放或 CEC 中断与 WiFi 软中断争抢导致网络假死、CPU1 soft lockup。
#   CPU2: vdec-0 + hdmi_aocec + eth0 + ir-meson；CPU3: vdec-1 + pre_di + usb + afifo0。
#   若某个平台只有 2/3 个核，assign_irq 会退回可用 CPU（不会写非法 mask）。

SMP="../smp_affinity"

assign_irq() {
    pattern="$1"
    cpu="$2"
    [ -d "/sys/devices/system/cpu/cpu$cpu" ] || cpu=1
    aff=$((1 << cpu))
    haff=`printf '%x\n' $aff`
    for i in `find /proc/irq/ -name "$pattern" 2>/dev/null`; do
        if [ -f "$i/$SMP" ]; then
            echo "echo $haff > $i/$SMP"
            echo $haff > "$i/$SMP"
        fi
    done
}

assign_irq 'dhdpcie:*' 1
assign_irq 'hdmi_aocec*' 2
assign_irq 'eth0' 2
assign_irq 'ir-meson' 2
assign_irq 'vdec-0' 2
assign_irq 'vdec-1' 3
assign_irq 'pre_di' 3
assign_irq 'xhci-hcd:usb1' 3
assign_irq 'afifo0' 3

exit 0
