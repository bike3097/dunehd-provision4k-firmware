#!/usr/bin/env bash
# 清理历史残留（Phase G / Aurora4Pro 蓝光机）
#   - 发行版默认 ADDITIONAL_DRIVERS 的 13 个 Phase E 已删驱动死引用
#   - 2 个孤儿内核补丁目录（RTL8812AU / RTL8822BU-aml，kernel 5.15 残留）
#   - 7 个编辑过程 .bak/.bak2 临时文件
#   - 8 个 Python/静态检查缓存目录（可重建）
# 用法：bash scripts/clean-history-residue.sh --dry-run | --apply | --restore
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CE="$ROOT/CoreELEC-cpm"
BACKUP="$ROOT/backup/history-residue-backup"
MANIFEST="$BACKUP/removed_manifest.txt"

MODE="${1:---dry-run}"

# ---- 待删配置死引用（改前先备份原文件；改为与设备 options 一致的干净白名单）----
CFG="$CE/distributions/CoreELEC/options"
CFG_OLD_LINE64='  ADDITIONAL_DRIVERS="gpu-aml openvfd-driver media_modules-aml wifi_dummy-aml ap6xxx-aml'
CFG_OLD_LINE65='                     uwe5631-aml RTL8812AU RTL8822BU-aml RTL8822CS-aml RTL8822CU-aml'
CFG_OLD_LINE66='                     RTL8851BU RTL8852BS-aml RTL8152-aml RTL8723DS-aml w1-aml"'
CFG_NEW='  ADDITIONAL_DRIVERS="gpu-aml media_modules-aml"'

# ---- 孤儿补丁目录（源码已删 + 内核版本不匹配 + 零引用）----
ORPHAN_PATCH_DIRS=(
  "projects/Amlogic-ce/patches/RTL8812AU"
  "projects/Amlogic-ce/patches/RTL8822BU-aml"
)

# ---- 编辑过程临时备份（正式文件均健在）----
BAK_FILES=(
  "scripts/autostart.sh.bak"
  "scripts/autostart.sh.bak2"
  "scripts/pack-all.sh.bak"
  "scripts/pack-all.sh.bak2"
  "device-guard/files/device_guard.sh.bak"
  "device-guard/tests/test_device_guard.sh.bak"
  "CoreELEC-cpm/projects/Amlogic-ce/devices/Amlogic-ng/options.bak"
)

# ---- 可重建缓存 ----
CACHE_DIRS=(
  "scripts/__pycache__"
  ".ruff_cache"
  ".mypy_cache"
  "CoreELEC-cpm/packages/addons/script/steamlink/source/__pycache__"
  "CoreELEC-cpm/packages/addons/script/dune-settings/source/__pycache__"
  "backup/ant-audit-bak/scripts.src/__pycache__"
  "backup/ant-audit-bak/addons.src/steamlink/source/__pycache__"
  "backup/ant-audit-bak/addons.src/dune-settings/source/__pycache__"
)

log() { printf '%s\n' "$*"; }

do_dry_run() {
  log "=== DRY RUN：将清理以下历史残留 ==="
  log "[配置死引用] $CFG"
  if grep -q 'openvfd-driver' "$CFG" 2>/dev/null; then
    log "  - ADDITIONAL_DRIVERS 13 个已删驱动引用 -> 收敛为 'gpu-aml media_modules-aml'"
  else
    log "  - （已清理或格式不符，跳过）"
  fi
  log "[孤儿内核补丁] ${#ORPHAN_PATCH_DIRS[@]} 个目录"
  for d in "${ORPHAN_PATCH_DIRS[@]}"; do
    [ -e "$CE/$d" ] && log "  - $d" || log "  - $d（不存在，跳过）"
  done
  log "[临时 .bak] ${#BAK_FILES[@]} 个文件"
  for f in "${BAK_FILES[@]}"; do
    [ -e "$ROOT/$f" ] && log "  - $f" || log "  - $f（不存在，跳过）"
  done
  log "[可重建缓存] ${#CACHE_DIRS[@]} 个目录"
  for d in "${CACHE_DIRS[@]}"; do
    [ -e "$ROOT/$d" ] && log "  - $d" || log "  - $d（不存在，跳过）"
  done
  log ""
  log "备份目标：$BACKUP"
  log "执行：bash scripts/clean-history-residue.sh --apply"
}

do_apply() {
  mkdir -p "$BACKUP/config" "$BACKUP/patches" "$BACKUP/bak-files"
  : > "$MANIFEST"

  # 1) 配置：整文件备份后精确替换三行
  if grep -q 'openvfd-driver' "$CFG" 2>/dev/null; then
    cp -f "$CFG" "$BACKUP/config/CoreELEC-options.orig"
    python3 - "$CFG" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
old = ('  ADDITIONAL_DRIVERS="gpu-aml openvfd-driver media_modules-aml wifi_dummy-aml ap6xxx-aml\n'
       '                     uwe5631-aml RTL8812AU RTL8822BU-aml RTL8822CS-aml RTL8822CU-aml\n'
       '                     RTL8851BU RTL8852BS-aml RTL8152-aml RTL8723DS-aml w1-aml"')
new = '  ADDITIONAL_DRIVERS="gpu-aml media_modules-aml"'
assert old in s, "ADDITIONAL_DRIVERS 原文未匹配，拒绝修改"
open(p, 'w', encoding='utf-8').write(s.replace(old, new, 1))
print("  配置替换完成")
PY
    echo "config|distributions/CoreELEC/options|ADDITIONAL_DRIVERS 13 dead refs -> gpu-aml media_modules-aml" >> "$MANIFEST"
  else
    log "  配置：无需修改（已清理）"
  fi

  # 2) 孤儿补丁：整目录备份后删除
  for d in "${ORPHAN_PATCH_DIRS[@]}"; do
    if [ -e "$CE/$d" ]; then
      mkdir -p "$BACKUP/patches/$(dirname "$d")"
      cp -a "$CE/$d" "$BACKUP/patches/$d"
      rm -rf "$CE/$d"
      echo "patch|$d" >> "$MANIFEST"
      log "  已删补丁：$d"
    fi
  done

  # 3) 临时 .bak：备份后删除
  for f in "${BAK_FILES[@]}"; do
    if [ -e "$ROOT/$f" ]; then
      mkdir -p "$BACKUP/bak-files/$(dirname "$f")"
      cp -a "$ROOT/$f" "$BACKUP/bak-files/$f"
      rm -f "$ROOT/$f"
      echo "bak|$f" >> "$MANIFEST"
      log "  已删临时文件：$f"
    fi
  done

  # 4) 缓存：直接删（可重建，无需备份）
  for d in "${CACHE_DIRS[@]}"; do
    if [ -e "$ROOT/$d" ]; then
      rm -rf "$ROOT/$d"
      echo "cache|$d" >> "$MANIFEST"
      log "  已删缓存：$d"
    fi
  done

  log ""
  log "=== APPLY 完成。备份：$BACKUP ==="
  log "manifest 条目数：$(grep -c . "$MANIFEST" 2>/dev/null || echo 0)"
}

do_restore() {
  [ -f "$MANIFEST" ] || { log "无 manifest，无法 restore"; return 1; }
  log "=== RESTORE：从 $BACKUP 还原 ==="
  # 配置
  if [ -f "$BACKUP/config/CoreELEC-options.orig" ]; then
    cp -f "$BACKUP/config/CoreELEC-options.orig" "$CFG"
    log "  已还原配置"
  fi
  # 补丁
  while IFS='|' read -r kind item rest; do
    case "$kind" in
      patch) cp -a "$BACKUP/patches/$item" "$CE/$item" 2>/dev/null && log "  已还原补丁 $item" || true ;;
      bak)   cp -a "$BACKUP/bak-files/$item" "$ROOT/$item" 2>/dev/null && log "  已还原 $item" || true ;;
    esac
  done < "$MANIFEST"
  log "=== RESTORE 完成（缓存不还原，可自动生成）==="
}

case "$MODE" in
  --dry-run) do_dry_run ;;
  --apply)   do_apply ;;
  --restore) do_restore ;;
  *) log "用法：$0 --dry-run | --apply | --restore"; exit 1 ;;
esac
