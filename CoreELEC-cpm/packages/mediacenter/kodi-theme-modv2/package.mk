# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro] Estuary MOD V2 (Omega) 皮肤 — Kodi 21.3 官方兼容的成熟第三方皮肤
# 遵循 CoreELEC 真实皮肤机制：mediacenter virtual 包经 SKIN_DEFAULT/SKINS
# 拉入 kodi-theme-<name> 包，把皮肤装到 /usr/share/kodi/addons/<skin addon id>。
# 皮肤 addon id = skin.estuary.modv2（见 files/addon.xml），theme 包名 = kodi-theme-modv2。
# 源码随项目本地提供（PKG_URL=""），无需下载。
# 设备级 options: SKIN_DEFAULT="modv2"  SKINS="modv2"
PKG_NAME="kodi-theme-modv2"
PKG_VERSION="21.4+omega.10"
PKG_LICENSE="GPL-2.0-or-later"
PKG_SITE="https://github.com/b-jesch/skin.estuary.modv2"
PKG_URL=""
PKG_DEPENDS_TARGET="toolchain kodi"
PKG_DEPENDS_UNPACK="kodi"
PKG_LONGDESC="Estuary MOD V2 Omega skin for Kodi 21.3 (PPI/DV/HDR/VS10 status, ultrawide aspect support)"
PKG_TOOLCHAIN="manual"

makeinstall_target() {
  # Kodi 皮肤 addon id 是 skin.estuary.modv2（见 files/addon.xml）
  DEST="${INSTALL}/usr/share/kodi/addons/skin.estuary.modv2"
  mkdir -p "${DEST}"
  cp -a ${PKG_DIR}/files/. "${DEST}/"

  # 移除开发期缓存
  find "${DEST}" -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true

  # 注册皮肤进 addon-manifest.xml（若机制存在）
  ADDON_MANIFEST=${INSTALL}/usr/share/kodi/system/addon-manifest.xml
  if [ -f "${ADDON_MANIFEST}" ]; then
    if ! grep -q 'skin.estuary.modv2' "${ADDON_MANIFEST}"; then
      xmlstarlet ed -L --subnode "/addons" -t elem -n "addon" -v "skin.estuary.modv2" "${ADDON_MANIFEST}" 2>/dev/null || :
    fi
  fi
}
