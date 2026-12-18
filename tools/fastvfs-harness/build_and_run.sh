#!/bin/bash
# FastVFS P1 独立 harness：编译 + 起测试服务 + 跑四种场景 + 清理
# 依赖：g++ (>=c++17)、libcurl-dev、python3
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

echo "[1/4] 编译 harness (g++ c++17 + libcurl)..."
g++ -std=c++17 -O0 -g -I. -Isrc \
  src/CurlBuffer.cpp src/tinyxml2.cpp src/harness.cpp \
  -o "$BIN" -lcurl -lpthread || { echo "编译失败"; exit 1; }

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
