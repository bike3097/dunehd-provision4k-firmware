#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# [R269] Control script for the lightweight virtual surround ALSA plugin.
#
# Usage:
#   vsurround-ctl.sh on|off|status
#   vsurround-ctl.sh set key=value     (width/ambience/bass_mono_hz/decor_delay_ms/gain)
#   vsurround-ctl.sh reset             (defaults, disabled)
#
# The config file is read by the ALSA plugin when the PCM device is prepared;
# restart Kodi playback or Kodi itself to apply a change.

set -u

CONF="${VSURROUND_CONF:-/storage/.config/vsurround.conf}"
SAMPLE="/usr/config/vsurround.conf.sample"
PLUGIN="/usr/lib/alsa/libasound_module_pcm_vsurround.so"

usage() {
  echo "Usage: $0 on|off|status|reset|set key=value" >&2
  exit 2
}

ensure_conf() {
  if [ ! -f "$CONF" ]; then
    mkdir -p "$(dirname "$CONF")" 2>/dev/null || true
    if [ -f "$SAMPLE" ]; then
      cp "$SAMPLE" "$CONF"
    else
      cat > "$CONF" <<'EOF'
enable=0
width=1.45
ambience=0.30
bass_mono_hz=180
decor_delay_ms=0.35
gain=0.95
EOF
    fi
  fi
}

update_key() {
  _k="$1"
  _v="$2"
  ensure_conf
  awk -v k="$_k" -v v="$_v" '
    BEGIN { done = 0 }
    $0 ~ "^[[:space:]]*" k "[[:space:]]*=" {
      print k "=" v
      done = 1
      next
    }
    { print }
    END { if (!done) print k "=" v }
  ' "$CONF" > "${CONF}.tmp" && mv "${CONF}.tmp" "$CONF"
}

current_enable() {
  if [ -f "$CONF" ]; then
    _v=$(awk -F= '/^[[:space:]]*enable[[:space:]]*=/{gsub(/[[:space:]]/,"",$2); print $2; exit}' "$CONF")
    case "$_v" in
      1|on|true|yes) echo 1 ;;
      *) echo 0 ;;
    esac
  else
    echo 0
  fi
}

[ $# -ge 1 ] || usage

case "$1" in
  on)
    update_key enable 1
    echo "vsurround: enabled (config $CONF; restart Kodi/playback to apply)"
    ;;
  off)
    if [ -f "$CONF" ]; then
      update_key enable 0
    fi
    echo "vsurround: disabled (config $CONF; restart Kodi/playback to apply)"
    ;;
  reset)
    if [ -f "$SAMPLE" ]; then
      cp "$SAMPLE" "$CONF"
    else
      printf '%s\n' 'enable=0' 'width=1.45' 'ambience=0.30' \
        'bass_mono_hz=180' 'decor_delay_ms=0.35' 'gain=0.95' > "$CONF"
    fi
    echo "vsurround: reset to defaults (disabled, config $CONF)"
    ;;
  status)
    _state="off"
    [ "$(current_enable)" = "1" ] && _state="on"
    _plug="missing"
    [ -f "$PLUGIN" ] && _plug="present"
    echo "vsurround: $_state (plugin $_plug, config $CONF)"
    [ -f "$CONF" ] && sed -n '/^[[:space:]]*#/!p' "$CONF"
    ;;
  set)
    [ $# -eq 2 ] || usage
    _key=${2%%=*}
    _val=${2#*=}
    [ "$_key" != "$2" ] || usage
    case "$_key" in
      enable)
        case "$_val" in 0|1|on|off|true|false|yes|no) ;; *) usage ;; esac
        ;;
      width|ambience|bass_mono_hz|decor_delay_ms|gain)
        case "$_val" in ''|*[!0-9.]*) usage ;; esac
        ;;
      *) usage ;;
    esac
    update_key "$_key" "$_val"
    echo "vsurround: set $_key=$_val (config $CONF)"
    ;;
  *)
    usage
    ;;
esac
exit 0