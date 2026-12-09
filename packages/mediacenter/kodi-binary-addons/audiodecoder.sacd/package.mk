# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2020-present Team LibreELEC (https://libreelec.tv)

PKG_NAME="audiodecoder.sacd"
PKG_VERSION="21.0.1-Omega"
PKG_SHA256="a57863b9d37b41c087e2f71d2cf2675d7cd5d9920f5ad20f20092565be6df36f"
PKG_REV="1"
PKG_ARCH="any"
PKG_LICENSE="GPL"
PKG_SITE="https://ghfast.top/https://github.com/xbmc/audiodecoder.sacd"
PKG_URL="https://ghfast.top/https://github.com/xbmc/audiodecoder.sacd/archive/${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain kodi-platform wavpack"
PKG_SECTION=""
PKG_SHORTDESC="audiodecoder.sacd"
PKG_LONGDESC="audiodecoder.sacd"

PKG_IS_ADDON="yes"
PKG_ADDON_TYPE="kodi.audiodecoder"

# [R33] 预装进镜像：SACD ISO 解码插件（WavPack DSD/DST 静态链接，aarch64 试编通过）
# 与 inputstream.adaptive 同款机制，让插件开箱即用，无需在线仓库安装。
addon() {
  install_binary_addon ${PKG_ADDON_ID}
}
