#!/bin/sh
# ============================================================
# Aurora4Pro 设备指纹采集脚本（在目标机 A4111 上运行，一次性）
# 用法: sh collect-fingerprint.sh > fingerprint.json
# 输出: 符合 fingerprint.schema.json 的指纹 JSON
# 说明: 所有值来自实机读取，不做任何推测填充
# ============================================================

read_safe() {
  # 安全读取 sysfs 节点，缺失返回 "UNREADABLE"
  [ -r "$1" ] && head -n1 "$1" | tr -d '\0\r\n' || echo "UNREADABLE"
}

echo "{"
echo '  "schema_version": "1.0",'
echo '  "binding_scope": "model",'
echo "  \"collected_at\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\","
echo '  "model_scope": {'

# eMMC 厂商/型号（型号级核心）
EMMC_MANFID=$(read_safe /sys/block/mmcblk0/device/manfid)
EMMC_NAME=$(read_safe /sys/block/mmcblk0/device/name)
echo "    \"emmc_manfid\": \"${EMMC_MANFID}\","
echo "    \"emmc_name\": \"${EMMC_NAME}\","

# PCIe Broadcom WiFi VID:DID（型号级核心，其他盒子是 SDIO RTL）
PCIE_LINE=$(lspci -nn 2>/dev/null | grep -i '14e4' | head -n1)
PCIE_ID=$(echo "$PCIE_LINE" | grep -oE '[0-9a-fA-F]{4}:[0-9a-fA-F]{4}' | head -n1)
[ -z "$PCIE_ID" ] && PCIE_ID="UNREADABLE"
echo "    \"pcie_bcm_vid_did\": \"${PCIE_ID}\","

# 以太网内置 PHY（从 DTB 读，辅助）
INTERNAL_PHY=$(read_safe /proc/device-tree/ethernet@fdc00000/internal_phy 2>/dev/null)
[ "$INTERNAL_PHY" = "UNREADABLE" ] && INTERNAL_PHY="see-DTB-audit"
echo "    \"eth_internal_phy\": \"${INTERNAL_PHY}\","

# DTB model（辅助，可覆盖故不单独依赖）
DTB_MODEL=$(read_safe /proc/device-tree/model)
echo "    \"dtb_model\": \"${DTB_MODEL}\""
echo "  }"
echo "}"
