#!/bin/sh

# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro][R55/beta14] WiFi 自愈 —— 配合 allow_delay_fwdl=1 治本
#
# 背景（2026-12-12 真机日志 214310 系统化定位结论）：
#   BCM43752A2/AP6275P (PCIe 14e4:449d) 走外挂 dhdpci.ko。dhd 在开机 ~7.6s
#   加载，撞上 dongle RAM/ARM core 未 ready 窗口 -> NVRAM 写入读回 0xFF ->
#   dhd_bus_start 失败；驱动默认 allow_delay_fwdl=FALSE 时直接 break 放弃。
#   历史铁证：同机 9.9s 加载即成功（[wlan0] wl_cfg80211_up），属时序竞态，
#   非硬件损坏、非固件回归、非国家码/DTB。WL_REG_ON=-1，无独立 GPIO 可复位。
#
# [R55 治本] dhdpci.conf 新增 allow_delay_fwdl=1（驱动内建机制，见源码）：
#   - dhd_pcie_linux.c:2126 首次 dhd_bus_start 失败不再 break，继续注册 wlan0；
#   - dhd_linux.c:5847 当 busstate=DOWN/LOAD 且 allow_delay_fwdl 时，
#     任何 IOCTL/打开接口都会重新发起 dhd_bus_start（此时 dongle 已 ready）。
#   -> 因此本脚本的职责从"盲目 rescan"升级为"主动 up 触发延迟重载 + rescan 兜底"。
#
# 处理（最小、可回滚、有界）：
#   延迟 DELAY_START 秒后：
#     1) wlan0 不存在 -> 有界 PCIe remove+rescan（保留原路径，MAX_TRY 次）。
#     2) wlan0 存在但 operstate=down/addr-assign -> ip link set up 主动触发
#        dhd_open -> dhd_bus_start 延迟重载；轮询等待 up，成功即退出。
#     3) 仍失败仅记录 FAIL + dmesg 片段供送检，不反复拉起、不改网络配置。
# 安全：PCIe BDF 由 vendor/device 白名单(14e4:449d)匹配；不 eval；不写系统分区；
#       up 动作仅作用于本脚本确定的 wlan0，不改 IP/DHCP（由 connman 接管）。

LOG_DIR=/storage/.kodi/temp
LOG_FILE="$LOG_DIR/wifi-selfheal.log"
IFACE=wlan0
PCI_VENDOR_DEVICE="14e4:449d"   # BCM43752A2 / AP6275P WiFi6

# 首次启动延迟：覆盖 dhdpci 自动加载窗口，留足余量。
# [R89] 可用环境变量覆盖，便于实机调参（systemd 里 Environment=DELAY_START=8）：
#   实测 dhd 在 7.55s 加载、8.2s 放弃，等待窗口给 8s 就够，15s 只是保守值。
DELAY_START="${DELAY_START:-15}"
MAX_TRY=3
RETRY_WAIT=5

log() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >> "$LOG_FILE" 2>/dev/null
}

mkdir -p "$LOG_DIR" 2>/dev/null

# 已是旧日志名则轮换，避免无限增长（最多保留一份 .old）
if [ -f "$LOG_FILE" ]; then
  lines=$(wc -l < "$LOG_FILE" 2>/dev/null | tr -d ' ')
  case "$lines" in
    ''|*[!0-9]*) lines=0 ;;
  esac
  if [ "$lines" -gt 200 ]; then
    mv -f "$LOG_FILE" "$LOG_FILE.old" 2>/dev/null
  fi
fi

log "=== wifi-selfheal start: delay ${DELAY_START}s, iface=$IFACE, method=prepower+delayed-fwdl+rescan ==="

# ---------- [R87/beta24 P0] 预防性干净上电（前移到 dhdpci 首次加载之前）----------
# 根因复盘（beta23 dmesg 900-984）：
#   dhd 模块在 7.55s 加载，但 gpio_wl_reg_on=-1 —— dhd 自以为拉了 WL_REG_ON，
#   实际没拉到任何 GPIO（ah212 基树里该脚归 aml_wifi/GPIOX_6 独占）。
#   所以 dhd 的 "set_power=1, delay 200ms" 并未真正掉电，热重启残留的 dongle
#   状态没被清掉 -> ramsize 读回 0x780000(无效) -> probe_attach failed ->
#   try cnt 1/0 -> max retry，模块 init 失败退出（allow_delay_fwdl 因此读回 NA）。
#   失败后 dhd 只用 10ms 掉电（:985），更清不干净；直到 22.9s step0 走
#   /dev/wifi_power 真 GPIO 掉电200ms+上电200ms+rescan 才救回。
# 修复：把这一次"真掉电复位"前移到 dhdpci 加载之前（0.5s 时 aml_wifi 已导出
#   /dev/wifi_power，远早于 7.55s），让 dhd 首载就看到干净 dongle，从源头
#   避免 probe_attach 失败 + dmesg error。冷启动同样受益且更快。
# 安全：/dev/wifi_power 是厂商幂等原语（内部 pci_remove->掉电->上电->rescan），
#   仅在节点存在时做一次；失败/超时立即返回继续原流程，五级阶梯仍是完整兜底。
#   不做 eval、不写系统分区、不改 IP/DHCP。可用 PREPWR=0 环境变量一键关闭回滚。
PRE_POWER_ON=/usr/lib/libreelec/wifi-power-cycle.py
if [ "${PREPWR:-1}" = "1" ] && [ -c /dev/wifi_power ] && \
   [ -f "$PRE_POWER_ON" ] && command -v python3 >/dev/null 2>&1; then
  log "step -1/5: 预防性干净上电(前移) $PRE_POWER_ON --wait 3 (真GPIO掉电200ms+上电200ms+rescan)"
  if python3 "$PRE_POWER_ON" --wait 3 >>"$LOG_FILE" 2>&1; then
    log "step -1 OK: dongle 已在 dhdpci 首载前完成干净上电复位"
  else
    log "step -1 info: 预防性上电返回非 0（不影响后续流程，五级阶梯兜底）"
  fi
else
  log "step -1 skipped: PREPWR=${PREPWR:-1} /dev/wifi_power 或 $PRE_POWER_ON 不可用（沿用原流程）"
fi

sleep "$DELAY_START"

# 记录治本参数是否生效，供送检判据
ADF="NA"
for pf in /sys/module/dhdpci/parameters/allow_delay_fwdl \
          /sys/module/bcmdhd/parameters/allow_delay_fwdl \
          /sys/module/dhd/parameters/allow_delay_fwdl; do
  [ -r "$pf" ] && { ADF=$(cat "$pf" 2>/dev/null); break; }
done
log "info: allow_delay_fwdl=$ADF (1=治本延迟重载生效; NA=模块未驻留或参数权限为 0，不可读不代表失败)"

# [R55 核心] wlan0 已存在 -> allow_delay_fwdl 路径：驱动已注册接口但 bus 可能仍 DOWN。
# 主动 up 一次，触发 dhd_open -> dhd_bus_start 重新下载固件（此时 dongle 已 ready）。
# 注意：WiFi 未关联 AP 时 operstate=down 属正常，不据此判失败；up 动作幂等，connman 亦会做。
#
# [R85 根因修复 2026-12-14 日志 214427] 真假 MAC 判据 —— 修复"热重启 WiFi 废掉"：
#   热重启后 dongle 带残留态、dhdpcie_probe_attach 失败，但驱动仍注册一个占位 wlan0，
#   MAC=00:90:4c:11:22:33（Broadcom 占位 OUI）、operstate=down。旧逻辑只要接口"存在"
#   就判 OK 并 exit 0，导致下方五级阶梯（含 step0 /dev/wifi_power 硬复位）从未执行。
#   真芯片固件生成的 MAC 恒为 10:2c:6b:fd:fa:0e（dmesg "use firmware generated mac_address"）。
#   => 命中假 MAC 时必须落入五级阶梯做硬件复位，不得早退。
if [ -d "/sys/class/net/$IFACE" ]; then
  MAC=$(cat "/sys/class/net/$IFACE/address" 2>/dev/null)
  OP=$(cat "/sys/class/net/$IFACE/operstate" 2>/dev/null)
  case "$MAC" in
    00:90:4c:*|00:90:4C:*)
      log "WARN: $IFACE present but FAKE placeholder MAC=$MAC (operstate=$OP); dongle NOT ready (warm-reboot residue) -> enter 5-step reset ladder"
      # 故意不 exit：落入下方五级阶梯，step0 电源硬复位才会真正执行
      ;;
    *)
      log "OK: $IFACE present at first check (operstate=$OP, MAC=$MAC), allow_delay_fwdl path"
      if command -v ip >/dev/null 2>&1; then
    # 基线必须在 forced up 之前采集，否则会漏掉本次 up 产生的新日志行
    DMARK=$(dmesg 2>/dev/null | wc -l | tr -d ' ')
    case "$DMARK" in ''|*[!0-9]*) DMARK=0 ;; esac
    ip link set "$IFACE" up 2>/dev/null
    log "info: ip link set $IFACE up -> trigger dhd_open/dhd_bus_start delayed reload"
    # [R57 审计] 原实现直接 grep 整个 dmesg 历史缓冲，"Register interface" 在首次
    # 加载时必然已存在 -> 几乎必定假阳性命中并误报 "delayed reload succeeded"。
    # 改为记录当前行数基线，只扫描 forced up 之后的新增行，杜绝历史行误判。
    w=0
    while [ "$w" -lt "$RETRY_WAIT" ]; do
      if dmesg 2>/dev/null | tail -n "+$((DMARK + 1))" | grep -qiE 'Firmware up|wl_cfg80211_up|Register interface'; then
        log "OK: fresh firmware up observed after forced up (baseline line $DMARK), delayed reload succeeded"
        exit 0
      fi
      sleep 1
      w=$((w + 1))
    done
    log "info: interface already registered after forced up (baseline line $DMARK); no extra 'Firmware up' log needed, leave link control to connman"
  else
    log "WARN: 'ip' command missing, cannot trigger delayed fwdl reload"
  fi
  # 最终 operstate 复核：即使未见新日志，也记录接口当前状态供送检
  OP_FINAL=$(cat "/sys/class/net/$IFACE/operstate" 2>/dev/null)
  log "info: final $IFACE operstate=$OP_FINAL (up 表示已就绪; down 未关联AP亦可能正常)"
  exit 0
      ;;
  esac
fi

# [R85] 能走到这里的两种情况：(a) 接口不存在；(b) 接口存在但是假 MAC 占位。
# 都必须经过五级阶梯，step0 的 /dev/wifi_power 硬复位才会真正执行。
log "WARN: $IFACE not ready after ${DELAY_START}s (absent or FAKE placeholder MAC; dhdpcie probe_attach failed; allow_delay_fwdl=$ADF) -> enter 5-step reset ladder"

# 记录内核模块策略供送检（EPERM 根因判据），不影响 rescan 流程。
MD=$(cat /proc/sys/kernel/modules_disabled 2>/dev/null || echo 0)
log "info: modules_disabled=$MD (rescan path does not need init_module)"

# 定位 PCIe BDF：从 sysfs 的 vendor/device 精确匹配 14e4:449d
find_bdf() {
  _vid="0x${PCI_VENDOR_DEVICE%:*}"
  _did="0x${PCI_VENDOR_DEVICE#*:}"
  for d in /sys/bus/pci/devices/*; do
    [ -r "$d/vendor" ] || continue
    v=$(cat "$d/vendor" 2>/dev/null)
    dev=$(cat "$d/device" 2>/dev/null)
    if [ "$v" = "$_vid" ] && [ "$dev" = "$_did" ]; then
      basename "$d"
      return 0
    fi
  done
  return 1
}

# ---------- [R65/R67] 软重启后 wlan0 不出现：五级复位阶梯 ----------
# 背景（2026-12-13 日志 dune-logs-20261213_212344）：
#   软重启后 PCIe 设备在总线上可见（PCI_PROBE ... 14E4 449D good PCI location），
#   但 dhdpcie_probe_attach 连续失败 -> "PCIe Enumeration failed"，3 次 remove+rescan 全部无效。
#   冷启动正常。芯片带着上次运行的固件状态起来，缺少一次真正的低电平复位。
# [R67] 更正：R65 曾想用 DTB 的 gpio_wl_reg_on 补这个脚，实测两处都错：
#   a) 基树 label 是 pcie_A，R65 的 &pcie 编译直接 "Label or path pcie not found"；
#   b) ah212 基树里 wifi.power_on_pin=GPIOX_6 已被 aml_wifi 驱动独占，dhd 再请求
#      同脚只会 -EBUSY；而 dhd.ko 走 BCMDHD_PLATDEV，读 pdev->dev.of_node（PCI 设备
#      无 DT 子节点时为 NULL），所以 -1 与属性无关。
#   正解是 step 0：调用 aml_wifi 导出的 /dev/wifi_power ioctl（pci_remove ->
#   200ms 低 -> 200ms 高 -> 整条总线 rescan），这是厂商自己的硬复位原语。
# 阶梯（从最轻到最彻底，每级成功即退出）：
#   0) /dev/wifi_power 电源硬复位（WIFI_POWER_UP）  <- 首选
#   1) PCIe Function Level Reset（FLR）
#   2) PCIe 主机控制器 unbind/rebind（PERST 重新拉低 -> 链路重训 + 重新枚举）
#   3) dhdpci 卸载/重载
#   4) remove+rescan（原有兜底路径）
# 安全：所有 BDF/设备名都从 sysfs 按 vendor:device 白名单反查，不 eval、不写系统分区。

wait_iface() {
  _tag=$1
  _n=0
  while [ "$_n" -lt "$RETRY_WAIT" ]; do
    if [ -d "/sys/class/net/$IFACE" ]; then
      MAC=$(cat "/sys/class/net/$IFACE/address" 2>/dev/null)
      # [R85] 只认真实固件 MAC，假 MAC 占位接口不算自愈成功。
      # 否则热重启后假接口一直在，每级阶梯都会误判 appeared 而提前 return 0，
      # 硬件复位链条被"假成功"截断 —— 这正是 beta21 热重启依旧失败的根因之一。
      case "$MAC" in
        00:90:4c:*|00:90:4C:*|"")
          : # 假 MAC / 读不到 MAC：继续等，直到真芯片出现或超时
          ;;
        *)
          log "OK: $IFACE appeared after $_tag (MAC=$MAC), self-heal succeeded"
          return 0
          ;;
      esac
    fi
    sleep 1
    _n=$((_n + 1))
  done
  return 1
}

find_pcie_host() {
  # 返回形如 f5000000.pcieA 的平台设备名（唯一匹配 *pcie* 且已绑定驱动的）
  for d in /sys/bus/platform/devices/*pcie*; do
    [ -e "$d" ] || continue
    [ -e "$d/driver" ] || continue
    basename "$d"
    return 0
  done
  return 1
}

BDF=$(find_bdf)
if [ -z "$BDF" ]; then
  log "WARN: PCIe device $PCI_VENDOR_DEVICE 不在总线上（芯片未上电/链路未训练）"
else
  log "info: BDF=$BDF  host=$(find_pcie_host 2>/dev/null)"
fi

# 记录 dhd 是否拿到 WL_REG_ON（-1 = 走的是 pdev->dev.of_node，PCI 设备无 DT 子节点，
# 与 DTB 属性无关；真正复位靠下面 step 0 的 /dev/wifi_power）
GPIO_LINE=$(dmesg 2>/dev/null | grep -i 'gpio_wl_reg_on=' | tail -n 1)
log "info: $GPIO_LINE"

# ---- 0) 厂商电源硬复位：/dev/wifi_power ioctl（首选，最接近"拔电重插"） ----
POWER_CYCLE=/usr/lib/libreelec/wifi-power-cycle.py
if [ -f "$POWER_CYCLE" ] && command -v python3 >/dev/null 2>&1; then
  log "step 0/5: 电源硬复位 $POWER_CYCLE (WIFI_POWER_UP=0x6d03)"
  if python3 "$POWER_CYCLE" --wait 3 >>"$LOG_FILE" 2>&1; then
    sleep 1
    wait_iface "step0 power cycle" && exit 0
    log "step 0 failed: 电源复位后 $IFACE 仍未出现"
  else
    log "step 0 skipped: wifi-power-cycle 返回非 0（详见上一行）"
  fi
else
  log "step 0 skipped: 缺 $POWER_CYCLE 或 python3"
fi

# ---- 1) FLR：函数级复位，不动供电，最轻 ----
if [ -n "$BDF" ]; then
  log "step 1/5: PCIe FLR $BDF"
  echo 1 > "/sys/bus/pci/devices/$BDF/reset" 2>/dev/null
  wait_iface "step1 FLR" && exit 0
  log "step 1 failed: FLR 后 $IFACE 仍未出现"
fi

# ---- 2) 主机控制器 unbind/rebind：PERST 重新拉低，链路重训 ----
HOST=$(find_pcie_host 2>/dev/null)
if [ -n "$HOST" ]; then
  DRVDIR=$(readlink -f "/sys/bus/platform/devices/$HOST/driver" 2>/dev/null)
  if [ -n "$DRVDIR" ] && [ -w "$DRVDIR/unbind" ]; then
    log "step 2/5: PCIe host $HOST unbind/rebind ($(basename "$DRVDIR"))"
    echo "$HOST" > "$DRVDIR/unbind" 2>/dev/null
    sleep 1
    echo "$HOST" > "$DRVDIR/bind" 2>/dev/null
    sleep 1
    echo 1 > /sys/bus/pci/rescan 2>/dev/null
    wait_iface "step2 host rebind" && exit 0
    log "step 2 failed: host rebind 后 $IFACE 仍未出现"
  else
    log "step 2 skipped: 未找到可写的 $HOST 驱动目录"
  fi
else
  log "step 2 skipped: 未找到 PCIe 主机控制器设备"
fi

# ---- 3) dhdpci 卸载/重载：重走 _dhd_module_init 的电源 + attach ----
KO_EXTRA=/storage/.config/extra/dhdpci.ko
log "step 3/5: rmmod + modprobe dhdpci"
modprobe -r dhdpci 2>/dev/null || rmmod dhdpci 2>/dev/null
sleep 1
if modprobe dhdpci 2>/dev/null; then
  :
elif [ -f "$KO_EXTRA" ] && insmod "$KO_EXTRA" 2>>"$LOG_FILE"; then
  log "info: 已用 $KO_EXTRA 重新加载"
else
  log "WARN: dhdpci 重载失败（modprobe 与 $KO_EXTRA 都不可用）"
fi
sleep 2
echo 1 > /sys/bus/pci/rescan 2>/dev/null
wait_iface "step3 module reload" && exit 0
log "step 3 failed: 重载 dhdpci 后 $IFACE 仍未出现"

# ---- 4) remove+rescan（原兜底路径，最多 MAX_TRY 次） ----
i=1
while [ "$i" -le "$MAX_TRY" ]; do
  BDF=$(find_bdf)
  if [ -z "$BDF" ]; then
    log "try $i/$MAX_TRY: PCIe device $PCI_VENDOR_DEVICE not found on bus (hw/power ?)"
    break
  fi
  log "try $i/$MAX_TRY: PCIe remove+rescan $BDF (retrigger dhdpcie_pci_probe)"
  echo 1 > "/sys/bus/pci/devices/$BDF/remove" 2>/dev/null
  sleep 1
  echo 1 > /sys/bus/pci/rescan 2>/dev/null
  wait_iface "try $i rescan" && exit 0
  log "try $i failed: $IFACE still absent after rescan $BDF"
  i=$((i + 1))
done

# 全部失败：仅记录，不反复拉起。保留 dmesg 片段供送检。
log "FAIL: $IFACE absent after 5-step reset ladder ([R67] /dev/wifi_power 电源复位也无效); 见 docs/fix/R67_WIFI_WARM_REBOOT_FIX.md"
dmesg 2>/dev/null | grep -iE 'dhdpcie|probe_attach|Firmware up|Register interface|PCI_PROBE|ARM core reset|NVRAM|gpio_wl_reg_on' | tail -n 20 >> "$LOG_FILE" 2>/dev/null
exit 0
