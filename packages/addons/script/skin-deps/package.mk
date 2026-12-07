# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro] Estuary MOD V2 皮肤运行时依赖（本地内置，离线可用）
# 包含 4 个 Kodi 官方 addon：
#   script.skinshortcuts        —— modv2 主菜单构建（Home.xml onload 强依赖）
#   script.module.unidecode     —— skinshortcuts 传递依赖（datafunctions.py import）
#   script.module.simpleeval    —— skinshortcuts 传递依赖（template.py import）
#   script.image.resource.select —— modv2 addon.xml import
# 来源：Kodi Omega 官方 addon 仓库（清华镜像原样下载），随项目本地提供。
PKG_NAME="skin-deps"
PKG_VERSION="1.0"
PKG_ARCH="any"
PKG_LICENSE="GPL-2.0-or-later"
PKG_SITE="https://kodi.tv"
PKG_URL=""
PKG_DEPENDS_TARGET="toolchain kodi"
PKG_SECTION="script"
PKG_SHORTDESC="Bundled runtime dependencies for Estuary MOD V2 skin"
PKG_LONGDESC="Bundled Kodi addons required by skin.estuary.modv2 (skinshortcuts + unidecode + simpleeval + image.resource.select)."
PKG_TOOLCHAIN="manual"

makeinstall_target() {
  local DEST="${INSTALL}/usr/share/kodi/addons"
  mkdir -p "${DEST}"
  cp -a ${PKG_DIR}/files/. "${DEST}/"
  find "${DEST}" -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true
}
