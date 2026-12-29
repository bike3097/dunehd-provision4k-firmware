#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# [R269] Control script for the lightweight virtual surround ALSA plugin.
#
# Usage:
#   vsurround-ctl.sh on|off|status
#   vsurround-ctl.sh on|off|reset [--restart]
#   vsurround-ctl.sh set key=value [--restart]  (width/ambience/bass_mono_hz/decor_delay_ms/gain/enable)
#   vsurround-ctl.sh reset             (defaults, disabled)
#
# Safety model: the stock ALSA configuration is never modified at install
# time. "on" copies the opt-in override template to
# /storage/.config/vsurround-asound.conf, which alsa.conf loads only when that
# file exists; "off" removes it. Kodi caches ALSA config per process, so use
# --restart (or restart Kodi/reboot) to switch immediately and reliably.

set -u

CONF="${VSURROUND_CONF:-/storage/.config/vsurround.conf}"
SAMPLE="/usr/config/vsurround.conf.sample"
OVERRIDE="${VSURROUND_OVERRIDE:-/storage/.config/vsurround-asound.conf}"
OVERRIDE_SRC="${VSURROUND_OVERRIDE_SRC:-/usr/share/vsurround/vsurround-asound.conf}"
PLUGIN="${VSURROUND_PLUGIN:-/usr/lib/alsa/libasound_module_pcm_vsurround.so}"
KODI_GUI="${VSURROUND_KODI_GUI:-/storage/.kodi/userdata/guisettings.xml}"

usage() {
  echo "Usage: $0 on|off|reset [--restart] | status | set key=value [--restart]" >&2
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
    _v=$(awk -F= '/^[[:space:]]*enable[[:space:]]*=/{v=$2; sub(/#.*/,"",v); gsub(/[[:space:]]/,"",v); print v; exit}' "$CONF")
    case "$_v" in
      1|on|true|yes) echo 1 ;;
      *) echo 0 ;;
    esac
  else
    echo 0
  fi
}

valid_number() {
  case "$1" in
    ''|*[!0-9.]*|.*|*.) return 1 ;;
    *.*.*) return 1 ;;
  esac
  return 0
}

kodi_device_status() {
  _dev="unknown"
  _covered="unknown"
  if [ -f "$KODI_GUI" ]; then
    _dev=$(sed -n 's:.*<setting id="audiooutput\.audiodevice">\(.*\)</setting>.*:\1:p' "$KODI_GUI" | head -n 1)
    [ -n "$_dev" ] || _dev="unset"
    case "$_dev" in
      ALSA:hdmi:*|ALSA:surround71:*) _covered="yes" ;;
      *) _covered="no" ;;
    esac
  fi
  echo "vsurround-kodi: device=$_dev covered=$_covered ($KODI_GUI)"
}

install_override() {
  if [ ! -f "$PLUGIN" ]; then
    echo "vsurround: plugin missing: $PLUGIN" >&2
    return 1
  fi
  if [ ! -f "$OVERRIDE_SRC" ]; then
    echo "vsurround: override template missing: $OVERRIDE_SRC" >&2
    return 1
  fi
  mkdir -p "$(dirname "$OVERRIDE")" 2>/dev/null || return 1
  cp "$OVERRIDE_SRC" "${OVERRIDE}.tmp" && chmod 644 "${OVERRIDE}.tmp" \
    && mv "${OVERRIDE}.tmp" "$OVERRIDE"
}

remove_override() {
  rm -f "$OVERRIDE" "${OVERRIDE}.tmp" 2>/dev/null || true
}

restart_kodi() {
  # Use pidof (same check as boot-trace) instead of systemctl is-active:
  # avoids D-Bus/is-active false negatives when called from inside Kodi.
  if pidof kodi.bin >/dev/null 2>&1; then
    if command -v systemctl >/dev/null 2>&1; then
      ( sleep 1; systemctl restart kodi.service >/dev/null 2>&1 ) </dev/null >/dev/null 2>&1 &
      echo "vsurround: Kodi restart scheduled (about 1s)"
    else
      echo "vsurround: systemctl missing; restart Kodi manually to apply"
    fi
  else
    echo "vsurround: Kodi is not running; change applies on next Kodi start"
  fi
}

[ $# -ge 1 ] || usage

case "$1" in
  on)
    RESTART=0
    case "${2:-}" in --restart) RESTART=1 ;; '') ;; *) usage ;; esac
    [ $# -le 2 ] || usage
    if ! install_override; then
      echo "vsurround: enable failed; stock ALSA remains active" >&2
      exit 1
    fi
    if ! update_key enable 1; then
      remove_override
      echo "vsurround: enable failed (config write); stock ALSA remains active" >&2
      exit 1
    fi
    echo "vsurround: enabled (override $OVERRIDE; restart Kodi/playback to apply)"
    [ "$RESTART" = 1 ] && restart_kodi
    ;;
  off)
    RESTART=0
    case "${2:-}" in --restart) RESTART=1 ;; '') ;; *) usage ;; esac
    [ $# -le 2 ] || usage
    remove_override
    if [ -f "$CONF" ]; then
      update_key enable 0 || exit 1
    fi
    echo "vsurround: disabled (stock ALSA restored; restart Kodi to reload config)"
    [ "$RESTART" = 1 ] && restart_kodi
    ;;
  reset)
    RESTART=0
    case "${2:-}" in --restart) RESTART=1 ;; '') ;; *) usage ;; esac
    [ $# -le 2 ] || usage
    remove_override
    mkdir -p "$(dirname "$CONF")" 2>/dev/null || true
    if [ -f "$SAMPLE" ]; then
      cp "$SAMPLE" "$CONF" || { echo "vsurround: reset failed (config write)" >&2; exit 1; }
    else
      printf '%s\n' 'enable=0' 'width=1.45' 'ambience=0.30' \
        'bass_mono_hz=180' 'decor_delay_ms=0.35' 'gain=0.95' > "$CONF" || {
          echo "vsurround: reset failed (config write)" >&2
          exit 1
        }
    fi
    echo "vsurround: reset to defaults (disabled, override removed)"
    [ "$RESTART" = 1 ] && restart_kodi
    ;;
  status)
    [ $# -eq 1 ] || usage
    _state="off"
    if [ -f "$OVERRIDE" ] && [ "$(current_enable)" = "1" ]; then
      _state="on"
    fi
    _plug="missing"
    [ -f "$PLUGIN" ] && _plug="present"
    _ov="absent"
    [ -f "$OVERRIDE" ] && _ov="present"
    echo "vsurround: $_state (plugin $_plug, override $_ov, config $CONF)"
    kodi_device_status
    [ -f "$CONF" ] && sed -n '/^[[:space:]]*#/!p' "$CONF"
    ;;
  set)
    RESTART=0
    case "$#" in
      2) ;;
      3)
        if [ "$3" = "--restart" ]; then
          RESTART=1
        else
          usage
        fi
        ;;
      *) usage ;;
    esac
    _key=${2%%=*}
    _val=${2#*=}
    [ "$_key" != "$2" ] || usage
    case "$_key" in
      enable)
        case "$_val" in
          1|on|true|yes)
            install_override || exit 1
            if ! update_key enable 1; then
              remove_override
              echo "vsurround: enable failed (config write); stock ALSA remains active" >&2
              exit 1
            fi
            echo "vsurround: enabled (config $CONF; restart Kodi/playback to apply)"
            ;;
          0|off|false|no)
            remove_override
            if [ -f "$CONF" ]; then
              update_key enable 0 || exit 1
            fi
            echo "vsurround: disabled (stock ALSA restored; restart Kodi/playback to apply)"
            ;;
          *) usage ;;
        esac
        ;;
      width|ambience|bass_mono_hz|decor_delay_ms|gain)
        valid_number "$_val" || usage
        update_key "$_key" "$_val" || exit 1
        echo "vsurround: set $_key=$_val (config $CONF; restart Kodi/playback to apply)"
        ;;
      *) usage ;;
    esac
    [ "$RESTART" = 1 ] && restart_kodi
    ;;
  *)
    usage
    ;;
esac
exit 0