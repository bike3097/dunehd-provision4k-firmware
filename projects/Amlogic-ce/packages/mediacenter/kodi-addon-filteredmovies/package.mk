# SPDX-License-Identifier: GPL-2.0

# Filtered Movies（forbxy）—— 电影剧集筛选 / 字幕音轨选择器 / VS10 切换 / 片头片尾跳过。
# 皮肤 skin.bluray 的字幕键、音轨行通过 RunScript(plugin.video.filteredmovies, ?mode=select_*) 调它，
# 未装时皮肤自动退回 Kodi 原生窗口（见 VideoOSD.xml 的 onclick_vis/onclick2_vis 互斥条件）。
# 纯 stdlib 实现，不依赖任何 script.module.*；要求 xbmc.python 3.0.0，本固件的 Kodi 21.3 满足。
PKG_NAME="kodi-addon-filteredmovies"
PKG_VERSION="e1f368afd1d55a0e9a9508497b9a0ccc90ce048d"
PKG_SHA256="d37a4f715873b111205b6d45c2540579e89979c88d13ecafa76a9bc56f99b04b"
PKG_LICENSE="GPL-2.0"
PKG_SITE="https://ghfast.top/https://github.com/forbxy/plugin.video.filteredmovies"
PKG_URL="https://ghfast.top/https://github.com/forbxy/plugin.video.filteredmovies/archive/${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain Python3"
PKG_LONGDESC="Filtered Movies: movie/TV filter page, subtitle & audio selector, VS10 switch, intro skip."
PKG_TOOLCHAIN="manual"

makeinstall_target() {
  # [R217] Kodi 启动前彻底清理被系统高版本覆盖的旧版插件源码/缓存残留（见脚本头注释）
  mkdir -p ${INSTALL}/usr/lib/coreelec
  cp ${PKG_DIR}/scripts/filteredmovies-stale-cleanup ${INSTALL}/usr/lib/coreelec/filteredmovies-stale-cleanup
  chmod 755 ${INSTALL}/usr/lib/coreelec/filteredmovies-stale-cleanup

  mkdir -p ${INSTALL}/usr/share/kodi/addons/plugin.video.filteredmovies
  cp -PR * ${INSTALL}/usr/share/kodi/addons/plugin.video.filteredmovies/
  # [R193/beta72] 上游 lib/common.py 把 ADDON_PATH 固定成 special://home/addons/<id>/，
  # 只适用于用户目录安装；本固件预装到 /usr/share/kodi/addons（special://xbmc/addons），
  # 导致筛选/字幕/音轨窗口按 home 路径找不到 XML（XML File for Window is missing）。
  # 改为向 Kodi 查询该 addon 实际加载路径（系统/用户目录均适用，保留尾斜杠）。
  FM_COMMON="${INSTALL}/usr/share/kodi/addons/plugin.video.filteredmovies/lib/common.py"
  sed -i 's|^ADDON_PATH = xbmcvfs.translatePath(f"special://home/addons/{ADDON_ID}/")$|ADDON_PATH = xbmcaddon.Addon(ADDON_ID).getAddonInfo("path").rstrip("/") + "/"|' "${FM_COMMON}"
  if ! grep -qF 'ADDON_PATH = xbmcaddon.Addon(ADDON_ID).getAddonInfo("path")' "${FM_COMMON}" \
     || grep -qF 'special://home/addons/{ADDON_ID}' "${FM_COMMON}"; then
    echo "ERROR: filteredmovies ADDON_PATH patch failed"
    exit 1
  fi
  # 只留运行期需要的东西：源码仓库里的 CI 配置与打包脚本不进镜像
  rm -rf ${INSTALL}/usr/share/kodi/addons/plugin.video.filteredmovies/.github
  rm -rf ${INSTALL}/usr/share/kodi/addons/plugin.video.filteredmovies/dev
  rm -f  ${INSTALL}/usr/share/kodi/addons/plugin.video.filteredmovies/CLAUDE.md
  find ${INSTALL}/usr/share/kodi/addons/plugin.video.filteredmovies -name '__pycache__' -type d -exec rm -rf {} +
}