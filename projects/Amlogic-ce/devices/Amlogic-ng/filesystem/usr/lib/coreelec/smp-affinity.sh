#!/bin/sh

# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2018-present Team CoreELEC (https://coreelec.org)

# R251: CPU1 专供 WiFi（dhdpcie MSI IRQ + dhd DPC kthread + RX NAPI 默认 CPU1），
#   把原本挤在 CPU1 的 vdec-0 / hdmi_aocec / pre_di 迁到 CPU2/CPU3，避免 4K
#   播放或 CEC 中断与 WiFi 软中断争抢导致网络假死、CPU1 soft lockup。
#   CPU2: vdec-0 + hdmi_aocec + eth0 + ir-meson；CPU3: vdec-1 + pre_di + usb + afifo0。
#   若某个平台只有 2/3 个核，assign_irq 会退回可用 CPU（不会写非法 mask）。

assign_irq() {
    pattern="$1"
    cpu="$2"
    [ -d "/sys/devices/system/cpu/cpu$cpu" ] || cpu=1
    aff=$((1 << cpu))
    haff=$(printf '%x\n' "$aff")
    # [R261] /proc/irq/N/<action> 本身是动作名文件，smp_affinity 在父目录 /proc/irq/N/。
    # 旧实现拼成 /proc/irq/N/<action>/../smp_affinity 且未抑制写错误，日志出现 EIO；
    # 同时 echo 调试行会污染 stdout。这里只取父目录并静默忽略不可写的 IRQ。
    find /proc/irq -mindepth 2 -maxdepth 2 -name "$pattern" 2>/dev/null |
        while IFS= read -r action; do
            irqdir=$(dirname "$action")
            [ -f "$irqdir/smp_affinity" ] || continue
            printf '%s\n' "$haff" > "$irqdir/smp_affinity" 2>/dev/null || true
        done
}

# [R273] 默认关闭 IRQ 亲和改写，恢复 beta105 的启动行为：
#   beta105 及以前 $SMP 未定义，本脚本实际未写入任何 smp_affinity；
#   beta107(R261) 修正路径后，脚本第一次真正生效，而 beta107 起每次启动失败
#   （约 8.5~12s 起写入/读数后中断，约 5s 后硬复位）都正好落在
#   graphical.target → smp-affinity.service → kodi.service 的启动顺序点上。
#   先默认不写亲和性（不影响 WiFi 功能，只撤销 CPU 隔离优化），用真机确认
#   是否恢复进桌面；确认后再用配置开关做受控 A/B 验证。
#   需要启用时：echo 'SMP_AFFINITY_ENABLE=yes' > /storage/.config/smp-affinity.conf
SMP_AFFINITY_CONF="${SMP_AFFINITY_CONF:-/storage/.config/smp-affinity.conf}"
if [ -r "$SMP_AFFINITY_CONF" ]; then
    # shellcheck source=/dev/null
    . "$SMP_AFFINITY_CONF"
fi
if [ "${SMP_AFFINITY_ENABLE:-no}" != "yes" ]; then
    exit 0
fi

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
