# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro] Dune 样式视频设置 addon（HDR/DV/VS10/自动帧率）
# 本地嵌入式 addon：无远程下载，从 source/ 复制到 ADDON_BUILD。
# 调用 scripts/vs10-engine.sh（一并打包）读写 VS10 sysfs 节点。

PKG_NAME="dune-settings"
PKG_VERSION="1.0.0"
PKG_REV="0"
PKG_ARCH="any"
PKG_LICENSE="GPL-2.0-or-later"
PKG_SECTION="script"
PKG_SHORTDESC="Dune HD style video settings (HDR/DV/VS10/frameterate)"
PKG_LONGDESC="Dune HD style video settings for Tencent Aurora 4Pro: HDR/Dolby Vision, SDR/HDR conversion (VS10 engine), auto framerate/resolution. Invokes vs10-engine.sh."
PKG_TOOLCHAIN="manual"

PKG_IS_ADDON="yes"
PKG_ADDON_NAME="Dune HD Video Settings"
PKG_ADDON_TYPE="xbmc.python.script"

addon() {
  mkdir -p ${ADDON_BUILD}/${PKG_ADDON_ID}

  # 复制 addon.xml（替换版本占位符，与 tvheadend43 一致）
  sed -e "s|@ADDON_VERSION@|${ADDON_VERSION}|g" \
      ${PKG_DIR}/addon.xml > ${ADDON_BUILD}/${PKG_ADDON_ID}/addon.xml

  # 复制 Python 入口 + 本地化资源 + VS10 引擎脚本
  cp -PR ${PKG_DIR}/source/. ${ADDON_BUILD}/${PKG_ADDON_ID}/
}
