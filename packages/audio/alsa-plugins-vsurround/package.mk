# SPDX-License-Identifier: GPL-2.0-or-later
# [R269] Lightweight ALSA virtual surround PCM plugin for TV stereo speakers.
#
# Provides /usr/lib/alsa/libasound_module_pcm_vsurround.so (plugin type
# "vsurround"). The default Amlogic HDMI/LPCM PCM chains call it with a
# bit-exact bypass when /storage/.config/vsurround.conf is absent or enable=0;
# non-stereo PCM (mono or 3..8 channels) is also passed through bit-exact.
#
# Config/control: /usr/lib/coreelec/vsurround-ctl.sh on|off|status|set ...

PKG_NAME="alsa-plugins-vsurround"
PKG_VERSION="1.0"
PKG_LICENSE="GPL-2.0-or-later"
PKG_SITE="https://github.com/CoreELEC/CoreELEC"
PKG_URL=""
PKG_DEPENDS_TARGET="toolchain alsa-lib"
PKG_SHORTDESC="Lightweight virtual surround ALSA PCM plugin for TV stereo speakers"
PKG_LONGDESC="Stereo side-channel spatializer (mid/side widening, 2nd-order bass-mono side high-pass, all-pass + short-delay decorrelation, soft limiter) exposed as ALSA PCM plugin 'vsurround'; bit-exact bypass by default."
PKG_TOOLCHAIN="manual"

make_target() {
  mkdir -p "${PKG_BUILD}"
  # -DPIC is required by alsa-lib's SND_DLSYM_BUILD_VERSION macro for a
  # dynamically loaded plugin (otherwise it references snd_dlsym_start).
  ${CC} ${CFLAGS} -std=gnu11 -DPIC -fPIC -shared \
    -Wall -Wextra -Wpedantic \
    -I"${PKG_DIR}/src" \
    -Wl,-soname,libasound_module_pcm_vsurround.so \
    -o "${PKG_BUILD}/libasound_module_pcm_vsurround.so" \
    "${PKG_DIR}/src/pcm_vsurround.c" \
    "${PKG_DIR}/src/vsurround_core.c" \
    -lasound -lm ${LDFLAGS}
  ${STRIP} "${PKG_BUILD}/libasound_module_pcm_vsurround.so"
}

makeinstall_target() {
  mkdir -p "${INSTALL}/usr/lib/alsa" \
           "${INSTALL}/usr/config" \
           "${INSTALL}/usr/share/vsurround"
  install -m 755 "${PKG_BUILD}/libasound_module_pcm_vsurround.so" \
    "${INSTALL}/usr/lib/alsa/libasound_module_pcm_vsurround.so"
  # Default is stock ALSA: only the .sample is copied to /storage/.config;
  # the override template below is NOT loaded unless vsurround-ctl.sh on
  # explicitly copies it to /storage/.config/vsurround-asound.conf.
  install -m 644 "${PKG_DIR}/config/vsurround.conf.sample" \
    "${INSTALL}/usr/config/vsurround.conf.sample"
  install -m 644 "${PKG_DIR}/config/vsurround-asound.conf" \
    "${INSTALL}/usr/share/vsurround/vsurround-asound.conf"
}
