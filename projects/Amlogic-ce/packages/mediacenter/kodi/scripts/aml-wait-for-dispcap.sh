#!/bin/sh

# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2020-present Team CoreELEC (https://coreelec.org)

WAIT=1
TIMEOUT=90
SYSTEMDISPCAP="/sys/class/amhdmitx/amhdmitx0/disp_cap"
USERDIR="/storage/.kodi/userdata"
USERDISPCAP="$USERDIR/disp_cap"
USERDISPADD="$USERDIR/disp_add"
TMPDISPADD="/run/disp_add"
PENDING_MARKER="/run/kodi-dispcap-pending"

# [R164] 清除上次启动可能残留的 EDID 缺失标记
rm -f "$PENDING_MARKER"

START=0
TIMEWAITED=0
if (! grep -q '[^[:space:]]' "$USERDISPCAP" 2> /dev/null); then
  while (! grep -q '[^[:space:]]' "$SYSTEMDISPCAP" 2> /dev/null) && [ $TIMEWAITED -le $TIMEOUT ]; do
    if [ $START -eq 0 ];then
      echo "Display not ready. No disp_cap."
      START=1
    fi
    sleep "$WAIT"
    TIMEWAITED=$(( TIMEWAITED + WAIT ))
  done
  if [ $TIMEWAITED -ge $TIMEOUT ] && ! grep -q '[^[:space:]]' "$SYSTEMDISPCAP" 2> /dev/null; then
    echo "Timeout: Display still not ready."
    echo "Starting Kodi anyway."
    if [ ! -f "$USERDISPADD" ]; then
      echo 1080p60hz > "$TMPDISPADD"
    fi
    # [R164] 通知 kodi.sh：本次是在无 EDID 下兜底启动，后续 disp_cap 恢复时需重启 Kodi
    # 重新加载字体/分辨率（beta67 boot #3 因 0 TTF 字体导致无字界面）。
    : > "$PENDING_MARKER"
  fi
fi
