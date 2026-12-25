#!/bin/bash
# 内置 FastVFS（FastCurlFile + FastVFSCompat + 生成的 CurlBuffer）原生层闭环测试：
# 从 kodi-101.50-builtin-fastvfs.patch 提取内置源码 + 轻量 Kodi stub 编译运行。
# 依赖：g++ (>=c++17)、libcurl >= 7.83、python3。
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
PATCH="$ROOT/projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-101.50-builtin-fastvfs.patch"
PATCH_ISO="$ROOT/projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-109-r211-fastvfs-iso-stream.patch"
PATCH_R238="$ROOT/projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-122-r238-dt-dl-dts-pairing.patch"
PATCH_R247="$ROOT/projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-125-r247-fastvfs-iso-parallel-prefetch.patch"
PATCH_R248="$ROOT/projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-127-r248-fastvfs-video-parallel-prefetch.patch"
PORT="${FASTVFS_BUILTIN_PORT:-18924}"
BIN_NAME="builtin_test"
SRV_PID=""
WORK_DIR="$(mktemp -d)" || exit 1
SRV_LOG="$WORK_DIR/server.log"
RUN_LOG="$WORK_DIR/run.log"

cleanup() {
  if [ -n "$SRV_PID" ]; then kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null; fi
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

CURL_CFLAGS="${CURL_CFLAGS:-}"
CURL_LIBS="${CURL_LIBS:-}"
if [ -z "$CURL_LIBS" ] && command -v pkg-config >/dev/null && pkg-config --exists libcurl; then
  CURL_CFLAGS="${CURL_CFLAGS:-$(pkg-config --cflags libcurl)}"
  CURL_LIBS="$(pkg-config --libs libcurl)"
  CURL_VER="$(pkg-config --modversion libcurl)"
elif [ -z "$CURL_LIBS" ] && command -v curl-config >/dev/null; then
  CURL_CFLAGS="${CURL_CFLAGS:-$(curl-config --cflags)}"
  CURL_LIBS="$(curl-config --libs)"
  CURL_VER="$(curl-config --version | sed 's/^libcurl //')"
else
  CURL_VER="${CURL_VER:-unknown}"
fi
[ -z "$CURL_LIBS" ] && CURL_LIBS="-lcurl"
if [ "$CURL_VER" != "unknown" ]; then
  if ! printf '%s\n' "7.83.0" "$CURL_VER" | sort -V -C; then
    echo "错误: libcurl $CURL_VER 过旧，需要 >= 7.83（curl_easy_header）。"
    exit 3
  fi
fi

echo "[1/4] 从补丁提取内置 FastVFS 源码..."
if [ -f "$PATCH_ISO" ] && [ -f "$PATCH_R238" ] && [ -f "$PATCH_R247" ] && [ -f "$PATCH_R248" ]; then
  python3 "$HERE/gen_builtin_test_tree.py" "$PATCH" "$WORK_DIR" "$PATCH_ISO" "$PATCH_R238" "$PATCH_R247" "$PATCH_R248" || exit 1
elif [ -f "$PATCH_ISO" ] && [ -f "$PATCH_R238" ] && [ -f "$PATCH_R247" ]; then
  python3 "$HERE/gen_builtin_test_tree.py" "$PATCH" "$WORK_DIR" "$PATCH_ISO" "$PATCH_R238" "$PATCH_R247" || exit 1
elif [ -f "$PATCH_ISO" ] && [ -f "$PATCH_R238" ]; then
  python3 "$HERE/gen_builtin_test_tree.py" "$PATCH" "$WORK_DIR" "$PATCH_ISO" "$PATCH_R238" || exit 1
elif [ -f "$PATCH_ISO" ]; then
  python3 "$HERE/gen_builtin_test_tree.py" "$PATCH" "$WORK_DIR" "$PATCH_ISO" || exit 1
else
  python3 "$HERE/gen_builtin_test_tree.py" "$PATCH" "$WORK_DIR" || exit 1
fi
cp "$WORK_DIR/xbmc/filesystem/FastCurlFile.cpp" "$WORK_DIR/xbmc/filesystem/FastCurlFile.h" "$WORK_DIR/" || exit 1
cp -r "$WORK_DIR/xbmc/filesystem/StreamFast" "$WORK_DIR/StreamFast" || exit 1
cp "$HERE/builtin/URL.h" "$HERE/builtin/IFile.h" "$HERE/builtin/SpecialProtocol.h" \
   "$HERE/builtin/main.cpp" "$WORK_DIR/" || exit 1
mkdir -p "$WORK_DIR/utils"
cp "$HERE/builtin/utils/log.h" "$HERE/builtin/utils/SystemInfo.h" "$WORK_DIR/utils/" || exit 1

echo "[2/4] 编译 builtin harness..."
# shellcheck disable=SC2086
if ! g++ -std=c++17 -O0 -g -I"$WORK_DIR" -I"$WORK_DIR/StreamFast" $CURL_CFLAGS \
    "$WORK_DIR/StreamFast/CurlBuffer.cpp" "$WORK_DIR/StreamFast/FastVFSCompat.cpp" \
    "$WORK_DIR/StreamFast/tinyxml2.cpp" "$WORK_DIR/FastCurlFile.cpp" "$WORK_DIR/main.cpp" \
    -o "$WORK_DIR/$BIN_NAME" $CURL_LIBS -lpthread; then
  echo "编译失败"
  exit 1
fi

echo "[3/4] 启动本地 HTTP 测试服务 (端口 $PORT)..."
python3 "$HERE/test_server.py" "$PORT" >"$SRV_LOG" 2>&1 &
SRV_PID=$!
sleep 1
if ! grep -q READY "$SRV_LOG"; then
  echo "测试服务启动失败"
  cat "$SRV_LOG"
  exit 1
fi

echo "[4/4] 运行内置 VFS 原生层测试..."
FASTVFS_HARNESS_PORT="$PORT" timeout 120 "$WORK_DIR/$BIN_NAME" 2>"$RUN_LOG"
RC=$?
if [ "$RC" -ne 0 ]; then
  echo "builtin harness 失败，stderr:"
  cat "$RUN_LOG"
fi
exit "$RC"
