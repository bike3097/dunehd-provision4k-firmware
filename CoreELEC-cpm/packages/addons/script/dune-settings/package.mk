# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro] Dune 样式视频设置 addon（HDR/DV/VS10/自动帧率）
# 本地嵌入式 addon：无远程下载，从 source/ 复制到 ADDON_BUILD。
# 调用 scripts/vs10-engine.sh（一并打包）读写 VS10 sysfs 节点。

PKG_NAME="dune-settings"
PKG_VERSION="1.0.0"
PKG_REV="0"
PKG_ARCH="any"
PKG_LICENSE="GPL-2.0-or-later"
PKG_SECTION="script"
PKG_SHORTDESC="Dune HD style video settings (HDR/DV/VS10/frameterate)"
PKG_LONGDESC="Dune HD style video settings for Tencent Aurora 4Pro: HDR/Dolby Vision, SDR/HDR conversion (VS10 engine), auto framerate/resolution. Invokes vs10-engine.sh."
PKG_TOOLCHAIN="manual"

PKG_IS_ADDON="yes"
PKG_ADDON_NAME="Dune HD Video Settings"
PKG_ADDON_TYPE="xbmc.python.script"

addon() {
  mkdir -p ${ADDON_BUILD}/${PKG_ADDON_ID}

  # 复制 addon.xml（替换版本占位符，与 tvheadend43 一致）
  sed -e "s|@ADDON_VERSION@|${ADDON_VERSION}|g" \
      ${PKG_DIR}/addon.xml > ${ADDON_BUILD}/${PKG_ADDON_ID}/addon.xml

  # 复制 Python 入口 + 本地化资源 + VS10 引擎脚本
  cp -PR ${PKG_DIR}/source/. ${ADDON_BUILD}/${PKG_ADDON_ID}/
}

# [Aurora4Pro] 该 addon 通过 ADDITIONAL_PACKAGES 走普通 INSTALL 流程（非 packadd），
# 因此必须提供 makeinstall_target() 才能进入 system 镜像；addon() 仅 packadd 时用。
makeinstall_target() {
  local DEST="${INSTALL}/usr/share/kodi/addons/script.dune-settings"
  mkdir -p "${DEST}"
  cp -PR "${PKG_DIR}/source/." "${DEST}/"
  # 移除开发期缓存，不进入镜像
  rm -rf "${DEST}/.ruff_cache" "${DEST}/.mypy_cache" "${DEST}/__pycache__"
  find "${DEST}" -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true
}

# [Aurora4Pro] 承接原厂 CoreELEC-settings 的备份恢复/恢复出厂系统服务（设置插件已物理删除）
post_makeinstall_target() {
  mkdir -p ${INSTALL}/usr/lib/coreelec
  cp ${PKG_DIR}/scripts/backup-restore ${PKG_DIR}/scripts/factory-reset ${INSTALL}/usr/lib/coreelec/
  # [Aurora4Pro] device-guard 系统服务：默认校验（软门禁），配合插件内的指纹/管理工具
  cp ${PKG_DIR}/source/device-guard.sh ${INSTALL}/usr/lib/coreelec/device-guard.sh
  cp ${PKG_DIR}/source/device-fingerprint.sh ${INSTALL}/usr/lib/coreelec/device-fingerprint.sh
  chmod 755 ${INSTALL}/usr/lib/coreelec/device-guard.sh ${INSTALL}/usr/lib/coreelec/device-fingerprint.sh
  mkdir -p ${INSTALL}/usr/lib/systemd/system
  cp ${PKG_DIR}/system.d/* ${INSTALL}/usr/lib/systemd/system/
}

post_install() {
  enable_service backup-restore.service
  enable_service factory-reset.service
  enable_service device-guard.service
}
