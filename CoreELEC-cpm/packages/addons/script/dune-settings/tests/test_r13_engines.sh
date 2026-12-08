#!/bin/sh
# R13 回归测试：dv-tune.sh (Dune r24/r25 DV 调校) + vs10-engine.sh (r22 HDR10+ 优先级)
# 全部用 SYSROOT/VS10_SYSROOT mock，不触碰真实 sysfs。
# 运行: sh tests/test_r13_engines.sh
set -u
SRC_DIR="$(cd "$(dirname "$0")/../source" && pwd)"
PASS=0
FAIL=0

ok()   { echo "PASS: $1"; PASS=$((PASS+1)); }
fail() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
assert_eq() { [ "$2" = "$3" ] && ok "$1" || fail "$1 (got=[$2] want=[$3])"; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT INT TERM

# ---------- dv-tune.sh ----------
DV="$TMP/dv"
mkdir -p "$DV/sys/module/amdolby_vision/parameters" "$DV/sys/class/amdolby_vision" "$DV/storage/.config/dune-settings"
printf '0\n'  > "$DV/sys/module/amdolby_vision/parameters/dolby_vision_ll_policy"
printf '2\n'  > "$DV/sys/module/amdolby_vision/parameters/dv_ll_output_mode"
printf '0\n'  > "$DV/sys/module/amdolby_vision/parameters/force_yuv_range"
printf '82\n' > "$DV/sys/module/amdolby_vision/parameters/dolby_vision_hdr10_policy"
printf '3079\n' > "$DV/sys/class/amdolby_vision/amdv_tmin_pq"

echo "=== dv-tune.sh ==="
sh -n "$SRC_DIR/dv-tune.sh" && ok "dv-tune.sh 语法" || fail "dv-tune.sh 语法"

PROBE=$(SYSROOT="$DV" sh "$SRC_DIR/dv-tune.sh" --probe)
echo "$PROBE" | grep -q "WRITE dolby_vision_ll_policy" && ok "probe 识别可写节点" || fail "probe 识别可写节点"
echo "$PROBE" | grep -q "READONLY amdv_tmin_pq" && ok "probe 识别只读元数据节点" || fail "probe 识别只读元数据节点"

SYSROOT="$DV" sh "$SRC_DIR/dv-tune.sh" --preset llldv-hdr --dry-run >/dev/null
assert_eq "dry-run 不写 ll_policy" "$(cat "$DV/sys/module/amdolby_vision/parameters/dolby_vision_ll_policy")" "0"
[ ! -e "$DV/storage/.config/dune-settings/dv-tune" ] && ok "dry-run 不写偏好" || fail "dry-run 不写偏好"

SYSROOT="$DV" sh "$SRC_DIR/dv-tune.sh" --preset llldv-hdr --apply >/dev/null
assert_eq "apply 写 ll_policy=1" "$(cat "$DV/sys/module/amdolby_vision/parameters/dolby_vision_ll_policy")" "1"
assert_eq "apply 写 ll_output=2" "$(cat "$DV/sys/module/amdolby_vision/parameters/dv_ll_output_mode")" "2"
assert_eq "apply 保存偏好" "$(cat "$DV/storage/.config/dune-settings/dv-tune")" "llldv-hdr"
assert_eq "current 读取偏好" "$(SYSROOT="$DV" sh "$SRC_DIR/dv-tune.sh" --current)" "llldv-hdr"

SYSROOT="$DV" sh "$SRC_DIR/dv-tune.sh" --preset range-full --apply >/dev/null
assert_eq "apply 写 colorspace full=0x11" "$(cat "$DV/sys/module/amdolby_vision/parameters/force_yuv_range")" "0x11"

SYSROOT="$DV" sh "$SRC_DIR/dv-tune.sh" --reset --apply >/dev/null
assert_eq "reset 恢复 ll_policy=0" "$(cat "$DV/sys/module/amdolby_vision/parameters/dolby_vision_ll_policy")" "0"
assert_eq "reset 恢复 hdr10_policy=0x52" "$(cat "$DV/sys/module/amdolby_vision/parameters/dolby_vision_hdr10_policy")" "0x52"

# 节点缺失 -> no-op 不崩溃
DV_EMPTY="$TMP/dv-empty"; mkdir -p "$DV_EMPTY"
SYSROOT="$DV_EMPTY" sh "$SRC_DIR/dv-tune.sh" --preset llldv-hdr --apply >/dev/null 2>&1 && ok "节点缺失时 no-op 不崩溃" || fail "节点缺失时 no-op 不崩溃"

# ---------- vs10-engine.sh ----------
VS="$TMP/vs"
mkdir -p "$VS/sys/class/amhdmitx/amhdmitx0" "$VS/sys/class/amdolby_vision" "$VS/sys/module/amdolby_vision/parameters"
printf 'HDR: SMPTE ST 2084: 1\n' > "$VS/sys/class/amhdmitx/amhdmitx0/hdr_cap"
printf 'DolbyVision\n' > "$VS/sys/class/amhdmitx/amhdmitx0/dv_cap"
printf '7\n' > "$VS/sys/class/amdolby_vision/support_info"
printf '5\n' > "$VS/sys/module/amdolby_vision/parameters/dolby_vision_mode"

echo "=== vs10-engine.sh ==="
sh -n "$SRC_DIR/vs10-engine.sh" && ok "vs10-engine.sh 语法" || fail "vs10-engine.sh 语法"

DEC=$(VS10_SYSROOT="$VS" sh "$SRC_DIR/vs10-engine.sh" --source hdr10plus --dry-run 2>/dev/null)
echo "$DEC" | grep -q "决策模式=5 " && ok "r22: HDR10+ 电视 + HDR10+ 源 -> BYPASS(5)" || fail "r22: HDR10+ 优先级 ($DEC)"
echo "$DEC" | grep -q "BYPASS(DV直通/SDR原生)" && ok "MODE 未被日志污染（mode_name 正确）" || fail "MODE 被污染 ($DEC)"

DEC_DV=$(VS10_SYSROOT="$VS" sh "$SRC_DIR/vs10-engine.sh" --source dv --dry-run 2>/dev/null)
echo "$DEC_DV" | grep -q "决策模式=5 " && ok "回归: DV 源 + DV 电视 -> BYPASS(5)" || fail "回归: DV 源"
DEC_HDR=$(VS10_SYSROOT="$VS" sh "$SRC_DIR/vs10-engine.sh" --source hdr10 --dry-run 2>/dev/null)
echo "$DEC_HDR" | grep -q "决策模式=5 " && ok "回归: HDR10 源 + PQ 电视 -> BYPASS(5)" || fail "回归: HDR10 源"

VS_NOPQ="$TMP/vs-nopq"; mkdir -p "$VS_NOPQ/sys/class/amhdmitx/amhdmitx0" "$VS_NOPQ/sys/class/amdolby_vision"
printf 'no HDR\n' > "$VS_NOPQ/sys/class/amhdmitx/amhdmitx0/hdr_cap"
printf "The Rx don't support DolbyVision\n" > "$VS_NOPQ/sys/class/amhdmitx/amhdmitx0/dv_cap"
DEC_SDR=$(VS10_SYSROOT="$VS_NOPQ" sh "$SRC_DIR/vs10-engine.sh" --source hdr10plus --dry-run 2>/dev/null)
echo "$DEC_SDR" | grep -q "决策模式=3 " && ok "回归: 无 PQ/DV 电视 -> SDR10(3)" || fail "回归: SDR 回退 ($DEC_SDR)"

# ---------- Python 语法 ----------
echo "=== default.py ==="
python3 -m py_compile "$SRC_DIR/default.py" 2>/dev/null && ok "default.py 语法" || fail "default.py 语法"

echo ""
echo "================================"
echo "RESULT: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
