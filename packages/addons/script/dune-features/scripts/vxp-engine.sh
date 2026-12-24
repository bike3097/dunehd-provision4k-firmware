#!/bin/sh
# ============================================================
# VXP 画质档位引擎（软件近似实现 · Amlogic S905X4 / CoreELEC）
# ------------------------------------------------------------
# 重要声明（诚实边界）：
#   原厂 Dune HD 的 VXP 是 Realtek RTD1619DR 专有画质引擎硬件，
#   Amlogic S905X4 平台无对应硬件/API，无法 1:1 移植。
#   本引擎基于内核已启用的 Amlogic 视频处理器
#   (CONFIG_AMLOGIC_MEDIA_VIDEO_PROCESSOR / DEINTERLACE) 与可用的
#   sysfs 画质节点，实现"档位化画质偏好"的软件近似：
#     - 探测优先：逐个尝试已知 Amlogic PP/PQ sysfs 节点
#     - 档位映射原厂维度：ACE(自适应对比)/shadows/highlights/去隔行
#     - 节点不存在 -> 明确返回 unsupported/no-op，绝不伪造效果或写无效节点
#     - [R75] 去隔行 off 接入 Dune APK 实锤 / 4.9-20 内核真实节点
#       /sys/module/di/parameters/bypass_all（off=1 旁路去隔行，auto=0 正常）
#   已注册档位偏好持久化到 /storage/.config/vxp/preset（供 Kodi/播放器读取），
#   即使当前内核无对应节点，偏好也被保留，未来内核支持即可生效。
#
# 用法:
#   sh vxp-engine.sh --probe                 # 探测可用画质节点与原厂维度支持
#   sh vxp-engine.sh --preset standard       # 标准|电影|鲜艳|Vivid+增强|游戏|关
#   sh vxp-engine.sh --preset movie --apply  # 应用档位到 sysfs（dry-run 默认）
#   sh vxp-engine.sh --list                  # 列出档位及其参数
#   sh vxp-engine.sh --current               # 显示当前档位
#   sh vxp-engine.sh --restore               # 开机恢复已保存档位（无偏好/节点缺失不阻断启动）
#
# 测试: SYSROOT 覆盖 sysfs/storage 根做 mock（与 vs10-engine.sh 同范式）
#   SYSROOT=/tmp/vxp-mock sh vxp-engine.sh --probe
#
# 输出模式：档位是"偏好集合"，每个维度取值 0-100 或 enable/disable。
# ============================================================

SYSROOT="${SYSROOT:-}"
PRESET_DIR="${SYSROOT}/storage/.config/vxp"
PRESET_FILE="${PRESET_DIR}/preset"

log() { echo "[vxp] $*"; }
read_node() { [ -r "$1" ] && head -n1 "$1" 2>/dev/null | tr -d '\0\r\n' || echo ""; }

# ---------- 候选画质节点（Amlogic 常见 PP/PQ sysfs，探测优先）----------
# 这些节点是否存在取决于内核/amvpp 版本；不存在即跳过，不强行创建。
# 4.9-20 内核实锤：video.c 的 class 名为 "video"（不是 amvideo），
# 真实节点为 /sys/class/video/{brightness,contrast,saturation,vpp_brightness,vpp_contrast}；
# amvecm.c 的 class 名为 "amvecm"（brightness/contrast/saturation_hue）。
# 保留旧 amvideo 候选仅用于兼容其它内核分支。
CANDIDATE_NODES="
/sys/class/video/brightness
/sys/class/video/contrast
/sys/class/video/saturation
/sys/class/video/vpp_brightness
/sys/class/video/vpp_contrast
/sys/class/amvecm/brightness
/sys/class/amvecm/contrast
/sys/class/amvecm/saturation_hue
/sys/class/video/sharpness
/sys/class/video/sharp
/sys/class/amvideo/contrast
/sys/class/amvideo/saturation
/sys/class/amvideo/brightness
/sys/module/am_vecm/parameters/aipq_en
/sys/module/amvpp/parameters/enhance_enable
/sys/module/di/parameters/bypass_all
"

# 档位定义：维度 = ACE / shadows / highlights / deinterlace / saturation
# 可选维度（R171）：contrast / sharpness（缺省沿用旧档位语义）
# vivid_max 为自研 SDR 增强风格（对标流媒体会员“臻彩/帧绮”观感，非官方算法/认证）。
preset_params() {
  case "$1" in
    standard) echo "ace=1|shadows=25|highlights=25|deinterlace=auto|saturation=50" ;;
    movie)    echo "ace=1|shadows=35|highlights=15|deinterlace=auto|saturation=45" ;;
    vivid)    echo "ace=1|shadows=45|highlights=45|deinterlace=auto|saturation=70" ;;
    vivid_max) echo "ace=1|shadows=42|highlights=55|deinterlace=auto|saturation=88|contrast=22|sharpness=30" ;;
    game)     echo "ace=0|shadows=20|highlights=20|deinterlace=off|saturation=55" ;;
    off)      echo "ace=0|shadows=0|highlights=0|deinterlace=auto|saturation=50" ;;
    *) echo "" ;;
  esac
}

list_presets() {
  log "可用档位（原厂 VXP 维度的软件近似）："
  for p in standard movie vivid vivid_max game off; do
    log "  ${p}: $(preset_params "$p")"
  done
  log "说明: Amlogic 无 Realtek VXP 硬件，档位为画质偏好近似，节点存在才写入。"
}

node_state() {
  _n="$1"
  [ -e "$_n" ] || { echo absent; return; }
  _r=0; _w=0
  [ -r "$_n" ] && _r=1
  [ -w "$_n" ] && _w=1
  if [ "$_r" = 1 ] && [ "$_w" = 1 ]; then
    echo rw
  elif [ "$_w" = 1 ]; then
    echo wo
  elif [ "$_r" = 1 ]; then
    echo ro
  else
    echo "--"
  fi
}

probe_nodes() {
  log "探测 Amlogic 画质节点（对照 linux-amlogic 4.9-20 源码）："
  found=0; writable=0
  for n in $CANDIDATE_NODES; do
    p="${SYSROOT}${n}"
    _st=$(node_state "$p")
    if [ "$_st" = absent ]; then
      log "  [MISS] ${n}"
      continue
    fi
    found=$((found + 1))
    [ -r "$p" ] && [ -w "$p" ] && writable=$((writable + 1))
    v=$(read_node "$p")
    log "  [OK:${_st}] ${n} = ${v:-<empty>}"
  done
  log "可用节点数: ${found}（可读写: ${writable}）"
  if [ "$writable" -gt 0 ]; then
    log "结论: 检测到可写画质节点（软件近似档位可应用）"
  elif [ "$found" -gt 0 ]; then
    log "结论: 仅检测到只读/诊断节点，档位无法应用"
  else
    log "结论: 当前内核无对应画质节点，档位仅保存偏好"
  fi
  # 内核能力（只读 /proc/config.gz 或 boot config）
  if [ -r "${SYSROOT}/proc/config.gz" ]; then
    log "内核: 见 /proc/config.gz（CONFIG_AMLOGIC_MEDIA_VIDEO_PROCESSOR/DEINTERLACE）"
  fi
  return 0
}

# 写单个节点：按候选顺序取第一个存在的节点，写入档位近似值（0-100）
# 记录成功/失败计数，便于 --apply 在完全未生效时返回非 0（避免插件假成功）
pick_existing() {
  for _cand in "$@"; do
    if [ -e "${SYSROOT}${_cand}" ]; then
      echo "${SYSROOT}${_cand}"
      return 0
    fi
  done
  echo ""
}

apply_dim() {
  label="$1"; val="$2"; shift 2
  node=$(pick_existing "$@")
  if [ -z "$node" ]; then
    log "  跳过 ${label}（节点不存在）"
    return 0
  fi
  rel=${node#"$SYSROOT"}
  if [ -w "$node" ]; then
    if printf '%s\n' "$val" > "$node" 2>/dev/null; then
      log "  写入 ${rel} = ${val}"
      WRITTEN=$((WRITTEN + 1))
    else
      log "  写入失败 ${rel}（权限/内核拒绝）"
      FAILED=$((FAILED + 1))
    fi
  else
    log "  只读 ${rel}（跳过）"
    FAILED=$((FAILED + 1))
  fi
}

apply_preset() {
  p="$1"; do_apply="$2"
  params=$(preset_params "$p")
  [ -z "$params" ] && { log "错误: 未知档位 ${p}"; return 1; }
  log "档位 ${p}: ${params}"

  # 持久化偏好（一定做，即使无节点）
  mkdir -p "$PRESET_DIR" 2>/dev/null
  printf '%s\n' "$p" > "$PRESET_FILE" 2>/dev/null
  log "已保存偏好到 ${PRESET_FILE}"

  if [ "$do_apply" != "1" ]; then
    log "dry-run：未写 sysfs（加 --apply 应用）"
    return 0
  fi

  # 解析档位 -> 维度值
  ace=0; shadows=0; highlights=0; deint="auto"; sat=50
  contrast=""; sharpness=""
  IFS='|'
  for kv in $params; do
    key=${kv%%=*}; value=${kv#*=}
    case "$key" in
      ace) ace=$([ "$value" = "1" ] && echo 1 || echo 0) ;;
      shadows) shadows="$value" ;;
      highlights) highlights="$value" ;;
      deinterlace) deint="$value" ;;
      saturation) sat="$value" ;;
      contrast) contrast="$value" ;;
      sharpness) sharpness="$value" ;;
    esac
  done
  unset IFS
  # 老档位保持原语义（ace 写对比度）；新档位显式 contrast 优先。
  [ -z "$contrast" ] && contrast="$ace"

  WRITTEN=0; FAILED=0
  log "应用档位（探测到节点才写）："
  apply_dim shadows "$shadows" \
    /sys/class/video/brightness \
    /sys/class/video/vpp_brightness \
    /sys/class/amvecm/brightness \
    /sys/class/amvideo/brightness
  apply_dim contrast "$contrast" \
    /sys/class/video/contrast \
    /sys/class/video/vpp_contrast \
    /sys/class/amvecm/contrast \
    /sys/class/amvideo/contrast
  apply_dim saturation "$sat" \
    /sys/class/video/saturation \
    /sys/class/amvideo/saturation
  if [ -n "$sharpness" ]; then
    apply_dim sharpness "$sharpness" \
      /sys/class/video/sharpness \
      /sys/class/video/sharp \
      /sys/class/amvideo/sharpness
  fi
  apply_dim enhance "$ace" \
    /sys/module/amvpp/parameters/enhance_enable
  # [R75] 去隔行：Dune APK 引用、4.9-20 deinterlace.c 实锤 bypass_all 参数
  #   off -> 1 旁路去隔行；auto（其它全部档位）-> 0 恢复内核默认去隔行
  if [ "$deint" = "off" ]; then
    log "  去隔行偏好=off → 尝试写 di bypass_all=1"
    apply_dim deinterlace 1 /sys/module/di/parameters/bypass_all
  else
    apply_dim deinterlace 0 /sys/module/di/parameters/bypass_all
  fi
  # [R89] 高光维度此前解析了却从不使用（SC2034）。本机 amvideo 无对应节点，
  #   与去隔行同策略：只记录偏好，不向不存在的节点写值。
  log "  高光(highlights)=$highlights（本机无对应节点，仅记录偏好）"
  if [ "$WRITTEN" -eq 0 ]; then
    log "应用未生效：没有可写的画质节点，档位仅保存偏好"
    return 1
  fi
  if [ "$FAILED" -gt 0 ]; then
    log "部分节点写入失败：成功 ${WRITTEN}，失败 ${FAILED}"
  fi
  return 0
}

current_preset() {
  if [ -r "$PRESET_FILE" ]; then
    cat "$PRESET_FILE"
  else
    echo "standard (default, not persisted)"
  fi
}

# [R239] 开机恢复已保存档位：视频节点重启后会回内核默认，仅保存偏好文件
# 不会自动生效；供 picture-preset-restore.service 调用，失败只记日志返回 0。
restore_saved() {
  if [ ! -r "$PRESET_FILE" ]; then
    log "恢复偏好：未保存档位，跳过"
    return 0
  fi
  saved=$(head -n1 "$PRESET_FILE" 2>/dev/null | tr -d ' \t\r\n')
  case "$saved" in
    standard|movie|vivid|vivid_max|game|off) ;;
    *) log "恢复偏好：无效档位 '${saved}'，跳过"; return 0 ;;
  esac
  log "恢复偏好：应用已保存档位 ${saved}"
  if ! apply_preset "$saved" 1; then
    log "恢复偏好：${saved} 未完全生效（偏好保留，下次启动重试）"
  fi
  return 0
}

P=""
APPLY=0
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
    --restore)  restore_saved; exit 0 ;;
    -h|--help)  sed -n '2,35p' "$0"; exit 0 ;;
    *) log "未知参数: $1"; shift ;;
  esac
done

if [ -n "$P" ]; then
  apply_preset "$P" "$APPLY"
else
  list_presets
fi
