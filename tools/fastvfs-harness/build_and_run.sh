#!/bin/bash
# FastVFS P1 独立 harness：编译 + 起测试服务 + 跑 9 个场景 + 清理
# 依赖：g++ (>=c++17)、libcurl >= 7.83（curl_easy_header）、python3
# 若系统 libcurl 过旧，可手动指定：
#   CURL_CFLAGS="-I<curl>/include" CURL_LIBS="<curl>/lib/libcurl.a -lz -lssl -lcrypto" ./build_and_run.sh
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE" || exit 1
PORT="${FASTVFS_HARNESS_PORT:-18923}"  # 通过环境变量传给 test_server.py / harness
BIN="./harness"
SRV_PID=""
WORK_DIR="$(mktemp -d)" || exit 1
SRV_LOG="$WORK_DIR/server.log"
RUN_LOG="$WORK_DIR/run.log"

cleanup() {
  if [ -n "$SRV_PID" ]; then kill "$SRV_PID" 2>/dev/null; wait "$SRV_PID" 2>/dev/null; fi
  rm -rf "$WORK_DIR"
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
    exit 3
  fi
fi
# shellcheck disable=SC2086
g++ -std=c++17 -O0 -g -I. -Isrc $CURL_CFLAGS \
  src/CurlBuffer.cpp src/tinyxml2.cpp src/harness.cpp \
  -o "$BIN" $CURL_LIBS -lpthread || { echo "编译失败"; exit 1; }

echo "[2/4] 启动本地 HTTP 测试服务 (端口 $PORT)..."
python3 test_server.py "$PORT" >"$SRV_LOG" 2>&1 &
SRV_PID=$!
sleep 1
if ! grep -q READY "$SRV_LOG"; then
  echo "测试服务启动失败"; cat "$SRV_LOG"; exit 1
fi

echo "[3/4] 运行场景 (206Range / 302 / 无Range / 慢速 / 小文件 / 边界重开 / Seek 压测 / 403刷新 / 403有界失败)..."
FASTVFS_HARNESS_PORT="$PORT" timeout 120 "$BIN" 2>"$RUN_LOG"
RC=$?
if [ "$RC" -ne 0 ]; then
  echo "harness 失败，stderr:"; cat "$RUN_LOG"
fi

echo "[4/4] 完成，退出码=$RC (0=全通过)"
exit $RC
