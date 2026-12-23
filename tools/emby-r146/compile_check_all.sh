#!/bin/bash
# 构建后门禁：在干净 Kodi 基线上零 fuzz 应用全部内置补丁，再用真实交叉编译
# flags 检查补丁改到的每一个 cpp（Emby + 内置 FastVFS + R185/R203/R207/R209/R211 修复）。
#
# 为什么单独解包+打补丁而不直接查 build 树：build 树的源码可能是更早轮次的
# 补丁状态，直接查会对“当前补丁”产生误导；本脚本保证受检树 = 权威基线 + 当前补丁。
#
# 用法: bash tools/emby-r146/compile_check_all.sh
# 退出码: 0 PASS；1 FAIL（补丁应用失败或编译错误）；3 SKIP（缺权威基线 tar / 构建目录）
set -u
cd "$(dirname "$0")/../.." || exit 3
ROOT="$PWD"

TAR=$(ls -1 sources/kodi/kodi-e0614*.tar.gz 2>/dev/null | head -1)
BUILD_DIR=""
for d in build.*/build/kodi-*/.armv8a-*; do
  # 必须传绝对路径：compile_check.py 用 entry.source(绝对) relative_to build_kodi_src，
  # 相对路径的 build_kodi_src 会导致所有模板匹配失败（编译检查假 0/0）。
  [ -f "$d/compile_commands.json" ] && { BUILD_DIR="$ROOT/$d"; break; }
done

if [ -z "$TAR" ] || [ -z "$BUILD_DIR" ]; then
  echo "SKIP: 缺少权威 Kodi 基线 tar 或含 compile_commands.json 的构建目录"
  exit 3
fi

PATCH_DIR="projects/Amlogic-ce/packages/mediacenter/kodi/patches"
P_FAST="$PATCH_DIR/kodi-101.50-builtin-fastvfs.patch"
P_EMBY="$PATCH_DIR/kodi-102-native-emby.patch"
P_NAV="$PATCH_DIR/kodi-105-video-nav-info-click.patch"
P_CONCERT="$PATCH_DIR/kodi-106-r203-concert-musicvideo.patch"
P_RULES="$PATCH_DIR/kodi-107-r207-concert-rules.patch"
P_VOLUME="$PATCH_DIR/kodi-108-r209-volume-percent.patch"
P_ISO="$PATCH_DIR/kodi-109-r211-fastvfs-iso-stream.patch"
P_R215="$PATCH_DIR/kodi-110-r215-emby-fastvfs-playback.patch"
P_R218="$PATCH_DIR/kodi-111-r218-log-noise.patch"
P_R221="$PATCH_DIR/kodi-112-r221-single-fastvfs-arbiter.patch"
P_R222="$PATCH_DIR/kodi-113-r222-remove-duplicate-cache.patch"
for p in "$P_FAST" "$P_EMBY" "$P_NAV" "$P_CONCERT" "$P_RULES" "$P_VOLUME" "$P_ISO" "$P_R215" "$P_R218" "$P_R221" "$P_R222"; do
  [ -f "$p" ] || { echo "FAIL: 补丁不存在 $p"; exit 1; }
done

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

tar -xzf "$TAR" -C "$TMP" || { echo "FAIL: 解包权威基线失败"; exit 1; }
SRC=$(find "$TMP" -maxdepth 1 -type d -name 'xbmc-*' | head -1)
[ -n "$SRC" ] || { echo "FAIL: 解包后找不到 xbmc 源码目录"; exit 1; }

echo "== 干净基线零 fuzz 应用十一个内置补丁（含 R222 移除重复缓存） =="
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_FAST") || { echo "FAIL: FastVFS 补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_EMBY") || { echo "FAIL: Emby 补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_NAV") || { echo "FAIL: R185 容器点击补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_CONCERT") || { echo "FAIL: R203 音乐会 musicvideo 补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_RULES") || { echo "FAIL: R207 音乐会归类规则补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_VOLUME") || { echo "FAIL: R209 音量百分比补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_ISO") || { echo "FAIL: R211 FastVFS/ISO 补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R215") || { echo "FAIL: R215 Emby/FastVFS 播放补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R218") || { echo "FAIL: R218 日志噪声补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R221") || { echo "FAIL: R221 单一 FastVFS 判据补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R222") || { echo "FAIL: R222 移除重复缓存补丁应用失败"; exit 1; }
REJ=$(find "$SRC" \( -name '*.rej' -o -name '*.orig' \) | wc -l)
[ "$REJ" -eq 0 ] || { echo "FAIL: 检测到 $REJ 个 .rej/.orig"; exit 1; }

echo "== 十一补丁全量编译检查（fresh 源码 + 真实交叉 flags） =="
python3 tools/emby-r146/compile_check.py \
  --build-dir "$BUILD_DIR" --kodi-src "$SRC" \
  --outdir "$TMP/obj" \
  --patch "$P_FAST" --patch "$P_EMBY" --patch "$P_NAV" --patch "$P_CONCERT" --patch "$P_RULES" --patch "$P_VOLUME" --patch "$P_ISO" --patch "$P_R215" --patch "$P_R218" --patch "$P_R221" --patch "$P_R222"
exit $?
