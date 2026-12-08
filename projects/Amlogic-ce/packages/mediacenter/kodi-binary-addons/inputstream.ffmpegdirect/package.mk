# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2020-present Team LibreELEC (https://libreelec.tv)

PKG_NAME="inputstream.ffmpegdirect"
# [Aurora4Pro] 修正版本错配: 原 22.2.5-Piers 是 Kodi 22 版本, 与 Kodi 21.3 Omega 不兼容;
# 改对齐官方 Omega 仓库 21.3.8.1 (GitHub tag 21.3.8-Omega)
PKG_VERSION="21.3.8-Omega"
PKG_SHA256="0648c6bbb2143cec0c3f48ad476f2c213f20c809caaf5ac74c8ceb4e53635f4e"
PKG_REV="1"
PKG_ARCH="any"
PKG_LICENSE="GPL2+"
PKG_SITE="https://ghfast.top/https://github.com/xbmc/inputstream.ffmpegdirect"
PKG_URL="https://ghfast.top/https://github.com/xbmc/inputstream.ffmpegdirect/archive/${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain kodi-platform bzip2 ffmpeg gmp libpng libxml2 xz zlib zvbi"
PKG_SECTION=""
PKG_SHORTDESC="inputstream.ffmpegdirect"
PKG_LONGDESC="InputStream Client for streams that can be opened by FFmpeg's libavformat such as plain TS, HLS and DASH (without DRM) streams."

PKG_IS_ADDON="yes"
