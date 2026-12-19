#!/bin/bash
# 构建后门禁（R163）：在干净 Kodi 基线上零 fuzz 应用三个内置补丁
# （FastVFS 101 / Emby 102 / DV L5 103），再用真实交叉编译 flags 检查
# DV L5 补丁改到的每一个 cpp。
#
# 与 compile_check_all.sh 的关系：
#   - compile_check_all.sh 固定检查 101/102 双补丁，维持既有 16/16 契约；
#   - 本脚本额外纳入 103（DV L5 字幕信号），只检查 103 涉及的 2 个 cpp，
#     不动 16/16 契约；两者共用 compile_check.py 的重编译机制。
#
# 用法: bash tools/emby-r146/compile_check_dvl5.sh
# 退出码: 0 PASS；1 FAIL（补丁应用失败或编译错误）；3 SKIP（缺权威基线 tar / 构建目录）
set -u
cd "$(dirname "$0")/../.." || exit 3
ROOT="$PWD"

TAR=$(ls -1 sources/kodi/kodi-e0614*.tar.gz 2>/dev/null | head -1)
BUILD_DIR=""
for d in build.*/build/kodi-*/.armv8a-*; do
  [ -f "$d/compile_commands.json" ] && { BUILD_DIR="$ROOT/$d"; break; }
done

if [ -z "$TAR" ] || [ -z "$BUILD_DIR" ]; then
  echo "SKIP: 缺少权威 Kodi 基线 tar 或含 compile_commands.json 的构建目录"
  exit 3
fi

PATCH_DIR="projects/Amlogic-ce/packages/mediacenter/kodi/patches"
P_FAST="$PATCH_DIR/kodi-101.50-builtin-fastvfs.patch"
P_EMBY="$PATCH_DIR/kodi-102-native-emby.patch"
P_DVL5="$PATCH_DIR/kodi-103-dv-l5-subtitle-signal-mode.patch"
for p in "$P_FAST" "$P_EMBY" "$P_DVL5"; do
  [ -f "$p" ] || { echo "FAIL: 补丁不存在 $p"; exit 1; }
done

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

tar -xzf "$TAR" -C "$TMP" || { echo "FAIL: 解包权威基线失败"; exit 1; }
SRC=$(find "$TMP" -maxdepth 1 -type d -name 'xbmc-*' | head -1)
[ -n "$SRC" ] || { echo "FAIL: 解包后找不到 xbmc 源码目录"; exit 1; }

echo "== 干净基线零 fuzz 应用三个内置补丁（101/102/103）=="
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_FAST") || { echo "FAIL: FastVFS 补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_EMBY") || { echo "FAIL: Emby 补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_DVL5") || { echo "FAIL: DV L5 补丁应用失败"; exit 1; }
REJ=$(find "$SRC" \( -name '*.rej' -o -name '*.orig' \) | wc -l)
[ "$REJ" -eq 0 ] || { echo "FAIL: 检测到 $REJ 个 .rej/.orig"; exit 1; }

echo "== DV L5 补丁编译检查（fresh 源码 + 真实交叉 flags）=="
python3 tools/emby-r146/compile_check.py \
  --build-dir "$BUILD_DIR" --kodi-src "$SRC" \
  --outdir "$TMP/obj" \
  --patch "$P_DVL5"
exit $?
