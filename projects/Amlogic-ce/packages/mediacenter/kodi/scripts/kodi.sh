#!/bin/sh
#      Copyright (C) 2008-2013 Team XBMC
#      http://xbmc.org
#
#  This Program is free software; you can redistribute it and/or modify
#  it under the terms of the GNU General Public License as published by
#  the Free Software Foundation; either version 2, or (at your option)
#  any later version.
#
#  This Program is distributed in the hope that it will be useful,
#  but WITHOUT ANY WARRANTY; without even the implied warranty of
#  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
#  GNU General Public License for more details.

. /etc/profile

trap cleanup TERM

KODI_ROOT=$HOME/.kodi

SAVED_ARGS="$*"
CRASHLOG_DIR=$KODI_ROOT/temp

BOOT_STATUS=$HOME/.config/boot.status
NOSAFE_MODE=$HOME/.config/safemode.disable
CRASH_HIST=/run/libreelec/crashes.dat
KODI_MAX_RESTARTS=@KODI_MAX_RESTARTS@
KODI_MAX_SECONDS=@KODI_MAX_SECONDS@

cleanup() {
  # make systemd happy by not exiting immediately but
  # wait for kodi to exit
  while killall -0 kodi.bin &>/dev/null; do
    sleep 0.5
  done
}

command_exists()
{
  command -v $1 &>/dev/null
}

# [R164] 带看门狗的外部命令执行：gdb 对 beta67 core 跑 `thread apply all bt`
# 会在损坏线程上无限卡死（真机实测 100% CPU >16 分钟），busybox 又没有 timeout。
# 这里用后台看门狗 TERM -> 2s -> KILL，保证崩溃回溯绝不阻塞 kodi.service 重启。
# 用法: run_limited <秒> <命令> [参数...]
run_limited()
{
  _rl_limit="$1"
  shift
  "$@" &
  _rl_pid=$!
  (
    sleep "$_rl_limit"
    kill -TERM "$_rl_pid" 2>/dev/null
    sleep 2
    kill -KILL "$_rl_pid" 2>/dev/null
  ) &
  _rl_wd=$!
  wait "$_rl_pid" 2>/dev/null
  _rl_rc=$?
  kill "$_rl_wd" 2>/dev/null
  wait "$_rl_wd" 2>/dev/null
  return $_rl_rc
}

single_stacktrace()
{
  # core filename is "core.*kodi.bin.*"
  find "$1" -name 'core.*kodi.bin.*' | while read core; do
    echo "=====>  Core file: $core" >> $FILE
    echo "        =========================================" >> $FILE
    if [ -f /storage/.config/debug.enhanced ]; then
      run_limited 45 gdb /usr/lib/kodi/kodi.bin --core="$core" --batch -ex "thread apply all bt full" -ex "info registers" -ex "set print asm-demangle on" -ex "disassemble" 2>/dev/null >> $FILE
    else
      run_limited 25 gdb /usr/lib/kodi/kodi.bin --core="$core" --batch -ex "thread apply all bt" 2>/dev/null >> $FILE
    fi
    _gdb_rc=$?
    if [ $_gdb_rc -eq 143 ] || [ $_gdb_rc -eq 137 ]; then
      echo "[R164] gdb watchdog timeout (rc=$_gdb_rc); skip stuck stacktrace and continue crash handling" >> $FILE
    fi
    rm -f "$core"
  done
}

detect_crash_loop()
{
  # use monotonic time (in case date/time changes after booting)
  NOW_TIME=$(awk '/^now/ {print int($3 / 1000000000)}' /proc/timer_list)
  echo "$NOW_TIME" >> $CRASH_HIST

  NUM_RESTARTS=$(wc -l $CRASH_HIST | cut -d' ' -f1)
  FIRST_RESTART_TIME=$(tail -n $KODI_MAX_RESTARTS $CRASH_HIST | head -n 1)

  # kodi restart loop detected? fail this kodi install
  if [ "$NUM_RESTARTS" -ge "$KODI_MAX_RESTARTS" ] && [ "$KODI_MAX_SECONDS" -ge $((NOW_TIME - FIRST_RESTART_TIME)) ]; then
    return 0
  else
    return 1
  fi
}

activate_safe_mode()
{
  [ -f $NOSAFE_MODE ] && return 0

  BOOT_STATE="$(cat $BOOT_STATUS 2>/dev/null)"

  if [ "${BOOT_STATE:-OK}" = "OK" ]; then
    # generate logfiles zip for the failed kodi
    /usr/bin/createlog
    lastlog=$(ls -1 /storage/logfiles/*.zip | tail -n 1)
    mv "$lastlog" "/storage/logfiles/log-$(date -u +%Y-%m-%d-%H.%M.%S)-FAILED.zip"

    echo "SAFE" > $BOOT_STATUS
  fi

  return 0
}

print_crash_report()
{
  mkdir -p $CRASHLOG_DIR

  DATE=`date +%Y%m%d%H%M%S`
  FILE="$CRASHLOG_DIR/.kodi_crashlog.log"
  echo "############## kodi CRASH LOG ###############" > $FILE
  echo >> $FILE
  echo "################ SYSTEM INFO ################" >> $FILE
  echo -n " Date: " >> $FILE
  date >> $FILE
  echo " kodi Options: $SAVED_ARGS" >> $FILE
  echo -n " Arch: " >> $FILE
  uname -m >> $FILE
  echo -n " Kernel: " >> $FILE
  uname -rvs >> $FILE
  echo -n " Release: " >> $FILE
  . /etc/os-release
  echo $NAME $VERSION >> $FILE
  echo "############## END SYSTEM INFO ##############" >> $FILE
  echo >> $FILE
  echo "############### STACK TRACE #################" >> $FILE
  if command_exists gdb; then
    single_stacktrace /storage/.cache/cores
  else
    echo "gdb not installed, can't get stack trace." >> $FILE
  fi
  echo "############# END STACK TRACE ###############" >> $FILE
  echo >> $FILE
  echo "################# LOG FILE ##################" >> $FILE
  echo >> $FILE
  cat $KODI_ROOT/temp/kodi.log >> $FILE
  echo >> $FILE
  echo "############### END LOG FILE ################" >> $FILE
  echo >> $FILE
  echo "############ END kodi CRASH LOG #############" >> $FILE
  OFILE="$FILE"
  FILE="$CRASHLOG_DIR/kodi_crashlog_$DATE.log"
  mv "$OFILE" "$FILE"
  ln -sf "$(basename $FILE)" "$CRASHLOG_DIR/kodi_crash.log"
  echo "Crash report available at $FILE"
}

if command_exists gdb; then
  ulimit -c unlimited
fi

# clean up any stale cores. just in case
find /storage/.cache/cores -type f -delete

# clean zero-byte database files that prevent migration/startup
for file in $KODI_ROOT/userdata/Database/*.db; do
  if [ -e "$file" ]; then
    [ -s $file ] || rm -f $file
  fi
done

if [ -x /usr/lib/coreelec/skin-avdvplus-migration ] && \
   [ -f $KODI_ROOT/userdata/guisettings.xml ]; then
  /usr/lib/coreelec/skin-avdvplus-migration
fi

if [ -n "$KODI_AE_SINK" ]; then

  echo "KODI_AE_SINK env variable is deprecated and will be removed in the future."
  echo "Use the --audio-backend command line switch instead."

  if [ "$KODI_AE_SINK" = "PIPEWIRE" ]; then
    ENV_ARGS="--audio-backend=pipewire"
  elif [ "$KODI_AE_SINK" = "PULSE" ]; then
    ENV_ARGS="--audio-backend=pulseaudio"
  elif [ "$KODI_AE_SINK" = "ALSA" ]; then
    ENV_ARGS="--audio-backend=alsa"
  elif [ "$KODI_AE_SINK" = "SNDIO" ]; then
    ENV_ARGS="--audio-backend=sndio"
  elif [ "$KODI_AE_SINK" = "ALSA+PULSE" ]; then
    ENV_ARGS="--audio-backend=alsa+pulseaudio"
  fi
fi

# [R164/R214] 冷启动 EDID 缺失时 Kodi 会以 0 TTF / ProbeResolutions failed 启动，
# 即便稍后 HDMI 热插拔 disp_cap 恢复，已加载的字体也不会自动重建（真机 beta67
# boot #3：20:36 启动 0 TTF，20:39 热插拔后需重启 Kodi 才恢复 12 TTF）。
# R214：无 EDID 兜底由 aml-wait-for-dispcap.sh 写入 userdata/disp_cap（标记文件
# .disp_cap_r214_fallback），这里在真实 disp_cap 恢复后先移除兜底文件，再 TERM
# kodi.bin，由 systemd Restart=always 拉起新实例读取真实 EDID 并重建字体/分辨率。
# 监听有界（最多 10 分钟），不阻碍正常退出。
if [ -f /run/kodi-dispcap-pending ] || [ -f /storage/.kodi/userdata/.disp_cap_r214_fallback ]; then
  rm -f /run/kodi-dispcap-pending
  (
    _dw_i=0
    while ! pidof kodi.bin >/dev/null 2>&1 && [ $_dw_i -lt 30 ]; do
      sleep 1
      _dw_i=$((_dw_i + 1))
    done
    _dw_i=0
    while [ $_dw_i -lt 300 ]; do
      pidof kodi.bin >/dev/null 2>&1 || break
      if grep -q '[^[:space:]]' /sys/class/amhdmitx/amhdmitx0/disp_cap 2>/dev/null; then
        _fb_mark="/storage/.kodi/userdata/.disp_cap_r214_fallback"
        _fb_cap="/storage/.kodi/userdata/disp_cap"
        if [ -f "$_fb_mark" ]; then
          _fb_saved="$(cat "$_fb_mark" 2>/dev/null)"
          _fb_cur="$(cat "$_fb_cap" 2>/dev/null)"
          if [ "$_fb_saved" = "$_fb_cur" ]; then
            rm -f "$_fb_cap"
          fi
          rm -f "$_fb_mark"
        fi
        sleep 2
        for _dw_pid in $(pidof kodi.bin); do
          kill -TERM "$_dw_pid" 2>/dev/null
        done
        break
      fi
      sleep 2
      _dw_i=$((_dw_i + 1))
    done
  ) &
fi

/usr/lib/kodi/kodi.bin $ENV_ARGS $SAVED_ARGS
RET=$?

if [ $(( ($RET >= 131 && $RET <= 136) || $RET == 139 )) = "1" ] ; then
  # Crashed with core dump
  print_crash_report

  # Cleanup. Keep only youngest 10 reports but current in any case
  _keep=0
  ls -1t "$CRASHLOG_DIR"/kodi_crashlog_*.log 2>/dev/null | while read -r _old; do
    case "$_old" in *"$FILE"*) continue ;; esac
    _keep=$((_keep + 1))
    [ "$_keep" -ge 10 ] && rm -f "$_old"
  done

  # Enable safe mode if a crash loop is detected
  detect_crash_loop && activate_safe_mode
fi

# Filter Kodi powerdown/restartapp/reboot codes to satisfy systemd
[ "$RET" -ge 64 ] && [ "$RET" -le 66 ] && RET=0

exit $RET
