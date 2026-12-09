#!/bin/sh
# [R1beta1+ DuneHD] 海报墙格式角标补丁一键重放
# 作用: 在线换肤/更新把皮肤文件冲掉后，一键恢复 SDR/HDR/HLG/DV 海报角标
# 用法: 在 CoreELEC-cpm 仓库根目录执行  sh packages/mediacenter/kodi-theme-modv2/patches/apply-poster-badge.sh
# 幂等: 已应用则跳过，不重复打补丁
set -u
ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
PATCH="$ROOT/packages/mediacenter/kodi-theme-modv2/patches/poster-format-badge.patch"
VAR="$ROOT/packages/mediacenter/kodi-theme-modv2/files/xml/Variables.xml"

cd "$ROOT" || exit 1

# 幂等检测: Variables.xml 含 DuneFormatFlagVar 且 flags/sdr.png 存在 => 已应用
if grep -q 'DuneFormatFlagVar' "$VAR" 2>/dev/null && \
   [ -f "$ROOT/packages/mediacenter/kodi-theme-modv2/files/resources/flags/sdr.png" ]; then
  echo "[SKIP] 海报格式角标补丁已应用，无需重放"
  exit 0
fi

if [ ! -f "$PATCH" ]; then
  echo "[FAIL] 补丁缺失: $PATCH"
  exit 1
fi

echo "[INFO] 应用海报格式角标补丁..."
git apply "$PATCH" 2>&1 && echo "[OK] 补丁已应用" || {
  echo "[FAIL] git apply 失败，请检查皮肤是否被改动过"
  exit 1
}
