#!/usr/bin/env bash
# 第三方依赖库源码裁剪（极简蓝光机 / 腾讯极光4 Pro）
# 注意：必须用 bash 运行（IFS=$'\t' 为 bash 语法，dash 不支持）
# 依据：CoreELEC 官方 genbuildplan 以 image 为触发包算出的真实构建闭包（303/1080 包）。
# 删除：闭包外、且未被任何闭包内包以 PKG_DEPENDS/get_pkg_*/SOURCES 引用的 Packages 源码目录。
# 用法：
#   bash scripts/prune-deps.sh --dry-run    # 只看会删什么
#   bash scripts/prune-deps.sh --apply      # 备份后删除
#   bash scripts/prune-deps.sh --restore    # 从备份还原

set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO="$ROOT/CoreELEC-cpm"
MANIFEST="$ROOT/backup/deps-prune-manifest.txt"
BACKUP="$ROOT/backup/deps-prune-backup"
AUDIT_MANIFEST="$ROOT/audit/final_delete_manifest.txt"   # 生成期参考（可选）

MODE="${1:---dry-run}"

# 若仓库内 manifest 不存在，提示从审计产物复制
if [ ! -f "$MANIFEST" ]; then
  echo "ERROR: 缺少 $MANIFEST" >&2
  echo "请先生成：cp <audit>/final_delete_manifest.txt $MANIFEST" >&2
  exit 1
fi

count=0
while IFS=$'\t' read -r cat name rel; do
  [ -z "$rel" ] && continue
  [ "$rel" = "cat" ] && continue
  p="$REPO/$rel"
  case "$MODE" in
    --dry-run)
      if [ -d "$p" ]; then echo "DEL  $rel"; count=$((count+1)); fi
      ;;
    --apply)
      if [ -d "$p" ]; then
        b="$BACKUP/$rel"
        mkdir -p "$(dirname "$b")"
        cp -a "$p" "$b"
        rm -rf "$p"
        echo "PRUNED $rel"
        count=$((count+1))
      fi
      ;;
    --restore)
      b="$BACKUP/$rel"
      if [ -d "$b" ]; then
        mkdir -p "$(dirname "$p")"
        cp -a "$b" "$p"
        echo "RESTORED $rel"
        count=$((count+1))
      fi
      ;;
    *)
      echo "usage: $0 [--dry-run|--apply|--restore]" >&2; exit 1
      ;;
  esac
done < "$MANIFEST"

echo "---"
echo "MODE=$MODE  处理包数=$count"
[ "$MODE" = "--apply" ] && echo "备份位置: $BACKUP"
