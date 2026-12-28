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
echo "vsurround host tests: all PASS"