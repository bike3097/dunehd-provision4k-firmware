#!/bin/sh
# device_guard.sh 单元测试（不依赖真机，用临时 allowlist + 可控字段）
# 用法: sh tests/test_device_guard.sh

GUARD="$(cd "$(dirname "$0")/.." && pwd)/files/device_guard.sh"
TMP=$(mktemp -d)
PASS=0
FAIL=0

ok()   { echo "  ✅ $1"; PASS=$((PASS+1)); }
bad()  { echo "  ❌ $1"; FAIL=$((FAIL+1)); }

# 构造一个 mock 的 json_get：通过环境变量覆盖 read_safe 来注入"硬件值"
# 由于 device_guard.sh 直接读 sysfs，这里用一个包装：临时改写脚本里的读取路径不可行，
# 故采用"allowlist 全 UNREADABLE（开发态放行）"+"allowlist 字段与本机真实值比对"两类测试。

echo "=== 测试 1: allowlist 不存在 → 开发态放行 (exit 0) ==="
sh "$GUARD" "$TMP/nonexistent.json" >/dev/null 2>&1
[ $? -eq 0 ] && ok "allowlist 缺失放行" || bad "allowlist 缺失应放行"

echo "=== 测试 2: allowlist 全 UNREADABLE → 跳过所有校验，放行 (exit 0) ==="
cat > "$TMP/skip.json" <<EOF
{"schema_version":"1.0","binding_scope":"model","model_scope":{
"emmc_manfid":"UNREADABLE","emmc_name":"UNREADABLE",
"pcie_bcm_vid_did":"UNREADABLE","eth_internal_phy":"UNREADABLE"}}
EOF
sh "$GUARD" "$TMP/skip.json" >/dev/null 2>&1
[ $? -eq 0 ] && ok "未采集字段跳过" || bad "未采集字段应放行"

echo "=== 测试 3: allowlist manfid 故意写错 → 应阻断 (exit 1) ==="
cat > "$TMP/fail.json" <<EOF
{"schema_version":"1.0","binding_scope":"model","model_scope":{
"emmc_manfid":"DEADBEEF","emmc_name":"UNREADABLE",
"pcie_bcm_vid_did":"UNREADABLE","eth_internal_phy":"UNREADABLE"}}
EOF
# 仅当本机 manfid 可读且 != DEADBEEF 时才有意义；沙箱通常不可读 → 该项被跳过
sh "$GUARD" "$TMP/fail.json" >/dev/null 2>&1
RC=$?
MANFID=$(head -n1 /sys/block/mmcblk0/device/manfid 2>/dev/null)
if [ -r /sys/block/mmcblk0/device/manfid ]; then
  [ $RC -eq 1 ] && ok "错误 manfid 阻断" || bad "错误 manfid 应阻断 (got $RC)"
else
  echo "  ⏭️  本机无 eMMC manfid 节点，跳过（沙箱环境）"
fi

echo "=== 测试 2b: allowlist 全 TODO 占位（当前模板）→ 应放行，不误锁死目标机 ==="
cat > "$TMP/todo.json" <<EOF
{"schema_version":"1.0","binding_scope":"model","model_scope":{
"emmc_manfid":"TODO: 读取 /sys/block/mmcblk0/device/manfid",
"emmc_name":"TODO: 读取 /sys/block/mmcblk0/device/name",
"pcie_bcm_vid_did":"TODO: lspci -nn | grep -i 14e4",
"eth_internal_phy":"TODO: 原厂 DTB internal_phy"}}
EOF
sh "$GUARD" "$TMP/todo.json" >/dev/null 2>&1
[ $? -eq 0 ] && ok "全 TODO 占位放行（开发态不误锁死）" || bad "全 TODO 占位应放行，否则目标机被误锁"

echo "=== 测试 2c: 混合占位（一个真值+其余 TODO）→ TODO 字段跳过，真值字段仍校验 ==="
TMock2=$(mktemp -d)
sed "s|/sys/block/mmcblk0/device/manfid|$TMock2/manfid|" "$GUARD" > "$TMock2/guard_mock.sh"
echo "REALMANFID" > "$TMock2/manfid"
printf '{"binding_scope":"model","model_scope":{"emmc_manfid":"REALMANFID","emmc_name":"TODO: 待采集","pcie_bcm_vid_did":"TODO: 待采集"}}' > "$TMock2/mixed_ok.json"
printf '{"binding_scope":"model","model_scope":{"emmc_manfid":"WRONGID","emmc_name":"TODO: 待采集","pcie_bcm_vid_did":"TODO: 待采集"}}' > "$TMock2/mixed_bad.json"
sh "$TMock2/guard_mock.sh" "$TMock2/mixed_ok.json" >/dev/null 2>&1
[ $? -eq 0 ] && ok "混合占位:真值匹配→放行" || bad "混合占位真值匹配应放行"
sh "$TMock2/guard_mock.sh" "$TMock2/mixed_bad.json" >/dev/null 2>&1
[ $? -eq 1 ] && ok "混合占位:真值不匹配→仍阻断(不因占位而整体放行)" || bad "混合占位真值不匹配必须阻断"
rm -rf "$TMock2"

echo "=== 测试 3b: mock sysfs 验证失败阻断（防 return 被覆盖回归）==="
TMock=$(mktemp -d)
sed "s|/sys/block/mmcblk0/device/manfid|$TMock/manfid|" "$GUARD" > "$TMock/guard_mock.sh"
echo "REALMANFID" > "$TMock/manfid"
printf '{"binding_scope":"model","model_scope":{"emmc_manfid":"REALMANFID","emmc_name":"UNREADABLE","pcie_bcm_vid_did":"UNREADABLE"}}' > "$TMock/good.json"
printf '{"binding_scope":"model","model_scope":{"emmc_manfid":"WRONGID","emmc_name":"UNREADABLE","pcie_bcm_vid_did":"UNREADABLE"}}' > "$TMock/bad.json"
sh "$TMock/guard_mock.sh" "$TMock/good.json" >/dev/null 2>&1
[ $? -eq 0 ] && ok "mock 正确 manfid 放行" || bad "mock 正确 manfid 应放行"
sh "$TMock/guard_mock.sh" "$TMock/bad.json" >/dev/null 2>&1
[ $? -eq 1 ] && ok "mock 错误 manfid 阻断（失败未被覆盖）" || bad "mock 错误 manfid 应阻断"
rm -rf "$TMock"

echo "=== 测试 4: syntax 检查 ==="
sh -n "$GUARD" && ok "device_guard.sh 语法" || bad "device_guard.sh 语法错误"

echo "=== 测试 5: 采集脚本语法 ==="
sh -n "$(dirname "$GUARD")/../collect-fingerprint.sh" && ok "collect-fingerprint.sh 语法" || bad "采集脚本语法错误"

rm -rf "$TMP"
echo ""
echo "结果: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ] || exit 1
