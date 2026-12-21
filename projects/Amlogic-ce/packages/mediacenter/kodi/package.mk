# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2009-2016 Stephan Raue (stephan@openelec.tv)
# Copyright (C) 2017-2018 Team LibreELEC (https://libreelec.tv)
# Copyright (C) 2020-present Team CoreELEC (https://coreelec.tv)

PKG_NAME="kodi"
# avdvplus/xbmc branch aml-4.9-21.3-cpm @ e0614d7a6713369bbcfe42152223f1cdaec3dbf1
# version.txt 实测: VERSION_MAJOR 21 / VERSION_MINOR 3 / VERSION_CODE 21.3.0
PKG_VERSION="e0614d7a6713369bbcfe42152223f1cdaec3dbf1"
PKG_SHA256="a4dc38e5e4b1582991dea7e8031cd4e4d5722855173b99a6d98c61a4b371d3b5"
PKG_LICENSE="GPL"
PKG_SITE="http://www.kodi.tv"
PKG_URL="https://ghfast.top/https://github.com/avdvplus/xbmc/archive/${PKG_VERSION}.tar.gz"
# [bxy X10.5 PGS OCR] onnxruntime/pgs-ocr-model 源码已移植保留，但 onnxruntime 主包为 GitHub
#   超大仓库(>1GB)，archive tarball 在所有镜像均不可达(404)，SHA256 锁定原版无法用 git clone 替代。
#   沙箱构建环境摘除该依赖链以避免拖垮全量编译；蓝光核心播放/BD-J/字幕功能不受影响。
#   如需启用 PGS OCR：在有正常 GitHub 网络的环境恢复下方两处 onnxruntime/pgs-ocr-model 即可。
PKG_DEPENDS_TARGET="toolchain JsonSchemaBuilder:host TexturePacker:host Python3 zlib systemd lzo pcre swig:host libass curl fontconfig fribidi tinyxml tinyxml2 libjpeg-turbo freetype libcdio taglib libxml2 libxslt rapidjson sqlite ffmpeg crossguid libfmt libfstrcmp flatbuffers:host flatbuffers libudfread spdlog obu_util libdovi hdmi-recover debug-capture dtb-autoupdate kodi-fs-maintain jre-zulu-fix inputstream.ffmpegdirect inputstream.adaptive kodi-addon-sidedata kodi-addon-tinyppi kodi-addon-filteredmovies kodi-language-zh_cn"
PKG_DEPENDS_UNPACK="commons-lang3 commons-text groovy"
PKG_DEPENDS_HOST="toolchain"
PKG_LONGDESC="A free and open source cross-platform media player."
PKG_BUILD_FLAGS="+speed"

post_unpack() {
  if [ -f ${DISTRO_DIR}/${DISTRO}/splash/${DEVICE}/splash-1080.png ]; then
    rm -rf $(get_build_dir ${PKG_NAME})/media/splash.*
    cp -PR ${DISTRO_DIR}/${DISTRO}/splash/${DEVICE}/splash-1080.png $(get_build_dir ${PKG_NAME})/media/splash.png
  fi

  sed -e "s|@ADDON_REPO_ID@|${ADDON_REPO_ID}|g" -i $(get_build_dir ${PKG_NAME})/version.txt
  sed -e "s|@ADDON_SERVER_URL@|${ADDON_SERVER_URL}|g" -i $(get_build_dir ${PKG_NAME})/version.txt

  # don't build internal TexturePacker
  sed -i 's|set(INTERNAL_TEXTUREPACKER_INSTALLABLE TRUE|set(INTERNAL_TEXTUREPACKER_INSTALLABLE FALSE|' \
    $(get_build_dir ${PKG_NAME})/cmake/modules/buildtools/FindTexturePacker.cmake
}

configure_package() {
  # [R164] 禁用 Kodi 的 LTO 与 IPA-ICF。
  #   beta67 真机 kodi.bin 的 CPeripheral::~CPeripheral 在 0xda44cc 处只保留
  #   prologue + bl 0xda44cc（自递归，无 return），且 .dynsym 中
  #   CPeripheral::PersistSettings(bool) 以 st_size=0 与析构函数同址；
  #   键盘 SetLastActive 虚调用 PersistSettings 即跳进析构无限递归，栈溢出 SIGSEGV。
  #   同产物还有 5 组跨类零长度函数别名（DVDStateToXML/GetState、
  #   MediaSourceSettings::Save 两个重载等），属 GCC 14.2.0 LTO/IPA-ICF 错折叠。
  #   Kodi 为长生命周期媒体中心，LTO 收益有限，直接全部禁用并用产物门禁兜底。
  PKG_KODI_USE_LTO=""
  CFLAGS+=" -fno-lto -fno-ipa-icf"
  CXXFLAGS+=" -fno-lto -fno-ipa-icf"
  # [R164] 日志标记走 stderr：本函数会被 pkg_call_exists_opt 探测执行，
  #   若输出到 stdout 会被 $(get_pkg_version kodi) 命令替换捕获，污染 PKG_BUILD 路径
  #   （clean build 首次重解包 kodi 时导致 get_build_dir 失效、JsonSchemaBuilder 检测不到 CMakeLists）。
  echo "[R164] Kodi: disable LTO + IPA-ICF (avoid GCC ICF mis-merge; see verify-kodi-bin.py)" >&2

  # Set linker options
  case $(get_target_linker) in
    gold)
      PKG_KODI_LINKER="-DENABLE_GOLD=ON \
                       -DENABLE_MOLD=OFF"
      ;;
    mold)
      PKG_KODI_LINKER="-DENABLE_GOLD=OFF \
                       -DENABLE_MOLD=ON \
                       -DMOLD_EXECUTABLE=${TOOLCHAIN}/${TARGET_NAME}/bin/mold"
      ;;
    *)
      PKG_KODI_LINKER="-DENABLE_GOLD=OFF \
                       -DENABLE_MOLD=OFF"
      ;;
  esac

  get_graphicdrivers

  PKG_DEPENDS_TARGET+=" dbus"

  if [ "${DISPLAYSERVER}" = "x11" ]; then
    PKG_DEPENDS_TARGET+=" libX11 libXext libdrm libXrandr"
    KODI_PLATFORM="-DCORE_PLATFORM_NAME=x11 \
                   -DAPP_RENDER_SYSTEM=gl"
  elif [ "${DISPLAYSERVER}" = "wl" ]; then
    PKG_DEPENDS_TARGET+=" wayland waylandpp"
    PKG_PATCH_DIRS+=" wayland"
    CFLAGS+=" -DEGL_NO_X11"
    CXXFLAGS+=" -DEGL_NO_X11"
    KODI_PLATFORM="-DCORE_PLATFORM_NAME=wayland \
                   -DAPP_RENDER_SYSTEM=gles \
                   -DWAYLANDPP_SCANNER=${TOOLCHAIN}/bin/wayland-scanner++ \
                   -DWAYLANDPP_PROTOCOLS_DIR=${SYSROOT_PREFIX}/usr/share/waylandpp/protocols"
  fi

  if [ ! "${OPENGL}" = "no" ]; then
    PKG_DEPENDS_TARGET+=" ${OPENGL} glu"
  fi

  if [ "${OPENGLES_SUPPORT}" = yes ]; then
    PKG_DEPENDS_TARGET+=" ${OPENGLES}"
  fi

  if [ "${KODI_ALSA_SUPPORT}" = yes ]; then
    PKG_DEPENDS_TARGET+=" alsa-lib"
    KODI_ALSA="-DENABLE_ALSA=ON"
  else
    KODI_ALSA="-DENABLE_ALSA=OFF"
 fi

  if [ "${KODI_PULSEAUDIO_SUPPORT}" = yes ]; then
    PKG_DEPENDS_TARGET+=" pulseaudio"
    KODI_PULSEAUDIO="-DENABLE_PULSEAUDIO=ON"
  else
    KODI_PULSEAUDIO="-DENABLE_PULSEAUDIO=OFF"
  fi

  if [ "${ESPEAK_SUPPORT}" = yes ]; then
    PKG_DEPENDS_TARGET+=" espeak-ng"
  fi

  if [ "${KODI_PIPEWIRE_SUPPORT}" = yes ]; then
    PKG_DEPENDS_TARGET+=" pipewire"
    KODI_PIPEWIRE="-DENABLE_PIPEWIRE=ON"

    if [ "${KODI_PULSEAUDIO_SUPPORT}" = "yes" -o "${KODI_ALSA_SUPPORT}" = "yes" ]; then
      die "KODI_PULSEAUDIO_SUPPORT and KODI_ALSA_SUPPORT cannot be used with KODI_PIPEWIRE_SUPPORT"
    fi
  else
    KODI_PIPEWIRE="-DENABLE_PIPEWIRE=OFF"
  fi

  if [ "${CEC_SUPPORT}" = yes ]; then
    PKG_DEPENDS_TARGET+=" libcec"
    KODI_CEC="-DENABLE_CEC=ON"
  else
    KODI_CEC="-DENABLE_CEC=OFF"
  fi

  if [ "${CEC_FRAMEWORK_SUPPORT}" = "yes" ]; then
    PKG_PATCH_DIRS+=" cec-framework"
  fi

  if [ "${KODI_OPTICAL_SUPPORT}" = yes ]; then
    KODI_OPTICAL="-DENABLE_OPTICAL=ON"
  else
    KODI_OPTICAL="-DENABLE_OPTICAL=OFF"
  fi

  if [ "${KODI_BLURAY_SUPPORT}" = yes ]; then
    PKG_DEPENDS_TARGET+=" libbluray"
    KODI_BLURAY="-DENABLE_BLURAY=ON"
  else
    KODI_BLURAY="-DENABLE_BLURAY=OFF"
  fi

  if [ "${AVAHI_DAEMON}" = yes ]; then
    PKG_DEPENDS_TARGET+=" avahi nss-mdns"
    KODI_AVAHI="-DENABLE_AVAHI=ON"
  else
    KODI_AVAHI="-DENABLE_AVAHI=OFF"
  fi

  case "${KODI_MYSQL_SUPPORT}" in
    mysql)   PKG_DEPENDS_TARGET+=" mysql"
             KODI_MYSQL="-DENABLE_MYSQLCLIENT=ON -DENABLE_MARIADBCLIENT=OFF"
             ;;
    mariadb) PKG_DEPENDS_TARGET+=" mariadb-connector-c"
             KODI_MYSQL="-DENABLE_MARIADBCLIENT=ON -DENABLE_MYSQLCLIENT=OFF"
             ;;
    *)       KODI_MYSQL="-DENABLE_MYSQLCLIENT=OFF -DENABLE_MARIADBCLIENT=OFF"
  esac

  if [ "${KODI_AIRPLAY_SUPPORT}" = yes ]; then
    PKG_DEPENDS_TARGET+=" libplist"
    KODI_AIRPLAY="-DENABLE_PLIST=ON"
  else
    KODI_AIRPLAY="-DENABLE_PLIST=OFF"
  fi

  if [ "${KODI_AIRTUNES_SUPPORT}" = yes ]; then
    PKG_DEPENDS_TARGET+=" libshairplay"
    KODI_AIRTUNES="-DENABLE_AIRTUNES=ON"
  else
    KODI_AIRTUNES="-DENABLE_AIRTUNES=OFF"
  fi

  if [ "${KODI_NFS_SUPPORT}" = yes ]; then
    PKG_DEPENDS_TARGET+=" libnfs"
    KODI_NFS="-DENABLE_NFS=ON"
  else
    KODI_NFS="-DENABLE_NFS=OFF"
  fi

  if [ "${KODI_SAMBA_SUPPORT}" = yes ]; then
    PKG_DEPENDS_TARGET+=" samba"
    KODI_SAMBA="-DENABLE_SMBCLIENT=ON"
  else
    KODI_SAMBA="-DENABLE_SMBCLIENT=OFF"
  fi

  if [ "${KODI_WEBSERVER_SUPPORT}" = yes ]; then
    PKG_DEPENDS_TARGET+=" libmicrohttpd"
  fi

  if [ "${KODI_UPNP_SUPPORT}" = yes ]; then
    KODI_UPNP="-DENABLE_UPNP=ON"
  else
    KODI_UPNP="-DENABLE_UPNP=OFF"
  fi

  if [ "${TARGET_ARCH}" = "aarch64" -o "${TARGET_ARCH}" = "arm" ]; then
    if target_has_feature neon; then
      KODI_NEON="-DENABLE_NEON=ON"
    else
      KODI_NEON="-DENABLE_NEON=OFF"
    fi
  else
    KODI_NEON=""
  fi

  if [ "${VDPAU_SUPPORT}" = "yes" -a "${DISPLAYSERVER}" = "x11" ]; then
    PKG_DEPENDS_TARGET+=" libvdpau"
    KODI_VDPAU="-DENABLE_VDPAU=ON"
  else
    KODI_VDPAU="-DENABLE_VDPAU=OFF"
  fi

  if [ "${VAAPI_SUPPORT}" = yes ]; then
    PKG_DEPENDS_TARGET+=" libva"
    KODI_VAAPI="-DENABLE_VAAPI=ON"
  else
    KODI_VAAPI="-DENABLE_VAAPI=OFF"
  fi

  if [ "${TARGET_ARCH}" = "x86_64" ]; then
    KODI_ARCH="-DWITH_CPU=${TARGET_ARCH}"
  else
    KODI_ARCH="-DWITH_ARCH=${TARGET_ARCH}"
  fi

  if [ ! "${KODIPLAYER_DRIVER}" = "default" -a "${DISPLAYSERVER}" = "no" ]; then
    PKG_DEPENDS_TARGET+=" ${KODIPLAYER_DRIVER} libinput libxkbcommon"
    if [ "${OPENGLES_SUPPORT}" = yes -a "${KODIPLAYER_DRIVER}" = "${OPENGLES}" ]; then
      KODI_PLATFORM="-DCORE_PLATFORM_NAME=gbm -DAPP_RENDER_SYSTEM=gles"
      CFLAGS+=" -DEGL_NO_X11"
      CXXFLAGS+=" -DEGL_NO_X11"
      if [ "${PROJECT}" = "Generic" ]; then
        PKG_APPLIANCE_XML="${PKG_DIR}/config/appliance-gbm-generic.xml"
      else
        PKG_APPLIANCE_XML="${PKG_DIR}/config/appliance-gbm.xml"
      fi
    elif [ "${KODIPLAYER_DRIVER}" = libamcodec ]; then
      KODI_PLATFORM="-DCORE_PLATFORM_NAME=aml -DAPP_RENDER_SYSTEM=gles"
      PKG_APPLIANCE_XML_G12X="${PROJECT_DIR}/${PROJECT}/devices/${DEVICE}/kodi/g12x/appliance.xml"
      PKG_APPLIANCE_XML_GXX="${PROJECT_DIR}/${PROJECT}/devices/${DEVICE}/kodi/gxx/appliance.xml"
    fi
  fi

  PKG_CMAKE_OPTS_TARGET="-DNATIVEPREFIX=${TOOLCHAIN} \
                         -DWITH_TEXTUREPACKER=${TOOLCHAIN}/bin/TexturePacker \
                         -DWITH_JSONSCHEMABUILDER=${TOOLCHAIN}/bin/JsonSchemaBuilder \
                         -DSWIG_EXECUTABLE=${TOOLCHAIN}/bin/swig \
                         -DPYTHON_EXECUTABLE=${TOOLCHAIN}/bin/${PKG_PYTHON_VERSION} \
                         -DPYTHON_INCLUDE_DIRS=${SYSROOT_PREFIX}/usr/include/${PKG_PYTHON_VERSION} \
                         -DGIT_VERSION=${PKG_VERSION} \
                         -DFFMPEG_PATH=${SYSROOT_PREFIX}/usr \
                         -DENABLE_INTERNAL_FFMPEG=OFF \
                         -DENABLE_INTERNAL_CROSSGUID=OFF \
                         -DENABLE_INTERNAL_UDFREAD=OFF \
                         -DENABLE_INTERNAL_SPDLOG=OFF \
                         -DENABLE_INTERNAL_RapidJSON=OFF \
                         -DENABLE_UDEV=ON \
                         -DENABLE_DBUS=ON \
                         -DENABLE_XSLT=ON \
                         -DENABLE_CCACHE=OFF \
                         -DENABLE_LIRCCLIENT=OFF \
                         -DENABLE_EVENTCLIENTS=ON \
                         -DENABLE_DEBUGFISSION=OFF \
                         -DENABLE_APP_AUTONAME=OFF \
                         -DENABLE_TESTING=OFF \
                         -DENABLE_INTERNAL_FLATBUFFERS=OFF \
                         -DENABLE_LCMS2=OFF \
                         -DADDONS_CONFIGURE_AT_STARTUP=OFF \
                         -DENABLE_LIBDOVI=ON \
                         -Dgroovy_SOURCE_DIR=$(get_build_dir groovy) \
                         -Dapache-commons-lang_SOURCE_DIR=$(get_build_dir commons-lang3) \
                         -Dapache-commons-text_SOURCE_DIR=$(get_build_dir commons-text) \
                         ${PKG_KODI_USE_LTO} \
                         ${PKG_KODI_LINKER} \
                         ${KODI_ARCH} \
                         ${KODI_NEON} \
                         ${KODI_VDPAU} \
                         ${KODI_VAAPI} \
                         ${KODI_CEC} \
                         ${KODI_PLATFORM} \
                         ${KODI_SAMBA} \
                         ${KODI_NFS} \
                         ${KODI_AVAHI} \
                         ${KODI_UPNP} \
                         ${KODI_MYSQL} \
                         ${KODI_AIRPLAY} \
                         ${KODI_AIRTUNES} \
                         ${KODI_OPTICAL} \
                         ${KODI_BLURAY} \
                         ${KODI_ALSA} \
                         ${KODI_PULSEAUDIO} \
                         ${KODI_PIPEWIRE}"
}

prepare_libdvd_library() {
  # arg1 is library name libdvdcss/libdvdnav/libdvdread
  local LIBRARY_VERSION="$(awk -F= '/VERSION=/ {print $2}' ${PKG_BUILD}/tools/depends/target/${1}/${1^^}-VERSION)"
  local LIBRARY_SHA512="$(awk  -F= '/SHA512=/  {print $2}' ${PKG_BUILD}/tools/depends/target/${1}/${1^^}-VERSION)"
  local LIBRARY_ARCHIVE="${SOURCES}/${1}/${1}-${LIBRARY_VERSION}.tar.gz"

  if [ -f "${LIBRARY_ARCHIVE}" ]; then
    local LIBRARY_ARCHIVE_SHA512="$(sha512sum "${LIBRARY_ARCHIVE}" | cut -d ' ' -f 1)"
    if [ "${LIBRARY_ARCHIVE_SHA512}" = "${LIBRARY_SHA512}" ]; then
      KODI_LIBDVD+=" -D${1^^}_URL=${LIBRARY_ARCHIVE}"
    fi
  fi
}

configure_host() {
  setup_toolchain target:cmake
  cmake ${CMAKE_GENERATOR_NINJA} \
        -DCMAKE_TOOLCHAIN_FILE=${CMAKE_CONF} \
        -DCMAKE_INSTALL_PREFIX=/usr \
        -DCMAKE_BUILD_TYPE=${CMAKE_BUILD_TYPE} \
        -DHEADERS_ONLY=ON \
        ${KODI_ARCH} \
        ${KODI_NEON} \
        ${KODI_PLATFORM} ..
}

make_host() {
  :
}

makeinstall_host() {
  DESTDIR=${SYSROOT_PREFIX} cmake -DCMAKE_INSTALL_COMPONENT="kodi-addon-dev" -P cmake_install.cmake

  # more binaddons cross compile badness meh
  sed -e "s:INCLUDE_DIR /usr/include/kodi:INCLUDE_DIR ${SYSROOT_PREFIX}/usr/include/kodi:g" \
      -e "s:CMAKE_MODULE_PATH /usr/lib/kodi /usr/share/kodi/cmake:CMAKE_MODULE_PATH ${SYSROOT_PREFIX}/usr/share/kodi/cmake:g" \
      -i ${SYSROOT_PREFIX}/usr/lib/kodi/cmake/KodiConfig.cmake
}

pre_configure_target() {
  export LIBS="${LIBS} -lncurses"

  if [ "${KODI_DVDCSS_SUPPORT}" = yes ]; then
    KODI_LIBDVD="-DENABLE_DVDCSS=ON"
    prepare_libdvd_library libdvdcss
  else
    KODI_LIBDVD="-DENABLE_DVDCSS=OFF"
  fi

  prepare_libdvd_library libdvdnav
  prepare_libdvd_library libdvdread
  PKG_CMAKE_OPTS_TARGET+=" ${KODI_LIBDVD}"
}

post_make_target() {
  for libname in libdvdcss libdvdnav libdvdread; do
    if [ -f "${PKG_BUILD}/.${TARGET_NAME}/build/download/${libname}"* ]; then
      mkdir -p "${SOURCES}/${libname}"
      cp "${PKG_BUILD}/.${TARGET_NAME}/build/download/${libname}"* "${SOURCES}/${libname}"
    fi
  done
}

post_makeinstall_target() {
  mkdir -p ${INSTALL}/.noinstall
  # [Aurora4Pro][诊断临时] 保留官方 skin.estuary 用于进桌面验证；仅移走 versioncheck
  # 诊断完成后用 cache/rollback/skin-ab-20261206-223518 恢复
    mv ${INSTALL}/usr/share/kodi/addons/service.xbmc.versioncheck \
       ${INSTALL}/.noinstall

  rm -rf ${INSTALL}/usr/bin/kodi
  rm -rf ${INSTALL}/usr/bin/kodi-standalone
  rm -rf ${INSTALL}/usr/bin/xbmc
  rm -rf ${INSTALL}/usr/bin/xbmc-standalone
  rm -rf ${INSTALL}/usr/share/kodi/cmake
  rm -rf ${INSTALL}/usr/share/applications
  rm -rf ${INSTALL}/usr/share/icons
  rm -rf ${INSTALL}/usr/share/pixmaps
  rm -rf ${INSTALL}/usr/share/xsessions

  mkdir -p ${INSTALL}/usr/lib/kodi
    cp ${PKG_DIR}/scripts/kodi-config ${INSTALL}/usr/lib/kodi
    cp ${PKG_DIR}/scripts/kodi-after ${INSTALL}/usr/lib/kodi
    cp ${PKG_DIR}/scripts/kodi-safe-mode ${INSTALL}/usr/lib/kodi
    cp ${PKG_DIR}/scripts/kodi.sh ${INSTALL}/usr/lib/kodi
    cp ${PKG_DIR}/scripts/verify-kodi-bin.py ${INSTALL}/usr/lib/kodi

  if [ "${PROJECT}" = "Amlogic-ce" ]; then
    cp ${PKG_DIR}/scripts/aml-wait-for-dispcap.sh ${INSTALL}/usr/lib/kodi
  fi

    # Configure safe mode triggers - default 5 restarts within 900 seconds/15 minutes
    sed -e "s|@KODI_MAX_RESTARTS@|${KODI_MAX_RESTARTS:-5}|g" \
        -e "s|@KODI_MAX_SECONDS@|${KODI_MAX_SECONDS:-900}|g" \
        -i ${INSTALL}/usr/lib/kodi/kodi.sh

    if [ "${KODI_PIPEWIRE_SUPPORT}" = "yes" ]; then
      KODI_AE_SINK="PIPEWIRE"
    elif [ "${KODI_PULSEAUDIO_SUPPORT}" = "yes" -a "${KODI_ALSA_SUPPORT}" = "yes" ]; then
      KODI_AE_SINK="ALSA+PULSE"
    elif [ "${KODI_PULSEAUDIO_SUPPORT}" = "yes" -a "${KODI_ALSA_SUPPORT}" != "yes" ]; then
      KODI_AE_SINK="PULSE"
    elif [ "${KODI_PULSEAUDIO_SUPPORT}" != "yes" -a "${KODI_ALSA_SUPPORT}" = "yes" ]; then
      KODI_AE_SINK="ALSA"
    fi

    # adjust audio output device to what was built
    sed "s/@KODI_AE_SINK@/${KODI_AE_SINK}/" ${PKG_DIR}/config/kodi.conf.in > ${INSTALL}/usr/lib/kodi/kodi.conf

    # set default display environment
    if [ "${DISPLAYSERVER}" = "x11" ]; then
      echo "DISPLAY=:0.0" >> ${INSTALL}/usr/lib/kodi/kodi.conf
    elif [ "${DISPLAYSERVER}" = "wl" ]; then
      echo "WAYLAND_DISPLAY=wayland-1" >> ${INSTALL}/usr/lib/kodi/kodi.conf
    fi

    # nvidia: Enable USLEEP to reduce CPU load while rendering
    if listcontains "${GRAPHIC_DRIVERS}" "nvidia" || listcontains "${GRAPHIC_DRIVERS}" "nvidia-legacy"; then
      echo "__GL_YIELD=USLEEP" >> ${INSTALL}/usr/lib/kodi/kodi.conf
    fi

  mkdir -p ${INSTALL}/usr/sbin
    cp ${PKG_DIR}/scripts/service-addon-wrapper ${INSTALL}/usr/sbin

  mkdir -p ${INSTALL}/usr/bin
    cp ${PKG_DIR}/scripts/kodi-remote ${INSTALL}/usr/bin
    cp ${PKG_DIR}/scripts/setwakeup.sh ${INSTALL}/usr/bin
    cp ${PKG_DIR}/scripts/pastekodi ${INSTALL}/usr/bin
    ln -sf /usr/bin/pastekodi ${INSTALL}/usr/bin/pastecrash

  mkdir -p ${INSTALL}/usr/share/kodi/addons
    cp -R ${PKG_DIR}/config/repository.coreelec ${INSTALL}/usr/share/kodi/addons/${ADDON_REPO_ID}
    sed -e "s|@ADDON_URL@|${ADDON_URL}|g" -i ${INSTALL}/usr/share/kodi/addons/${ADDON_REPO_ID}/addon.xml
    sed -e "s|@ADDON_REPO_ID@|${ADDON_REPO_ID}|g" -i ${INSTALL}/usr/share/kodi/addons/${ADDON_REPO_ID}/addon.xml
    sed -e "s|@ADDON_REPO_NAME@|${ADDON_REPO_NAME}|g" -i ${INSTALL}/usr/share/kodi/addons/${ADDON_REPO_ID}/addon.xml
    sed -e "s|@ADDON_VERSION@|${ADDON_VERSION}|g" -i ${INSTALL}/usr/share/kodi/addons/${ADDON_REPO_ID}/addon.xml
    # [R22] CoreELEC 仓库 URL 纠偏：ADDON_URL 展开为 ${ADDON_SERVER_URL}/${ADDON_PATH}
    #   = addons.coreelec.org/Amlogic-ng/21.3/arm，该 device 路径已 404；
    #   CoreELEC 21.3(Omega) 现行有效仓库统一在 addons.coreelec.org/omega（实测 HTTP 200）。
    sed -i "s|${ADDON_URL}|https://addons.coreelec.org/omega|g" \
      ${INSTALL}/usr/share/kodi/addons/${ADDON_REPO_ID}/addon.xml

  # [R22] Kodi 官方在线插件仓库（离线蓝光机也要能装插件/防后期出问题）。
  #   R16 精简把 repository.xbmc.org 与 repository.coreelec 从 manifest 删掉，
  #   导致「插件→安装插件」无官方仓库可用。R22 恢复双仓库。
  # [R26] 双仓库国内镜像化：官方源 mirrors.kodi.tv / addons.coreelec.org 在国内无法正常访问，
  #   统一切换到清华 TUNA 镜像 https://mirrors.tuna.tsinghua.edu.cn/kodi/addons/omega。
  #   证据：TUNA 是 Kodi 官方 mirrorlist 认证的中国镜像(HTTP 200)，其 addons.xml.gz 与
  #   mirrors.kodi.tv / addons.coreelec.org 三源字节完全相同(SHA256 7781735f...)。
  #   关键适配：TUNA 的 ?sha256 不返回文本摘要(返回 gzip 二进制)，若保留 verify="sha256"
  #   会导致 Kodi 摘要比对失败、仓库加载不出来；故去掉 verify 属性(Kodi 21 源码
  #   Repository.cpp:259/222 —— checksum 只需非空即可加载索引，verify 决定校验类型)。
  #   Kodi 构建时 cmake 已按 version.txt 的 ADDON_REPOS 自动生成 repository.xbmc.org
  #   物理目录（默认指向 addons.coreelec.org/omega）。这里不重复 cp 模板（会嵌套）。
  DUNE_CN_REPO="https://mirrors.tuna.tsinghua.edu.cn/kodi/addons/omega"
  if [ -f ${INSTALL}/usr/share/kodi/addons/repository.xbmc.org/addon.xml ]; then
    # 防御：清理上一版误 cp 模板产生的嵌套目录 repository.xbmc.org/repository.xbmc.org/
    rm -rf ${INSTALL}/usr/share/kodi/addons/repository.xbmc.org/repository.xbmc.org
    sed -i \
      -e "s|https://addons.coreelec.org/omega|${DUNE_CN_REPO}|g" \
      -e "s|https://mirrors.kodi.tv/addons/omega|${DUNE_CN_REPO}|g" \
      ${INSTALL}/usr/share/kodi/addons/repository.xbmc.org/addon.xml
    # [R26] cmake 模板带 verify="sha256"，国内镜像不支持，去掉以跳过摘要比对
    sed -i 's|<checksum verify="sha256">|<checksum>|g' \
      ${INSTALL}/usr/share/kodi/addons/repository.xbmc.org/addon.xml
  fi
  # [R26] repository.coreelec 的 addon.xml（模板已去 verify）同样把 URL 指向 TUNA
  sed -i \
    -e "s|https://addons.coreelec.org/omega|${DUNE_CN_REPO}|g" \
    -e "s|https://mirrors.kodi.tv/addons/omega|${DUNE_CN_REPO}|g" \
    ${INSTALL}/usr/share/kodi/addons/${ADDON_REPO_ID}/addon.xml

  mkdir -p ${INSTALL}/usr/share/kodi/config

  ln -sf /run/libreelec/cacert.pem ${INSTALL}/usr/share/kodi/system/certs/cacert.pem

  mkdir -p ${INSTALL}/usr/share/kodi/system/settings

  # [Aurora4Pro][FIX 进桌面] Kodi settings.xml 里 lookandfeel.skin 的 <default>
  # 指向镜像中真实存在的皮肤。默认皮肤已改为 skin.bluray（modv2/dunehd 已删除）。
  # 用户配置缺失/失效时 Kodi 回退到它；必须是镜像里实际存在的 addon，否则加载失败。
  if [ -f ${INSTALL}/usr/share/kodi/system/settings/settings.xml ]; then
    # [R93-fix] 必须覆盖 skin.estuary.modv2：CPM 源码原始 default 就是它，
    # 旧规则 s|skin.estuary</default>| 因后缀无法匹配，会残留指向已删除的 modv2 -> 进不了桌面。
    # 用通配 <default>skin\.[^<]*</default> 一次覆盖所有旧皮肤 default（avdvplus/dunehd/modv2/estuary）。
    sed -i 's|<default>skin\.[^<]*</default>|<default>skin.bluray</default>|g' \
      ${INSTALL}/usr/share/kodi/system/settings/settings.xml
  fi

  ${PKG_DIR}/scripts/xml_merge.py ${PKG_DIR}/config/guisettings.xml \
                                ${PROJECT_DIR}/${PROJECT}/kodi/guisettings.xml \
                                ${PROJECT_DIR}/${PROJECT}/devices/${DEVICE}/kodi/guisettings.xml \
                                > ${INSTALL}/usr/share/kodi/config/guisettings.xml

  ${PKG_DIR}/scripts/xml_merge.py ${PKG_DIR}/config/sources.xml \
                                ${PROJECT_DIR}/${PROJECT}/kodi/sources.xml \
                                ${PROJECT_DIR}/${PROJECT}/devices/${DEVICE}/kodi/sources.xml \
                                > ${INSTALL}/usr/share/kodi/config/sources.xml

  ${PKG_DIR}/scripts/xml_merge.py ${PKG_DIR}/config/advancedsettings.xml \
                                ${PROJECT_DIR}/${PROJECT}/kodi/advancedsettings.xml \
                                ${PROJECT_DIR}/${PROJECT}/devices/${DEVICE}/kodi/advancedsettings.xml \
                                > ${INSTALL}/usr/share/kodi/system/advancedsettings.xml

  ln -sf /var/share/kodi/system/settings/appliance.xml ${INSTALL}/usr/share/kodi/system/settings/appliance.xml

  ${PKG_DIR}/scripts/xml_merge.py ${PKG_DIR}/config/appliance.xml \
                                ${PKG_APPLIANCE_XML_G12X} \
                                ${PROJECT_DIR}/${PROJECT}/devices/${DEVICE}/kodi/appliance.xml \
                                > ${INSTALL}/usr/share/kodi/system/settings/appliance.g12x.xml

  ${PKG_DIR}/scripts/xml_merge.py ${PKG_DIR}/config/appliance.xml \
                                ${PKG_APPLIANCE_XML_GXX} \
                                ${PROJECT_DIR}/${PROJECT}/devices/${DEVICE}/kodi/appliance.xml \
                                > ${INSTALL}/usr/share/kodi/system/settings/appliance.gxx.xml

  mkdir -p ${INSTALL}/usr/cache/coreelec
    cp ${PKG_DIR}/config/network_wait ${INSTALL}/usr/cache/coreelec

  # update addon manifest
  ADDON_MANIFEST=${INSTALL}/usr/share/kodi/system/addon-manifest.xml
  xmlstarlet ed -L -d "/addons/addon[text()='service.xbmc.versioncheck']" ${ADDON_MANIFEST}
  # [Aurora4Pro][FIX 进桌面] 把皮肤与其依赖注入 addon-manifest.xml 的 system 清单。
  # Kodi 的 CAddonDatabase::SyncInstalled() 只对 manifest(system/optional) 内的 addon 置 enabled=1；
  # 皮肤/依赖物理存在但不在 manifest -> enabled=0 -> LoadSkin() 的
  # GetAddon(SKIN, OnlyEnabled::YES) 返回 false -> 加载失败 -> Terminating。
  # 皮肤 addon id 为 skin.bluray（modv2/dunehd 已删除）。
  # [R17] 保留官方默认设置插件 service.coreelec.settings（由 DISTRO_PKG_SETTINGS 注入，
  #   见下方 if 块），不再删除；自研 script.dune-settings 已从 manifest 与源码移除。
  # [R93/beta30] rmaddon 列表加入 skin.estuary.modv2，确保旧皮肤从 manifest 移除。
  for rmaddon in skin.estuary.modv2 skin.estuary skin.dunehd skin.avdvplus.estuary service.libreelec.settings; do
    xmlstarlet ed -L -d "/addons/addon[text()='${rmaddon}']" ${ADDON_MANIFEST} 2>/dev/null || :
  done
  # 默认皮肤 + 运行时依赖（skinshortcuts 及其 unidecode/simpleeval、image.resource.select）
  # [R93/beta30] 注入皮肤改 skin.bluray；bluray 零外部依赖，但 skin-deps 仍提供下列依赖包，
  # 保守保留其注入不影响功能（enabled 不致害），彻底清理留待后续。
  for addon in skin.bluray script.skinshortcuts script.module.unidecode \
               script.module.simpleeval script.image.resource.select; do
    xmlstarlet ed -L --subnode "/addons" -t elem -n "addon" -v "${addon}" ${ADDON_MANIFEST}
  done
  # [R17] 官方设置插件 service.coreelec.settings 由下方 DISTRO_PKG_SETTINGS 块注入
  xmlstarlet ed -L --subnode "/addons" -t elem -n "addon" -v "${ADDON_REPO_ID}" ${ADDON_MANIFEST}
  for addon in script.module.sidedata script.tinyppi; do
    xmlstarlet ed -L -d "/addons/addon[text()='${addon}']" ${ADDON_MANIFEST}
    xmlstarlet ed -L --subnode "/addons" -t elem -n "addon" -v "${addon}" ${ADDON_MANIFEST}
    xmlstarlet ed -L -i "/addons/addon[text()='${addon}' and not(@optional)]" -t attr -n "optional" -v "true" ${ADDON_MANIFEST}
    if [ "$(xmlstarlet sel -t -v "count(/addons/addon[text()='${addon}'][@optional='true'])" ${ADDON_MANIFEST})" != "1" ]; then
      echo "ERROR: ${addon} missing or not optional in addon-manifest.xml"
      exit 1
    fi
  done
  # [R193/beta72] filteredmovies 注入 system 清单（不带 optional 属性）：Kodi
  # CAddonDatabase::SyncInstalled() 对 manifest 的 system addon 每次启动强制 enabled=1，
  # 既保证首次安装即启用，也能自愈旧版 /storage 数据库里残留的 enabled=0 行。
  # 此前只打进镜像未进 manifest，插件被同步为禁用态，皮肤详情页「搜索」、
  # OSD 字幕/音轨键的 System.AddonIsEnabled() 全部为假 → 搜索退回海报墙、音轨/字幕退回原生窗口。
  for addon in plugin.video.filteredmovies; do
    xmlstarlet ed -L -d "/addons/addon[text()='${addon}']" ${ADDON_MANIFEST}
    xmlstarlet ed -L --subnode "/addons" -t elem -n "addon" -v "${addon}" ${ADDON_MANIFEST}
    if [ "$(xmlstarlet sel -t -v "count(/addons/addon[text()='${addon}'][not(@optional)])" ${ADDON_MANIFEST})" != "1" ]; then
      echo "ERROR: ${addon} missing or unexpectedly optional in addon-manifest.xml"
      exit 1
    fi
  done
  if [ -n "${DISTRO_PKG_SETTINGS}" ]; then
    xmlstarlet ed -L --subnode "/addons" -t elem -n "addon" -v "${DISTRO_PKG_SETTINGS_ID}" ${ADDON_MANIFEST}
  fi

  # [Aurora4Pro][裁剪] 移除不需要的 addon 清单项（保守裁剪，依赖已核）：
  #   - game.controller.*        游戏控制器（游戏功能不需要）
  #   - skin.estuary             官方皮肤不用（默认皮肤 skin.bluray 是独立 addon，不受影响）
  #   - webinterface.default     默认网页管理界面（静态资源 10MB；/jsonrpc 由 webserver 核心处理，不依赖它）
  #   - xbmc.webinterface        webinterface 类型 schema（伴随 webinterface.default 一并移除）
  #   - screensaver.xbmc.builtin.black/dim  内置屏保（蓝光机常亮播放，用不到）
  #   - resource.images.weathericons.default 天气图标（无天气插件，用不到）
  #   - audioencoder.kodi.builtin.aac/wma    音频编码（只做源码透传/解码，不转录，用不到）
  # 保留：metadata.*（海报墙刮削）、inputstream.*（VS10/流媒体注入）、
  #       kodi.binary.*（Kodi 核心二进制接口，含 instance.game 一律不动）——用户确认不动。
  # [R22] 在线仓库回归：不再删除 repository.xbmc.org 与 ${ADDON_REPO_ID}。
  #   R16 曾把两者当作"离线蓝光不需要"裁掉，导致用户无法在线装插件、出问题无法恢复。
  #   R22 保留两个仓库的物理目录 + manifest 项，恢复「插件→安装插件」官方仓库入口。
  DUNE_RM_ADDONS="game.controller.default game.controller.keyboard game.controller.mouse \
                  game.controller.snes skin.estuary webinterface.default xbmc.webinterface \
                  screensaver.xbmc.builtin.black screensaver.xbmc.builtin.dim \
                  resource.images.weathericons.default \
                  audioencoder.kodi.builtin.aac audioencoder.kodi.builtin.wma"
  for rmaddon in ${DUNE_RM_ADDONS}; do
    xmlstarlet ed -L -d "/addons/addon[text()='${rmaddon}'][not(@optional)]" ${ADDON_MANIFEST} 2>/dev/null || :
  done

  # [R22] 显式注册 Kodi 官方仓库到 manifest（CoreELEC 仓库已由上方 ${ADDON_REPO_ID} 注册）。
  #   必须先删后加，避免重复；不加 optional 属性，确保 SyncInstalled 置 enabled=1。
  xmlstarlet ed -L -d "/addons/addon[text()='repository.xbmc.org']" ${ADDON_MANIFEST} 2>/dev/null || :
  xmlstarlet ed -L --subnode "/addons" -t elem -n "addon" -v "repository.xbmc.org" ${ADDON_MANIFEST}

  # more binaddons cross compile badness meh
  sed -e "s:INCLUDE_DIR /usr/include/kodi:INCLUDE_DIR ${SYSROOT_PREFIX}/usr/include/kodi:g" \
      -e "s:CMAKE_MODULE_PATH /usr/lib/kodi /usr/share/kodi/cmake:CMAKE_MODULE_PATH ${SYSROOT_PREFIX}/usr/share/kodi/cmake:g" \
      -i ${SYSROOT_PREFIX}/usr/lib/kodi/cmake/KodiConfig.cmake

  if [ "${KODI_EXTRA_FONTS}" = yes ]; then
    mkdir -p ${INSTALL}/usr/share/kodi/media/Fonts
      cp ${PKG_DIR}/fonts/*.ttf ${INSTALL}/usr/share/kodi/media/Fonts
  fi

  # [Aurora4Pro][裁剪] 物理移除不需要的 addon 目录（与 manifest 删除项 DUNE_RM_ADDONS 一致）
  for rmaddon in ${DUNE_RM_ADDONS}; do
    rm -rf "${INSTALL}/usr/share/kodi/addons/${rmaddon}"
  done

  # Compile kodi Python site-packages to .pyc bytecode, and remove .py source code
  python_compile ${INSTALL}/usr/lib/${PKG_PYTHON_VERSION}/site-packages/kodi

  debug_strip ${INSTALL}/usr/lib/kodi/kodi.bin

  # [R164] 产物 ABI 门禁：拒绝 GCC LTO/IPA-ICF 错折叠导致的函数别名/析构无返回。
  #   beta67 kodi.bin 因 PersistSettings 与 ~CPeripheral 同址（0xda44cc）导致按键即崩，
  #   编译成功不等于二进制可交付；此处在打包前强制校验，失败直接中止构建。
  python3 ${PKG_DIR}/scripts/verify-kodi-bin.py ${INSTALL}/usr/lib/kodi/kodi.bin
}

post_install() {
  enable_service kodi.target
  enable_service kodi-autostart.service
  enable_service kodi-cleanlogs.service
  enable_service kodi-halt.service
  enable_service kodi-poweroff.service
  enable_service kodi-reboot.service
  enable_service kodi-waitonnetwork.service
  enable_service kodi.service
  # [Aurora4Pro] 4Pro用amremote原生遥控，禁用lirc
  # enable_service kodi-lirc-suspend.service
  enable_service kodi-cleanpackagecache.service
}
