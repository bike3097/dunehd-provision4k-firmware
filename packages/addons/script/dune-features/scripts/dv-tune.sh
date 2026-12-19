#!/bin/sh
# ============================================================
# Dolby Vision 调校引擎（Dune HD Pro Vision 4K r24/r25 更新日志对齐）
# ------------------------------------------------------------
# 目标：把 Dune r25 "Dolby Vision tuning ... LLDV-HDR mode and controls
# for target peak brightness, black level and colorspace" 的语义，用 4Pro
# 内核 (4.9.269) 真实可写的 amdolby_vision module_param 节点落地。
#
# 来源与合法性（分层取证，2026-12-08）：
#   L2 更新日志：dune-hd.com/firmware/provision4k —— r25 alpha:
#     "Dolby Vision tuning now available on Pro Vision 4K. Includes
#      LLDV-HDR mode and controls for ... colorspace during playback."
#   L1 内核实锤（4Pro amdolby_vision.c，均为 module_param 0664 可写）：
#     dolby_vision_ll_policy : 0=LL_DISABLE, 1=LL_YUV422, 2=LL_RGB444
#     dv_ll_output_mode      : 输出目标（默认 DOLBY_VISION_OUTPUT_MODE_HDR10=2）
#     force_yuv_range        : 0x10=SMPTE(limited), 0x11=FULL（见 :6580）
#     dolby_vision_hdr10_policy : 位掩码 HDR=0x2 HLG=0x10 SDR=0x40，默认 0x52
#
# 诚实边界（关键）：
#   - xbmc_dv_md_source_max_pq/min_pq、xbmc_dv_hdr10_max_lum/min_lum
#     在播放时被内核从码流元数据覆盖（amdolby_vision.c:5242/5420 实锤），
#     静态写值会在下一帧被冲掉，故本引擎只探测、不写这些节点。
#   - 节点不存在 → 明确 unsupported/no-op，不伪造效果。
#   - 偏好始终持久化到 /storage/.config/dune-settings/dv-tune。
#   - 默认 dry-run，只有 --apply 才写 sysfs。
#
# 用法:
#   sh dv-tune.sh --probe                       # 探测所有 DV 节点与当前值
#   sh dv-tune.sh --list                        # 列出档位
#   sh dv-tune.sh --preset auto                 # 仅保存偏好（dry-run）
#   sh dv-tune.sh --preset llldv-hdr --apply    # 应用 LLDV-HDR 档位
#   sh dv-tune.sh --current                     # 显示当前档位
#   sh dv-tune.sh --reset --apply               # 恢复内核默认并清偏好
#
# 测试: SYSROOT 覆盖 sysfs/storage 根做 mock
#   SYSROOT=/tmp/dv-mock sh dv-tune.sh --probe
# ============================================================

SYSROOT="${SYSROOT:-}"
CFG_DIR="${SYSROOT}/storage/.config/dune-settings"
CFG_FILE="${CFG_DIR}/dv-tune"

first_existing() {
  for _p in "$@"; do
    [ -e "${SYSROOT}${_p}" ] && { echo "${SYSROOT}${_p}"; return 0; }
  done
  echo "${SYSROOT}$1"
}

# 4Pro 内核实锤节点（首选）+ 其它 Amlogic 机型 fallback
DV_LL_POLICY=$(first_existing \
  /sys/module/amdolby_vision/parameters/dolby_vision_ll_policy \
  /sys/module/aml_media/parameters/dolby_vision_ll_policy)
DV_LL_OUTPUT=$(first_existing \
  /sys/module/amdolby_vision/parameters/dv_ll_output_mode \
  /sys/module/aml_media/parameters/dv_ll_output_mode)
YUV_RANGE=$(first_existing \
  /sys/module/amdolby_vision/parameters/force_yuv_range \
  /sys/module/aml_media/parameters/force_yuv_range)
HDR10_POLICY=$(first_existing \
  /sys/module/amdolby_vision/parameters/dolby_vision_hdr10_policy \
  /sys/module/aml_media/parameters/dolby_vision_hdr10_policy)
# 仅探测不写（播放时被内核覆盖）
MD_MAX_PQ=$(first_existing /sys/class/amdolby_vision/amdv_tmin_pq)
MD_MIN_LUM=$(first_existing /sys/class/amdolby_vision/amdv_tmin_lum)

log() { echo "[dv-tune] $*"; }
read_node() { [ -r "$1" ] && head -n1 "$1" 2>/dev/null | tr -d '\0\r\n' || echo ""; }

# 档位定义：name -> "ll_policy ll_output yuv_range hdr10_policy|label"
# 值来自内核常量；auto 不强制写任一节点（回归内核/Kodi 默认）。
preset_info() {
  case "$1" in
    auto)           echo "none none none none|Auto (kernel/Kodi default)" ;;
    # LLDV-HDR：低延迟 DV 转 HDR10（Dune r25 核心项）
    llldv-hdr)      echo "1 2 none none|LLDV-HDR (low-latency DV to HDR10)" ;;
    llldv-rgb)      echo "2 2 none none|LLDV-RGB444" ;;
    native-dv)      echo "0 none none none|Native DV passthrough" ;;
    # colorspace 控制（Dune r25 colorspace 项）
    range-limited)  echo "none none 0x10 none|Limited range (SMPTE 16-235)" ;;
    range-full)     echo "none none 0x11 none|Full range (0-255)" ;;
    *) echo "" ;;
  esac
}

list_presets() {
  log "可用档位（Dune Pro Vision 4K r24/r25 对齐）："
  for p in auto llldv-hdr llldv-rgb native-dv range-limited range-full; do
    log "  - $p : $(preset_info "$p" | sed 's/.*|//')"
  done
}

probe_nodes() {
  log "=== DV 调校节点探测（4Pro amdolby_vision）==="
  for _n in "$DV_LL_POLICY" "$DV_LL_OUTPUT" "$YUV_RANGE" "$HDR10_POLICY"; do
    if [ -e "$_n" ]; then
      log "WRITE $(basename "$_n") = $(read_node "$_n")"
    else
      log "ABSENT $(basename "$_n") <no-op>"
    fi
  done
  log "--- 仅探测不写（播放时内核覆盖）---"
  for _n in "$MD_MAX_PQ" "$MD_MIN_LUM"; do
    if [ -e "$_n" ]; then
      log "READONLY $(basename "$_n") = $(read_node "$_n")"
    else
      log "ABSENT $(basename "$_n") <no-op>"
    fi
  done
}

write_node() {
  _path="$1"; _val="$2"; _name="$3"
  [ "$_val" = "none" ] && return 0
  if [ -e "$_path" ]; then
    if echo "$_val" > "$_path" 2>/dev/null; then
      log "已写 $_name=$_val"
    else
      log "写入 $_name 失败（只读/内核拒绝）"
    fi
  else
    log "跳过 $_name（节点不存在，档位仅保存偏好）"
  fi
}

apply_preset() {
  _p="$1"; _apply="$2"
  _info=$(preset_info "$_p")
  [ -z "$_info" ] && { log "未知档位: $_p"; return 1; }
  _vals=${_info%%|*}
  _label=${_info##*|}
  _ll=; _out=; _range=; _hp=
  read -r _ll _out _range _hp <<EOF
$_vals
EOF
  log "档位=$_p ($_label) apply=$_apply"

  # 偏好始终持久化（与 aipq/vxp 口径一致；dry-run 也保存偏好，仅不写 sysfs）
  mkdir -p "$CFG_DIR" 2>/dev/null
  if echo "$_p" > "$CFG_FILE" 2>/dev/null; then
    log "偏好已保存: $CFG_FILE"
  else
    log "偏好保存失败（只读存储）"
  fi

  if [ "$_apply" = "1" ]; then
    write_node "$DV_LL_POLICY"  "$_ll"    "dolby_vision_ll_policy"
    write_node "$DV_LL_OUTPUT"  "$_out"   "dv_ll_output_mode"
    write_node "$YUV_RANGE"     "$_range" "force_yuv_range"
    write_node "$HDR10_POLICY"  "$_hp"    "dolby_vision_hdr10_policy"
  else
    log "dry-run：偏好已保存，未写 sysfs（加 --apply 应用）"
  fi
  return 0
}

current_preset() {
  if [ -r "$CFG_FILE" ]; then
    cat "$CFG_FILE"
  else
    echo "auto (default, not persisted)"
  fi
}

reset_defaults() {
  _apply="$1"
  if [ "$_apply" = "1" ]; then
    if rm -f "$CFG_FILE" 2>/dev/null; then
      log "偏好已清除"
    else
      log "清除偏好失败"
    fi
    # 回归内核默认：LL 关闭、输出 HDR10、range 自动(0)、hdr10_policy 0x52
    write_node "$DV_LL_POLICY"  "0"    "dolby_vision_ll_policy"
    write_node "$DV_LL_OUTPUT"  "2"    "dv_ll_output_mode"
    write_node "$YUV_RANGE"     "0"    "force_yuv_range"
    write_node "$HDR10_POLICY"  "0x52" "dolby_vision_hdr10_policy"
  else
    log "dry-run：reset 仅预览，未清除偏好/未写 sysfs（加 --apply 应用）"
  fi
}

P=""
APPLY=0
RESET=0
while [ $# -gt 0 ]; do
  case "$1" in
    --preset)
      [ $# -ge 2 ] || { log "错误: --preset 缺少档位参数"; exit 2; }
      P="$2"; shift 2 ;;
    --apply)    APPLY=1; shift ;;
    --dry-run)  APPLY=0; shift ;;
    --probe)    probe_nodes; exit 0 ;;
    --list)     list_presets; exit 0 ;;
    --current)  current_preset; exit 0 ;;
    --reset)    RESET=1; shift ;;
    -h|--help)  sed -n '2,40p' "$0"; exit 0 ;;
    *) log "未知参数: $1"; shift ;;
  esac
done

if [ "$RESET" -eq 1 ]; then
  reset_defaults "$APPLY"
elif [ -n "$P" ]; then
  apply_preset "$P" "$APPLY"
else
  list_presets
fi
