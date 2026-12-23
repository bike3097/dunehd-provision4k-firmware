# SPDX-License-Identifier: GPL-2.0

PKG_NAME="kodi-addon-tinyppi"
PKG_VERSION="1cf129fa91c357a1926af96fd79f24de3608def4"
PKG_SHA256="aa8dc61da686f1f6da91f6ec00228c661ef31f541a9f3db783c50f57aa685196"
PKG_LICENSE="AGPL-3.0-or-later"
PKG_SITE="https://ghfast.top/https://github.com/CE-Repo/script.tinyppi"
PKG_URL="https://ghfast.top/https://github.com/CE-Repo/script.tinyppi/archive/${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain kodi-addon-sidedata"
PKG_LONGDESC="TinyPPI: player process information overlay (2.13.0, last Kodi 21 / NG 21.3 compatible release)."
PKG_TOOLCHAIN="manual"

makeinstall_target() {
  # R235: install into a wiped directory so files from an older TinyPPI build
  # (2.7.6 / fc325e7) can never remain in the target image or package tree.
  rm -rf "${INSTALL}/usr/share/kodi/addons/script.tinyppi"
  mkdir -p "${INSTALL}/usr/share/kodi/addons/script.tinyppi"
  cp -PR . "${INSTALL}/usr/share/kodi/addons/script.tinyppi/"
  find "${INSTALL}/usr/share/kodi/addons/script.tinyppi" -name '__pycache__' -type d -prune -exec rm -rf {} +
}
