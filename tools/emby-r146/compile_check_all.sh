#!/bin/bash
# 构建后门禁：在干净 Kodi 基线上零 fuzz 应用全部内置补丁，再用真实交叉编译
# flags 检查全部内置补丁改到的每一个 cpp（自研 Emby/FastVFS 与内置 Kodi 补丁）。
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
P_DV_L5="$PATCH_DIR/kodi-103-dv-l5-subtitle-signal-mode.patch"
P_DOVI_U64="$PATCH_DIR/kodi-104-fix-dovi-rpu-writen-uint64.patch"
P_NAV="$PATCH_DIR/kodi-105-video-nav-info-click.patch"
P_CONCERT="$PATCH_DIR/kodi-106-r203-concert-musicvideo.patch"
P_RULES="$PATCH_DIR/kodi-107-r207-concert-rules.patch"
P_VOLUME="$PATCH_DIR/kodi-108-r209-volume-percent.patch"
P_ISO="$PATCH_DIR/kodi-109-r211-fastvfs-iso-stream.patch"
P_R215="$PATCH_DIR/kodi-110-r215-emby-fastvfs-playback.patch"
P_R218="$PATCH_DIR/kodi-111-r218-log-noise.patch"
P_R221="$PATCH_DIR/kodi-112-r221-single-fastvfs-arbiter.patch"
P_R222="$PATCH_DIR/kodi-113-r222-remove-duplicate-cache.patch"
P_R230_SCREEN="$PATCH_DIR/kodi-114-r230-screenshot-aml-backbuffer.patch"
P_R230_POWER="$PATCH_DIR/kodi-115-r230-powerdown-shutdown.patch"
P_R230_PYTHON="$PATCH_DIR/kodi-116-r230-xbpythonshutdown.patch"
P_R231="$PATCH_DIR/kodi-117-r231-video-nav-click-fallback.patch"
P_R232="$PATCH_DIR/kodi-118-r232-libinput-repeat-noise.patch"
P_R233_NAV="$PATCH_DIR/kodi-119-r233-video-group-nav-fallback.patch"
P_R233_DEL="$PATCH_DIR/kodi-120-r233-screenshot-delete-array.patch"
P_R237="$PATCH_DIR/kodi-121-r237-dt-dl-annexb-extradata.patch"
P_R238="$PATCH_DIR/kodi-122-r238-dt-dl-dts-pairing.patch"
P_R243="$PATCH_DIR/kodi-123-r243-volume-curve.patch"
P_R246="$PATCH_DIR/kodi-124-r246-screenshot-capture-fix.patch"
P_R248_PROBE="$PATCH_DIR/kodi-126-r248-skip-emby-thumb-probe.patch"
P_R249="$PATCH_DIR/kodi-128-r249-fix-cache-state-churn.patch"
P_CMV40="$PATCH_DIR/kodi-dovi-cmv40-compat.patch"
P_R251="$PATCH_DIR/kodi-129-r251-fix-eof-render-drain-loop.patch"
P_R252="$PATCH_DIR/kodi-130-r252-screenshot-at-end.patch"
P_R253="$PATCH_DIR/kodi-131-r253-player-hotpath-audit.patch"
P_R261="$PATCH_DIR/kodi-132-r261-screenshot-overlay-only.patch"
P_R262="$PATCH_DIR/kodi-133-r262-resume-button-visibility.patch"
P_R266="$PATCH_DIR/kodi-134-r266-bluray-iso-without-index.patch"
P_R277="$PATCH_DIR/kodi-135-r277-bdclose-worker-exit-hang.patch"
P_R282="$PATCH_DIR/kodi-136-r282-avchange-job-exit-hang.patch"
P_R291_A="$PATCH_DIR/kodi-137-r291-bluray-refresh-title.patch"
P_R291_B="$PATCH_DIR/kodi-138-r291-stereo-gui-thread.patch"
P_R292="$PATCH_DIR/kodi-139-r292-addon-settings-visible.patch"
P_R295="$PATCH_DIR/kodi-140-r295-wsd-xaddrs-computer-filter.patch"
for p in "$P_FAST" "$P_EMBY" "$P_DV_L5" "$P_DOVI_U64" "$P_NAV" "$P_CONCERT" "$P_RULES" "$P_VOLUME" "$P_ISO" "$P_R215" "$P_R218" "$P_R221" "$P_R222" "$P_R230_SCREEN" "$P_R230_POWER" "$P_R230_PYTHON" "$P_R231" "$P_R232" "$P_R233_NAV" "$P_R233_DEL" "$P_R237" "$P_R238" "$P_R243" "$P_R246" "$P_R248_PROBE" "$P_CMV40" "$P_R249" "$P_R251" "$P_R252" "$P_R253" "$P_R261" "$P_R262" "$P_R266" "$P_R277" "$P_R282" "$P_R291_A" "$P_R291_B" "$P_R292" "$P_R295"; do
  [ -f "$p" ] || { echo "FAIL: 补丁不存在 $p"; exit 1; }
  if awk 'prev ~ /^\+\+\+ / && $0 ~ /^--- / { bad = 1 } { prev = $0 } END { exit bad }' "$p"; then
    :
  else
    echo "FAIL: 补丁头重复（+++ 后紧跟重复 --- 头）: $p"
    exit 1
  fi
done

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

tar -xzf "$TAR" -C "$TMP" || { echo "FAIL: 解包权威基线失败"; exit 1; }
SRC=$(find "$TMP" -maxdepth 1 -type d -name 'xbmc-*' | head -1)
[ -n "$SRC" ] || { echo "FAIL: 解包后找不到 xbmc 源码目录"; exit 1; }

echo "== 干净基线零 fuzz 应用三十九个内置补丁（原三十五个内置补丁 + R291 两项兼容补丁 + R292 一项 + R295 一项）（含 R222 移除重复缓存、R230 截图/关机、R231/R233 点击回退、R232 输入噪声、R237 Annex-B extradata、R238 双轨 DTS 配对/参数集去重、R243 音量曲线、R246 截屏花屏修复、R248 Emby 后台探测跳过、R249 移除并行预取恢复单 Worker 与缓存状态抖动守卫、R251 修复 FEL ISO 片尾 EOF render-drain 超时循环、R252 按 CoreELEC 22 截图源码改用帧尾回调抓帧修复截屏花屏、R253 播放热路径审计优化：FastVFS 日志早退/热路径降噪/DeferredSessions 锁外回收/Stat URL 校验、ActiveArea 原子手动比例/L5 稳定跳过周期扫描、EOF decoder-drain watchdog、R261 截屏只输出干净 GL 覆盖层彻底移除不可靠 amvideocap 视频层混入、R262 影片详情页续播按钮由 CGUIDialogVideoInfo 按书签显式显隐、R266 无 index 蓝光 ISO 识别与 m2ts 兜底、R277 BdCloseWorker 常驻单例改为进程级堆分配避免退出时析构等待中条件变量挂死、R295 WS-Discovery 多地址 XAddrs 解析与打印机等非计算机设备过滤） =="
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_FAST" --no-backup-if-mismatch) || { echo "FAIL: FastVFS 补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_EMBY" --no-backup-if-mismatch) || { echo "FAIL: Emby 补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_DV_L5" --no-backup-if-mismatch) || { echo "FAIL: R103 DV L5 字幕信号补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_DOVI_U64" --no-backup-if-mismatch) || { echo "FAIL: R104 Dolby RPU uint64 补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_NAV" --no-backup-if-mismatch) || { echo "FAIL: R185 容器点击补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_CONCERT" --no-backup-if-mismatch) || { echo "FAIL: R203 音乐会 musicvideo 补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_RULES" --no-backup-if-mismatch) || { echo "FAIL: R207 音乐会归类规则补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_VOLUME" --no-backup-if-mismatch) || { echo "FAIL: R209 音量百分比补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_ISO" --no-backup-if-mismatch) || { echo "FAIL: R211 FastVFS/ISO 补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R215" --no-backup-if-mismatch) || { echo "FAIL: R215 Emby/FastVFS 播放补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R218" --no-backup-if-mismatch) || { echo "FAIL: R218 日志噪声补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R221" --no-backup-if-mismatch) || { echo "FAIL: R221 单一 FastVFS 判据补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R222" --no-backup-if-mismatch) || { echo "FAIL: R222 移除重复缓存补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R230_SCREEN" --no-backup-if-mismatch) || { echo "FAIL: R230 AML 截屏后缓冲补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R230_POWER" --no-backup-if-mismatch) || { echo "FAIL: R230 关机链路补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R230_PYTHON" --no-backup-if-mismatch) || { echo "FAIL: R230 XBPython 退出补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R231" --no-backup-if-mismatch) || { echo "FAIL: R231 影片页点击回退补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R232" --no-backup-if-mismatch) || { echo "FAIL: R232 libinput 重复键噪声补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R233_NAV" --no-backup-if-mismatch) || { echo "FAIL: R233 视频库分类目录点击回退补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R233_DEL" --no-backup-if-mismatch) || { echo "FAIL: R233 截屏缓冲 delete[] 补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R237" --no-backup-if-mismatch) || { echo "FAIL: R237 双轨 ISO Annex-B extradata 补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R238" --no-backup-if-mismatch) || { echo "FAIL: R238 双轨 ISO DTS 配对/参数集去重补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R243" --no-backup-if-mismatch) || { echo "FAIL: R243 音量平方律曲线补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R246" --no-backup-if-mismatch) || { echo "FAIL: R246 截屏花屏修复补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R248_PROBE" --no-backup-if-mismatch) || { echo "FAIL: R248 跳过 Emby 后台探测补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_CMV40" --no-backup-if-mismatch) || { echo "FAIL: dovi cmv40 兼容补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R249" --no-backup-if-mismatch) || { echo "FAIL: R249 缓存状态抖动守卫补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R251" --no-backup-if-mismatch) || { echo "FAIL: R251 片尾 EOF render-drain 循环修复补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R252" --no-backup-if-mismatch) || { echo "FAIL: R252 截屏帧尾回调抓帧补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R253" --no-backup-if-mismatch) || { echo "FAIL: R253 播放热路径审计优化补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R261" --no-backup-if-mismatch) || { echo "FAIL: R261 截屏 overlay-only 补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R262" --no-backup-if-mismatch) || { echo "FAIL: R262 续播按钮显隐补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R266" --no-backup-if-mismatch) || { echo "FAIL: R266 无 index 蓝光 ISO 补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R277" --no-backup-if-mismatch) || { echo "FAIL: R277 BdCloseWorker 退出挂死补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R282" --no-backup-if-mismatch) || { echo "FAIL: R282 AVChange 退出挂起补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R291_A" --no-backup-if-mismatch) || { echo "FAIL: R291 蓝光直接 SetState 标题刷新补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R291_B" --no-backup-if-mismatch) || { echo "FAIL: R291 立体声设置 GUI 线程延迟补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R292" --no-backup-if-mismatch) || { echo "FAIL: R292 插件设置可见性/实例直开补丁应用失败"; exit 1; }
(cd "$SRC" && patch -p1 --fuzz=0 --batch < "$ROOT/$P_R295" --no-backup-if-mismatch) || { echo "FAIL: R295 WS-Discovery 多地址 XAddrs 解析补丁应用失败"; exit 1; }
REJ=$(find "$SRC" \( -name '*.rej' -o -name '*.orig' \) | wc -l)
[ "$REJ" -eq 0 ] || { echo "FAIL: 检测到 $REJ 个 .rej/.orig"; exit 1; }

echo "== 三十九补丁全量编译检查（fresh 源码 + 真实交叉 flags） =="
python3 tools/emby-r146/compile_check.py \
  --build-dir "$BUILD_DIR" --kodi-src "$SRC" \
  --outdir "$TMP/obj" \
  --patch "$P_FAST" --patch "$P_EMBY" --patch "$P_NAV" --patch "$P_CONCERT" --patch "$P_RULES" --patch "$P_VOLUME" --patch "$P_ISO" --patch "$P_R215" --patch "$P_R218" --patch "$P_R221" --patch "$P_R222" \
  --patch "$P_DV_L5" --patch "$P_DOVI_U64" --patch "$P_R230_SCREEN" --patch "$P_R230_POWER" --patch "$P_R230_PYTHON" --patch "$P_R231" --patch "$P_R232" --patch "$P_R233_NAV" --patch "$P_R233_DEL" --patch "$P_R237" --patch "$P_R238" --patch "$P_R243" --patch "$P_R246" --patch "$P_R248_PROBE" --patch "$P_CMV40" --patch "$P_R249" --patch "$P_R251" --patch "$P_R252" --patch "$P_R253" --patch "$P_R261" --patch "$P_R262" --patch "$P_R266" --patch "$P_R277" --patch "$P_R282" --patch "$P_R291_A" --patch "$P_R291_B" --patch "$P_R292" --patch "$P_R295"
exit $?
