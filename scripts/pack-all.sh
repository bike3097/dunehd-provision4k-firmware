#!/bin/bash
# ============================================================
# Aurora Firmware — 一键打包
#
# 输入: 已构建的 kernel + dtb + .ko
# 输出:
#   out/flashable/          ← 刷机包 (USB 烧录 / 卡刷)
#   out/update.tar           ← OTA 升级包
#   out/aurora-boot.img     ← 单独 boot 镜像
#   out/aurora-vendor.img   ← 单独 vendor 分区
#   out/aurora-system.img   ← 单独 rootfs 分区
#
# 依赖: bash + coreutils + genext2fs (vendor.img) + mkbootimg (boot.img)
#   或直接用 dd 拼接 boot.img
# ============================================================

set -e
cd "$(dirname "$0")"

TOP="$(pwd)"
OUT="$TOP/out"
FW="$TOP/firmware"

# ── 颜色 ──
GRN='\033[0;32m'; RED='\033[0;31m'; YEL='\033[1;33m'; NC='\033[0m'
ok()  { echo -e "${GRN}[OK]${NC} $*"; }
err() { echo -e "${RED}[ERR]${NC} $*"; }
warn(){ echo -e "${YEL}[!]${NC}  $*"; }

# ── 版本号 ──
AURORA_VERSION="1.0.0"
BUILD_DATE="$(date +%Y%m%d)"

# ── 刷机包布局（原厂分区偏移） ──
# 这些值来自原厂 OTA payload 的 care_map
PART_BOOT_OFFSET=134217728
PART_DT_OFFSET=1610612736
PART_DTBO_OFFSET=1612775424
PART_VBMETA_OFFSET=1619202048
PART_VENDOR_OFFSET=1744830464
PART_SYSTEM_OFFSET=1812070400
PART_SIZE=4194304           # 4MB 对齐

# ══════════════════════════════════════════════════════════════
# 1. dt.img — 直接替换我们的 DTB
# ══════════════════════════════════════════════════════════════
pack_dtimg() {
    echo; echo "── dt.img ──"

    local DTB_SRC="$OUT/sc2_s905x4_tencent_aurora4pro.dtb"
    local DTB_FALLBACK="/workspace/dtb_out/sc2_s905x4_tencent_aurora4pro.dtb"

    if [ ! -f "$DTB_SRC" ]; then
        if [ -f "$DTB_FALLBACK" ]; then
            DTB_SRC="$DTB_FALLBACK"
            warn "用已存在的 DTB: $DTB_SRC"
        else
            err "未找到 DTB! 请先 ./build.sh dtb"
            return 1
        fi
    fi

    # dt.img = 纯 DTB 直接拷贝 (原厂无 header)
    dd if="$DTB_SRC" of="$OUT/aurora-dt.img" bs=4k conv=fsync status=none

    # 对齐到原厂大小 252KB (258048 B)
    local SRC_SIZE=$(stat -c%s "$OUT/aurora-dt.img")
    local TGT_SIZE=258048
    if [ "$SRC_SIZE" -lt "$TGT_SIZE" ]; then
        dd if=/dev/zero bs=1 count=$((TGT_SIZE - SRC_SIZE)) >> "$OUT/aurora-dt.img" 2>/dev/null
    fi

    ok "dt.img: $(ls -lh "$OUT/aurora-dt.img" | awk '{print $5}')"
}

# ══════════════════════════════════════════════════════════════
# 2. vendor.img — ext2 自制驱动分区
# ══════════════════════════════════════════════════════════════
pack_vendor() {
    echo; echo "── vendor.img (ext2) ──"

    local ROOT="$OUT/vendor_root"
    rm -rf "$ROOT" && mkdir -p "$ROOT/lib/modules" "$ROOT/lib/firmware"

    # ── 收集 .ko ──
    echo "   收集 .ko 文件..."

    # dovi.ko (最关键)
    cp "$TOP/kernel/vendors/dovi.ko" "$ROOT/lib/modules/" 2>/dev/null && \
        ok "  + dovi.ko" || warn "  - dovi.ko 缺失"

    # 从内核 .config 编译出的模块 (build.sh modules 已收集)
    if [ -d "$OUT/modules" ]; then
        for ko in "$OUT/modules/"*.ko; do
            [ -f "$ko" ] || continue
            local name=$(basename "$ko")
            # 跳过已复制
            [ "$name" = "dovi.ko" ] && continue
            cp "$ko" "$ROOT/lib/modules/"
        done
        ok "  + 内核模块: $(ls "$OUT/modules/"*.ko 2>/dev/null | wc -l) 个"
    fi

    # 从已放置关键驱动
    if [ -f "$FW/partitions/vendor.img" ]; then
        echo "   从已放置驱动..."
        debugfs -R 'cat /lib/modules/dhdpci.ko' "$FW/partitions/vendor.img" 2>/dev/null \
            | tail -c +29 > /tmp/dhdpci.ko 2>/dev/null && \
            cp /tmp/dhdpci.ko "$ROOT/lib/modules/dhdpci.ko" && ok "  + dhdpci.ko (WiFi)"

        debugfs -R 'cat /lib/modules/mali.ko' "$FW/partitions/vendor.img" 2>/dev/null \
            | tail -c +29 > /tmp/mali.ko 2>/dev/null && \
            cp /tmp/mali.ko "$ROOT/lib/modules/mali.ko" && ok "  + mali.ko (GPU)"

        debugfs -R 'cat /lib/modules/vpu.ko' "$FW/partitions/vendor.img" 2>/dev/null \
            | tail -c +29 > /tmp/vpu.ko 2>/dev/null && \
            cp /tmp/vpu.ko "$ROOT/lib/modules/vpu.ko" && ok "  + vpu.ko"

        debugfs -R 'cat /lib/modules/decoder_common.ko' "$FW/partitions/vendor.img" 2>/dev/null \
            | tail -c +29 > /tmp/decoder_common.ko 2>/dev/null && \
            cp /tmp/decoder_common.ko "$ROOT/lib/modules/" && ok "  + decoder_common.ko"

        debugfs -R 'cat /lib/modules/hdr10_tmo_alg.ko' "$FW/partitions/vendor.img" 2>/dev/null \
            | tail -c +29 > /tmp/hdr10.ko 2>/dev/null && \
            cp /tmp/hdr10.ko "$ROOT/lib/modules/" && ok "  + hdr10_tmo_alg.ko"
    fi

    # ── modules.dep (简单版) ──
    ( cd "$ROOT/lib/modules" && ls *.ko 2>/dev/null > modules.list )
    cat > "$ROOT/lib/modules/modules.dep" << 'DEP'
dovi.ko:
dhdpci.ko:
mali.ko:
vpu.ko:
decoder_common.ko:
hdr10_tmo_alg.ko:
DEP

    # ── 统计 ──
    local N_KO=$(find "$ROOT" -name '*.ko' | wc -l)
    echo "   总计: $N_KO 个 .ko"

    # ── 生成 ext2 ──
    local VENDOR_SIZE=$(( 64 * 1024 * 1024 ))  # 64MB (比原厂 87MB 小, 只放必要驱动)

    if command -v genext2fs &>/dev/null; then
        genext2fs -b $((VENDOR_SIZE / 1024)) -d "$ROOT" "$OUT/aurora-vendor.img" 2>/dev/null
    else
        # 回退: 用 dd + mke2fs
        dd if=/dev/zero of="$OUT/aurora-vendor.img" bs=1024 count=$((VENDOR_SIZE / 1024)) status=none
        mkfs.ext2 -F "$OUT/aurora-vendor.img" 2>/dev/null || \
            mkfs.ext4 -F "$OUT/aurora-vendor.img" 2>/dev/null
    fi

    if [ -f "$OUT/aurora-vendor.img" ]; then
        ok "vendor.img: $(du -h "$OUT/aurora-vendor.img" | cut -f1) (ext2, $N_KO ko)"
    fi

    rm -rf "$ROOT"
}

# ══════════════════════════════════════════════════════════════
# 3. system.img — rootfs (initramfs)
# ══════════════════════════════════════════════════════════════
pack_system() {
    echo; echo "── system.img (ext2 rootfs) ──"

    local ROOT="$OUT/system_root"
    rm -rf "$ROOT" && mkdir -p "$ROOT"/{bin,sbin,usr/{bin,sbin,share},etc,var,tmp,root,home,lib/modules}

    # init 脚本
    cp -r "$TOP/rootfs/init"* "$ROOT/" 2>/dev/null || true
    cp -r "$TOP/rootfs/etc" "$ROOT/" 2>/dev/null || true

    # busybox (如果系统有)
    if command -v busybox &>/dev/null; then
        cp "$(which busybox)" "$ROOT/bin/busybox"
        # 创建 symlink
        for app in sh ls cat mount umount ps kill echo mkdir rm cp mv; do
            ln -sf busybox "$ROOT/bin/$app"
        done
    fi

    # /init → 我们的 aurora-init
    cat > "$ROOT/init" << 'INIT'
#!/bin/sh
export PATH=/usr/bin:/usr/sbin:/bin:/sbin
echo ""
echo "=== Aurora Firmware boot ==="

mount -t proc proc /proc 2>/dev/null
mount -t sysfs sysfs /sys 2>/dev/null
mount -t devtmpfs devtmpfs /dev 2>/dev/null

# DoVi (CE-NG 4.9): dovi.ko 由引导层从 /storage/dovi.ko 自动加载（CE-NG 官方机制）。
# 本 init 不手动 insmod，避免重复加载/版本误配。
# 打包用的 dovi.ko(4.9.y, SC2, stb2.4) 位于 kernel/vendors/dovi.ko，见 NG_MIGRATION.md。
echo "[init] Dolby Vision (CE-NG: /storage/dovi.ko)"

# 网络
echo "[init] network"
insmod /lib/modules/dwmac-meson.ko 2>/dev/null
insmod /lib/modules/dhdpci.ko 2>/dev/null

# 媒体
echo "[init] media"
for k in amvdec_h265_v4l.ko amvdec_av1_v4l.ko amvdec_vp9_v4l.ko vpu.ko decoder_common.ko amvecm.ko; do
    insmod /lib/modules/$k 2>/dev/null
done

echo ""
echo "=== Aurora ready ==="
exec /bin/sh -i
INIT
    chmod +x "$ROOT/init"

    # 复制 .ko
    if [ -d "$OUT/modules" ]; then
        cp "$OUT/modules/"*.ko "$ROOT/lib/modules/" 2>/dev/null || true
    fi
    cp "$TOP/kernel/vendors/dovi.ko" "$ROOT/lib/modules/" 2>/dev/null || true

    # 大小
    local SYS_SIZE=$(( 32 * 1024 * 1024 ))  # 32MB initramfs

    if command -v genext2fs &>/dev/null; then
        genext2fs -b $((SYS_SIZE / 1024)) -d "$ROOT" "$OUT/aurora-system.img" 2>/dev/null
    else
        dd if=/dev/zero of="$OUT/aurora-system.img" bs=1024 count=$((SYS_SIZE / 1024)) status=none
        mkfs.ext2 -F "$OUT/aurora-system.img" 2>/dev/null || mkfs.ext4 -F "$OUT/aurora-system.img" 2>/dev/null
    fi

    if [ -f "$OUT/aurora-system.img" ]; then
        ok "system.img: $(du -h "$OUT/aurora-system.img" | cut -f1)"
    fi

    rm -rf "$ROOT"
}

# ══════════════════════════════════════════════════════════════
# 4. boot.img — kernel + rootfs
# ══════════════════════════════════════════════════════════════
pack_bootimg() {
    echo; echo "── boot.img ──"

    local KERNEL_IMAGE="$OUT/Image"
    local KERNEL_FALLBACK="$TOP/kernel/linux/arch/arm64/boot/Image"
    local RAMDISK="$OUT/aurora-system.img"

    if [ ! -f "$KERNEL_IMAGE" ]; then
        if [ -f "$KERNEL_FALLBACK" ]; then
            KERNEL_IMAGE="$KERNEL_FALLBACK"
            warn "用已存在的 kernel Image"
        else
            err "未找到 kernel Image! 请先 ./build.sh kernel"
            return 1
        fi
    fi

    # ── 方案 A: mkbootimg ──
    if command -v mkbootimg &>/dev/null; then
        mkbootimg \
            --kernel "$KERNEL_IMAGE" \
            --ramdisk "$RAMDISK" \
            --base 0x0 \
            --cmdline "console=ttyS0,115200 root=/dev/ram0" \
            -o "$OUT/aurora-boot.img" 2>/dev/null && \
            ok "boot.img (mkbootimg): $(ls -lh "$OUT/aurora-boot.img" | awk '{print $5}')" && return 0
    fi

    # ── 方案 B: 纯 dd 拼接 (Amlogic 原生风格) ──
    warn "mkbootimg 不可用, 用 dd 拼接 boot.img"

    # 对齐
    local KERNEL_SIZE=$(stat -c%s "$KERNEL_IMAGE")
    local RAMDISK_SIZE=$(stat -c%s "$RAMDISK")
    local ALIGN=$((4 * 1024))

    dd if="$KERNEL_IMAGE" of="$OUT/aurora-boot.img" bs=4k conv=sync status=none
    local PAD=$(( (ALIGN - (KERNEL_SIZE % ALIGN)) % ALIGN ))
    dd if=/dev/zero bs=1 count=$PAD >> "$OUT/aurora-boot.img" 2>/dev/null
    dd if="$RAMDISK" of="$OUT/aurora-boot.img" bs=4k conv=sync status=none oflag=append conv=notrunc

    ok "boot.img (dd): $(ls -lh "$OUT/aurora-boot.img" | awk '{print $5}')"
}

# ══════════════════════════════════════════════════════════════
# 5. flash_all.sh — 卡刷/USB 烧录脚本
# ══════════════════════════════════════════════════════════════
pack_flash_script() {
    echo; echo "── flash_all.sh + aml_sdc_burn.ini ──"

    local DST="$OUT/flashable"
    rm -rf "$DST" && mkdir -p "$DST"

    # 复制核心分区
    for f in boot dt vendor system; do
        local src="$OUT/aurora-${f}.img"
        [ -f "$src" ] && cp "$src" "$DST/${f}.img"
    done

    # 复制原厂不变分区
    for f in dtbo vbmeta vbmeta_system bootloader odm odm_ext; do
        if [ -f "$FW/partitions/${f}.img" ]; then
            cp "$FW/partitions/${f}.img" "$DST/"
        fi
    done

    # ── flash_all.sh ──
    cat > "$DST/flash_all.sh" << 'FLASHSCRIPT'
#!/bin/bash
# ============================================================
# Aurora Firmware — 一键刷机 (SD卡 / USB 烧录)
#
# 用法:
#   1. 把本目录整个拷到 FAT32 U 盘根目录
#   2. U 盘插盒子 USB
#   3. 盒子按住 reset 键上电 (或在 bootloader 里 update from usb)
#   4. 自动执行 flash_all.sh
#
#   或手动:
#     dd if=boot.img    of=/dev/block/boot   bs=4M
#     dd if=dt.img      of=/dev/block/dt     bs=256K
#     dd if=system.img  of=/dev/block/system bs=4M
#     dd if=vendor.img  of=/dev/block/vendor bs=4M
#     reboot
# ============================================================

set -e
echo ""
echo "=========================================="
echo "  Aurora Firmware — 刷机开始"
echo "=========================================="

# 自动检测分区设备
BLOCK=$(ls /dev/block/by-name/boot 2>/dev/null || ls /dev/block/*/boot 2>/dev/null || echo "")
if [ -z "$BLOCK" ]; then
    echo "自动检测失败, 尝试 /dev/mmcblk0pX..."
fi

do_flash() {
    local name=$1
    local file=$2
    local dev=$(find /dev -name "*$name*" -type b 2>/dev/null | head -1)

    if [ ! -f "$file" ]; then
        echo "  ⚠️ $file 不存在, 跳过"
        return
    fi
    if [ -z "$dev" ]; then
        echo "  ⚠️ 未找到 $name 分区, 跳过"
        return
    fi
    echo -n "  刷 $name ($file → $dev) ... "
    dd if="$file" of="$dev" bs=4k conv=fsync status=none 2>/dev/null \
        && echo "OK" || echo "FAIL (可能只读, 试试 su)"
}

do_flash boot       boot.img
do_flash dt         dt.img
do_flash system     system.img
do_flash vendor     vendor.img
do_flash vbmeta     vbmeta.img

echo ""
echo "=========================================="
echo "  ✅ 刷机完成 — 请 reboot"
echo "=========================================="
read -p "现在重启? [y/N] " ans
[ "$ans" = "y" ] && reboot
FLASHSCRIPT
    chmod +x "$DST/flash_all.sh"

    # ── aml_sdc_burn.ini (Amlogic USB Burning Tool 格式) ──
    cat > "$DST/aml_sdc_burn.ini" << INI
[Platform]
name=Amlogic-S905X4-Meson-SC2
[Environment]
; 以下偏移来自原厂 OTA payload care_map
; 如果你用 USB Burning Tool, 偏移按原厂分区表填

[bootloader]
partition_size=0x310000

[dtbo]
partition_size=0x200000

[vbmeta]
partition_size=0x2000

[vbmeta_system]
partition_size=0x1000

[boot]
partition_size=0x4000000

[dt]
partition_size=0x3F800

[odm]
partition_size=0x700000

[odm_ext]
partition_size=0x1000000

[vendor]
partition_size=0x5400000

[system]
partition_size=0x16000000
INI

    ok "flashable/: $DST"
    ls -lh "$DST/"
}

# ══════════════════════════════════════════════════════════════
# 6. update.tar — OTA 升级包
# ══════════════════════════════════════════════════════════════
pack_ota_tar() {
    echo; echo "── update.tar (OTA) ──"

    local DST="$OUT/ota_root"
    rm -rf "$DST" && mkdir -p "$DST/META-INF"

    # 复制所有需要的 img
    for f in boot dt vendor system; do
        local src="$OUT/aurora-${f}.img"
        [ -f "$src" ] && cp "$src" "$DST/${f}.img"
    done
    for f in dtbo vbmeta vbmeta_system bootloader odm odm_ext; do
        [ -f "$FW/partitions/${f}.img" ] && cp "$FW/partitions/${f}.img" "$DST/"
    done

    # ── VERSION ──
    cat > "$DST/VERSION" << EOF
Aurora Firmware v${AURORA_VERSION}
Build: ${BUILD_DATE}
Target: Tencent Aurora 4 Pro (A4111, S905X4-J)
Kernel: linux-amlogic 5.4.210
Media: media_modules-aml 5.4.210
DoVi: CE-NG loads dovi.ko(4.9.y) from /storage/dovi.ko
WiFi: BCM43752 PCIe (dhdpci)
Eth : Amlogic RGMII internal PHY
EOF

    # ── upgrade.sh (解压后运行) ──
    cat > "$DST/upgrade.sh" << 'UPGRADE'
#!/bin/bash
# Aurora Firmware — OTA 升级脚本
set -e
echo "=== Aurora OTA Upgrade ==="

for p in boot dt system vendor; do
    DEV=$(find /dev/block -name "*$p*" -type b 2>/dev/null | head -1)
    if [ -n "$DEV" ] && [ -f "$p.img" ]; then
        echo "  $p.img → $DEV"
        dd if="$p.img" of="$DEV" bs=4k conv=fsync status=none 2>/dev/null && \
            echo "  ✅ $p" || echo "  ⚠️ $p 刷写失败 (需要 root/解锁)"
    fi
done

echo ""
echo "✅ OTA 完成 — 重启生效"
echo "   reboot -f"
UPGRADE
    chmod +x "$DST/upgrade.sh"

    # ── manifest.xml (Amlogic OTA 格式) ──
    cat > "$DST/META-INF/manifest.xml" << XML
<?xml version="1.0" encoding="utf-8"?>
<manifest version="1.0">
  <device target="A4111" platform="sc2">
    <item name="boot"       file="boot.img"       sha256=$(sha256sum "$DST/boot.img"    2>/dev/null | awk '{print $1}')"/>
    <item name="dt"         file="dt.img"         sha256=$(sha256sum "$DST/dt.img"      2>/dev/null | awk '{print $1}')"/>
    <item name="system"     file="system.img"     sha256=$(sha256sum "$DST/system.img"  2>/dev/null | awk '{print $1}')"/>
    <item name="vendor"     file="vendor.img"     sha256=$(sha256sum "$DST/vendor.img"  2>/dev/null | awk '{print $1}')"/>
    <item name="dtbo"       file="dtbo.img"       sha256=$(sha256sum "$DST/dtbo.img"    2>/dev/null | awk '{print $1}')"/>
    <item name="vbmeta"     file="vbmeta.img"     sha256=$(sha256sum "$DST/vbmeta.img"  2>/dev/null | awk '{print $1}')"/>
    <item name="vbmeta_system" file="vbmeta_system.img" sha256=$(sha256sum "$DST/vbmeta_system.img" 2>/dev/null | awk '{print $1}')"/>
    <item name="odm"        file="odm.img"        sha256=$(sha256sum "$DST/odm.img"     2>/dev/null | awk '{print $1}')"/>
    <item name="odm_ext"    file="odm_ext.img"    sha256=$(sha256sum "$DST/odm_ext.img" 2>/dev/null | awk '{print $1}')"/>
  </device>
</manifest>
XML

    # ── 打包 tar ──
    local TAR_NAME="aurora-fw-v${AURORA_VERSION}-${BUILD_DATE}.tar"
    cd "$DST"
    tar -cf "$OUT/$TAR_NAME" .
    cd "$TOP"

    # 算 sha256
    sha256sum "$OUT/$TAR_NAME" > "$OUT/${TAR_NAME}.sha256"

    ok "OTA tar: $OUT/$TAR_NAME ($(du -h "$OUT/$TAR_NAME" | cut -f1))"
    ok "sha256: $(cat "$OUT/${TAR_NAME}.sha256")"
}

# ══════════════════════════════════════════════════════════════
# 主入口
# ══════════════════════════════════════════════════════════════
main() {
    mkdir -p "$OUT"

    echo "=========================================="
    echo "  Aurora Firmware — 打包"
    echo "  version: v${AURORA_VERSION}  date: ${BUILD_DATE}"
    echo "=========================================="

    pack_dtimg
    pack_vendor
    pack_system
    pack_bootimg
    pack_flash_script
    pack_ota_tar

    echo ""
    echo "=========================================="
    echo "  ✅ 全部完成"
    echo "=========================================="
    echo ""
    echo "📂 out/"
    ls -lh "$OUT/" | grep -vE 'flashable|ota_root|vendor_root|system_root'
    echo ""
    echo "📂 out/flashable/ (刷机包)"
    ls -lh "$OUT/flashable/"
    echo ""
    echo "📦 刷机方式:"
    echo "  1. USB 烧录: flashable/ 拷 FAT32 U 盘, 盒子按住 reset 上电"
    echo "  2. SD 卡:    同 flash_all.sh"
    echo "  3. OTA:      解压 update.tar 运行 upgrade.sh"
}

main "$@"
