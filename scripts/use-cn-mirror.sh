#!/usr/bin/env bash
# 把 GitHub 源码/下载链接改为国内镜像代理（ghfast.top）
# 覆盖：md 文档 + CoreELEC-cpm 的 package.mk（PKG_URL / PKG_SITE）
# 用法：bash scripts/use-cn-mirror.sh --dry-run | --apply | --restore
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MIRROR="https://ghfast.top/"
BACKUP="$ROOT/backup/mirror-bak"
MANIFEST="$BACKUP/changed_files.txt"
MODE="${1:---dry-run}"

# 收集待改文件：md + package.mk（含 github.com URL）
collect() {
  {
    grep -rlE 'https?://github\.com/' "$ROOT" --include="*.md" 2>/dev/null || true
    grep -rlE 'https?://github\.com/' "$ROOT/CoreELEC-cpm" --include="package.mk" 2>/dev/null || true
  } | grep -v '/\.git/' | grep -v '/backup/' | grep -v '/cache/' | sort -u
}

do_dry_run() {
  local files; files=$(collect)
  local cnt; cnt=$(echo "$files" | grep -c . || true)
  echo "=== DRY RUN：将把 GitHub 链接改为 $MIRROR ==="
  echo "待改文件数：$cnt"
  echo "预计替换链接数：$(echo "$files" | xargs -r grep -hoE 'https?://github\.com/' 2>/dev/null | wc -l)"
  echo "备份目标：$BACKUP"
  echo "执行：bash scripts/use-cn-mirror.sh --apply"
}

do_apply() {
  mkdir -p "$BACKUP"
  : > "$MANIFEST"
  local files; files=$(collect)
  local n=0 total=0
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    local rel="${f#$ROOT/}"
    local cnt; cnt=$(grep -oE 'https?://github\.com/' "$f" | wc -l)
    [ "$cnt" -eq 0 ] && continue
    mkdir -p "$BACKUP/$(dirname "$rel")"
    [ -f "$BACKUP/$rel" ] || cp -a "$f" "$BACKUP/$rel"
    # 只替换 URL 前缀，保留路径与变量
    sed -i -E 's#https?://github\.com/#https://ghfast.top/https://github.com/#g' "$f"
    echo "$rel|$cnt" >> "$MANIFEST"
    n=$((n+1)); total=$((total+cnt))
  done <<< "$files"
  echo "=== APPLY 完成：修改 $n 个文件，$total 处链接 ==="
  echo "备份：$BACKUP"
}

do_restore() {
  [ -f "$MANIFEST" ] || { echo "无 manifest"; return 1; }
  echo "=== RESTORE ==="
  while IFS='|' read -r rel cnt; do
    [ -f "$BACKUP/$rel" ] && cp -a "$BACKUP/$rel" "$ROOT/$rel"
  done < "$MANIFEST"
  echo "还原完成"
}

case "$MODE" in
  --dry-run) do_dry_run ;;
  --apply)   do_apply ;;
  --restore) do_restore ;;
  *) echo "用法：$0 --dry-run|--apply|--restore"; exit 1 ;;
esac
