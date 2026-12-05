# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro] DuneHD 蓝光机皮肤包 — 1:1 仿 Dune HD Pro Vision 4K
# 源码随项目本地提供（PKG_URL=""），编译进镜像 /usr/share/kodi/addons/skin.dunehd

PKG_NAME="skin.dunehd"
PKG_VERSION="1.0.0"
PKG_LICENSE="GPL-2.0-or-later"
PKG_SITE="https://gitee.com/ml1508511/blu-ray-player-system-backup"
PKG_URL=""
PKG_DEPENDS_TARGET="kodi"
PKG_DEPENDS_UNPACK="kodi"
PKG_LONGDESC="Dune HD Blu-ray player skin (1:1 replica using original Dune resources)"
PKG_TOOLCHAIN="manual"

# 本地源文件目录：PKG_DIR 是 CoreELEC 标准变量，指向本 package.mk 所在目录
# 皮肤素材放在同目录的 files/ 下（随源码树提供，PKG_URL="" 表示无需下载）
makeinstall_target() {
  mkdir -p ${INSTALL}/usr/share/kodi/addons/skin.dunehd
  cp -a ${PKG_DIR}/files/. ${INSTALL}/usr/share/kodi/addons/skin.dunehd/

  # 确保皮肤注册进 addon-manifest.xml（若机制存在）
  ADDON_MANIFEST=${INSTALL}/usr/share/kodi/system/addon-manifest.xml
  if [ -f "${ADDON_MANIFEST}" ]; then
    if ! grep -q 'skin.dunehd' "${ADDON_MANIFEST}"; then
      xmlstarlet ed -L --subnode "/addons" -t elem -n "addon" -v "skin.dunehd" "${ADDON_MANIFEST}" 2>/dev/null || :
    fi
  fi
}
