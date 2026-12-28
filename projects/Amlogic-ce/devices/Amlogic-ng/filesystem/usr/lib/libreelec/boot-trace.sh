#!/bin/sh

# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro][DIAG] 启动取证守护进程 —— 只记录、不改动任何系统功能
# 证据写入 /flash/boot-trace/（/flash 是引导分区，整机重启不丢失，
# 断电后把 U 盘插到电脑即可直接读取 FAT 分区里的 boot-trace 目录）

TRACE_DIR=/flash/boot-trace
COUNT_FILE=$TRACE_DIR/boot-count
# [R130] /flash 初始为 ro；dtb-autoupdate/dtb-xml 或外部部署流程都可能中途
# 把它 remount,ro。旧逻辑所有写入带 2>/dev/null，被只读挡掉后静默丢收尾记录
# （boot-31 在 11.77s 后 /flash 变 ro，后续 alive/M3/SUMMARY 全丢）。
# 写盘前检测并重新 remount,rw；若启动时是 ro，则退出前恢复 ro。
FLASH_WAS_RO=0
flash_is_ro() {
  awk '$2 == "/flash" {print $4}' /proc/mounts 2>/dev/null | grep -q '^ro'
}
ensure_flash_rw() {
  if flash_is_ro; then
    mount -o remount,rw /flash 2>/dev/null
  fi
}
restore_flash_ro() {
  if [ "$FLASH_WAS_RO" = 1 ] && ! flash_is_ro; then
    mount -o remount,ro /flash 2>/dev/null
  fi
  return 0
}
# [R164] systemd 关机/停止时收敛 /flash 挂载状态后退出
trap 'restore_flash_ro; exit 0' TERM INT
MAX_LINES=2000
INTERVAL=3
# [R45/beta7] 连续多少轮看到 kodi.bin 存活即判定"已进桌面"并收尾退出。
# INTERVAL=3s * 5 = 15s 稳定窗口，足够跨过启动期 Kodi 反复重启/首帧渲染。
STABLE_HITS_DONE=5
# [R164] 取证循环最长 180s：Kodi 长时间不存活（如 crash handler 卡死）时不再无限
# 每 3s remount,rw + sync /flash，避免拖住关机/造成 FAT dirty（beta67 boot #2 空等 600s）。
MAX_TRACE_SECONDS=180

# 等 /flash 挂载就绪（initramfs 阶段以 ro 挂载）
i=0
while ! mountpoint -q /flash 2>/dev/null && [ $i -lt 30 ]; do
  sleep 1
  i=$((i + 1))
done
if flash_is_ro; then
  FLASH_WAS_RO=1
fi
ensure_flash_rw
mkdir -p "$TRACE_DIR" 2>/dev/null

# 启动次数：跨重启累加，用于量化"定时重启"的频率
n=1
if [ -f "$COUNT_FILE" ]; then
  c=$(cat "$COUNT_FILE" 2>/dev/null)
  case "$c" in ''|*[!0-9]*) n=1 ;; *) n=$((c + 1)) ;; esac
fi

BOOTLOG="$TRACE_DIR/boot-$n.log"

stamp() {
  printf '[%s up=%s] %s\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)" \
    "$(cut -d' ' -f1 /proc/uptime 2>/dev/null)" \
    "$*"
}

# [R265] 捕获上一轮内核 panic/硬复位留下的 pstore(ramoops) 日志。
# [R268] 提前到 header/计数落盘/sync 之前执行：beta112 在启动约 8.5~9.7s
# 写完 header 后即硬复位，旧顺序的 sync 可能尚未返回就断电，导致 pstore 与
# M1 全丢。这里仅依赖 /flash 已可写，先复制 pstore 与本次早期 dmesg 快照，
# 再写启动头与 boot-count；即使随后立刻复位，也能在下次启动读到线索。
capture_pstore() {
  src_root="$1"
  dst_root="$2"
  [ -d "$src_root" ] || return 0
  [ -n "$(ls -A "$src_root" 2>/dev/null)" ] || return 0
  mkdir -p "$dst_root" 2>/dev/null
  cp -a "$src_root"/. "$dst_root"/ 2>/dev/null
  PSTORE_NOTES="${PSTORE_NOTES}${PSTORE_NOTES:+; }$src_root -> $dst_root ($(ls -A "$dst_root" 2>/dev/null | tr '\n' ' '))"
}
PSTORE_NOTES=""
capture_pstore /sys/fs/pstore "$TRACE_DIR/pstore-$n"
capture_pstore /var/lib/systemd/pstore "$TRACE_DIR/pstore-systemd-$n"
{
  stamp "early dmesg snapshot (pre-header)"
  dmesg 2>/dev/null | tail -n 300
} > "$TRACE_DIR/dmesg-$n.log" 2>/dev/null
echo "$n" > "$COUNT_FILE" 2>/dev/null

# 每次启动的头信息：一次性锁定内核/DTB/启动标志等关键证据
ensure_flash_rw
{
  stamp "=== BOOT #$n ==="
  stamp "kernel=$(uname -r) $(uname -v)"
  stamp "dtb_model=$(tr -d '\000' < /proc/device-tree/model 2>/dev/null)"
  stamp "cmdline=$(tr '\000' ' ' < /proc/cmdline 2>/dev/null)"
  stamp "boot_status=$(cat /storage/.config/boot.status 2>/dev/null)"
  stamp "kodi_FAILED=$([ -d /storage/.kodi.FAILED ] && echo YES || echo no)"
  stamp "please_resize_me=$([ -f /storage/.please_resize_me ] && echo YES || echo no)"
  stamp "reset_hard=$([ -f /storage/.cache/reset_hard ] && echo YES || echo no)"
  stamp "reset_soft=$([ -f /storage/.cache/reset_soft ] && echo YES || echo no)"
  stamp "early_pstore=${PSTORE_NOTES:-none}"
} >> "$BOOTLOG" 2>/dev/null
sync

# [R51/beta11] 进桌面三里程碑耗时量化（全部用 /proc/uptime 秒，只读不改行为）
#   M1 = trace_start：boot-trace 服务启动（≈systemd late，userspace 可达的最早点）
#   M2 = kodi_first_alive：kodi.bin 首次出现（≈首帧前）
#   M3 = desktop_reached：kodi 稳定存活 STABLE_HITS_DONE 次
# 口径说明：kernel→systemd 段在 userspace 无法精确测，以 M1 作起点；相对耗时见汇总。
UP_M1=$(cut -d' ' -f1 /proc/uptime 2>/dev/null)
TRACE_START_UP="$UP_M1"
case "$TRACE_START_UP" in ''|*[!0-9]*) TRACE_START_UP=0 ;; esac
KODI_FIRST_UP=""
UP_M3=""
elapsed() { awk -v a="$1" -v b="$2" 'BEGIN{if(a==""||b=="")print "NA";else printf "%.1f",b-a}' 2>/dev/null; }
stamp "MILESTONE M1 trace_start(systemd) up=${UP_M1}s" >> "$BOOTLOG" 2>/dev/null

kodi_was_alive=0
crash_n=0
prev_crash=0
stable_hits=0
loop_n=0

while :; do
  ensure_flash_rw
  if pidof kodi.bin >/dev/null 2>&1; then
    kodi_alive=1
  else
    kodi_alive=0
  fi

  # [R51/beta11] M2：kodi.bin 首次存活（只记录第一次）
  if [ "$kodi_alive" = 1 ] && [ -z "$KODI_FIRST_UP" ]; then
    KODI_FIRST_UP=$(cut -d' ' -f1 /proc/uptime 2>/dev/null)
    stamp "MILESTONE M2 kodi_first_alive up=${KODI_FIRST_UP}s" >> "$BOOTLOG" 2>/dev/null
  fi

  crashes=$(wc -l < /run/libreelec/crashes.dat 2>/dev/null | tr -d ' ')
  [ -z "$crashes" ] && crashes=0

  memfree=$(awk '/^MemAvailable:/{print int($2/1024)}' /proc/meminfo 2>/dev/null)
  stamp "kodi_alive=$kodi_alive crashes=$crashes boot_status=$(cat /storage/.config/boot.status 2>/dev/null) memfree=${memfree:-?}" >> "$BOOTLOG" 2>/dev/null

  # 崩溃计数增长（core dump 路径）→ 立即归档现场
  if [ "$crashes" -gt "$prev_crash" ] 2>/dev/null; then
    crash_n=$((crash_n + 1))
    ensure_flash_rw
    {
      stamp "=== CRASH EVENT #$crash_n (crashes.dat=$crashes) ==="
      stamp "--- dmesg tail ---"
      dmesg 2>/dev/null | tail -n 100
      stamp "--- kodi.log tail ---"
      tail -n 150 /storage/.kodi/temp/kodi.log 2>/dev/null
      stamp "--- kodi_crash.log ---"
      tail -n 100 /storage/.kodi/temp/kodi_crash.log 2>/dev/null
    } >> "$TRACE_DIR/crash-$n-$crash_n.log" 2>/dev/null
    sync
  fi

  # kodi 由"活"转"死"且未走崩溃计数 → 记录退出瞬间（重启/safe-mode 路径）
  if [ "$kodi_was_alive" = 1 ] && [ "$kodi_alive" = 0 ] && [ "$crashes" -le "$prev_crash" ] 2>/dev/null; then
    ensure_flash_rw
    stamp "!!! kodi.bin DISAPPEARED (no crash increment) - likely systemctl restart or OOM-kill" >> "$BOOTLOG" 2>/dev/null
    dmesg 2>/dev/null | tail -n 60 >> "$TRACE_DIR/exit-$n-$crash_n.log" 2>/dev/null
    sync
  fi
  prev_crash=$crashes
  kodi_was_alive=$kodi_alive

  # 环形裁剪，避免写满 /flash（FAT 分区）
  lines=$(wc -l < "$BOOTLOG" 2>/dev/null | tr -d ' ')
  if [ "${lines:-0}" -gt "$MAX_LINES" ]; then
    tail -n 1200 "$BOOTLOG" > "$BOOTLOG.tmp" 2>/dev/null && mv "$BOOTLOG.tmp" "$BOOTLOG" 2>/dev/null
  fi

  # [R45/beta7] 进桌面后收尾：kodi 已稳定存活即认为进入桌面，写一条收尾证据后
  # 主动退出，不再每 INTERVAL 秒 sync U 盘（文档：进桌面后持续 sync 是卡顿源）。
  # 仅记录一次，然后 exit 0；service 侧 Restart=no 保证不再被拉起。
  if [ "$kodi_alive" = 1 ]; then
    stable_hits=$((stable_hits + 1))
  else
    stable_hits=0
  fi
  if [ "$stable_hits" -ge "$STABLE_HITS_DONE" ]; then
    UP_M3=$(cut -d' ' -f1 /proc/uptime 2>/dev/null)
    # [R51/beta11] 三里程碑汇总：M1→M2=systemd到kodi首帧, M2→M3=首帧到桌面, M1→M3=总耗时
    # [R130] 收尾写入前再次确保 /flash 可写，避免被其他服务 remount,ro 静默丢行
    ensure_flash_rw
    {
      stamp "MILESTONE M3 desktop_reached up=${UP_M3}s"
      stamp "=== DESKTOP REACHED: kodi stable ${stable_hits}x, stop tracing (no more /flash sync) ==="
      stamp "MILESTONE_SUMMARY M1=${UP_M1}s M2=${KODI_FIRST_UP:-NA}s M3=${UP_M3}s m1_to_m2=$(elapsed "$UP_M1" "$KODI_FIRST_UP")s m2_to_m3=$(elapsed "$KODI_FIRST_UP" "$UP_M3")s total=$(elapsed "$UP_M1" "$UP_M3")s"
    } >> "$BOOTLOG" 2>/dev/null
    sync
    restore_flash_ro
    exit 0
  fi

  # [R164] 有界取证：超过 MAX_TRACE_SECONDS 无论 Kodi 是否稳定都收尾退出
  NOW_UP=$(cut -d' ' -f1 /proc/uptime 2>/dev/null)
  case "$NOW_UP" in ''|*[!0-9]*) NOW_UP=0 ;; esac
  if [ $((NOW_UP - TRACE_START_UP)) -ge "$MAX_TRACE_SECONDS" ]; then
    ensure_flash_rw
    stamp "=== TRACE TIMEOUT: kodi not stable after ${MAX_TRACE_SECONDS}s, stop tracing ===" >> "$BOOTLOG" 2>/dev/null
    sync
    restore_flash_ro
    exit 0
  fi

  # [R261] 不再每 3 秒对 USB /flash 全盘 sync（会与同盘 Kodi DB/日志争 I/O，
  # 把冷启动拖到 20~30s 增加进桌面失败概率）；每 4 轮 alive（约 12s）落盘一次，
  # 崩溃/退出事件、M1/M2/M3、超时收尾仍有独立同步。
  loop_n=$((loop_n + 1))
  if [ $((loop_n % 4)) -eq 0 ]; then
    sync
  fi
  sleep "$INTERVAL"
done
