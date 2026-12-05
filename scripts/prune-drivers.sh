#!/bin/sh
# Phase E — 驱动源码物理移除（腾讯极光4 Pro 专用）
# 用法：
#   sh scripts/prune-drivers.sh --dry-run    # 预演，只打印将删除的目录
#   sh scripts/prune-drivers.sh --apply      # 备份后实际删除
#   sh scripts/prune-drivers.sh --restore    # 从备份恢复
#
# 安全设计：
#   1) 显式保留白名单 KEEP[] —— apply 前逐一核验存在，缺失即中止
#   2) 删除项用显式目录清单 DROP[] —— 不模糊匹配，路径写死
#   3) 删除前 cp -a 全量备份到 backup/driver-prune-backup/（含相对路径）
#   4) 保留 git 可回滚（CoreELEC-cpm 是 git 仓库）

set -u

# 定位项目根（脚本在 scripts/ 下）
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
SRC="$ROOT/CoreELEC-cpm"
BK="$ROOT/backup/driver-prune-backup"
MANIFEST="$BK/removed_manifest.txt"

# ---------- 保留白名单（4Pro 必需，apply 前必须全部存在）----------
KEEP="
projects/Amlogic-ce/packages/linux-drivers/gpu-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/media_modules-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/opentee_linuxdriver
projects/Amlogic-ce/packages/linux-firmware/brcmfmac_sdio-firmware-aml
packages/linux-firmware/misc-firmware
projects/Amlogic-ce/packages/linux-firmware/amlogic/rtkbt-firmware-aml
projects/Amlogic-ce/packages/linux-firmware/amlogic/bl301_xxxxxx
projects/Amlogic-ce/packages/linux-firmware/amlogic/bl301_221119
projects/Amlogic-ce/packages/linux-firmware/amlogic/bl301_091020
# 以下两个是构建链真实依赖（linux/package.mk 的 PKG_DEPENDS_UNPACK + misc-firmware 依赖），不可删
packages/linux-firmware/kernel-firmware
packages/linux-firmware/intel-ucode
"

# ---------- 删除清单（与 4Pro 无关的驱动源码，相对 SRC）----------
DROP="
packages/linux-drivers/RTL8192DU
packages/linux-drivers/RTL8812AU
packages/linux-drivers/bcm_sta
packages/linux-drivers/mali-bifrost
packages/linux-drivers/mali-midgard
packages/linux-drivers/mali-utgard
packages/linux-driver-addons/dvb
packages/addons/driver/imon-mce
packages/addons/driver/sundtek-mediatv
packages/addons/driver/hdhomerun
packages/addons/driver/steamcontroller
packages/addons/driver/sapphire
packages/linux-firmware/firmware-dragonboard
packages/linux-firmware/iwlwifi-firmware
packages/linux-firmware/brcmfmac_sdio-firmware-imx
packages/linux-firmware/brcmfmac_sdio-firmware-rpi
packages/linux-firmware/wlan-firmware
packages/linux-firmware/firmware-imx
packages/linux-firmware/rtl8723bs_bt
packages/linux-firmware/dvb-firmware
packages/linux/patches/rtlwifi
projects/Amlogic-ce/packages/linux-drivers/aic8800-sdio
projects/Amlogic-ce/packages/linux-drivers/openvfd-driver
projects/Amlogic-ce/packages/linux-drivers/RTL8192EU
projects/Amlogic-ce/packages/linux-drivers/RTL8192CU
projects/Amlogic-ce/packages/linux-drivers/RTL8188EU
projects/Amlogic-ce/packages/linux-drivers/RTL8851BU
projects/Amlogic-ce/packages/linux-drivers/RTL8192DU
projects/Amlogic-ce/packages/linux-drivers/RTL8821CU
projects/Amlogic-ce/packages/linux-drivers/smartchip
projects/Amlogic-ce/packages/linux-drivers/amlogic/qca6174-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/RTL8152-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/mt7668-wifi-bt
projects/Amlogic-ce/packages/linux-drivers/amlogic/qca9377-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/ap6xxx-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/ssv6xxx-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/RTL8852BS-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/RTL8822CS-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/RTL8822BU-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/RTL8822CU-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/RTL8821CS-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/uwe5631-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/RTL8189FS-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/RTL8723DS-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/RTL8822BS-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/w1-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/RTL8189ES-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/RTL8188FTV-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/RTL8723BS-aml
projects/Amlogic-ce/packages/linux-drivers/amlogic/wifi_dummy-aml
projects/Amlogic-ce/packages/linux-firmware/wlan-firmware
projects/Amlogic-ce/packages/linux-firmware/amlogic/qca-firmware-aml
"

MODE=${1:---dry-run}

# 冲突检测：DROP 不得包含任何 KEEP 前缀（含父子关系）
check_conflict() {
  echo "[检查] KEEP 与 DROP 冲突检测..."
  for k in $KEEP; do
    for d in $DROP; do
      # [SC2081] [ ] 不支持 glob 匹配，父子路径冲突必须用 case 精确匹配
      case "$d" in
        "$k"|"$k"/*)
          echo "  ❌ 冲突：DROP[$d] 命中保留项 KEEP[$k]" >&2
          exit 1
          ;;
      esac
    done
  done
  echo "  ✅ 无冲突"
}

# 校验保留白名单全部存在
check_keep() {
  echo "[检查] 保留白名单完整性..."
  miss=0
  for k in $KEEP; do
    if [ -d "$SRC/$k" ]; then
      echo "  ✅ $k"
    else
      echo "  ❌ 缺失 $k" >&2
      miss=1
    fi
  done
  [ "$miss" -eq 0 ] || { echo "保留项缺失，中止（防止删错）" >&2; exit 1; }
}

do_dryrun() {
  echo "=== DRY-RUN：以下目录将被删除（不会实际删除）==="
  n=0; exist=0
  for d in $DROP; do
    n=$((n+1))
    if [ -d "$SRC/$d" ]; then
      sz=$(du -sh "$SRC/$d" 2>/dev/null | cut -f1)
      echo "  [删] $d  ($sz)"
      exist=$((exist+1))
    else
      echo "  [跳过-不存在] $d"
    fi
  done
  echo "=== 合计：清单 $n 项，实际存在 $exist 项 ==="
}

do_apply() {
  check_conflict
  check_keep
  echo "[备份] 创建 $BK ..."
  mkdir -p "$BK"
  : > "$MANIFEST"
  n=0
  for d in $DROP; do
    [ -d "$SRC/$d" ] || continue
    bkdir="$BK/$(dirname "$d")"
    mkdir -p "$bkdir"
    cp -a "$SRC/$d" "$BK/$d" || { echo "备份失败：$d" >&2; exit 1; }
    echo "$d" >> "$MANIFEST"
    # [SC2115] ${SRC:?} 防止 SRC 意外为空导致 rm -rf 根目录
    rm -rf "${SRC:?}/$d" || { echo "删除失败：$d" >&2; exit 1; }
    echo "  [已删+已备份] $d"
    n=$((n+1))
  done
  echo "=== 实际删除 $n 个驱动源码目录 ==="
  echo "=== 备份清单：$MANIFEST ==="
  echo "[校验] 保留项复查..."
  for k in $KEEP; do
    [ -d "$SRC/$k" ] && echo "  ✅ $k" || { echo "  ❌ 保留项丢失：$k" >&2; exit 1; }
  done
}

do_restore() {
  [ -f "$MANIFEST" ] || { echo "无备份清单：$MANIFEST" >&2; exit 1; }
  echo "[恢复] 从 $BK 恢复..."
  n=0
  while IFS= read -r d; do
    [ -z "$d" ] && continue
    [ -d "$BK/$d" ] || { echo "  [跳过-备份缺失] $d"; continue; }
    mkdir -p "$SRC/$(dirname "$d")"
    cp -a "$BK/$d" "$SRC/$d"
    echo "  [已恢复] $d"
    n=$((n+1))
  done < "$MANIFEST"
  echo "=== 恢复 $n 个目录 ==="
}

case "$MODE" in
  --dry-run) do_dryrun ;;
  --apply)   do_apply ;;
  --restore) do_restore ;;
  -h|--help) echo "用法: $0 [--dry-run|--apply|--restore]";;
  *) echo "未知参数：$MODE（用 --dry-run/--apply/--restore）" >&2; exit 1;;
esac
