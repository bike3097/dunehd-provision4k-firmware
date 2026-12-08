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

  # [R23 修复] Skin Shortcuts 主菜单 includes 断链回归。
  # R21 把该文件做成指向 /storage/.kodi/userdata/ 的符号链接（为了绕开只读 squashfs
  # 的 Errno30），但新刷机时 userdata 里没有目标文件 → 断链 → Kodi 加载皮肤时
  # <include file="script-skinshortcuts-includes.xml"> 报 "Failed to open file"，
  # 主菜单 shortcut 全部 invalid，"关于"等按钮没有 onclick → 点击无反应。
  #
  # R23 保留符号链接（写入仍需落到可写区），但在构建期生成一个完整有效的初始模板
  # 放到 /usr/share/kodi/config/script-skinshortcuts-includes.xml；kodi-config 在
  # Kodi 启动前若 userdata 目标不存在则复制过去，保证符号链接从第一帧起不断链。
  # 之后 script.skinshortcuts 在 Home onload 用真实数据覆盖它（写入经符号链接落到
  # 可写区），用户自定义主菜单也能持久保存。皮肤与插件代码都无需改动。
  rm -f "${DEST}/xml/script-skinshortcuts-includes.xml"
  ln -s /storage/.kodi/userdata/script-skinshortcuts-includes.xml \
        "${DEST}/xml/script-skinshortcuts-includes.xml"

  # 生成初始模板到 kodi config 目录（kodi-config 启动前复制到 userdata）
  mkdir -p ${INSTALL}/usr/share/kodi/config
  python3 ${PKG_DIR}/scripts/gen-skinshortcuts-bootstrap.py \
    ${PKG_DIR}/files/shortcuts/mainmenu.DATA.xml \
    ${INSTALL}/usr/share/kodi/config/script-skinshortcuts-includes.xml

  # 注册皮肤进 addon-manifest.xml（若机制存在）
  ADDON_MANIFEST=${INSTALL}/usr/share/kodi/system/addon-manifest.xml
  if [ -f "${ADDON_MANIFEST}" ]; then
    if ! grep -q 'skin.estuary.modv2' "${ADDON_MANIFEST}"; then
      xmlstarlet ed -L --subnode "/addons" -t elem -n "addon" -v "skin.estuary.modv2" "${ADDON_MANIFEST}" 2>/dev/null || :
    fi
  fi
}
