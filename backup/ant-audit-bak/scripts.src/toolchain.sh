#!/bin/bash
# ============================================================
# Aurora Firmware — 安装 AArch64 交叉工具链
# 来源: Linaro GCC 7.5-2019.12 (稳定, 5.4 内核 OK)
# ============================================================

set -e

TOOLCHAIN_DIR="${HOME}/toolchain"
mkdir -p "$TOOLCHAIN_DIR"

URL="https://releases.linaro.org/components/toolchain/binaries/7.5-2019.12/aarch64-linux-gnu/gcc-linaro-7.5.0-2019.12-x86_64_aarch64-linux-gnu.tar.xz"
TAR="${TOOLCHAIN_DIR}/gcc-linaro.tar.xz"
EXTRACTED="${TOOLCHAIN_DIR}/gcc-linaro-7.5.0-2019.12-x86_64_aarch64-linux-gnu"

echo "=== Aurora: 安装交叉工具链 ==="

# 检查 apt 包 (最快路径)
if apt list --installed 2>/dev/null | grep -q gcc-aarch64-linux-gnu; then
    echo "✅ apt 已有 aarch64-linux-gnu"
    exit 0
fi

# 优先 apt 安装
if sudo apt-get install -y gcc-aarch64-linux-gnu g++-aarch64-linux-gnu binutils-aarch64-linux-gnu 2>/dev/null; then
    echo "✅ apt install 成功"
    exit 0
fi

# 回退: 手动下载
echo "⚠️  apt 安装失败, 下载 Linaro 工具链..."
if [ ! -d "$EXTRACTED" ]; then
    wget -q --show-progress -O "$TAR" "$URL"
    tar -xf "$TAR" -C "$TOOLCHAIN_DIR"
    rm "$TAR"
fi

# 加到 PATH
TOOLS="${EXTRACTED}/bin"
echo
echo "✅ 工具链: $TOOLS"
echo "   请加以下行到 ~/.bashrc:"
echo "   export PATH=\$PATH:$TOOLS"
echo
"${TOOLS}/aarch64-linux-gnu-gcc" --version | head -1
