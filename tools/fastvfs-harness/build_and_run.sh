#!/bin/bash
# FastVFS P1 独立 harness：编译 + 起测试服务 + 跑四种场景 + 清理
# 依赖：g++ (>=c++17)、libcurl >= 7.83（curl_easy_header）、python3
# 若系统 libcurl 过旧，可手动指定：
#   CURL_CFLAGS=-I/path/include CURL_LIBS="/path/libcurl.a -lz -lssl -lcrypto" ./build_and_run.sh
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE" || exit 1
PORT=18923  # 与 src/harness.cpp 中 base() 保持一致
BIN="./harness"
SRV_PID=""

cleanup() {
  if [ -n "$SRV_PID" ]; then kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null; fi
}
trap cleanup EXIT

echo "[1/4] 编译 harness (g++ c++17 + libcurl >= 7.83)..."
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
echo "      libcurl: ${CURL_VER:-unknown}  (CURL_CFLAGS='$CURL_CFLAGS' CURL_LIBS='$CURL_LIBS')"
if [ "$CURL_VER" != "unknown" ]; then
  # 需要 >= 7.83.0（curl_easy_header）
  if ! printf '%s\n' "7.83.0" "$CURL_VER" | sort -V -C; then
    echo "错误: libcurl $CURL_VER 过旧，需要 >= 7.83（curl_easy_header）。"
    echo "      可编译静态 curl 后用 CURL_CFLAGS/CURL_LIBS 指定，或升级系统 libcurl-dev。"
    exit 2
  fi
fi
# shellcheck disable=SC2086
g++ -std=c++17 -O0 -g -I. -Isrc $CURL_CFLAGS \
  src/CurlBuffer.cpp src/tinyxml2.cpp src/harness.cpp \
  -o "$BIN" $CURL_LIBS -lpthread || { echo "编译失败"; exit 1; }

echo "[2/4] 启动本地 HTTP 测试服务 (端口 $PORT)..."
python3 test_server.py "$PORT" > /tmp/fastvfs_harness_server.log 2>&1 &
SRV_PID=$!
sleep 1
if ! grep -q READY /tmp/fastvfs_harness_server.log; then
  echo "测试服务启动失败"; cat /tmp/fastvfs_harness_server.log; exit 1
fi

echo "[3/4] 运行四种场景 (206Range / 302 / 无Range / 慢速)..."
# harness.cpp 中 base() 端口固定 18923，若改端口需同步
timeout 120 "$BIN" 2>/tmp/fastvfs_harness_run.log
RC=$?

echo "[4/4] 完成，退出码=$RC (0=全通过)"
exit $RC
