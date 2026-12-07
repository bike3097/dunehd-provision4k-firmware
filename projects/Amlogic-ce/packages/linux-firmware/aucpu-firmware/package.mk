# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro] AUC firmware for the Amlogic DVB audio CPU (AUCPU).
# The in-kernel CONFIG_AMLOGIC_AUCPU driver calls
#   request_firmware("aucpu_fw.bin") -> /lib/firmware/aucpu_fw.bin
# on every boot; without it the driver logs "aucpu_fw.bin load fail (-2)".
# This is a genuine firmware blob extracted read-only from the stock
# Tencent Aurora 4 Pro Android vendor.img (/vendor/firmware/aucpu_fw.bin),
# SHA256 73c7dfdcb62e728645147272bc9242e587caece82c9d1b84f1bfc3069fa3e33f.
PKG_NAME="aucpu-firmware"
PKG_VERSION="1.0"
PKG_LICENSE="Proprietary"
PKG_SITE=""
PKG_URL=""
PKG_DEPENDS_TARGET="toolchain"
PKG_SHORTDESC="Amlogic AUCPU firmware (aucpu_fw.bin) from Tencent Aurora 4 Pro"
PKG_LONGDESC="Genuine aucpu_fw.bin extracted from the user's own Tencent Aurora 4 Pro Android firmware. Required by the in-kernel AUCPU driver (CONFIG_AMLOGIC_AUCPU=y)."
PKG_TOOLCHAIN="manual"

makeinstall_target() {
  FW_DIR="${INSTALL}/usr/lib/kernel-overlays/base/lib/firmware"
  mkdir -p ${FW_DIR}
  cp ${PKG_DIR}/files/aucpu_fw.bin ${FW_DIR}/aucpu_fw.bin
  chmod 0644 ${FW_DIR}/aucpu_fw.bin
}
