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
  mkdir -p ${INSTALL}/usr/share/kodi/addons/plugin.video.filteredmovies
  cp -PR * ${INSTALL}/usr/share/kodi/addons/plugin.video.filteredmovies/
  # 只留运行期需要的东西：源码仓库里的 CI 配置与打包脚本不进镜像
  rm -rf ${INSTALL}/usr/share/kodi/addons/plugin.video.filteredmovies/.github
  rm -rf ${INSTALL}/usr/share/kodi/addons/plugin.video.filteredmovies/dev
  rm -f  ${INSTALL}/usr/share/kodi/addons/plugin.video.filteredmovies/CLAUDE.md
  find ${INSTALL}/usr/share/kodi/addons/plugin.video.filteredmovies -name '__pycache__' -type d -exec rm -rf {} +
}