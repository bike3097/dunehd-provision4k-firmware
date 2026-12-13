#!/bin/sh
# ============================================================
# Aurora 蓝光机 一键部署脚本 (在 CoreELEC 盒子上运行)
# 用法:
#   方式A (U盘):  把本脚本及 boot_assets/ extra/ 放到U盘
#                 sh /media/USB/deploy.sh /media/USB
#   方式B (SCP):  scp -r 整个 aurora-deploy/ 到 /storage/aurora-deploy/
#                 sh /storage/aurora-deploy/deploy.sh /storage/aurora-deploy
# 平台: CoreELEC 21.3-Omega (Amlogic-ne.aarch64 / Kodi 21)
#
# [R63] 原第 1、2 节（安装 skin.dunehd + 把 lookandfeel.skin 写成 skin.dunehd）
#   已删除。自研 skin.dunehd 于 R10 下线、R62 从仓库物理删除，镜像内只有
#   skin.estuary.modv2，且由 kodi-config 每次启动强制校正（见该脚本第 145 行注释）。
#   旧脚本留在新镜像上跑会把 guisettings 指向一个不存在的皮肤 ID -> Kodi
#   GetAddon(SKIN) 返回 false -> Terminating -> 反复重启进不了桌面。
#   皮肤不归本脚本管，需要换皮肤请走镜像构建，不要在设备上改。
# ============================================================

set -e
SRC="${1:-$(cd "$(dirname "$0")" && pwd)}"
LOG=/storage/.config/aurora-deploy.log
log() { echo "[$(date '+%F %T')] $*" | tee -a "$LOG"; }

log "========== Aurora 蓝光机部署开始 =========="
log "资源源目录: $SRC"

# ---------- 1. 安装开机画面 ----------
log "--- 1. 安装开机画面 ---"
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

# ---------- 2. 安装驱动模块（白名单：只装 extra/*.ko，跳过 _removed/）----------
log "--- 2. 安装驱动到 /storage/.config/extra/ ---"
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

# ---------- 3. 安装 autostart.sh ----------
log "--- 3. 安装 autostart.sh ---"
if [ -f "$SRC/scripts/autostart.sh" ]; then
    cp "$SRC/scripts/autostart.sh" /storage/.config/autostart.sh
    chmod +x /storage/.config/autostart.sh
    log "autostart.sh 已安装"
fi

# ---------- 4. 执行减肥 ----------
log "--- 4. 执行减肥脚本 ---"
if [ -f "$SRC/scripts/slim-coreelec.sh" ]; then
    sh "$SRC/scripts/slim-coreelec.sh" 2>&1 | tee -a "$LOG"
fi

# ---------- 5. 完成 ----------
log "========== 部署完成 =========="
log "请重启: reboot"
echo ""
echo "============================================"
echo " 部署完成！"
echo " 1. 执行 reboot 重启"
echo " 2. 皮肤由镜像内置（skin.estuary.modv2），无需在此设置"
echo " 3. 开机画面下次启动生效"
echo " 日志: $LOG"
echo "============================================"
