# SPDX-License-Identifier: GPL-2.0-or-later
# [R78] PPPoE 备用拨号用户态：pppd 2.4.9 + Roaring Penguin pppoe.so
# ---------------------------------------------------------------------------
# 内核 Amlogic-ng 已有 CONFIG_PPP=m / CONFIG_PPPOE=m / CONFIG_PPP_ASYNC=m，
# 缺的是用户态 pppd 与 pppoe 插件。本包只构建 pppd + pppoe.so + pppoe-discovery：
#   - 关闭 FILTER（libpcap，PPPoE 备用不需要）；
#   - 关闭 CHAPMS/MPPE/USE_EAPTLS（省 openssl 依赖；保留 PAP / CHAP-MD5）；
#   - 补丁把 pid/tdb/resolv 运行时路径放到 /run/ppp（/etc/ppp 可能只读）；
#   - 安装空 /etc/ppp/options，pppd 启动时强制读取该文件。
# 控制脚本见 dune-features/scripts/pppoe-ctl.sh，菜单入口见 dune-control。

PKG_NAME="ppp"
PKG_VERSION="2.4.9"
PKG_SHA256="f938b35eccde533ea800b15a7445b2f1137da7f88e32a16898d02dee8adc058d"
PKG_LICENSE="GPL-2.0-or-later"
PKG_SITE="https://ppp-project.github.io/"
PKG_URL="https://download.samba.org/pub/ppp/ppp-${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="PPP daemon with PPPoE plugin (optional broadband backup)"
PKG_TOOLCHAIN="manual"

configure_target() {
  cd "${PKG_BUILD}"
  # ppp-2.4.9's configure uses `,` as the sed delimiter for @CFLAGS@/@CC@:
  #   sed -e "s,@CFLAGS@,$CFLAGS,g" ...
  # CoreELEC aarch64 CFLAGS contain commas (e.g. -Wa,-mno-warn-deprecated),
  # which truncate the substitution and produce "unknown option to s".
  # Work around it by letting configure fill its defaults (no commas). The
  # generated Makefiles compose CFLAGS as:
  #   CFLAGS = $(COPTS) $(COMPILE_FLAGS) $(INCLUDE_DIRS) -DDESTDIR=...
  # so at make time we override only COPTS with the real cross CFLAGS. This
  # keeps COMPILE_FLAGS (-D...), INCLUDE_DIRS (-I../include, which provides
  # PPP_EAP in net/ppp_defs.h) and the `CFLAGS +=` lines intact — overriding
  # CFLAGS directly would drop all of them and break the build.
  ./configure \
    --prefix=/usr \
    --sysconfdir=/etc/ppp
}

make_target() {
  cd "${PKG_BUILD}"
  make -C pppd pppd CC="${CC}" COPTS="${CFLAGS}" LDFLAGS="${LDFLAGS}"
  make -C pppd/plugins/pppoe all CC="${CC}" COPTS="${CFLAGS}" LDFLAGS="${LDFLAGS}"
}

makeinstall_target() {
  mkdir -p "${INSTALL}/usr/sbin" \
           "${INSTALL}/usr/lib/pppd/${PKG_VERSION}" \
           "${INSTALL}/etc/ppp"

  install -m 755 "${PKG_BUILD}/pppd/pppd" "${INSTALL}/usr/sbin/pppd"
  install -m 755 "${PKG_BUILD}/pppd/plugins/pppoe/pppoe-discovery" \
    "${INSTALL}/usr/sbin/pppoe-discovery"
  install -m 755 "${PKG_BUILD}/pppd/plugins/pppoe/pppoe.so" \
    "${INSTALL}/usr/lib/pppd/${PKG_VERSION}/pppoe.so"
  ln -sf pppoe.so "${INSTALL}/usr/lib/pppd/${PKG_VERSION}/rp-pppoe.so"

  # pppd 启动时固定读取 _PATH_SYSOPTIONS=/etc/ppp/options，缺失会直接退出。
  : > "${INSTALL}/etc/ppp/options"
  chmod 644 "${INSTALL}/etc/ppp/options"
}
