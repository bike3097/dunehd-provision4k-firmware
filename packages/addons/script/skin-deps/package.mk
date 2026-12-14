# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro] Kodi 皮肤辅助依赖（本地内置，离线可用）
# 包含 4 个 Kodi 官方 addon：
#   script.skinshortcuts        —— 主菜单构建（原 modv2 强依赖）
#   script.module.unidecode     —— skinshortcuts 传递依赖（datafunctions.py import）
#   script.module.simpleeval    —— skinshortcuts 传递依赖（template.py import）
#   script.image.resource.select —— 图片资源选择
# [R93/beta30] 默认皮肤已换 bluray（零外部依赖）；这 4 个包作为备用随镜像保留，
# 当前 bluray 不加载它们，保留仅避免其他 addon/用户配置引用时缺失。
# 来源：Kodi Omega 官方 addon 仓库（清华镜像原样下载），随项目本地提供。
PKG_NAME="skin-deps"
PKG_VERSION="1.0"
PKG_ARCH="any"
PKG_LICENSE="GPL-2.0-or-later"
PKG_SITE="https://kodi.tv"
PKG_URL=""
PKG_DEPENDS_TARGET="toolchain kodi"
PKG_SECTION="script"
PKG_SHORTDESC="Bundled optional Kodi skin helper addons"
PKG_LONGDESC="Bundled Kodi addons kept for compatibility (skinshortcuts + unidecode + simpleeval + image.resource.select); not required by the default bluray skin."
PKG_TOOLCHAIN="manual"

makeinstall_target() {
  local DEST="${INSTALL}/usr/share/kodi/addons"
  mkdir -p "${DEST}"
  cp -a ${PKG_DIR}/files/. "${DEST}/"
  find "${DEST}" -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true
}
