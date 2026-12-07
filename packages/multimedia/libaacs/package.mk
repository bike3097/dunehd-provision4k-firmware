# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2009-2016 Stephan Raue (stephan@openelec.tv)

PKG_NAME="libaacs"
PKG_VERSION="0.12.0"
PKG_SHA256="1996673a9fc45ee4a364c66ffa84756629bf3923e52346c7358b71becb8e4419"
PKG_LICENSE="GPL"
PKG_SITE="http://www.videolan.org/developers/libaacs.html"
PKG_URL="https://download.videolan.org/pub/videolan/libaacs/${PKG_VERSION}/${PKG_NAME}-${PKG_VERSION}.tar.bz2"
PKG_DEPENDS_TARGET="toolchain libgcrypt"
PKG_LONGDESC="Open implementation of the AACS (Advanced Access Content System) specification."
PKG_TOOLCHAIN="autotools"

PKG_CONFIGURE_OPTS_TARGET="--disable-werror \
                           --disable-extra-warnings \
                           --disable-optimizations \
                           --with-libgcrypt-prefix=${SYSROOT_PREFIX}/usr \
                           --with-libgpg-error-prefix=${SYSROOT_PREFIX}/usr \
                           --with-gnu-ld"

post_configure_target() {
  libtool_remove_rpath libtool
}

post_makeinstall_target() {
  mkdir -p ${INSTALL}/usr/config/aacs

  # [Aurora4Pro] KEYDB 注入：cwd 为 ${PKG_BUILD} ($BUILD/build/libaacs-0.12.0)，
  # 真实密钥库应由用户放置在 $BUILD/build/KEYDB.cfg（即 ../KEYDB.cfg）。
  # 原上游写法静默复制 tarball 自带的官方示例（无任何有效密钥），
  # 导致镜像里"有文件但解不了盘"，这里改为显式校验，缺失即报错。
  local _keydb_src=""
  # 优先级：源码包内随 git 提交的真实密钥库 > 构建目录临时放置的密钥库。
  for _candidate in "${PKG_DIR}/KEYDB.cfg" "${PKG_DIR}/keydb.cfg" "../KEYDB.cfg" "../keydb.cfg"; do
    if [ -s "$_candidate" ]; then
      _keydb_src="$_candidate"
      break
    fi
  done

  if [ -z "$_keydb_src" ]; then
    echo "ERROR: libaacs KEYDB.cfg not found at \$BUILD/build/KEYDB.cfg" >&2
    echo "       Place a real keydb.cfg (e.g. from fvonline-db) there before building." >&2
    echo "       Refusing to ship the empty upstream example as a valid key database." >&2
    exit 1
  fi

  cp -P "$_keydb_src" ${INSTALL}/usr/config/aacs/KEYDB.cfg
  echo "libaacs: installed real KEYDB.cfg from $_keydb_src ($(wc -c < "$_keydb_src") bytes)"
}
