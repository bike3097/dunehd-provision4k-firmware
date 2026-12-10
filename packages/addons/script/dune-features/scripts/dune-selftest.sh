#!/bin/sh
# ============================================================
# Dune HD Pro Vision 4K (腾讯极光4 Pro / S905X4-J) 真机一键自检
# ------------------------------------------------------------
# 目的：在真机命令行一次运行，自动只读检测硬件/驱动/固件/服务/卷标，
#       判定 PASS/WARN/FAIL，落盘结构化日志，供技术支持一次性取回。
#
# 用法（真机 SSH 或串口）：
#   sh /storage/dune-selftest.sh                 # 默认写 /storage/dune-selftest-<时间>.txt
#   sh /storage/dune-selftest.sh --out /storage/xx.txt   # 指定输出路径
#   sh /storage/dune-selftest.sh --sysroot /mnt/mock     # 离线 mock 测试（只读探测走覆盖根）
#
# 设计原则：
#   1. 只读：不修改任何系统配置，仅写一份日志文件。
#   2. 无交互：全部自动判定，不等待人工输入。
#   3. 可回滚安全：不升级、不刷写、不重启任何服务。
#   4. 容错：任何命令失败记为 WARN/FAIL，不外抛、不中断。
#
# 兼容：CoreELEC busybox ash / POSIX sh。
# ============================================================

OUT=""
SYSROOT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --out)     OUT="$2"; shift 2 ;;
    --sysroot) SYSROOT="$2"; shift 2 ;;
    -h|--help) head -n 20 "$0"; exit 0 ;;
    *) shift ;;
  esac
done

ROOT="${SYSROOT:-}"
TS="$(date +%Y%m%d_%H%M%S 2>/dev/null || echo unknown)"
LOG="${OUT:-/storage/dune-selftest-${TS}.txt}"

# 日志目录兜底
mkdir -p "$(dirname "$LOG")" 2>/dev/null
: > "$LOG" 2>/dev/null || { echo "无法写入日志: $LOG" >&2; exit 1; }

N_PASS=0; N_WARN=0; N_FAIL=0

line() { printf '%s\n' "$*"; }
report() { printf '%s\n' "$*" | tee -a "$LOG"; }
raw()    { printf '%s\n' "$*" >> "$LOG"; }

pass() { report "[PASS] $1 :: $2"; N_PASS=$((N_PASS+1)); }
warn() { report "[WARN] $1 :: $2"; N_WARN=$((N_WARN+1)); }
fail() { report "[FAIL] $1 :: $2"; N_FAIL=$((N_FAIL+1)); }
info() { raw   "       $1 :: $2"; }

section() { report ""; report "---- $1 ----"; }

has() { command -v "$1" >/dev/null 2>&1; }

# 读取节点首行（只读，覆盖 SYSROOT）
rnode() {
  local f="${ROOT}$1"
  if [ -r "$f" ]; then head -n1 "$f" 2>/dev/null | tr -d '\000\r\n\t' || echo ""; else echo ""; fi
}

# 固定只读命令集合（无 eval，安全）
cmd_out() {
  case "$1" in
    uname_r)   uname -r 2>/dev/null ;;
    lsmod)     lsmod 2>/dev/null ;;
    dmesg)     dmesg 2>/dev/null ;;
    blkid)     blkid 2>/dev/null ;;
    ipaddr)    ip -4 addr 2>/dev/null || ifconfig -a 2>/dev/null ;;
    *) echo "" ;;
  esac
}

# ============================================================
report "================================================================"
report " Dune HD Pro Vision 4K - 真机一键自检报告 (dune-selftest)"
report "================================================================"
report "生成时间      : $(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
report "日志文件      : $LOG"
report "运行模式      : $([ -n "$SYSROOT" ] && echo "离线 mock (SYSROOT=$SYSROOT)" || echo "真机只读自检")"
report "脚本版本      : 1.0 (R20-baseline)"
report "================================================================"

# ---------- 1. 系统身份 ----------
section "1. 系统身份 / 内核"
MODEL="$(rnode /proc/device-tree/model)"
COMPAT="$(tr '\000' ' ' < "${ROOT}/proc/device-tree/compatible" 2>/dev/null | tr -s ' ' || echo '')"
KREL="$(cmd_out uname_r)"
REL="$(rnode /etc/release-notes)"
[ -n "$MODEL" ] && pass "设备树型号" "$MODEL" || warn "设备树型号" "读取不到 /proc/device-tree/model"
case "$COMPAT" in
  *s905x4*|*sc2*) pass "SoC 兼容串" "$COMPAT" ;;
  "")             warn "SoC 兼容串" "读取不到" ;;
  *)              warn "SoC 兼容串" "非预期: $COMPAT" ;;
esac
case "$KREL" in
  4.9.269*) pass "内核版本" "$KREL（与 DV/vermagic 基线一致）" ;;
  "")       fail "内核版本" "读取不到 uname -r" ;;
  *)        warn "内核版本" "$KREL（预期 4.9.269，确认是否刷错包）" ;;
esac
case "$REL" in
  *R20*) pass "发布版本" "$(echo "$REL" | head -n1)" ;;
  "")    warn "发布版本" "/etc/release-notes 不存在" ;;
  *)     info "发布版本" "$(echo "$REL" | head -n1)（非 R20，按实际版本解读本报告）" ;;
esac

# ---------- 2. 引导卷标（R19 关键） ----------
section "2. 引导卷标 / 启动链"
CMDLINE="$(tr ' ' '\n' < "${ROOT}/proc/cmdline" 2>/dev/null | grep -E 'boot=LABEL|disk=LABEL' | tr '\n' ' ' || echo '')"
BLK="$(cmd_out blkid | grep -i 'DUNEHD' | head -n1)"
case "$CMDLINE" in
  *boot=LABEL=DUNEHD*) pass "cmdline 引导卷标" "$CMDLINE" ;;
  "")                  warn "cmdline 引导卷标" "未读到 boot=LABEL" ;;
  *)                   fail "cmdline 引导卷标" "非 DUNEHD: $CMDLINE" ;;
esac
if echo "$BLK" | grep -qi 'DUNEHD'; then pass "分区卷标" "$BLK"; else warn "分区卷标" "blkid 未见 DUNEHD（可能需 root 或非标准分区）"; fi

# ---------- 3. 有线网卡（R43 修正：4Pro 为外置 RTL8211F 千兆 PHY） ----------
section "3. 有线网卡 (Amlogic SC2 DWMAC + RTL8211F 千兆 PHY)"
if [ -d "${ROOT}/sys/class/net/eth0" ]; then
  pass "eth0 存在" "$(rnode /sys/class/net/eth0/address)"
  ETHDRV="$(readlink "${ROOT}/sys/class/net/eth0/device/driver" 2>/dev/null | xargs basename 2>/dev/null || echo '')"
  case "$ETHDRV" in
    *dwmac*|*stmmac*) pass "eth0 驱动" "$ETHDRV（内核内置 STMMAC）" ;;
    "")               info "eth0 驱动" "读不到 driver 链接（内核内置常无 sysfs 链接，非故障）" ;;
    *)                info "eth0 驱动" "$ETHDRV" ;;
  esac
  ETHSPEED="$(rnode /sys/class/net/eth0/speed)"
  case "$ETHSPEED" in
    1000) pass "eth0 速率" "1000 Mbps（外置 RTL8211F 千兆 PHY，正常）" ;;
    100)  info "eth0 速率" "100 Mbps（网线/对端协商为百兆，非故障）" ;;
    *)    info "eth0 速率" "$ETHSPEED（未 link 时为空属正常）" ;;
  esac
  CARRIER="$(rnode /sys/class/net/eth0/carrier)"
  [ "$CARRIER" = "1" ] && pass "eth0 载波" "已插网线 link up" || info "eth0 载波" "无载波（未插网线或未启用，非故障）"
else
  warn "eth0 存在" "未发现 eth0"
fi

# ---------- 4. WiFi（R20 博通固件） ----------
section "4. WiFi (Broadcom BCM43752A2 / AP6275P PCIe WiFi6)"
if [ -d "${ROOT}/sys/class/net/wlan0" ]; then pass "wlan0 存在" "$(rnode /sys/class/net/wlan0/address)"; else warn "wlan0 存在" "未发现 wlan0（未启用 WiFi 时属正常）"; fi
LM="$(cmd_out lsmod)"
FWDIR="${ROOT}/usr/lib/kernel-overlays/base/lib/firmware/brcm"
for m in brcmfmac brcmfmac_pcie; do
  echo "$LM" | grep -qi "^$m" && pass "内核模块 $m" "已加载" || info "内核模块 $m" "未加载（内置时 lsmod 不可见，属正常）"
done
if [ -e "${FWDIR}/pcie/nvram_ap6275p.txt" ]; then
  NVRAM="$(head -n3 "${FWDIR}/pcie/nvram_ap6275p.txt" 2>/dev/null | tr '\n' ' ')"
  pass "AP6275P nvram" "$NVRAM"
else
  warn "AP6275P nvram" "未找到 pcie/nvram_ap6275p.txt"
fi
if [ -e "${FWDIR}/pcie/fw_bcm43752a2_pcie_ag.bin" ]; then pass "BCM43752A2 固件" "存在（R20 已升 6470abe）"; else warn "BCM43752A2 固件" "未找到"; fi

# ---------- 5. 蓝牙（R20） ----------
section "5. 蓝牙 (Broadcom BCM4362A2 / ttyS1 hciattach)"
if [ -d "${ROOT}/sys/class/bluetooth/hci0" ]; then pass "hci0 存在" "$(rnode /sys/class/bluetooth/hci0/address)"; else warn "hci0 存在" "未发现 hci0（蓝牙未开时属正常）"; fi
for m in btbcm hci_uart btusb; do
  echo "$LM" | grep -qi "^$m" && pass "内核模块 $m" "已加载" || info "内核模块 $m" "未加载（内置或未启用）"
done
HCD="${FWDIR}/BCM4362A2.hcd"
if [ -e "$HCD" ]; then pass "BCM4362A2 HCD" "存在（4Pro 原厂专用版保留）"; else warn "BCM4362A2 HCD" "未找到"; fi

# ---------- 6. 声卡 / AUCPU（R43：aucpu -2 为已知权衡，降级 info） ----------
section "6. 声卡 / AUCPU 固件"
CARDS="$(cat "${ROOT}/proc/asound/cards" 2>/dev/null | tr '\n' ' ' || echo '')"
[ -n "$CARDS" ] && pass "声卡枚举" "$CARDS" || warn "声卡枚举" "/proc/asound/cards 为空"
AUCPU="${ROOT}/usr/lib/kernel-overlays/base/lib/firmware/aucpu_fw.bin"
if [ -e "$AUCPU" ]; then
  SUM="$(sha256sum "$AUCPU" 2>/dev/null | cut -d' ' -f1)"
  case "$SUM" in
    73c7dfdcb62e728645147272bc9242e587caece82c9d1b84f1bfc3069fa3e33f) pass "aucpu_fw.bin" "SHA256 与原厂提取版一致" ;;
    "") pass "aucpu_fw.bin" "存在（本环境无 sha256sum 未校验）" ;;
    *)  warn "aucpu_fw.bin" "SHA256 不符: $SUM" ;;
  esac
else
  info "aucpu_fw.bin" "未打包（beta4+ 为修卡 logo 反复重启，刻意回退为按需加载）"
fi
DMESG="$(cmd_out dmesg)"
if echo "$DMESG" | grep -qi 'aucpu_fw.*fail'; then
  info "AUCPU 启动日志" "aucpu_fw load fail(-2)：已知权衡，启动瞬态，音频枚举正常后不影响播放"
else
  pass "AUCPU 启动日志" "未见 aucpu_fw load fail"
fi

# ---------- 7. GPU（Mali） ----------
section "7. 显卡 (ARM Mali-G31 MP2)"
for d in /dev/mali0 /dev/mali; do [ -e "${ROOT}$d" ] && pass "Mali 设备节点" "$d"; done
if echo "$LM" | grep -qi 'mali'; then pass "Mali 内核模块" "已加载"; else info "Mali 内核模块" "lsmod 未见（可能内置或未触发加载）"; fi

# ---------- 8. Dolby Vision / VS10 ----------
section "8. 杜比视界 / VS10"
if echo "$LM" | grep -qi 'dovi'; then pass "dovi 模块" "已加载"; else warn "dovi 模块" "lsmod 未见 dovi（播放 DV 片源时才加载，属正常）"; fi
DVN="$(tr ' ' '\n' < "${ROOT}/proc/cmdline" 2>/dev/null | grep -iE 'dovi|vs10|dv_' | tr '\n' ' ' || echo '')"
[ -n "$DVN" ] && info "cmdline DV 参数" "$DVN" || info "cmdline DV 参数" "无（正常，DV 由 setting 控制）"

# ---------- 9. 服务 ----------
section "9. 关键服务 (SSH / JSON-RPC 8080)"
# [R42] 8080 检测加固：旧版用 curl -m 3 + 仅 POST，冷启动瞬间 webserver 尚未绑定
#   或单次请求超时即误报 FAIL（真机 beta5 kodi.log 证伪：JSONRPC Server 已 Successfully
#   initialized，仅自检脚本误判）。新逻辑：先看端口是否在听（区分"未启动"与"忙/慢"），
#   再 GET/POST 两种调用各试一次、超时放宽到 8s；端口在听但未即时响应降级为 warn 而非 fail。
PORT8080="$(cat "${ROOT}/proc/net/tcp" "${ROOT}/proc/net/tcp6" 2>/dev/null | awk '$2 ~ /:1F90$/ && $4 ~ /^0A$/ {n++} END{print n+0}')"
if has curl; then
  RPC="$(curl -s -m 8 -H 'Content-Type: application/json' -d '{"jsonrpc":"2.0","method":"JSONRPC.Version","id":1}' http://127.0.0.1:8080/jsonrpc 2>/dev/null)"
  [ -z "$RPC" ] && RPC="$(curl -s -m 8 -G --data-urlencode 'request={"jsonrpc":"2.0","method":"JSONRPC.Version","id":1}' http://127.0.0.1:8080/jsonrpc 2>/dev/null)"
  case "$RPC" in
    *'"result"'*) pass "JSON-RPC 8080" "响应正常（POST/GET）" ;;
    "")
      if [ "${PORT8080:-0}" -gt 0 ]; then
        warn "JSON-RPC 8080" "端口已监听但请求未响应（Kodi 刚启动或繁忙，稍后重试；非确定故障）"
      else
        fail "JSON-RPC 8080" "端口未监听（webserver 未启动）——实机请用 curl http://<IP>:8080/jsonrpc 复核"
      fi
      ;;
    *) warn "JSON-RPC 8080" "异常响应: $(echo "$RPC" | head -c 120)" ;;
  esac
else
  info "JSON-RPC 8080" "环境无 curl，跳过"
fi
if [ -r "${ROOT}/proc/net/tcp" ] || has nc; then
  SSHPORT="$(cat "${ROOT}/proc/net/tcp" 2>/dev/null | awk '$2 ~ /:0016$/ {n++} END{print n+0}')"
  [ "${SSHPORT:-0}" -gt 0 ] && pass "SSH 22 端口" "监听中" || info "SSH 22 端口" "未监听（如已关闭 SSH 属正常）"
fi

# ---------- 10. Kodi / 皮肤 / 插件 ----------
section "10. Kodi / 皮肤 / 插件"
SKIND="${ROOT}/usr/share/kodi/addons/skin.estuary.modv2"
[ -d "$SKIND" ] && pass "皮肤 Estuary MOD V2" "已安装（官方皮肤，无自研皮肤）" || warn "皮肤 Estuary MOD V2" "未发现皮肤目录"
FEAT="${ROOT}/usr/lib/coreelec/dune_diagnostics.py"
[ -e "$FEAT" ] && pass "dune-features 功能脚本" "已安装" || warn "dune-features 功能脚本" "未发现"

# ---------- 11. 驱动清理残留（R20） ----------
section "11. 非 4Pro 驱动残留核查 (R20 清理)"
MODDIR="${ROOT}/usr/lib/kernel-overlays/base/lib/modules/4.9.269"
RESID=""
for pat in 'rtl8' 'rtl8723' 'rtl8822' 'qca' 'ath9k' 'ath10k' 'mt76' 'aic8800' 'openvfd'; do
  f="$(find "$MODDIR" -iname "${pat}*.ko" 2>/dev/null | head -n1)"
  [ -n "$f" ] && RESID="$RESID $(basename "$f")"
done
if [ -z "$RESID" ]; then pass "无关驱动残留" "未发现 RTL/QCA/ATH/MT76/AIC 等模块"; else warn "无关驱动残留" "$RESID（多为 USB 网卡/未加载，非故障）"; fi

# ---------- 12. dmesg 错误扫描 ----------
section "12. 内核日志错误扫描"
ERRN="$(echo "$DMESG" | grep -icE 'error|failed|call trace|oops|panic' || echo 0)"
info "dmesg 关键字计数" "$ERRN 行（含历史信息，需人工看下方摘录）"
echo "$DMESG" | grep -iE 'error|failed|call trace|oops|panic' | tail -n 15 >> "$LOG" 2>/dev/null

# ============================================================
report ""
report "================================================================"
report " 自检汇总: PASS=$N_PASS  WARN=$N_WARN  FAIL=$N_FAIL"
if [ "$N_FAIL" -eq 0 ]; then
  report " 总体结论: 核心项无 FAIL。WARN 多为未启用功能/未插线/内置驱动不可见，"
  report "           属正常现象；如实际功能异常请连同本日志一起反馈。"
else
  report " 总体结论: 存在 $N_FAIL 项 FAIL，请重点核对上方 [FAIL] 行并回传本日志。"
fi
report "================================================================"
report " 回传方式："
report "   1) U 盘拷贝：把 $LOG 复制到 U 盘后发给我；"
report "   2) SSH：scp root@<设备IP>:$LOG ./ ；"
report "   3) 直接把本文件全文粘贴到对话。"
report "================================================================"

exit 0
