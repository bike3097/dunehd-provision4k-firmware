# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro] BluRay 蓝光皮肤 — OPPO/索尼旗舰蓝光机风格，全简体中文
# 遵循 CoreELEC 真实皮肤机制：mediacenter virtual 包经 SKIN_DEFAULT/SKINS 拉入 kodi-theme-bluray。
# 皮肤 addon id = skin.bluray（见 files/addon.xml），theme 包名 = kodi-theme-bluray。
# 自带中文字体(fzltdhk.ttf)与双语语言包，零外部 addon 依赖。源码随项目本地提供(PKG_URL="")。
# 设备级 options: SKIN_DEFAULT="bluray"  SKINS="bluray"
PKG_NAME="kodi-theme-bluray"
PKG_VERSION="2.0.0~rc169"
PKG_LICENSE="GPL-2.0-or-later"
PKG_SITE="https://github.com/workbuddy/skin.bluray"
PKG_URL=""
PKG_DEPENDS_TARGET="toolchain kodi"
PKG_DEPENDS_UNPACK="kodi"
PKG_LONGDESC="BluRay skin - OPPO UDP-203 inspired 1080p UI for Kodi 21.3 with OPPO blue, classic black&gold, silver and red themes, full Simplified Chinese and self-contained fonts."
PKG_TOOLCHAIN="manual"

makeinstall_target() {
  DEST="${INSTALL}/usr/share/kodi/addons/skin.bluray"
  mkdir -p "${DEST}"
  cp -a ${PKG_DIR}/files/. "${DEST}/"
  find "${DEST}" -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true

  # R124：全屏遥控返回键覆盖（文件名 zz- 保证排在默认 remote.xml 之后）
  mkdir -p "${INSTALL}/usr/share/kodi/system/keymaps"
  cp -a "${PKG_DIR}/keymaps/zz-bluray-playback.xml" "${INSTALL}/usr/share/kodi/system/keymaps/"

  ADDON_MANIFEST=${INSTALL}/usr/share/kodi/system/addon-manifest.xml
  if [ -f "${ADDON_MANIFEST}" ]; then
    if ! grep -q 'skin.bluray' "${ADDON_MANIFEST}"; then
      xmlstarlet ed -L --subnode "/addons" -t elem -n "addon" -v "skin.bluray" "${ADDON_MANIFEST}" 2>/dev/null || :
    fi
  fi
}
