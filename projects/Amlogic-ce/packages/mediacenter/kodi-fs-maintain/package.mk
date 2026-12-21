# SPDX-License-Identifier: GPL-2.0-or-later

PKG_NAME="kodi-fs-maintain"
PKG_VERSION="0"
PKG_LICENSE="GPL"
PKG_SITE=""
PKG_URL=""
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="Post-update filesystem maintenance: vacuums the Kodi SQLite databases and defragments userdata before Kodi starts on the first boot of a new build, then attempts fstrim; keeps flash media healthy on installs without working discard"
PKG_TOOLCHAIN="manual"

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/bin
  cp ${PKG_DIR}/scripts/kodi-fs-maintain.sh ${INSTALL}/usr/bin/kodi-fs-maintain
  chmod +x ${INSTALL}/usr/bin/kodi-fs-maintain
}

post_install() {
  # [R195] v5.1 日志：kodi-fs-maintain-boot.service 17:44:54 报 203/EXEC
  #   （Main process exited, code=exited, status=203/EXEC），selftest WARN failed 单元。
  #   源码 makeinstall_target 已拷贝并 chmod +x，但 beta71 镜像真机仍失败，根因待
  #   WB 在镜像内核对；这里在最终安装阶段再显式拷贝/赋权一次做双重保障，配合 service
  #   改走 /bin/sh 显式解释执行，确保升级/增量构建都不会缺可执行脚本。
  mkdir -p "${INSTALL}/usr/bin"
  cp -f "${PKG_DIR}/scripts/kodi-fs-maintain.sh" "${INSTALL}/usr/bin/kodi-fs-maintain"
  chmod 0755 "${INSTALL}/usr/bin/kodi-fs-maintain"
  # [R41-FIX] 由 timer 异步触发 service（无 Wants/After 依赖环）。
  # 旧版 enable service（WantedBy=multi-user.target）+ After=kodi.service 会成环被 systemd 删除。
  enable_service kodi-fs-maintain-boot.timer
}
