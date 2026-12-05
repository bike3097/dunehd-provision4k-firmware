# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro] Dune HD Pro Vision 4K 蓝光机皮肤 — kodi-theme 机制
# 遵循 CoreELEC 真实皮肤机制：mediacenter virtual 包经 SKIN_DEFAULT/SKINS
# 拉入 kodi-theme-<name> 包，把皮肤装到 /usr/share/kodi/addons/skin.dunehd。
# 源码随项目本地提供（PKG_URL=""），无需下载。
# 对应设备级 options: SKIN_DEFAULT="dunehd"  SKINS=""

PKG_NAME="kodi-theme-dunehd"
PKG_VERSION="1.1.0"
PKG_LICENSE="GPL-2.0-or-later"
PKG_SITE="https://gitee.com/ml1508511/blu-ray-player-system-backup"
PKG_URL=""
PKG_DEPENDS_TARGET="toolchain kodi"
PKG_DEPENDS_UNPACK="kodi"
PKG_LONGDESC="Dune HD Pro Vision 4K Blu-ray skin (1:1 replica, bilingual EN/ZH)"
PKG_TOOLCHAIN="manual"

makeinstall_target() {
  # Kodi 皮肤 addon id 是 skin.dunehd（见 files/addon.xml），theme 包名是 kodi-theme-dunehd
  mkdir -p ${INSTALL}/usr/share/kodi/addons/skin.dunehd
  cp -a ${PKG_DIR}/files/. ${INSTALL}/usr/share/kodi/addons/skin.dunehd/

  # 注册皮肤进 addon-manifest.xml（若机制存在）
  ADDON_MANIFEST=${INSTALL}/usr/share/kodi/system/addon-manifest.xml
  if [ -f "${ADDON_MANIFEST}" ]; then
    if ! grep -q 'skin.dunehd' "${ADDON_MANIFEST}"; then
      xmlstarlet ed -L --subnode "/addons" -t elem -n "addon" -v "skin.dunehd" "${ADDON_MANIFEST}" 2>/dev/null || :
    fi
  fi
}
