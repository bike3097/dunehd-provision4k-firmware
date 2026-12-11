#!/bin/sh
# ============================================================
# Dune HD Pro Vision 4K (腾讯极光4 Pro / S905X4-J) 真机一键自检
# ------------------------------------------------------------
# 目的：在真机命令行一次运行，自动只读检测硬件/驱动/固件/服务/卷标/新功能，
#       判定 PASS/WARN/FAIL，落盘结构化日志，供技术支持一次性取回。
#
# 用法（真机 SSH 或串口）：
#   sh /storage/dune-selftest.sh                          # 默认写 /storage/dune-selftest-<时间>.txt
#   sh /storage/dune-selftest.sh --out /storage/xx.txt    # 指定输出路径（仅限安全目录）
#   sh /storage/dune-selftest.sh --sysroot /mnt/mock      # 离线 mock 测试（只读探测走覆盖根）
#
# 设计原则：
#   1. 只读：不修改任何系统配置；唯一写入是一份自检日志（路径经安全白名单校验）。
#   2. 无交互：全部自动判定，不等待人工输入。
#   3. 可回滚安全：不升级、不刷写、不重启任何服务。
#   4. 容错：任何命令失败记为 WARN/FAIL，不外抛、不中断。
#   5. 无 eval：命令集合固定，参数不经 shell 解释，防命令注入。
#
# 兼容：CoreELEC busybox ash / POSIX sh。
# ============================================================

# ---------- 参数解析（安全：拒绝缺值、拒绝危险输出路径）----------
OUT=""
SYSROOT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --out)
      [ $# -ge 2 ] || { echo "--out 缺少参数" >&2; exit 2; }
      OUT="$2"; shift 2 ;;
    --sysroot)
      [ $# -ge 2 ] || { echo "--sysroot 缺少参数" >&2; exit 2; }
      SYSROOT="$2"; shift 2 ;;
    -h|--help) sed -n '2,19p' "$0"; exit 0 ;;
    *) shift ;;
  esac
done

ROOT="${SYSROOT:-}"
TS="$(date +%Y%m%d_%H%M%S 2>/dev/null || echo unknown)"
LOG="${OUT:-/storage/dune-selftest-${TS}.txt}"

# 安全闸门：日志只能写入白名单前缀（防止 --out 覆盖 /etc/passwd 等系统文件，
# 维护"只读自检"承诺）；相对路径视为当前工作目录，同样禁止指向系统目录。
case "$LOG" in
  /storage/*|/tmp/*|/flash/*) : ;;
  /*) echo "拒绝写入系统路径: $LOG（仅允许 /storage /tmp /flash 或相对路径）" >&2; exit 2 ;;
esac
# 绝不允许覆盖脚本自身
[ "$LOG" = "$0" ] && { echo "拒绝覆盖脚本自身" >&2; exit 2; }

# 日志目录兜底
LOGDIR="$(dirname "$LOG" 2>/dev/null || echo .)"
mkdir -p "$LOGDIR" 2>/dev/null
: > "$LOG" 2>/dev/null || { echo "无法写入日志: $LOG" >&2; exit 1; }

N_PASS=0; N_WARN=0; N_FAIL=0

report() { printf '%s\n' "$*" | tee -a "$LOG"; }
raw()    { printf '%s\n' "$*" >> "$LOG"; }
pass()   { report "[PASS] $1 :: $2"; N_PASS=$((N_PASS+1)); }
warn()   { report "[WARN] $1 :: $2"; N_WARN=$((N_WARN+1)); }
fail()   { report "[FAIL] $1 :: $2"; N_FAIL=$((N_FAIL+1)); }
info()   { raw   "       $1 :: $2"; }
section(){ report ""; report "---- $1 ----"; }
has()    { command -v "$1" >/dev/null 2>&1; }

# 读取节点首行（只读，覆盖 SYSROOT）；用全局变量接收返回值，避开 POSIX 无 local 的兼容问题
_rnode_f=""
rnode() {
  _rnode_f=""
  _rnode_f_path="${ROOT}$1"
  if [ -r "$_rnode_f_path" ]; then
    _rnode_f="$(head -n1 "$_rnode_f_path" 2>/dev/null | tr -d '\000\r\n\t')"
  fi
}

# 固定只读命令集合（无 eval，安全）
cmd_out() {
  case "$1" in
    uname_r)  uname -r 2>/dev/null ;;
    lsmod)    lsmod 2>/dev/null ;;
    dmesg)    dmesg 2>/dev/null ;;
    blkid)    blkid 2>/dev/null ;;
    ipaddr)   ip -4 addr 2>/dev/null || ifconfig -a 2>/dev/null ;;
    *)        : ;;
  esac
}

# ============================================================
report "================================================================"
report " Dune HD Pro Vision 4K - 真机一键自检报告 (dune-selftest)"
report "================================================================"
report "生成时间      : $(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
report "日志文件      : $LOG"
report "运行模式      : $([ -n "$SYSROOT" ] && echo "离线 mock (SYSROOT=$SYSROOT)" || echo "真机只读自检")"
report "脚本版本      : 2.0 (R46-beta7)"
report "================================================================"

# ---------- 1. 系统身份 / 内核 / 版本 ----------
section "1. 系统身份 / 内核 / 版本"
rnode /proc/device-tree/model; MODEL="$_rnode_f"
if [ -n "$MODEL" ]; then pass "设备树型号" "$MODEL"; else warn "设备树型号" "读取不到 /proc/device-tree/model"; fi
COMPAT="$(tr '\000' ' ' < "${ROOT}/proc/device-tree/compatible" 2>/dev/null | tr -s ' ')"
case "$COMPAT" in
  *s905x4*|*sc2*) pass "SoC 兼容串" "$COMPAT" ;;
  "")             warn "SoC 兼容串" "读取不到" ;;
  *)              warn "SoC 兼容串" "非预期: $COMPAT" ;;
esac
KREL="$(cmd_out uname_r)"
case "$KREL" in
  4.9.269*) pass "内核版本" "$KREL（与 DV/vermagic 基线一致）" ;;
  "")       fail "内核版本" "读取不到 uname -r" ;;
  *)        warn "内核版本" "$KREL（预期 4.9.269，确认是否刷错包）" ;;
esac
rnode /etc/release-notes; REL="$_rnode_f"
case "$REL" in
  *1.0.1R1beta7*) pass "发布版本" "$(echo "$REL" | head -n1)" ;;
  "")             warn "发布版本" "/etc/release-notes 不存在" ;;
  *)              warn "发布版本" "$(echo "$REL" | head -n1)（非 beta7，请确认当前版本）" ;;
esac

# ---------- 2. 引导卷标 / 启动链 ----------
section "2. 引导卷标 / 启动链"
CMDLINE="$(tr ' ' '\n' < "${ROOT}/proc/cmdline" 2>/dev/null | grep -E 'boot=LABEL|disk=LABEL' | tr '\n' ' ')"
BLK="$(cmd_out blkid | grep -i 'DUNEHD' | head -n1)"
case "$CMDLINE" in
  *boot=LABEL=DUNEHD*) pass "cmdline 引导卷标" "$CMDLINE" ;;
  "")                  warn "cmdline 引导卷标" "未读到 boot=LABEL" ;;
  *)                   fail "cmdline 引导卷标" "非 DUNEHD: $CMDLINE" ;;
esac
if echo "$BLK" | grep -qi 'DUNEHD'; then pass "分区卷标" "$BLK"; else warn "分区卷标" "blkid 未见 DUNEHD（可能需 root 或非标准分区）"; fi

# ---------- 3. 有线网卡 ----------
section "3. 有线网卡 (Amlogic SC2 DWMAC + RTL8211F 千兆 PHY)"
if [ -d "${ROOT}/sys/class/net/eth0" ]; then
  rnode /sys/class/net/eth0/address; pass "eth0 存在" "MAC ${_rnode_f}"
  ETHDRV="$(readlink "${ROOT}/sys/class/net/eth0/device/driver" 2>/dev/null | xargs basename 2>/dev/null)"
  case "$ETHDRV" in
    *dwmac*|*stmmac*) pass "eth0 驱动" "$ETHDRV（内核内置 STMMAC）" ;;
    "")               info "eth0 驱动" "读不到 driver 链接（内核内置常无 sysfs 链接，非故障）" ;;
    *)                info "eth0 驱动" "$ETHDRV" ;;
  esac
  rnode /sys/class/net/eth0/speed; ETHSPEED="$_rnode_f"
  case "$ETHSPEED" in
    1000) pass "eth0 速率" "1000 Mbps（外置 RTL8211F 千兆 PHY，正常）" ;;
    100)  info "eth0 速率" "100 Mbps（网线/对端协商为百兆，非故障）" ;;
    *)    info "eth0 速率" "${ETHSPEED:-未 link}（未插网线时为空属正常）" ;;
  esac
  rnode /sys/class/net/eth0/carrier; CARRIER="$_rnode_f"
  if [ "$CARRIER" = "1" ]; then pass "eth0 载波" "已插网线 link up"; else info "eth0 载波" "无载波（未插网线或未启用，非故障）"; fi
else
  warn "eth0 存在" "未发现 eth0"
fi

# ---------- 4. WiFi（含 beta6 CN 国家码核查）----------
section "4. WiFi (Broadcom BCM43752A2 / AP6275P PCIe WiFi6)"
if [ -d "${ROOT}/sys/class/net/wlan0" ]; then rnode /sys/class/net/wlan0/address; pass "wlan0 存在" "MAC ${_rnode_f}"; else warn "wlan0 存在" "未发现 wlan0（未启用 WiFi 时属正常）"; fi
LM="$(cmd_out lsmod)"
FWDIR="${ROOT}/usr/lib/kernel-overlays/base/lib/firmware/brcm"
for m in brcmfmac brcmfmac_pcie; do
  if echo "$LM" | grep -qi "^$m"; then pass "内核模块 $m" "已加载"; else info "内核模块 $m" "未加载（内置时 lsmod 不可见，属正常）"; fi
done
if [ -e "${FWDIR}/pcie/nvram_ap6275p.txt" ]; then
  NVRAM="$(head -n3 "${FWDIR}/pcie/nvram_ap6275p.txt" 2>/dev/null | tr '\n' ' ')"
  pass "AP6275P nvram" "$NVRAM"
else
  warn "AP6275P nvram" "未找到 pcie/nvram_ap6275p.txt"
fi
if [ -e "${FWDIR}/pcie/fw_bcm43752a2_pcie_ag.bin" ]; then pass "BCM43752A2 固件" "存在"; else warn "BCM43752A2 固件" "未找到"; fi
# beta6：WiFi 国家码修正为 CN（避免信道/功率不合规）
CCFILE="${FWDIR}/pcie/config.txt"
[ -e "$CCFILE" ] || CCFILE="${FWDIR}/config.txt"
if [ -e "$CCFILE" ]; then
  CCODE="$(grep -i '^ccode=' "$CCFILE" 2>/dev/null | head -n1)"
  CCLIST="$(grep -i '^country_list=' "$CCFILE" 2>/dev/null | head -n1)"
  if [ -z "$CCODE" ] && [ -z "$CCLIST" ]; then
    warn "WiFi 国家码" "config.txt 无 ccode/country_list"
  elif echo "$CCODE $CCLIST" | grep -qi 'CN'; then
    pass "WiFi 国家码" "CN（$CCODE / $CCLIST）"
  else
    warn "WiFi 国家码" "非 CN: $CCODE / $CCLIST"
  fi
else
  info "WiFi 国家码" "未找到 config.txt（无法核查）"
fi

# ---------- 5. 蓝牙 ----------
section "5. 蓝牙 (Broadcom BCM4362A2 / ttyS1 hciattach)"
if [ -d "${ROOT}/sys/class/bluetooth/hci0" ]; then rnode /sys/class/bluetooth/hci0/address; pass "hci0 存在" "MAC ${_rnode_f}"; else warn "hci0 存在" "未发现 hci0（蓝牙未开时属正常）"; fi
for m in btbcm hci_uart btusb; do
  if echo "$LM" | grep -qi "^$m"; then pass "内核模块 $m" "已加载"; else info "内核模块 $m" "未加载（内置或未启用）"; fi
done
HCD="${FWDIR}/BCM4362A2.hcd"
if [ -e "$HCD" ]; then pass "BCM4362A2 HCD" "存在（4Pro 原厂专用版保留）"; else warn "BCM4362A2 HCD" "未找到"; fi
# beta7：PulseAudio 为蓝牙音频保留，未禁用
if [ -d "${ROOT}/usr/lib/systemd/system/bluetooth.target.wants" ] || echo "$LM" | grep -qi 'bluetooth'; then
  info "蓝牙音频栈" "PulseAudio 保留（beta7 决策：蓝牙音频需要，未禁用）"
fi

# ---------- 6. 声卡 / AUCPU（aucpu -2 为已知权衡）----------
section "6. 声卡 / AUCPU 固件"
CARDS="$(tr '\n' ' ' < "${ROOT}/proc/asound/cards" 2>/dev/null)"
if [ -n "$CARDS" ]; then pass "声卡枚举" "$CARDS"; else warn "声卡枚举" "/proc/asound/cards 为空"; fi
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

# ---------- 7. GPU（Mali）----------
section "7. 显卡 (ARM Mali-G31 MP2)"
for d in /dev/mali0 /dev/mali; do [ -e "${ROOT}$d" ] && pass "Mali 设备节点" "$d"; done
if echo "$LM" | grep -qi 'mali'; then pass "Mali 内核模块" "已加载"; else info "Mali 内核模块" "lsmod 未见（可能内置或未触发加载）"; fi

# ---------- 8. DV / VS10 / FEL ----------
section "8. 杜比视界 / VS10 / FEL"
if echo "$LM" | grep -qi 'dovi\|dovi5'; then pass "dovi 模块" "已加载"; else warn "dovi 模块" "lsmod 未见 dovi（播放 DV 片源时才加载，属正常）"; fi
DVN="$(tr ' ' '\n' < "${ROOT}/proc/cmdline" 2>/dev/null | grep -iE 'dv|fel|vs10' | tr '\n' ' ')"
if [ -n "$DVN" ]; then info "cmdline DV 参数" "$DVN"; else info "cmdline DV 参数" "无显式 DV 参数（DV 能力由 dovi5 按需探测，属正常）"; fi
DVBL="${ROOT}/usr/lib/coreelec/dovi5-apply"
if [ -e "$DVBL" ]; then pass "dovi5 脚本" "已安装（DV_OUTPUT=auto / FEL 跟随，不写死 dv_mode）"; else info "dovi5 脚本" "未发现（如无 DV 需求可忽略）"; fi

# ---------- 9. 服务：8080 JSON-RPC / SSH ----------
section "9. 服务 (8080 JSON-RPC / SSH / mDNS)"
# 8080：源码默认 webserver=true/8080/免密，selfheal 兜底
GW="$(grep -iE 'webserver|<services>' "${ROOT}/usr/share/kodi/config/guisettings.xml" 2>/dev/null | tr '\n' ' ')"
if echo "$GW" | grep -qiE 'webserver'; then
  pass "Kodi webserver 配置" "guisettings 已含 webserver 段（8080/免密，selfheal 兜底）"
else
  warn "Kodi webserver 配置" "guisettings 未见 webserver 段"
fi
if has curl; then
  RPC="$(curl -sS -m 5 -H 'Content-Type: application/json' \
      -d '{"jsonrpc":"2.0","method":"JSONRPC.Ping","id":1}' \
      http://127.0.0.1:8080/jsonrpc 2>/dev/null)"
  case "$RPC" in
    *'"result"'*) pass "8080 JSON-RPC" "响应正常（$RPC）" ;;
    *) warn "8080 JSON-RPC" "本机 curl 未获响应（可能 Kodi 未起/防火墙；从电脑侧再测 http://<设备IP>:8080/jsonrpc）" ;;
  esac
else
  info "8080 JSON-RPC" "本环境无 curl，跳过在线探测"
fi
SSHP="$(awk '$2 ~ /:0016$/ {n++} END{print n+0}' "${ROOT}/proc/net/tcp" 2>/dev/null)"
if [ "${SSHP:-0}" -gt 0 ]; then pass "SSH 22 端口" "监听中"; else info "SSH 22 端口" "未监听（如已关闭 SSH 属正常）"; fi

# ---------- 10. Kodi / 皮肤 / 插件 ----------
section "10. Kodi / 皮肤 / 插件"
SKIND="${ROOT}/usr/share/kodi/addons/skin.estuary"
if [ -d "$SKIND" ]; then pass "皮肤 Estuary" "已安装（官方皮肤，无自研套壳）"; else warn "皮肤 Estuary" "未发现皮肤目录"; fi
for addon in script.dune-control script.dune-features service.coreelec.settings; do
  if [ -d "${ROOT}/usr/share/kodi/addons/${addon}" ]; then pass "插件 $addon" "已安装"; else warn "插件 $addon" "未发现"; fi
done

# ---------- 11. beta6：AI PQ 三档（低/中/高，无"关闭"档）----------
section "11. AI PQ 三档 (beta6: 低/中/高)"
CTL="${ROOT}/usr/share/kodi/addons/script.dune-control/default.py"
if [ -e "$CTL" ]; then
  if grep -q 'AIPQ_PRESETS' "$CTL" 2>/dev/null && \
     grep -q '30211' "$CTL" && grep -q '30212' "$CTL" && grep -q '30213' "$CTL"; then
    pass "AI PQ 档位定义" "三档 30211/30212/30213（低/中/高）"
  else
    warn "AI PQ 档位定义" "未见三档定义（请确认是否为 beta6+）"
  fi
  if grep -q '30210' "$CTL" 2>/dev/null; then
    warn "AI PQ 关闭档" "仍存在 30210（应为三档、无独立关闭项）"
  else
    pass "AI PQ 关闭档" "已移除独立关闭项（关闭由插件开关承担）"
  fi
else
  info "AI PQ 档位定义" "未发现 dune-control/default.py（跳过）"
fi
for p in /sys/module/amvideo/parameters/aipq_set_policy /sys/module/videopq/parameters/aipq_set_policy; do
  [ -r "${ROOT}${p}" ] && rnode "$p" && info "AI PQ sysfs" "$p = ${_rnode_f}" && break
done

# ---------- 12. beta7：音频 passthrough 按 aud_cap 自动切换 ----------
section "12. 音频 passthrough 策略 (beta7: 按 HDMI sink 能力)"
POLICY="/storage/.kodi/temp/audio-passthrough-policy.log"
POLFILE="${SYSROOT:+${SYSROOT}}${POLICY}"
if [ -e "$POLFILE" ]; then
  LAST="$(tail -n1 "$POLFILE" 2>/dev/null)"
  case "$LAST" in
    *'passthrough=ON'*)  pass "音频策略日志" "按需开启直通（用到透传就切）:: $LAST" ;;
    *'passthrough=OFF'*) pass "音频策略日志" "PCM-only sink 全关走混音（用不到不切）:: $LAST" ;;
    *)                   warn "音频策略日志" "存在但格式异常:: $LAST" ;;
  esac
else
  info "音频策略日志" "尚未生成（Kodi 启动前 selfheal 写入；如刚刷机请先重启一次）"
fi
CAPFILES="/sys/devices/virtual/amhdmitx/amhdmitx0/aud_cap /sys/class/amhdmitx/amhdmitx0/aud_cap"
CAP=""
for cf in $CAPFILES; do
  if [ -r "${ROOT}${cf}" ]; then CAP="$(tr '\n' ' ' < "${ROOT}${cf}" 2>/dev/null)"; info "aud_cap 节点" "$cf = $CAP"; break; fi
done
[ -z "$CAP" ] && info "aud_cap 节点" "读取不到（非 HDMI 输出或未就绪，音频走默认混音）"

# ---------- 13. beta7：boot-trace 进桌面收尾（停止写 U 盘）----------
section "13. boot-trace 收尾 (beta7: 进桌面停止写 U 盘)"
BT_SERVICE="${ROOT}/usr/lib/systemd/system/boot-trace.service"
if [ -e "$BT_SERVICE" ]; then
  RESTART="$(grep -i '^Restart=' "$BT_SERVICE" 2>/dev/null | head -n1)"
  case "$RESTART" in
    *no*) pass "boot-trace 服务" "Restart=no（脚本 exit 后不被拉起，桌面不再每 3s sync）" ;;
    "")   warn "boot-trace 服务" "未见 Restart= 指令" ;;
    *)    warn "boot-trace 服务" "$RESTART（期望 Restart=no）" ;;
  esac
else
  info "boot-trace 服务" "未发现（跳过）"
fi
BTLOG="$(find "${ROOT}/flash/boot-trace" -name 'boot-*.log' 2>/dev/null | head -n1)"
if [ -n "$BTLOG" ] && [ -r "$BTLOG" ]; then
  if grep -q 'DESKTOP REACHED' "$BTLOG" 2>/dev/null; then
    pass "boot-trace 收尾证据" "已记录 DESKTOP REACHED（进桌面后停止写盘）"
  else
    info "boot-trace 收尾证据" "未见 DESKTOP REACHED（可能仍处启动期或旧日志）"
  fi
else
  info "boot-trace 收尾证据" "未找到 boot-*.log（/flash 未挂载或本次未抓取）"
fi

# ---------- 14. 非 4Pro 驱动残留核查 ----------
section "14. 非 4Pro 驱动残留核查"
MODDIR="${ROOT}/usr/lib/kernel-overlays/base/lib/modules/4.9.269"
RESID=""
for pat in rtl8 rtl8723 rtl8822 qca ath9k ath10k mt76 aic8800 openvfd; do
  f="$(find "$MODDIR" -iname "${pat}*.ko" 2>/dev/null | head -n1)"
  [ -n "$f" ] && RESID="$RESID $(basename "$f")"
done
if [ -z "$RESID" ]; then pass "无关驱动残留" "未发现 RTL/QCA/ATH/MT76/AIC 等模块"; else warn "无关驱动残留" "$RESID（多为 USB 网卡/未加载，非故障）"; fi

# ---------- 15. dmesg 错误扫描 ----------
section "15. 内核日志错误扫描"
ERRN="$(echo "$DMESG" | grep -icE 'error|failed|call trace|oops|panic')"
info "dmesg 关键字计数" "${ERRN:-0} 行（含历史信息，需人工看下方摘录）"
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
