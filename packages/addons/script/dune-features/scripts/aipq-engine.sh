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
#       __ATTR_WO(pq_data)  -> "1 <scene 0..24> <idx 0..9> <val>" 写（25场景完整PQ表）
#       __ATTR(cur_ai_scenes, 0444) / __ATTR(cur_aipq_sp, 0444) -> 场景识别只读诊断
#     drivers/amlogic/media/enhancement/amvecm/ai_pq/ai_pq.c:
#       module_param(aipq_en, uint, 0664) -> /sys/module/am_vecm/parameters/aipq_en
#       7-bit 场景增强位图（blue/green/skin/peaking/saturation/dynamic_contrast/noise）
#     .config: CONFIG_AMLOGIC_MEDIA_VIDEO_PROCESSOR=y / ENHANCEMENT_VECM=y
#
# 诚实边界：
#   4Pro 的 AI PQ 是"神经网络场景自动优化"，Dune 档位是"手动强度级别"，
#   两者机制不同。本引擎把 Dune 档位语义映射到 4Pro 内核可控参数：
#     off -> aipq_set_policy=0 + am_vecm aipq_en=0 + 25场景 PQ 表还原内核默认表
#     low/middle/high -> aipq_set_policy=1 + am_vecm aipq_en=127
#                        + pq_data 25 场景表按 50/75/100% 缩放
#   注：Linux 4.9 内核中 aipq_set_policy 是 0/1 策略选择（0=默认算法,1=top3 blend），
#   不是硬开关；pq_data 为 write-only，基准表采用 4.9-20 内核编译期 vpp_pq_data。
#   若无 pq_data（旧内核）则回退到仅缩放 pq_default（scene24 默认场景）。
#   节点不存在 -> 明确 unsupported/no-op，不伪造效果。偏好始终持久化。
#
# 用法:
#   sh aipq-engine.sh --probe                 # 探测 4Pro AI PQ 节点（含可写性/准确率分级）
#   sh aipq-engine.sh --list                  # 列出档位（含 Dune 语义映射）
#   sh aipq-engine.sh --preset high           # 仅保存偏好（dry-run）
#   sh aipq-engine.sh --preset high --apply   # 应用档位到 sysfs
#   sh aipq-engine.sh --current               # 显示当前档位
#   sh aipq-engine.sh --restore               # 开机恢复已保存档位（无偏好/节点缺失不阻断启动）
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
PQ_DATA=$(first_existing \
  /sys/class/video/pq_data \
  /sys/class/amvideo/pq_data)
CUR_SCENES="${SYSROOT}/sys/class/video/cur_ai_scenes"
CUR_AIPQ_SP="${SYSROOT}/sys/class/video/cur_aipq_sp"
AMVECM_AIPQ_EN=$(first_existing \
  /sys/module/am_vecm/parameters/aipq_en \
  /sys/module/amvecm/parameters/aipq_en)

# 4Pro 内核 vpp_pq_process.c 默认场景（SCENE 24 DEFAUT_SETTING）10 维
# 旧内核仅 pq_default 可用时的缩放基准。最终兜底，不再误用 faceskin 行。
KERNEL_DEFAULT_PQ="0 0 0 100 30 0 0 0 0 0"

# 4Pro 内核 vpp_pq_process.c vpp_pq_data[25][10] 编译期默认表（场景0..24）。
# pq_data 是 write-only 节点，用户态无法读回当前表，故以编译期表为基准。
KERNEL_PQ_TABLE="0 0 50 20 20 0 0 0 0 0
70 0 0 0 20 0 0 0 0 0
0 0 0 20 30 0 0 0 0 0
0 0 0 50 0 4 0 0 0 0
0 60 0 40 20 0 0 0 0 0
0 0 0 0 0 6 0 0 0 0
0 0 0 40 0 2 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 70 0 0 0 0 0
0 0 0 100 70 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 80 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 80 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0"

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
  log "4Pro 内核映射：aipq_set_policy(策略) + pq_data(25场景PQ表缩放) + aipq_en(经典AI PQ位图)"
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
  log "探测 4Pro AI PQ 节点（对照 linux-amlogic 4.9-20 源码）："
  _core_found=0; _core_total=0
  _policy_w=0; _pq_w=0; _table_w=0
  for n in "$AIPQ_POLICY" "$PQ_DEFAULT" "$PQ_DATA" "$CUR_SCENES" "$CUR_AIPQ_SP"; do
    _core_total=$((_core_total + 1))
    _rel=${n#"$SYSROOT"}
    _state=$(node_state "$n")
    if [ "$_state" = absent ]; then
      log "  [MISS] ${_rel}"
      continue
    fi
    _core_found=$((_core_found + 1))
    _val=""
    [ -r "$n" ] && _val=$(read_node "$n")
    if [ -n "$_val" ]; then
      log "  [OK:${_state}] ${_rel} = ${_val}"
    else
      log "  [OK:${_state}] ${_rel}"
    fi
    case "$n" in
      "$AIPQ_POLICY") [ -w "$n" ] && _policy_w=1 ;;
      "$PQ_DEFAULT") [ -w "$n" ] && _pq_w=1 ;;
      "$PQ_DATA") [ -w "$n" ] && _table_w=1 ;;
    esac
  done
  log "内核核心节点: ${_core_found}/${_core_total}"
  _amv_state=$(node_state "$AMVECM_AIPQ_EN")
  _amv_rel=${AMVECM_AIPQ_EN#"$SYSROOT"}
  if [ "$_amv_state" = absent ]; then
    log "  [MISS] ${_amv_rel}（am_vecm 经典 AI PQ 7-bit 位图）"
  else
    _amv_val=""
    [ -r "$AMVECM_AIPQ_EN" ] && _amv_val=$(read_node "$AMVECM_AIPQ_EN")
    log "  [OK:${_amv_state}] ${_amv_rel} = ${_amv_val:-<empty>}（am_vecm 经典 AI PQ 位图）"
  fi
  if [ "$_policy_w" = 1 ] && { [ "$_table_w" = 1 ] || [ "$_pq_w" = 1 ]; }; then
    if [ "$_table_w" = 1 ]; then
      log "结论: AI PQ 引擎可用（策略 + 25 场景 pq_data 表可写）"
    else
      log "结论: AI PQ 引擎部分可用（仅默认场景 pq_default 可写，识别场景不缩放）"
    fi
  elif [ "$_core_found" -gt 0 ]; then
    if [ "$_policy_w" = 0 ] && [ "$_pq_w" = 0 ] && [ "$_table_w" = 0 ]; then
      log "结论: 仅只读诊断节点存在，无法应用档位"
    else
      log "结论: AI PQ 节点不完整（缺策略或 PQ 表可写节点），无法完整应用档位"
    fi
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

# pq_data 25 场景缩放行：输出全部默认非零单元的目标值 "scene idx scaled_val"。
# 全量写非零单元保证 low→high/重复 apply 幂等（不依赖当前表读回，节点 write-only）。
pq_scale_lines() {
  printf '%s\n' "$KERNEL_PQ_TABLE" | awk -v scale="$1" '
    NF {
      for (i = 1; i <= NF; i++) {
        v = $i + 0
        if (v == 0) continue
        sv = int((v * scale + 50) / 100)
        if (sv > 100) sv = 100
        if (sv == 0) sv = 1
        printf "%d %d %d\n", NR - 1, i - 1, sv
      }
    }'
}

# 还原内核默认表：输出所有默认非零单元原值
pq_restore_lines() {
  printf '%s\n' "$KERNEL_PQ_TABLE" | awk '
    NF {
      for (i = 1; i <= NF; i++) {
        v = $i + 0
        if (v != 0) printf "%d %d %d\n", NR - 1, i - 1, v
      }
    }'
}

# 逐行写 pq_data，格式 "1 <scene> <idx> <val>"；结果计数放 WROTE/FAILED
write_pq_lines() {
  _lines="$1"; WROTE=0; FAILED=0
  while IFS= read -r _line; do
    [ -n "$_line" ] || continue
    if printf '1 %s\n' "$_line" > "$PQ_DATA" 2>/dev/null; then
      WROTE=$((WROTE + 1))
    else
      FAILED=$((FAILED + 1))
    fi
  done <<EOF
$_lines
EOF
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

  log "档位 ${p} (${label}): Dune语义=${dune} 强度=${scale}％ 引擎=${enable}"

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

  # 1b) 经典 am_vecm AI PQ 场景增强位图（7 bit 全开=127；off=0）
  if [ -e "$AMVECM_AIPQ_EN" ]; then
    if [ "$enable" = "1" ]; then _amv=127; else _amv=0; fi
    if printf '%s\n' "$_amv" > "$AMVECM_AIPQ_EN" 2>/dev/null; then
      log "已写 aipq_en=${_amv}（am_vecm 经典 AI PQ 位图）"
    else
      log "写入 aipq_en 失败（权限/只读）"
      rc=1
    fi
  else
    log "跳过 am_vecm aipq_en（节点不存在）"
  fi

  # 2) 强度档位：优先 pq_data 写 25 场景完整表；旧内核回退 pq_default(scene24)
  if [ -w "$PQ_DATA" ]; then
    if [ "$enable" = "1" ] && [ "$scale" -gt 0 ]; then
      _lines=$(pq_scale_lines "$scale")
      write_pq_lines "$_lines"
      if [ "$FAILED" -gt 0 ]; then
        log "写入 pq_data 失败 ${FAILED} 项（成功 ${WROTE} 项）"
        rc=1
      else
        log "已写 pq_data ${WROTE} 项（25场景表按 ${scale}％ 缩放）"
      fi
    else
      _lines=$(pq_restore_lines)
      write_pq_lines "$_lines"
      if [ "$FAILED" -gt 0 ]; then
        log "还原 pq_data 失败 ${FAILED} 项（成功 ${WROTE} 项）"
        rc=1
      else
        log "已还原 pq_data ${WROTE} 项为内核默认表"
      fi
    fi
  elif [ -e "$PQ_DEFAULT" ]; then
    log "提示: pq_data 不可写，回退 pq_default（仅 scene24 默认场景）"
    if [ "$enable" = "1" ] && [ "$scale" -gt 0 ]; then
      base=""
      if [ -r "$PQ_BASE_FILE" ]; then
        base=$(normalize_pq "$(read_node "$PQ_BASE_FILE")" 2>/dev/null)
      fi
      if [ -z "$base" ]; then
        base=$(normalize_pq "$(read_node "$PQ_DEFAULT")" 2>/dev/null)
        [ -n "$base" ] || base="$KERNEL_DEFAULT_PQ"
        printf '%s\n' "$base" > "$PQ_BASE_FILE" 2>/dev/null
      fi
      scaled=$(scale_pq "$base" "$scale")
      if printf '%s\n' "$scaled" > "$PQ_DEFAULT" 2>/dev/null; then
        log "已写 pq_default=${scaled} (基准=${base}, 系数=${scale}％)"
      else
        log "写入 pq_default 失败（权限/只读）"
        rc=1
      fi
    else
      base=""
      if [ -r "$PQ_BASE_FILE" ]; then
        base=$(normalize_pq "$(read_node "$PQ_BASE_FILE")" 2>/dev/null)
      fi
      # 无基准文件时按内核编译期默认场景表还原，避免 off 后仍停留在已缩放值
      [ -n "$base" ] || base="$KERNEL_DEFAULT_PQ"
      if [ -n "$base" ]; then
        if printf '%s\n' "$base" > "$PQ_DEFAULT" 2>/dev/null; then
          log "已还原 pq_default=${base}"
        else
          log "还原 pq_default 失败（权限/只读）"
          rc=1
        fi
      fi
    fi
  else
    log "跳过 PQ 表写入（pq_data 与 pq_default 均不可用，档位仅保存偏好）"
    [ "$enable" = "1" ] && rc=1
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

# [R239] 开机恢复已保存档位。内核 aipq_set_policy/pq_data 重启后回默认，
# 旧版只写 /storage/.config/aipq/preset 不自动重放，导致设置「中」重启后失效。
# 本入口供 picture-preset-restore.service 开机调用；无效偏好/节点缺失均返回 0，
# 不阻断启动，失败只记日志并保留偏好供下次重试。
restore_saved() {
  if [ ! -r "$CFG_FILE" ]; then
    log "恢复偏好：未保存档位，跳过"
    return 0
  fi
  saved=$(head -n1 "$CFG_FILE" 2>/dev/null | tr -d ' \t\r\n')
  case "$saved" in
    low|middle|high|off) ;;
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
    -h|--help)  sed -n '2,41p' "$0"; exit 0 ;;
    *) log "未知参数: $1"; shift ;;
  esac
done

if [ -n "$P" ]; then
  apply_preset "$P" "$APPLY"
else
  list_presets
fi
