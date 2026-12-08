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

  # [R21 修复] Skin Shortcuts 主菜单 includes 写入重定向到可写分区。
  # script.skinshortcuts 会把 script-skinshortcuts-includes.xml 写回皮肤目录，
  # 但 /usr/share/kodi/addons 是只读 squashfs → OSError [Errno 30]，主菜单构建失败
  # (日志: xmlfunctions.py:761 tree.write → Read-only file system)。
  # 方案：把该文件做成符号链接指向 /storage/.kodi/userdata/（可写，且 Kodi 启动必建）。
  # Python tree.write()/open() 与 Kodi <include file> 均跟随符号链接，
  # 因此写入自动落到可写区、读取仍按原相对路径，皮肤与插件代码都无需改动。
  rm -f "${DEST}/xml/script-skinshortcuts-includes.xml"
  ln -s /storage/.kodi/userdata/script-skinshortcuts-includes.xml \
        "${DEST}/xml/script-skinshortcuts-includes.xml"

  # 注册皮肤进 addon-manifest.xml（若机制存在）
  ADDON_MANIFEST=${INSTALL}/usr/share/kodi/system/addon-manifest.xml
  if [ -f "${ADDON_MANIFEST}" ]; then
    if ! grep -q 'skin.estuary.modv2' "${ADDON_MANIFEST}"; then
      xmlstarlet ed -L --subnode "/addons" -t elem -n "addon" -v "skin.estuary.modv2" "${ADDON_MANIFEST}" 2>/dev/null || :
    fi
  fi
}
