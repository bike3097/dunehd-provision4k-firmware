# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2020-present Team LibreELEC (https://libreelec.tv)

PKG_NAME="audiodecoder.sacd"
PKG_VERSION="21.0.1-Omega"
PKG_SHA256="a57863b9d37b41c087e2f71d2cf2675d7cd5d9920f5ad20f20092565be6df36f"
PKG_REV="1"
PKG_ARCH="any"
PKG_LICENSE="GPL"
PKG_SITE="https://ghfast.top/https://github.com/xbmc/audiodecoder.sacd"
PKG_URL="https://ghfast.top/https://github.com/xbmc/audiodecoder.sacd/archive/${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain kodi-platform wavpack"
PKG_SECTION=""
PKG_SHORTDESC="audiodecoder.sacd"
PKG_LONGDESC="audiodecoder.sacd"

PKG_IS_ADDON="yes"
PKG_ADDON_TYPE="kodi.audiodecoder"

# [R33] 预装进镜像：SACD ISO 解码插件（WavPack DSD/DST 静态链接，aarch64 试编通过）
# 与 inputstream.adaptive 同款机制，让插件开箱即用，无需在线仓库安装。
#
# [R53/beta13][P0-01 FIX] audiodecoder.sacd 抢注 .iso 破坏蓝光原盘播放。
#   真机 beta12 kodi.log（11MB）铁证：打开 4K UHD BD ISO（#207 Top Gun）时，
#   CFileDirectoryFactory 询问所有声明支持 .iso 的 addon -> 本插件举手被 LoadDLL，
#   但它只解 SACD ISO、对蓝光 ISO 返回 unsupported -> Kodi 卸载后丢失"光盘镜像"身份，
#   回落通用播放器把 ISO 当 matroska 解 -> "EBML header parsing failed"，播放失败。
#   （源码包支持 .iso + .sacd 两种扩展；SACD 镜像也用 .iso，故与蓝光 ISO 天然冲突。）
#   修法：打包阶段只删除 addon.xml 里的 <extension name=".iso"> 声明，保留 .sacd。
#   效果：蓝光 .iso 不再被本插件抢注 -> 正常走 bluray/udf 链；SACD 文件（.sacd）
#   仍可播放，R33 的 SACD 能力不丢。仅改 $ADDON_BUILD 内的打包副本，
#   不动源码 tar，PKG_SHA256 保持不变；sed 范围删除幂等（无 .iso 节点时 grep 跳过）。
# 删除 SACD addon.xml 中的 .iso 声明（幂等）。$1=addon.xml 路径。
_sacd_drop_iso_ext() {
  local _x="$1"
  if [ -f "$_x" ] && grep -q 'extension name="\.iso"' "$_x" 2>/dev/null; then
    sed -i '/<extension name="\.iso">/,/<\/extension>/d' "$_x"
  fi
}

# [R53/beta13][P0-01] 镜像内 addon.xml 的来源：make install 把 addon.xml 装进
# $INSTALL/usr/share/kodi/addons/ -> sysroot -> 镜像。必须在 install 阶段钩子改这里，
# 才能真正去掉镜像里的 .iso 声明。（addon()/packadd 只生成仓库 zip，不影响镜像预装。）
post_install() {
  _sacd_drop_iso_ext "${INSTALL}/usr/share/${MEDIACENTER}/addons/${PKG_ADDON_ID}/addon.xml"
}

# addon() 打包 zip 同样去掉 .iso（仓库安装路径也一致，避免两条路径行为不一致）。
addon() {
  install_binary_addon ${PKG_ADDON_ID}
  _sacd_drop_iso_ext "${ADDON_BUILD}/${PKG_ADDON_ID}/addon.xml"
}
