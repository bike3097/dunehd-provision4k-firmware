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

# [R273] 早抓上一轮 Kodi/自愈日志：panic/复位前 Kodi 可能已写启动日志；
# 本次 Kodi 一旦拉起会覆盖 kodi.log，必须在 Kodi 启动前保存到 /flash。
for _prev_pair in \
  "/storage/.kodi/temp/kodi.log:prev-kodi-$n.log" \
  "/storage/.kodi/temp/kodi_crash.log:prev-kodi-crash-$n.log" \
  "/storage/.kodi/temp/wifi-selfheal.log:prev-wifi-selfheal-$n.log"; do
  _prev_src=${_prev_pair%%:*}
  _prev_dst=${_prev_pair#*:}
  [ -s "$_prev_src" ] || continue
  tail -n 2000 "$_prev_src" > "$TRACE_DIR/$_prev_dst" 2>/dev/null || true
done

# [R273] CoreELEC 不会自动挂载 pstore 文件系统：/sys/fs/pstore 只是空目录，
# 旧 capture_pstore 读空目录导致无论是否有 ramoops 日志都报 early_pstore=none。
# 先 mount -t pstore pstore /sys/fs/pstore 再复制，才能拿到上一轮 panic 现场。
PSTORE_MOUNT_STATE="unmounted"
if mountpoint -q /sys/fs/pstore 2>/dev/null; then
  PSTORE_MOUNT_STATE="mounted"
elif mount -t pstore pstore /sys/fs/pstore 2>/dev/null; then
  PSTORE_MOUNT_STATE="mounted-now"
fi

# [R265] 捕获上一轮内核 panic/硬复位留下的 pstore(ramoops) 日志。
# [R268] 提前到 header/计数落盘/sync 之前执行：beta112 在启动约 8.5~9.7s
# 写完 header 后即硬复位，旧顺序的 sync 可能尚未返回就断电，导致 pstore 与
# M1 全丢。这里仅依赖 /flash 已可写，先复制 pstore 与本次早期 dmesg 快照，
# 再写启动头与 boot-count；即使随后立刻复位，也能在下次启动读到线索。
capture_pstore() {
  src_root="$1"
  dst_root="$2"
  [ -d "$src_root" ] || return 0
  if [ -z "$(ls -A "$src_root" 2>/dev/null)" ]; then
    PSTORE_NOTES="${PSTORE_NOTES}${PSTORE_NOTES:+; }$src_root empty"
    return 0
  fi
  mkdir -p "$dst_root" 2>/dev/null
  cp -a "$src_root"/. "$dst_root"/ 2>/dev/null
  PSTORE_NOTES="${PSTORE_NOTES}${PSTORE_NOTES:+; }$src_root -> $dst_root ($(ls -A "$dst_root" 2>/dev/null | tr '\n' ' '))"
}
PSTORE_NOTES="pstore_fs=$PSTORE_MOUNT_STATE"
capture_pstore /sys/fs/pstore "$TRACE_DIR/pstore-$n"
capture_pstore /var/lib/systemd/pstore "$TRACE_DIR/pstore-systemd-$n"
if [ -s /proc/last_kmsg ]; then
  cp /proc/last_kmsg "$TRACE_DIR/last_kmsg-$n.log" 2>/dev/null || true
  PSTORE_NOTES="${PSTORE_NOTES}${PSTORE_NOTES:+; }/proc/last_kmsg copied"
fi
{
  stamp "early dmesg snapshot (pre-header)"
  dmesg 2>/dev/null | tail -n 300
} > "$TRACE_DIR/dmesg-$n.log" 2>/dev/null
DMESG_MARK=$(dmesg 2>/dev/null | wc -l | tr -d ' ')
case "$DMESG_MARK" in ''|*[!0-9]*) DMESG_MARK=0 ;; esac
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
# [R273] 先写 M1 + 首次快照再 sync：旧顺序 sync 慢时 panic/复位会吞掉 M1，
# 新顺序让 M1 与启动头同批落盘（不依赖 dbus/systemctl，避免早期启动阻塞）。
stamp "MILESTONE M1 trace_start(systemd) up=${UP_M1}s" >> "$BOOTLOG" 2>/dev/null
_init_kodi=0
pidof kodi.bin >/dev/null 2>&1 && _init_kodi=1
_init_mem=$(awk '/^MemAvailable:/{print int($2/1024)}' /proc/meminfo 2>/dev/null)
stamp "initial kodi_alive=${_init_kodi} crashes=0 boot_status=$(cat /storage/.config/boot.status 2>/dev/null) memfree=${_init_mem:-?}" >> "$BOOTLOG" 2>/dev/null
sync

kodi_was_alive=0
crash_n=0
prev_crash=0
stable_hits=0
loop_n=0

while :; do
  ensure_flash_rw

  # [R273] 实时 dmesg 增量落盘（只在前 60 秒）：旧 dmesg-N.log 是启动时抓的
  # tail 300，panic 前 1~3 秒的新内核日志完全没有记录；每次有新增行就追加到
  # live-N.log 并单文件 fsync，确保复现复位时能拿到最后一屏内核日志。
  NOW_UP=$(cut -d' ' -f1 /proc/uptime 2>/dev/null)
  case "$NOW_UP" in ''|*[!0-9]*) NOW_UP=0 ;; esac
  if [ "$NOW_UP" -lt 60 ] && [ "$DMESG_MARK" -gt 0 ]; then
    _new_dmesg=$(dmesg 2>/dev/null | tail -n +$((DMESG_MARK + 1)) 2>/dev/null)
    if [ -n "$_new_dmesg" ]; then
      {
        stamp "--- live dmesg delta (from line $((DMESG_MARK + 1))) ---"
        printf '%s\n' "$_new_dmesg"
      } >> "$TRACE_DIR/live-$n.log" 2>/dev/null
      DMESG_MARK=$(dmesg 2>/dev/null | wc -l | tr -d ' ')
      case "$DMESG_MARK" in ''|*[!0-9]*) DMESG_MARK=0 ;; esac
      # 只 fsync live 文件本身，避免每 1 秒全局 sync 拖慢启动/挤占 U 盘 I/O
      if command -v python3 >/dev/null 2>&1; then
        python3 -c 'import os,sys; fd=os.open(sys.argv[1], os.O_RDWR|os.O_APPEND); os.fsync(fd); os.close(fd)' \
          "$TRACE_DIR/live-$n.log" 2>/dev/null || true
      fi
    fi
  fi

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
  if [ "$NOW_UP" -ge 30 ] && [ $((loop_n % 4)) -eq 0 ]; then
    sync
  fi
  # [R273] 启动前 30 秒每 1 秒采样一次（旧 3 秒间隔在 12~15s 复位的机器上
  # 最多只留下 1 条 alive）；30 秒后恢复 3 秒，避免进桌面后增加 I/O。
  if [ "$NOW_UP" -lt 30 ]; then
    sleep 1
  else
    sleep "$INTERVAL"
  fi
done
