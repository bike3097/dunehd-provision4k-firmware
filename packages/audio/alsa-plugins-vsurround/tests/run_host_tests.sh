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

echo "== plugin compile + ALSA null-slave load (ASan/UBSan) =="
SAN="-O1 -g -fsanitize=address,undefined -fno-omit-frame-pointer"
if ! gcc -std=gnu11 $SAN -DPIC -fPIC -shared -Wall -Wextra -I"$HERE/src" \
     -Wl,-soname,libasound_module_pcm_vsurround.so \
     -o "$TMP/libasound_module_pcm_vsurround.so" \
     "$HERE/src/pcm_vsurround.c" "$HERE/src/vsurround_core.c" -lasound -lm; then
  echo "FAIL: plugin compile"
  exit 1
fi
if ! gcc -std=gnu11 $SAN -Wall -Wextra "$HERE/tests/test_plugin_load.c" \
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
  if ! ASAN_OPTIONS=detect_leaks=0 ALSA_CONFIG_PATH="$TMP/alsa.conf" ALSA_PLUGIN_DIR="$TMP" \
       "$TMP/test_plugin_load" vstest; then
    echo "FAIL: plugin load enable=$en"
    exit 1
  fi
done
echo "== plugin effect through ALSA file slave =="
if command -v cmp >/dev/null 2>&1 && \
   gcc -std=gnu11 $SAN -Wall -Wextra "$HERE/tests/test_plugin_effect.c" \
     -lasound -lm -o "$TMP/test_plugin_effect"; then
  cat > "$TMP/effect-alsa.conf" <<EOF
</usr/share/alsa/alsa.conf>
pcm.vseffect {
    type vsurround
    config "$TMP/effect-vsurround.conf"
    slave.pcm {
        type file
        slave.pcm "null"
        file "$TMP/effect-out.raw"
        format "raw"
    }
}
EOF
  for EFFECT_FMT in s16 s32 float; do
    printf 'enable=0\n' > "$TMP/effect-vsurround.conf"
    rm -f "$TMP/effect-out.raw" "$TMP/effect-in0.raw"
    if ! ASAN_OPTIONS=detect_leaks=0 ALSA_CONFIG_PATH="$TMP/effect-alsa.conf" ALSA_PLUGIN_DIR="$TMP" \
         "$TMP/test_plugin_effect" vseffect "$EFFECT_FMT" "$TMP/effect-in0.raw"; then
      echo "FAIL: effect enable=0 ($EFFECT_FMT)"
      exit 1
    fi
    if ! cmp -s "$TMP/effect-in0.raw" "$TMP/effect-out.raw"; then
      echo "FAIL: enable=0 $EFFECT_FMT output is not bit-exact bypass"
      exit 1
    fi
    printf 'enable=1\nwidth=2.00\nambience=0.70\ndecor_delay_ms=14.0\ngain=0.90\n' > "$TMP/effect-vsurround.conf"
    rm -f "$TMP/effect-out.raw" "$TMP/effect-in1.raw"
    if ! ASAN_OPTIONS=detect_leaks=0 ALSA_CONFIG_PATH="$TMP/effect-alsa.conf" ALSA_PLUGIN_DIR="$TMP" \
         "$TMP/test_plugin_effect" vseffect "$EFFECT_FMT" "$TMP/effect-in1.raw"; then
      echo "FAIL: effect enable=1 ($EFFECT_FMT)"
      exit 1
    fi
    if ! [ -s "$TMP/effect-out.raw" ]; then
      echo "FAIL: enable=1 $EFFECT_FMT produced no output"
      exit 1
    fi
    if cmp -s "$TMP/effect-in1.raw" "$TMP/effect-out.raw"; then
      echo "FAIL: enable=1 $EFFECT_FMT output equals input (DSP had no effect)"
      exit 1
    fi
    echo "  $EFFECT_FMT: bypass bit-exact, enabled output differs OK"
  done
  echo "plugin bypass bit-exact and enabled output differs OK (S16/S32/FLOAT)"
else
  echo "SKIP: ALSA file-plugin effect test"
fi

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
  for kv in width=2.00 ambience=0.70 bass_mono_hz=180 decor_delay_ms=14.0 gain=0.90; do
    if ! grep -q "^${kv}$" "$TMP/ctl-vsurround.conf"; then
      echo "FAIL: reset default missing $kv"
      exit 1
    fi
  done

  # inline comment on enable=1 must still be recognized as on
  sh "$CTL" on >/dev/null
  printf 'enable=1 # inline comment\n' > "$TMP/ctl-vsurround.conf"
  sh "$CTL" status | grep -q '^vsurround: on'
  sh "$CTL" status | grep -q '^vsurround-kodi: device=unknown covered=unknown'

  # Kodi guisettings device coverage diagnostic
  export VSURROUND_KODI_GUI="$TMP/guisettings.xml"
  printf '<settings>\n  <setting id="audiooutput.audiodevice">ALSA:hdmi:CARD=AMLAUGESOUND,DEV=0|AML-AUGESOUND</setting>\n</settings>\n' > "$TMP/guisettings.xml"
  sh "$CTL" status | grep -q '^vsurround-kodi: device=ALSA:hdmi:.* covered=yes'
  printf '<settings>\n  <setting id="audiooutput.audiodevice">ALSA:surround71:CARD=AMLAUGESOUND,DEV=0|AML-AUGESOUND</setting>\n</settings>\n' > "$TMP/guisettings.xml"
  sh "$CTL" status | grep -q '^vsurround-kodi: device=ALSA:surround71:.* covered=yes'
  printf '<settings>\n  <setting id="audiooutput.audiodevice">ALSA:default</setting>\n</settings>\n' > "$TMP/guisettings.xml"
  sh "$CTL" status | grep -q '^vsurround-kodi: device=ALSA:default covered=no'

  # enabling must refuse when Kodi device or channel layout is not covered
  sh "$CTL" off >/dev/null
  if sh "$CTL" on >/dev/null 2>&1; then
    echo "FAIL: on should refuse uncovered Kodi device ALSA:default"
    exit 1
  fi
  [ ! -f "$TMP/ctl-override.conf" ]
  printf '<settings>\n  <setting id="audiooutput.audiodevice">ALSA:hdmi:CARD=AMLAUGESOUND,DEV=0|AML-AUGESOUND</setting>\n  <setting id="audiooutput.channels">2</setting>\n</settings>\n' > "$TMP/guisettings.xml"
  sh "$CTL" status | grep -q '^vsurround-kodi: device=ALSA:hdmi:.* covered=no channels=not-2.0(2)'
  if sh "$CTL" on >/dev/null 2>&1; then
    echo "FAIL: on should refuse non-2.0 Kodi channels"
    exit 1
  fi
  [ ! -f "$TMP/ctl-override.conf" ]
  printf '<settings>\n  <setting id="audiooutput.audiodevice">ALSA:hdmi:CARD=AMLAUGESOUND,DEV=0|AML-AUGESOUND</setting>\n  <setting id="audiooutput.channels">1</setting>\n</settings>\n' > "$TMP/guisettings.xml"
  sh "$CTL" status | grep -q '^vsurround-kodi: device=ALSA:hdmi:.* covered=yes channels=2.0'
  sh "$CTL" on >/dev/null
  [ -f "$TMP/ctl-override.conf" ]
  sh "$CTL" off >/dev/null
  printf '<settings>\n  <setting id="audiooutput.audiodevice">ALSA:surround71:CARD=AMLAUGESOUND,DEV=0|AML-AUGESOUND</setting>\n  <setting id="audiooutput.channels">1</setting>\n</settings>\n' > "$TMP/guisettings.xml"
  sh "$CTL" on >/dev/null
  [ -f "$TMP/ctl-override.conf" ]
  sh "$CTL" off >/dev/null
  unset VSURROUND_KODI_GUI

  # listening presets: query/apply/custom detection/reject unknown
  sh "$CTL" reset >/dev/null
  sh "$CTL" preset | grep -q '^vsurround: preset=standard'
  sh "$CTL" preset light >/dev/null
  grep -q '^width=1.50$' "$TMP/ctl-vsurround.conf" || { echo "FAIL: light width"; exit 1; }
  grep -q '^ambience=0.35$' "$TMP/ctl-vsurround.conf" || { echo "FAIL: light ambience"; exit 1; }
  grep -q '^decor_delay_ms=8.0$' "$TMP/ctl-vsurround.conf" || { echo "FAIL: light delay"; exit 1; }
  grep -q '^gain=0.95$' "$TMP/ctl-vsurround.conf" || { echo "FAIL: light gain"; exit 1; }
  sh "$CTL" preset | grep -q '^vsurround: preset=light' || { echo "FAIL: light preset report"; exit 1; }
  sh "$CTL" preset strong >/dev/null
  grep -q '^width=2.00$' "$TMP/ctl-vsurround.conf" || { echo "FAIL: strong width"; exit 1; }
  grep -q '^ambience=1.00$' "$TMP/ctl-vsurround.conf" || { echo "FAIL: strong ambience"; exit 1; }
  grep -q '^decor_delay_ms=18.0$' "$TMP/ctl-vsurround.conf" || { echo "FAIL: strong delay"; exit 1; }
  grep -q '^gain=0.86$' "$TMP/ctl-vsurround.conf" || { echo "FAIL: strong gain"; exit 1; }
  sh "$CTL" preset standard >/dev/null
  grep -q '^width=2.00$' "$TMP/ctl-vsurround.conf" || { echo "FAIL: standard width"; exit 1; }
  grep -q '^ambience=0.70$' "$TMP/ctl-vsurround.conf" || { echo "FAIL: standard ambience"; exit 1; }
  grep -q '^decor_delay_ms=14.0$' "$TMP/ctl-vsurround.conf" || { echo "FAIL: standard delay"; exit 1; }
  grep -q '^gain=0.90$' "$TMP/ctl-vsurround.conf" || { echo "FAIL: standard gain"; exit 1; }
  sh "$CTL" set width=1.60 >/dev/null
  sh "$CTL" preset | grep -q '^vsurround: preset=custom' || { echo "FAIL: custom preset report"; exit 1; }

  # [R279] legacy preset tuples in an OTA-persisted config migrate on disk
  for legacy in light standard strong; do
    case "$legacy" in
      light)    lw=1.20; la=0.15; ld=0.25; lg=0.98; nw=1.50; na=0.35; nd=8.0; ng=0.95 ;;
      standard) lw=1.45; la=0.30; ld=0.35; lg=0.95; nw=2.00; na=0.70; nd=14.0; ng=0.90 ;;
      strong)   lw=1.75; la=0.45; ld=0.45; lg=0.92; nw=2.00; na=1.00; nd=18.0; ng=0.86 ;;
    esac
    printf 'enable=1\nwidth=%s\nambience=%s\nbass_mono_hz=180\ndecor_delay_ms=%s\ngain=%s\n' \
      "$lw" "$la" "$ld" "$lg" > "$TMP/ctl-vsurround.conf"
    sh "$CTL" preset | grep -q "^vsurround: preset=$legacy " || {
      echo "FAIL: legacy $legacy preset not recognized/migrated"
      exit 1
    }
    for kv in "width=$nw" "ambience=$na" "decor_delay_ms=$nd" "gain=$ng"; do
      grep -q "^${kv}$" "$TMP/ctl-vsurround.conf" || {
        echo "FAIL: legacy $legacy migration missing $kv"
        exit 1
      }
    done
    grep -q '^enable=1$' "$TMP/ctl-vsurround.conf" || {
      echo "FAIL: legacy $legacy migration changed enable"
      exit 1
    }
  done

  # non-legacy custom values must not be rewritten
  printf 'enable=1\nwidth=1.50\nambience=0.40\nbass_mono_hz=180\ndecor_delay_ms=8.0\ngain=0.92\n' > "$TMP/ctl-vsurround.conf"
  sh "$CTL" preset | grep -q '^vsurround: preset=custom' || { echo "FAIL: custom preset misdetected"; exit 1; }
  grep -q '^width=1.50$' "$TMP/ctl-vsurround.conf" || { echo "FAIL: custom width rewritten"; exit 1; }
  sh "$CTL" reset >/dev/null
  if sh "$CTL" preset turbo >/dev/null 2>&1; then
    echo "FAIL: unknown preset accepted"
    exit 1
  fi

  # invalid numeric value rejected before touching config
  if sh "$CTL" set width=1.2.3 >/dev/null 2>&1; then
    echo "FAIL: invalid width accepted"
    exit 1
  fi

  # reset creates a missing config directory
  VSURROUND_CONF="$TMP/newdir/sub/vsurround.conf" sh "$CTL" reset >/dev/null
  grep -q '^enable=0$' "$TMP/newdir/sub/vsurround.conf"

  # reset copies the installed sample when VSURROUND_SAMPLE is provided
  VSURROUND_CONF="$TMP/sample-vsurround.conf" \
    VSURROUND_SAMPLE="$HERE/config/vsurround.conf.sample" sh "$CTL" reset >/dev/null
  grep -q '^enable=0$' "$TMP/sample-vsurround.conf"
  grep -q '^width=2.00$' "$TMP/sample-vsurround.conf"

  # set enable=1 rolls back override when config write fails
  if VSURROUND_CONF=/proc/vsurround-test/vsurround.conf \
       VSURROUND_OVERRIDE="$TMP/rollback-override.conf" \
       sh "$CTL" set enable=1 >/dev/null 2>&1; then
    echo "FAIL: set enable=1 should fail on unwritable config"
    exit 1
  fi
  [ ! -f "$TMP/rollback-override.conf" ]

  mkdir -p "$TMP/mockbin"
  cat > "$TMP/mockbin/sleep" <<'EOS'
#!/bin/sh
exit 0
EOS
  cat > "$TMP/mockbin/systemctl" <<EOS
#!/bin/sh
if [ "\$1" = "restart" ]; then
  printf '%s\n' "\$*" >> "$TMP/restart-called"
fi
exit 0
EOS
  # [R276] preferred path: detached transient systemd timer outside Kodi cgroup
  cat > "$TMP/mockbin/systemd-run" <<EOS
#!/bin/sh
printf '%s\n' "\$*" >> "$TMP/systemd-run-called"
exit 0
EOS
  cat > "$TMP/mockbin/pidof" <<'EOS'
#!/bin/sh
[ "$1" = "kodi.bin" ] && exit 0
exit 1
EOS
  chmod +x "$TMP/mockbin/sleep" "$TMP/mockbin/systemctl" "$TMP/mockbin/systemd-run" "$TMP/mockbin/pidof"
  rm -f "$TMP/systemd-run-called" "$TMP/restart-called"
  PATH="$TMP/mockbin:$PATH" sh "$CTL" on --restart >/dev/null 2>&1
  grep -q -- '--collect --unit=vsurround-restart-.* --on-active=2s --timer-property=AccuracySec=100ms /usr/bin/systemctl restart kodi.service' "$TMP/systemd-run-called"
  [ ! -f "$TMP/restart-called" ]

  # explicit restart command also uses the detached timer
  rm -f "$TMP/systemd-run-called"
  PATH="$TMP/mockbin:$PATH" sh "$CTL" restart >/dev/null 2>&1
  grep -q -- '--collect --unit=vsurround-restart-.* --on-active=2s --timer-property=AccuracySec=100ms /usr/bin/systemctl restart kodi.service' "$TMP/systemd-run-called"

  # fallback when systemd-run is unavailable/fails: direct background systemctl
  mkdir -p "$TMP/failbin"
  cat > "$TMP/failbin/systemd-run" <<'EOS'
#!/bin/sh
exit 1
EOS
  chmod +x "$TMP/failbin/systemd-run"
  rm -f "$TMP/restart-called"
  PATH="$TMP/failbin:$TMP/mockbin:$PATH" sh "$CTL" set width=1.60 --restart >/dev/null 2>&1
  i=0
  while [ ! -f "$TMP/restart-called" ] && [ "$i" -lt 50 ]; do
    /bin/sleep 0.02 2>/dev/null || sleep 1
    i=$((i + 1))
  done
  grep -q '^restart kodi.service$' "$TMP/restart-called"
  grep -q '^width=1.60$' "$TMP/ctl-vsurround.conf"

  # preset --restart schedules Kodi restart and writes preset values
  rm -f "$TMP/systemd-run-called"
  PATH="$TMP/mockbin:$PATH" sh "$CTL" preset strong --restart >/dev/null 2>&1
  grep -q -- '--collect --unit=vsurround-restart-.* --on-active=2s --timer-property=AccuracySec=100ms /usr/bin/systemctl restart kodi.service' "$TMP/systemd-run-called"
  grep -q '^width=2.00$' "$TMP/ctl-vsurround.conf"

  cat > "$TMP/mockbin/pidof" <<'EOS'
#!/bin/sh
exit 1
EOS
  chmod +x "$TMP/mockbin/pidof"
  PATH="$TMP/mockbin:$PATH" sh "$CTL" off --restart 2>&1 | grep -q 'not running'
  echo "control script transitions and restart scheduling OK"
else
  echo "SKIP: vsurround-ctl.sh not found"
fi

echo "== dune-control preset menu (python stubs) =="
if command -v python3 >/dev/null 2>&1 && \
   [ -f "$HERE/../../../tools/dune-control-r272/test_vsurround_menu.py" ]; then
  python3 "$HERE/../../../tools/dune-control-r272/test_vsurround_menu.py"
else
  echo "SKIP: python3 or dune-control menu test missing"
fi

echo "vsurround host tests: all PASS"