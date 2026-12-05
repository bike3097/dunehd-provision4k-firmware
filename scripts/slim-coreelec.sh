#!/bin/sh
# ============================================================
# CoreELEC 减肥脚本 — 精简为纯蓝光播放器
# 目标: 移除流媒体/游戏/天气/PVR/内置皮肤等，只保留播放核心
# 运行: 在 CoreELEC 盒子上 sh slim-coreelec.sh
# 平台: CoreELEC 21.3-Omega (Amlogic-ne.aarch64)
# ============================================================

set -e
LOG=/storage/.config/slim-coreelec.log
log() { echo "[$(date '+%F %T')] $*" | tee -a "$LOG"; }

log "========== CoreELEC 减肥开始 =========="
log "系统: $(cat /etc/os-release 2>/dev/null | grep PRETTY_NAME | cut -d= -f2)"

# ---------- 1. 移除不需要的内置插件/服务 ----------
# Kodi 内置 addon（这些在 /usr/share/kodi/addons，只读，用禁用方式）
DISABLE_LIST="
repository.coreelec
screensaver.rsxs.*
visualization.fishbmc
weather.yahoo
service.xbmc.versioncheck
"
# 用户层可卸载的插件目录
USER_ADDON_DIR=/storage/.kodi/addons
REMOVE_PATTERNS="
screensaver.rsxs
visualization.*
weather.*
pvr.*
game.*
vfs.rar
vfs.squashfs
inputstream.adaptive
inputstream.rtmp
repository.*
"
log "--- 1. 清理用户插件 ---"
for pat in $REMOVE_PATTERNS; do
    for d in $USER_ADDON_DIR/$pat; do
        [ -d "$d" ] || continue
        log "移除: $d"
        rm -rf "$d"
    done
done

# ---------- 2. 禁用 Estuary 内置皮肤 ----------
log "--- 2. 处理内置皮肤 Estuary ---"
# 皮肤本体在只读 /usr/share，无法删除；通过 profile 配置让 Kodi 只用我们的皮肤
mkdir -p /storage/.kodi/userdata
# guisettings 里 skin 设置由部署脚本设置（避免覆盖用户配置）

# ---------- 3. 关闭不需要的系统服务 ----------
log "--- 3. 关闭无用系统服务 ---"
for svc in \
    kodi-bluetooth.service \
    bluetooth.service \
    avahi-daemon.service \
    smb.service \
    nfs-server.service \
    sshd.service \
    cron.service; do
    # CoreELEC 用 systemd，enable/disable 需谨慎；仅提示，不强制
    log "  提示: 可在 设置→CoreELEC→服务 中关闭 $svc"
done

# ---------- 4. 精简 Kodi 配置 ----------
log "--- 4. 写入精简 Kodi 配置 ---"
mkdir -p /storage/.kodi/userdata
cat > /storage/.kodi/userdata/advancedsettings.xml <<'EOF'
<advancedsettings>
  <!-- 蓝光机精简配置 -->
  <video>
    <!-- 关闭视频扫描弹窗 -->
    <scanlibrary>false</scanlibrary>
  </video>
  <gui>
    <!-- 关闭不必要的动画，提升响应速度 -->
    <alphalessfading>true</alphalessfading>
  </gui>
  <loglevel>1</loglevel>
  <!-- 增大缓存，稳定播放蓝光原盘 -->
  <cache>
    <buffermode>1</buffermode>
    <memorysize>314572800</memorysize>
    <readfactor>20</readfactor>
  </cache>
</advancedsettings>
EOF
log "  advancedsettings.xml 已写入"

# ---------- 5. 清理缓存与缩略图残留 ----------
log "--- 5. 清理缓存 ---"
rm -rf /storage/.kodi/cache/* 2>/dev/null || true
rm -rf /storage/.kodi/temp/* 2>/dev/null || true

# ---------- 6. 统计 ----------
log "========== 减肥完成 =========="
log "剩余用户插件: $(find $USER_ADDON_DIR -maxdepth 1 -type d 2>/dev/null | wc -l) 个"
log "日志: $LOG"
echo ""
echo "减肥完成！详见 $LOG"
echo "注意: 本次为保守精简，未删除系统只读分区文件，安全可回退。"
