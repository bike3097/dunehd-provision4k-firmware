#!/usr/bin/env bash
# 全量编译完成后校验：版本/DTB/皮肤/插件/画面/镜像产出
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/CoreELEC-cpm"
BUILD="/home/builder/build-ng213"
IMGDIR="$BUILD/target"
# 动态定位最新一次编译日志（final 或 resume*，取修改时间最新的）
LOG="$(ls -t "$ROOT"/cache/build-ng213-final.log "$ROOT"/cache/build-ng213-resume*.log 2>/dev/null | head -1)"
[ -z "$LOG" ] && LOG="$ROOT/cache/build-ng213-final.log"

echo "==================== 编译结果校验 $(date '+%F %T') ===================="

echo "--- 1) 编译退出码 ---"
echo "  日志: $LOG"
grep -E "编译进程退出码|make退出码" "$LOG" | tail -1 || echo "  (编译仍在进行或日志未记录)"

echo "--- 2) 编译错误扫描 ---"
FAILS=$(grep -E "FAILURE:|make: \*\*\*|Cannot get .* sources|has failed" "$LOG" | wc -l)
echo "  致命错误数: $FAILS"
[ "$FAILS" -gt 0 ] && grep -E "FAILURE:|make: \*\*\*|Cannot get .* sources|has failed" "$LOG" | tail -10

echo "--- 3) 镜像产出 ---"
if [ -d "$IMGDIR" ]; then
  # CoreELEC 21 release 产物为 .system / .kernel / .tar / .tar.sha256
  ls -lh "$IMGDIR"/*.system "$IMGDIR"/*.kernel "$IMGDIR"/*.tar "$IMGDIR"/*.tar.sha256 "$IMGDIR"/*.img.gz "$IMGDIR"/*.img 2>/dev/null | head -10 || echo "  暂无镜像文件"
  echo "  总大小: $(du -sh "$IMGDIR" 2>/dev/null | cut -f1)"
else
  echo "  target 目录不存在（编译未完成或失败）"
fi

echo "--- 4) 镜像校验和 ---"
if [ -f "$IMGDIR"/*.tar.sha256 ]; then
  cat "$IMGDIR"/*.tar.sha256
elif [ -f "$IMGDIR/SYSTEM.md5" ]; then
  cat "$IMGDIR/SYSTEM.md5"
else
  echo "  无校验和文件"
fi

echo "--- 5) 4Pro DTB ---"
if [ -f "$BUILD/3rdparty/bootloader/dtb.img" ]; then
  echo "  dtb.img: $(stat -c%s "$BUILD/3rdparty/bootloader/dtb.img") bytes"
  strings "$BUILD/3rdparty/bootloader/dtb.img" | grep -iE "tencent.*4pro|amlogic, sc2" | head -2
else
  echo "  缺失"
fi

echo "--- 6) 皮肤(应只1款 dunehd) ---"
ls -d "$BUILD"/packages/mediacenter/kodi-theme-* 2>/dev/null
grep -n "SKIN_DEFAULT=" "$BUILD/projects/Amlogic-ce/devices/Amlogic-ng/options" | tail -1

echo "--- 7) 设置插件 ---"
grep -c "FRAMERATE_OPTS\|HDR_MODE_MASK\|_vs10_get_mode" "$BUILD/packages/addons/script/dune-settings/source/default.py" 2>/dev/null

echo "--- 8) 开机画面 ---"
if [ -f "$BUILD/distributions/CoreELEC/splash/Amlogic-ng/boot-logo-1080.bmp.gz" ]; then
  echo "  boot-logo.gz: $(stat -c%s "$BUILD/distributions/CoreELEC/splash/Amlogic-ng/boot-logo-1080.bmp.gz") bytes"
  echo "  进度帧: $(ls "$BUILD"/distributions/CoreELEC/splash/Amlogic-ng/progress/*.png 2>/dev/null | wc -l)"
else
  echo "  缺失"
fi

echo "--- 9) ccache 独立目录 ---"
du -sh "$ROOT/cache/ccache" "$ROOT/cache/ccache-local" 2>/dev/null
echo "  build 目录内 ccache: $(find "$BUILD"/build.DuneHD* -maxdepth 1 -type d -name '.ccache*' 2>/dev/null | wc -l) 个"

echo "==================== 校验结束 ===================="
