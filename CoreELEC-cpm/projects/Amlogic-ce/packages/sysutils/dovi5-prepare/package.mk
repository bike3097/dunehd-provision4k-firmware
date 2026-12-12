# SPDX-License-Identifier: GPL-2.0-or-later

PKG_NAME="dovi5-prepare"
PKG_VERSION="0"
PKG_LICENSE="GPL"
PKG_SITE=""
PKG_URL=""
PKG_DEPENDS_TARGET="toolchain Python3"
PKG_SHORTDESC="Prepare a patched Dolby Vision dovi5.ko (built-in 4Pro blob + optional user override)"
PKG_LONGDESC="A genuine Amlogic DV blob extracted from the user's own Tencent Aurora 4 Pro firmware is bundled read-only at /usr/share/dovi5/dovi5-blob.ko. Each boot dovi5-prepare validates it (or an optional user-supplied dovi5.ko in /storage/.config, /flash or /storage, which takes priority) against the running kernel and the dv_compat_shim exports, then writes a patched copy to /storage/.dovi5/dovi5.ko, the only module the loader insmods. R12: bundled blob updated to the user-supplied genuine 5.15.170-android14 dovi5.ko (pre-patched to 4.9.269 vermagic / dv_compat_shim deps via dv5-patch-dovi.py). The user's file is never modified and /flash is never written; opt-out via ENABLE=no in /storage/.config/dovi5.conf."
PKG_TOOLCHAIN="manual"

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/lib/coreelec
    cp ${PKG_DIR}/scripts/dovi5-prepare      ${INSTALL}/usr/lib/coreelec/
    cp ${PKG_DIR}/scripts/dovi5-notify       ${INSTALL}/usr/lib/coreelec/
    cp ${PKG_DIR}/scripts/dv5-patch-dovi.py  ${INSTALL}/usr/lib/coreelec/
    cp ${PKG_DIR}/scripts/dovi5-apply        ${INSTALL}/usr/lib/coreelec/
    chmod 0755 ${INSTALL}/usr/lib/coreelec/dovi5-prepare
    chmod 0755 ${INSTALL}/usr/lib/coreelec/dovi5-notify
    chmod 0755 ${INSTALL}/usr/lib/coreelec/dv5-patch-dovi.py
    chmod 0755 ${INSTALL}/usr/lib/coreelec/dovi5-apply

  mkdir -p ${INSTALL}/usr/lib/systemd/system
    cp ${PKG_DIR}/system.d/dovi5-prepare.service ${INSTALL}/usr/lib/systemd/system/
    cp ${PKG_DIR}/system.d/dovi5-notify.service  ${INSTALL}/usr/lib/systemd/system/
    cp ${PKG_DIR}/system.d/dovi5-notify.timer    ${INSTALL}/usr/lib/systemd/system/
    cp ${PKG_DIR}/system.d/dovi5-apply.service   ${INSTALL}/usr/lib/systemd/system/
    cp ${PKG_DIR}/system.d/dovi5-apply.timer     ${INSTALL}/usr/lib/systemd/system/

  mkdir -p ${INSTALL}/etc
    cp ${PKG_DIR}/config/dovi5.conf ${INSTALL}/etc/

  mkdir -p ${INSTALL}/usr/config
    cp ${PKG_DIR}/config/dovi5.conf.sample ${INSTALL}/usr/config/

  # Built-in genuine DV blob (extracted from the user's own Tencent Aurora 4 Pro
  # firmware). Installed read-only as the last-resort source; any user-supplied
  # blob in /storage/.config, /flash or /storage still takes priority.
  mkdir -p ${INSTALL}/usr/share/dovi5
    cp ${PKG_DIR}/blob/dovi5-blob.ko ${INSTALL}/usr/share/dovi5/dovi5-blob.ko
    chmod 0644 ${INSTALL}/usr/share/dovi5/dovi5-blob.ko
}

post_install() {
  enable_service dovi5-prepare.service
  enable_service dovi5-notify.timer
  enable_service dovi5-apply.service
  enable_service dovi5-apply.timer
}
