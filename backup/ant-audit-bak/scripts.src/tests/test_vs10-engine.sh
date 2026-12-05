#!/bin/sh
# ============================================================
# vs10-engine.sh 单元测试（mock sysfs，不依赖真机）
# 用法: sh scripts/tests/test_vs10-engine.sh
# ============================================================

ENGINE="$(cd "$(dirname "$0")/.." && pwd)/vs10-engine.sh"
TMP=$(mktemp -d)
PASS=0; FAIL=0
ok()  { echo "  ✅ $1"; PASS=$((PASS+1)); }
bad() { echo "  ❌ $1"; FAIL=$((FAIL+1)); }

# 构造 mock：设置电视能力 + 捕获决策
# usage: mk_mock <dv_cap_content> <hdr_cap_content>
mk_mock() {
  D="$TMP/mock_$1"; mkdir -p "$D/sys/devices/virtual/amhdmitx/amhdmitx0" \
    "$D/sys/class/amhdmitx/amhdmitx0" "$D/sys/module/amdolby_vision/parameters"
  printf '%s\n' "$2" > "$D/sys/devices/virtual/amhdmitx/amhdmitx0/dv_cap"
  printf '%s\n' "$3" > "$D/sys/class/amhdmitx/amhdmitx0/hdr_cap"
  # 可写 mode 节点，供 --apply 测试
  : > "$D/sys/module/amdolby_vision/parameters/dolby_vision_mode"
  echo "$D"
}

# 取决策模式数字（从日志末行解析）
decide_mode() {
  VS10_SYSROOT="$1" sh "$ENGINE" --source "$2" --policy "$3" --dry-run 2>&1 \
    | grep "决策模式=" | sed -E 's/.*决策模式=([0-9]+).*/\1/' | head -n1
}

echo "=== 语法检查 ==="
sh -n "$ENGINE" && ok "vs10-engine.sh 语法" || bad "vs10-engine.sh 语法错误"

echo "=== 测试 1: DV 片源 + 电视支持 DV → BYPASS(5) 直通 ==="
D=$(mk_mock dv_support "DV_RGB_444_8BIT, YCbCr_422_12BIT" "SMPTE ST 2084: 1")
M=$(decide_mode "$D" dv auto)
[ "$M" = "5" ] && ok "DV+DV电视→BYPASS 直通" || bad "期望5(BYPASS) 实得[$M]"

echo "=== 测试 2: DV 片源 + 电视仅 HDR10 → HDR10(2) ==="
D=$(mk_mock hdr_only "The Rx don't support DolbyVision" "SMPTE ST 2084: 1")
M=$(decide_mode "$D" dv auto)
[ "$M" = "2" ] && ok "DV+HDR10电视→HDR10 转换" || bad "期望2(HDR10) 实得[$M]"

echo "=== 测试 3: DV 片源 + 电视仅 SDR → SDR10(3) ==="
D=$(mk_mock sdr_only "The Rx don't support DolbyVision" "")
M=$(decide_mode "$D" dv auto)
[ "$M" = "3" ] && ok "DV+SDR电视→SDR10 转换" || bad "期望3(SDR10) 实得[$M]"

echo "=== 测试 4: SDR 片源 + DV 电视 → BYPASS(5) 不升格 ==="
D=$(mk_mock dv_support2 "DV_RGB_444_8BIT" "SMPTE ST 2084: 1")
M=$(decide_mode "$D" sdr8 auto)
[ "$M" = "5" ] && ok "SDR→BYPASS 不做错误升格" || bad "期望5(BYPASS) 实得[$M]"

echo "=== 测试 5: HDR10 片源 + 仅 SDR 电视 → SDR10(3) ==="
D=$(mk_mock sdr_only2 "The Rx don't support DolbyVision" "")
M=$(decide_mode "$D" hdr10 auto)
[ "$M" = "3" ] && ok "HDR10+SDR电视→SDR10" || bad "期望3(SDR10) 实得[$M]"

echo "=== 测试 6: 强制策略 bypass 覆盖自动决策 ==="
D=$(mk_mock force_bypass "The Rx don't support DolbyVision" "")
M=$(decide_mode "$D" dv bypass)
[ "$M" = "5" ] && ok "强制 bypass 生效（覆盖 DV→SDR 自动）" || bad "期望5 实得[$M]"

echo "=== 测试 7: --apply 写节点 ==="
D=$(mk_mock apply_test "DV_RGB_444_8BIT" "SMPTE ST 2084: 1")
VS10_SYSROOT="$D" sh "$ENGINE" --source dv --policy auto --apply >/dev/null 2>&1
W=$(cat "$D/sys/module/amdolby_vision/parameters/dolby_vision_mode")
[ "$W" = "5" ] && ok "--apply 写入 dolby_vision_mode=5" || bad "期望写入5 实得[$W]"

echo "=== 测试 8: 节点缺失时 --apply 不崩溃（降级）==="
EMPTY="$TMP/empty"; mkdir -p "$EMPTY"
VS10_SYSROOT="$EMPTY" sh "$ENGINE" --source dv --apply >/dev/null 2>&1
RC=$?
[ $RC -eq 0 ] && ok "节点缺失仍 exit 0（降级不崩溃）" || bad "节点缺失应优雅降级 got $RC"

rm -rf "$TMP"
echo ""
echo "结果: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ] || exit 1
