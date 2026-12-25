#!/bin/sh

LOG=/storage/kodi-fs-maintain.log
STAMP=/storage/.kodi-fs-maintain.stamp
DBDIR=/storage/.kodi/userdata/Database
ADDONDATA=/storage/.kodi/userdata/addon_data
DEFRAG_PATHS="/storage/.kodi/userdata"
MODE="${1:-boot}"
[ -r /storage/.config/kodi-fs-maintain.conf ] && . /storage/.config/kodi-fs-maintain.conf
KDR_PERSIST=/storage/.kodi-data.persist
[ -r /etc/kodi-data-ram.conf ] && . /etc/kodi-data-ram.conf
[ -r /storage/.config/kodi-data-ram.conf ] && . /storage/.config/kodi-data-ram.conf
[ -d "$KDR_PERSIST" ] && DEFRAG_PATHS="$DEFRAG_PATHS $KDR_PERSIST"

[ -f "$LOG" ] && [ "$(wc -c < "$LOG")" -gt 262144 ] && mv -f "$LOG" "$LOG.1"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"; }

build_id() { sed -n 's/^BUILD_ID=//p' /etc/os-release | tr -d '"'; }

storage_is_ext4() { grep -q " /storage ext4 " /proc/mounts; }

speed_probe() {
  command -v python3 >/dev/null || { echo "write-speed probe unavailable (no python3)"; return; }
  python3 -c '
import os, time
p = "/storage/.kfm-probe"
buf = os.urandom(1048576)
t0 = time.time()
f = open(p, "wb")
for i in range(8):
    f.write(buf)
f.flush()
os.fsync(f.fileno())
f.close()
dt = time.time() - t0
os.unlink(p)
print("write-speed %.1f KB/s (8 MB fsync)" % (8192.0 / dt))'
}

score() {
  command -v filefrag >/dev/null && filefrag "$DBDIR"/*.db >> "$LOG" 2>&1
  if command -v e4defrag >/dev/null && storage_is_ext4; then
    for p in $DEFRAG_PATHS; do
      e4defrag -c "$p" 2>/dev/null | grep -aE "Fragmentation score|Average size" >> "$LOG"
    done
  fi
  log "$(speed_probe)"
}

vacuum_db() {
  db=$1
  [ -f "$db" ] || return 0
  n=${db#/storage/.kodi/userdata/}
  ic=$(sqlite3 "$db" "PRAGMA integrity_check;" 2>&1 | head -1)
  if [ "$ic" = "ok" ]; then
    sqlite3 "$db" "PRAGMA wal_checkpoint(TRUNCATE);" >/dev/null 2>&1
    if sqlite3 "$db" "VACUUM;" 2>>"$LOG"; then log "vacuum ok: $n"; else log "vacuum FAILED: $n"; fi
  else
    log "integrity NOT ok, vacuum skipped: $n: $ic"
  fi
}

full_pass() {
  log "=== maintenance start (build $(build_id), mode $MODE)"
  score
  # [R37-FIX] 关键：后台模式(Kodi 已运行)下绝不 stop kodi、不做 VACUUM/e4defrag。
  #   - VACUUM 需要独占 SQLite 库，Kodi 运行时无法安全执行，只会空耗且阻塞；
  #   - e4defrag 全盘整理是分钟级，且必须停库才有效，在线跑无意义；
  #   这两项是"重启进桌面慢 5-6 分钟"的直接原因。
  # 现在只做不干扰 Kodi 的 fstrim（Discard）+ 只读碎片评估，保持 flash 健康。
  was=$(systemctl is-active kodi 2>/dev/null)
  # [R240] kodi 正在启动/停止/重载时也属于在线窗口，不能在此时执行独占 VACUUM。
  case "$was" in
    active|activating|reloading|deactivating|maintenance)
      log "kodi $was: online light maintenance (no stop, no VACUUM, no e4defrag)"
      if ! fstrim -v /storage >> "$LOG" 2>&1; then
        log "fstrim: discard not supported on this device"
      fi
      sync
      echo "$(build_id) $(date +%s)" > "$STAMP"
      score
      log "=== maintenance done (online light)"
      return 0
      ;;
  esac

  # 仅当 Kodi 未运行时（例如维护模式/恢复模式）才做完整 VACUUM + defrag
  if command -v sqlite3 >/dev/null; then
    for db in "$DBDIR"/*.db; do
      vacuum_db "$db"
    done
    # 不用 read -d''（dash 不支持；fs 下 db 文件名不含换行）
    find "$ADDONDATA" -type f -name '*.db' 2>/dev/null | while IFS= read -r db; do
      vacuum_db "$db"
    done
  else
    log "sqlite3 unavailable, vacuum skipped"
  fi
  if command -v e4defrag >/dev/null && storage_is_ext4; then
    for p in $DEFRAG_PATHS; do
      e4defrag "$p" 2>&1 | grep -aE "Success|Failure" >> "$LOG"
    done
  else
    log "e4defrag unavailable or /storage not ext4, defrag skipped"
  fi
  if ! fstrim -v /storage >> "$LOG" 2>&1; then
    log "fstrim: discard not supported on this device"
  fi
  sync
  echo "$(build_id) $(date +%s)" > "$STAMP"
  score
  log "=== maintenance done (full, kodi was inactive)"
}

case "$MODE" in
  check)
    log "--- check (build $(build_id))"
    score
    tail -n 15 "$LOG"
    ;;
  boot)
    cur=$(build_id)
    if [ -r "$STAMP" ]; then
      read -r old_id _rest < "$STAMP"   # _rest 占位：时间戳字段当前不用，但保留读取以校验整行
      [ "$old_id" = "$cur" ] && exit 0
      log "trigger: build changed $old_id -> $cur"
    else
      log "trigger: first boot run"
    fi
    full_pass
    ;;
  run)
    if grep -q "device name" /sys/class/vdec/vdec_status 2>/dev/null; then
      log "skipped: playback active"
      exit 0
    fi
    log "trigger: manual"
    full_pass
    ;;
esac
