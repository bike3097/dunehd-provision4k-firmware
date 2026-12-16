#!/bin/sh
# ============================================================
# VS10 转换决策引擎（腾讯极光4 Pro / Amlogic / CoreELEC NE21）
# 目标：DV 转 SDR/HDR10、DV 直通、按片源与电视能力自动转换或 bypass。
# 决策逻辑复刻 cpm AMLUtils.cpp（aml_vs10_by_hdrtype / aml_display_support_*）。
#
# 用法:
#   sh vs10-engine.sh --dry-run                 # 只输出决策，不写节点
#   sh vs10-engine.sh --source dv --apply       # 指定片源类型并应用
#   sh vs10-engine.sh --source hdr10 --policy auto --apply
#   sh vs10-engine.sh --probe                   # 只探测电视/芯片能力
#
# 选项:
#   --source TYPE   dv|hdr10|hdr10plus|hlg|sdr8|sdr10|auto(默认 auto)
#   --policy MODE   auto|bypass|hdr10|sdr|dv-upscale(默认 auto)
#   --apply         实际写 sysfs（默认 dry-run）
#   --probe         仅探测并打印能力
#
# [R13][Dune r22 对齐] HDR10+ 片源 + HDR10+ 电视 -> 原生 BYPASS（优先 HDR10+ 而非
#   DV 转换），仅决策层，不写内核节点——片源层选择属 Kodi videoplayer。
#
# 测试: 用 VS10_SYSROOT 覆盖 sysfs 根（见 scripts/tests/test_vs10-engine.sh）
#   VS10_SYSROOT=/tmp/mock sh vs10-engine.sh --source dv --dry-run
#
# 输出模式（cpm AMLUtils.cpp 常量）:
#   IPT=0 IPT_TUNNEL=1 HDR10=2 SDR10=3 BYPASS=5
# ============================================================

SYSROOT="${VS10_SYSROOT:-}"
SOURCE="auto"
POLICY="auto"
APPLY=0
PROBE_ONLY=0

# sysfs 路径（经 SYSROOT 前缀，便于 mock）
# [2026-12-07 分层取证校准] 首选路径来自 4Pro 内核源码实锤，而非 Dune APK：
#   - 4Pro 内核 drivers/amlogic/media/enhancement/amdolby_vision/amdolby_vision.c
#     以 module_param_cb 注册 dolby_vision_mode，节点在 amdolby_vision 模块。
#   - 4Pro 内核无 aml_media 模块（那是 Dune 官方其它 Amlogic 机型的路径，
#     由 Dune APK 的 Amlogic 分支引用，不能套用到 4Pro 内核）。
# 因此 amdolby_vision 为首选，aml_media 仅作其它内核 fallback。
first_existing() {
  for _p in "$@"; do
    [ -e "${SYSROOT}${_p}" ] && { echo "${SYSROOT}${_p}"; return 0; }
  done
  echo "${SYSROOT}$1"  # 全不存在时返回首候选，供探测/写入降级处理
}

DV_CAP=$(first_existing \
  /sys/class/amhdmitx/amhdmitx0/dv_cap \
  /sys/devices/virtual/amhdmitx/amhdmitx0/dv_cap)
HDR_CAP=$(first_existing \
  /sys/class/amhdmitx/amhdmitx0/hdr_cap \
  /sys/devices/virtual/amhdmitx/amhdmitx0/hdr_cap)
# 4Pro 内核实锤首选 amdolby_vision；aml_media 为其它 Amlogic 机型 fallback
DV_MODE=$(first_existing \
  /sys/module/amdolby_vision/parameters/dolby_vision_mode \
  /sys/module/aml_media/parameters/dolby_vision_mode)
DV_FLAGS=$(first_existing \
  /sys/module/amdolby_vision/parameters/dolby_vision_flags \
  /sys/module/aml_media/parameters/dolby_vision_flags)
DV_LL_POLICY=$(first_existing \
  /sys/module/amdolby_vision/parameters/dolby_vision_ll_policy \
  /sys/module/aml_media/parameters/dolby_vision_ll_policy)
# support_info 必须是数值位掩码，不能用 src_format(字符串片源)做 fallback，
# 否则 $((SI & 7)) 会因非数字报错。src_format 单独保留供探测诊断。
SUPPORT_INFO=$(first_existing \
  /sys/class/amdolby_vision/support_info \
  /sys/module/amdolby_vision/parameters/support_info)
# src_format：4Pro 内核实际是 module_param dolby_vision_src_format（amdolby_vision.c），
# APK 引用的 /sys/class/amdolby_vision/src_format 仅作其它分支 fallback；只读诊断用。
SRC_FORMAT=$(first_existing \
  /sys/module/amdolby_vision/parameters/dolby_vision_src_format \
  /sys/class/amdolby_vision/src_format \
  /sys/module/aml_media/parameters/dolby_vision_src_format)
# 4Pro APK 引用但 4.9-20 内核无对应 class attr 的节点（如实探测为 <absent>）
DV_TMIN_LUM="${SYSROOT}/sys/class/amdolby_vision/amdv_tmin_lum"
DV_TMIN_PQ="${SYSROOT}/sys/class/amdolby_vision/amdv_tmin_pq"
DV_FORCE_PRIO="${SYSROOT}/sys/class/amdolby_vision/force_priority"
# 4Pro 内核实锤 class attrs（amdolby_vision.c amdv_class_attrs）
DV_CLASS_MODE="${SYSROOT}/sys/class/amdolby_vision/dv_mode"
DV_DIS_BACKLIGHT="${SYSROOT}/sys/class/amdolby_vision/force_disable_dv_backlight"

MODE_BYPASS=5
MODE_HDR10=2
MODE_SDR10=3

log() { echo "[vs10] $*"; }

read_node() {
  [ -r "$1" ] && head -n1 "$1" 2>/dev/null | tr -d '\0\r\n' || echo ""
}

# ---------- 电视能力探测（复刻 aml_display_support_*）----------
probe_sink() {
  DV_SUPPORT=0; DV_STD=0; DV_LL=0; HDR_PQ=0; HDR_HLG=0; CHIP_DV=0

  DV_CAP_TXT=$(read_node "$DV_CAP")
  case "$DV_CAP_TXT" in
    "") : ;;
    *"The Rx don't support DolbyVision"*) DV_SUPPORT=0 ;;
    *) DV_SUPPORT=1 ;;
  esac
  case "$DV_CAP_TXT" in
    *"DV_RGB_444_8BIT"*) DV_STD=1 ;;
  esac
  case "$DV_CAP_TXT" in
    *"YCbCr_422_12BIT"*) DV_LL=1 ;;
  esac

  HDR_CAP_TXT=$(read_node "$HDR_CAP")
  case "$HDR_CAP_TXT" in
    *"SMPTE ST 2084: 1"*) HDR_PQ=1 ;;
  esac
  case "$HDR_CAP_TXT" in
    *"Hybrid Log-Gamma: 1"*) HDR_HLG=1 ;;
  esac

  SI=$(read_node "$SUPPORT_INFO")
  # 仅当内容是十进制数值才做位运算，避免 src_format 等字符串节点误入导致报错
  case "$SI" in
    ''|*[!0-9]*) : ;;
    *) if [ $((SI & 7)) -eq 7 ]; then CHIP_DV=1; fi ;;
  esac

  log "SINK: dv=$DV_SUPPORT dv_std=$DV_STD dv_ll=$DV_LL hdr_pq=$HDR_PQ hdr_hlg=$HDR_HLG chip_dv=$CHIP_DV"
  log "PATH: dv_mode=$(basename "$DV_MODE") dv_cap=$(basename "$DV_CAP") support=$(basename "$SUPPORT_INFO")"
  # [4Pro 逆向] APK 实锤节点在线状态（只读诊断，不参与决策，避免误判）
  for _n in "$SRC_FORMAT" "$DV_TMIN_LUM" "$DV_TMIN_PQ" "$DV_FORCE_PRIO" \
            "$DV_CLASS_MODE" "$DV_DIS_BACKLIGHT"; do
    if [ -e "$_n" ]; then
      log "NODE: $(basename "$_n") = $(read_node "$_n")"
    else
      log "NODE: $(basename "$_n") <absent>"
    fi
  done
}

# ---------- 片源类型探测（auto 模式尽力从 Kodi 状态文件读）----------
probe_source_auto() {
  # CoreELEC Kodi 会把当前 HDR 类型写入 /storage/.kodi 相关状态；不同版本路径不一，
  # 这里给可扩展的候选源，读到关键字即映射。默认 sdr 保守处理。
  SRC_TXT=""
  for f in \
    "${SYSROOT}/storage/.kodi/userdata/vs10_source_type" \
    "${SYSROOT}/tmp/vs10_source_type"; do
    [ -r "$f" ] && SRC_TXT=$(read_node "$f") && break
  done
  case "$SRC_TXT" in
    *dolbyvision*|*DV*) echo "dv" ;;
    *hdr10plus*|*HDR10PLUS*) echo "hdr10plus" ;;
    *hdr10*|*HDR10*) echo "hdr10" ;;
    *hlg*|*HLG*) echo "hlg" ;;
    *sdr10*) echo "sdr10" ;;
    *) echo "sdr8" ;;
  esac
}

# ---------- 决策矩阵（对齐 VS10_ENGINE.md §4.1）----------
decide() {
  local src="$1" policy="$2" out=""

  # 强制策略优先
  case "$policy" in
    bypass)   echo "$MODE_BYPASS"; return ;;
    hdr10)    echo "$MODE_HDR10"; return ;;
    sdr)      echo "$MODE_SDR10"; return ;;
    dv-upscale) echo "$MODE_HDR10"; return ;;  # SDR/HDR→DV 用 IPT，实机细化
  esac

  # auto：片源 × 电视能力
  case "$src" in
    dv)
      if [ "$DV_SUPPORT" -eq 1 ]; then
        out=$MODE_BYPASS            # DV 直通，最佳
      elif [ "$HDR_PQ" -eq 1 ]; then
        out=$MODE_HDR10             # DV→HDR10
      else
        out=$MODE_SDR10             # DV→SDR
      fi
      ;;
    hdr10plus)
      # [Dune r22 240930_2300] "HDR was played instead of HDR10+ when an HDR10+
      # TV is used and the file supports both HDR10+ and DV. Now the player uses
      # the HDR10+ version instead of DV." 属片源层选择（Kodi videoplayer 决定
      # 读哪一层 HDR 元数据），不是内核 VS10 输出节点。本引擎对齐方式：
      # HDR10+ 片源 + 电视 PQ/HDR10+ 能力 → 原生 BYPASS，绝不降级走 DV 转换；
      # 不写任何 sysfs（避免把片源选择伪装成内核调校）。
      if [ "$HDR_PQ" -eq 1 ]; then
        out=$MODE_BYPASS            # HDR10+ 原生直出（r22 对齐：优先 HDR10+ 而非 DV）
        # 注意：decide() 的 stdout 必须只有模式数字（调用方 MODE=$(decide ...) 捕获），
        # 诊断信息走 stderr，否则污染 MODE 导致 mode_name 识别为 UNKNOWN。
        echo "[vs10] r22-align: HDR10+ source + HDR10+ TV -> native BYPASS (not DV conversion)" >&2
      elif [ "$DV_SUPPORT" -eq 1 ]; then
        out=$MODE_BYPASS            # 仅 DV 电视：HDR10+ 仍原生直出，让电视处理
      else
        out=$MODE_SDR10             # 电视既不支持 PQ 也不支持 DV：转 SDR
      fi
      ;;
    hdr10)
      if [ "$HDR_PQ" -eq 1 ] || [ "$DV_SUPPORT" -eq 1 ]; then
        out=$MODE_BYPASS            # 电视支持 HDR10/DV，原生直出
      else
        out=$MODE_SDR10             # 转 SDR
      fi
      ;;
    hlg)
      if [ "$HDR_HLG" -eq 1 ] || [ "$HDR_PQ" -eq 1 ]; then
        out=$MODE_BYPASS
      else
        out=$MODE_SDR10
      fi
      ;;
    sdr8|sdr10|*)
      out=$MODE_BYPASS              # SDR 保持原生，避免错误升格
      ;;
  esac
  echo "$out"
}

mode_name() {
  case "$1" in
    0) echo "IPT" ;; 1) echo "IPT_TUNNEL" ;; 2) echo "HDR10" ;;
    3) echo "SDR10" ;; 5) echo "BYPASS(DV直通/SDR原生)" ;; *) echo "UNKNOWN($1)" ;;
  esac
}

# ---------- 应用（写 sysfs，节点不存在则降级不崩溃）----------
apply_mode() {
  local mode="$1"
  if [ ! -w "$DV_MODE" ]; then
    log "警告: $DV_MODE 不存在/不可写 → 跳过写入（节点需内核 amdolby_vision 增强，实机确认）"
    return 0
  fi
  if echo "$mode" > "$DV_MODE" 2>/dev/null; then
    log "已写 dolby_vision_mode=$mode ($(mode_name "$mode"))"
  else
    log "写入失败（权限/内核拒绝）"
  fi
}

# ---------- 参数解析 ----------
while [ $# -gt 0 ]; do
  case "$1" in
    --source)
      [ $# -ge 2 ] || { log "错误: --source 缺少参数"; exit 2; }
      SOURCE="$2"; shift 2 ;;
    --policy)
      [ $# -ge 2 ] || { log "错误: --policy 缺少参数"; exit 2; }
      POLICY="$2"; shift 2 ;;
    --apply) APPLY=1; shift ;;
    --probe) PROBE_ONLY=1; shift ;;
    --dry-run) APPLY=0; shift ;;
    -h|--help) sed -n '2,30p' "$0"; exit 0 ;;
    *) log "未知参数: $1"; shift ;;
  esac
done

probe_sink
# [R89] 补诊断：dolby_vision_flags / ll_policy 此前读了却从不输出（SC2034 死变量）。
#   ll_policy 直接决定 DV 低延迟通路，排障时必须能看到实际值，否则无从判断是否被 cmdline 覆盖。
log "dolby_vision_flags=$(read_node "$DV_FLAGS") dolby_vision_ll_policy=$(read_node "$DV_LL_POLICY")"
if [ "$PROBE_ONLY" -eq 1 ]; then exit 0; fi

[ "$SOURCE" = "auto" ] && SOURCE=$(probe_source_auto)
MODE=$(decide "$SOURCE" "$POLICY")

log "片源=$SOURCE 策略=$POLICY → 决策模式=$MODE ($(mode_name "$MODE"))"
if [ "$APPLY" -eq 1 ]; then
  apply_mode "$MODE"
else
  log "dry-run：未写节点（加 --apply 应用）"
fi
