#!/bin/sh
# ============================================================
# Aurora 蓝光机 一键部署脚本 (在 CoreELEC 盒子上运行)
# 用法:
#   方式A (U盘):  把本脚本及 skin.dunehd/ boot_assets/ extra/ 放到U盘
#                 sh /media/USB/deploy.sh /media/USB
#   方式B (SCP):  scp -r 整个 aurora-deploy/ 到 /storage/aurora-deploy/
#                 sh /storage/aurora-deploy/deploy.sh /storage/aurora-deploy
# 平台: CoreELEC 21.3-Omega (Amlogic-ne.aarch64 / Kodi 21)
# ============================================================

set -e
SRC="${1:-$(cd "$(dirname "$0")" && pwd)}"
LOG=/storage/.config/aurora-deploy.log
log() { echo "[$(date '+%F %T')] $*" | tee -a "$LOG"; }

log "========== Aurora 蓝光机部署开始 =========="
log "资源源目录: $SRC"

# ---------- 1. 安装 DuneHD 皮肤 ----------
log "--- 1. 安装 DuneHD 皮肤 ---"
SKIN_DST=/storage/.kodi/addons/skin.dunehd
if [ -d "$SRC/skin.dunehd" ]; then
    rm -rf "$SKIN_DST"
    mkdir -p /storage/.kodi/addons
    cp -r "$SRC/skin.dunehd" "$SKIN_DST"
    log "皮肤已安装到 $SKIN_DST"
else
    log "未找到皮肤目录: $SRC/skin.dunehd"
fi

# ---------- 2. 设置皮肤为默认 ----------
log "--- 2. 设置默认皮肤 ---"
mkdir -p /storage/.kodi/userdata
python3 - <<'PY' 2>/dev/null || true
import xml.etree.ElementTree as ET
import os
p='/storage/.kodi/userdata/guisettings.xml'
try:
    tree=ET.parse(p); root=tree.getroot()
except Exception:
    root=ET.Element('settings')
# 找到或创建 skin 设置
skin=root.find(".//setting[@id='lookandfeel.skin']")
if skin is None:
    look=root.find('lookandfeel')
    if look is None:
        look=ET.SubElement(root,'lookandfeel')
    skin=ET.SubElement(look,'setting')
    skin.set('id','lookandfeel.skin')
# Kodi guisettings 用 value 属性存值（非 text），与设备级 config/guisettings.xml 一致
skin.set('value','skin.dunehd')
tree=ET.ElementTree(root)
tree.write(p,encoding='utf-8',xml_declaration=True)
print('guisettings.xml: skin.dunehd 已设置')
PY
log "默认皮肤设置完成 (若 Kodi 正在运行需重启生效)"

# ---------- 3. 安装开机画面 ----------
log "--- 3. 安装开机画面 ---"
mount -o remount,rw /flash 2>/dev/null || true
if [ -f "$SRC/boot_assets/oemsplash.png" ]; then
    cp "$SRC/boot_assets/oemsplash.png" /flash/oemsplash.png
    log "oemsplash.png 已安装"
fi
if [ -f "$SRC/boot_assets/boot-logo-1080.bmp.gz" ]; then
    cp "$SRC/boot_assets/boot-logo-1080.bmp.gz" /flash/user-boot-logo-1080.bmp.gz
    log "user-boot-logo-1080.bmp.gz 已安装 (下次启动生效)"
fi
mount -o remount,ro /flash 2>/dev/null || true

# ---------- 4. 安装驱动模块（白名单：只装 extra/*.ko，跳过 _removed/）----------
log "--- 4. 安装驱动到 /storage/.config/extra/ ---"
EXTRA=/storage/.config/extra
mkdir -p "$EXTRA"
if [ -d "$SRC/extra" ]; then
    # 白名单校验：若被禁驱动仍留在顶层则报错（它们应归档在 extra/_removed/）
    for banned in 8822cs amvenc_multi jpegenc encoder; do
        [ -f "$SRC/extra/$banned.ko" ] && \
            log "警告: $banned.ko 不应在白名单目录，请移至 extra/_removed/"
    done
    # 只复制顶层 *.ko / *.bin，_removed/ 子目录不会被匹配
    cp -v "$SRC/extra/"*.ko "$EXTRA/" 2>/dev/null | tee -a "$LOG" || true
    cp -v "$SRC/extra/"*.bin "$EXTRA/" 2>/dev/null | tee -a "$LOG" || true
    log "已安装 $(ls "$SRC/extra/"*.ko 2>/dev/null | wc -l) 个白名单驱动"
fi
# 如果 extra 目录为空，从 backup 里找（开发机场景）
if [ ! -f "$EXTRA/dovi.ko" ] && [ -d "$SRC/backup/extracted/dovi" ]; then
    cp "$SRC/backup/extracted/dovi/dovi.ko" "$EXTRA/"
    cp "$SRC/backup/extracted/dovi/dovi_fw.bin" "$EXTRA/"
    log "dovi.ko / dovi_fw.bin 已从 backup 安装"
fi

# ---------- 5. 安装 autostart.sh ----------
log "--- 5. 安装 autostart.sh ---"
if [ -f "$SRC/scripts/autostart.sh" ]; then
    cp "$SRC/scripts/autostart.sh" /storage/.config/autostart.sh
    chmod +x /storage/.config/autostart.sh
    log "autostart.sh 已安装"
fi

# ---------- 6. 执行减肥 ----------
log "--- 6. 执行减肥脚本 ---"
if [ -f "$SRC/scripts/slim-coreelec.sh" ]; then
    sh "$SRC/scripts/slim-coreelec.sh" 2>&1 | tee -a "$LOG"
fi

# ---------- 7. 完成 ----------
log "========== 部署完成 =========="
log "请重启: reboot"
echo ""
echo "============================================"
echo " 部署完成！"
echo " 1. 执行 reboot 重启"
echo " 2. 重启后 Kodi 将使用 DuneHD 皮肤"
echo " 3. 开机画面下次启动生效"
echo " 日志: $LOG"
echo "============================================"
