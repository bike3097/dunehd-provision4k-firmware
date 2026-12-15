#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2023-present Team CoreELEC (https://coreelec.org)

# get coreelec release information
source /etc/os-release

VIDEO_UCODE_BIN_PATH=/lib/firmware/video/video_ucode.bin
TEE_SUPPLICANT_PID_FILE=/var/run/tee-supplicant.pid

message() {
  >&2 echo "${@}"
}

android_wrapper() {
  local android_arch
  android_arch=$(od -An -t x1 -j 4 -N 1 /vendor/bin/tee-supplicant | tr -d '[:space:]')
  local bit64=""
  local arg_exec=""

  [ "${android_arch}" = "02" ] && bit64="64"  # 01 for 32-bit, 02 for 64 bit

  if [ "${1}" = "exec" ]; then
    arg_exec="exec"
    shift
  fi

  LD_LIBRARY_PATH=/system/lib${bit64}/bootstrap:/system/lib${bit64}:/vendor/lib${bit64} \
    ${arg_exec} \
    /system/bin/bootstrap/linker${bit64} \
    "$@"

  return ${?}
}

# [Aurora4Pro][R91] 有界等待 tee-supplicant 就绪，替代原来的盲等 sleep 5。
#   实测（beta23 journal）opentee_linuxdriver 从 08s 起到 17s 才结束，其中
#   08s~13s 日志完全空白，正是这两处 "sleep 5 / wait for tee-supplicant" 造成的。
#   改为每秒轮询 supplicant 是否已打开 /dev/teeX：就绪即返回，最坏仍等满 5s
#   （行为与原来一致，不会比原来更慢），典型可省 4s。
tee_wait_ready() {
  local pid i fd tgt
  pid="$(cat "${TEE_SUPPLICANT_PID_FILE}" 2>/dev/null)"
  i=0
  while [ "${i}" -lt 5 ]; do
    if [ -n "${pid}" ]; then
      for fd in /proc/"${pid}"/fd/*; do
        tgt="$(readlink "${fd}" 2>/dev/null)"
        case "${tgt}" in
          /dev/tee*)
            message "tee-supplicant ready after ${i}s"
            return 0
            ;;
        esac
      done
    fi
    sleep 1
    i=$((i + 1))
  done
  message "tee-supplicant not confirmed within 5s, continue anyway"
  return 0
}

run_tee_from_coreelec() {
  message "run tee from coreelec start"

  local SOC
  if [ "${COREELEC_DEVICE}" = "Amlogic-ng" ]; then
     SOC=$(grep -q "sc2" /proc/device-tree/compatible && echo "S905X4")
  else
     SOC=$(awk '/SoC[ \t]*:/ {printf "%s", $3}' /proc/cpuinfo)
  fi

  if [ -z "${SOC}" ]; then
    message "SoC architecture unknown"
    return 1
  fi

  mkdir -p /var/lib
  ln -sfn /usr/lib/ta/${SOC} /var/lib/teetz

  [ -f "$(dirname "${VIDEO_UCODE_BIN_PATH}")/${SOC}/video_ucode.bin" ] && \
    ln -sfn "${SOC}/video_ucode.bin" "${VIDEO_UCODE_BIN_PATH}"

  modprobe -q optee_armtz
  tee-supplicant &
  echo ${!} >${TEE_SUPPLICANT_PID_FILE}
  # [Aurora4Pro][R91] 原来是 sleep 5 盲等，改有界轮询（见 tee_wait_ready）
  tee_wait_ready

  tee_preload_fw ${VIDEO_UCODE_BIN_PATH}
  local rv=${?}
  message "run tee from coreelec end"
  return ${rv}
}

# 从 /dev/super 建立 Android 动态分区映射；工具缺失/无 super/空表时安全跳过，
# 避免把空字符串传给 dmsetup 产生无诊断的失败（ne 设备才走此路径）。
map_android_dynparts() {
  ls /dev/mapper/dynpart-* &>/dev/null && return 0
  command -v parse-android-dynparts &>/dev/null || { message "dynparts: parse-android-dynparts unavailable"; return 1; }
  [ -b /dev/super ] || { message "dynparts: /dev/super not a block device"; return 1; }
  local table
  table="$(parse-android-dynparts /dev/super)" || { message "dynparts: parse failed"; return 1; }
  [ -n "${table}" ] || { message "dynparts: empty table, skip"; return 1; }
  dmsetup create --concise "${table}" || { message "dynparts: dmsetup create failed"; return 1; }
  return 0
}

run_tee_from_android() {
  message "run tee from android start"

  map_android_dynparts || return 1

  local active_slot
  active_slot=$(fw_printenv active_slot 2>/dev/null | awk -F '=' '/active_slot=/ {print $2}')
  message "fw active slot: '${active_slot}'"

  if [ -b /dev/mapper/dynpart-system_a ]; then
    active_slot="_a"
  elif [ -b /dev/mapper/dynpart-system_b ]; then
    active_slot="_b"
  else
    active_slot=""
  fi

  message "active slot: '${active_slot}'"

  mountpoint -q /android/system || mount -o ro /dev/mapper/dynpart-system${active_slot} /android/system
  mountpoint -q /android/vendor || mount -o ro /dev/mapper/dynpart-vendor${active_slot} /android/vendor

  if [ ! -x /vendor/bin/tee-supplicant ]; then
    message "tee-supplicant does not exist on android"
    return 1
  fi

  modprobe -q optee_armtz
  android_wrapper exec /vendor/bin/tee-supplicant &
  echo ${!} >${TEE_SUPPLICANT_PID_FILE}
  # [Aurora4Pro][R91] 原来是 sleep 5 盲等，改有界轮询（见 tee_wait_ready）
  tee_wait_ready

  ln -sfn /vendor${VIDEO_UCODE_BIN_PATH} ${VIDEO_UCODE_BIN_PATH}

  android_wrapper /vendor/bin/tee_preload_fw ${VIDEO_UCODE_BIN_PATH}
  local rv=${?}
  message "run tee from android end"
  return ${rv}
}

cleanup_tee() {
  message "cleanup tee start"

  # process is killed by systemd
  if [ -r ${TEE_SUPPLICANT_PID_FILE} ]; then
    local tee_pid
    tee_pid=$(cat "${TEE_SUPPLICANT_PID_FILE}")
    kill -s 0 ${tee_pid} 2>/dev/null && kill -KILL ${tee_pid}
    rm -f ${TEE_SUPPLICANT_PID_FILE}
  fi

  modprobe -r optee_armtz

  mountpoint -q /android/system && umount /android/system
  mountpoint -q /android/vendor && umount /android/vendor
  ls /dev/mapper/dynpart-* &>/dev/null && dmsetup remove /dev/mapper/dynpart-*

  message "cleanup tee end"
}

# run only if SoC is minimum SC2 (0x32) architecture
SERIAL_THIS=$(awk '/^Serial[ \t]*:/ {printf "%d", "0x" substr($3,0,2)}' /proc/cpuinfo)
SERIAL_SC2=$(printf "%d" "0x32")

if [ ${SERIAL_THIS} -lt ${SERIAL_SC2} ]; then
  echo 1 > "$(realpath /sys/module/*tee/parameters/disable_flag)"
  message "tee not needed (SoC is less than SC2 (0x32) architecture)"
  exit 0
fi

case "${1}" in
  start)
    if [ "${COREELEC_DEVICE}" = "Amlogic-ne" ] && [ -b /dev/super ]; then
      run_tee_from_android
      [ ${?} -eq 0 ] && exit 0

      message "using tee from android failed, trying from coreelec"
      cleanup_tee
    fi

    run_tee_from_coreelec
    [ ${?} -eq 0 ] && exit 0

    [ "${COREELEC_DEVICE}" = "Amlogic-ng" ] && exit 0

    cat > /tmp/tee.message << 'EOF'
[TITLE]CoreELEC Media Playback[/TITLE]
[B][COLOR red]Missing partition 'super' on eMMC![/COLOR][/B]
[COLOR red]No media playback possible![/COLOR]

Current Android installed on eMMC does not have 'super' partition which is required for media playback in CoreELEC. Android must be reinstalled on your device to satisfy the requirements.

If you have a CoreELEC internal install by the tool 'ceemmc' it is possible to perform the internal install again after Android is restored.

Please ensure you have done a backup of your data before perform any recovery step.
EOF

    message "using tee from coreelec failed"
    cleanup_tee
    ;;
  stop)
    cleanup_tee
    ;;
esac
