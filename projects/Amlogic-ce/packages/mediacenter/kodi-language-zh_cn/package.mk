# SPDX-License-Identifier: GPL-2.0-or-later

PKG_NAME="kodi-language-zh_cn"
PKG_VERSION="11.0.104"
PKG_SHA256="ccc385765b07bca7582c9158282fcd061241da58f169399b082a96703b5b2434"
PKG_LICENSE="GPL-2.0-or-later"
PKG_SITE="https://github.com/xbmc/repo-resources/tree/omega/resource.language.zh_cn"
PKG_URL="https://mirrors.kodi.tv/addons/omega/resource.language.zh_cn/resource.language.zh_cn-${PKG_VERSION}.zip"
PKG_SOURCE_DIR="resource.language.zh_cn"
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="Simplified Chinese language pack. The R10 build uses the local resource.language.zh_cn repository, based on Kodi Omega 11.0.104 with addon version 11.0.115."
PKG_TOOLCHAIN="manual"

makeinstall_target() {
  # [R26-i18n] 补齐 Kodi 21.3/CoreELEC 新增但官方语言包未翻译的核心设置字符串
  # （截图里显示英文的 DV/VS10/HDR/音频/字幕设置项）。幂等、可回滚：
  #   回滚只需删除本调用（zhcn-extra.json / patch-zhcn.py 保留不影响构建）。
  if [ -f "${PKG_BUILD}/resources/strings.po" ] && \
     [ -f "${PKG_DIR}/scripts/patch-zhcn.py" ] && \
     [ -f "${PKG_DIR}/scripts/zhcn-extra.json" ]; then
    python3 ${PKG_DIR}/scripts/patch-zhcn.py \
      ${PKG_BUILD}/resources/strings.po \
      ${PKG_DIR}/scripts/zhcn-extra.json || \
      echo "[R26-i18n][WARN] 补充翻译补丁失败，部分设置项仍显示英文" >&2
  fi
  mkdir -p ${INSTALL}/usr/share/kodi/addons/resource.language.zh_cn
  cp -PR ${PKG_BUILD}/addon.xml ${PKG_BUILD}/icon.png ${PKG_BUILD}/resources \
    ${INSTALL}/usr/share/kodi/addons/resource.language.zh_cn/
}
