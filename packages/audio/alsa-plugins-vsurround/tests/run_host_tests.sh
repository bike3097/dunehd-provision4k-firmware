#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# [R269] Host-side verification for vsurround core + ALSA plugin loading.
set -u

HERE=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

if ! command -v gcc >/dev/null 2>&1; then
  echo "SKIP: gcc not available"
  exit 0
fi

echo "== core unit tests (ASan/UBSan when available) =="
if gcc -std=gnu11 -O1 -g -fsanitize=address,undefined -fno-omit-frame-pointer \
       -Wall -Wextra -I"$HERE/src" \
       "$HERE/tests/test_vsurround.c" "$HERE/src/vsurround_core.c" \
       -lm -o "$TMP/test_vsurround"; then
  "$TMP/test_vsurround" || exit 1
else
  echo "FAIL: core test compile"
  exit 1
fi

if [ ! -f /usr/include/alsa/asoundlib.h ]; then
  echo "SKIP: ALSA headers not available"
  exit 0
fi

echo "== plugin compile + ALSA null-slave load =="
if ! gcc -std=gnu11 -DPIC -fPIC -shared -Wall -Wextra -I"$HERE/src" \
     -Wl,-soname,libasound_module_pcm_vsurround.so \
     -o "$TMP/libasound_module_pcm_vsurround.so" \
     "$HERE/src/pcm_vsurround.c" "$HERE/src/vsurround_core.c" -lasound -lm; then
  echo "FAIL: plugin compile"
  exit 1
fi
if ! gcc -std=gnu11 -O2 -Wall -Wextra "$HERE/tests/test_plugin_load.c" \
     -lasound -o "$TMP/test_plugin_load"; then
  echo "FAIL: loader compile"
  exit 1
fi

cat > "$TMP/alsa.conf" <<EOF
</usr/share/alsa/alsa.conf>
pcm.vstest {
    type vsurround
    config "$TMP/vsurround.conf"
    slave.pcm "null"
}
EOF
for en in 0 1; do
  printf 'enable=%s\nwidth=1.5\nambience=0.3\n' "$en" > "$TMP/vsurround.conf"
  if ! ALSA_CONFIG_PATH="$TMP/alsa.conf" ALSA_PLUGIN_DIR="$TMP" \
       "$TMP/test_plugin_load" vstest; then
    echo "FAIL: plugin load enable=$en"
    exit 1
  fi
done
echo "== optional ALSA override config load =="
if [ -f /usr/share/alsa/alsa.conf ]; then
  if gcc -std=gnu11 -O2 -Wall -Wextra "$HERE/tests/test_config_override.c" \
       -lasound -o "$TMP/test_config_override"; then
    cp "$HERE/config/vsurround-asound.conf" "$TMP/override.conf"
    awk -v ov="$TMP/override.conf" '
      { print }
      /"~\/\.asoundrc"/ { print "\t\t\t\"" ov "\"" }
    ' /usr/share/alsa/alsa.conf > "$TMP/alsa.conf"
    if ALSA_CONFIG_PATH="$TMP/alsa.conf" "$TMP/test_config_override"; then
      :
    else
      echo "FAIL: override config check"
      exit 1
    fi
  else
    echo "SKIP: override config checker compile"
  fi
else
  echo "SKIP: host /usr/share/alsa/alsa.conf not available"
fi

echo "== control script state transitions =="
CTL="$HERE/../../addons/script/dune-features/scripts/vsurround-ctl.sh"
if [ -f "$CTL" ]; then
  : > "$TMP/plugin.so"
  cp "$HERE/config/vsurround-asound.conf" "$TMP/ctl-override-src.conf"
  export VSURROUND_CONF="$TMP/ctl-vsurround.conf"
  export VSURROUND_OVERRIDE="$TMP/ctl-override.conf"
  export VSURROUND_OVERRIDE_SRC="$TMP/ctl-override-src.conf"
  export VSURROUND_PLUGIN="$TMP/plugin.so"
  sh "$CTL" status | grep -q '^vsurround: off'
  sh "$CTL" on >/dev/null
  [ -f "$TMP/ctl-override.conf" ]
  sh "$CTL" status | grep -q '^vsurround: on'
  sh "$CTL" off >/dev/null
  [ ! -f "$TMP/ctl-override.conf" ]
  sh "$CTL" set enable=1 >/dev/null
  [ -f "$TMP/ctl-override.conf" ]
  grep -q '^enable=1$' "$TMP/ctl-vsurround.conf"
  sh "$CTL" reset >/dev/null
  [ ! -f "$TMP/ctl-override.conf" ]
  grep -q '^enable=0$' "$TMP/ctl-vsurround.conf"
  echo "control script transitions OK"
else
  echo "SKIP: vsurround-ctl.sh not found"
fi

echo "vsurround host tests: all PASS"