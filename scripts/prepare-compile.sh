#!/usr/bin/env bash
# 全量编译前置：把不可达的境外源重写到国内可达镜像（可回滚）
# 用法: bash scripts/prepare-compile.sh --apply | --restore
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/CoreELEC-cpm"
BAK="$ROOT/backup/compile-prep-bak"
MAN="$BAK/changed_files.txt"
MODE="${1:---apply}"

backup_file() {
  local f="$1"
  local rel="${f#$ROOT/}"
  mkdir -p "$BAK/$(dirname "$rel")"
  [ -f "$BAK/$rel" ] || cp -a "$f" "$BAK/$rel"
  echo "$rel" >> "$MAN"
}

do_apply() {
  mkdir -p "$BAK"; : > "$MAN"
  local n=0
  # 1) GitHub 直连 -> ghfast.top 代理（package.mk）
  while IFS= read -r f; do
    backup_file "$f"
    sed -i -E 's#https?://github\.com/#https://ghfast.top/https://github.com/#g' "$f"
    n=$((n+1))
  done < <(grep -rlE 'https?://github\.com/' "$SRC" --include="package.mk" 2>/dev/null | grep -v '/backup/')

  # 2) Debian ftp/deb 主站 -> 阿里云镜像
  while IFS= read -r f; do
    backup_file "$f"
    sed -i -E 's#https?://(ftp|deb)\.debian\.org/debian/#https://mirrors.aliyun.com/debian/#g' "$f"
    n=$((n+1))
  done < <(grep -rlE 'https?://(ftp|deb)\.debian\.org' "$SRC" --include="package.mk" 2>/dev/null | grep -v '/backup/')

  echo "=== APPLY 完成: 重写 $n 个文件 ==="
  echo "备份: $BAK"
}

do_restore() {
  [ -f "$MAN" ] || { echo "无 manifest"; return 1; }
  while IFS= read -r rel; do [ -f "$BAK/$rel" ] && cp -a "$BAK/$rel" "$ROOT/$rel"; done < "$MAN"
  echo "=== RESTORE 完成 ==="
}

case "$MODE" in
  --apply) do_apply ;;
  --restore) do_restore ;;
  *) echo "用法: $0 --apply|--restore"; exit 1 ;;
esac
