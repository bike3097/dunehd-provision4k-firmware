#!/bin/bash
# Emby 客户端宿主单测：stub Kodi 层 + 真实 EmbyClient.cpp + mock_emby.py。
# 退出码：0 全部通过；1 有失败；3 依赖缺失（ci-local 记为 SKIP）。
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
cd "$REPO" || exit 1

WORK_DIR="$(mktemp -d)" || exit 1
SRV_PID=""
cleanup() {
  if [ -n "$SRV_PID" ]; then
    kill "$SRV_PID" 2>/dev/null
    wait "$SRV_PID" 2>/dev/null
  fi
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

echo "[1/4] 定位 EmbyClient.cpp + rapidjson 头文件..."
EMBY_SRC="${EMBY_SRC_DIR:-}"
if [ -z "$EMBY_SRC" ]; then
  for d in "$REPO"/build.*/build/kodi-*; do
    if [ -f "$d/xbmc/filesystem/Emby/EmbyClient.cpp" ]; then
      EMBY_SRC="$d"
      break
    fi
  done
fi
[ -n "$EMBY_SRC" ] && [ -f "$EMBY_SRC/xbmc/filesystem/Emby/EmbyClient.cpp" ] || { echo "缺少已打补丁的 Kodi 源码树"; exit 3; }

RAPIDJSON="${EMBY_RAPIDJSON_INCLUDE:-}"
if [ -z "$RAPIDJSON" ]; then
  RAPIDJSON=$(find "$REPO"/build.*/build -maxdepth 2 -type d -name rapidjson-1.1.0 2>/dev/null | head -1)
  [ -n "$RAPIDJSON" ] && RAPIDJSON="$RAPIDJSON/include"
fi
[ -n "$RAPIDJSON" ] && [ -f "$RAPIDJSON/rapidjson/document.h" ] || { echo "缺少 rapidjson 头文件"; exit 3; }

command -v g++ >/dev/null 2>&1 || { echo "缺少 g++"; exit 3; }
echo "      EmbyClient.cpp=$EMBY_SRC/xbmc/filesystem/Emby/EmbyClient.cpp"
echo "      rapidjson=$RAPIDJSON"

echo "[2/4] 编译（宿主 g++ + stub 头 + 真实 EmbyClient.cpp）..."
g++ -std=c++17 -O0 -g \
  -I"$HERE/stubs" -I"$EMBY_SRC/xbmc/filesystem/Emby" -I"$RAPIDJSON" \
  "$HERE/client_test.cpp" "$EMBY_SRC/xbmc/filesystem/Emby/EmbyClient.cpp" \
  -o "$WORK_DIR/client_test" -lcurl || { echo "编译失败"; exit 1; }

echo "[3/4] 启动 mock 服务..."
PORT=$(EMBY_MOCK_PORT=0 python3 "$HERE/mock_emby.py" >"$WORK_DIR/server.log" 2>&1 &
       echo $! >"$WORK_DIR/server.pid"
       TRY=0
       while [ "$TRY" -lt 50 ]; do
         grep -q '^PORT=' "$WORK_DIR/server.log" 2>/dev/null && break
         TRY=$((TRY + 1))
         sleep 0.1
       done
       sed -n 's/^PORT=//p' "$WORK_DIR/server.log" | head -1)
SRV_PID=$(cat "$WORK_DIR/server.pid")
[ -n "$PORT" ] || { echo "mock 启动失败"; cat "$WORK_DIR/server.log"; exit 1; }
echo "      port=$PORT"

echo "[4/4] 运行断言..."
EMBY_MOCK_URL="http://127.0.0.1:$PORT" timeout 120 "$WORK_DIR/client_test"
RC=$?
echo "== emby-r146 client_test rc=$RC =="
exit $RC
