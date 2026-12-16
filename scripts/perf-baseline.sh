#!/bin/sh
# 真机性能基线只读采集（不修改系统）：启动里程碑、内存、Kodi RSS、温度、失败单元、日志错误量。
# 用法: sh scripts/perf-baseline.sh [输出文件]   # 不传参数输出到 stdout
# 说明: 当前 VM 无真机节点/日志时字段输出 NA，不报错；真机执行后保存为基线 artifact。

if [ -n "${1:-}" ]; then
    exec >"$1" 2>&1
fi

kv() { printf '%s=%s\n' "$1" "$2"; }

kv timestamp "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
kv kernel "$(uname -r)"
kv uptime_s "$(cut -d' ' -f1 /proc/uptime 2>/dev/null || echo NA)"
kv loadavg "$(cat /proc/loadavg 2>/dev/null || echo NA)"

mem_total=NA
mem_avail=NA
if [ -r /proc/meminfo ]; then
    mem_total=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
    mem_avail=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
fi
kv mem_total_kb "$mem_total"
kv mem_available_kb "$mem_avail"

kodi_pid=$(pidof kodi.bin 2>/dev/null | awk '{print $1}')
if [ -z "$kodi_pid" ] && [ -r /var/run/kodi.pid ]; then
    kodi_pid=$(cat /var/run/kodi.pid 2>/dev/null)
fi
[ -n "$kodi_pid" ] || kodi_pid=NA
kv kodi_pid "$kodi_pid"
kodi_rss=NA
if [ "$kodi_pid" != NA ] && [ -r "/proc/$kodi_pid/status" ]; then
    kodi_rss=$(awk '/^VmRSS:/ {print $2}' "/proc/$kodi_pid/status")
fi
kv kodi_rss_kb "$kodi_rss"

bootlog=NA
if [ -d /flash/boot-trace ]; then
    # shellcheck disable=SC2012
    bootlog=$(ls -t /flash/boot-trace/boot-*.log 2>/dev/null | head -n1)
    [ -n "$bootlog" ] || bootlog=NA
fi
kv boot_log "$bootlog"
kv boot_count "$(cat /flash/boot-trace/boot-count 2>/dev/null || echo NA)"
if [ "$bootlog" != NA ] && [ -r "$bootlog" ]; then
    boot_summary=$(grep 'MILESTONE_SUMMARY' "$bootlog" 2>/dev/null | tail -n1)
    kv boot_summary "${boot_summary:-NA}"
else
    kv boot_summary NA
fi

temp_max=NA
for tz in /sys/class/thermal/thermal_zone*/temp; do
    [ -r "$tz" ] || continue
    t=$(cat "$tz" 2>/dev/null)
    case "$t" in ''|*[!0-9-]*) continue ;; esac
    if [ "$temp_max" = NA ] || [ "$t" -gt "$temp_max" ]; then
        temp_max=$t
    fi
done
kv thermal_max_mc "$temp_max"

failed_units=NA
if command -v systemctl >/dev/null 2>&1; then
    failed_units=$(systemctl --failed --no-legend 2>/dev/null | wc -l)
fi
kv systemd_failed_units "$failed_units"

kodi_log_errors=NA
if [ -r /storage/.kodi/temp/kodi.log ]; then
    kodi_log_errors=$(grep -cE 'error <general>|ERROR:' /storage/.kodi/temp/kodi.log 2>/dev/null)
fi
kv kodi_log_errors "$kodi_log_errors"

disk_used=NA
if [ -d /storage ]; then
    disk_used=$(df -k /storage 2>/dev/null | awk 'NR==2 {print $3}')
fi
kv storage_used_kb "$disk_used"
