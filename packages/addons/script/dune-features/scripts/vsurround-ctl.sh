#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# [R269] Control script for the lightweight virtual surround ALSA plugin.
#
# Usage:
#   vsurround-ctl.sh on|off|reset [--restart]
#   vsurround-ctl.sh status
#   vsurround-ctl.sh restart
#   vsurround-ctl.sh set key=value [--restart]   (width/ambience/bass_mono_hz/decor_delay_ms/gain/enable)
#   vsurround-ctl.sh preset [light|standard|strong] [--restart]
#
# Safety model: the stock ALSA configuration is never modified at install
# time. "on" copies the opt-in override template to
# /storage/.config/vsurround-asound.conf, which alsa.conf loads only when that
# file exists; "off" removes it. Before enabling, the script checks Kodi's
# audiooutput.audiodevice (must be ALSA:hdmi / ALSA:surround71) and
# audiooutput.channels (must be 2.0) because the override only wraps those
# devices and 3..8 channel PCM is passed through bit-exact.
# Kodi caches ALSA config per process, so use --restart (or restart Kodi/reboot)
# to switch immediately and reliably.

set -u

CONF="${VSURROUND_CONF:-/storage/.config/vsurround.conf}"
SAMPLE="/usr/config/vsurround.conf.sample"
OVERRIDE="${VSURROUND_OVERRIDE:-/storage/.config/vsurround-asound.conf}"
OVERRIDE_SRC="${VSURROUND_OVERRIDE_SRC:-/usr/share/vsurround/vsurround-asound.conf}"
PLUGIN="${VSURROUND_PLUGIN:-/usr/lib/alsa/libasound_module_pcm_vsurround.so}"
KODI_GUI="${VSURROUND_KODI_GUI:-/storage/.kodi/userdata/guisettings.xml}"

usage() {
  echo "Usage: $0 on|off|reset [--restart] | status | set key=value [--restart] | preset [light|standard|strong] [--restart]" >&2
  exit 2
}

ensure_conf() {
  if [ ! -f "$CONF" ]; then
    mkdir -p "$(dirname "$CONF")" 2>/dev/null || true
    if [ -f "$SAMPLE" ]; then
      cp "$SAMPLE" "$CONF"
    else
      cat > "$CONF" <<'EOC'
enable=0
width=2.00
ambience=0.70
bass_mono_hz=180
decor_delay_ms=14.0
gain=0.90
EOC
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

config_get() {
  [ -f "$CONF" ] || return 0
  awk -v k="$1" '
    $0 ~ "^[[:space:]]*" k "[[:space:]]*=" {
      v = $0
      sub(/^[^=]*=/, "", v)
      sub(/#.*/, "", v)
      gsub(/[[:space:]]/, "", v)
      print v
      exit
    }
  ' "$CONF"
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

kodi_audio_state() {
  KODI_DEV="unknown"
  KODI_CH_LABEL="unknown"
  KODI_COVERED="unknown"
  KODI_REASON="no-guisettings"
  if [ -f "$KODI_GUI" ]; then
    _kd=$(sed -n 's|.*<setting id="audiooutput\.audiodevice"[^>]*>\([^<]*\)</setting>.*|\1|p' "$KODI_GUI" | head -n 1)
    if [ -z "$_kd" ]; then
      _kd=$(sed -n 's|.*<setting id="audiooutput\.audiodevice"[^>]*value="\([^"]*\)".*|\1|p' "$KODI_GUI" | head -n 1)
    fi
    _kc=$(sed -n 's|.*<setting id="audiooutput\.channels"[^>]*>\([^<]*\)</setting>.*|\1|p' "$KODI_GUI" | head -n 1)
    if [ -z "$_kc" ]; then
      _kc=$(sed -n 's|.*<setting id="audiooutput\.channels"[^>]*value="\([^"]*\)".*|\1|p' "$KODI_GUI" | head -n 1)
    fi
    [ -n "$_kd" ] || _kd="unset"
    KODI_DEV="$_kd"
    case "$_kc" in
      1) KODI_CH_LABEL="2.0" ;;
      "") KODI_CH_LABEL="2.0" ;;
      *) KODI_CH_LABEL="not-2.0($_kc)" ;;
    esac
    _dev_ok=0
    case "$_kd" in
      ALSA:hdmi:*|ALSA:surround71:*) _dev_ok=1 ;;
    esac
    _ch_ok=0
    case "$_kc" in
      ""|1) _ch_ok=1 ;;
    esac
    if [ "$_dev_ok" = 1 ] && [ "$_ch_ok" = 1 ]; then
      KODI_COVERED="yes"
      KODI_REASON=""
    elif [ "$_dev_ok" = 1 ]; then
      KODI_COVERED="no"
      KODI_REASON="channels"
    else
      KODI_COVERED="no"
      KODI_REASON="device"
    fi
  fi
}

kodi_device_status() {
  kodi_audio_state
  echo "vsurround-kodi: device=$KODI_DEV covered=$KODI_COVERED channels=$KODI_CH_LABEL ($KODI_GUI)"
  case "$KODI_REASON" in
    device)
      echo "vsurround-hint: Kodi 输出设备不在覆盖范围；虚拟环绕只包装 ALSA:hdmi / ALSA:surround71（当前 $KODI_DEV）"
      ;;
    channels)
      echo "vsurround-hint: Kodi 声道设置为 $KODI_CH_LABEL（非 2.0）；3..8 声道 PCM 会直通不处理，请设为 2.0"
      ;;
    no-guisettings)
      echo "vsurround-hint: 未找到 $KODI_GUI，无法确认 Kodi 输出；开启前请确认使用 hdmi/surround71 2.0"
      ;;
  esac
}

check_can_enable() {
  kodi_audio_state
  if [ "$KODI_COVERED" = "no" ]; then
    echo "vsurround: 无法开启虚拟环绕：Kodi 当前输出不在覆盖范围（device=$KODI_DEV channels=$KODI_CH_LABEL）" >&2
    case "$KODI_REASON" in
      device)
        echo "vsurround: 请将 Kodi 音频输出设为 hdmi 或 surround71（或恢复音频自愈默认）后重试" >&2
        ;;
      channels)
        echo "vsurround: 请将 Kodi 声道数设为 2.0（当前 $KODI_CH_LABEL）；3..8 声道 PCM 会直通不处理虚拟环绕" >&2
        ;;
    esac
    echo "vsurround: cannot enable: Kodi output is not covered (device=$KODI_DEV channels=$KODI_CH_LABEL)" >&2
    return 1
  fi
  if [ "$KODI_COVERED" = "unknown" ]; then
    echo "vsurround: warning: Kodi 音频配置未知（无 guisettings.xml），已继续开启；重启后请用 status 确认 covered=yes" >&2
  fi
  return 0
}

preset_values() {
  case "$1" in
    light)
      P_WIDTH="1.50"; P_AMB="0.35"; P_BASS="180"; P_DELAY="8.0"; P_GAIN="0.95" ;;
    standard)
      P_WIDTH="2.00"; P_AMB="0.70"; P_BASS="180"; P_DELAY="14.0"; P_GAIN="0.90" ;;
    strong)
      P_WIDTH="2.00"; P_AMB="1.00"; P_BASS="180"; P_DELAY="18.0"; P_GAIN="0.86" ;;
    *)
      return 1 ;;
  esac
  return 0
}

# [R279] beta119 and earlier wrote the old conservative preset tuples to
# /storage/.config/vsurround.conf. /storage survives an OTA, so upgrade exact
# legacy tuples to the new, clearly audible presets before any command runs.
# User-modified custom values are left untouched.
migrate_legacy_preset() {
  [ -f "$CONF" ] || return 0
  _w=$(config_get width)
  _a=$(config_get ambience)
  _b=$(config_get bass_mono_hz)
  _d=$(config_get decor_delay_ms)
  _g=$(config_get gain)
  [ -n "$_w" ] && [ -n "$_a" ] && [ -n "$_b" ] && [ -n "$_d" ] && [ -n "$_g" ] || return 0
  for _p in light standard strong; do
    case "$_p" in
      light)    _lw="1.20"; _la="0.15"; _ld="0.25"; _lg="0.98" ;;
      standard) _lw="1.45"; _la="0.30"; _ld="0.35"; _lg="0.95" ;;
      strong)   _lw="1.75"; _la="0.45"; _ld="0.45"; _lg="0.92" ;;
    esac
    if awk -v w="$_w" -v a="$_a" -v b="$_b" -v d="$_d" -v g="$_g" \
         -v lw="$_lw" -v la="$_la" -v ld="$_ld" -v lg="$_lg" '
         BEGIN {
           if (b != 180) exit 1
           e = 1e-6
           exit !((w-lw < e && lw-w < e) && (a-la < e && la-a < e) &&
                  (d-ld < e && ld-d < e) && (g-lg < e && lg-g < e))
         }'; then
      preset_values "$_p" || return 0
      update_key width "$P_WIDTH" || return 0
      update_key ambience "$P_AMB" || return 0
      update_key bass_mono_hz "$P_BASS" || return 0
      update_key decor_delay_ms "$P_DELAY" || return 0
      update_key gain "$P_GAIN" || return 0
      return 0
    fi
  done
  return 0
}

current_preset() {
  if [ ! -f "$CONF" ]; then
    echo "standard"
    return
  fi
  _w=$(config_get width)
  _a=$(config_get ambience)
  _b=$(config_get bass_mono_hz)
  _d=$(config_get decor_delay_ms)
  _g=$(config_get gain)
  for _p in light standard strong; do
    preset_values "$_p" || continue
    if awk -v w="$_w" -v a="$_a" -v b="$_b" -v d="$_d" -v g="$_g" \
         -v pw="$P_WIDTH" -v pa="$P_AMB" -v pb="$P_BASS" -v pd="$P_DELAY" -v pg="$P_GAIN" '
         BEGIN {
           if (w == "" || a == "" || b == "" || d == "" || g == "") exit 1
           e = 1e-6
           exit !((w-pw < e && pw-w < e) && (a-pa < e && pa-a < e) &&
                  (b-pb < e && pb-b < e) && (d-pd < e && pd-d < e) &&
                  (g-pg < e && pg-g < e))
         }'; then
      echo "$_p"
      return
    fi
  done
  echo "custom"
}

apply_preset() {
  _name="$1"
  preset_values "$_name" || return 2
  ensure_conf
  update_key width "$P_WIDTH" || return 1
  update_key ambience "$P_AMB" || return 1
  update_key bass_mono_hz "$P_BASS" || return 1
  update_key decor_delay_ms "$P_DELAY" || return 1
  update_key gain "$P_GAIN" || return 1
  return 0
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
    # [R276] Run the restart from a transient systemd timer unit outside the
    # kodi.service cgroup. Calling systemctl restart directly from inside the
    # Kodi cgroup gets the client SIGTERM'd by its own stop job (and restart was
    # issued while dune-control's modal menu was still active, so Kodi killed
    # the Python script after 5s and then hung in teardown until TimeoutStopSec).
    if command -v systemd-run >/dev/null 2>&1; then
      _sr_unit="vsurround-restart-$$"
      if systemd-run --quiet --collect --unit="$_sr_unit" --on-active=2s \
           --timer-property=AccuracySec=100ms \
           /usr/bin/systemctl restart kodi.service >/dev/null 2>&1; then
        echo "vsurround: Kodi restart scheduled (about 2s, detached)"
        return 0
      fi
    fi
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
migrate_legacy_preset || true

case "$1" in
  restart)
    [ $# -eq 1 ] || usage
    restart_kodi
    exit 0
    ;;
  on)
    RESTART=0
    case "${2:-}" in --restart) RESTART=1 ;; '') ;; *) usage ;; esac
    [ $# -le 2 ] || usage
    check_can_enable || exit 1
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
      printf '%s\n' 'enable=0' 'width=2.00' 'ambience=0.70' \
        'bass_mono_hz=180' 'decor_delay_ms=14.0' 'gain=0.90' > "$CONF" || {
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
    echo "vsurround-preset: $(current_preset) width=$(config_get width) ambience=$(config_get ambience) bass_mono_hz=$(config_get bass_mono_hz) decor_delay_ms=$(config_get decor_delay_ms) gain=$(config_get gain)"
    [ -f "$CONF" ] && sed -n '/^[[:space:]]*#/!p' "$CONF"
    ;;
  preset)
    RESTART=0
    if [ $# -eq 1 ]; then
      echo "vsurround: preset=$(current_preset) width=$(config_get width) ambience=$(config_get ambience) bass_mono_hz=$(config_get bass_mono_hz) decor_delay_ms=$(config_get decor_delay_ms) gain=$(config_get gain)"
      exit 0
    fi
    case "$#" in
      2) _name="$2" ;;
      3)
        if [ "$3" = "--restart" ]; then
          RESTART=1
        else
          usage
        fi
        _name="$2"
        ;;
      *) usage ;;
    esac
    if ! preset_values "$_name"; then
      usage
    fi
    apply_preset "$_name" || {
      echo "vsurround: preset failed (config write)" >&2
      exit 1
    }
    echo "vsurround: preset=$_name applied (width=$P_WIDTH ambience=$P_AMB; config $CONF)"
    [ "$RESTART" = 1 ] && restart_kodi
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
            check_can_enable || exit 1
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
