#!/bin/bash
# ============================================================
# Aurora Firmware — 自研构建主入口
#
# 用法: ./build.sh [kernel|modules|dtb|dtimg|bootimg|media|all]
#
# 依赖: aarch64-linux-gnu cross toolchain
#   首次运行: ./scripts/toolchain.sh 安装
# ============================================================

set -e
cd "$(dirname "$0")"

# ── 路径 ──────────────────────────────────────────────
export TOP="$(pwd)"
export KERNEL="$TOP/kernel/linux"
export MEDIA="$TOP/kernel/media_modules-aml"
export OUT="$TOP/out"
export DTS="$KERNEL/arch/arm64/boot/dts/amlogic/sc2_s905x4_tencent_aurora4pro.dts"

# ── 工具链 ─────────────────────────────────────────────
CROSS="${CROSS:-aarch64-linux-gnu-}"
export ARCH=arm64
export CROSS_COMPILE="$CROSS"

# 检查交叉编译器
if ! command -v "${CROSS}gcc" &>/dev/null; then
    echo "❌ 未找到 ${CROSS}gcc"
    echo "   请先运行: ./scripts/toolchain.sh"
    exit 1
fi
echo "✅ 交叉工具链: ${CROSS}gcc $(${CROSS}gcc --version | head -1)"

# ── 颜色 ──────────────────────────────────────────────
RED='\033[0;31m'; GRN='\033[0;32m'; YEL='\033[1;33m'; NC='\033[0m'
ok()  { echo -e "${GRN}[OK]${NC} $*"; }
err() { echo -e "${RED}[ERR]${NC} $*"; }
warn(){ echo -e "${YEL}[!]${NC}  $*"; }

# ── 函数 ──────────────────────────────────────────────

usage() {
    cat <<EOF
Aurora Firmware 构建
用法: $0 <target>

targets:
  kernel    — 编译内核 Image + dtbs (含我们的 DTS)
  modules   — 收集所有 .ko 到 out/modules/
  dtb       — 单独编译 + 验证 DTS (compile_dtb.sh)
  media     — 编译 media_modules-aml
  dtimg     — 打包 dt.img (multidtb)
  bootimg   — 打包 boot.img (kernel + initrd)
  rootfs    — 构建 initramfs rootfs.cpio.gz
  all       — 以上全部

不指定 target 默认 = kernel modules dtb
EOF
}

do_kernel() {
    echo; echo "══════════════════════════════════════"
    echo "  内核编译 (aurora4pro_defconfig)"
    echo "══════════════════════════════════════"

    cd "$KERNEL"

    # 用我们的 defconfig
    cp "$TOP/kernel/configs/aurora4pro_defconfig" arch/arm64/configs/aurora4pro_defconfig
    make aurora4pro_defconfig

    # 补 .config (yes to missing options)
    yes "" | make oldconfig 2>/dev/null || true

    # 编译 Image + dtbs + modules
    JOBS=$(nproc)
    echo "   make -j$JOBS Image dtbs modules"
    make -j$JOBS Image dtbs modules

    ok "内核编译完成"
    ls -lh arch/arm64/boot/Image* 2>/dev/null
    ls -lh arch/arm64/boot/dts/amlogic/sc2_s905x4_tencent_aurora4pro.dtb 2>/dev/null
}

do_dtb() {
    echo; echo "══════════════════════════════════════"
    echo "  DTS 独立验证 (compile_dtb.sh)"
    echo "══════════════════════════════════════"

    bash /workspace/compile_dtb.sh

    if [ -f /workspace/dtb_out/sc2_s905x4_tencent_aurora4pro.dtb ]; then
        cp /workspace/dtb_out/sc2_s905x4_tencent_aurora4pro.dtb "$OUT/"
        ok "DTB 已复制到 out/"
    fi
}

do_modules() {
    echo; echo "══════════════════════════════════════"
    echo "  收集 .ko 到 out/modules/"
    echo "══════════════════════════════════════"

    mkdir -p "$OUT/modules"

    # 内核自带模块
    cd "$KERNEL"
    make modules_install INSTALL_MOD_PATH="$OUT" 2>/dev/null || \
        find . -name '*.ko' -exec cp -v {} "$OUT/modules/" \; 2>/dev/null || \
        warn "内核 .ko 收集完成 (或无额外模块)"

    # 自研额外模块：dovi.ko + dhdpci.ko
    cp -v "$TOP/kernel/vendors/dovi.ko" "$OUT/modules/" 2>/dev/null || true

    echo "   从firmware额外 .ko..."
    debugfs -R 'cat /lib/modules/dhdpci.ko' "$TOP/firmware/partitions/vendor.img" 2>/dev/null \
        | tail -c +29 > /tmp/dhdpci_raw.ko 2>/dev/null && \
        cp -v /tmp/dhdpci_raw.ko "$OUT/modules/dhdpci.ko" || warn "dhdpci.ko 提取跳过"

    ok "modules/ 目录:"
    ls -lh "$OUT/modules/" 2>/dev/null
}

do_media() {
    echo; echo "══════════════════════════════════════"
    echo "  media_modules-aml 编译"
    echo "══════════════════════════════════════"

    cd "$MEDIA"
    make -j$(nproc) 2>&1 | tail -20 || true

    # 收集产物
    find . -name '*.ko' -exec cp -v {} "$OUT/modules/" \; 2>/dev/null || true
    ok "media_modules-aml done"
}

do_rootfs() {
    echo; echo "══════════════════════════════════════"
    echo "  构建 initramfs rootfs.cpio.gz"
    echo "══════════════════════════════════════"

    ROOT="$OUT/rootfs"
    rm -rf "$ROOT" && mkdir -p "$ROOT"

    # 最小 busybox rootfs
    cp -r "$TOP/rootfs/"* "$ROOT/"

    # 收集 .ko
    mkdir -p "$ROOT/lib/modules"
    cp "$OUT/modules/"*.ko "$ROOT/lib/modules/" 2>/dev/null || true

    # 确保 init 脚本可执行
    chmod +x "$ROOT/init.d/"* 2>/dev/null || true

    # bash-style init → 第一个脚本链接
    cat > "$ROOT/init" << 'INIT'
#!/bin/sh
# Aurora Init — 串行执行 init.d/* (按数字序)
export PATH=/usr/bin:/usr/sbin:/bin:/sbin:/usr/local/bin
export HOME=/root
export TERM=linux

echo "=========================================="
echo "  Aurora Firmware — init starting"
echo "=========================================="

# 挂载虚拟文件系统
mount -t proc proc /proc 2>/dev/null
mount -t sysfs sysfs /sys 2>/dev/null
mount -t devtmpfs devtmpfs /dev 2>/dev/null

# 模块依赖
echo 0 > /proc/sys/kernel/printk

# 执行 init.d 脚本 (数字序)
for s in /init.d/*.sh /init.d/[0-9]*; do
    [ -f "$s" ] || continue
    echo ""
    echo "--- $(basename $s) ---"
    bash "$s" 2>&1 | head -20 || true
done

echo ""
echo "=========================================="
echo "  Aurora ready — dropping to shell"
echo "=========================================="
exec /bin/sh -i
INIT
    chmod +x "$ROOT/init"

    # 打包 cpio.gz
    cd "$ROOT"
    find . -print0 | cpio --null -ov --format=newc 2>/dev/null | gzip -9 > "$OUT/rootfs.cpio.gz"

    if [ -f "$OUT/rootfs.cpio.gz" ]; then
        ok "rootfs.cpio.gz: $(du -h "$OUT/rootfs.cpio.gz" | cut -f1)"
    fi
}

do_dtimg() {
    echo; echo "══════════════════════════════════════"
    echo "  打包 dt.img (multidtb 格式)"
    echo "══════════════════════════════════════"
    warn "需要 aml_dtimg 工具 (Amlogic SDK) 或手工拼 multidtb"
    ok "DTB 已在 out/*.dtb, 用 dd + 原厂 dt.img header 合成"
}

do_bootimg() {
    echo; echo "══════════════════════════════════════"
    echo "  打包 boot.img (kernel + rootfs)"
    echo "══════════════════════════════════════"
    warn "需要 mkbootimg (Android 工具) 或从 kernel/linux 直接 make boot.img"
}

# ── 入口 ──────────────────────────────────────────────
mkdir -p "$OUT"

target="${1:-kernel}"
case "$target" in
    kernel)   do_kernel && do_modules && do_dtb ;;
    modules)  do_modules ;;
    dtb)      do_dtb ;;
    media)    do_media ;;
    dtimg)    do_dtimg ;;
    bootimg)  do_bootimg ;;
    rootfs)   do_rootfs ;;
    all)      do_kernel && do_modules && do_dtb && do_media && do_rootfs && do_dtimg && do_bootimg ;;
    *)        usage; exit 1 ;;
esac

echo ""
echo "══════════════════════════════════════"
echo "  ✅ 构建完成 → out/"
ls -lh "$OUT/" 2>/dev/null
echo "══════════════════════════════════════"
