#!/bin/sh
# ============================================================
# AI PQ 画质增强引擎（移植自 Dune HD 官方 Amlogic 分支的画质档位语义）
# ------------------------------------------------------------
# 来源与合法性（2026-12-07 分层取证）：
#   L2 交互语义：Dune APK classes.dex 反编译（REA + jadx 引擎）
#     FwAPKAmlogicDisplayManager$PictureQualityAiPqModeVideoSetting.apply():
#       value="no"     -> SetAipqMode(-1) + setAipqEnable(false)
#       value="low"    -> SetAipqMode(1)  + setAipqEnable(true)
#       value="middle" -> SetAipqMode(2)  + setAipqEnable(true)
#       value="high"   -> SetAipqMode(3)  + setAipqEnable(true)
#     Dune 底层走私有 Android vendor HAL (SystemControlManager.manager 反射)，
#     CoreELEC 无此 HAL，故不能直接照搬写入方式。
#   L1 硬件能力：4Pro 内核源码实锤
#     drivers/amlogic/media/video_sink/vpp_pq_process.c:
#       module_param(aipq_set_policy, uint, 0664)  -> /sys/module/amvideo/parameters/aipq_set_policy
#       aipq_scs_bld_proc() / aipq_tiir_policy_proc()  神经网络场景分类 PQ 引擎
#     drivers/amlogic/media/video_sink/video.c:
#       __ATTR(pq_default, 0664, pq_default_show, pq_default_store)  -> /sys/class/video/pq_default
#       __ATTR_WO(pq_data)  -> "1 <scene> <idx> <val>" 写 / "0 <scene> <idx>" 读
#     .config: CONFIG_AMLOGIC_MEDIA_VIDEO_PROCESSOR=y
#
# 诚实边界：
#   4Pro 的 AI PQ 是"神经网络场景自动优化"，Dune 档位是"手动强度级别"，
#   两者机制不同。本引擎把 Dune 档位语义映射到 4Pro 内核可控参数：
#     off  -> aipq_set_policy=0（回到内核默认策略）+ pq_default 还原首次应用前基准
#     low/middle/high -> aipq_set_policy=1 + pq_default 10 维强度按系数缩放
#   注：Linux 4.9 内核中 aipq_set_policy 是 0/1 策略选择（0=默认算法,1=top3 blend），
#   不是硬开关；本脚本按"策略+强度表"做软件近似，off 仅还原到默认策略/默认表。
#   节点不存在 -> 明确 unsupported/no-op，不伪造效果。偏好始终持久化。
#
# 用法:
#   sh aipq-engine.sh --probe                 # 探测 4Pro AI PQ 节点与档位语义
#   sh aipq-engine.sh --list                  # 列出档位（含 Dune 语义映射）
#   sh aipq-engine.sh --preset high           # 仅保存偏好（dry-run）
#   sh aipq-engine.sh --preset high --apply   # 应用档位到 sysfs
#   sh aipq-engine.sh --current               # 显示当前档位
#
# 测试: SYSROOT 覆盖 sysfs/storage 根做 mock
#   SYSROOT=/tmp/aipq-mock sh aipq-engine.sh --probe
# ============================================================

SYSROOT="${SYSROOT:-}"
CFG_DIR="${SYSROOT}/storage/.config/aipq"
CFG_FILE="${CFG_DIR}/preset"
# 首次应用前保存的原始 pq_default 基准，避免重复 --apply 对已缩放值二次缩放
PQ_BASE_FILE="${CFG_DIR}/pq_base"

# 4Pro 内核实锤节点（首选）+ 其它 Amlogic 机型 fallback
first_existing() {
  for _p in "$@"; do
    [ -e "${SYSROOT}${_p}" ] && { echo "${SYSROOT}${_p}"; return 0; }
  done
  echo "${SYSROOT}$1"
}

AIPQ_POLICY=$(first_existing \
  /sys/module/amvideo/parameters/aipq_set_policy \
  /sys/module/videopq/parameters/aipq_set_policy \
  /sys/module/amvpp/parameters/aipq_set_policy)
PQ_DEFAULT=$(first_existing \
  /sys/class/video/pq_default \
  /sys/class/amvideo/pq_default)
CUR_SCENES="${SYSROOT}/sys/class/video/cur_ai_scenes"

# 4Pro 内核 vpp_pq_process.c 的默认场景 PQ 表（faceskin 行，10 维）
# 作为缩放基准；仅在 pq_default 可读时以其实际值为基准，否则用此内置默认。
KERNEL_DEFAULT_PQ="0 0 50 20 20 0 0 0 0 0"

log() { echo "[aipq] $*"; }
read_node() { [ -r "$1" ] && head -n1 "$1" 2>/dev/null | tr -d '\0\r\n' || echo ""; }

# 档位定义：name -> Dune语义值 / 强度系数 / 引擎开关
# Dune: -1=off, 1=low, 2=middle, 3=high（jadx apply() 反编译实锤）
preset_info() {
  case "$1" in
    off)    echo "dune=-1|scale=0|enable=0|label=Off" ;;
    low)    echo "dune=1|scale=50|enable=1|label=Low" ;;
    middle) echo "dune=2|scale=75|enable=1|label=Middle" ;;
    high)   echo "dune=3|scale=100|enable=1|label=High" ;;
    *)      echo "" ;;
  esac
}

PRESET_NAMES="off low middle high"

list_presets() {
  log "AI PQ 画质档位（移植 Dune 官方 Amlogic 分支语义）："
  for p in $PRESET_NAMES; do
    log "  ${p}: $(preset_info "$p")"
  done
  log "Dune 语义：off=-1 / low=1 / middle=2 / high=3（jadx 反编译实锤）"
  log "4Pro 内核映射：aipq_set_policy(开关) + pq_default(10维强度缩放)"
}

probe_nodes() {
  log "探测 4Pro AI PQ 节点："
  found=0
  for n in "$AIPQ_POLICY" "$PQ_DEFAULT" "$CUR_SCENES"; do
    if [ -e "$n" ]; then
      log "  [OK]   ${n#"$SYSROOT"} = $(read_node "$n")"
      found=$((found+1))
    else
      log "  [MISS] ${n#"$SYSROOT"}"
    fi
  done
  log "可用节点数: ${found}/3"
  if [ "$found" -gt 0 ]; then
    log "结论: AI PQ 引擎可用"
  else
    log "结论: 当前内核无 AI PQ 节点，档位仅保存偏好"
  fi
  return 0
}

# 归一化 10 维 PQ 表：只保留数字并校验恰好 10 项，否则返回空
normalize_pq() {
  _n=$(printf '%s' "$1" | tr ' ' '\n' | grep -E '^[0-9]+$' | head -n 10 | tr '\n' ' ' | sed 's/ *$//')
  [ "$(printf '%s' "$_n" | wc -w)" -eq 10 ] || { echo ""; return 1; }
  echo "$_n"
}

# 按系数缩放 pq_default 的 10 个值（整数，0..100）
scale_pq() {
  vals="$1"; scale="$2"; out=""
  for v in $vals; do
    if [ "$v" = "0" ]; then
      out="$out 0"
    else
      # 整数运算: (v * scale + 50) / 100 四舍五入
      sv=$(( (v * scale + 50) / 100 ))
      [ "$sv" -gt 100 ] && sv=100
      out="$out $sv"
    fi
  done
  echo "${out# }"
}

apply_preset() {
  p="$1"; do_apply="$2"
  info=$(preset_info "$p")
  [ -z "$info" ] && { log "错误: 未知档位 ${p}"; return 1; }

  dune=-1; scale=0; enable=0; label="$p"
  IFS='|'
  for kv in $info; do
    k=${kv%%=*}; v=${kv#*=}
    case "$k" in
      dune) dune="$v" ;; scale) scale="$v" ;; enable) enable="$v" ;; label) label="$v" ;;
    esac
  done
  unset IFS

  log "档位 ${p} (${label}): Dune语义=${dune} 强度=${scale}% 引擎=${enable}"

  # 持久化偏好（一定做）
  mkdir -p "$CFG_DIR" 2>/dev/null
  printf '%s\n' "$p" > "$CFG_FILE" 2>/dev/null
  log "已保存偏好 ${CFG_FILE}"

  if [ "$do_apply" != "1" ]; then
    log "dry-run：未写 sysfs（加 --apply 应用）"
    return 0
  fi

  rc=0
  # 1) 引擎策略开关
  if [ -e "$AIPQ_POLICY" ]; then
    if printf '%s\n' "$enable" > "$AIPQ_POLICY" 2>/dev/null; then
      log "已写 aipq_set_policy=${enable}"
    else
      log "写入 aipq_set_policy 失败（权限/只读）"
      rc=1
    fi
  else
    log "跳过 aipq_set_policy（节点不存在）"
    [ "$enable" = "1" ] && rc=1
  fi

  # 2) 强度档位（off 时尝试把 pq_default 还原为首次应用前基准）
  if [ "$enable" = "1" ] && [ "$scale" -gt 0 ]; then
    if [ -e "$PQ_DEFAULT" ]; then
      base=""
      if [ -r "$PQ_BASE_FILE" ]; then
        base=$(normalize_pq "$(read_node "$PQ_BASE_FILE")" 2>/dev/null)
      fi
      if [ -z "$base" ]; then
        # pq_default_show 输出 "default scene pq: 0 0 50 20 20 0 0 0 0 0"，取数字部分
        base=$(normalize_pq "$(read_node "$PQ_DEFAULT")" 2>/dev/null)
        [ -n "$base" ] || base="$KERNEL_DEFAULT_PQ"
        printf '%s\n' "$base" > "$PQ_BASE_FILE" 2>/dev/null
      fi
      scaled=$(scale_pq "$base" "$scale")
      if printf '%s\n' "$scaled" > "$PQ_DEFAULT" 2>/dev/null; then
        log "已写 pq_default=${scaled} (基准=${base}, 系数=${scale}%)"
      else
        log "写入 pq_default 失败（权限/只读）"
        rc=1
      fi
    else
      log "跳过 pq_default（节点不存在，档位仅保存偏好）"
      rc=1
    fi
  elif [ "$enable" = "0" ] && [ -e "$PQ_DEFAULT" ]; then
    base=""
    if [ -r "$PQ_BASE_FILE" ]; then
      base=$(normalize_pq "$(read_node "$PQ_BASE_FILE")" 2>/dev/null)
    fi
    if [ -n "$base" ]; then
      if printf '%s\n' "$base" > "$PQ_DEFAULT" 2>/dev/null; then
        log "已还原 pq_default=${base}"
      else
        log "还原 pq_default 失败（权限/只读）"
        rc=1
      fi
    fi
  fi
  if [ "$rc" -eq 0 ]; then
    log "应用完成：${p}"
  else
    log "应用未生效：${p}（节点缺失或写入失败）"
  fi
  return "$rc"
}

current_preset() {
  if [ -r "$CFG_FILE" ]; then
    cat "$CFG_FILE"
  else
    echo "off (default, not persisted)"
  fi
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
    -h|--help)  sed -n '2,40p' "$0"; exit 0 ;;
    *) log "未知参数: $1"; shift ;;
  esac
done

if [ -n "$P" ]; then
  apply_preset "$P" "$APPLY"
else
  list_presets
fi
