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
FALLBACK_MARK="$USERDIR/.disp_cap_r214_fallback"
FALLBACK_CAP="1080p60hz"

has_mode() {
  grep -q '[^[:space:]]' "$1" 2> /dev/null
}

# [R214] 无 EDID 兜底必须写入 userdata/disp_cap（Kodi 真正读取的显示能力覆盖文件）。
# R164 只写 /run/disp_add，实测 beta74 TV 未开/HPD=0 时仍会 ProbeResolutions failed +
# Loaded 0 TTF，界面无字且分辨率为 1280x720@0.000Hz。这里仅在用户没有自定义
# disp_cap 时生成标记化兜底；真实 EDID 恢复后由 kodi.sh 删除并重启 Kodi。
if has_mode "$SYSTEMDISPCAP"; then
  if [ -f "$FALLBACK_MARK" ]; then
    _saved="$(cat "$FALLBACK_MARK" 2>/dev/null)"
    _cur="$(cat "$USERDISPCAP" 2>/dev/null)"
    if [ "$_saved" = "$_cur" ]; then
      rm -f "$USERDISPCAP"
    fi
    rm -f "$FALLBACK_MARK"
  fi
fi

# [R164] 清除上次启动可能残留的 EDID 缺失标记
rm -f "$PENDING_MARKER"

START=0
TIMEWAITED=0
if (! has_mode "$USERDISPCAP"); then
  while (! has_mode "$SYSTEMDISPCAP") && [ $TIMEWAITED -le $TIMEOUT ]; do
    if [ $START -eq 0 ];then
      echo "Display not ready. No disp_cap."
      START=1
    fi
    sleep "$WAIT"
    TIMEWAITED=$(( TIMEWAITED + WAIT ))
  done
  if [ $TIMEWAITED -ge $TIMEOUT ] && ! has_mode "$SYSTEMDISPCAP"; then
    echo "Timeout: Display still not ready."
    echo "Starting Kodi anyway with fallback disp_cap=$FALLBACK_CAP."
    if [ ! -f "$USERDISPADD" ]; then
      echo 1080p60hz > "$TMPDISPADD"
    fi
    if ! has_mode "$USERDISPCAP"; then
      mkdir -p "$USERDIR"
      printf '%s\n' "$FALLBACK_CAP" > "$USERDISPCAP"
      printf '%s\n' "$FALLBACK_CAP" > "$FALLBACK_MARK"
      sync
    fi
    # 通知 kodi.sh：本次是在无 EDID 下兜底启动，后续真实 disp_cap 恢复时删除兜底并
    # 重启 Kodi 重新加载真实 EDID/字体/分辨率（beta74 无 EDID 实测需要该兜底）。
    : > "$PENDING_MARKER"
  fi
fi
