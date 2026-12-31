#!/bin/sh
# ============================================================
# Dune HD Pro Vision 4K (腾讯极光4 Pro / S905X4-J) 真机一键自检 + 日志打包
# ------------------------------------------------------------
# 目的：在真机命令行一次运行，自动只读检测硬件/驱动/固件/服务/卷标/新功能，
#       判定 PASS/WARN/FAIL；随后自动把排障所需日志打成一个 tar.gz 压缩包，
#       下次反馈只需回传这一个压缩包，无需逐个下载日志再手工打包。
#
# 用法（真机 SSH 或串口）：
#   sh /storage/dune-selftest.txt                   # 默认：自检 + 自动打包日志
#   sh /storage/dune-selftest.txt --no-bundle       # 只自检、不打包日志
#   sh /storage/dune-selftest.txt --out /storage/xx.txt  # 指定报告路径（仅限安全目录）
#   sh /storage/dune-selftest.txt --sysroot /mnt/mock    # 离线 mock 测试（只读探测走覆盖根）
#
# 设计原则：
#   1. 只读系统：不修改任何系统配置；写入仅限 /storage 下两份产物——
#      自检报告(*.txt) 与 日志压缩包(*.tar.gz)，路径经安全白名单校验。
#   2. 无交互：全部自动判定，不等待人工输入。
#   3. 可回滚安全：不升级、不刷写、不重启任何服务。
#   4. 容错：任何单项失败记为 WARN/FAIL 或跳过，不外抛、不中断整体。
#   5. 无 eval：命令集合固定，参数不经 shell 解释，防命令注入。
#
# 兼容：CoreELEC busybox ash / POSIX sh。
# ============================================================

# ---------- 参数解析（安全：拒绝缺值、拒绝危险输出路径）----------
OUT=""
SYSROOT=""
BUNDLE=1
while [ $# -gt 0 ]; do
  case "$1" in
    --out)
      [ $# -ge 2 ] || { echo "--out 缺少参数" >&2; exit 2; }
      OUT="$2"; shift 2 ;;
    --sysroot)
      [ $# -ge 2 ] || { echo "--sysroot 缺少参数" >&2; exit 2; }
      SYSROOT="$2"; shift 2 ;;
    --no-bundle)
      BUNDLE=0; shift ;;
    -h|--help) sed -n '2,21p' "$0"; exit 0 ;;
    *) shift ;;
  esac
done

ROOT="${SYSROOT:-}"
# [R128/v4.2] 自检脚本自身版本提前到文件名生成之前定义，使报告与日志包文件名
#   直接带 v<版本号>，一眼即可区分是哪个脚本版本跑出来的，避免新旧报告混淆。
#   唯一真源仍在此处（下方版本说明块不再重复赋值）。
SELFTEST_VER="6.12"
# [v6.12][R275 beta118 真机动态调试] 修正 103 回退模块已知 WARNING 块剥离边界：
#   4.9.269 arm64 会把 `---[ end trace ]---` 打印在栈回溯之前，其后还有第二个
#   `Call trace:` 与 `Exception stack`；v6.11 在 end trace 就结束剥离，导致真机
#   把 103 已知非致命的 __local_bh_enable_ip WARNING 误判为独立内核崩溃 FAIL。
#   改为识别 Amlogic printk 硬中断前缀 `]h`：命中该 WARNING 后跳过整段 `]h` 硬中断
#   栈（含 end trace 后的 Call trace，最多 600 行），直到下一条正常内核日志；
#   其它任何 WARNING/Oops/panic/BUG 仍 FAIL。
# [v6.11][R274 beta117 启动循环] 4Pro 回退已知可启动 103.20.56.42 预编译 dhdpci.ko：
#   自检识别运行态 DHD 版本；仅对 103 已知非致命的版本符号告警（<=400 行）与单个
#   __local_bh_enable_ip WARNING 块做白名单归类（不掩盖其它 WARNING/Oops/panic），
#   20s 核验 overlay 必须为 103.20.56.42 已知可启动模块；101 源码模块不得再装入镜像。
# [v6.10][R272 虚拟环绕完善] 新增 20t 只读核验：插件/覆盖模板/刷入安全/当前开关状态/
#   Kodi 音频设备与 2.0 声道覆盖情况；日志包补采 vsurround 配置、状态输出与 guisettings。
# [v6.8][R262 截图/续播复查] 20s 增补：详情页续播按钮改由 C++ 控制显隐（皮肤不再写
#   ListItem.IsResumable）、ess-hw-detect 在 4Pro 上 fip_display=not_present /
#   led_indicator=present（strip-blue/red/green 或 *-0045）。
# [v6.7][R261 真机日志复查] 新增 20s：快进/快退键位单次 30s 步进与 OSD 按钮核验、
#   DHD 103 overlay 残留/版本符号不匹配与 WARNING: CPU 检查、截屏 R261 clean overlay 日志；
#   内核崩溃硬信号补 4.9 实际大小写 "Call trace:"。
# [v6.6][R258 原厂固件内核/DTS 对齐] 新增 20r：只读核验 VRTC 节点/rtc0(aml_vrtc)、
#   ADC keypad 输入设备、TCA6507 ctl_gpio 与标准 LED class、dwc3 high-speed 属性，
#   并校验 R258 已修复噪声回归；防止旧 DTB/旧内核未生效。
# [v6.5][R257 内核噪声治理] KNOWN_NOISE 收窄：移除 R257 已在内核/媒体模块/DTB
#   源头修复的 18 类启动日志（CVBS/ION/胶片颗粒/DMA池/ASoC T9015/TDM控制/USB hub/
#   dwc3 dr_mode/hidepid=invisible/cgroup2 nsdelegate/rtc hctosys/缓存层级/asoc debug/
#   media_clock 门控/mux 等），并新增“R257 内核噪声源头治理”零命中校验，
#   防止补丁未随镜像生效时被旧白名单吞掉。
# [v6.4][R248 日志复查] 20k 默认图标清单补齐 8 个 DefaultAddon*.png（33→41）；
#   验收4 decoder timeout 排除停播 CloseFile 2 秒内的 flush 超时误报；
#   新增 20p：Emby 后台探测(VideoThumbLoader) 0 次、FastVFS 视频并行预取(kernel/INFO)、
#   8 个 DefaultAddon* 缺图日志 0 命中。
# [v6.3][R239 AI PQ/搜索入口] 21 节新增保存档位与 aipq_set_policy 运行态一致性检查；
#   UNITS 增 picture-preset-restore.service；日志包补采 VXP 持久化档位。
# [v6.3][R238 双轨 ISO 花屏/TinyPPI 行/时间码] 新增 20o：DTS 配对补丁/皮肤 itemgap/秒级时间码；
#   验收4 的 decoder timeout 只统计当前版本日志（kodi.old 仅当固件版本与当前一致），避免升级后旧版残留误报。
# [v6.1][R235 TinyPPI 2.13.0] 20j-6 迁移标记升级为 .dune_web_default_v2（旧 v1 标记也强制重新开启一次，
#   修复 8099 仍不监听）；新增 20m：核验系统 TinyPPI 2.13.0、Dune 4.9 内核/VS10/合成 DV 补丁特征、
#   TinyPPI.Service 属性与 2.7.6 旧用户副本/旧包缓存/旧备份清理。
# [v6.0][R233 审计修复] 20j-6 尊重用户主动关闭：web_enabled=false 且迁移标记存在时，
#   不再把“无 dashboard listening on”误判为 FAIL；仍对无迁移标记的旧配置/旧脚本判 FAIL。
# [v5.9][R232 beta82 日志复查收口] 新增 20l：kodi.log 不再出现 JSONRPC enum/Array element
#   参数不匹配（R228 同源）、libinput 不支持 key repeat 的 debug 噪声（补丁 118）；
#   并核验镜像默认 sources.xml 含 programs/files/games 空标签，消除 3 条 malformed 提示。
# [v5.8][R231 beta82 日志复查] 新增 20k：影片根页默认图标/空“已观看/%”条件核验、
#   kodi.bin 含 R231 点击回退标记、kodi.log 无 Default*.png missing texture；
#   配合 beta82 回传根页点击无反应（补丁 117）与 UI 空标签修复。
# [v5.7][R230 beta82 回传复测] 验收4 decoder timeout 只统计真实解码超时
#   (`CAMLCodec::GetPicture ... decoder timeout` / `decoder timeout - elf:[...ms]`)，
#   不再把正常配置行 `CAMLCodec::OpenDecoder decoder timeout: 5s` 误报为 FAIL。
# [v5.6][R229 TinyPPI 8099] 20j-6 只读核验 TinyPPI 网页仪表板默认值/一次性迁移/启动监听日志；
#   解决全新刷机 web_enabled 默认 false 导致 8099 不监听（并非 Kodi 21.3 不支持）。
# [v5.5][R228 beta82 日志复查] 20i FilteredMovies 版本改为跨行 XML 安全解析；
#   新增 20j：OSD 面板/TinyPPI.Service 属性、插件信息/设置页高度、向导 InstallAddon 空参、
#   播放记忆 Player.GetItem 非法参数、FastVFS HTTP 字幕扫描 404、evrepeat ENOSYS/udev 规则；
#   日志回归只看本次 kodi.log，避免升级前 kodi.old.log 造成误报。
# [v5.4][R227 beta82 六项真机验收] 新增 20i 只读验收证据段：旧插件/多版本残留、
#   R223 首次点击插件静态修复与日志、R222 Emby ISO/MKV 单层缓存与 CFileCache 证据、
#   decoder timeout 播放稳定性、R219 DTB 六类 dmesg 噪声 0 命中、FilteredMovies 版本与残留；
#   日志包补采 legacy-addons-cleanup.log。只读不改系统，UI/DV/音频仍需人工确认。
# [R195/v5.2] v5.1 日志 vs 当前 rc155 皮肤对齐：
#   - 停止键 70046 改为同时识别 OsdMenuRow 公共类的 <param name="id" value="70046"/> 传参
#     （原仅查 id="70046" 导致 rc155 误报 WARN）；
#   - 新增文件维护服务检查：/usr/bin/kodi-fs-maintain 存在/可执行/语法通过 + service/timer 存在，
#     直接对应 beta71 真机 kodi-fs-maintain-boot.service 203/EXEC 失败。
# [R136/v4.5] 新增 20d 皮肤按钮样式诊断：确认框标题 id1 / 新按钮纹理 / 确认与选择框无 onclick 注入。
# [R142/v4.7][R137 口径恢复] 8080 Web 服务恢复默认开启 kodi/kodi 诊断口径（配置/认证缺失提示 + 在线探测）。
# [R142/v4.7] Kodi 启动失败闭环：kodi.bin 不存在且 kodi.service 处于 failed/activating 或已自动重启
#   >=3 次时判 FAIL，避免 beta58 的 SQLite soname 故障被误报成普通 WARN、汇总仍 FAIL=0。
# [v4.8][beta65+/R155 源码对齐] 新增 20e 原生 Emby / 内置 FastVFS 真机运行态核验：
#   kodi.bin 关键符号、Emby 设置项/中文文案、密码不落盘、emby_session.json 结构与 0600 权限、
#   MyVideos DB 的 emby:// 条目、同步/播放日志、FastVFS 旁路日志，以及 kodi.log 敏感信息扫描
#   （只报命中类型/数量，绝不打印密码、token、带签名 URL 或会话内容）。
#   新增 20f Kodi 21 v2 扁平配置/自愈标记/skin-selfheal 日志/默认缓存=4 与 24h/C 区检查，
#   并按 R152 校验 kodi.service/kodi-autostart/kodi-waitonnetwork、skin-selfheal 与 RAM/tmpfs
#   关机同步单元的时序（只读读 unit 文件/日志，不改系统）。
# [v4.9][beta66/R156-R159 源码对齐] 新增 20g 修复上线核验：
#   R156 皮肤 rc139 窗口内存属性与 dune-control 1.0.7 防连按/窗口属性；
#   R157 SSH 初始化标记、rollback 兜底/退出码、dv-tune 偏好保存、tmpfs 配置路径（未打包时跳过）；
#   R158 向导 SSH/SMB 单选按钮字体/垂直居中；R159 CoreELEC-settings 蓝牙/OBEX reply 形参反汇编核验。
# [v5.0][beta67/R164 死机修复上线核验] 新增 20h：
#   向导 1500/1501 动态 visible 竞态、kodi.bin ABI 门禁（PersistSettings 错折叠/析构无返回）、
#   kodi.sh gdb 看门狗与 EDID 恢复自动重启、disp_cap 兜底、boot-trace 关机约束/180s 超时，
#   以及运行态 kodi.log 0 TTF / ProbeResolutions failed / focus failed / 卡死 gdb 检查。
# [v5.3][R212 真机日志降噪] 升级后旧 kodi.log 版本识别（跳过旧版日志的 0 TTF/ProbeResolutions 误判）；
#   HDMI 无 EDID 时 kodi.service 处于 R164 90s 等待期不判 FAIL，仅 WARN 并提示；boot-trace
#   180s 取证区间内 /flash=rw 与未收尾不判 WARN；WiFi 运行时国家码优先采信 dhd 驱动日志；
#   新增皮肤字体资源可读/大小检查；日志包补采 /run/device-guard 兜底状态。
# [v5.1][R172 真机日志降噪] 8080 POSIX 探测 8 次/1s 有界重试（避让 Kodi 启动期）；
#   disp_cap 为空时 0 TTF / ProbeResolutions failed 降为 WARN（TV 未开，非固件故障，R164 自动重启）；
#   新增 Emby 对话框自定义窗口冲突（customEmby.xml）FAIL 门禁。
TS="$(date +%Y%m%d_%H%M%S 2>/dev/null || echo unknown)"
# mock 模式默认不写宿主 /storage（真机仍默认 /storage）
if [ -n "$SYSROOT" ] && [ -z "$OUT" ]; then
  LOG="/tmp/dune-selftest-v${SELFTEST_VER}-${TS}.txt"
else
  LOG="${OUT:-/storage/dune-selftest-v${SELFTEST_VER}-${TS}.txt}"
fi

# [R66/v2.9] 版本口径不再写死固件版本号：
#   SELFTEST_VER = 本自检脚本自身版本（人工维护，随脚本升级递增）
#   FW_VERSION   = 固件版本，运行时从 /etc/os-release 读取，beta17/18 自动跟随，不再漂移
# [R80/v3.0] 修正 WiFi 自愈误报：只取 selfheal 日志最后一段（本次启动）判定，
#   并把 pass 关键词 appeared 兼容为 present，消除冷启动成功后仍报 FAIL 的假阳性。
# [R82/v3.1] 内核日志错误扫描降噪：Amlogic 4.9.269 该机型固定启动 probe 噪声
#   （CVBS时钟/ion内存/DMA池/cbus寄存器/aucpu固件/VAD/ASoC路由/TDM/USB hub/
#   BIG FAT WARNING/systemd内核版本基线/BPF/dhd历史等，官方原厂同样存在、零功能影响）
#   归入白名单不计可疑；只有未知 error 或 call trace/oops/panic 硬故障信号才告警。
#   不改内核、不动 dtb、不重编驱动——纯报告层降噪。
# [R87/v3.2] 自愈联动降噪：wlan0 当前为真固件 MAC(10:2c:6b:*) 且健康时，把 WiFi 首载
#   (dhdpcie probe_attach/ramsize/max-retry + 伴随的 sdio_host NULL/CFG80211 not ready)
#   这批"已被 step0 硬件复位救回的历史 error"降为 INFO；wlan0 缺失/假 MAC 时不启用，
#   仍保留 WARN/FAIL，绝不掩盖真故障。与 wifi-selfheal 前移电源复位(P0)配套，达成
#   "开箱即用无 error 误报"。崩溃硬信号(Oops/Call Trace/panic)始终独立于降噪、必 FAIL。
# [R94/v4.0] 真机检测扩展：新增第 18-24 节（脚本/单元完整性、PPPoE 备用拨号、
#   dune-control 增强设置、AI PQ 节点/引擎、DV/VS10/显示输出、网络运行态、系统健康），
#   日志打包顺延为第 25 节；继续只读、不输出密码、POSIX/busybox 与 --sysroot mock 兼容。
# [R125/v4.1] 补播放页 R124/R125 真机核验（keymap/OSD 剧集入口/dune-control 命令），
#   并修复 --out 路径只查前缀、未拦 /storage/../etc 这类穿越的漏洞。
# [R128/v4.2] 报告与日志包文件名带 v<版本号>（dune-selftest-v4.2-*.txt /
#   dune-logs-v4.2-*.tar.gz），报告标题与 MANIFEST 同步显示，便于区分新旧版本。
#   版本真源已在文件上方参数解析前定义，此处不再重复赋值（避免漂移）。
# [R133/v4.3] 补齐近期修复自动诊断：新增 20d 节核验皮肤 rc127/rc134/rc135/rc136
#   关键修复、运行态主题四项是否同步、dune-control 1.0.6 AI PQ 列表与失败明细；
#   13 节增加 boot-trace 写前 rw 兜底/收尾证据与 /flash ro 检查；日志包补采皮肤设置。
# [R134/v4.4] 自检脚本 bug 修复：XML 检查剥离注释且按固定串匹配；grouplist 按出现次数
#   计数；rc136 变量兜底下留空主题项不再误报；gs_value 兼容单行/同行多 setting 的 XML。
FW_VERSION=""
for _vf in "${ROOT}/etc/os-release" "${ROOT}/usr/lib/os-release"; do
  if [ -r "$_vf" ]; then
    FW_VERSION="$(sed -n 's/^VERSION="\{0,1\}\([^"]*\)"\{0,1\}/\1/p' "$_vf" 2>/dev/null | head -n1)"
    [ -n "$FW_VERSION" ] && break
  fi
done
# release-notes 兜底（此处 rnode 尚未定义，直接读文件）
if [ -z "$FW_VERSION" ] && [ -r "${ROOT}/etc/release-notes" ]; then
  FW_VERSION="$(head -n1 "${ROOT}/etc/release-notes" 2>/dev/null | tr -d '\000\r\n\t')"
fi

# 安全闸门：日志只能写入白名单前缀（防止 --out 覆盖 /etc/passwd 等系统文件，
# 维护"只读自检"承诺）；相对路径（可能含 .. 指向任意目录）同样拒绝。
case "$LOG" in
  /storage/*|/tmp/*|/flash/*) : ;;
  *) echo "拒绝写入非白名单路径: $LOG（仅允许 /storage /tmp /flash 绝对路径）" >&2; exit 2 ;;
esac
# [R125] 前缀白名单不足以防目录穿越：/storage/../etc/passwd 仍匹配 /storage/*，
#   必须拒绝任何 . / .. 路径段与重复斜杠。
case "$LOG" in
  */../*|*/..|*/./*|*/.|*//*) echo "拒绝含 . 或 .. 或重复斜杠的路径: $LOG" >&2; exit 2 ;;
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
svc_active() { [ -z "$SYSROOT" ] && has systemctl && systemctl is-active --quiet "$1" 2>/dev/null; }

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
    uname_r)
      if [ -n "$SYSROOT" ]; then
        if [ -r "${ROOT}/proc/sys/kernel/osrelease" ]; then
          head -n1 "${ROOT}/proc/sys/kernel/osrelease" 2>/dev/null | tr -d '\r\n'
        else
          uname -r 2>/dev/null
        fi
      else
        uname -r 2>/dev/null
      fi ;;
    lsmod)
      if [ -n "$SYSROOT" ]; then
        [ -r "${ROOT}/proc/modules" ] && cat "${ROOT}/proc/modules" 2>/dev/null
      else
        lsmod 2>/dev/null
      fi ;;
    dmesg)
      if [ -n "$SYSROOT" ]; then
        [ -r "${ROOT}/proc/dmesg" ] && cat "${ROOT}/proc/dmesg" 2>/dev/null
      else
        dmesg 2>/dev/null
      fi ;;
    blkid)
      if [ -n "$SYSROOT" ]; then
        [ -r "${ROOT}/proc/blkid" ] && cat "${ROOT}/proc/blkid" 2>/dev/null
      else
        blkid 2>/dev/null
      fi ;;
    ipaddr)
      if [ -n "$SYSROOT" ]; then
        [ -r "${ROOT}/proc/net/ipaddr" ] && cat "${ROOT}/proc/net/ipaddr" 2>/dev/null
      else
        ip -4 addr 2>/dev/null || ifconfig -a 2>/dev/null
      fi ;;
    *) : ;;
  esac
}

# [R120 审计修复] Kodi guisettings 把 XML 特殊字符转义存储（& -> &amp; 等），
# 密码字段用于 Basic Auth 前须解码回原字符，否则含 & 的密码认证失败。
# &amp; 必须最后解，避免 &amp;lt; 被二次解码成 '<'。仅 5 个命名实体，busybox sed 可用。
gs_unescape() {
  sed -e 's/&quot;/"/g' -e "s/&apos;/'/g" \
      -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&amp;/\&/g'
}

# 读取 guisettings.xml 某项（兼容 <setting id="k">v</setting> 与 value="v"）
gs_value() {
  _gs_key="$1"; _gs_file="$2"; _gs_v=""
  [ -f "$_gs_file" ] || { printf ''; return 0; }
  # 先按标签边界拆行再取目标 setting，兼容 settings.xml 被压成单行/同行多个 setting
  _gs_line="$(xml_clean "$_gs_file" | sed 's/></>\n</g' | grep -m1 -F "id=\"${_gs_key}\"" 2>/dev/null)"
  [ -n "$_gs_line" ] || { printf ''; return 0; }
  _gs_v="$(printf '%s\n' "$_gs_line" | sed -nE 's|.*value="([^"]*)".*|\1|p' | head -n1)"
  if [ -z "$_gs_v" ]; then
    _gs_v="$(printf '%s\n' "$_gs_line" | sed -nE 's|.*>([^<]*)<.*|\1|p' | head -n1)"
  fi
  printf '%s' "$_gs_v" | gs_unescape
}

# 命中第一个存在的 sysfs/普通节点（相对 ROOT）：结果放 _fn_path（含 ROOT）与 _fn_rel（虚拟路径）
first_node() {
  _fn_path=""; _fn_rel="$1"
  for _fn_c in "$@"; do
    if [ -e "${ROOT}${_fn_c}" ]; then _fn_path="${ROOT}${_fn_c}"; _fn_rel="$_fn_c"; return 0; fi
  done
  return 1
}

# 读取简单 key=value 配置值（不 eval、不 source，安全处理任意字符）
cfg_val() {
  awk -F= -v k="$2" '$1==k {v=$2} END {gsub(/[ \t\r\n]/, "", v); print v}' "$1" 2>/dev/null
}

# 输出去掉 XML 注释后的内容（支持多行/行内注释），避免把注释里的示例标签当成已修复
xml_clean() {
  awk 'BEGIN{c=0} {
    line=$0; out=""
    while (length(line)>0) {
      if (c==0) {
        i=index(line,"<!--")
        if (i==0) { out=out line; line="" }
        else { out=out substr(line,1,i-1); line=substr(line,i+4); c=1 }
      } else {
        j=index(line,"-->")
        if (j==0) { line="" }
        else { line=substr(line,j+3); c=0 }
      }
    }
    print out
  }' "$1" 2>/dev/null
}
xml_has() { xml_clean "$1" | grep -qF "$2" 2>/dev/null; }

# [v4.8] 检查 guisettings 是否为 Kodi 21 CSettingsManager 能读取的 v2 扁平格式。
# 仅做只读解析，不修改文件；输出 v2:<direct_count> / bad:... / parse-error / absent / no-python。
gs_format_check() {
  _gf="$1"
  [ -f "$_gf" ] || { printf 'absent'; return 0; }
  if ! has python3; then
    printf 'no-python'; return 0
  fi
  python3 - "$_gf" 2>/dev/null <<'PY'
import sys
import xml.etree.ElementTree as ET

try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception:
    print("parse-error")
    raise SystemExit(0)
if root.tag != "settings":
    print("bad:root=%s" % root.tag)
    raise SystemExit(0)
version = root.get("version") or "?"
direct = []
nested = 0
legacy_attr = 0
for parent in root.iter():
    if parent is root:
        continue
    for child in parent:
        if child.tag == "setting":
            nested += 1
for child in root:
    if child.tag != "setting":
        continue
    sid = child.get("id") or ""
    direct.append(sid)
    if "value" in child.attrib:
        legacy_attr += 1
dups = len(direct) - len(set(direct))
missing_id = 1 if any(not sid for sid in direct) else 0
if version == "2" and nested == 0 and legacy_attr == 0 and dups == 0 \
        and missing_id == 0 and len(direct) > 0:
    print("v2:%d" % len(direct))
else:
    print("bad:ver=%s,nested=%d,value_attr=%d,direct=%d,dup=%d,no_id=%d" %
          (version, nested, legacy_attr, len(direct), dups, missing_id))
PY
}

# ============================================================
report "================================================================"
report " Dune HD / 腾讯极光 4Pro - 真机一键自检报告 (dune-selftest v${SELFTEST_VER})"
report "================================================================"
report "生成时间      : $(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
report "日志文件      : $LOG"
report "运行模式      : $([ -n "$SYSROOT" ] && echo "离线 mock (SYSROOT=$SYSROOT)" || echo "真机只读自检")"
report "脚本版本      : ${SELFTEST_VER} (原生 Emby/FastVFS 运行态、R151/R152 配置与开关机时序、R156-R159 修复上线核验、beta82 六项验收只读证据、日志脱敏；只读且不输出密码/token)"
report "固件版本      : ${FW_VERSION:-未读到（os-release/release-notes 均无）}（运行时读取，不随脚本写死）"
report "================================================================"

# ---------- 1. 系统身份 / 内核 / 版本 ----------
section "1. 系统身份 / 内核 / 版本"
rnode /proc/device-tree/model; MODEL="$_rnode_f"
if [ -n "$MODEL" ]; then pass "设备树型号" "$MODEL"; else warn "设备树型号" "读取不到 /proc/device-tree/model"; fi
COMPAT="$(tr '\000' ' ' 2>/dev/null < "${ROOT}/proc/device-tree/compatible" | tr -s ' ')"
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
# [R66/v2.9] 版本运行时判定，不再写死 beta7（beta17/18 一律自动跟随）
case "$FW_VERSION" in
  1.0.1R1*) pass "发布版本" "$FW_VERSION（来自 os-release，运行时读取）" ;;
  "")       warn "发布版本" "os-release / release-notes 均未读到版本号，请核对固件" ;;
  *)        pass "发布版本" "$FW_VERSION（非 1.0.1R1 系列，请确认是否刷错包）" ;;
esac

# ---------- 2. 引导卷标 / 启动链 ----------
section "2. 引导卷标 / 启动链"
CMDLINE="$(tr ' ' '\n' 2>/dev/null < "${ROOT}/proc/cmdline" | grep -E 'boot=LABEL|disk=LABEL' | tr '\n' ' ')"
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

# ---------- 4. WiFi（含 beta6 CN 国家码 + R49 真故障判定）----------
section "4. WiFi (Broadcom BCM43752A2 / AP6275P PCIe WiFi6)"
# [R49] 本次内核日志提前内联取（下方 DMESG 变量到第15节才赋值；此处独立取值），
#   用于区分"未启用 WiFi"（WARN）与"驱动 probe 失败导致 wlan0 缺失"（FAIL）。
WDMESG="$(cmd_out dmesg)"
WLAN_OK=0
[ -d "${ROOT}/sys/class/net/wlan0" ] && WLAN_OK=1
# dhdpcie 独立断言（R49）：dhd 驱动 probe 早期失败 = 已知 beta5→beta7 时序故障。
#   仅在 wlan0 缺失时作为 FAIL 证据；wlan0 正常时即便历史日志有残留也只记 info，
#   避免累计 dmesg 造成假 FAIL。
DHD_FAIL=0
echo "$WDMESG" | grep -qiE 'dhdpcie_probe_attach failed|dhdpcie_init.*failed|dhdpcie_pci_probe.*failed|_dhd_module_init: Failed to load driver|dhd_wifi_platform_load_pcie.*failed|dhd.*max retry reached' && DHD_FAIL=1
if [ "$WLAN_OK" -eq 1 ]; then
  rnode /sys/class/net/wlan0/address; pass "wlan0 存在" "MAC ${_rnode_f}"
  if [ "$DHD_FAIL" -eq 1 ]; then
    info "WiFi dhdpcie 探针" "本次 dmesg 含历史 dhd 失败记录，但 wlan0 已注册（曾自愈/重试成功），非当前故障"
  else
    pass "WiFi dhdpcie 探针" "未见 dhdpcie probe/max-retry 失败"
  fi
else
  if [ "$DHD_FAIL" -eq 1 ]; then
    fail "wlan0 存在" "未发现 wlan0，且 dmesg 有 dhdpcie probe/max-retry 失败（真故障，非'未启用'）"
    fail "WiFi dhdpcie 探针" "dhd 驱动加载失败链命中（dhdpcie_probe_attach / max retry reached）"
  else
    warn "wlan0 存在" "未发现 wlan0，dmesg 无 dhd 失败证据（未启用 WiFi 或 Wi-Fi 关闭属正常）"
    info "WiFi dhdpcie 探针" "无 dhd 失败记录；若确认已启用 WiFi 请查下方自愈日志与冷启动"
  fi
fi
# [R53/beta13] WiFi 自愈服务（dhdpcie_probe_attach 失败）：
#   升级后若 wlan0 曾缺失，wifi-selfheal 走 PCIe remove+rescan 重触发 probe，
#   （不再用无效的 modprobe 重载）并把结果写入日志。
WSLOG="${ROOT}/storage/.kodi/temp/wifi-selfheal.log"
if [ -f "$WSLOG" ]; then
  # [R80/v3.0] wifi-selfheal.log 为多次启动追加写，每段以 '=== wifi-selfheal start' 开头。
  #   冷启动成功段之前可能残留历史 FAIL 段（升级前失败），旧逻辑对整个文件 grep FAIL
  #   会把"最后一次冷启动已成功"误判为 FAIL。这里只取最后一段（本次启动）做判定。
  WSLAST="$(awk '/=== wifi-selfheal start/{blk=""} {blk=blk $0 ORS} END{printf "%s", blk}' "$WSLOG" 2>/dev/null)"
  [ -z "$WSLAST" ] && WSLAST="$(cat "$WSLOG" 2>/dev/null)"
  # 关键词兼容：现行日志为 'OK: wlan0 present at first check'，旧日志为 appeared/already present
  if echo "$WSLAST" | grep -qiE 'OK: wlan0 (present|appeared)|already present'; then
    pass "WiFi 自愈" "本次启动自愈日志显示 wlan0 已就绪（仅取最后一段，见 wifi-selfheal.log）"
  elif echo "$WSLAST" | grep -qi 'FAIL:'; then
    # [R49] 本次启动自愈 3 次重载仍失败 = 明确的真故障，升级为 FAIL（原为 WARN 会盖掉故障）
    fail "WiFi 自愈" "本次启动 3 次重载后仍无 wlan0（疑似 dongle 上电/PCIe 硬件问题，需冷启动复核）"
  else
    info "WiFi 自愈" "本次启动自愈日志未见结论（可能尚在 15s 延迟窗口）"
  fi
else
  info "WiFi 自愈" "未发现 wifi-selfheal.log（旧固件未部署自愈服务，属正常）"
fi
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
# [R49] 静态配置 + 运行时佐证双轨：静态 CN 但驱动没起来时不再亮绿 PASS，降为 info
#   并明确标注"仅配置层、运行时未证实"，避免"wifi 全挂也 PASS"的误导。
CCFILE="${FWDIR}/pcie/config.txt"
[ -e "$CCFILE" ] || CCFILE="${FWDIR}/config.txt"
CC_STATIC_UNKNOWN=1
if [ -e "$CCFILE" ]; then
  CCODE="$(grep -i '^ccode=' "$CCFILE" 2>/dev/null | head -n1)"
  CCLIST="$(grep -i '^country_list=' "$CCFILE" 2>/dev/null | head -n1)"
  if [ -z "$CCODE" ] && [ -z "$CCLIST" ]; then
    warn "WiFi 国家码(配置)" "config.txt 无 ccode/country_list"
  elif echo "$CCODE $CCLIST" | grep -qi 'CN'; then
    CC_STATIC_UNKNOWN=0
    pass "WiFi 国家码(配置)" "config.txt = CN（$CCODE / $CCLIST）"
  else
    warn "WiFi 国家码(配置)" "非 CN: $CCODE / $CCLIST"
  fi
else
  info "WiFi 国家码(配置)" "未找到 config.txt（无法核查）"
fi
# 运行时佐证：dhd 驱动日志最直接（dhd_conf_set_country / read_country 打印 CN），
# 其次才看 iw reg get。iw reg get 读的是 cfg80211 全局域，Broadcom dhd 只设
# 芯片 country 时它常显示 country 00，不能据此误判“运行时非 CN”。
CC_DHD="$(echo "$WDMESG" | grep -iE 'dhd_conf_(set|read)_country' | tail -n1)"
CC_IW=""
if has iw; then
  CC_IW="$(iw reg get 2>/dev/null | grep -iE '^country ' | head -n1)"
fi
if [ -n "$CC_DHD" ] && echo "$CC_DHD" | grep -qiE 'country CN|ccode=CN|CN'; then
  pass "WiFi 国家码(运行时)" "dhd 驱动已设 CN（${CC_DHD}）"
elif [ -n "$CC_IW" ] && echo "$CC_IW" | grep -qi 'CN'; then
  pass "WiFi 国家码(运行时)" "运行时=CN（${CC_IW}）"
elif [ -n "$CC_DHD" ] || [ -n "$CC_IW" ]; then
  info "WiFi 国家码(运行时)" "运行时未读到 CN（dhd=${CC_DHD:-无}；iw=${CC_IW:-无}），请人工核对 regulatory"
elif [ "$WLAN_OK" -eq 0 ]; then
  # 静态是 CN 但 wlan0 没起来 → 配置层 PASS 保留，同时明确运行时未证实，杜绝误导
  if [ "$CC_STATIC_UNKNOWN" -eq 0 ]; then
    info "WiFi 国家码(运行时)" "wlan0 未注册，无法读运行时 ccode；上方 CN 仅为配置层，运行时未证实（见 wlan0 判定）"
  fi
else
  info "WiFi 国家码(运行时)" "本环境无 iw 且 dmesg 无 dhd_conf_read_country 打印，运行时无法核查"
fi

# ---------- 5. 蓝牙 ----------
section "5. 蓝牙 (Broadcom BCM4362A2 / ttyS1 hciattach)"
# [R66/v2.9] 判定不只看 hci0 目录存在，还要看 MAC 是否读回；
#   空 MAC 说明 hciattach/取值异常，降级 WARN 提示人工确认，不再误报全正常。
if [ -d "${ROOT}/sys/class/bluetooth/hci0" ]; then
  # [R123] 4.9 内核 hci0 没有 sysfs address 文件；先查常见 sysfs 路径，再回退 hcitool dev。
  _bt_mac=""
  for _p in /sys/class/bluetooth/hci0/address /sys/class/bluetooth/hci0/device/address; do
    if [ -r "${ROOT}${_p}" ]; then
      _bt_mac="$(head -n1 "${ROOT}${_p}" 2>/dev/null | tr -d '\000\r\n\t')"
      [ -n "$_bt_mac" ] && break
    fi
  done
  if [ -z "$_bt_mac" ] && [ -z "$SYSROOT" ] && has hcitool; then
    _bt_mac="$(hcitool dev 2>/dev/null | awk '$1=="hci0"{print $2; exit}')"
  fi
  case "$_bt_mac" in
    *:*:*) pass "hci0 存在" "MAC ${_bt_mac}" ;;
    *)     warn "hci0 存在" "hci0 已注册但 MAC 读回为空（需确认 hciattach/HCD 与取值命令，非致命）" ;;
  esac
else
  warn "hci0 存在" "未发现 hci0（蓝牙未开时属正常）"
fi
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
CARDS="$(tr '\n' ' ' 2>/dev/null < "${ROOT}/proc/asound/cards")"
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
DVN="$(tr ' ' '\n' 2>/dev/null < "${ROOT}/proc/cmdline" | grep -iE 'dv|fel|vs10' | tr '\n' ' ')"
if [ -n "$DVN" ]; then info "cmdline DV 参数" "$DVN"; else info "cmdline DV 参数" "无显式 DV 参数（DV 能力由 dovi5 按需探测，属正常）"; fi
DVBL="${ROOT}/usr/lib/coreelec/dovi5-apply"
if [ -e "$DVBL" ]; then pass "dovi5 脚本" "已安装（DV_OUTPUT=auto / FEL 跟随，不写死 dv_mode）"; else info "dovi5 脚本" "未发现（如无 DV 需求可忽略）"; fi

# ---------- 9. 服务：8080 JSON-RPC / SSH ----------
section "9. 服务 (8080 JSON-RPC / SSH / mDNS)"
# [R142][R137 口径恢复] 8080 默认口径：固件默认开启 + authentication=true + kodi/kodi。
#   配置为 true 且认证/用户名/密码齐全：PASS；
#   已开启但缺认证/凭据：WARN；
#   已关闭：info（可能是用户手动关闭；旧配置由 webserver-selfheal.py 开机迁移）；
#   已开启但 8080 不监听：WARN（真异常，需复核 Kodi 日志/是否被其他进程占用）。
#   不再用 9090 的 "JSONRPC Server: Successfully initialized" 充当 8080 证据。
_WS_HINT="固件默认：8080 已开启，用户名 kodi / 用户请在 Kodi 设置→服务→Web 服务 核对或修改密码"
RT_GS="${SYSROOT:+${SYSROOT}}/storage/.kodi/userdata/guisettings.xml"
WS_STATE="absent"
WS_PORT="8080"
_WS_AUTH=""
_WS_USER=""
_WS_PASS=""
if [ -f "$RT_GS" ]; then
  # [R120] 使用 gs_value 兼容属性式 value="8080" 与文本式 >8080< 两种写法；
  # 旧 sed 只认文本式，属性式端口会被忽略，且 curl 未带认证会把已开启误判为不监听。
  _p="$(gs_value services.webserverport "$RT_GS")"
  case "$_p" in ''|*[!0-9]*) ;; *) WS_PORT="$_p" ;; esac
  _ws="$(gs_value services.webserver "$RT_GS")"
  case "$_ws" in true|false) WS_STATE="$_ws" ;; esac
  _WS_AUTH="$(gs_value services.webserverauthentication "$RT_GS")"
  _WS_USER="$(gs_value services.webserverusername "$RT_GS")"
  _WS_PASS="$(gs_value services.webserverpassword "$RT_GS")"
fi
case "$WS_STATE" in
  true)
    if [ "$_WS_AUTH" = "true" ] && [ -n "$_WS_USER" ] && [ -n "$_WS_PASS" ]; then
      pass "Kodi webserver 配置" "runtime services.webserver=true（已开启，认证=on，用户名=${_WS_USER}，密码已设置）"
    else
      warn "Kodi webserver 配置" "services.webserver=true 但认证/凭据不完整（auth=${_WS_AUTH:-缺失} user=$([ -n "$_WS_USER" ] && echo 已设置 || echo 缺失) pass=$([ -n "$_WS_PASS" ] && echo 已设置 || echo 缺失)）｜$_WS_HINT"
    fi ;;
  false)  info "Kodi webserver 配置" "services.webserver=false（已手动关闭或旧配置尚未被开机自愈迁移）｜$_WS_HINT" ;;
  *)      info "Kodi webserver 配置" "runtime 未见 webserver 项（首次启动前默认模板应开启）｜$_WS_HINT" ;;
esac
if [ -z "$SYSROOT" ] && has curl; then
  # [R172] Kodi 切到无 EDID 兜底启动后要 ~25s 才起 webserver；刚开机 SSH 跑自检时
  #   单次 curl 会在 19:58:30 抢在 CWebserver 19:58:32 之前，误报“8080 不监听”。
  #   配置为 true 时对 JSONRPC.Ping 做最多 8 次/间隔 1s 的有界重试。
  _rpc_ping()
  {
    if [ "$_WS_AUTH" = "true" ] && [ -n "$_WS_USER" ] && [ -n "$_WS_PASS" ]; then
      curl -sS -m 5 -u "${_WS_USER}:${_WS_PASS}" -H 'Content-Type: application/json' \
        -d '{"jsonrpc":"2.0","method":"JSONRPC.Ping","id":1}' \
        "http://127.0.0.1:${WS_PORT}/jsonrpc" 2>/dev/null
    else
      curl -sS -m 5 -H 'Content-Type: application/json' \
        -d '{"jsonrpc":"2.0","method":"JSONRPC.Ping","id":1}' \
        "http://127.0.0.1:${WS_PORT}/jsonrpc" 2>/dev/null
    fi
  }
  RPC="$(_rpc_ping)"
  if [ "$WS_STATE" = "true" ]; then
    _rpc_try=0
    while [ "$_rpc_try" -lt 8 ]; do
      case "$RPC" in *'"result"'*) break ;; esac
      sleep 1
      RPC="$(_rpc_ping)"
      _rpc_try=$(( _rpc_try + 1 ))
    done
  fi
  case "$RPC" in
    *'"result"'*) pass "8080 JSON-RPC" "响应正常（$RPC）" ;;
    *)
      # 8080 无响应：若配置本就未开启(false/absent)，属预期，记 info；
      # 仅当配置声明已开启(true)却仍不监听，才提示复核。
      if [ "$WS_STATE" = "true" ]; then
        _kodi_up9=0
        if [ -z "$SYSROOT" ] && has pgrep && pgrep -f 'kodi\.bin' >/dev/null 2>&1; then _kodi_up9=1; fi
        if [ "$_kodi_up9" -eq 0 ]; then
          info "8080 JSON-RPC" "Kodi 尚未运行（可能等待 HDMI EDID 的 R164 90s 兜底/启动中），8080 暂不探测；进桌面后复测"
        else
          _klog=""
          for _kl in "${ROOT}/storage/.kodi/temp/kodi.log" "${ROOT}/storage/.kodi/temp/kodi.old.log"; do
            [ -f "$_kl" ] && _klog="$_kl" && break
          done
          if [ -n "$_klog" ] && grep -qiE "CWebserver.*${WS_PORT}|WebServer.*port ${WS_PORT}" "$_klog" 2>/dev/null; then
            info "8080 JSON-RPC" "配置已开启但 curl 未响应，kodi.log 有监听记录（时机/白名单）；从电脑侧 http://<设备IP>:8080/jsonrpc 复核"
          else
            warn "8080 JSON-RPC" "配置声明已开启(true)但 8080 不监听（已重试 8s）——需复核用户名/密码是否填写正确、webserver 是否真正启动"
          fi
        fi
      else
        info "8080 JSON-RPC" "未监听（当前配置为关闭；固件默认应开启）｜$_WS_HINT"
      fi
      ;;
  esac
else
  if [ -n "$SYSROOT" ]; then
    info "8080 JSON-RPC" "mock 模式跳过在线探测（真实机默认应监听 8080）"
  else
    info "8080 JSON-RPC" "本环境无 curl，跳过在线探测（真实机默认应监听 8080）"
  fi
fi
SSHP="$(awk '$2 ~ /:0016$/ {n++} END{print n+0}' "${ROOT}/proc/net/tcp" 2>/dev/null)"
if [ "${SSHP:-0}" -gt 0 ]; then pass "SSH 22 端口" "监听中"; else info "SSH 22 端口" "未监听（如已关闭 SSH 属正常）"; fi

# ---------- 10. Kodi / 皮肤 / 插件 ----------
section "10. Kodi / 皮肤 / 插件"
# [R93/beta30] 皮肤：真机为 skin.bluray（skin-selfheal.sh 的 TARGET_SKIN），
#   bluray 优先，官方 skin.estuary 仅作回退。两目录任一存在即 PASS。
SKIN_OK=no
for _sk in skin.bluray skin.estuary; do
  [ -d "${ROOT}/usr/share/kodi/addons/${_sk}" ] && SKIN_OK="$_sk" && break
done
case "$SKIN_OK" in
  no) warn "皮肤 BluRay" "未发现皮肤目录（含官方 estuary 回退）" ;;
  *)  pass "皮肤 BluRay" "已安装 ${SKIN_OK}（BluRay/官方皮肤，无自研套壳）" ;;
esac
# 必备插件（v2.2 修订）
#   script.dune-control  : R32 起承载全部增强菜单，必须在
#   service.coreelec.settings : 官方设置插件，必须在
for addon in script.dune-control service.coreelec.settings; do
  if [ -d "${ROOT}/usr/share/kodi/addons/${addon}" ]; then pass "插件 $addon" "已安装"; else warn "插件 $addon" "未发现"; fi
done
# [R48] script.dune-features 已于 R32 把功能迁入 script.dune-control，
#   不再随镜像安装；缺失属预期，降为 info 避免长期误报 WARN。
if [ -d "${ROOT}/usr/share/kodi/addons/script.dune-features" ]; then
  pass "插件 script.dune-features" "已安装（旧版兼容）"
else
  info "插件 script.dune-features" "未安装（R32 起功能已并入 script.dune-control，属正常）"
fi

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
  # 只看 AIPQ_PRESETS 数组体内是否含 30210；VXP_PRESETS 的 standard 合法使用 30210
  if awk '/^AIPQ_PRESETS = \[/{f=1} f && /\]/{print; exit} f' "$CTL" 2>/dev/null | grep -q '30210'; then
    warn "AI PQ 关闭档" "AIPQ_PRESETS 仍包含 30210（应为三档、无独立关闭项）"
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
  # [R53/beta13] boot-selfheal 的 passthrough 行可能在文件前部，尾部可能是
  # hotplug 的 rpc_not_ready/applied 行。优先取最后一条有效的策略行。
  LAST="$(grep -E 'passthrough=(ON|OFF)' "$POLFILE" 2>/dev/null | tail -n1)"
  HOTPLUG_LAST="$(grep -E '\[hotplug\]' "$POLFILE" 2>/dev/null | tail -n1)"
  case "$LAST" in
    *'passthrough=ON'*)  pass "音频策略日志" "按需开启直通（用到透传就切）:: $LAST" ;;
    *'passthrough=OFF'*) pass "音频策略日志" "PCM-only sink 全关走混音（用不到不切）:: $LAST" ;;
    *)
      if echo "$HOTPLUG_LAST" | grep -q 'rpc_not_ready'; then
        warn "音频策略日志" "无 passthrough 策略行；hotplug 因 8080 未监听跳过（开机 selfheal 已写文件兜底）:: $HOTPLUG_LAST"
      else
        warn "音频策略日志" "存在但未见有效策略行:: ${HOTPLUG_LAST:-$LAST}"
      fi
      ;;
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

# ---------- 13. beta7/R130：boot-trace 进桌面收尾（停止写 U 盘）----------
section "13. boot-trace 收尾 (beta7/R130: 写前 rw 兜底 + 收尾恢复 ro)"
BT_SERVICE="${ROOT}/usr/lib/systemd/system/boot-trace.service"
if [ -e "$BT_SERVICE" ]; then
  RESTART="$(grep -i '^Restart=' "$BT_SERVICE" 2>/dev/null | head -n1)"
  case "$RESTART" in
    *no*) pass "boot-trace 服务" "Restart=no（脚本 exit 后不被拉起，桌面不再每 3s sync）" ;;
    "")   warn "boot-trace 服务" "未见 Restart= 指令" ;;
    *)    warn "boot-trace 服务" "$RESTART（期望 Restart=no）" ;;
  esac
  if grep -qE '^After=.*dtb-autoupdate' "$BT_SERVICE" 2>/dev/null; then
    pass "boot-trace 启动顺序" "排在 dtb-autoupdate 之后，避免抢 /flash 挂载状态"
  else
    warn "boot-trace 启动顺序" "未排在 dtb-autoupdate 之后（R130 修复可能未部署）"
  fi
else
  info "boot-trace 服务" "未发现（跳过）"
fi
BT_SH=""
for _bt_sh in "${ROOT}/usr/lib/libreelec/boot-trace.sh" "${ROOT}/usr/lib/coreelec/boot-trace.sh"; do
  [ -r "$_bt_sh" ] && BT_SH="$_bt_sh" && break
done
if [ -n "$BT_SH" ]; then
  if grep -q 'ensure_flash_rw' "$BT_SH" 2>/dev/null && \
     grep -q 'restore_flash_ro' "$BT_SH" 2>/dev/null && \
     grep -q 'MILESTONE_SUMMARY' "$BT_SH" 2>/dev/null; then
    pass "boot-trace 脚本" "含写前 remount rw 兜底、收尾恢复 ro 与 M3/SUMMARY（R130）"
  else
    warn "boot-trace 脚本" "未包含写前 rw 兜底或收尾恢复 ro（建议升级最新版）"
  fi
else
  info "boot-trace 脚本" "未发现 boot-trace.sh（跳过）"
fi
_BT_ACTIVE=0
svc_active boot-trace.service && _BT_ACTIVE=1
_BT_UP=""
[ -r "${ROOT}/proc/uptime" ] && _BT_UP="$(awk '{print int($1)}' "${ROOT}/proc/uptime" 2>/dev/null)"
if [ -r "${ROOT}/proc/mounts" ]; then
  _flash_opt="$(awk '$2=="/flash"{print $4; exit}' "${ROOT}/proc/mounts" 2>/dev/null)"
  case ",$_flash_opt," in
    *,ro,*) pass "/flash 挂载状态" "只读 ro（启动收尾后的正常状态）" ;;
    *,rw,*)
      if [ "$_BT_ACTIVE" -eq 1 ]; then
        info "/flash 挂载状态" "boot-trace 取证中临时 rw（最长 180s，收尾自动恢复 ro）"
      elif [ -n "$_BT_UP" ] && [ "$_BT_UP" -lt 190 ] 2>/dev/null; then
        info "/flash 挂载状态" "启动收尾中（已运行 ${_BT_UP}s，boot-trace 最长 180s 后恢复 ro）"
      else
        warn "/flash 挂载状态" "当前为 rw（正常收尾后应为 ro；若非手动 remount 请检查 boot-trace）"
      fi ;;
    *)      info "/flash 挂载状态" "未发现 /flash 挂载项或选项为空（${_flash_opt:-unknown}）" ;;
  esac
else
  info "/flash 挂载状态" "未发现 /proc/mounts（mock 或环境限制，跳过）"
fi
# [R66/v2.9] 按 mtime 取本次启动最新的 boot 日志（find 顺序不定，head -n1 可能拿到上一轮旧日志）
BTLOG=""
for _btf in "${ROOT}"/flash/boot-trace/boot-*.log; do
  [ -r "$_btf" ] || continue
  if [ -z "$BTLOG" ] || [ "$_btf" -nt "$BTLOG" ]; then BTLOG="$_btf"; fi
done
if [ -n "$BTLOG" ] && [ -r "$BTLOG" ]; then
  if grep -q 'DESKTOP REACHED' "$BTLOG" 2>/dev/null && \
     grep -q 'MILESTONE M3' "$BTLOG" 2>/dev/null && \
     grep -q 'MILESTONE_SUMMARY' "$BTLOG" 2>/dev/null; then
    pass "boot-trace 收尾证据" "已记录 M3 / MILESTONE_SUMMARY / DESKTOP REACHED（进桌面后停止写盘）"
  else
    _bt_up="$_BT_UP"
    if [ "$_BT_ACTIVE" -eq 1 ] && { [ -z "$_bt_up" ] || [ "$_bt_up" -lt 195 ]; } 2>/dev/null; then
      info "boot-trace 收尾证据" "boot-trace 仍在有界取证（已运行 ${_bt_up:-?}s，最长 180s 后写 SUMMARY/DESKTOP REACHED 并恢复 ro）"
    elif [ -n "$_bt_up" ] && [ "$_bt_up" -ge 190 ] 2>/dev/null; then
      warn "boot-trace 收尾证据" "本次已运行 ${_bt_up}s，最新日志缺 M3/SUMMARY/DESKTOP REACHED（应 180s 超时收尾；请检查 boot-trace）"
    else
      info "boot-trace 收尾证据" "未见完整收尾证据（可能仍处启动期，稍后再测）"
    fi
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
# [R48] 只把"已加载"的非 4Pro 驱动视为 WARN；仅打包在模块目录但未加载属无害，
#   （真机 rtl8150.ko 仅在文件系统、/proc/modules 无记录，旧版误报 WARN）
RESID_LOADED=""
if [ -n "$RESID" ]; then
  for m in $RESID; do
    bn="${m%.ko}"
    grep -qiE "^${bn}( |_)" "${ROOT}/proc/modules" 2>/dev/null && RESID_LOADED="$RESID_LOADED $bn"
  done
fi
if [ -z "$RESID_LOADED" ]; then
  info "无关驱动残留" "${RESID:-无}（仅打包未加载，不影响 4Pro 硬件；非故障）"
else
  warn "无关驱动已加载" "$RESID_LOADED（非 4Pro 网卡驱动被加载，建议核查）"
fi

# ---------- 15. dmesg 错误扫描（R82/v3.1 降噪）----------
section "15. 内核日志错误扫描"
# 已知无害噪声白名单：Amlogic 4.9.269 + CoreELEC 21.x 在本机型的固定启动 probe 打印，
# 官方原厂固件与本项目所有历史版本同样打印，对启动/播放/DV/WiFi 零功能影响。
# 仅归类计数、不告警；崩溃硬信号与未知 error 仍单独暴露，绝不掩盖真故障。
KNOWN_NOISE='aml_iomap: (read|write) cbus reg|aucpu_fw|load aucpu_fw|load start_aucpu_fw|vad_platform_probe|Failed to add audio effects|Cannot enable. Maybe the USB cable is bad|BIG FAT WARNING|is removable. suspend/resume may not work|older than systemd.s required baseline|bpf-firewall|bus:host_access.*error|WL_AP_OWE_BKPORT not patched|vout: error: no matched vout mode, exit|Could not get rate \(-23\)|ramoops|pstore:|mtdoops:|Kernel command line:|No filesystem errors found'
# R257 已在源码/DTB 源头治理的 dmesg 噪声：0 命中才算通过；不得再放入 KNOWN_NOISE。
R257_FIXED_NOISE='cvbsout_clktree_probe|cvbs_out: error|ion-dev: failed get|film grain not support|failed to init DMA memory pool|ASoC: Failed to add route|ASoC: mux .* has no paths|Failed to add I2SIn CLK|failed add snd tdm controls|Configuration mismatch. dr_mode forced to host|config failed, hub doesn.t have any ports|Unsupported the hub|Unable to detect cache hierarchy|fail to init PTP|get gate .* control (failed|ok)|get mux clk err|asoc debug:|hctosys: unable to open rtc|proc: unrecognized mount option "hidepid=invisible"|cgroup2: unknown option "nsdelegate"'
# 崩溃硬信号：命中即判 FAIL，不受白名单屏蔽。
# 注意区分大小写：内核真崩溃打印为 "Call Trace:" / "Oops:" / "Kernel panic"，
# 必须带冒号/首字母大写，避免误伤正常的 ramoops/mtdoops（持久日志设备名含小写 oops）。
CRASH_SIG='Call Trace:|Call trace:|Oops:|Kernel panic|BUG:|Out of memory|oom-kill|Segmentation fault|WARNING: CPU:'

# [v6.12][R275] 103.20.56.42 预编译模块是当前 4Pro 已知可启动配置；它在 4.9.269 上会打印
# 版本符号告警，并在 ISR 首次触发 1 次 __local_bh_enable_ip WARNING（beta109-hotfix2 真机
# 已进桌面并长期运行）。仅当运行态 DHD 版本确为 103.20.56.42 且该 WARNING 恰好 1 次时，
# 从崩溃扫描输入中剥离该 WARNING 块；其余任何 WARNING/Oops/panic/BUG 仍 FAIL。
# 真机 4.9.269 arm64 的输出顺序是：WARNING → 寄存器 dump → `---[ end trace ]---` →
# `Call trace:` + `Exception stack`，且整段硬中断上下文日志都带 Amlogic `]h` 前缀
# （如 `[   10.146833@0]h WARNING: ...`）。v6.11 在 end trace 提前停止，漏掉后面的
# Call trace 造成误报；v6.12 命中该 WARNING 后跳过连续的 `]h` 行（上限 600 行）直到
# 下一条正常内核日志。无 `]h` 前缀的旧格式/mock 仍回退到 end trace 结束。
DHD_RUNTIME_VER="$(printf '%s\n' "$DMESG" | sed -n 's/.*Dongle Host Driver, version \([^ ]*\).*/\1/p' 2>/dev/null | head -n 1)"
DHD_FALLBACK_103=0
case "$DHD_RUNTIME_VER" in
  103.20.56.42*) DHD_FALLBACK_103=1 ;;
esac
DHD103_WARN_N=0
DMESG_CRASH_SRC="$DMESG"
if [ "$DHD_FALLBACK_103" -eq 1 ]; then
  DHD103_WARN_N="$(printf '%s\n' "$DMESG" | grep -cE 'WARNING: CPU: .*__local_bh_enable_ip' 2>/dev/null)"
  case "${DHD103_WARN_N:-0}" in
    ''|*[!0-9]*) DHD103_WARN_N=9 ;;
  esac
  if [ "$DHD103_WARN_N" -le 1 ]; then
    DMESG_CRASH_SRC="$(printf '%s\n' "$DMESG" | awk '
      /WARNING: CPU: .*__local_bh_enable_ip/ {
        skip=1
        hardirq = ($0 ~ /\]h[ \t]/)
        left=600
        next
      }
      skip {
        if (hardirq) {
          if ($0 ~ /\]h[ \t]/ && left > 0) { left--; next }
          skip=0; hardirq=0
        } else {
          if (/---\[ end trace/ || left <= 0) { skip=0; next }
          left--; next
        }
      }
      { print }
    ')"
  fi
fi

ALL_ERR="$(printf '%s\n' "$DMESG_CRASH_SRC" | grep -iE 'error|failed|call trace|oops|panic|BUG:' 2>/dev/null)"
CRASH_HIT="$(printf '%s\n' "$ALL_ERR" | grep -E "$CRASH_SIG" 2>/dev/null)"

# [R87/v3.2] 自愈联动降噪：WiFi 首载失败是"失败后已被 step0 硬件复位救回"的历史 error，
#   不是当前故障。仅当 wlan0 当前健康（存在 + 真固件 MAC 10:2c:6b:*，排除 00:90:4c 占位 MAC）
#   时，才把这批 dhd 首载失败伴随错误归入"已自愈"而不再告警；
#   wlan0 缺失或仍是假 MAC（真故障）时不启用本规则，原有 WARN/FAIL 照常暴露，绝不掩盖真故障。
# 判据与第4节一致：真固件 MAC 恒定 10:2c:6b:*（dmesg "use firmware generated mac_address"）。
WLAN_HEALED=0
if [ "$WLAN_OK" -eq 1 ]; then
  rnode /sys/class/net/wlan0/address
  # [R89] 不再写死本机 MAC(10:2c:6b:*)：换 WiFi 模块/驱动重新生成 MAC 时会误判成假接口。
  #   改为按 OUI 判：空 或 Broadcom 占位 OUI(00:90:4c) = 假；其余一律视为真固件 MAC。
  case "$_rnode_f" in
    ""|00:90:4c:*|00:90:4C:*) ;;
    *) WLAN_HEALED=1 ;;
  esac
fi
HEALED_NOISE='dhdpcie_bus_attach: dhdpcie_probe_attach failed|dhdpcie_init:dhdpcie_bus_attach\(\) failed|dhdpcie_pci_probe: PCIe Enumeration failed|dhdpcie_bus_register: dhdpcie initialize failed|dhd_wifi_platform_load_pcie: dhd_bus_register failed|_dhd_module_init: Failed to load the driver|Failed to load driver max retry reached|meson-mmc: Error: sdio_host is NULL|CFG80211-ERROR\).*device is not ready|error get bw_cap 6g'

if [ "$WLAN_HEALED" -eq 1 ]; then
  # 已自愈：从待判 error 中剔除"历史首载失败"批次，单独计入 HEALED_N
  HEALED_HIT="$(printf '%s\n' "$ALL_ERR" | grep -iE "$HEALED_NOISE" 2>/dev/null)"
  HEALED_N="$(printf '%s\n' "$HEALED_HIT" | grep -c . 2>/dev/null)"
  UNKNOWN="$(printf '%s\n' "$ALL_ERR" | grep -iEv "$KNOWN_NOISE" 2>/dev/null | grep -iEv "$HEALED_NOISE" 2>/dev/null)"
else
  HEALED_HIT=""
  HEALED_N=0
  UNKNOWN="$(printf '%s\n' "$ALL_ERR" | grep -iEv "$KNOWN_NOISE" 2>/dev/null)"
fi
KNOWN_N="$(printf '%s\n' "$ALL_ERR" | grep -iE "$KNOWN_NOISE" | grep -c . 2>/dev/null)"
UNKNOWN_N="$(printf '%s\n' "$UNKNOWN" | grep -c . 2>/dev/null)"

if [ -n "$CRASH_HIT" ]; then
  fail "内核崩溃信号" "检出 call trace/oops/panic 等硬故障，见下方摘录"
  printf '%s\n' "$CRASH_HIT" | tail -n 20 >> "$LOG" 2>/dev/null
  printf '%s\n' "$UNKNOWN" | grep -viE "$CRASH_SIG" | tail -n 20 >> "$LOG" 2>/dev/null
elif [ -n "$UNKNOWN" ]; then
  warn "未知内核 error" "${UNKNOWN_N:-0} 行（非已知噪声、非已自愈历史错误，需人工核查，见下方摘录）"
  printf '%s\n' "$UNKNOWN" | tail -n 20 >> "$LOG" 2>/dev/null
else
  _healed_msg=""
  if [ "${HEALED_N:-0}" -gt 0 ]; then
    _healed_msg="，另有 ${HEALED_N} 行 WiFi 首载失败已由硬件复位自愈"
  fi
  pass "内核日志错误扫描" "error/failed 共 ${KNOWN_N:-0} 行命中已知噪声白名单${_healed_msg}；无崩溃信号、无未知 error"
fi
info "已知无害噪声" "${KNOWN_N:-0} 行已归类忽略：历史白名单（cbus/aucpu/vad/effects/USB枚举/systemd基线/BPF/dhd等）；R257 已源头修复项不再纳入白名单"
if [ "$WLAN_HEALED" -eq 1 ] && [ "${HEALED_N:-0}" -gt 0 ]; then
  info "已自愈历史错误" "${HEALED_N} 行 WiFi 首载失败(dhdpcie probe/ramsize/max-retry)发生在固件下载前、已由 step0 硬件复位救回；wlan0 当前为真固件 MAC 且健康，故降为提示不告警（wlan0 真挂掉时本规则不启用，仍会 FAIL）"
  printf '%s\n' "$HEALED_HIT" | tail -n 20 >> "$LOG" 2>/dev/null
fi
FIXED_N="$(printf '%s\n' "$DMESG" | grep -iE "$R257_FIXED_NOISE" 2>/dev/null | grep -c . 2>/dev/null)"
if [ "${FIXED_N:-0}" -eq 0 ]; then
  pass "R257 内核噪声源头治理" "已修复的内核/媒体/DTB dmesg 噪声 0 命中（CVBS/ION/胶片颗粒/DMA池/ASoC T9015/TDM控制/USB hub/dwc3驱动模式/hidepid/nsdelegate/rtc/缓存层级/asoc debug/media_clock）"
else
  warn "R257 内核噪声回归" "${FIXED_N:-0} 行已修复噪声仍出现（检查 linux-14/media 004 补丁与 DTB 是否随镜像生效，见下方摘录）"
  printf '%s\n' "$DMESG" | grep -iE "$R257_FIXED_NOISE" | tail -n 20 >> "$LOG" 2>/dev/null
fi
R261_DHD_ERR='disagrees about version of symbol|KERNEL_VERSION = 4\.9\.255|dhdpci: module verification failed|__local_bh_enable_ip'
R261_DHD_N="$(printf '%s\n' "$DMESG" | grep -iE "$R261_DHD_ERR" 2>/dev/null | grep -c . 2>/dev/null)"
R261_MISMATCH_N="$(printf '%s\n' "$DMESG" | grep -ic 'disagrees about version of symbol' 2>/dev/null)"
if [ "$DHD_FALLBACK_103" -eq 1 ]; then
  if [ "${R261_MISMATCH_N:-0}" -ge 1 ] && [ "${R261_MISMATCH_N:-0}" -le 400 ] && \
     [ "${DHD103_WARN_N:-9}" -le 1 ] && [ "${R261_DHD_N:-0}" -le $((R261_MISMATCH_N + 12)) ]; then
    info "R261 DHD 驱动匹配" "R274 启动优先回退：运行态 DHD=${DHD_RUNTIME_VER}（已知可启动 103.20.56.42）；版本符号告警 ${R261_MISMATCH_N} 行 + __local_bh_enable_ip WARNING ${DHD103_WARN_N:-0} 次均属该模块已知非致命副作用（beta109-hotfix2 已实测进桌面），不计 FAIL；其它崩溃信号仍全量扫描"
  else
    fail "R261 DHD 驱动匹配" "103 回退模块告警超出已知基线：mismatch=${R261_MISMATCH_N:-0} warning=${DHD103_WARN_N:-0} DHD相关行=${R261_DHD_N:-0}（预期 mismatch 1..400、warning<=1）"
    printf '%s\n' "$DMESG" | grep -iE "$R261_DHD_ERR" | tail -n 20 >> "$LOG" 2>/dev/null
  fi
elif [ "${R261_DHD_N:-0}" -eq 0 ]; then
  pass "R261 DHD 驱动匹配" "dmesg 无 DHD 版本符号不匹配/WARNING（非 103 回退模块且与 4.9.269 内核匹配）"
else
  fail "R261 DHD 驱动匹配" "仍有 ${R261_DHD_N} 行 DHD 版本不匹配/内核 WARNING（运行态版本=${DHD_RUNTIME_VER:-未知}，检查是否残留 103/旧模块）"
  printf '%s\n' "$DMESG" | grep -iE "$R261_DHD_ERR" | tail -n 20 >> "$LOG" 2>/dev/null
fi

# ---------- 16. 网络 MTU 只读探测（R47，合并自 dune-mtu-tuner）----------
# 设计：只读探测，不修改任何接口 MTU。用 ping -M do（DF 位）做路径 MTU 二分，
#       换算 IPv4 MTU = ping payload + 28。目标=默认网关，避免探测公网引入不确定性。
# 安全：接口/目标均白名单校验，命令集合固定无 eval，探测超时封顶不卡死。
section "16. 网络 MTU 只读探测 (R47 / dune-mtu-tuner)"
if has ping; then
  # 探测目标：默认网关（ip route）；非 IPv4 字面量则不探测
  # mock 模式不读取宿主路由，避免把宿主网关带进离线报告
  if [ -z "$SYSROOT" ]; then
    GW="$(ip route 2>/dev/null | awk '$1=="default"{for(i=1;i<=NF;i++) if($i=="via"){print $(i+1);exit}}')"
  else
    GW=""
  fi
  case "$GW" in
    ''|*[!0-9.]*|*..*) GW="" ;;
  esac
  for iface in eth0 wlan0; do
    [ -d "${ROOT}/sys/class/net/${iface}" ] || continue
    rnode "/sys/class/net/${iface}/mtu"; CURMTU="$_rnode_f"
    case "$CURMTU" in ''|*[!0-9]*) CURMTU="未知" ;; esac
    info "${iface} 当前 MTU" "$CURMTU（IPv4 常规值 1500）"
    if [ -n "$GW" ] && [ "$CURMTU" != "未知" ]; then
      # ping_ok <mtu>: payload=mtu-28，DF=1，单次探测
      # 不用 -I 指定源接口：busybox ping 对 -I 支持不一，网关探测靠系统路由选源即可
      ping_ok() {
        _payload=$(( $1 - 28 ))
        ping -M 'do' -s "$_payload" -c 1 -W 1 "$GW" >/dev/null 2>&1
      }
      LO=68; HI=1500
      if ping_ok "$LO"; then
        if ping_ok "$HI"; then RESULT=1500
        else
          # 二分找边界（上限封顶 1500，最多 11 次，约 11 秒）
          _n=0
          while [ "$LO" -lt "$HI" ] && [ "$_n" -lt 11 ]; do
            MID=$(( (LO + HI + 1) / 2 ))
            if ping_ok "$MID"; then LO=$MID; else HI=$(( MID - 1 )); fi
            _n=$(( _n + 1 ))
          done
          RESULT=$LO
        fi
        if [ "$RESULT" -ge 1500 ]; then
          pass "${iface} 路径 MTU" "1500 可达 → 推荐保持 1500（标准值，无需改动）"
        else
          warn "${iface} 路径 MTU" "探测到 ${RESULT}（<1500，疑似 PPPoE/隧道封装）；若为本机拨号可考虑 1492，需人工确认后改"
        fi
      else
        info "${iface} 路径 MTU" "网关 $GW 不可达（未插网线/未连 WiFi/禁 ping），跳过探测；保持默认 1500"
      fi
    else
      info "${iface} 路径 MTU" "无可用 IPv4 网关，跳过探测；保持默认 1500"
    fi
  done
  # 结论提示（只读，不改配置）
  report "[INFO] MTU 结论 :: 有线 eth0 与 WiFi 默认均保持 1500；仅本机 PPPoE 拨号才用 1492；9000 巨帧需全路径支持，不推荐。"
  report "[INFO] 应用提示 :: 本脚本只探测不改 MTU；如需调整须另行确认（详见《网络MTU优化_实施方案.md》）。"
else
  info "网络 MTU 探测" "环境无 ping，跳过（保持默认 1500）"
fi

# ---------- 17. FEL 可复现验收（社区通用判据，只读脚本不自动播片）----------
section "17. FEL 可复现验收 (BL_EL.mkv@80s 社区判据)"
# FEL(Profile 7 增强层)无法由只读脚本自动判定画面，须人工播片；本节做两件事：
#   (1) 自动核查 FEL 生效的前置条件；(2) 给出社区通用的人工判据与 FEL: PASS/FAIL/SKIP 回填模板。
# 严格遵守只读：不启动播放器、不写系统、不把"未播放"误判为 FAIL。
FEL_BLOB="${ROOT}/storage/.dovi5/dovi5.ko"
FEL_PATHFILE="${ROOT}/run/dovi5-path"
# [R66/v2.9] dovi5-prepare 实际写的是 /storage/dovi5.log，从不产出 dovi5-apply.log；
#   原脚本抓 dovi5-apply.log 导致校验状态永远 SKIP/未见。改用真实日志判定。
FEL_LOG="${ROOT}/storage/dovi5.log"
if echo "$LM" | grep -qiE 'dovi|dovi5'; then
  pass "FEL 前置·dovi 内核模块" "已加载（Profile 7 FEL 依赖此模块）"
else
  info "FEL 前置·dovi 内核模块" "当前未加载（桌面态属正常，播 DV 片源时才 insmod）"
fi
if [ -e "$FEL_BLOB" ]; then
  pass "FEL 前置·dovi5 补丁模块" "/storage/.dovi5/dovi5.ko 存在"
else
  warn "FEL 前置·dovi5 补丁模块" "未发现 /storage/.dovi5/dovi5.ko（STRICT=yes 下校验失败会阻止生成）"
fi
if [ -s "$FEL_PATHFILE" ]; then
  FEL_PP="$(head -n1 "$FEL_PATHFILE" 2>/dev/null)"
  info "FEL 前置·加载路径" "$FEL_PP"
fi
# 成功标志：dovi5-prepare 校验通过后写 "prepared for this shim; loading" 或 "keeping the previously prepared"
# 失败标志："rejected (...)" / "prepared for a different dv_compat_shim; not loading"
if [ -r "$FEL_LOG" ] && grep -qiE 'prepared for this shim|keeping the previously prepared|loading .*dovi5\.ko' "$FEL_LOG" 2>/dev/null; then
  if grep -qiE 'rejected|different dv_compat_shim; not loading' "$FEL_LOG" 2>/dev/null; then
    warn "FEL 前置·校验状态" "dovi5.log 同时出现拒绝记录，需人工核对最终采用哪个模块"
  else
    pass "FEL 前置·校验状态" "dovi5.log 已确认模块校验通过并加载（$(grep -iE 'prepared|loading' "$FEL_LOG" | tail -n1 | cut -c1-90)）"
  fi
elif [ -r "$FEL_LOG" ]; then
  info "FEL 前置·校验状态" "dovi5.log 存在但无明确校验结论（以 /storage/dovi5.log 为准）"
elif [ -e "$FEL_BLOB" ] && [ -s "${ROOT}/storage/.dovi5/state" ] && echo "$LM" | grep -qiE 'dovi|dovi5'; then
  # [R122] dovi5.log 可能在升级/历史 prepare 时未保留，但补丁模块、state 校验记录与已加载模块三者齐全，
  #   说明校验已通过，不应因日志缺失误报 WARN。
  info "FEL 前置·校验状态" "未见 /storage/dovi5.log（历史日志未保留），但 dovi5.ko、state 校验记录与已加载模块均存在，非故障"
else
  warn "FEL 前置·校验状态" "未见 /storage/dovi5.log（dovi5-prepare 未运行或日志被清理）"
fi
report "       [人工判据·社区通用] 播放 Dolby Vision Profile 7 测试片 BL_EL.mkv（FEL 片源）："
report "         拖到 01:20(80s)，若出现『拿相机的女人』且增强层细节可见 → FEL 生效；"
report "         仅有基础层画面/无该细节 → FEL 未生效。此判据为 DV 社区通用做法，非自造。"
report "       FEL 结论 :: SKIP（脚本只读、不自动播片）｜ 人工播片后按上行判据回填 PASS/FAIL。"
report "       [填写模板] FEL: PASS/FAIL/SKIP = ______ ；片源=______ ；电视/投影型号=______ 。"

# ---------- 18. 自研功能脚本与 systemd 单元完整性 ----------
section "18. 自研功能脚本与 systemd 单元完整性"
FEATURE_SCRIPTS="vs10-engine.sh aipq-engine.sh vxp-engine.sh dv-tune.sh audio-hotplug.py pppoe-ctl.sh device-guard.sh device-fingerprint.sh dune-rollback.sh ess-hw-detect.sh"
MISS_SCRIPTS=""; NOEXEC_SCRIPTS=""
for _fs in $FEATURE_SCRIPTS; do
  _fsp="${ROOT}/usr/lib/coreelec/${_fs}"
  if [ ! -e "$_fsp" ]; then
    MISS_SCRIPTS="$MISS_SCRIPTS ${_fs}"
  elif [ ! -x "$_fsp" ]; then
    NOEXEC_SCRIPTS="$NOEXEC_SCRIPTS ${_fs}"
  fi
done
if [ -z "$MISS_SCRIPTS" ] && [ -z "$NOEXEC_SCRIPTS" ]; then
  pass "自研功能脚本" "10 个核心脚本齐全且可执行（/usr/lib/coreelec）"
else
  [ -n "$MISS_SCRIPTS" ] && warn "自研功能脚本缺失" "$MISS_SCRIPTS"
  [ -n "$NOEXEC_SCRIPTS" ] && warn "自研功能脚本不可执行" "$NOEXEC_SCRIPTS"
fi
if [ -e "${ROOT}/usr/lib/coreelec/dune-selftest.sh" ]; then
  info "自检脚本安装" "已安装 /usr/lib/coreelec/dune-selftest.sh"
else
  info "自检脚本安装" "未安装在 /usr/lib/coreelec（从 /storage 副本运行也可）"
fi
DOVI_SCRIPTS_MISS=""
for _ds in dovi5-prepare dovi5-apply dovi5-notify dv5-patch-dovi.py; do
  [ -e "${ROOT}/usr/lib/coreelec/${_ds}" ] || DOVI_SCRIPTS_MISS="$DOVI_SCRIPTS_MISS ${_ds}"
done
if [ -z "$DOVI_SCRIPTS_MISS" ]; then
  pass "dovi5 执行脚本" "prepare/apply/notify/patch 齐全"
else
  warn "dovi5 执行脚本缺失" "$DOVI_SCRIPTS_MISS"
fi
UNITS="audio-hotplug.service device-guard.service pppoe.service picture-preset-restore.service boot-trace.service kodi-aml-hdmimonitor.service skin-selfheal.service sshd-default-on.service wifi-selfheal.service dovi5-prepare.service dovi5-apply.service dovi5-apply.timer dovi5-notify.service dovi5-notify.timer"
MISS_UNITS=""
for _u in $UNITS; do
  [ -e "${ROOT}/usr/lib/systemd/system/${_u}" ] || MISS_UNITS="$MISS_UNITS ${_u}"
done
if [ -z "$MISS_UNITS" ]; then
  pass "systemd 单元文件" "14 个自研/自愈/DV/画质恢复单元齐全"
else
  warn "systemd 单元缺失" "$MISS_UNITS"
fi
_FS_MAINT_BIN="${ROOT}/usr/bin/kodi-fs-maintain"
_FS_MAINT_SVC="${ROOT}/usr/lib/systemd/system/kodi-fs-maintain-boot.service"
_FS_MAINT_TMR="${ROOT}/usr/lib/systemd/system/kodi-fs-maintain-boot.timer"
_FS_MAINT_BAD=""
[ -r "$_FS_MAINT_BIN" ] || _FS_MAINT_BAD="$_FS_MAINT_BAD 脚本缺失"
[ -r "$_FS_MAINT_BIN" ] && [ ! -x "$_FS_MAINT_BIN" ] && _FS_MAINT_BAD="$_FS_MAINT_BAD 不可执行"
if [ -r "$_FS_MAINT_BIN" ] && ! sh -n "$_FS_MAINT_BIN" 2>/dev/null; then
  _FS_MAINT_BAD="$_FS_MAINT_BAD 语法错误"
fi
[ -r "$_FS_MAINT_SVC" ] || _FS_MAINT_BAD="$_FS_MAINT_BAD service缺失"
[ -r "$_FS_MAINT_TMR" ] || _FS_MAINT_BAD="$_FS_MAINT_BAD timer缺失"
if [ -z "$_FS_MAINT_BAD" ]; then
  pass "文件维护服务" "/usr/bin/kodi-fs-maintain 可执行/语法OK，service+timer 齐全（R195）"
else
  warn "文件维护服务" "kodi-fs-maintain-boot 203/EXEC 风险:${_FS_MAINT_BAD}（需 R195 beta72+）"
fi
if [ -z "$SYSROOT" ] && has systemctl; then
  # [R122] systemctl 失败行首列是状态符号 “●”，旧 awk 打印 $1 只得到 ●，看不到真实单元名。
  #   改为提取行内首个 *.service/*.mount/... 单元名，确保告警可定位。
  FAILED_UNITS="$(systemctl --failed --no-legend --no-pager 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i ~ /\.(service|socket|mount|target|timer|path|slice|scope|swap|automount)$/){print $i; break}}' | tr '\n' ' ' | sed 's/ *$//')"
  if [ -z "$FAILED_UNITS" ]; then
    pass "systemd failed 单元" "无失败单元"
  else
    warn "systemd failed 单元" "$FAILED_UNITS"
  fi
fi

# ---------- 19. PPPoE 备用拨号只读核验 ----------
section "19. PPPoE 备用拨号只读核验 (R78)"
PPPD_BIN="${ROOT}/usr/sbin/pppd"
PPPOE_PLUGIN=""
for _pp in "${ROOT}/usr/lib/pppd/2.4.9/pppoe.so" "${ROOT}/usr/lib/pppd/pppoe.so"; do
  if [ -e "$_pp" ]; then PPPOE_PLUGIN="$_pp"; break; fi
done
PPPD_ST="missing"; [ -e "$PPPD_BIN" ] && PPPD_ST="ok"
PLG_ST="missing"; [ -n "$PPPOE_PLUGIN" ] && PLG_ST="ok"
PCTL_ST="missing"; [ -x "${ROOT}/usr/lib/coreelec/pppoe-ctl.sh" ] && PCTL_ST="ok"
if [ "$PPPD_ST" = ok ] && [ "$PLG_ST" = ok ] && [ "$PCTL_ST" = ok ]; then
  pass "PPPoE 组件" "pppd + pppoe.so + pppoe-ctl.sh 齐全"
else
  warn "PPPoE 组件" "pppd=${PPPD_ST}, plugin=${PLG_ST}, ctl=${PCTL_ST}"
fi
PPPOE_CONF="${ROOT}/storage/.config/pppoe/pppoe.conf"
if [ -r "$PPPOE_CONF" ]; then
  _p_en="$(cfg_val "$PPPOE_CONF" PPPOE_ENABLED)"
  _p_if="$(cfg_val "$PPPOE_CONF" PPPOE_IFACE)"
  _p_hu="$(awk -F= '$1=="PPPOE_USER" && length($2)>0 {print 1; exit}' "$PPPOE_CONF" 2>/dev/null)"
  _p_hp="$(awk -F= '$1=="PPPOE_PASSWORD" && length($2)>0 {print 1; exit}' "$PPPOE_CONF" 2>/dev/null)"
  case "$_p_en" in 1|yes|YES|true|TRUE) _p_on=1 ;; *) _p_on=0 ;; esac
  if [ "$_p_on" -eq 1 ]; then
    if [ -n "$_p_if" ] && [ "$_p_hu" = 1 ] && [ "$_p_hp" = 1 ]; then
      if [ -d "${ROOT}/sys/class/net/${_p_if}" ]; then
        pass "PPPoE 配置" "已启用（网口 ${_p_if} 存在，账号/密码已填写；密码不输出）"
      else
        warn "PPPoE 配置" "已启用但网口 ${_p_if:-空} 不存在"
      fi
    else
      warn "PPPoE 配置" "已启用但信息不完整（网口/账号/密码有缺项；密码不输出）"
    fi
  else
    info "PPPoE 配置" "配置存在但自动拨号关闭（备用功能待命，正常；配置文件含密码不输出）"
  fi
  if has stat; then
    _p_mode="$(stat -c '%a' "$PPPOE_CONF" 2>/dev/null)"
    case "$_p_mode" in 600|400|0600|0400) pass "PPPoE 配置权限" "$_p_mode（仅 root 可读写）" ;;
      '') ;;
      *) warn "PPPoE 配置权限" "$_p_mode（含密码建议 chmod 600）" ;;
    esac
  fi
  if [ -f "${ROOT}/usr/lib/coreelec/pppoe-ctl.sh" ] && [ -z "${SYSROOT}" ]; then
    _p_st="$(sh "${ROOT}/usr/lib/coreelec/pppoe-ctl.sh" --status 2>/dev/null | head -n1)"
    [ -n "$_p_st" ] && info "PPPoE 状态脚本" "$_p_st"
  fi
else
  info "PPPoE 配置" "未配置（备用拨号默认关闭，不影响普通网络；需要时再填 /storage/.config/pppoe/pppoe.conf）"
fi
if [ -d "${ROOT}/sys/class/net/ppp0" ]; then
  rnode /sys/class/net/ppp0/operstate
  info "PPP 接口 ppp0" "存在（operstate=${_rnode_f:-未知}）"
else
  info "PPP 接口" "当前无 ppp0（未拨号时正常）"
fi

# ---------- 20. dune-control 增强设置与插件状态 ----------
section "20. dune-control 增强设置与插件状态 (R77/R88)"
GS2="${ROOT}/storage/.kodi/userdata/guisettings.xml"
CTL2="${ROOT}/usr/share/kodi/addons/script.dune-control/default.py"
if [ -f "$GS2" ]; then
  _ac3="$(gs_value audiooutput.ac3transcode "$GS2")"
  case "$_ac3" in
    true|TRUE|1)  pass "AC3 转码开关" "audiooutput.ac3transcode=true（AC3 转码开启）" ;;
    false|FALSE|0) info "AC3 转码开关" "audiooutput.ac3transcode=false（关闭，默认状态）" ;;
    *)            info "AC3 转码开关" "guisettings 未写入该项（Kodi 默认关闭，由 dune-control 菜单控制）" ;;
  esac
  _cs="$(gs_value subtitles.charset "$GS2")"
  if [ -n "$_cs" ]; then
    info "字幕编码设置" "subtitles.charset=$_cs"
  else
    info "字幕编码设置" "未写入（使用 Kodi 默认）"
  fi
else
  info "AC3 转码开关" "未发现 runtime guisettings.xml（Kodi 可能尚未启动）"
fi
if [ -f "$CTL2" ]; then
  if grep -q 'AUDIO_SETTING_AC3_TRANSCODE' "$CTL2" 2>/dev/null && grep -q 'CHARSET_SETTING' "$CTL2" 2>/dev/null; then
    pass "dune-control 增强项" "AC3 转码与字幕编码接口已内置"
  else
    warn "dune-control 增强项" "未见 AC3 转码/字幕编码接口（请确认插件版本）"
  fi
  if grep -q '_toggle_vivid_plus' "$CTL2" 2>/dev/null && grep -q 'vivid_max' "$CTL2" 2>/dev/null; then
    pass "Vivid+ SDR 增强" "dune-control 已内置一键 Vivid+（VXP vivid_max + AI PQ high）"
  else
    warn "Vivid+ SDR 增强" "未见 Vivid+ 一键增强入口（需 dune-control 1.0.8+）"
  fi
else
  info "dune-control 增强项" "未发现 default.py（跳过）"
fi
DA2="${ROOT}/usr/share/kodi/addons/script.dune-control/addon.xml"
if [ -r "$DA2" ]; then
  _dver="$(grep -m1 -E '^[[:space:]]+version="' "$DA2" 2>/dev/null | sed -n 's/.*version="\([^"]*\)".*/\1/p' | head -n1)"
  pass "dune-control 版本" "addon.xml version=${_dver:-未知}"
fi
DLOG2="${ROOT}/storage/.kodi/temp/log/dune-control.log"
if [ -r "$DLOG2" ]; then
  _dlsz="$(wc -c < "$DLOG2" 2>/dev/null | tr -d ' \r\n')"
  info "dune-control 日志" "存在（${_dlsz:-0} 字节）"
else
  info "dune-control 日志" "尚未产生（未使用菜单时正常）"
fi

# ---------- 20b. super 动态分区只读核验 ----------
section "20b. super 动态分区只读核验"
# [R122] 补上 super 分区健康检查：仅调用只读 info，不挂 loop、不导出镜像，
#   避免自检本身触发旧版 android-super.py features 的多段挂载 EBUSY 崩溃。
SUPER_DEV="${ROOT}/dev/super"
SUPER_PY="${ROOT}/usr/lib/libreelec/android-super.py"
if [ -e "$SUPER_DEV" ] && [ -f "$SUPER_PY" ]; then
  if [ -n "$SYSROOT" ]; then
    info "super 动态分区" "mock 模式跳过 python3 info 探测（设备节点与脚本存在）"
  elif has python3; then
    if has timeout; then
      _sup_info="$(timeout 10 python3 "$SUPER_PY" info 2>&1 || true)"
    else
      _sup_info="$(python3 "$SUPER_PY" info 2>&1 || true)"
    fi
    _sup_act="$(printf '%s\n' "$_sup_info" | sed -n 's/^active  *: //p' | head -n1)"
    _sup_parts="$(printf '%s\n' "$_sup_info" | grep -cE '^[a-z0-9_]+: [0-9]+ extents' 2>/dev/null)"
    if [ -n "$_sup_act" ]; then
      pass "super 动态分区" "${_sup_act}；逻辑分区 ${_sup_parts:-0} 个（只读 info）"
    else
      warn "super 动态分区" "android-super.py info 未返回有效活动槽信息"
    fi
  else
    info "super 动态分区" "无 python3，跳过 android-super.py info 探测"
  fi
else
  info "super 动态分区" "未发现 /dev/super 或 android-super.py（非该机型/旧固件可忽略）"
fi

# ---------- 20c. 播放页 OSD / 返回层级 / 剧集导航（R124/R125） ----------
section "20c. 播放页 OSD 与剧集导航（R124/R125）"
PB_KMP="${ROOT}/usr/share/kodi/system/keymaps/zz-bluray-playback.xml"
PB_SKIN="${ROOT}/usr/share/kodi/addons/skin.bluray/1080p/VideoOSD.xml"
if [ -f "$PB_KMP" ] && grep -q 'RunScript(script.dune-control,back)' "$PB_KMP" \
   && grep -q 'RunScript(script.dune-control,osdback)' "$PB_KMP" \
   && grep -q 'RunScript(script.dune-control,next)' "$PB_KMP"; then
  pass "播放页 keymap" "返回分层/上下集键已安装（zz-bluray-playback.xml）"
else
  warn "播放页 keymap" "未发现 R124/R125 keymap（旧固件或皮肤包尚未增量编译）"
fi
if [ -f "$PB_SKIN" ] && grep -q 'RunScript(script.dune-control,prev)' "$PB_SKIN" \
   && grep -q 'RunScript(script.dune-control,next)' "$PB_SKIN" \
   && grep -q 'RunScript(script.dune-control,episodes)' "$PB_SKIN"; then
  pass "播放页 OSD" "连续剧上一集/下一集/选集入口齐全"
else
  warn "播放页 OSD" "OSD 缺 R124/R125 剧集入口（皮肤版本较旧）"
fi
if [ -f "$CTL2" ] && grep -q 'PLAYBACK_COMMANDS' "$CTL2" \
   && grep -q 'VideoLibrary.GetEpisodes' "$CTL2" \
   && grep -q 'def _playback_osd_back' "$CTL2" \
   && grep -q 'def _playback_episodes' "$CTL2"; then
  pass "dune-control 播放命令" "切集/返回/OSD 分层/选集命令已内置"
else
  warn "dune-control 播放命令" "dune-control 版本较旧，缺 R124/R125 播放命令"
fi
PB_INC="${ROOT}/usr/share/kodi/addons/skin.bluray/1080p/Includes.xml"
if [ -f "$PB_INC" ] && grep -q 'focus_thin.png' "$PB_INC"; then
  info "OSD 焦点样式" "白色细框 focus_thin.png（R125 规格 v2.1）"
else
  info "OSD 焦点样式" "未见 focus_thin.png（皮肤为 R124 或更旧）"
fi

# ---------- 20d. 近期修复上线核验 (R127-R136 / dune-control 1.0.6) ----------
section "20d. 近期修复上线核验 (R127-R136 / dune-control 1.0.6)"
SKD="${ROOT}/usr/share/kodi/addons/skin.bluray"
_THEME_PATCH_OK=0
if [ -d "$SKD" ]; then
  if [ -r "$SKD/addon.xml" ]; then
    _skver="$(sed -n 's/.*<addon[^>]*version="\([^"]*\)".*/\1/p' "$SKD/addon.xml" 2>/dev/null | head -n1)"
    info "皮肤当前版本" "skin.bluray ${_skver:-未知}（R156 目标 rc139+）"
  fi
  if [ -f "$SKD/1080p/DialogProgress.xml" ] \
     && xml_has "$SKD/1080p/DialogProgress.xml" 'id="1"' \
     && xml_has "$SKD/1080p/DialogProgress.xml" 'id="9"' \
     && xml_has "$SKD/1080p/DialogProgress.xml" 'id="20"' \
     && xml_has "$SKD/1080p/DialogProgress.xml" 'id="10"' \
     && xml_has "$SKD/1080p/DialogProgress.xml" 'texturebg' \
     && xml_has "$SKD/1080p/DialogProgress.xml" 'midtexture' \
     && xml_has "$SKD/1080p/DialogExtendedProgressBar.xml" 'id="32"' \
     && ! grep -q '<include>ScrimFull</include>' "$SKD/1080p/DialogExtendedProgressBar.xml" \
     && ! grep -q '<control type="button"' "$SKD/1080p/DialogExtendedProgressBar.xml"; then
    pass "进度通知契约" "DialogProgress id1/9/20/10 + ExtendedProgressBar 30/31/32 且无遮罩/无按钮（R143/R144 通知条）"
  else
    warn "进度通知契约" "DialogProgress/ExtendedProgressBar 不完整或仍含遮罩/按钮（需 rc138+，否则 Emby 添加影视库仍像弹窗）"
  fi
  if [ -f "$GS2" ]; then
    _cn_lang="$(gs_value locale.language "$GS2")"
    _cn_snd="$(gs_value audiooutput.guisoundmode "$GS2")"
    if [ "$_cn_lang" = "resource.language.zh_cn" ] && [ "$_cn_snd" = "0" ]; then
      pass "默认中文/按键音" "locale.language=zh_cn，audiooutput.guisoundmode=0（关按键音）"
    else
      warn "默认中文/按键音" "locale.language=${_cn_lang:-空}，guisoundmode=${_cn_snd:-空}（期望 zh_cn/0；R143 开机自愈，若手改过忽略）"
    fi
  fi
  if [ -f "$SKD/1080p/DialogSelect.xml" ] \
     && xml_has "$SKD/1080p/DialogSelect.xml" 'id="5"' \
     && xml_has "$SKD/1080p/DialogSelect.xml" 'id="7"'; then
    pass "皮肤选择框" "确定/取消按钮 id 5/7 齐全（R127）"
  else
    warn "皮肤选择框" "缺少确定/取消按钮定义（需 rc127+ 修复）"
  fi
  _kb_groups="$(grep -o -F '<control type="grouplist">' "$SKD/1080p/DialogKeyboard.xml" 2>/dev/null | wc -l | tr -d ' \r\n')"
  case "$_kb_groups" in ''|*[!0-9]*) _kb_groups=0 ;; esac
  if [ -f "$SKD/1080p/DialogKeyboard.xml" ] && [ "$_kb_groups" -ge 5 ] 2>/dev/null \
     && xml_has "$SKD/1080p/DialogKeyboard.xml" 'KeyboardKeyCell'; then
    pass "皮肤虚拟键盘" "5 组 grouplist + KeyboardKeyCell 导航（R127）"
  else
    warn "皮肤虚拟键盘" "虚拟键盘导航结构不完整（需 rc127+ 修复）"
  fi
  if [ -f "$SKD/1080p/DialogConfirm.xml" ] \
     && xml_has "$SKD/1080p/DialogConfirm.xml" '<depth>DepthDialog+</depth>' \
     && ! xml_has "$SKD/1080p/DialogConfirm.xml" '<control type="group">'; then
    pass "皮肤确认框" "depth 在窗口根、确认/取消可选中（R128/rc134）"
  else
    warn "皮肤确认框" "确认框层级或按钮结构异常（需 rc134+ 修复）"
  fi
  # [R136/v4.5] 按钮样式整改 + 确定/取消点击契约（确认框标题/胶囊纹理/动作按钮不注入 onclick）
  _btn_fix=""
  [ -f "$SKD/1080p/DialogConfirm.xml" ] && xml_has "$SKD/1080p/DialogConfirm.xml" 'control type="label" id="1"' || _btn_fix="$_btn_fix 确认框标题id1"
  [ -f "$SKD/1080p/DialogConfirm.xml" ] && xml_has "$SKD/1080p/DialogConfirm.xml" 'button_action_focus.png' || _btn_fix="$_btn_fix 确认框新按钮纹理"
  [ -f "$SKD/1080p/DialogConfirm.xml" ] && ! xml_clean "$SKD/1080p/DialogConfirm.xml" | grep -q '<onclick' || _btn_fix="$_btn_fix 确认框按钮onclick冲突"
  [ -f "$SKD/1080p/DialogSelect.xml" ] && xml_has "$SKD/1080p/DialogSelect.xml" 'button_action_focus.png' || _btn_fix="$_btn_fix 选择框新按钮纹理"
  [ -f "$SKD/1080p/DialogSelect.xml" ] && ! xml_clean "$SKD/1080p/DialogSelect.xml" | grep -q '<onclick' || _btn_fix="$_btn_fix 选择框按钮onclick冲突"
  [ -f "$SKD/media/button_action.png" ] && [ -f "$SKD/media/button_action_focus.png" ] || _btn_fix="$_btn_fix 按钮纹理文件"
  if [ -f "$SKD/1080p/Includes.xml" ] \
     && xml_has "$SKD/1080p/Includes.xml" 'name="DlgCloseButton"' \
     && ! xml_clean "$SKD/1080p/Includes.xml" | awk '/name="DlgActionButton"/{f=1} f{print} f&&/<\/include>/{exit}' | grep -q 'onclick'; then
    :
  else
    _btn_fix="$_btn_fix DlgActionButton注入onclick"
  fi
  case "$_btn_fix" in
    '') pass "皮肤按钮样式" "圆角描边胶囊纹理、确认框标题齐全、动作按钮无 onclick 注入（R136/rc137）" ;;
    *)  warn "皮肤按钮样式" "缺少:${_btn_fix}（需 rc137+ 修复）" ;;
  esac
  if [ -f "$SKD/1080p/VideoOSD.xml" ] && xml_has "$SKD/1080p/VideoOSD.xml" 'dune-control,stop' \
     && { xml_has "$SKD/1080p/VideoOSD.xml" 'id="70046"' \
          || { xml_has "$SKD/1080p/VideoOSD.xml" 'content="OsdMenuRow"' \
               && xml_has "$SKD/1080p/VideoOSD.xml" 'name="id" value="70046"'; }; }; then
    pass "皮肤播放页停止键" "更多浮层已含停止键 70046（电影/连续剧统一，R129/rc135/R195 公共类兼容）"
  else
    warn "皮肤播放页停止键" "更多浮层缺停止键（需 rc135+，电影/连续剧统一）"
  fi
  _theme_fix=""
  xml_has "$SKD/1080p/SkinSettings.xml" 'theme.switch' || _theme_fix="$_theme_fix SkinSettings"
  xml_has "$SKD/1080p/Startup.xml" 'theme.sync.v1' || _theme_fix="$_theme_fix Startup"
  if [ -f "$SKD/1080p/Variables.xml" ] && \
     xml_clean "$SKD/1080p/Variables.xml" | awk '/name="MenuBgTextureVar"/{f=1} f{print} f&&/<\/variable>/{exit}' | grep -qF 'ui.theme'; then
    :
  else
    _theme_fix="$_theme_fix Variables"
  fi
  if [ -f "$SKD/1080p/Settings.xml" ] \
     && xml_has "$SKD/1080p/Settings.xml" 'ThemePanelVar' \
     && ! xml_has "$SKD/1080p/Settings.xml" 'colordiffuse="oppo_bg"'; then
    :
  else
    _theme_fix="$_theme_fix Settings"
  fi
  case "$_theme_fix" in
    '') _THEME_PATCH_OK=1; pass "皮肤主题同步补丁" "一键切换锁定方向/旧残留迁移/变量与设置底色跟随（R131/rc136）" ;;
    *)  warn "皮肤主题同步补丁" "缺少:${_theme_fix}（需 rc136+）" ;;
  esac
else
  info "皮肤近期修复" "未发现 skin.bluray 目录（跳过）"
fi
_SK_SET=""
for _ssf in "${ROOT}/storage/.kodi/userdata/addon_data/skin.bluray/settings.xml" "${ROOT}/storage/.kodi/userdata/guisettings.xml"; do
  if [ -f "$_ssf" ] && grep -qE 'id="(ui.theme|menu.bg_theme)"' "$_ssf" 2>/dev/null; then
    _SK_SET="$_ssf"; break
  fi
done
if [ -n "$_SK_SET" ]; then
  _th="$(gs_value ui.theme "$_SK_SET")"
  _bs="$(gs_value bg_style "$_SK_SET")"
  _mb="$(gs_value menu.bg_theme "$_SK_SET")"
  _ns="$(gs_value nav.style "$_SK_SET")"
  info "主题运行值" "ui.theme=${_th:-空} bg_style=${_bs:-空} menu.bg_theme=${_mb:-空} nav.style=${_ns:-空}"
  _theme_bad=""
  case "$_th" in
    1)
      case "$_mb" in
        0) _theme_bad="$_theme_bad menu.bg_theme=0(黑金)" ;;
        '') [ "$_THEME_PATCH_OK" -eq 1 ] || _theme_bad="$_theme_bad menu.bg_theme=空" ;;
      esac
      case "$_bs" in
        0) _theme_bad="$_theme_bad bg_style=0" ;;
        '') [ "$_THEME_PATCH_OK" -eq 1 ] || _theme_bad="$_theme_bad bg_style=空" ;;
      esac
      case "$_ns" in
        0) _theme_bad="$_theme_bad nav.style=0" ;;
        '') [ "$_THEME_PATCH_OK" -eq 1 ] || _theme_bad="$_theme_bad nav.style=空" ;;
      esac ;;
    0)
      [ "$_mb" = "1" ] && _theme_bad="$_theme_bad menu.bg_theme=1(蓝)"
      [ "$_bs" = "1" ] && _theme_bad="$_theme_bad bg_style=1(蓝)"
      [ "$_ns" = "1" ] && _theme_bad="$_theme_bad nav.style=1(蓝)" ;;
  esac
  if [ -n "$_theme_bad" ]; then
    warn "主题背景同步" "主题与默认配色不一致:${_theme_bad}（rc136 升级后重启会自动迁移；若为刻意自定义可忽略）"
  elif [ -n "$_th" ]; then
    pass "主题背景同步" "主题四项配色一致或由变量兜底跟随（ui.theme=${_th}）"
  else
    info "主题背景同步" "设置文件未写 ui.theme（沿用默认逻辑，跳过）"
  fi
else
  info "主题运行值" "未找到含 ui.theme/menu.bg_theme 的设置文件（首次启动或尚未切主题，跳过）"
fi
if [ -f "$CTL2" ]; then
  if grep -q 'def _choice_label' "$CTL2" 2>/dev/null \
     && grep -q 'if not ok and out' "$CTL2" 2>/dev/null \
     && grep -q '_show(title_id, out)' "$CTL2" 2>/dev/null; then
    pass "dune-control AI PQ UI" "选择列表无空[]且应用失败展示细节（1.0.6）"
  else
    warn "dune-control AI PQ UI" "缺少 _choice_label 或失败明细展示（需升级 dune-control 1.0.6）"
  fi
  if grep -q 'def _playback_stop' "$CTL2" 2>/dev/null \
     && grep -q 'def _playback_stop_button' "$CTL2" 2>/dev/null; then
    pass "dune-control 停止命令" "stop 停播并按片源返回电影/连续剧库（1.0.5+）"
  else
    warn "dune-control 停止命令" "缺 stop 命令（需升级 dune-control 1.0.5+）"
  fi
else
  info "dune-control 近期修复" "未发现 default.py（跳过）"
fi

# ---------- 20e. 原生 Emby / 内置 FastVFS 真机核验 (R145-R151) ----------
section "20e. 原生 Emby 与内置 FastVFS 真机核验 (R145-R151)"
_EMBY_KODI_BIN="${ROOT}/usr/lib/kodi/kodi.bin"
if [ -f "$_EMBY_KODI_BIN" ]; then
  if has strings; then
    _emby_hits="$(strings "$_EMBY_KODI_BIN" 2>/dev/null | grep -F \
      -e 'CEmbyService' -e 'emby://' -e 'X-Emby-Authorization' -e 'X-Emby-Token' \
      -e 'EmbyService: removed stored Emby password from settings' \
      -e 'EmbyService: resolved playback for' 2>/dev/null || true)"
    _emby_miss=""
    for _ep in 'CEmbyService' 'emby://' 'X-Emby-Authorization' 'X-Emby-Token' \
               'EmbyService: removed stored Emby password from settings' \
               'EmbyService: resolved playback for'; do
      printf '%s\n' "$_emby_hits" | grep -qF -- "$_ep" || _emby_miss="$_emby_miss [$_ep]"
    done
    if [ -z "$_emby_miss" ]; then
      pass "Kodi 二进制 Emby 符号" "CEmbyService/emby:///X-Emby 请求头/R147 启动清密/播放解析字面量均已编入 kodi.bin"
    else
      warn "Kodi 二进制 Emby 符号" "缺少:${_emby_miss}（可能为旧固件/补丁未编入，需 beta63+ 完整构建）"
    fi
    _fast_hits="$(strings "$_EMBY_KODI_BIN" 2>/dev/null | grep -F \
      -e 'FastVFS: Media type from URL ext=' \
      -e 'FastVFS eligible URL bypasses Kodi CFileCache' 2>/dev/null || true)"
    _fast_miss=""
    for _fp in 'FastVFS: Media type from URL ext=' 'FastVFS eligible URL bypasses Kodi CFileCache'; do
      printf '%s\n' "$_fast_hits" | grep -qF -- "$_fp" || _fast_miss="$_fast_miss [$_fp]"
    done
    if [ -z "$_fast_miss" ]; then
      pass "Kodi 二进制 FastVFS 符号" "内置 FastVFS 媒体路由 + R151 CFileCache 自动旁路均已编入 kodi.bin"
    else
      warn "Kodi 二进制 FastVFS 符号" "缺少:${_fast_miss}（R145/R151 可能被回退或为旧固件）"
    fi
  else
    info "Kodi 二进制符号" "本环境无 strings，跳过 kodi.bin 符号核验（构建期 smoke §35 已覆盖）"
  fi
else
  info "Kodi 二进制符号" "未发现 ${_EMBY_KODI_BIN}（mock/非标准根，跳过）"
fi

_EMBY_SETTINGS_XML="${ROOT}/usr/share/kodi/system/settings/settings.xml"
if [ -f "$_EMBY_SETTINGS_XML" ]; then
  _emby_ui_hits="$(xml_clean "$_EMBY_SETTINGS_XML" | grep -F \
    -e 'id="emby.server"' -e 'id="emby.username"' -e 'id="emby.password"' \
    -e 'id="emby.login"' -e 'id="emby.sync"' -e 'id="emby.serverscan"' \
    -e 'id="emby.logout"' 2>/dev/null || true)"
  _emby_ui_miss=""
  for _ek in emby.server emby.username emby.password emby.login emby.sync emby.serverscan emby.logout; do
    printf '%s\n' "$_emby_ui_hits" | grep -qF -- "id=\"$_ek\"" || _emby_ui_miss="$_emby_ui_miss $_ek"
  done
  if [ -z "$_emby_ui_miss" ]; then
    pass "Emby 设置项" "系统 settings.xml 含 7 个 emby.* 项（服务器/用户名/密码/登录/立即同步/扫描/退出）"
  else
    warn "Emby 设置项" "settings.xml 缺少:${_emby_ui_miss}（需 beta63+/R146+ 完整镜像）"
  fi
else
  info "Emby 设置项" "未发现安装后的系统 settings.xml（mock/不完整根，跳过）"
fi

_EMBY_LANG_PO="${ROOT}/usr/share/kodi/addons/resource.language.zh_cn/resources/strings.po"
if [ -f "$_EMBY_LANG_PO" ]; then
  if grep -qF 'msgctxt "#39610"' "$_EMBY_LANG_PO" 2>/dev/null \
     && grep -qF 'Emby 服务器地址' "$_EMBY_LANG_PO" 2>/dev/null; then
    pass "Emby 中文文案" "zh_cn strings.po 含 #39610/#39612 Emby 文案"
  else
    warn "Emby 中文文案" "zh_cn strings.po 缺 #39610 或 Emby 服务器地址（核对 kodi-language-zh_cn 合并结果）"
  fi
else
  info "Emby 中文文案" "未发现 zh_cn strings.po（mock/语言包未安装，跳过）"
fi

_emby_srv=""; _emby_user=""; _emby_pwd=""
if [ -f "$RT_GS" ]; then
  _emby_srv="$(gs_value emby.server "$RT_GS")"
  _emby_user="$(gs_value emby.username "$RT_GS")"
  _emby_pwd="$(gs_value emby.password "$RT_GS")"
  if [ -n "$_emby_pwd" ]; then
    fail "Emby 密码落盘" "runtime guisettings.xml 的 emby.password 非空（违反 R147/R148 不落盘契约；重启后仍在请立即清理并回传日志）"
  else
    pass "Emby 密码落盘" "runtime guisettings.xml 中 emby.password 为空/未出现（不输出密码）"
  fi
  if [ -n "$_emby_srv" ]; then
    if [ -n "$_emby_user" ]; then
      pass "Emby 服务器配置" "已填写 emby.server + emby.username（不输出地址/用户名/密码）"
    else
      warn "Emby 服务器配置" "已填写 emby.server 但 emby.username 为空"
    fi
  else
    info "Emby 服务器配置" "未填写 emby.server（原生 Emby 未启用属正常）"
  fi
fi

_EMBY_SESSION="${ROOT}/storage/.kodi/userdata/emby_session.json"
if [ -f "$_EMBY_SESSION" ]; then
  _emby_sess_res="unknown"
  if has python3; then
    _emby_sess_res="$(python3 - "$_EMBY_SESSION" 2>/dev/null <<'PY'
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as fh:
        data = json.load(fh)
except Exception:
    print("bad-json")
    raise SystemExit(0)
if not isinstance(data, dict):
    print("bad-root")
    raise SystemExit(0)
if "password" in data or "Password" in data:
    print("password-key")
    raise SystemExit(0)
if not (isinstance(data.get("serverUrl"), str) and data.get("serverUrl")
        and isinstance(data.get("accessToken"), str) and data.get("accessToken")):
    print("incomplete")
    raise SystemExit(0)
print("ok")
PY
)"
  else
    if grep -q '"serverUrl"' "$_EMBY_SESSION" 2>/dev/null \
       && grep -q '"accessToken"' "$_EMBY_SESSION" 2>/dev/null \
       && ! grep -qi '"password"' "$_EMBY_SESSION" 2>/dev/null; then
      _emby_sess_res="ok"
    else
      _emby_sess_res="grep-fallback-bad"
    fi
  fi
  case "$_emby_sess_res" in
    ok) pass "Emby 会话文件" "emby_session.json 结构有效（serverUrl/accessToken 存在，未输出内容）" ;;
    password-key) fail "Emby 会话安全" "emby_session.json 含 password 字段（违反不保存密码契约；请退出登录后重新登录并回传）" ;;
    *) warn "Emby 会话文件" "emby_session.json 无效/不完整（${_emby_sess_res}；未登录或会话过期可忽略，重新登录即可）" ;;
  esac
  _emby_perm="$(stat -c %a "$_EMBY_SESSION" 2>/dev/null || true)"
  case "$_emby_perm" in
    600|0600) pass "Emby 会话权限" "emby_session.json 权限 0600（仅属主可读写）" ;;
    *) warn "Emby 会话权限" "权限=${_emby_perm:-未知}（源码 SaveSession 应设 0600；建议 chmod 600）" ;;
  esac
else
  if [ -n "$_emby_srv" ]; then
    info "Emby 会话文件" "已配置服务器但未发现 emby_session.json（未登录/已退出/登录失败或会话过期）"
  else
    info "Emby 会话文件" "未发现 emby_session.json（未登录 Emby 属正常）"
  fi
fi

_emby_db=""
for _dbf in "${ROOT}"/storage/.kodi/userdata/Database/MyVideos*.db; do
  [ -f "$_dbf" ] || continue
  if [ -z "$_emby_db" ] || [ "$_dbf" -nt "$_emby_db" ]; then _emby_db="$_dbf"; fi
done
if [ -n "$_emby_db" ] && has python3; then
  _emby_dbres="$(python3 - "$_emby_db" 2>/dev/null <<'PY'
import sqlite3
import sys

def query(uri):
    con = sqlite3.connect(uri, uri=True, timeout=1.5)
    try:
        emby = con.execute("SELECT COUNT(*) FROM path WHERE strPath LIKE 'emby://%'").fetchone()[0]
        total = con.execute("SELECT COUNT(*) FROM path").fetchone()[0]
    finally:
        con.close()
    return emby, total

try:
    try:
        emby, total = query("file:" + sys.argv[1] + "?mode=ro")
    except sqlite3.OperationalError:
        # WAL 库在只读挂载/缺 -shm 写权限时 mode=ro 会失败；immutable 只读回退用于自检统计，不改库。
        emby, total = query("file:" + sys.argv[1] + "?mode=ro&immutable=1")
    print("%d %d" % (emby, total))
except Exception as exc:
    print("ERR:%s" % type(exc).__name__)
PY
)"
  case "$_emby_dbres" in
    '')
      info "Emby 媒体库同步" "MyVideos DB 只读查询无返回（跳过）" ;;
    ERR*)
      _db_err="${_emby_dbres#ERR:}"
      info "Emby 媒体库同步" "MyVideos DB 只读查询失败（${_db_err:-未知原因}；可能未生成库/表结构未就绪/库被占用，跳过）" ;;
    *' '*)
      _emby_paths="${_emby_dbres%% *}"; _all_paths="${_emby_dbres##* }"
      case "$_emby_paths" in
        ''|*[!0-9]*) info "Emby 媒体库同步" "MyVideos 查询返回异常，跳过" ;;
        *)
          if [ "$_emby_paths" -gt 0 ]; then
            pass "Emby 媒体库同步" "MyVideos DB 已写入 ${_emby_paths} 条 emby:// 路径（总路径 ${_all_paths} 条）"
          elif [ -f "$_EMBY_SESSION" ]; then
            info "Emby 媒体库同步" "MyVideos DB 暂无 emby:// 条目（可能尚未同步/正在同步；可点「立即同步」后再跑）"
          fi ;;
      esac ;;
  esac
elif [ -n "$_emby_db" ]; then
  info "Emby 媒体库同步" "无 python3，跳过 MyVideos DB 只读查询"
elif [ -f "$_EMBY_SESSION" ]; then
  info "Emby 媒体库同步" "未发现 MyVideos*.db（尚未生成视频库，跳过）"
fi

_KODI_LOG="${ROOT}/storage/.kodi/temp/kodi.log"
if [ -f "$_KODI_LOG" ]; then
  _emby_sync_n="$(grep -cE 'EmbyLibrary: (sync complete for|incremental sync complete|incremental sync no changes)' "$_KODI_LOG" 2>/dev/null || true)"
  case "$_emby_sync_n" in ''|*[!0-9]*) _emby_sync_n=0 ;; esac
  if [ "$_emby_sync_n" -gt 0 ]; then
    pass "Emby 同步日志" "kodi.log 已出现 Emby 全量/增量同步完成或无需变更记录（${_emby_sync_n} 次）"
  elif [ -f "$_EMBY_SESSION" ]; then
    info "Emby 同步日志" "未见同步完成记录（可能尚未同步/正在同步或日志已轮转；点「立即同步」后再跑）"
  fi
  _emby_play_n="$(grep -cF 'EmbyService: resolved playback for' "$_KODI_LOG" 2>/dev/null || true)"
  case "$_emby_play_n" in ''|*[!0-9]*) _emby_play_n=0 ;; esac
  if [ "$_emby_play_n" -gt 0 ]; then
    pass "Emby 播放解析" "kodi.log 已出现 resolved playback（${_emby_play_n} 次，未输出 URL/token）"
  elif [ -f "$_EMBY_SESSION" ]; then
    info "Emby 播放解析" "未见 resolved playback（尚未播放 Emby 视频或日志已轮转）"
  fi
  _emby_clear_n="$(grep -cF 'EmbyService: removed stored Emby password from settings' "$_KODI_LOG" 2>/dev/null || true)"
  case "$_emby_clear_n" in ''|*[!0-9]*) _emby_clear_n=0 ;; esac
  if [ "$_emby_clear_n" -gt 0 ]; then
    info "Emby 启动清密" "kodi.log 记录清密 ${_emby_clear_n} 次（曾清理旧版本残留明文，属正常；每次启动最多 1 次）"
  fi
  if grep -qF 'FastVFS eligible URL bypasses Kodi CFileCache' "$_KODI_LOG" 2>/dev/null \
     || grep -qF 'ISO direct stream mode without separate ISO cache' "$_KODI_LOG" 2>/dev/null \
     || grep -qF 'ISO direct-range mode active' "$_KODI_LOG" 2>/dev/null; then
    pass "FastVFS 单层缓存" "kodi.log 已出现 FastVFS 旁路/ISO 单流直读日志（仅保留单层缓存，无第二套 ISO 页缓存）"
  elif grep -qF 'FastVFS: Media type from URL ext=' "$_KODI_LOG" 2>/dev/null \
       || grep -qF 'FastVFS: opened' "$_KODI_LOG" 2>/dev/null; then
    info "FastVFS 单层缓存" "已见 FastVFS 媒体路由；未见旁路日志（可能 buffermode=3 或本次未播 ISO，建议播放一次 Emby ISO/MKV 后再跑）"
  else
    info "FastVFS 单层缓存" "日志未见 FastVFS 路由/旁路字样（播放一次 HTTP/Emby 视频后再跑）"
  fi
else
  info "Emby 运行日志" "未发现 kodi.log（跳过同步/播放/旁路日志核验）"
fi
if [ -d "${ROOT}/storage/.kodi/addons/vfs.stream.fast" ]; then
  info "旧 FastVFS 插件" "检测到 vfs.stream.fast（内置实现仍优先接管视频；保留不影响，可自行卸载）"
fi

_log_scan_files=0; _log_scan_hits=0; _log_scan_names=""
for _lf in "${ROOT}/storage/.kodi/temp/kodi.log" "${ROOT}/storage/.kodi/temp/kodi.old.log"; do
  [ -f "$_lf" ] || continue
  _log_scan_files=$((_log_scan_files+1))
  if grep -qE 'api_key=' "$_lf" 2>/dev/null; then
    _log_scan_hits=$((_log_scan_hits+1)); _log_scan_names="$_log_scan_names api_key"
  fi
  if grep -qE 'X-Emby-Token' "$_lf" 2>/dev/null; then
    _log_scan_hits=$((_log_scan_hits+1)); _log_scan_names="$_log_scan_names X-Emby-Token"
  fi
  if grep -qE 'X-MediaBrowser-Token' "$_lf" 2>/dev/null; then
    _log_scan_hits=$((_log_scan_hits+1)); _log_scan_names="$_log_scan_names X-MediaBrowser-Token"
  fi
  if grep -qE 'Authorization:' "$_lf" 2>/dev/null; then
    _log_scan_hits=$((_log_scan_hits+1)); _log_scan_names="$_log_scan_names Authorization"
  fi
  if grep -qF '"accessToken"' "$_lf" 2>/dev/null; then
    _log_scan_hits=$((_log_scan_hits+1)); _log_scan_names="$_log_scan_names accessToken"
  fi
  if grep -qE 'https?://[^ ]*[?&](sign|expires|token|api_key)=' "$_lf" 2>/dev/null; then
    _log_scan_hits=$((_log_scan_hits+1)); _log_scan_names="$_log_scan_names signed-url"
  fi
done
if [ "$_log_scan_files" -eq 0 ]; then
  info "日志敏感信息" "未发现 kodi.log/kodi.old.log（跳过脱敏扫描）"
elif [ "$_log_scan_hits" -eq 0 ]; then
  pass "日志敏感信息" "kodi.log/kodi.old.log 未命中 api_key/X-Emby-Token/Authorization/accessToken/签名 URL 模式"
else
  warn "日志敏感信息" "日志命中 ${_log_scan_hits} 处敏感模式（${_log_scan_names# }）；报告不打印原文，请勿直接外发原始 kodi.log，关闭调试并清理后复测"
fi

# ---------- 20f. R151/R152 配置、自愈标记与开关机时序 ----------
section "20f. R151/R152 配置、自愈标记与开关机时序"
if [ -f "$RT_GS" ]; then
  _gsfmt="$(gs_format_check "$RT_GS")"
  case "$_gsfmt" in
    v2:*) pass "guisettings v2 扁平格式" "version=2，${_gsfmt#v2:} 个根直接 setting，无嵌套/无 value 属性/无重复（Kodi 21 LoadSetting 可读）" ;;
    absent) info "guisettings v2 扁平格式" "未发现 runtime guisettings.xml（跳过）" ;;
    no-python) info "guisettings v2 扁平格式" "本环境无 python3，跳过结构解析（gs_value 仍可用）" ;;
    *) warn "guisettings v2 扁平格式" "检测异常 ${_gsfmt}（旧分组/属性格式会被 Kodi 21 静默忽略，需重启触发自愈或重建）" ;;
  esac
  _24h="$(gs_value locale.use24hourclock "$RT_GS")"
  _region="$(gs_value bluray.playerregion "$RT_GS")"
  _bmode="$(gs_value filecache.buffermode "$RT_GS")"
  case "$_region" in
    1|2|4) _region_valid=1 ;;
    *) _region_valid=0 ;;
  esac
  if [ "$_24h" = "true" ] && [ "$_region" = "4" ]; then
    pass "时制/蓝光区码" "locale.use24hourclock=true（24h），bluray.playerregion=4（C 区）"
  elif [ "$_region_valid" -eq 0 ] && [ -n "$_region" ]; then
    warn "时制/蓝光区码" "playerregion=${_region} 非法（合法仅 1/2/4），Kodi 会回落 A 区；R152 应纠正为 4，若仍在请重启或回传配置"
  elif [ "$_region" = "1" ] || [ "$_region" = "2" ]; then
    info "时制/蓝光区码" "playerregion=${_region}（用户合法手选 A/B 区），24h=${_24h:-空}"
  else
    info "时制/蓝光区码" "24h=${_24h:-空}，playerregion=${_region:-空}（若用户手动改过 12 小时制可忽略）"
  fi
  case "$_bmode" in
    4) pass "Kodi 播放缓存默认" "filecache.buffermode=4（SMB/NFS 走 Kodi 原生缓存；FastVFS URL 由 File::Open 自动旁路，不双层）" ;;
    3) info "Kodi 播放缓存默认" "filecache.buffermode=3（用户全局关闭 Kodi 缓存；FastVFS 仍独立工作）" ;;
    '') info "Kodi 播放缓存默认" "runtime 未写 filecache.buffermode（首次启动/沿用默认）" ;;
    *) info "Kodi 播放缓存默认" "filecache.buffermode=${_bmode}（用户自定义值）" ;;
  esac
  _heal_miss=""
  for _hm in .cn-defaults-r143-selfheal-v2 .cn-defaults-r151-cache-default; do
    [ -s "${ROOT}/storage/.config/${_hm}" ] || _heal_miss="$_heal_miss ${_hm}"
  done
  if [ -z "$_heal_miss" ]; then
    pass "默认值自愈标记" "R143/R152 与 R151 迁移标记均已生成且非空"
  else
    warn "默认值自愈标记" "缺少:${_heal_miss}（首次刷机自愈可能未跑完/旧固件；重启后再跑）"
  fi
else
  info "guisettings v2 扁平格式" "未发现 runtime guisettings.xml（首次启动前/mock，跳过）"
fi

_SKSH_LOG="${ROOT}/storage/.kodi/temp/skin-selfheal.log"
if [ -f "$_SKSH_LOG" ]; then
  _hl_miss=""
  grep -qF 'cn-defaults-heal.py completed' "$_SKSH_LOG" 2>/dev/null || _hl_miss="$_hl_miss cn-defaults-heal"
  grep -qF 'webserver-selfheal.py completed' "$_SKSH_LOG" 2>/dev/null || _hl_miss="$_hl_miss webserver-selfheal"
  if [ -z "$_hl_miss" ]; then
    pass "开机自愈日志" "skin-selfheal.log 含 cn-defaults-heal + webserver-selfheal completed"
  else
    warn "开机自愈日志" "skin-selfheal.log 未记录:${_hl_miss}（查看该日志 WARN 行）"
  fi
else
  info "开机自愈日志" "未发现 skin-selfheal.log（首次启动前/mock，跳过）"
fi

_KODI_UNIT="${ROOT}/usr/lib/systemd/system/kodi.service"
_KODI_AUTO_UNIT="${ROOT}/usr/lib/systemd/system/kodi-autostart.service"
if [ -f "$_KODI_UNIT" ]; then
  _kodi_after_bad=0
  grep -E '^After=' "$_KODI_UNIT" 2>/dev/null | grep -q 'network-online.target' && _kodi_after_bad=1
  _auto_after_bad=0
  if [ -f "$_KODI_AUTO_UNIT" ]; then
    grep -E '^After=' "$_KODI_AUTO_UNIT" 2>/dev/null | grep -q 'network-online.target' && _auto_after_bad=1
  fi
  if [ "$_kodi_after_bad" -eq 0 ] && [ "$_auto_after_bad" -eq 0 ] \
     && grep -q '^Wants=network-online.target' "$_KODI_UNIT" 2>/dev/null; then
    pass "Kodi 开机时序" "kodi.service/kodi-autostart 不再 After network-online，保留 Wants 兜底（首帧不等网络）"
  else
    warn "Kodi 开机时序" "kodi.service/kodi-autostart 仍 After network-online 或缺 Wants=network-online（R152 修复未生效，开机可能被网络等待阻塞）"
  fi
else
  info "Kodi 开机时序" "未发现 kodi.service（mock/非标准根，跳过）"
fi

_WAIT_UNIT="${ROOT}/usr/lib/systemd/system/kodi-waitonnetwork.service"
if [ -f "$_WAIT_UNIT" ]; then
  if grep -q '^Environment=WAIT_NETWORK_TIME=3' "$_WAIT_UNIT" 2>/dev/null; then
    pass "Kodi 网络等待兜底" "kodi-waitonnetwork 带 WAIT_NETWORK_TIME=3 兜底（配置文件存在仍可覆盖）"
  else
    warn "Kodi 网络等待兜底" "kodi-waitonnetwork 缺 Environment=WAIT_NETWORK_TIME=3（配置缺失时参数为空，R152 修复未生效）"
  fi
else
  info "Kodi 网络等待兜底" "未发现 kodi-waitonnetwork.service（mock/非标准根，跳过）"
fi

_SH_BAD=""; _SH_SEEN=0
for _shu in skin-selfheal.service kodi-data-ram-setup.service kodi-tmpfs-log-setup.service; do
  _shf="${ROOT}/usr/lib/systemd/system/${_shu}"
  [ -f "$_shf" ] || continue
  _SH_SEEN=$((_SH_SEEN+1))
  grep -q '^Conflicts=shutdown.target' "$_shf" 2>/dev/null || _SH_BAD="$_SH_BAD ${_shu}:缺Conflicts"
  grep -E '^Before=' "$_shf" 2>/dev/null | grep -q 'shutdown.target' || _SH_BAD="$_SH_BAD ${_shu}:未Before-shutdown"
done
if [ "$_SH_SEEN" -gt 0 ]; then
  _shf="${ROOT}/usr/lib/systemd/system/skin-selfheal.service"
  if [ -f "$_shf" ]; then
    grep -E '^Before=' "$_shf" 2>/dev/null | grep -q 'kodi.service' || _SH_BAD="$_SH_BAD skin-selfheal:未Before-kodi"
    grep -E '^After=' "$_shf" 2>/dev/null | grep -q 'kodi-data-ram-setup.service' || _SH_BAD="$_SH_BAD skin-selfheal:未After-ram-setup"
    grep -q '^RequiresMountsFor=/storage' "$_shf" 2>/dev/null || _SH_BAD="$_SH_BAD skin-selfheal:缺RequiresMountsFor-storage"
  fi
  if [ -z "$_SH_BAD" ]; then
    pass "关机同步时序" "skin-selfheal/kodi-data-ram/kodi-tmpfs-log 均显式排在 shutdown.target 前，RAM/tmpfs ExecStop 有保证"
  else
    warn "关机同步时序" "异常:${_SH_BAD}（R152 修复未生效，关机会丢配置/日志）"
  fi
else
  info "关机同步时序" "未发现关机同步相关 unit（mock/非标准根，跳过）"
fi

_HOOK_BAD=""; _HOOK_SEEN=0
for _hu in kodi-halt.service kodi-poweroff.service kodi-reboot.service; do
  _hf="${ROOT}/usr/lib/systemd/system/${_hu}"
  [ -f "$_hf" ] || continue
  _HOOK_SEEN=$((_HOOK_SEEN+1))
  grep -q 'kodi-after' "$_hf" 2>/dev/null || _HOOK_BAD="$_HOOK_BAD ${_hu}:无kodi-after"
  grep -E '^Before=' "$_hf" 2>/dev/null | grep -q 'systemd-' || _HOOK_BAD="$_HOOK_BAD ${_hu}:未Before-systemd"
done
if [ "$_HOOK_SEEN" -gt 0 ]; then
  if [ -z "$_HOOK_BAD" ]; then
    pass "关机钩子单元" "halt/poweroff/reboot 均先执行 kodi-after 并排在 systemd 关机前"
  else
    warn "关机钩子单元" "异常:${_HOOK_BAD}"
  fi
else
  info "关机钩子单元" "未发现 kodi-halt/poweroff/reboot unit（mock/非标准根，跳过）"
fi

_SLPDIR="${ROOT}/usr/lib/systemd/system-sleep"
if [ -d "$_SLPDIR" ]; then
  _slpn=0
  for _sf in "${_SLPDIR}"/*; do [ -f "$_sf" ] && _slpn=$((_slpn+1)); done
  if [ "$_slpn" -gt 0 ]; then
    pass "待机/唤醒钩子" "system-sleep 下已安装 ${_slpn} 个钩子"
  else
    info "待机/唤醒钩子" "system-sleep 目录为空（无 sleep hooks）"
  fi
else
  info "待机/唤醒钩子" "未发现 /usr/lib/systemd/system-sleep（mock/非标准根，跳过）"
fi

if [ -f "$_KODI_LOG" ]; then
  _badset="$(grep -cE 'unable to read value of setting|Failed to read setting' "$_KODI_LOG" 2>/dev/null || true)"
  case "$_badset" in ''|*[!0-9]*) _badset=0 ;; esac
  if [ "$_badset" -gt 0 ]; then
    warn "配置加载日志" "kodi.log 出现 ${_badset} 次 unable/Failed to read setting（可能旧配置键/类型不兼容，请对照 guisettings.xml）"
  else
    pass "配置加载日志" "未见 unable to read value of setting / Failed to read setting"
  fi
else
  info "配置加载日志" "未发现 kodi.log（跳过）"
fi

# ---------- 20g. R156-R159 修复上线核验 (beta66+) ----------
section "20g. R156-R159 修复上线核验 (beta66+)"

# R156：皮肤 rc139 高频 Skin.SetString → 窗口内存属性；dune-control 1.0.7 防连按
_SKD20G="${ROOT}/usr/share/kodi/addons/skin.bluray"
if [ -d "$_SKD20G" ]; then
  _skver20g=""
  [ -r "$_SKD20G/addon.xml" ] && _skver20g="$(sed -n 's/.*<addon[^>]*version="\([^"]*\)".*/\1/p' "$_SKD20G/addon.xml" 2>/dev/null | head -n1)"
  _skrc20g="$(printf '%s' "$_skver20g" | sed -n 's/.*~rc\([0-9][0-9]*\).*/\1/p')"
  case "$_skrc20g" in ''|*[!0-9]*) _skrc20g=0 ;; esac
  if [ "$_skrc20g" -ge 139 ] 2>/dev/null; then
    pass "皮肤 R156 版本" "skin.bluray ${_skver20g}（rc139+，高频焦点联动改窗口内存属性）"
  else
    warn "皮肤 R156 版本" "当前 ${_skver20g:-未知}（需 rc139+；旧版 Home/Settings 高频 Skin.SetString 会同步落盘卡顿）"
  fi
  _r156_bad=""
  if [ -f "$_SKD20G/1080p/Home.xml" ]; then
    xml_clean "$_SKD20G/1080p/Home.xml" | grep -qF 'Skin.SetString(home.section' && _r156_bad="$_r156_bad Home:home.section仍写Skin.SetString"
    xml_clean "$_SKD20G/1080p/Home.xml" | grep -qF 'Skin.SetString(media.root' && _r156_bad="$_r156_bad Home:media.root仍写Skin.SetString"
    # R181：按钮壳与事件槽收口到 Includes.xml 公用类 HomeNavButton，Home.xml 只调用该类
    if xml_has "$_SKD20G/1080p/Home.xml" 'SetProperty(home.section,'; then
      :
    elif xml_has "$_SKD20G/1080p/Home.xml" 'content="HomeNavButton"' \
      && [ -f "$_SKD20G/1080p/Includes.xml" ] \
      && xml_has "$_SKD20G/1080p/Includes.xml" 'SetProperty(home.section,'; then
      :
    else
      _r156_bad="$_r156_bad Home:缺home.section窗口属性"
    fi
    if xml_has "$_SKD20G/1080p/Home.xml" 'SetProperty(media.root,'; then
      :
    elif xml_has "$_SKD20G/1080p/Home.xml" 'content="HomeNavButton"' \
      && [ -f "$_SKD20G/1080p/Includes.xml" ] \
      && xml_has "$_SKD20G/1080p/Includes.xml" 'SetProperty(media.root,'; then
      :
    else
      _r156_bad="$_r156_bad Home:缺media.root窗口属性"
    fi
  else
    _r156_bad="$_r156_bad 缺Home.xml"
  fi
  if [ -f "$_SKD20G/1080p/Settings.xml" ]; then
    xml_clean "$_SKD20G/1080p/Settings.xml" | grep -qF 'Skin.SetString(settings.cat' && _r156_bad="$_r156_bad Settings:settings.cat仍写Skin.SetString"
    xml_has "$_SKD20G/1080p/Settings.xml" 'SetProperty(settings.cat,' || _r156_bad="$_r156_bad Settings:缺settings.cat窗口属性"
    xml_has "$_SKD20G/1080p/Settings.xml" 'Window(settings).Property(settings.cat)' || _r156_bad="$_r156_bad Settings:未读settings窗口属性"
  else
    _r156_bad="$_r156_bad 缺Settings.xml"
  fi
  if [ -f "$_SKD20G/1080p/Variables.xml" ]; then
    xml_has "$_SKD20G/1080p/Variables.xml" 'Window(home).Property(home.section)' || _r156_bad="$_r156_bad Variables:缺home.section读取"
    xml_has "$_SKD20G/1080p/Variables.xml" 'Window(home).Property(media.root)' || _r156_bad="$_r156_bad Variables:缺media.root读取"
  else
    _r156_bad="$_r156_bad 缺Variables.xml"
  fi
  if [ -z "$_r156_bad" ]; then
    pass "皮肤 R156 窗口属性" "Home/Settings/Variables 高频状态已改内存属性，未再写 Skin.SetString"
  else
    warn "皮肤 R156 窗口属性" "异常:${_r156_bad}（快速连续操作可能仍触发 guisettings.xml 同步落盘）"
  fi
else
  info "皮肤 R156 窗口属性" "未发现 skin.bluray 目录（跳过）"
fi

_CTL20G="${ROOT}/usr/share/kodi/addons/script.dune-control/default.py"
_DA20G="${ROOT}/usr/share/kodi/addons/script.dune-control/addon.xml"
_dcver20g=""
[ -r "$_DA20G" ] && _dcver20g="$(grep -m1 -E '^[[:space:]]+version="' "$_DA20G" 2>/dev/null | sed -n 's/.*version="\([^"]*\)".*/\1/p' | head -n1)"
if [ -f "$_CTL20G" ]; then
  _r156ctl_bad=""
  grep -qF 'fcntl.flock' "$_CTL20G" || _r156ctl_bad="$_r156ctl_bad 缺flock"
  grep -qF '_PLAYBACK_COOLDOWNS' "$_CTL20G" || _r156ctl_bad="$_r156ctl_bad 缺防抖表"
  grep -qF 'setProperty("media.root"' "$_CTL20G" || _r156ctl_bad="$_r156ctl_bad 缺窗口属性setProperty"
  if [ -z "$_r156ctl_bad" ]; then
    pass "dune-control R156 防连按" "1.0.7+ 已含跨进程 flock/同类命令防抖/停播窗口属性（当前 ${_dcver20g:-未知}）"
  else
    warn "dune-control R156 防连按" "缺少:${_r156ctl_bad}（需 1.0.7+，否则快速连按仍可能脚本风暴）"
  fi
  case "$_dcver20g" in
    1.0.[7-9]|1.0.[1-9][0-9]*|1.[1-9].*) pass "dune-control R156 版本" "addon.xml version=${_dcver20g}" ;;
    *) warn "dune-control R156 版本" "addon.xml version=${_dcver20g:-未知}（期望 1.0.7+）" ;;
  esac
else
  info "dune-control R156 防连按" "未发现 default.py（跳过）"
fi

# R157：SSH 标记 / rollback 兜底退出码 / dv-tune dry-run 偏好 / tmpfs 默认路径
_SSHD20G="${ROOT}/usr/lib/libreelec/sshd-default-on.sh"
if [ -f "$_SSHD20G" ]; then
  if grep -qF 'sshd.default-created' "$_SSHD20G" 2>/dev/null \
     && grep -qF 'if [ -e "$SEEN" ]' "$_SSHD20G" 2>/dev/null; then
    pass "SSH R157 持久化修复" "sshd-default-on.sh 含初始化标记与已关闭分支（设置界面关闭 SSH 后重启不反弹）"
  else
    warn "SSH R157 持久化修复" "脚本缺 sshd.default-created 标记逻辑（关闭 SSH 后重启可能被自动打开）"
  fi
else
  info "SSH R157 持久化修复" "未发现 sshd-default-on.sh（mock/非标准根，跳过）"
fi
_SSH_SEEN_RT="${ROOT}/storage/.cache/services/sshd.default-created"
_SSH_DIS_RT="${ROOT}/storage/.cache/services/sshd.disable"
if [ -e "$_SSH_DIS_RT" ]; then
  info "SSH 初始化标记" "存在 sshd.disable（维护显式禁用，跳过默认开启状态检查）"
elif [ -e "$_SSH_SEEN_RT" ]; then
  pass "SSH 初始化标记" "sshd.default-created 已生成（可区分首次初始化与用户主动关闭）"
else
  info "SSH 初始化标记" "未见 sshd.default-created（首次启动前/尚未执行；启动后再复测）"
fi

_RB20G="${ROOT}/usr/lib/coreelec/dune-rollback.sh"
if [ -f "$_RB20G" ]; then
  if grep -q '^ensure_conf()' "$_RB20G" 2>/dev/null \
     && grep -q 'ensure_conf ||' "$_RB20G" 2>/dev/null \
     && grep -qF 'exit $?' "$_RB20G" 2>/dev/null; then
    pass "dune-rollback R157 修复" "缺用户配置可兜底创建，失败不被无条件 exit 0 掩盖"
  else
    warn "dune-rollback R157 修复" "缺 ensure_conf 或 exit \$?（缺配置回滚/失败退出码仍异常）"
  fi
else
  info "dune-rollback R157 修复" "未发现 dune-rollback.sh（跳过）"
fi

_DVT20G="${ROOT}/usr/lib/coreelec/dv-tune.sh"
if [ -f "$_DVT20G" ]; then
  if grep -qF '偏好已保存: $CFG_FILE' "$_DVT20G" 2>/dev/null \
     && grep -qF 'dry-run：偏好已保存，未写 sysfs' "$_DVT20G" 2>/dev/null; then
    pass "dv-tune R157 修复" "dry-run 也持久化档位偏好且不写 sysfs，仅 --apply 写节点"
  else
    warn "dv-tune R157 修复" "缺 dry-run 偏好保存逻辑（--preset 不带 --apply 偏好会丢）"
  fi
else
  info "dv-tune R157 修复" "未发现 dv-tune.sh（跳过）"
fi

_TMPFS_UP20G="${ROOT}/usr/lib/coreelec/kodi-tmpfs-log-up.sh"
_TMPFS_DN20G="${ROOT}/usr/lib/coreelec/kodi-tmpfs-log-down.sh"
_tmpfs_seen=0; _tmpfs_bad=""
for _tfile in "$_TMPFS_UP20G" "$_TMPFS_DN20G"; do
  [ -f "$_tfile" ] || continue
  _tmpfs_seen=$((_tmpfs_seen+1))
  grep -qF 'KODI_RUNTIME_CONF:=/run/kodi-tmpfs-log.env' "$_tfile" 2>/dev/null \
    || _tmpfs_bad="$_tmpfs_bad $(basename "$_tfile"):非统一路径"
  grep -qF 'KODI_RUNTIME_CONF:=/run/libreelec/kodi.conf' "$_tfile" 2>/dev/null \
    && _tmpfs_bad="$_tmpfs_bad $(basename "$_tfile"):仍指向kodi.conf"
done
if [ "$_tmpfs_seen" -eq 0 ]; then
  info "kodi-tmpfs-log R157 路径" "本镜像未打包 kodi-tmpfs-log（beta66 构建回执已记录，跳过）"
elif [ -z "$_tmpfs_bad" ]; then
  pass "kodi-tmpfs-log R157 路径" "up/down 默认运行配置统一为 /run/kodi-tmpfs-log.env"
else
  warn "kodi-tmpfs-log R157 路径" "异常:${_tmpfs_bad}（会覆盖/误删 kodi-config 的 kodi.conf）"
fi

# R158：首次刷机向导 SSH/SMB 单选按钮字体/白色/垂直居中
_CES_ADDON20G="${ROOT}/usr/share/kodi/addons/service.coreelec.settings"
_WIZ20G=""
for _wfp in \
  "$_CES_ADDON20G/resources/skins/Default/1080i/service-CoreELEC-Settings-wizard.xml" \
  "$_CES_ADDON20G/resources/skins/skin.estuary/xml/service-CoreELEC-Settings-wizard.xml" \
  "$_CES_ADDON20G/skins/Default/1080i/service-CoreELEC-Settings-wizard.xml"; do
  if [ -f "$_wfp" ]; then _WIZ20G="$_wfp"; break; fi
done
if [ -z "$_WIZ20G" ] && [ -d "$_CES_ADDON20G" ] && has find; then
  _WIZ20G="$(find "$_CES_ADDON20G" -name 'service-CoreELEC-Settings-wizard.xml' 2>/dev/null | head -n1)"
fi
if [ -n "$_WIZ20G" ]; then
  _wiz_bad=""
  for _wid in 1406 1407; do
    _wblk="$(awk -v id="$_wid" 'index($0,"id=\"" id "\""){f=1} f{print} f&&/<\/control>/{exit}' "$_WIZ20G" 2>/dev/null)"
    printf '%s\n' "$_wblk" | grep -qF '<font>font13_title</font>' || _wiz_bad="$_wiz_bad ${_wid}:font"
    printf '%s\n' "$_wblk" | grep -qF '<textcolor>white</textcolor>' || _wiz_bad="$_wiz_bad ${_wid}:color"
    printf '%s\n' "$_wblk" | grep -qF '<aligny>center</aligny>' || _wiz_bad="$_wiz_bad ${_wid}:aligny"
  done
  if [ -z "$_wiz_bad" ]; then
    pass "向导 R158 SSH/SMB 对齐" "wizard 1406/1407 均含 font13_title / white / aligny=center（文字不再偏上）"
  else
    warn "向导 R158 SSH/SMB 对齐" "异常:${_wiz_bad}（首次刷机向导 SSH/SMB 文字可能仍偏上）"
  fi
else
  info "向导 R158 SSH/SMB 对齐" "未找到 service-CoreELEC-Settings-wizard.xml（插件未安装/mock，跳过）"
fi

# R159：CoreELEC-settings DBus Agent reply 形参（反汇编已安装 pyc 只读核验）
_BLUEZ_PYC20G=""; _OBEX_PYC20G=""
if [ -d "$_CES_ADDON20G" ] && has find; then
  _BLUEZ_PYC20G="$(find "$_CES_ADDON20G" -name 'dbus_bluez*.pyc' 2>/dev/null | head -n1)"
  _OBEX_PYC20G="$(find "$_CES_ADDON20G" -name 'dbus_obex*.pyc' 2>/dev/null | head -n1)"
fi
if [ -n "$_BLUEZ_PYC20G" ] && [ -n "$_OBEX_PYC20G" ]; then
  if has python3; then
    _rep_res20g="$(python3 - "$_BLUEZ_PYC20G" "$_OBEX_PYC20G" 2>/dev/null <<'PY'
import marshal
import sys
import types


def walk(co, out):
    name = getattr(co, "co_name", "")
    if name in ("RequestPasskey", "AuthorizePush"):
        out[name] = getattr(co, "co_argcount", -1)
    for c in getattr(co, "co_consts", ()):
        if isinstance(c, types.CodeType):
            walk(c, out)


out = {}
for path in sys.argv[1:]:
    try:
        data = open(path, "rb").read()
        co = None
        for off in (16, 12):
            try:
                co = marshal.loads(data[off:])
                break
            except Exception:
                pass
        if co is not None:
            walk(co, out)
    except Exception:
        pass
print("bluez=%s obex=%s" % (out.get("RequestPasskey", "missing"), out.get("AuthorizePush", "missing")))
PY
)"
    case "$_rep_res20g" in
      'bluez=3 obex=3') pass "CoreELEC-settings R159 reply 形参" "pyc 反汇编确认 RequestPasskey/AuthorizePush 均含 self+目标+reply 三参数" ;;
      *) warn "CoreELEC-settings R159 reply 形参" "pyc 反汇编=${_rep_res20g:-失败}（期望 bluez=3 obex=3；R159 补丁可能未生效）" ;;
    esac
  else
    info "CoreELEC-settings R159 reply 形参" "找到 pyc 但无 python3，跳过反汇编核验"
  fi
else
  _R159P20G="${ROOT}/usr/lib/coreelec/patch-r159-upstream-audit.py"
  if [ -f "$_R159P20G" ]; then
    info "CoreELEC-settings R159 reply 形参" "已安装 R159 构建补丁脚本，但未找到 dbus pyc，跳过运行态反汇编核验"
  else
    info "CoreELEC-settings R159 reply 形参" "未找到 CoreELEC-settings dbus pyc（插件未安装/mock，跳过）"
  fi
fi

# ---------- 20h. R164 beta67 死机/向导焦点/字体/ABI 门禁核验 ----------
section "20h. R164 beta67 死机/向导焦点/字体/ABI 门禁核验"
_W164_BAD=""
if [ -n "$_WIZ20G" ]; then
  for _wid in 1500 1501; do
    _wblk="$(awk -v id="$_wid" 'index($0,"id=\"" id "\""){f=1} f{print} f&&/<\/control>/{exit}' "$_WIZ20G" 2>/dev/null)"
    if ! printf '%s\n' "$_wblk" | grep -qF '<visible>true</visible>'; then
      _W164_BAD="$_W164_BAD ${_wid}:no-visible-true"
    fi
    if printf '%s\n' "$_wblk" | grep -qF "Control.GetLabel($_wid)"; then
      _W164_BAD="$_W164_BAD ${_wid}:dynamic-visible"
    fi
  done
  if [ -z "$_W164_BAD" ]; then
    pass "向导 R164 焦点" "button 1500/1501 仅保留静态 visible=true，无 GetLabel 竞态"
  else
    fail "向导 R164 焦点" "异常:${_W164_BAD}（onInit setFocus 时可能被判不可见，向导无焦点）"
  fi
else
  info "向导 R164 焦点" "未找到 service-CoreELEC-Settings-wizard.xml（插件未安装/mock，跳过）"
fi

_KBIN20H="${ROOT}/usr/lib/kodi/kodi.bin"
_KVER20H="${ROOT}/usr/lib/kodi/verify-kodi-bin.py"
if [ -f "$_KBIN20H" ] && [ -f "$_KVER20H" ] && has python3; then
  _abi20h="$(python3 "$_KVER20H" "$_KBIN20H" 2>&1)"
  _abirc20h=$?
  _abiline20h="$(printf '%s\n' "$_abi20h" | tail -n1)"
  if [ "$_abirc20h" -eq 0 ]; then
    pass "Kodi ABI 门禁" "$_abiline20h"
  else
    fail "Kodi ABI 门禁" "$_abiline20h（PersistSettings 与析构错折叠/无返回会导致按键即崩）"
  fi
elif [ -f "$_KBIN20H" ]; then
  info "Kodi ABI 门禁" "未安装 verify-kodi-bin.py 或缺少 python3（旧镜像，跳过）"
else
  info "Kodi ABI 门禁" "未找到 kodi.bin（mock/未构建，跳过）"
fi

_KSH20H="${ROOT}/usr/lib/kodi/kodi.sh"
if [ -f "$_KSH20H" ]; then
  if grep -q 'run_limited()' "$_KSH20H" 2>/dev/null \
     && grep -q 'sleep "$_rl_limit"' "$_KSH20H" 2>/dev/null \
     && grep -q 'kill -KILL "$_rl_pid"' "$_KSH20H" 2>/dev/null; then
    pass "kodi.sh R164 gdb 看门狗" "gdb 回溯带 TERM+2s+KILL 超时，不再卡死阻塞 kodi.service 重启"
  else
    warn "kodi.sh R164 gdb 看门狗" "未发现 run_limited 超时保护（gdb thread apply all bt 可能卡死）"
  fi
  if grep -q 'kodi-dispcap-pending' "$_KSH20H" 2>/dev/null \
     && grep -q 'kill -TERM' "$_KSH20H" 2>/dev/null; then
    pass "kodi.sh R164 字体自愈" "EDID 恢复后自动重启 Kodi 重载字体/分辨率"
  else
    warn "kodi.sh R164 字体自愈" "未发现 disp_cap 恢复监听（冷启动 0 TTF 不会自愈）"
  fi
else
  info "kodi.sh R164" "未找到 kodi.sh（mock，跳过）"
fi

_DIS20H="${ROOT}/usr/lib/kodi/aml-wait-for-dispcap.sh"
if [ -f "$_DIS20H" ]; then
  if grep -q 'PENDING_MARKER' "$_DIS20H" 2>/dev/null && grep -q 'TIMEOUT=90' "$_DIS20H" 2>/dev/null; then
    if grep -q 'FALLBACK_MARK' "$_DIS20H" 2>/dev/null && grep -q 'FALLBACK_CAP' "$_DIS20H" 2>/dev/null; then
      pass "disp_cap 兜底 R214" "等待 90s，无 EDID 超时写 userdata/disp_cap 兜底（1080p60hz）并标记，EDID 恢复后自动清除重启"
    else
      warn "disp_cap 兜底 R214" "仅有 pending 标记，未见 userdata/disp_cap 兜底（无 EDID 仍会 0 TTF/0Hz）"
    fi
  else
    warn "disp_cap 兜底 R164" "未发现 pending 标记/90s 超时（冷启动无字风险）"
  fi
else
  info "disp_cap 兜底 R164" "未找到 aml-wait-for-dispcap.sh（跳过）"
fi

_BTS20H="${ROOT}/usr/lib/systemd/system/boot-trace.service"
_BTSH20H="${ROOT}/usr/lib/libreelec/boot-trace.sh"
if [ -f "$_BTS20H" ]; then
  if grep -qF 'Conflicts=shutdown.target' "$_BTS20H" 2>/dev/null \
     && grep -qF 'Before=shutdown.target' "$_BTS20H" 2>/dev/null; then
    pass "boot-trace 关机约束 R164" "Conflicts/Before=shutdown.target 已接入，关机可停止取证"
  else
    warn "boot-trace 关机约束 R164" "缺 shutdown 约束（可能拖住关机/FAT dirty）"
  fi
fi
if [ -f "$_BTSH20H" ]; then
  if grep -q 'MAX_TRACE_SECONDS=180' "$_BTSH20H" 2>/dev/null \
     && grep -q 'TRACE TIMEOUT' "$_BTSH20H" 2>/dev/null; then
    pass "boot-trace 有界取证 R164" "最长 180s 自动收尾，不再无限 remount,rw+sync"
  else
    warn "boot-trace 有界取证 R164" "缺 MAX_TRACE_SECONDS/TRACE TIMEOUT（Kodi 异常时可能无限写 /flash）"
  fi
fi

_DCAP20H="${ROOT}/sys/class/amhdmitx/amhdmitx0/disp_cap"
_EDID20H="unknown"
if [ -r "$_DCAP20H" ]; then
  if grep -q '[^[:space:]]' "$_DCAP20H" 2>/dev/null; then
    _EDID20H="ok"
    _dcnt20h="$(wc -l < "$_DCAP20H" 2>/dev/null | tr -d ' ')"
    pass "HDMI EDID(disp_cap)" "非空（${_dcnt20h:-?} 行模式）"
  else
    _EDID20H="empty"
    warn "HDMI EDID(disp_cap)" "为空（TV 未开/冷启动无 EDID；Kodi 可能 0 字体，R164 会在 EDID 恢复后自动重启）"
  fi
else
  info "HDMI EDID(disp_cap)" "未找到 disp_cap（mock/非 Amlogic 环境，跳过）"
fi

_FONT20H="${ROOT}/usr/share/kodi/addons/skin.bluray/fonts/fzltdhk.ttf"
if [ -r "$_FONT20H" ]; then
  _fsz20h="$(wc -c < "$_FONT20H" 2>/dev/null | tr -d ' ')"
  if [ -n "$_fsz20h" ] && [ "$_fsz20h" -gt 1000000 ] 2>/dev/null; then
    pass "皮肤字体资源" "skin.bluray/fonts/fzltdhk.ttf 可读（${_fsz20h} 字节）"
  else
    warn "皮肤字体资源" "skin.bluray/fonts/fzltdhk.ttf 异常（大小=${_fsz20h:-未知} 字节，可能截断/损坏）"
  fi
elif [ -d "${ROOT}/usr/share/kodi/addons/skin.bluray" ]; then
  fail "皮肤字体资源" "skin.bluray/fonts/fzltdhk.ttf 缺失（Kodi 将回退 arial，界面可能无字）"
else
  info "皮肤字体资源" "未安装 skin.bluray（mock/跳过）"
fi
_FONT_ARIAL20H="${ROOT}/usr/share/kodi/media/Fonts/arial.ttf"
if [ -r "$_FONT_ARIAL20H" ]; then
  pass "Kodi 内置字体" "media/Fonts/arial.ttf 可读"
elif [ -d "${ROOT}/usr/share/kodi/media/Fonts" ]; then
  warn "Kodi 内置字体" "media/Fonts/arial.ttf 缺失（font23_narrow/font32 回退会失败；不影响主字体加载，建议构建机核查）"
else
  info "Kodi 内置字体" "未找到 media/Fonts（mock/跳过）"
fi
_KLOG20H="${ROOT}/storage/.kodi/temp/kodi.log"
_KLOG_STALE=0
if [ -r "$_KLOG20H" ]; then
  _KLOG_VER="$(grep -m1 'Running on ' "$_KLOG20H" 2>/dev/null | sed -n 's/.*): \([^ ()]*\) (21\..*/\1/p')"
  if [ -n "$FW_VERSION" ] && [ -n "$_KLOG_VER" ] && [ "$_KLOG_VER" != "$FW_VERSION" ]; then
    _KLOG_STALE=1
    info "Kodi 日志版本" "kodi.log 是升级前旧日志（${_KLOG_VER} ≠ 当前 ${FW_VERSION}）；本次启动尚未生成新日志（Kodi 可能正在等待 EDID 兜底），跳过旧日志判定"
  fi
fi
if [ -r "$_KLOG20H" ] && [ "$_KLOG_STALE" -eq 1 ]; then
  info "Kodi 运行日志核验" "旧版本 kodi.log 已跳过；Kodi 启动生成新日志后复测"
elif [ -r "$_KLOG20H" ]; then
  _ttf20h="$(grep -E 'Loaded [0-9]+ TTF font file' "$_KLOG20H" 2>/dev/null | tail -n1 | sed 's/.*: //' | cut -c1-140)"
  case "$_ttf20h" in
    *"Loaded 0 TTF"*)
      if [ "$_EDID20H" = "empty" ]; then
        warn "Kodi 字体加载" "kodi.log: ${_ttf20h}（无 EDID 状态下字体加载失败；R214 应已写 userdata/disp_cap 兜底，请核对 /storage/.kodi/userdata/disp_cap 与 aml-wait-for-dispcap.sh）"
      else
        fail "Kodi 字体加载" "kodi.log: ${_ttf20h}（0 字体→界面无字）"
      fi ;;
    *"Loaded "[1-9]*" TTF"*)
      pass "Kodi 字体加载" "$_ttf20h" ;;
    *)
      info "Kodi 字体加载" "kodi.log 暂无 Loaded N TTF 行（可能尚在启动/未启动）" ;;
  esac
  if grep -q 'ProbeResolutions failed' "$_KLOG20H" 2>/dev/null; then
    if [ "$_EDID20H" = "empty" ]; then
      warn "Kodi 分辨率探测" "disp_cap 为空时出现 ProbeResolutions failed（TV 未开/无 EDID；R214 userdata/disp_cap 兜底未生效或升级前旧日志）"
    else
      fail "Kodi 分辨率探测" "kodi.log 出现 ProbeResolutions failed（disp_cap/EDID 未就绪）"
    fi
  else
    pass "Kodi 分辨率探测" "未见 ProbeResolutions failed"
  fi
  if grep -q 'No id specified or id already in use for custom window in customEmby.xml' "$_KLOG20H" 2>/dev/null; then
    fail "Emby 对话框皮肤" "kodi.log 仍报 customEmby.xml 自定义窗口冲突（需 R172 Kodi 补丁跳过同名 C++ 窗口重复注册）"
  else
    pass "Emby 对话框皮肤" "kodi.log 未见 customEmby.xml 自定义窗口冲突"
  fi
  _focus20h="$(grep -E "has been asked to focus, but it can't" "$_KLOG20H" 2>/dev/null | tail -n1 | cut -c1-160)"
  if [ -n "$_focus20h" ]; then
    fail "Kodi 向导焦点" "kodi.log 仍有焦点失败: ${_focus20h}"
  else
    pass "Kodi 向导焦点" "kodi.log 未见 focus failed"
  fi
else
  info "Kodi 运行日志核验" "kodi.log 不存在（mock/未启动，跳过）"
fi
if [ -z "$SYSROOT" ] && has pgrep; then
  _gdb20h="$(pgrep -f 'gdb .*kodi\.bin' 2>/dev/null | head -n1)"
  if [ -n "$_gdb20h" ]; then
    fail "gdb 回溯进程" "发现 gdb PID=${_gdb20h} 常驻（thread apply all bt 卡死会阻塞重启；R164 已加超时）"
  else
    pass "gdb 回溯进程" "无卡死 gdb 进程"
  fi
fi

# ---------- 20i. beta82 六项真机验收只读证据 (v5.4/R227) ----------
section "20i. beta82 六项真机验收只读证据 (只读；UI/DV/音频需人工确认)"

# [v5.4] beta82 六项验收证据汇总：纯读取安装树/皮肤/配置/kodi.log/dmesg，
# 不点击界面、不播放、不改任何文件；人工操作后的日志留证由本段统一判定。
_ver_ge_a82() {
  awk -v a="$1" -v b="$2" 'BEGIN {
    na=split(a,A,"."); nb=split(b,B,"."); n=(na>nb?na:nb);
    for(i=1;i<=n;i++){x=A[i]+0; y=B[i]+0; if(x>y) exit 0; if(x<y) exit 1}
    exit 0
  }' 2>/dev/null
}
_cnt_a82() {
  _ca82_n="$(grep -cE "$1" "$2" 2>/dev/null)"
  case "$_ca82_n" in ''|*[!0-9]*) _ca82_n=0 ;; esac
  printf '%s' "$_ca82_n"
}

# [v6.4/R248] decoder timeout 有效计数：忽略停播/关闭窗口 2 秒内的 decoder flush 超时误报
_cnt_timeout_effective() {
  [ -r "$1" ] || { printf '0'; return; }
  awk '
  function t2s(t, a) { split(t, a, ":"); return (a[1] * 3600 + a[2] * 60 + a[3]) }
  {
    ts = $2
    line = $0
    if (index(line, "CVideoPlayer::CloseFile") > 0) last_close = ts
    if ((index(line, "CAMLCodec::GetPicture") > 0 && index(line, "decoder timeout") > 0) ||
        index(line, "decoder timeout - elf:") > 0) {
      if (!(last_close != "" && ts != "" && t2s(ts) - t2s(last_close) <= 2.0)) cnt++
    }
  }
  END { print cnt + 0 }' "$1" 2>/dev/null
}

# 验收 1：全新刷机/旧插件残留与安装树
_a82_old=""
for _a82_id in plugin.video.emby plugin.video.emby.vfs vfs.stream.fast script.dune-settings script.dune-features; do
  [ -d "${ROOT}/usr/share/kodi/addons/${_a82_id}" ] && _a82_old="${_a82_old} sys:${_a82_id}"
  [ -d "${ROOT}/storage/.kodi/addons/${_a82_id}" ] && _a82_old="${_a82_old} user:${_a82_id}"
done
if [ -n "$_a82_old" ]; then
  fail "验收1 旧插件残留" "仍发现:${_a82_old}（全新刷机应为空；符号链接/用户自装请人工核对）"
else
  pass "验收1 旧插件残留" "系统/用户 addons 均无旧 ID（plugin.video.emby/emby.vfs/vfs.stream.fast/script.dune-settings/script.dune-features）"
fi
for _a82_cs in legacy-addons-stale-cleanup filteredmovies-stale-cleanup; do
  if [ -x "${ROOT}/usr/lib/coreelec/${_a82_cs}" ]; then
    pass "验收1 清理脚本" "${_a82_cs} 已安装且可执行"
  else
    warn "验收1 清理脚本" "${_a82_cs} 缺失或不可执行（非 beta82 完整镜像/旧包）"
  fi
done
_a82_fm="${ROOT}/usr/share/kodi/addons/plugin.video.filteredmovies"
if [ -d "$_a82_fm" ]; then
  _a82_fmver=""
  # [v5.5/R228] addon.xml 的 <addon id=... 与 version=... 常分两行，单行 sed 解析
  # 会返回空导致验收1 误报“未知”；合并换行后再匹配，兼容单行/多行两种写法。
  [ -r "$_a82_fm/addon.xml" ] && _a82_fmver="$(tr '\n' ' ' < "$_a82_fm/addon.xml" 2>/dev/null | sed -n 's/.*<addon[^>]*version="\([^"]*\)".*/\1/p' | head -n1)"
  if [ -n "$_a82_fmver" ] && _ver_ge_a82 "$_a82_fmver" "1.6.7"; then
    pass "验收1 FilteredMovies 版本" "系统预装 ${_a82_fmver}（>=1.6.7）"
  else
    warn "验收1 FilteredMovies 版本" "系统预装 ${_a82_fmver:-未知}（期望 1.6.7+）"
  fi
else
  info "验收1 FilteredMovies 版本" "未发现系统预装目录（mock/不完整根，跳过）"
fi
if [ -d "${ROOT}/storage/.kodi/addons/plugin.video.filteredmovies" ]; then
  warn "验收1 FilteredMovies 用户副本" "存在用户目录副本（全新刷机应为空；旧残留见 filteredmovies-stale-cleanup.log）"
else
  pass "验收1 FilteredMovies 用户副本" "无用户目录副本（仅系统预装版）"
fi
# 清理日志为可选：全新机无旧残留时本来不产生日志，不判 FAIL
_a82_lc_n=0
for _a82_lc in legacy-addons-cleanup.log filteredmovies-stale-cleanup.log; do
  [ -r "${ROOT}/storage/.kodi/temp/${_a82_lc}" ] || continue
  _a82_lc_n=$((_a82_lc_n+1))
  info "验收1 清理日志" "${_a82_lc} 存在（可随日志包核验 removed/keep/skip）"
done
[ "$_a82_lc_n" -eq 0 ] && info "验收1 清理日志" "无清理日志（全新刷机无旧残留时正常）"

_a82_klog="${ROOT}/storage/.kodi/temp/kodi.log"
_a82_kold="${ROOT}/storage/.kodi/temp/kodi.old.log"
_a82_dup=0
for _a82_lf in "$_a82_klog" "$_a82_kold"; do
  [ -r "$_a82_lf" ] || continue
  _a82_dup=$((_a82_dup + $(_cnt_a82 'already present with higher version|will be ignored|CAddonMgr::FindAddons.*(duplicate|deprecated)' "$_a82_lf")))
done
if [ -r "$_a82_klog" ] || [ -r "$_a82_kold" ]; then
  if [ "$_a82_dup" -gt 0 ]; then
    fail "验收1 插件并存 warning" "kodi/kodi.old 命中多版本并存 warning ${_a82_dup} 行（旧用户副本未清理）"
  else
    pass "验收1 插件并存 warning" "kodi/kodi.old 无 already present with higher version / will be ignored 多版本 warning"
  fi
else
  info "验收1 插件并存 warning" "未发现 kodi.log/kodi.old.log（尚未启动过 Kodi 或 mock）"
fi

# 验收 2：首次点击插件不退回主页（R223 静态修复 + 运行态日志）
_a82_ab="${ROOT}/usr/share/kodi/addons/skin.bluray/1080p/AddonBrowser.xml"
if [ -f "$_a82_ab" ]; then
  _a82_ab_bad=""
  xml_clean "$_a82_ab" | grep -qF 'ActivateWindow(Home)' && _a82_ab_bad="$_a82_ab_bad ActivateWindow(Home)"
  xml_clean "$_a82_ab" | grep -qF 'bluray.routed.home' && _a82_ab_bad="$_a82_ab_bad bluray.routed.home"
  grep -qF '<onload' "$_a82_ab" && _a82_ab_bad="$_a82_ab_bad onload"
  if [ -z "$_a82_ab_bad" ]; then
    pass "验收2 首次点击插件" "AddonBrowser.xml 无 onload/ActivateWindow(Home)/bluray.routed.home（R223 修复在位）"
  else
    fail "验收2 首次点击插件" "AddonBrowser.xml 仍有:${_a82_ab_bad}（首次点击可能退回主页）"
  fi
else
  info "验收2 首次点击插件" "未发现 skin.bluray/1080p/AddonBrowser.xml（mock/皮肤未安装，跳过）"
fi
if [ -n "${_skrc20g:-}" ] && [ "$_skrc20g" -ge 167 ] 2>/dev/null; then
  pass "验收2 皮肤版本" "skin.bluray rc${_skrc20g}（>=rc167，含 R223 修复）"
else
  warn "验收2 皮肤版本" "skin.bluray rc${_skrc20g:-未知}（需 rc167+；旧皮肤仍可能首次退回主页）"
fi
_a82_skin_cfg="${ROOT}/storage/.kodi/userdata/addon_data/skin.bluray/settings.xml"
if [ -r "$_a82_skin_cfg" ] && grep -qF 'bluray.routed.home' "$_a82_skin_cfg" 2>/dev/null; then
  info "验收2 首次点击标记" "皮肤配置含历史 bluray.routed.home 标记（rc167+ 已不读取；全新刷机应无）"
elif [ -r "$_a82_skin_cfg" ]; then
  pass "验收2 首次点击标记" "皮肤配置无 bluray.routed.home 标记"
fi
if [ -r "$_a82_klog" ]; then
  if _cnt_a82 'ActivateWindow\(AddonBrowser\)|AddonBrowser' "$_a82_klog" | grep -qE '^[1-9]'; then
    pass "验收2 插件窗口日志" "kodi.log 已有 AddonBrowser 相关记录（仍需人工确认首次点击后停留在插件界面）"
  else
    info "验收2 插件窗口日志" "kodi.log 暂无 AddonBrowser 记录（先实际首次点击一次插件管理后再跑脚本）"
  fi
fi

# 验收 3/4：Emby ISO/MKV 单层缓存与播放稳定性日志证据
if [ -r "$_a82_klog" ] || [ -r "$_a82_kold" ]; then
  _a82_oldcache=0; _a82_iso=0; _a82_fast=0; _a82_play=0; _a82_timeout=0
  _a82_cfile=0; _a82_double=0
  # [v5.7/R230] 仅匹配真实解码超时；OpenDecoder 的 "decoder timeout: 5s" 是正常配置日志。
  # [v6.3/R238] 只统计当前 kodi.log；kodi.old 仅当头部固件版本与当前版本一致时纳入，
  # 避免刷入 beta93 后仍在 kodi.old 命中 beta92 旧镜像的历史 timeout 导致误报。
  _a82_timeout=$(_cnt_timeout_effective "$_a82_klog")
  if [ -r "$_a82_kold" ] && [ -n "$FW_VERSION" ] && head -n 20 "$_a82_kold" 2>/dev/null | grep -qF "): ${FW_VERSION} ("; then
    _a82_timeout=$((_a82_timeout + $(_cnt_timeout_effective "$_a82_kold")))
  fi
  for _a82_lf in "$_a82_klog" "$_a82_kold"; do
    [ -r "$_a82_lf" ] || continue
    _a82_oldcache=$((_a82_oldcache + $(_cnt_a82 'CBluray[A-Za-z]*IsoCache|enable Bluray ISO cache' "$_a82_lf")))
    _a82_iso=$((_a82_iso + $(_cnt_a82 'ISO direct stream mode without separate ISO cache|ISO direct-range mode active' "$_a82_lf")))
    _a82_fast=$((_a82_fast + $(_cnt_a82 'FastVFS eligible URL bypasses Kodi CFileCache|FastVFS: opened|FastVFS: Media type from URL ext=' "$_a82_lf")))
    _a82_play=$((_a82_play + $(_cnt_a82 'EmbyService: resolved playback for' "$_a82_lf")))
    _a82_cfile=$((_a82_cfile + $(_cnt_a82 'CFileCache::Open' "$_a82_lf")))
    _a82_double=$((_a82_double + $(_cnt_a82 'using double memory cache' "$_a82_lf")))
  done
  if [ "$_a82_oldcache" -gt 0 ]; then
    fail "验收3 单层缓存" "kodi/kodi.old 命中旧 ISO 页缓存标记 ${_a82_oldcache} 行（beta82 已物理删除该缓存，可能是旧镜像）"
  else
    pass "验收3 单层缓存" "kodi/kodi.old 无旧 ISO 页缓存日志（CBluray*IsoCache / enable Bluray ISO cache 均 0）"
  fi
  if [ "$_a82_iso" -gt 0 ]; then
    pass "验收3 ISO 直读日志" "已见 ISO 单流直读日志 ${_a82_iso} 行（ISO direct stream/direct-range）"
  else
    info "验收3 ISO 直读日志" "尚未见 ISO 直读日志（播放一次 Emby 4K UHD ISO 后再跑脚本）"
  fi
  if [ "$_a82_fast" -gt 0 ]; then
    pass "验收3 FastVFS 路由日志" "已见 FastVFS 路由/旁路日志 ${_a82_fast} 行"
  else
    info "验收3 FastVFS 路由日志" "尚未见 FastVFS 路由/旁路日志（播放一次 Emby 4K MKV/ISO 后再跑脚本）"
  fi
  if [ "$_a82_cfile" -gt 0 ] || [ "$_a82_double" -gt 0 ]; then
    warn "验收3 外层 CFileCache" "命中 CFileCache::Open ${_a82_cfile} 行 / using double memory cache ${_a82_double} 行（纯 Emby 验收应为 0；含本地媒体时人工核对来源）"
  else
    pass "验收3 外层 CFileCache" "kodi/kodi.old 无 CFileCache::Open / using double memory cache"
  fi
  if [ "$_a82_play" -gt 0 ]; then
    pass "验收4 Emby 播放记录" "已见 Emby resolved playback ${_a82_play} 行"
  else
    info "验收4 Emby 播放记录" "尚未见 Emby 播放记录（先播放 F1 ISO 样本 2–3 分钟后再跑脚本）"
  fi
  if [ "$_a82_timeout" -gt 0 ]; then
    fail "验收4 播放稳定性" "kodi/kodi.old 命中 decoder timeout ${_a82_timeout} 行（回传日志包继续定位解码/显示链路）"
  else
    pass "验收4 播放稳定性" "kodi/kodi.old 无真实 decoder timeout（已排除 OpenDecoder decoder timeout: 5s 配置行）"
  fi
else
  info "验收3/4 日志证据" "未发现 kodi.log/kodi.old.log（跳过单层缓存与播放稳定性日志核验）"
fi

# 验收 5：R219 DTB 启动降噪（六个属性对应日志 0 命中）
if [ -n "$DMESG" ]; then
  if [ -n "$SYSROOT" ] && [ -r "${ROOT}/proc/dmesg" ]; then
    _a82_noise_n="$(_cnt_a82 'aucpu|CLKID_UART_B|wakeup_sample_rate|aml-audio-card,effect|io_hiu_base|amlvecm' "${ROOT}/proc/dmesg")"
  else
    _a82_noise_n="$(printf '%s\n' "$DMESG" | grep -icE 'aucpu|CLKID_UART_B|wakeup_sample_rate|aml-audio-card,effect|io_hiu_base|amlvecm' 2>/dev/null || true)"
    case "$_a82_noise_n" in ''|*[!0-9]*) _a82_noise_n=0 ;; esac
  fi
  if [ "$_a82_noise_n" -gt 0 ]; then
    fail "验收5 R219 DTB 降噪" "dmesg 命中六类目标噪声 ${_a82_noise_n} 行（旧 DTB 未生效/属性未禁用，按表逐项 grep 复核）"
  else
    pass "验收5 R219 DTB 降噪" "dmesg 六类目标噪声 0 命中（aucpu / CLKID_UART_B / wakeup_sample_rate / aml-audio-card,effect / io_hiu_base / amlvecm）"
  fi
else
  info "验收5 R219 DTB 降噪" "dmesg 为空/不可读（mock 或权限不足，跳过）"
fi

# 验收 6：FilteredMovies 版本/残留前置已在上方验收1；补充皮肤与清理日志关联
if [ -r "$_a82_klog" ]; then
  if _cnt_a82 'plugin\.video\.filteredmovies' "$_a82_klog" | grep -qE '^[1-9]'; then
    pass "验收6 FilteredMovies 日志" "kodi.log 已出现 plugin.video.filteredmovies 记录（界面/筛选仍需人工确认）"
  else
    info "验收6 FilteredMovies 日志" "kodi.log 暂无 FilteredMovies 记录（打开筛选页/字幕选择器后再跑脚本）"
  fi
fi
info "验收人工复核项" "首次点击是否停留、花屏/DV/HDMI/音频听感、FilteredMovies 全屏筛选/字幕音轨/OSD/倍速样式需人工确认"

# ---------- 20j. R228 beta82 日志复查回归 (v5.5，只读) ----------
section "20j. R228 beta82 日志复查回归 (只读；真机需升级后复测)"

# 20j-1 FilteredMovies 多行 addon.xml 解析（v5.5 修复 R227 误报）
if [ -d "$_a82_fm" ] && [ -n "${_a82_fmver:-}" ]; then
  if _ver_ge_a82 "$_a82_fmver" "1.6.7"; then
    pass "R228 FilteredMovies XML解析" "多行 addon.xml 解析成功: ${_a82_fmver}"
  else
    fail "R228 FilteredMovies XML解析" "解析到 ${_a82_fmver}（期望 >=1.6.7）"
  fi
fi

# 20j-2 OSD 更多面板 + TinyPPI 服务属性
_osd228="${ROOT}/usr/share/kodi/addons/skin.bluray/1080p/VideoOSD.xml"
if [ -f "$_osd228" ]; then
  _osd228_bad=""
  xml_clean "$_osd228" | grep -qF 'Window(home).Property(TinyPPI.Service)' || _osd228_bad="${_osd228_bad} 缺TinyPPI.Service条件"
  xml_clean "$_osd228" | grep -qF 'Control.IsVisible(70023)' && _osd228_bad="${_osd228_bad} 旧Control.IsVisible(70023)"
  if [ -z "$_osd228_bad" ]; then
    pass "R228 OSD面板" "VideoOSD.xml 使用 TinyPPI.Service 属性且无旧 grouplist 可见性判定"
  else
    fail "R228 OSD面板" "VideoOSD.xml:${_osd228_bad}"
  fi
else
  info "R228 OSD面板" "未发现 skin.bluray/1080p/VideoOSD.xml（mock/皮肤未安装，跳过）"
fi
_ttp228="${ROOT}/usr/share/kodi/addons/script.tinyppi/resources/lib/service/monitor.py"
if [ -f "$_ttp228" ]; then
  if grep -qF 'TinyPPI.Service' "$_ttp228" 2>/dev/null; then
    pass "R228 TinyPPI服务属性" "monitor.py 启动时发布 TinyPPI.Service（旧版2.7.6缺此属性，R228补丁）"
  else
    fail "R228 TinyPPI服务属性" "monitor.py 未发布 TinyPPI.Service（旧镜像；OSD「更多」可能仍只有8行）"
  fi
else
  info "R228 TinyPPI服务属性" "未发现 script.tinyppi service/monitor.py（mock/未安装，跳过）"
fi

# 20j-3 插件信息页/设置页高度（DuneHD Enhancements 长简介、TinyPPI 设置页底部说明）
_di228="${ROOT}/usr/share/kodi/addons/skin.bluray/1080p/DialogAddonInfo.xml"
if [ -f "$_di228" ]; then
  if grep -qF '<posx>40</posx><posy>252</posy><width>956</width><height>420</height>' "$_di228" 2>/dev/null && \
     grep -qF '<posx>40</posx><posy>684</posy><width>956</width><height>120</height>' "$_di228" 2>/dev/null; then
    pass "R228 插件信息简介高度" "DialogAddonInfo 简介框 420/截图面板 120（约8行，R228 rc168）"
  else
    fail "R228 插件信息简介高度" "DialogAddonInfo 仍是旧高度390/150（rc167或更早；长简介末行可能仍被裁）"
  fi
else
  info "R228 插件信息简介高度" "未发现 skin.bluray/1080p/DialogAddonInfo.xml（mock/皮肤未安装，跳过）"
fi
_ds228="${ROOT}/usr/share/kodi/addons/skin.bluray/1080p/DialogAddonSettings.xml"
if [ -f "$_ds228" ]; then
  if grep -qF '<width>1820</width><height>960</height>' "$_ds228" 2>/dev/null && \
     grep -qF '<posx>50</posx><posy>812</posy><width>1720</width><height>128</height>' "$_ds228" 2>/dev/null; then
    pass "R228 插件设置说明布局" "DialogAddonSettings 对话框 960/底部说明 128（修复 TinyPPI 设置说明末行被裁）"
  else
    fail "R228 插件设置说明布局" "DialogAddonSettings 仍是旧高度900/说明64（rc167或更早；设置页底部说明仍可能被裁）"
  fi
else
  info "R228 插件设置说明布局" "未发现 skin.bluray/1080p/DialogAddonSettings.xml（mock/皮肤未安装，跳过）"
fi

# 20j-4 日志回归（只看本次 kodi.log；升级前 kodi.old.log 保留历史错误不误报）
if [ -r "$_a82_klog" ]; then
  _r228_wiz="$(_cnt_a82 'installaddon called with invalid number of parameters' "$_a82_klog")"
  _r228_rpc="$(_cnt_a82 '\[script\.dune-control/memory\] rpc Player\.GetItem failed' "$_a82_klog")"
  _r228_404="$(_cnt_a82 'api/strm/play/.*Failed with code 404|Unable to get http directory.*api/strm/play' "$_a82_klog")"
  if [ "$_r228_wiz" -gt 0 ]; then
    fail "R228 向导 InstallAddon" "本次 kodi.log 命中空参 InstallAddon ${_r228_wiz} 行（旧 CoreELEC-settings，未含 R228 补丁）"
  else
    pass "R228 向导 InstallAddon" "本次 kodi.log 无 installaddon invalid number of parameters"
  fi
  if [ "$_r228_rpc" -gt 0 ]; then
    fail "R228 播放记忆RPC" "本次 kodi.log 命中 Player.GetItem Invalid params ${_r228_rpc} 行（dune-control 仍请求 movieid）"
  else
    pass "R228 播放记忆RPC" "本次 kodi.log 无 [script.dune-control/memory] Player.GetItem failed"
  fi
  if [ "$_r228_404" -gt 0 ]; then
    fail "R228 字幕扫描404" "本次 kodi.log 命中 STRM 目录 404 ${_r228_404} 行（FastVFS HTTP 片源仍触发外部字幕父目录扫描）"
  else
    pass "R228 字幕扫描404" "本次 kodi.log 无 STRM HTTP 目录 404"
  fi
else
  info "R228 日志回归" "未发现当前 kodi.log（跳过向导/RPC/字幕扫描日志核验）"
fi

# 20j-5 evrepeat：规则需含 EV_REP 位过滤；当前启动 journal 不应再有 failed RUN
_r228_rule=""
for _r228_rf in "${ROOT}/usr/lib/udev/rules.d/70-input-repeat.rules" "${ROOT}/etc/udev/rules.d/70-input-repeat.rules" "${ROOT}/lib/udev/rules.d/70-input-repeat.rules"; do
  [ -r "$_r228_rf" ] && { _r228_rule="$_r228_rf"; break; }
done
if [ -n "$_r228_rule" ]; then
  if grep -qF 'ATTRS{capabilities/ev}!="*[13579bdf]?????"' "$_r228_rule" 2>/dev/null; then
    pass "R228 evrepeat规则" "70-input-repeat.rules 含 EV_REP(capabilities/ev 第20位)过滤"
  else
    fail "R228 evrepeat规则" "70-input-repeat.rules 缺 EV_REP 位过滤（旧版；无反演设备会刷 evrepeat failed）"
  fi
else
  info "R228 evrepeat规则" "未发现 70-input-repeat.rules（mock/未安装，跳过）"
fi
if [ -z "$SYSROOT" ] && has journalctl; then
  _r228_ev="$(journalctl -b --no-pager 2>/dev/null | grep -cE "evrepeat.*failed with exit code" 2>/dev/null || true)"
  case "$_r228_ev" in ''|*[!0-9]*) _r228_ev=0 ;; esac
  if [ "$_r228_ev" -gt 0 ]; then
    fail "R228 evrepeat日志" "本次启动 journal 仍命中 evrepeat failed ${_r228_ev} 行（旧 evrepeat/规则未生效）"
  else
    pass "R228 evrepeat日志" "本次启动 journal 无 evrepeat failed RUN"
  fi
fi

# 20j-6 R229 TinyPPI 8099 Web 仪表板：默认开启 + 一次性迁移 + 启动日志
_ttp229_dir="${ROOT}/usr/share/kodi/addons/script.tinyppi"
if [ -r "${_ttp229_dir}/resources/settings.xml" ]; then
  if sed -n '/id="web_enabled"/,/<\/setting>/p' "${_ttp229_dir}/resources/settings.xml" 2>/dev/null | grep -qF '<default>true</default>'; then
    pass "R229 TinyPPI 8099默认值" "settings.xml web_enabled 默认 true（全新刷机开箱即启 8099）"
  else
    fail "R229 TinyPPI 8099默认值" "settings.xml web_enabled 默认仍为 false（上游默认关闭；8099 不监听）"
  fi
else
  info "R229 TinyPPI 8099默认值" "未发现 script.tinyppi/resources/settings.xml（mock/未安装，跳过）"
fi
if [ -r "${_ttp229_dir}/resources/lib/service/monitor.py" ]; then
  if grep -qF '_ensure_dashboard_default(addon)' "${_ttp229_dir}/resources/lib/service/monitor.py" 2>/dev/null && \
     grep -qF '.dune_web_default_v2' "${_ttp229_dir}/resources/lib/service/monitor.py" 2>/dev/null; then
    pass "R229 TinyPPI 8099迁移" "monitor.py 含 v2 一次性迁移标记（旧 profile/v1 标记均重新开启一次，v2 后用户关闭会被尊重）"
  else
    fail "R229 TinyPPI 8099迁移" "monitor.py 缺 v2 一次性迁移（8099 仍可能保持关闭，web_enabled=false 不会自动打开）"
  fi
else
  info "R229 TinyPPI 8099迁移" "未发现 script.tinyppi service/monitor.py（mock/未安装，跳过）"
fi
_ttp229_cfg="${ROOT}/storage/.kodi/userdata/addon_data/script.tinyppi/settings.xml"
_ttp229_marker="${ROOT}/storage/.kodi/userdata/addon_data/script.tinyppi/.dune_web_default_v2"
_ttp229_user_off=0
if [ -r "$_ttp229_cfg" ]; then
  _ttp229_en="$(gs_value web_enabled "$_ttp229_cfg")"
  if [ "$_ttp229_en" = "false" ]; then
    if [ -e "$_ttp229_marker" ]; then
      _ttp229_user_off=1
      info "R229 TinyPPI 8099用户配置" "web_enabled=false 且迁移标记存在（用户主动关闭，符合预期）"
    else
      fail "R229 TinyPPI 8099用户配置" "web_enabled=false 且无迁移标记（R229 迁移未执行/旧镜像，8099 不会启动）"
    fi
  else
    pass "R229 TinyPPI 8099用户配置" "web_enabled=${_ttp229_en:-<default>}（8099 应已开启）"
  fi
fi
if [ -r "$_a82_klog" ]; then
  _ttp229_start=$(_cnt_a82 'TinyPPI: KodiMonitor started' "$_a82_klog")
  _ttp229_listen=$(_cnt_a82 'script\.tinyppi --> web: dashboard listening on' "$_a82_klog")
  _ttp229_bind=$(_cnt_a82 'script\.tinyppi --> web: cannot bind port' "$_a82_klog")
  if [ "$_ttp229_bind" -gt 0 ]; then
    fail "R229 TinyPPI 8099监听" "kodi.log 命中 cannot bind port ${_ttp229_bind} 行（8099 被占用或权限错误）"
  elif [ "$_ttp229_listen" -gt 0 ]; then
    pass "R229 TinyPPI 8099监听" "kodi.log 已见 dashboard listening on（8099 服务启动）"
  elif [ "$_ttp229_start" -gt 0 ] && [ "$_ttp229_user_off" -eq 1 ]; then
    info "R229 TinyPPI 8099监听" "web_enabled=false 且迁移标记存在（用户主动关闭，8099 不监听属预期）"
  elif [ "$_ttp229_start" -gt 0 ]; then
    fail "R229 TinyPPI 8099监听" "TinyPPI 服务已启动但无 dashboard listening 行（web_enabled=false 或旧脚本）"
  else
    info "R229 TinyPPI 8099监听" "kodi.log 尚未见 TinyPPI 服务启动（开机后再跑脚本）"
  fi
fi

# ---------- 20k. R231 beta82 影片页点击与列表 UI 回归 (v5.8，只读) ----------
section "20k. R231 beta82 日志复查回归 (只读；真机需升级后复测)"
_SKD20K="${ROOT}/usr/share/kodi/addons/skin.bluray"
_R231_ICONS="DefaultFolder.png DefaultFolderBack.png DefaultHardDisk.png DefaultFile.png \
DefaultAddSource.png DefaultAddonVideo.png DefaultMovies.png DefaultVideoPlaylists.png \
DefaultTVShows.png DefaultNetwork.png DefaultVideo.png DefaultIconInfo.png DefaultGenre.png \
DefaultMovieTitle.png DefaultYear.png DefaultActor.png DefaultDirector.png DefaultStudios.png \
DefaultCountry.png DefaultTags.png DefaultVideoVersions.png DefaultPartyMode.png \
DefaultPlaylist.png DefaultMusicVideos.png DefaultSets.png DefaultDVDRom.png DefaultDVDFull.png \
DefaultBluray.png DefaultRemovableDisk.png DefaultRecentlyAddedMovies.png \
DefaultRecentlyAddedEpisodes.png DefaultInProgressShows.png DefaultCDDA.png \
DefaultAddonInfoProvider.png DefaultAddonLookAndFeel.png DefaultAddonPVRClient.png \
DefaultAddonInputstream.png DefaultAddonRepository.png DefaultAddonService.png \
DefaultAddonAudioDecoder.png DefaultAddonProgram.png"
if [ -d "$_SKD20K/media" ]; then
  _r231_miss_icon=""
  for _r231_ic in $_R231_ICONS; do
    [ -s "$_SKD20K/media/$_r231_ic" ] || _r231_miss_icon="$_r231_miss_icon $_r231_ic"
  done
  if [ -z "$_r231_miss_icon" ]; then
    pass "R231 默认图标" "skin.bluray/media 含 41 个 Default*.png（根列表/文件/播放列表/插件等不再缺图标）"
  else
    fail "R231 默认图标" "缺失:${_r231_miss_icon}（beta82 出现 missing texture，根列表无图标）"
  fi
else
  info "R231 默认图标" "未发现 skin.bluray/media（mock/未安装，跳过）"
fi
_R231_INC="$_SKD20K/1080p/Includes.xml"
if [ -f "$_R231_INC" ]; then
  _r231_bad_cond=""
  xml_has "$_R231_INC" 'Integer.IsGreater(ListItem.PercentPlayed,0)' || _r231_bad_cond="$_r231_bad_cond PercentPlayed条件"
  xml_has "$_R231_INC" 'Integer.IsGreater(ListItem.PlayCount,0)' || _r231_bad_cond="$_r231_bad_cond PlayCount条件"
  if xml_clean "$_R231_INC" | grep -qF '!String.IsEqual(ListItem.PercentPlayed,0)'; then
    _r231_bad_cond="$_r231_bad_cond PercentPlayed旧条件"
  fi
  if xml_clean "$_R231_INC" | grep -qF '!String.IsEqual(ListItem.PlayCount,0)'; then
    _r231_bad_cond="$_r231_bad_cond PlayCount旧条件"
  fi
  if [ -z "$_r231_bad_cond" ]; then
    pass "R231 观看标签" "MediaListItemContent 改为 Integer.IsGreater(...,0)，空值不再显示无数字百分比和已观看"
  else
    fail "R231 观看标签" "异常:${_r231_bad_cond}（空值仍会显示无数字百分比/已观看）"
  fi
else
  info "R231 观看标签" "未发现 skin.bluray/1080p/Includes.xml（mock/未安装，跳过）"
fi
if [ -f "$_EMBY_KODI_BIN" ]; then
  if has strings; then
    if strings "$_EMBY_KODI_BIN" 2>/dev/null | grep -qF 'CGUIWindowVideoBase::OnMessage: Action(Info) on navigation item'; then
      pass "R231 点击回退补丁" "kodi.bin 含 Action(Info) navigation item 回退日志（补丁 117 已编入）"
    else
      fail "R231 点击回退补丁" "kodi.bin 缺 R231 回退标记（旧 Kodi；根目录点击仍无反应）"
    fi
  else
    info "R231 点击回退补丁" "本环境无 strings，跳过 kodi.bin 补丁核验（构建期 smoke 已覆盖）"
  fi
else
  info "R231 点击回退补丁" "未发现 kodi.bin（mock/非标准根，跳过）"
fi
if [ -r "$_a82_klog" ]; then
  _r231_tex=$(_cnt_a82 "could not find texture 'Default" "$_a82_klog")
  if [ "$_r231_tex" -gt 0 ]; then
    fail "R231 皮肤贴图日志" "kodi.log 仍命中 ${_r231_tex} 行 Default*.png missing texture（旧皮肤/图标未生效）"
  else
    pass "R231 皮肤贴图日志" "kodi.log 无 Default*.png missing texture"
  fi
fi

# ---------- 20l. R232 beta82 日志噪声收口回归 (v5.9，只读) ----------
section "20l. R232 beta82 日志噪声收口回归 (只读；真机需升级后复测)"
if [ -r "$_a82_klog" ]; then
  _r232_enum=$(_cnt_a82 'JSONRPC: Value does not match any of the enum values|JSONRPC: Array element at index .* does not match in type properties' "$_a82_klog")
  if [ "$_r232_enum" -gt 0 ]; then
    fail "R232 JSONRPC枚举日志" "本次 kodi.log 仍有 JSONRPC enum/Array 参数不匹配 ${_r232_enum} 行（某 RPC 传入了非法字段）"
  else
    pass "R232 JSONRPC枚举日志" "本次 kodi.log 无 JSONRPC Value/Array element 不匹配 debug"
  fi
  _r232_rep=$(_cnt_a82 'CLibInputKeyboard::GetRepeat - could not get key repeat.*(Function not implemented|Inappropriate ioctl for device|Invalid argument)' "$_a82_klog")
  if [ "$_r232_rep" -gt 0 ]; then
    fail "R232 libinput重复键日志" "本次 kodi.log 仍有 ${_r232_rep} 行未支持 key repeat debug（补丁 118 未生效/旧 Kodi）"
  else
    pass "R232 libinput重复键日志" "本次 kodi.log 无 ENOSYS/ENOTTY/EINVAL 的 key repeat debug 刷屏"
  fi
fi
_r232_src_cfg="${ROOT}/usr/share/kodi/config/sources.xml"
if [ -r "$_r232_src_cfg" ]; then
  _r232_missing=""
  for _r232_tag in programs files games; do
    grep -q "<${_r232_tag}>" "$_r232_src_cfg" 2>/dev/null || _r232_missing="${_r232_missing} ${_r232_tag}"
  done
  if [ -z "$_r232_missing" ]; then
    pass "R232 默认媒体源标签" "默认 sources.xml 含 programs/files/games 空标签（首次启动不再报 malformed debug）"
  else
    fail "R232 默认媒体源标签" "默认 sources.xml 缺:${_r232_missing}（首次启动仍会报 CMediaSourceSettings tag missing）"
  fi
else
  info "R232 默认媒体源标签" "未发现 /usr/share/kodi/config/sources.xml（mock/非标准根，跳过）"
fi
_r232_user_cfg="${ROOT}/storage/.kodi/userdata/sources.xml"
if [ -r "$_r232_user_cfg" ]; then
  _r232_umiss=""
  for _r232_tag in programs files games; do
    grep -q "<${_r232_tag}>" "$_r232_user_cfg" 2>/dev/null || _r232_umiss="${_r232_umiss} ${_r232_tag}"
  done
  if [ -z "$_r232_umiss" ]; then
    pass "R232 用户媒体源标签" "userdata/sources.xml 已含 programs/files/games 标签"
  else
    info "R232 用户媒体源标签" "旧 profile 的 userdata/sources.xml 缺:${_r232_umiss}；首次退出 Kodi 通常自动补齐，仅 info 不判失败"
  fi
fi

# ---------- 20m. R235 TinyPPI 2.13.0 升级与旧版残留清理 (v6.1，只读) ----------
section "20m. R235 TinyPPI 2.13.0 升级与旧版残留清理 (只读；真机需升级后复测)"
_ttp235_dir="${ROOT}/usr/share/kodi/addons/script.tinyppi"
_ttp235_ver=""
if [ -r "${_ttp235_dir}/addon.xml" ]; then
  _ttp235_ver="$(tr '\n' ' ' < "${_ttp235_dir}/addon.xml" 2>/dev/null | sed -n 's/.*<addon[^>]*version="\([^"]*\)".*/\1/p' | head -n1)"
  if [ "$_ttp235_ver" = "2.13.0" ]; then
    pass "R235 TinyPPI 版本" "系统预装 script.tinyppi 2.13.0（NG 21.3/Kodi 21 最后兼容版）"
  else
    fail "R235 TinyPPI 版本" "系统预装 script.tinyppi ${_ttp235_ver:-未知}（期望 2.13.0；旧版 2.7.6 未替换）"
  fi
else
  info "R235 TinyPPI 版本" "未发现 script.tinyppi/addon.xml（mock/未安装，跳过）"
fi
if [ -r "${_ttp235_dir}/resources/lib/ui/mode_select.py" ]; then
  _ttp235_bad=""
  grep -qF 'amdolby_vision/parameters/dolby_vision_mode' "${_ttp235_dir}/resources/lib/ui/mode_select.py" 2>/dev/null || _ttp235_bad="${_ttp235_bad} sysfs节点"
  grep -qF 'coreelec.amlogic.dolbyvision.type' "${_ttp235_dir}/resources/lib/ui/mode_select.py" 2>/dev/null || _ttp235_bad="${_ttp235_bad} DV_TYPE设置"
  grep -qF '_MODE_BYPASS     = "5"' "${_ttp235_dir}/resources/lib/ui/mode_select.py" 2>/dev/null || _ttp235_bad="${_ttp235_bad} unshifted枚举"
  grep -qF '"sdr8":         "vs10.sdr"' "${_ttp235_dir}/resources/lib/ui/mode_select.py" 2>/dev/null || _ttp235_bad="${_ttp235_bad} sdr8动作"
  grep -qF 'Window.IsActive(fullscreenvideo)' "${_ttp235_dir}/resources/lib/ui/mode_select.py" 2>/dev/null || _ttp235_bad="${_ttp235_bad} 全屏门禁"
  if [ -z "$_ttp235_bad" ]; then
    pass "R235 TinyPPI 内核适配" "mode_select.py 保留 amdolby_vision sysfs/unshifted 枚举/DV_TYPE/sdr8 原生动作/全屏门禁"
  else
    fail "R235 TinyPPI 内核适配" "mode_select.py 缺少:${_ttp235_bad}（补丁未应用或为旧版）"
  fi
else
  info "R235 TinyPPI 内核适配" "未发现 script.tinyppi mode_select.py（mock/未安装，跳过）"
fi
if [ -r "${_ttp235_dir}/resources/lib/info/dvinfo.py" ] && [ -r "${_ttp235_dir}/resources/settings.xml" ]; then
  if grep -qF 'get_synth_status' "${_ttp235_dir}/resources/lib/info/dvinfo.py" 2>/dev/null && \
     grep -qF 'show_synth_dv_details' "${_ttp235_dir}/resources/settings.xml" 2>/dev/null; then
    pass "R235 TinyPPI 合成DV" "dvinfo.py 含 HDR10→DV 合成 RPU 读取，settings 含 show_synth_dv_details"
  else
    fail "R235 TinyPPI 合成DV" "缺少 dvinfo 合成字段或 show_synth_dv_details 设置（HDR10→DV 详情回退）"
  fi
else
  info "R235 TinyPPI 合成DV" "未发现 dvinfo.py/settings.xml（mock/未安装，跳过）"
fi
_ttp235_stale=""
for _ttp235_old in "${ROOT}"/usr/share/kodi/addons/script.tinyppi-*; do
  [ -e "$_ttp235_old" ] || [ -L "$_ttp235_old" ] || continue
  _ttp235_stale="${_ttp235_stale} 系统旧目录:${_ttp235_old##*/}"
done
_ttp235_user="${ROOT}/storage/.kodi/addons/script.tinyppi"
if [ -d "$_ttp235_user" ] && [ ! -L "$_ttp235_user" ]; then
  _ttp235_uver=""
  [ -r "${_ttp235_user}/addon.xml" ] && _ttp235_uver="$(tr '\n' ' ' < "${_ttp235_user}/addon.xml" 2>/dev/null | sed -n 's/.*<addon[^>]*version="\([^"]*\)".*/\1/p' | head -n1)"
  if [ -z "$_ttp235_uver" ] || ! _ver_ge_a82 "$_ttp235_uver" "2.13.0"; then
    _ttp235_stale="${_ttp235_stale} 用户旧副本:${_ttp235_uver:-未知}"
  fi
fi
for _ttp235_zip in "${ROOT}"/storage/.kodi/addons/packages/script.tinyppi-*.zip; do
  [ -f "$_ttp235_zip" ] || continue
  _ttp235_zver="${_ttp235_zip##*/}"; _ttp235_zver="${_ttp235_zver#script.tinyppi-}"; _ttp235_zver="${_ttp235_zver%.zip}"
  if [ -z "$_ttp235_zver" ] || ! _ver_ge_a82 "$_ttp235_zver" "2.13.0"; then
    _ttp235_stale="${_ttp235_stale} 旧包缓存:${_ttp235_zip##*/}"
  fi
done
for _ttp235_bak in "${ROOT}"/storage/.kodi/addons-backup-stale/script.tinyppi-*; do
  [ -e "$_ttp235_bak" ] || [ -L "$_ttp235_bak" ] || continue
  _ttp235_stale="${_ttp235_stale} 旧备份:${_ttp235_bak##*/}"
done
if [ -n "$_ttp235_stale" ]; then
  fail "R235 旧版残留清理" "仍存在 2.7.6 旧版残留:${_ttp235_stale}（应被 legacy-addons-stale-cleanup 物理清理）"
else
  pass "R235 旧版残留清理" "无旧版用户副本/旧包缓存/旧备份残留（legacy-addons-stale-cleanup 已按系统 2.13.0 清理）"
fi
if [ -r "${ROOT}/storage/.kodi/temp/legacy-addons-cleanup.log" ] && \
   grep -qE 'removed stale user script\.tinyppi|removed stale package cache script\.tinyppi|removed stale backup residue script\.tinyppi' "${ROOT}/storage/.kodi/temp/legacy-addons-cleanup.log" 2>/dev/null; then
  info "R235 旧版清理日志" "legacy-addons-cleanup.log 记录已移除 script.tinyppi 旧版残留"
fi

# ---------- 20n. R236 腾讯极光 4Pro 硬件树与 DuneRemote 配套 (v6.2，只读) ----------
section "20n. R236 腾讯极光 4Pro 硬件树与 DuneRemote 配套 (只读；真机需升级 beta91 后复测)"
_DT20N="${ROOT}/proc/device-tree"
if [ -d "$_DT20N" ]; then
  case "$MODEL" in
    *Tencent*|*Aurora*|*aurora*|*4pro*|*4Pro*) pass "4Pro 设备树型号" "$MODEL" ;;
    *) warn "4Pro 设备树型号" "${MODEL:-未知}（beta90+ 应使用 sc2_s905x4_tencent_aurora4pro.dtb）" ;;
  esac
  _dt20n_missing=""
  for _dtp in "/ethernet@ff3f0000" "/pcieA@f5000000" "/bt-dev" "/wifi" "/gpio_keypad" "/meson-ir" "/soc/apb4@fe000000/i2c@6c000/tca6507@45"; do
    [ -d "${_DT20N}${_dtp}" ] || _dt20n_missing="${_dt20n_missing} ${_dtp##*/}"
  done
  if [ -z "$_dt20n_missing" ]; then
    pass "4Pro 硬件节点" "千兆网卡/PCIe WiFi/BT/蓝牙按键/红外/TCA6507 灯条节点齐全"
  else
    fail "4Pro 硬件节点" "DTB 缺少:${_dt20n_missing}（可能刷入非 4Pro DTB）"
  fi
else
  info "4Pro 硬件节点" "无 /proc/device-tree（mock/非标准根，跳过）"
fi
# R236：恢复 AVAHI_DAEMON=yes，让 Kodi Zeroconf 能发布 _xbmc-jsonrpc-h._tcp / _xbmc-jsonrpc._tcp
_AV20N="${ROOT}/usr/sbin/avahi-daemon"
if [ -e "$_AV20N" ]; then
  pass "Avahi mDNS 打包" "已包含 avahi-daemon（beta91 启用 AVAHI_DAEMON=yes，供 DuneRemote 局域网自动发现）"
else
  if [ -n "$SYSROOT" ]; then
    info "Avahi mDNS 打包" "mock 根无 avahi-daemon（真实 beta91 镜像应包含）"
  else
    fail "Avahi mDNS 打包" "镜像未打包 avahi-daemon（beta90 及以前 AVAHI_DAEMON=no，DuneRemote mDNS 自动发现不可用，需升级 beta91+）"
  fi
fi
_AV_DIS20N="${ROOT}/storage/.cache/services/avahi.disabled"
if [ -e "$_AV_DIS20N" ]; then
  info "Avahi 运行配置" "存在 avahi.disabled（用户主动禁用 mDNS，DuneRemote 可手输 IP；如需自动发现请删除该标记并重启）"
elif [ -n "$SYSROOT" ]; then
  info "Avahi 运行时" "mock 模式跳过服务状态探测"
elif has systemctl; then
  _avst="$(systemctl is-active avahi-daemon 2>/dev/null | head -n1)"
  case "$_avst" in
    active) pass "Avahi 运行时" "avahi-daemon=active（mDNS 可发现）" ;;
    *)      warn "Avahi 运行时" "avahi-daemon=${_avst:-unknown}（确认 /storage/.cache/services/avahi.conf 存在且服务未被禁用）" ;;
  esac
else
  info "Avahi 运行时" "本环境无 systemctl，跳过"
fi
_KBIN20N="${ROOT}/usr/lib/kodi/kodi.bin"
if [ -f "$_KBIN20N" ]; then
  if grep -aq '_xbmc-jsonrpc-h._tcp' "$_KBIN20N" 2>/dev/null; then
    pass "Kodi Zeroconf" "kodi.bin 含 _xbmc-jsonrpc-h._tcp 发布串（Avahi/zeroconf 已编入）"
  else
    warn "Kodi Zeroconf" "kodi.bin 未见 _xbmc-jsonrpc-h._tcp（可能为 AVAHI_DAEMON=no 的旧镜像；mDNS 自动发现不生效，可手输 IP）"
  fi
else
  info "Kodi Zeroconf" "未发现 kodi.bin（mock/未安装，跳过）"
fi
# 9090 JSON-RPC TCP：默认只绑定 127.0.0.1；App WebSocket 连不上时自动回退 HTTP 轮询
_tcp20n="${ROOT}/proc/net/tcp"
if [ -r "$_tcp20n" ]; then
  _ws20n="$(awk '$2 ~ /:2382$/ {print $2}' "$_tcp20n" 2>/dev/null | head -n1)"
  case "$_ws20n" in
    00000000:2382) pass "9090 JSON-RPC TCP" "监听 0.0.0.0:9090（DuneRemote WebSocket 实时通知可用）" ;;
    0100007F:2382) info "9090 JSON-RPC TCP" "仅监听 127.0.0.1:9090（Kodi 未开启「允许其他系统远程控制」），DuneRemote 自动回退 HTTP 轮询，不影响遥控/监控" ;;
    "") info "9090 JSON-RPC TCP" "未监听（IPv6-only 或已关闭；DuneRemote 自动回退 HTTP 轮询）" ;;
    *) info "9090 JSON-RPC TCP" "监听 $_ws20n" ;;
  esac
else
  info "9090 JSON-RPC TCP" "mock 根无 /proc/net/tcp，跳过"
fi

# ---------- 20o. R238 双轨 ISO 花屏、TinyPPI 行与时间码 (v6.3，只读) ----------
section "20o. R238 双轨 ISO DTS 配对 / OSD 行距 / 秒级时间码 (只读；真机需升级 beta93 后复测)"
_R238_SKIN="${ROOT}/usr/share/kodi/addons/skin.bluray"
_R238_OSD="${_R238_SKIN}/1080p/VideoOSD.xml"
if [ -r "$_R238_OSD" ]; then
  _r238_gap="$(xml_clean "$_R238_OSD" | grep -c '<itemgap>0</itemgap>' 2>/dev/null || true)"
  _r238_time="$(xml_clean "$_R238_OSD" | grep -cF 'Player.Time(hh:mm:ss)' 2>/dev/null || true)"
  if [ "${_r238_gap:-0}" -ge 2 ] && [ "${_r238_time:-0}" -ge 1 ]; then
    pass "R238 OSD 行距与时间码" "更多/画质 grouplist 均 itemgap=0，时间码 hh:mm:ss（TinyPPI 行不再落到底板外）"
  else
    fail "R238 OSD 行距与时间码" "itemgap=${_r238_gap:-0}/2 时间码=${_r238_time:-0}（旧皮肤 rc169 会把 TinyPPI 行挤出玻璃面板）"
  fi
else
  info "R238 OSD 行距与时间码" "未发现 skin.bluray/1080p/VideoOSD.xml（mock/未安装，跳过）"
fi
_R238_KBIN="${ROOT}/usr/lib/kodi/kodi.bin"
if [ -f "$_R238_KBIN" ]; then
  if grep -aq 'dtsMissMs' "$_R238_KBIN" 2>/dev/null; then
    pass "R238 双轨 DTS 配对补丁" "kodi.bin 含 dtsMissMs/fifo 双轨配对标记（补丁 122 已编入）"
  else
    fail "R238 双轨 DTS 配对补丁" "kodi.bin 缺 dtsMissMs 标记（旧 Kodi 仍按 PTS 错位配对 BL/EL，ISO 会花屏/卡死）"
  fi
else
  info "R238 双轨 DTS 配对补丁" "未发现 kodi.bin（mock/未安装，跳过）"
fi

# ---------- 20p. R239 画质档位开机恢复与详情页搜索插件入口 (v6.3，只读) ----------
section "20p. R239 画质档位开机恢复 / 详情页搜索插件入口 (只读)"
_R239_DVI="${ROOT}/usr/share/kodi/addons/skin.bluray/1080p/DialogVideoInfo.xml"
if [ -r "$_R239_DVI" ]; then
  if grep -qF 'RunScript(plugin.video.filteredmovies, ?mode=launch_filter)' "$_R239_DVI" 2>/dev/null \
     && grep -qF 'VideoLibrary.Search' "$_R239_DVI" 2>/dev/null; then
    pass "R239 详情页搜索入口" "先关闭详情页再启动 FilteredMovies 搜索/筛选插件（禁用时回退原生搜索）"
  else
    fail "R239 详情页搜索入口" "DialogVideoInfo.xml 缺少 launch_filter 插件入口或原生回退"
  fi
else
  info "R239 详情页搜索入口" "未发现 skin.bluray/1080p/DialogVideoInfo.xml（mock/未安装，跳过）"
fi
if [ -r "${ROOT}/usr/lib/coreelec/aipq-engine.sh" ] || [ -r "${ROOT}/usr/lib/coreelec/vxp-engine.sh" ]; then
  _r239_restore_ok=1
  for _r239_f in "${ROOT}/usr/lib/coreelec/aipq-engine.sh" "${ROOT}/usr/lib/coreelec/vxp-engine.sh"; do
    if [ -r "$_r239_f" ] && ! grep -qF 'restore_saved' "$_r239_f" 2>/dev/null; then
      _r239_restore_ok=0
    fi
  done
  if [ "$_r239_restore_ok" -eq 1 ] && [ -e "${ROOT}/usr/lib/systemd/system/picture-preset-restore.service" ]; then
    pass "R239 画质档位恢复服务" "aipq/vxp --restore 与 picture-preset-restore.service 就位"
  else
    fail "R239 画质档位恢复服务" "aipq/vxp --restore 或 picture-preset-restore.service 缺失（重启后档位不恢复）"
  fi
else
  info "R239 画质档位恢复服务" "画质引擎脚本未安装（mock/未安装，跳过）"
fi

# ---------- 20q. R248 日志复查：Emby 后台探测/视频并行预取/OSD 时间对齐 (v6.4，只读) ----------
section "20q. R248 Emby 后台探测 / 视频并行预取 / OSD 时间对齐 (只读；真机需升级 beta96 后复测)"
_R248_KBIN="${ROOT}/usr/lib/kodi/kodi.bin"
if [ -f "$_R248_KBIN" ]; then
  if has strings; then
    if strings "$_R248_KBIN" 2>/dev/null | grep -qF 'CVideoThumbLoader: skip emby:// stream probe (R248)'; then
      pass "R248 Emby 后台探测补丁" "kodi.bin 含 skip emby:// stream probe 标记（补丁 126 已编入）"
    else
      fail "R248 Emby 后台探测补丁" "kodi.bin 缺 R248 跳过 emby:// 探测标记（旧 Kodi 仍会探测 emby://play/N，返回卡顿/播放抢带宽）"
    fi
  else
    info "R248 Emby 后台探测补丁" "本环境无 strings，跳过 kodi.bin 核验（构建期 smoke 已覆盖）"
  fi
else
  info "R248 Emby 后台探测补丁" "未发现 kodi.bin（mock/非标准根，跳过）"
fi
if [ -r "$_a82_klog" ]; then
  _r248_probe=$(_cnt_a82 'LoadItemLookup.*trying to extract filestream details from video file emby://play' "$_a82_klog")
  if [ "$_r248_probe" -gt 0 ]; then
    fail "R248 Emby 后台探测日志" "kodi.log 仍有 ${_r248_probe} 行 emby://play 后台流探测（补丁 126 未生效/旧 Kodi）"
  else
    pass "R248 Emby 后台探测日志" "kodi.log 无 emby://play 后台流探测（VideoThumbLoader 不再打开剧集播放流）"
  fi
  _r248_pref=$(_cnt_a82 'FastVFS: video parallel prefetch active' "$_a82_klog")
  _r248_pref_old=$(_cnt_a82 'FastVFS: parallel prefetch chunk (ok|failed)' "$_a82_klog")
  if [ "$_r248_pref" -gt 0 ] || [ "$_r248_pref_old" -gt 0 ]; then
    pass "R248 视频并行预取日志" "已见视频并行预取日志（active=${_r248_pref}/chunk=${_r248_pref_old}，补丁 127 对 MKV/MP4/TS/ISO 生效）"
  else
    info "R248 视频并行预取日志" "kodi.log 尚无视频并行预取日志（播放一次 >=64MB 的 Emby MKV/ISO 后再跑脚本）"
  fi
fi
_R248_OSD="${ROOT}/usr/share/kodi/addons/skin.bluray/1080p/VideoOSD.xml"
if [ -r "$_R248_OSD" ]; then
  _r248_osd_ok=1
  grep -qF '<posx>210</posx><posy>812</posy><width>148</width><height>32</height>' "$_R248_OSD" 2>/dev/null || _r248_osd_ok=0
  grep -qF '<posx>1562</posx><posy>812</posy><width>148</width><height>32</height>' "$_R248_OSD" 2>/dev/null || _r248_osd_ok=0
  [ "$(grep -cF '<align>center</align><aligny>center</aligny>' "$_R248_OSD" 2>/dev/null || true)" -ge 2 ] || _r248_osd_ok=0
  if [ "$_r248_osd_ok" -eq 1 ]; then
    pass "R248 OSD 时间对齐" "左右时间码与底片同 x/宽(210/148、1562/148)且居中，不再偏到蓝框外"
  else
    fail "R248 OSD 时间对齐" "VideoOSD.xml 时间码未与底片对齐/未居中（仍为旧皮肤）"
  fi
else
  info "R248 OSD 时间对齐" "未发现 skin.bluray/1080p/VideoOSD.xml（mock/未安装，跳过）"
fi

# ---------- 20r. R258 原厂固件内核/DTS 对齐 (v6.6，只读) ----------
section "20r. R258 原厂固件内核/DTS 对齐 (只读；真机需升级 beta105 后复测)"
_DT20R="${ROOT}/proc/device-tree"
if [ -d "$_DT20R" ]; then
  _dt20r_missing=""
  if [ -f "$_DT20R/rtc/compatible" ] && grep -aq 'aml_vrtc' "$_DT20R/rtc/compatible" 2>/dev/null; then
    pass "R258 VRTC 设备树" "rtc/compatible 含 amlogic, aml_vrtc（CONFIG_AMLOGIC_VRTC 可绑定 rtc0）"
  else
    _dt20r_missing="${_dt20r_missing} rtc"
  fi
  if [ -f "$_DT20R/adc_keypad/compatible" ] && grep -aq 'adc_keypad' "$_DT20R/adc_keypad/compatible" 2>/dev/null; then
    pass "R258 ADC 按键设备树" "adc_keypad 节点存在（vol-/vol+/power 实体验证键）"
  else
    _dt20r_missing="${_dt20r_missing} adc_keypad"
  fi
  if [ -f "$_DT20R/soc/apb4@fe000000/i2c@6c000/tca6507@45/ctl_gpio" ]; then
    pass "R258 TCA6507 电源门控" "tca6507@45/ctl_gpio 存在（GPIO 门控由驱动 probe 拉高）"
  else
    _dt20r_missing="${_dt20r_missing} tca6507-ctl_gpio"
  fi
  if [ -f "$_DT20R/dwc3@fde00000/maximum-speed" ] && grep -aq 'high-speed' "$_DT20R/dwc3@fde00000/maximum-speed" 2>/dev/null; then
    pass "R258 DWC3 USB2 限速" "dwc3 maximum-speed=high-speed 且驱动声明 host-only"
  else
    _dt20r_missing="${_dt20r_missing} dwc3-maximum-speed"
  fi
  if [ -z "$_dt20r_missing" ]; then
    pass "R258 原厂固件 DTB 节点" "VRTC / ADC keypad / TCA6507 ctl_gpio / DWC3 high-speed 均已随镜像生效"
  elif [ -n "$SYSROOT" ]; then
    info "R258 原厂固件 DTB 节点" "mock 根缺少:${_dt20r_missing}（真机应包含）"
  else
    fail "R258 原厂固件 DTB 节点" "DTB 缺少:${_dt20r_missing}（旧 DTB 未生效，检查 beta105 镜像）"
  fi
else
  info "R258 原厂固件 DTB 节点" "无 /proc/device-tree（mock/非标准根，跳过）"
fi
_RTC20R="${ROOT}/sys/class/rtc/rtc0"
if [ -r "${_RTC20R}/name" ]; then
  _rtc20r_name="$(cat "${_RTC20R}/name" 2>/dev/null | tr -d '\r\n')"
  case "$_rtc20r_name" in
    aml_vrtc) pass "R258 VRTC rtc0" "rtc0 已注册（name=${_rtc20r_name}，hctosys/关机保存/闹钟唤醒可用）" ;;
    *) warn "R258 VRTC rtc0" "rtc0 存在但 name=${_rtc20r_name:-未知}（预期 aml_vrtc）" ;;
  esac
elif [ -n "$SYSROOT" ]; then
  info "R258 VRTC rtc0" "mock 根未提供 sys/class/rtc/rtc0（运行时项跳过）"
else
  fail "R258 VRTC rtc0" "无 /sys/class/rtc/rtc0（VRTC 节点或 aml_vrtc 驱动未生效，返回旧行为）"
fi
_R258_INPUT="${ROOT}/proc/bus/input/devices"
if [ -r "$_R258_INPUT" ]; then
  if grep -q 'Name="adc_keypad"' "$_R258_INPUT" 2>/dev/null; then
    pass "R258 ADC keypad 输入" "adc_keypad input 设备已注册（实体 vol-/vol+/power）"
  else
    warn "R258 ADC keypad 输入" "未见 Name=\"adc_keypad\"（检查 SARADC 通道/节点是否被上游改动）"
  fi
elif [ -n "$SYSROOT" ]; then
  info "R258 ADC keypad 输入" "mock 根未提供 proc/bus/input/devices（运行时项跳过）"
else
  info "R258 ADC keypad 输入" "无 /proc/bus/input/devices，无法检查 input 设备"
fi
if [ -d "${ROOT}/sys/class/leds/strip-blue" ]; then
  pass "R258 TCA6507 LED 注册" "标准 LED class strip-blue 已注册（ctl_gpio 已拉高，支持 strip-red/green/blue 亮度/触发）"
elif [ -n "$SYSROOT" ]; then
  info "R258 TCA6507 LED 注册" "mock 根未提供 sys/class/leds/strip-blue（运行时项跳过）"
else
  warn "R258 TCA6507 LED 注册" "无 strip-blue LED class（检查 leds_tca6507 模块与 I2C 0x45/ctl_gpio）"
fi

# ---------- 20s. R261 快进/快退步进、截屏 overlay-only 与启动脚本修复 (v6.7，只读) ----------
section "20s. R261 快进/快退步进与截屏/启动修复核验 (只读；真机需升级 beta106 后复测)"
_KM20S=""
for _kmf in "${ROOT}/usr/share/kodi/system/keymaps/zz-bluray-playback.xml" "${ROOT}/storage/.kodi/userdata/keymaps/zz-bluray-playback.xml"; do
  [ -r "$_kmf" ] && { _KM20S="$_kmf"; break; }
done
if [ -n "$_KM20S" ] && [ -r "$_KM20S" ]; then
  if grep -q 'PlayerControl(SmallSkipForward)' "$_KM20S" 2>/dev/null \
     && grep -q 'PlayerControl(SmallSkipBackward)' "$_KM20S" 2>/dev/null \
     && grep -q '<fastforward>PlayerControl(SmallSkipForward)</fastforward>' "$_KM20S" 2>/dev/null \
     && grep -q '<rewind>PlayerControl(SmallSkipBackward)</rewind>' "$_KM20S" 2>/dev/null; then
    pass "R261 快进/快退让步进" "遥控 forward/reverse 与键盘 f/r/fastforward/rewind 均映射 SmallSkipForward/Backward（单次 30s，不再持续倍速）"
  else
    fail "R261 快进/快退让步进" "keymap 缺少 SmallSkipForward/Backward 覆盖（旧映射仍会进入 FastForward/Rewind 倍速锁死）"
  fi
else
  if [ -n "$SYSROOT" ]; then
    info "R261 快进/快退让步进" "mock 根未提供 zz-bluray-playback.xml（运行时项跳过）"
  else
    fail "R261 快进/快退让步进" "未找到 zz-bluray-playback.xml"
  fi
fi
_OSD20S="${ROOT}/usr/share/kodi/addons/skin.bluray/1080p/VideoOSD.xml"
if [ -r "$_OSD20S" ]; then
  if grep -q 'PlayerControl(SmallSkipBackward)' "$_OSD20S" 2>/dev/null \
     && grep -q 'PlayerControl(SmallSkipForward)' "$_OSD20S" 2>/dev/null; then
    pass "R261 OSD 步进按钮" "VideoOSD 快退/快进按钮已改为 SmallSkipBackward/SmallSkipForward"
  else
    fail "R261 OSD 步进按钮" "VideoOSD 仍使用 PlayerControl(Rewind/Forward) 持续倍速"
  fi
elif [ -n "$SYSROOT" ]; then
  info "R261 OSD 步进按钮" "mock 根未提供 skin.bluray VideoOSD.xml（运行时项跳过）"
fi
_DHD_R261_KO="${ROOT}/usr/lib/kernel-overlays/base/lib/modules/4.9.269/ap6xxx-aml/dhdpci.ko"
if [ -f "$_DHD_R261_KO" ]; then
  _DHD_R261_VER="$(modinfo -F version "$_DHD_R261_KO" 2>/dev/null | head -n 1)"
  if [ -z "$_DHD_R261_VER" ]; then
    _DHD_R261_SHA="$(sha256sum "$_DHD_R261_KO" 2>/dev/null | cut -d' ' -f1)"
    [ "$_DHD_R261_SHA" = "d18b81e649bbf40547b422a510f22e303dc5328d8269449c24ea9ef83d380a67" ] && \
      _DHD_R261_VER="103.20.56.42"
  fi
  case "$_DHD_R261_VER" in
   103.20.56.42*)
      pass "R274 DHD 启动优先回退" "dhdpci.ko overlay 为 ${_DHD_R261_VER} 已知可启动预编译模块（beta105/hotfix2 真机进桌面）；101 源码模块已由 ap6xxx-aml 安装阶段剔除，不再装入镜像"
      ;;
   103.*|101.*)
      fail "R274 DHD 启动优先回退" "dhdpci.ko 为 ${_DHD_R261_VER}，不是 R274 指定的已知可启动 103.20.56.42（101 源码模块在 beta117 固件下载阶段触发自动重启）"
      ;;
    "")
      if [ -n "$SYSROOT" ]; then
        info "R261 DHD overlay 清理" "mock 根无法读取 dhdpci.ko 版本（运行时项跳过）"
      else
        fail "R261 DHD overlay 清理" "无法读取 dhdpci.ko 版本（模块损坏或 modinfo 不可用）"
      fi
      ;;
    *)
      fail "R274 DHD 启动优先回退" "dhdpci.ko 为未知版本 ${_DHD_R261_VER}（无法确认可启动性）"
      ;;
  esac
elif [ -n "$SYSROOT" ]; then
  info "R261 DHD overlay 清理" "mock 根未提供 dhdpci.ko（运行时项跳过）"
else
  fail "R261 DHD overlay 清理" "缺少 ap6xxx-aml dhdpci.ko（WiFi 驱动未安装）"
fi
if [ -r "${ROOT}/storage/.kodi/temp/kodi.log" ] && grep -q 'R261 clean overlay screenshot' "${ROOT}/storage/.kodi/temp/kodi.log" 2>/dev/null; then
  pass "R261 截屏路径" "kodi.log 已出现 R261 clean overlay screenshot（仅干净 GUI/字幕覆盖层，无视频层脏帧混入）"
else
  info "R261 截屏路径" "尚无 R261 截屏日志（升级后任意播放画面截一张即可验证）"
fi
_DVI20S="${ROOT}/usr/share/kodi/addons/skin.bluray/1080p/DialogVideoInfo.xml"
if [ -r "$_DVI20S" ]; then
  if grep -q 'id="9"' "$_DVI20S" 2>/dev/null && ! grep -qE '^[[:space:]]*<visible>[[:space:]]*ListItem\.IsResumable[[:space:]]*</visible>[[:space:]]*$' "$_DVI20S" 2>/dev/null; then
    pass "R262 续播按钮显隐" "DialogVideoInfo id=9 显隐由 C++ GetResumePoint().IsPartWay() 控制（皮肤不再用 ListItem.IsResumable 条件）"
  else
    fail "R262 续播按钮显隐" "DialogVideoInfo 仍依赖 ListItem.IsResumable 皮肤条件（插件/Emby 条目上会隐藏续播按钮）"
  fi
fi
_ESS20S="${ROOT}/usr/lib/coreelec/ess-hw-detect.sh"
if [ -r "$_ESS20S" ]; then
  _ESS_JSON="$(SYSROOT="$ROOT" sh "$_ESS20S" --json 2>/dev/null)"
  if printf '%s' "$_ESS_JSON" | grep -q '"fip_display": "not_present"' 2>/dev/null && \
     printf '%s' "$_ESS_JSON" | grep -q '"led_indicator": "present"' 2>/dev/null; then
    pass "R262 硬件探测准确性" "ess-hw-detect 识别 4Pro 无 FIP（不再被 /dev/fb1 误报）且识别 TCA6507 灯条 LED"
  elif [ -e "${ROOT}/sys/class/leds/strip-blue" ]; then
    warn "R262 硬件探测准确性" "ess-hw-detect 输出与 4Pro 实际不符（应 fip_display=not_present、led_indicator=present）"
  else
    info "R262 硬件探测准确性" "当前环境未检测到 strip-blue LED（mock/非 4Pro，跳过）"
  fi
elif [ -n "$SYSROOT" ]; then
  info "R262 硬件探测准确性" "mock 根未提供 ess-hw-detect.sh（运行时项跳过）"
fi

# ---------- 20t. R272 虚拟环绕配置与运行态只读核验 (v6.10，只读) ----------
section "20t. R272 虚拟环绕配置与运行态只读核验 (只读；真机需升级 beta116 后复测)"
_VS_SO="${ROOT}/usr/lib/alsa/libasound_module_pcm_vsurround.so"
if [ -f "$_VS_SO" ] && [ -s "$_VS_SO" ]; then
  if grep -aq 'Virtual Surround (TV stereo)' "$_VS_SO" 2>/dev/null; then
    pass "虚拟环绕插件文件" "libasound_module_pcm_vsurround.so 存在且含插件标识"
  else
    fail "虚拟环绕插件文件" "libasound_module_pcm_vsurround.so 缺少 Virtual Surround 标识（损坏或非预期文件）"
  fi
elif [ -n "$SYSROOT" ]; then
  info "虚拟环绕插件文件" "mock 根未提供 libasound_module_pcm_vsurround.so（运行时项跳过）"
else
  fail "虚拟环绕插件文件" "缺少 /usr/lib/alsa/libasound_module_pcm_vsurround.so"
fi
_VS_TPL="${ROOT}/usr/share/vsurround/vsurround-asound.conf"
if [ -f "$_VS_TPL" ]; then
  _VS_N="$(grep -c 'type vsurround' "$_VS_TPL" 2>/dev/null | head -n1)"
  if [ "$_VS_N" = "2" ] && ! grep -q 'pcm\.!iec958' "$_VS_TPL" 2>/dev/null; then
    pass "虚拟环绕覆盖模板" "vsurround-asound.conf 含 2 处 type vsurround 且未包装 pcm.iec958"
  else
    fail "虚拟环绕覆盖模板" "覆盖模板异常（type vsurround 命中=${_VS_N:-0}，pcm.iec958 不应出现）"
  fi
elif [ -n "$SYSROOT" ]; then
  info "虚拟环绕覆盖模板" "mock 根未提供 vsurround-asound.conf（运行时项跳过）"
else
  fail "虚拟环绕覆盖模板" "缺少 /usr/share/vsurround/vsurround-asound.conf"
fi
if [ -f "${ROOT}/usr/config/vsurround-asound.conf" ]; then
  fail "虚拟环绕刷入安全" "发现 /usr/config/vsurround-asound.conf（会被首次启动自动复制到 /storage/.config，导致默认启用）"
elif [ -f "${ROOT}/usr/config/vsurround.conf.sample" ]; then
  if grep -q '^enable=0' "${ROOT}/usr/config/vsurround.conf.sample" 2>/dev/null; then
    pass "虚拟环绕刷入安全" "/usr/config 仅样例配置且默认 enable=0（无自动启用覆盖模板）"
  else
    fail "虚拟环绕刷入安全" "vsurround.conf.sample 默认不是 enable=0"
  fi
elif [ -n "$SYSROOT" ]; then
  info "虚拟环绕刷入安全" "mock 根未提供 /usr/config/vsurround.conf.sample（运行时项跳过）"
else
  fail "虚拟环绕刷入安全" "缺少 /usr/config/vsurround.conf.sample"
fi
if [ -f "${ROOT}/usr/share/alsa/alsa.conf" ]; then
  if grep -q '/storage/.config/vsurround-asound.conf' "${ROOT}/usr/share/alsa/alsa.conf" 2>/dev/null; then
    pass "虚拟环绕 ALSA 接入" "alsa.conf 含可选加载 /storage/.config/vsurround-asound.conf"
  else
    fail "虚拟环绕 ALSA 接入" "alsa.conf 未包含 /storage/.config/vsurround-asound.conf 加载项"
  fi
elif [ -n "$SYSROOT" ]; then
  info "虚拟环绕 ALSA 接入" "mock 根未提供 alsa.conf（运行时项跳过）"
fi
if [ -f "${ROOT}/usr/share/alsa/cards/AML-AUGESOUND.conf" ]; then
  if grep -q 'vsurround' "${ROOT}/usr/share/alsa/cards/AML-AUGESOUND.conf" 2>/dev/null; then
    fail "虚拟环绕 stock 隔离" "AML-AUGESOUND.conf 出现 vsurround（默认音频链路被改动）"
  else
    pass "虚拟环绕 stock 隔离" "AML-AUGESOUND.conf 保持 stock（不含 vsurround）"
  fi
elif [ -n "$SYSROOT" ]; then
  info "虚拟环绕 stock 隔离" "mock 根未提供 AML-AUGESOUND.conf（运行时项跳过）"
fi
_VS_OV="${ROOT}/storage/.config/vsurround-asound.conf"
_VS_CF="${ROOT}/storage/.config/vsurround.conf"
_VS_EN=""
if [ -f "$_VS_CF" ]; then
  _VS_EN="$(awk -F= '/^[[:space:]]*enable[[:space:]]*=/{v=$2; sub(/#.*/,"",v); gsub(/[[:space:]]/,"",v); print v; exit}' "$_VS_CF" 2>/dev/null)"
fi
if [ -f "$_VS_OV" ]; then
  case "$_VS_EN" in
    1|on|true|yes)
      pass "虚拟环绕运行态" "已开启（override present, enable=$_VS_EN；播放立体声时生效）"
      ;;
    *)
      warn "虚拟环绕运行态" "override present 但 enable=${_VS_EN:-unset}；插件将旁路直通，建议 vsurround-ctl.sh off 或 on"
      ;;
  esac
else
  pass "虚拟环绕运行态" "默认未启用（override absent，stock ALSA 生效）"
fi
_VS_GS="${ROOT}/storage/.kodi/userdata/guisettings.xml"
if [ -r "$_VS_GS" ]; then
  _VS_DEV="$(gs_value audiooutput.audiodevice "$_VS_GS")"
  _VS_CH="$(gs_value audiooutput.channels "$_VS_GS")"
  _VS_DEV_OK=0
  case "$_VS_DEV" in
    ALSA:hdmi:*|ALSA:surround71:*) _VS_DEV_OK=1 ;;
  esac
  _VS_CH_OK=0
  if [ -z "$_VS_CH" ] || [ "$_VS_CH" = "1" ]; then
    _VS_CH_OK=1
    _VS_CH_LABEL="2.0"
  else
    _VS_CH_LABEL="not-2.0($_VS_CH)"
  fi
  if [ "$_VS_DEV_OK" = 1 ] && [ "$_VS_CH_OK" = 1 ]; then
    pass "虚拟环绕 Kodi 输出" "device=${_VS_DEV:-unset} channels=${_VS_CH_LABEL}（在覆盖范围）"
  elif [ "$_VS_DEV_OK" = 0 ]; then
    if [ -f "$_VS_OV" ]; then
      warn "虚拟环绕 Kodi 输出" "device=${_VS_DEV:-unset} 不在覆盖范围（需 ALSA:hdmi / ALSA:surround71）；开启不会生效"
    else
      info "虚拟环绕 Kodi 输出" "device=${_VS_DEV:-unset} 非覆盖设备（当前未启用虚拟环绕，正常）"
    fi
  else
    if [ -f "$_VS_OV" ]; then
      warn "虚拟环绕 Kodi 输出" "channels=${_VS_CH_LABEL} 非 2.0；3..8 声道 PCM 会直通不处理虚拟环绕，请设为 2.0"
    else
      info "虚拟环绕 Kodi 输出" "channels=${_VS_CH_LABEL} 非 2.0（当前未启用虚拟环绕；开启前需设为 2.0）"
    fi
  fi
elif [ -n "$SYSROOT" ]; then
  info "虚拟环绕 Kodi 输出" "mock 根未提供 guisettings.xml（运行时项跳过）"
else
  info "虚拟环绕 Kodi 输出" "尚无 guisettings.xml（Kodi 尚未首次启动，无法确认输出设备）"
fi

# ---------- 21. AI PQ 真机节点与引擎探测 ----------
section "21. AI PQ 真机节点与引擎探测"
AIPQ_CORE=0; AIPQ_DET=""; AIPQ_POLICY_VAL=""
if first_node /sys/module/amvideo/parameters/aipq_set_policy /sys/module/videopq/parameters/aipq_set_policy /sys/module/amvpp/parameters/aipq_set_policy; then
  AIPQ_CORE=$((AIPQ_CORE+1)); rnode "$_fn_rel"; AIPQ_POLICY_VAL="$_rnode_f"; AIPQ_DET="$AIPQ_DET policy=${_rnode_f:-<empty>}"
else
  AIPQ_DET="$AIPQ_DET policy=<absent>"
fi
if first_node /sys/class/video/pq_default /sys/class/amvideo/pq_default; then
  AIPQ_CORE=$((AIPQ_CORE+1)); rnode "$_fn_rel"; AIPQ_DET="$AIPQ_DET pq_default=${_rnode_f:-<empty>}"
else
  AIPQ_DET="$AIPQ_DET pq_default=<absent>"
fi
if first_node /sys/class/video/pq_data /sys/class/amvideo/pq_data; then
  AIPQ_CORE=$((AIPQ_CORE+1))
  if [ -r "$_fn_path" ]; then
    rnode "$_fn_rel"
    if [ -n "$_rnode_f" ]; then
      AIPQ_DET="$AIPQ_DET pq_data=${_rnode_f}"
    else
      AIPQ_DET="$AIPQ_DET pq_data=<write-only>"
    fi
  else
    AIPQ_DET="$AIPQ_DET pq_data=<write-only>"
  fi
else
  AIPQ_DET="$AIPQ_DET pq_data=<absent>"
fi
if first_node /sys/class/video/cur_ai_scenes /sys/class/amvideo/cur_ai_scenes; then
  AIPQ_CORE=$((AIPQ_CORE+1)); rnode "$_fn_rel"; AIPQ_DET="$AIPQ_DET cur_ai_scenes=${_rnode_f:-<empty>}"
else
  AIPQ_DET="$AIPQ_DET cur_ai_scenes=<absent>"
fi
if first_node /sys/class/video/cur_aipq_sp /sys/class/amvideo/cur_aipq_sp; then
  AIPQ_CORE=$((AIPQ_CORE+1)); rnode "$_fn_rel"; AIPQ_DET="$AIPQ_DET cur_aipq_sp=${_rnode_f:-<empty>}"
else
  AIPQ_DET="$AIPQ_DET cur_aipq_sp=<absent>"
fi
AIPQ_VECM=0
if first_node /sys/module/am_vecm/parameters/aipq_en /sys/module/amvecm/parameters/aipq_en; then
  AIPQ_VECM=1; rnode "$_fn_rel"; AIPQ_DET="$AIPQ_DET aipq_en=${_rnode_f:-<empty>}"
else
  AIPQ_DET="$AIPQ_DET aipq_en=<absent>"
fi
if [ "$AIPQ_CORE" -ge 5 ]; then
  if [ "$AIPQ_VECM" -eq 1 ]; then
    pass "AI PQ 节点" "核心 5/5 + am_vecm aipq_en 存在（${AIPQ_DET}）"
  else
    pass "AI PQ 节点" "核心 5/5（am_vecm aipq_en 缺失，${AIPQ_DET}）"
  fi
elif [ "$AIPQ_CORE" -gt 0 ]; then
  warn "AI PQ 节点" "仅 ${AIPQ_CORE}/5（节点不完整，可能模块未加载/非 4Pro 内核；${AIPQ_DET}）"
else
  info "AI PQ 节点" "未发现 AI PQ sysfs 节点（模块未加载或非 4Pro 内核，跳过）"
fi
AIPQ_CFG2="${ROOT}/storage/.config/aipq/preset"
_ap=""
if [ -r "$AIPQ_CFG2" ]; then
  _ap="$(tr -d ' \r\n' < "$AIPQ_CFG2" 2>/dev/null | cut -c1-16)"
  case "$_ap" in
    off|low|middle|high) pass "AI PQ 持久化档位" "当前保存档位=${_ap}" ;;
    *) warn "AI PQ 持久化档位" "异常值: ${_ap:-空}" ;;
  esac
else
  info "AI PQ 持久化档位" "未写入 preset（未应用或沿用内核默认）"
fi
if [ -n "$AIPQ_POLICY_VAL" ]; then
  case "${_ap:-}" in
    low|middle|high)
      if [ "$AIPQ_POLICY_VAL" = "1" ]; then
        pass "AI PQ 运行态一致" "已保存 ${_ap}，aipq_set_policy=1（开机恢复已生效）"
      else
        warn "AI PQ 运行态一致" "已保存 ${_ap} 但 aipq_set_policy=${AIPQ_POLICY_VAL}（重启后未恢复；需 picture-preset-restore.service）"
      fi ;;
    off)
      if [ "$AIPQ_POLICY_VAL" = "0" ]; then
        pass "AI PQ 运行态一致" "已保存 off，aipq_set_policy=0"
      else
        warn "AI PQ 运行态一致" "已保存 off 但 aipq_set_policy=${AIPQ_POLICY_VAL}（重启后未恢复或被其他流程改写）"
      fi ;;
  esac
fi
AIPQ_SH="${ROOT}/usr/lib/coreelec/aipq-engine.sh"
if [ -f "$AIPQ_SH" ] && { [ -z "$SYSROOT" ] || [ -d "${ROOT}/sys" ]; }; then
  _aipq_out="$(SYSROOT="$ROOT" sh "$AIPQ_SH" --probe 2>/dev/null)"
  _aipq_score="$(printf '%s\n' "$_aipq_out" | grep -E '内核核心节点:' | tail -n1 | tr -d '\r')"
  if [ -n "$_aipq_score" ]; then
    info "aipq-engine 探测" "$_aipq_score"
  else
    info "aipq-engine 探测" "未返回节点计数（脚本异常或 sysfs 不可读）"
  fi
else
  info "aipq-engine 探测" "脚本未安装或 sysfs 不可用（跳过）"
fi

# ---------- 22. DV / VS10 / 显示输出状态 ----------
section "22. DV / VS10 / 显示输出状态"
DOVI_CFG=""
for _dc in "${ROOT}/storage/.config/dovi5.conf" "${ROOT}/etc/dovi5.conf"; do
  if [ -r "$_dc" ]; then DOVI_CFG="$_dc"; break; fi
done
if [ -n "$DOVI_CFG" ]; then
  _dv_en="$(cfg_val "$DOVI_CFG" ENABLE)"
  _dv_st="$(cfg_val "$DOVI_CFG" STRICT)"
  _dv_fe="$(cfg_val "$DOVI_CFG" FEL)"
  _dv_out="$(cfg_val "$DOVI_CFG" DV_OUTPUT)"
  _dv_by="$(cfg_val "$DOVI_CFG" HDR10_BYPASS)"
  _dv_dk="$(cfg_val "$DOVI_CFG" DESKTOP_DV)"
  info "dovi5.conf 配置" "ENABLE=${_dv_en:-默认} STRICT=${_dv_st:-默认} FEL=${_dv_fe:-默认} DV_OUTPUT=${_dv_out:-默认} HDR10_BYPASS=${_dv_by:-默认} DESKTOP_DV=${_dv_dk:-默认}"
  case "$_dv_en" in
    no|NO|0)  info "dovi5 开关" "ENABLE=no（已关闭 DV/FEL，回滚状态）" ;;
    yes|YES|1) pass "dovi5 开关" "ENABLE=yes（DV/FEL 开启）" ;;
    *)        info "dovi5 开关" "ENABLE 未显式设置（按 dovi5 脚本默认策略）" ;;
  esac
else
  info "dovi5.conf 配置" "未发现配置文件（未部署 dovi5 或使用内核默认）"
fi
if [ -e "${ROOT}/storage/.dovi5/dovi5.ko" ] || [ -e "${ROOT}/usr/share/dovi5/dovi5-blob.ko" ]; then
  pass "dovi5 模块源" "存在（/storage/.dovi5/dovi5.ko 或内置 blob）"
else
  info "dovi5 模块源" "未发现 dovi5 模块源（无 DV/FEL 功能时正常）"
fi
rnode /sys/class/display/mode
[ -n "$_rnode_f" ] && info "当前显示模式" "$_rnode_f"
first_node /sys/class/amhdmitx/amhdmitx0/dv_cap /sys/devices/virtual/amhdmitx/amhdmitx0/dv_cap
if [ -n "$_fn_path" ] && [ -r "$_fn_path" ]; then
  _dv_cap_txt="$(tr '\n' ' ' < "$_fn_path" 2>/dev/null | tr -s ' ' | cut -c1-120)"
  case "$_dv_cap_txt" in
    *"don't support DolbyVision"*|*"don't support Dolby Vision"*) info "电视 DV 能力" "接收端不支持 DV（${_dv_cap_txt}）" ;;
    *) pass "电视 DV 能力" "$_dv_cap_txt" ;;
  esac
else
  info "电视 DV 能力" "未发现 dv_cap 节点（可能未接 HDMI 或驱动未就绪）"
fi
first_node /sys/class/amhdmitx/amhdmitx0/hdr_cap /sys/devices/virtual/amhdmitx/amhdmitx0/hdr_cap
if [ -n "$_fn_path" ] && [ -r "$_fn_path" ]; then
  _hdr_cap_txt="$(tr '\n' ' ' < "$_fn_path" 2>/dev/null | tr -s ' ' | cut -c1-120)"
  info "电视 HDR 能力" "$_hdr_cap_txt"
fi
VS10_SH="${ROOT}/usr/lib/coreelec/vs10-engine.sh"
if [ -f "$VS10_SH" ] && { [ -z "$SYSROOT" ] || [ -d "${ROOT}/sys" ]; }; then
  _vs10_out="$(VS10_SYSROOT="$ROOT" sh "$VS10_SH" --probe 2>/dev/null | grep -E 'SINK:|PATH:|dolby_vision_flags=' | tr '\n' '|' | cut -c1-260)"
  if [ -n "$_vs10_out" ]; then
    info "vs10-engine 探测" "$_vs10_out"
  else
    info "vs10-engine 探测" "无输出（sysfs 不可用或脚本异常）"
  fi
else
  info "vs10-engine 探测" "脚本未安装或 sysfs 不可用（跳过）"
fi

# ---------- 23. 网络运行态只读核验 ----------
section "23. 网络运行态只读核验"
for _if in eth0 wlan0; do
  [ -d "${ROOT}/sys/class/net/${_if}" ] || continue
  rnode "/sys/class/net/${_if}/operstate"; _if_op="$_rnode_f"
  _if_ip4=""
  if [ -z "$SYSROOT" ] && has ip; then
    _if_ip4="$(ip -4 addr show dev "$_if" 2>/dev/null | sed -n 's/.*inet \([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)\/.*/\1/p' | head -n1)"
  fi
  if [ -n "$_if_ip4" ]; then
    pass "${_if} IPv4" "$_if_ip4（operstate=${_if_op:-未知}）"
  elif [ -n "$SYSROOT" ]; then
    info "${_if} IPv4" "mock 模式不读取宿主网络（operstate=${_if_op:-未知}）"
  elif [ "$_if_op" = "up" ]; then
    warn "${_if} IPv4" "接口 up 但未取得 IPv4 地址"
  else
    info "${_if} IPv4" "无 IPv4（operstate=${_if_op:-未知}，未连接/未启用属正常）"
  fi
done
ROUTE_OK=0
if [ -r "${ROOT}/proc/net/route" ]; then
  if awk 'NR>1 && $2=="00000000" && $8=="00000000"{f=1} END{exit !f}' "${ROOT}/proc/net/route" 2>/dev/null; then
    ROUTE_OK=1
  fi
fi
if [ "$ROUTE_OK" -eq 1 ]; then
  pass "IPv4 默认路由" "存在默认路由"
else
  info "IPv4 默认路由" "未见默认路由（未联网/仅本地链路，非必然故障）"
fi
DNSF=""
for _df in "${ROOT}/etc/resolv.conf" "${ROOT}/run/libreelec/resolv.conf"; do
  if [ -r "$_df" ]; then DNSF="$_df"; break; fi
done
if [ -n "$DNSF" ]; then
  _dns="$(awk '$1=="nameserver"{printf "%s ",$2}' "$DNSF" 2>/dev/null | cut -c1-120)"
  if [ -n "$_dns" ]; then
    pass "DNS 配置" "nameserver: $_dns"
  else
    info "DNS 配置" "resolv.conf 存在但无 nameserver 行（可能由 ConnMan 动态下发）"
  fi
else
  info "DNS 配置" "未发现 resolv.conf"
fi

# ---------- 24. 系统健康快照 ----------
section "24. 系统健康快照 (温度/内存/存储/负载/Kodi)"
TEMP_CNT=0; MAXT=""; TMAX_NAME=""
for _tz in "${ROOT}"/sys/class/thermal/thermal_zone*; do
  [ -d "$_tz" ] || continue
  [ -r "$_tz/temp" ] || continue
  _tv="$(tr -d ' \r\n' < "$_tz/temp" 2>/dev/null)"
  case "$_tv" in
    -[0-9]*) _tn="${_tv#-}" ;;
    [0-9]*)  _tn="$_tv" ;;
    *)       continue ;;
  esac
  case "$_tn" in ''|*[!0-9]*) continue ;; esac
  TEMP_CNT=$((TEMP_CNT+1))
  if [ -z "$MAXT" ] || [ "$_tv" -gt "$MAXT" ]; then
    MAXT="$_tv"
    TMAX_NAME=""
    [ -r "$_tz/type" ] && TMAX_NAME="$(tr -d '\r\n' < "$_tz/type" 2>/dev/null)"
  fi
done
if [ "$TEMP_CNT" -gt 0 ]; then
  if [ "$MAXT" -gt 200 ]; then _tc=$(( (MAXT + 500) / 1000 )); else _tc="$MAXT"; fi
  if [ "$_tc" -ge 85 ]; then
    warn "系统温度" "最高 ${_tc}°C（${TMAX_NAME:-thermal}，≥85°C 请检查散热）"
  elif [ "$_tc" -ge 75 ]; then
    info "系统温度" "最高 ${_tc}°C（${TMAX_NAME:-thermal}，偏高但可用）"
  else
    pass "系统温度" "最高 ${_tc}°C（${TMAX_NAME:-thermal}，正常）"
  fi
else
  info "系统温度" "未发现 thermal_zone 温度节点（跳过）"
fi
if [ -r "${ROOT}/proc/meminfo" ]; then
  _mt="$(awk '/^MemTotal:/{print $2; exit}' "${ROOT}/proc/meminfo" 2>/dev/null)"
  _ma="$(awk '/^MemAvailable:/{print $2; exit}' "${ROOT}/proc/meminfo" 2>/dev/null)"
  if [ -n "$_mt" ] && [ -n "$_ma" ] && [ "$_mt" -gt 0 ] 2>/dev/null; then
    _mpct=$(( (_ma * 100) / _mt ))
    if [ "$_mpct" -ge 10 ]; then
      pass "内存可用率" "MemAvailable ${_ma} kB / MemTotal ${_mt} kB（可用 ${_mpct}%）"
    else
      warn "内存可用率" "仅 ${_mpct}%（${_ma} kB / ${_mt} kB），可用内存偏低"
    fi
  else
    info "内存可用率" "meminfo 缺 MemTotal/MemAvailable（跳过）"
  fi
fi
if [ -r "${ROOT}/proc/loadavg" ]; then
  _la="$(tr -d '\r\n' < "${ROOT}/proc/loadavg" 2>/dev/null | cut -c1-80)"
  info "系统负载" "$_la（1/5/15 分钟）"
fi
if [ -r "${ROOT}/proc/uptime" ]; then
  _up="$(awk '{print int($1)}' "${ROOT}/proc/uptime" 2>/dev/null)"
  info "运行时长" "${_up:-未知} 秒"
fi
if [ -z "$SYSROOT" ] && has df; then
  for _mp in /storage /flash; do
    [ -d "$_mp" ] || continue
    _use="$(df -P "$_mp" 2>/dev/null | awk 'NR==2{gsub(/%/,"",$5); print $5}')"
    case "$_use" in
      ''|*[!0-9]*) ;;
      *)
        if [ "$_use" -ge 90 ]; then
          warn "存储占用 ${_mp}" "已用 ${_use}%（≥90%，建议清理）"
        else
          pass "存储占用 ${_mp}" "已用 ${_use}%"
        fi ;;
    esac
  done
fi
if [ -z "$SYSROOT" ] && has pgrep; then
  if pgrep -f 'kodi\.bin' >/dev/null 2>&1; then
    pass "Kodi 进程" "kodi.bin 运行中"
  else
    _kodi_state=""
    _kodi_restarts=0
    if has systemctl; then
      _kodi_state="$(systemctl is-active kodi.service 2>/dev/null | head -n1 | tr -d ' \r\n')"
      _kodi_restarts="$(systemctl show -p NRestarts --value kodi.service 2>/dev/null | head -n1 | tr -d ' \r\n')"
      case "$_kodi_restarts" in ''|*[!0-9]*) _kodi_restarts=0 ;; esac
    fi
    _kodi_up=""
    [ -r "${ROOT}/proc/uptime" ] && _kodi_up="$(awk '{print int($1)}' "${ROOT}/proc/uptime" 2>/dev/null)"
    if [ "$_kodi_state" = "activating" ] && [ "$_EDID20H" = "empty" ] \
       && [ "${_kodi_restarts:-0}" -lt 3 ] 2>/dev/null \
       && { [ -z "$_kodi_up" ] || [ "$_kodi_up" -lt 130 ]; } 2>/dev/null; then
      warn "Kodi 进程" "HDMI 无 EDID，kodi.service 正在等待 R164 90s 兜底（已运行 ${_kodi_up:-?}s），Kodi 尚未启动；接好电视/进桌面后复测"
    elif [ "$_kodi_state" = "failed" ] || [ "$_kodi_state" = "activating" ] || [ "$_kodi_restarts" -ge 3 ] 2>/dev/null; then
      fail "Kodi 进程" "未检测到 kodi.bin（kodi.service=${_kodi_state:-未知}，自动重启 ${_kodi_restarts:-?} 次，疑似启动失败；请查 journalctl -u kodi）"
    else
      warn "Kodi 进程" "未检测到 kodi.bin 进程"
    fi
  fi
fi
CRASH2="${ROOT}/storage/.kodi/temp/kodi_crash.log"
if [ -e "$CRASH2" ]; then
  _csz="$(wc -c < "$CRASH2" 2>/dev/null | tr -d ' \r\n')"
  _crash_stale=0
  if [ -r "${ROOT}/proc/stat" ] && has stat; then
    _btime="$(awk '/^btime /{print $2; exit}' "${ROOT}/proc/stat" 2>/dev/null)"
    _cmtime="$(stat -c %Y "$CRASH2" 2>/dev/null || echo '')"
    if [ -n "$_btime" ] && [ -n "$_cmtime" ] && [ "$_cmtime" -lt "$_btime" ] 2>/dev/null; then
      _crash_stale=1
    fi
  fi
  if [ "$_crash_stale" -eq 1 ]; then
    # [R122] 只保留旧崩溃日志（早于本次启动）不应在当前启动误报 WARN。
    info "Kodi 崩溃日志" "存在历史 kodi_crash.log（${_csz:-0} 字节，早于本次启动，非当前运行崩溃）"
  else
    warn "Kodi 崩溃日志" "存在 kodi_crash.log（${_csz:-0} 字节），请查看日志包"
  fi
else
  pass "Kodi 崩溃日志" "未见 kodi_crash.log"
fi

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
# ============================================================
# 25. 日志一键打包（v2.6 新增）
# ------------------------------------------------------------
# 自检完成后，把排障所需日志集中到暂存目录，打成单个 tar.gz。
# 核心四件套：dmesg / ce-debug_info / kodi.log / kodi.old.log
# 补充：log-paths.html 关键日志 + 自检报告自身 + 命令快照。
# 全部只读采集；唯一写入是 /storage 下的暂存目录与压缩包（mock 模式落 /tmp）。
# ============================================================
BUNDLE_ARCHIVE=""
if [ "$BUNDLE" -eq 1 ]; then
  report ""
  report "---- 25. 日志一键打包 ----"

  if [ -n "$SYSROOT" ]; then _LP_BASE="/tmp"; else _LP_BASE="/storage"; fi
  _LP_STAGE="${_LP_BASE}/dune-logpack-v${SELFTEST_VER}-${TS}"
  _LP_OUT="${_LP_BASE}/dune-logs-v${SELFTEST_VER}-${TS}.tar.gz"

  # 安全闸门：暂存目录与压缩包只能落在白名单前缀，且不得覆盖脚本自身
  _lp_safe=0
  case "$_LP_STAGE" in /storage/*|/tmp/*|/flash/*) _lp_safe=1 ;; esac
  case "$_LP_OUT" in /storage/*|/tmp/*|/flash/*) : ;; *) _lp_safe=0 ;; esac
  [ "$_LP_STAGE" = "$0" ] && _lp_safe=0
  [ "$_LP_OUT" = "$0" ] && _lp_safe=0

  if [ "$_lp_safe" -ne 1 ]; then
    fail "日志打包" "输出路径不在白名单（$_LP_OUT）"
  elif ! mkdir -p "$_LP_STAGE" 2>/dev/null; then
    fail "日志打包" "无法创建暂存目录 $_LP_STAGE"
  else
    _LP_LIST="$_LP_STAGE/.files.lst"
    _LP_OK=0; _LP_MISS=0
    : > "$_LP_LIST" 2>/dev/null

    # 采集文件（源路径已含 ROOT 前缀）
    _lp_add_file() {
      _lp_src="$1"; _lp_dst="$2"; _lp_note="${3:-}"
      if [ -r "$_lp_src" ] && cp "$_lp_src" "$_LP_STAGE/$_lp_dst" 2>/dev/null; then
        printf '%s\t%s\t%s\n' "$_lp_dst" "$_lp_src" "$_lp_note" >> "$_LP_LIST" 2>/dev/null
        _LP_OK=$((_LP_OK+1))
      else
        printf 'MISS\t%s\t%s\n' "$_lp_dst" "$_lp_src" >> "$_LP_LIST" 2>/dev/null
        _LP_MISS=$((_LP_MISS+1))
      fi
    }
    # 采集命令输出（mock 模式跳过命令类，避免污染沙箱且不可复现）
    _lp_add_cmd() {
      _lp_dst="$1"; shift
      if [ -z "$SYSROOT" ] && "$@" > "$_LP_STAGE/$_lp_dst" 2>/dev/null && [ -s "$_LP_STAGE/$_lp_dst" ]; then
        printf '%s\t%s\t%s\n' "$_lp_dst" "cmd:$*" "命令现场输出" >> "$_LP_LIST" 2>/dev/null
        _LP_OK=$((_LP_OK+1))
      else
        rm -f "$_LP_STAGE/$_lp_dst" 2>/dev/null
        printf 'MISS\t%s\t%s\n' "$_lp_dst" "cmd:$*" >> "$_LP_LIST" 2>/dev/null
        _LP_MISS=$((_LP_MISS+1))
      fi
    }

    # --- 核心四件套 ---
    _lp_add_cmd dmesg.txt dmesg
    # ce-debug_info：优先现场生成，失败则取已落盘文件
    if [ -z "$SYSROOT" ] && has ce-debug && ce-debug -l > "$_LP_STAGE/ce-debug_info.txt" 2>/dev/null && [ -s "$_LP_STAGE/ce-debug_info.txt" ]; then
      printf '%s\t%s\t%s\n' "ce-debug_info.txt" "cmd:ce-debug -l" "CoreELEC Debug 现场包" >> "$_LP_LIST" 2>/dev/null
      _LP_OK=$((_LP_OK+1))
    else
      rm -f "$_LP_STAGE/ce-debug_info.txt" 2>/dev/null
      _lp_add_file "${ROOT}/storage/ce-debug_info.txt" ce-debug_info.txt "CoreELEC Debug（已落盘）"
    fi
    _lp_add_file "${ROOT}/storage/.kodi/temp/kodi.log"     kodi.log     "Kodi 主日志"
    _lp_add_file "${ROOT}/storage/.kodi/temp/kodi.old.log" kodi.old.log "Kodi 上一轮日志"

    # --- log-paths.html 关键日志 ---
    _lp_add_file "${ROOT}/storage/.kodi/temp/kodi_crash.log"               kodi_crash.log               "Kodi 崩溃栈"
    _lp_add_file "${ROOT}/storage/.kodi/temp/log/dune-control.log"         dune-control.log             "dune-control 菜单"
    _lp_add_file "${ROOT}/storage/.kodi/temp/wifi-selfheal.log"            wifi-selfheal.log            "WiFi 自愈"
    _lp_add_file "${ROOT}/storage/.kodi/temp/wifi-selfheal.log.old"        wifi-selfheal.log.old        "WiFi 自愈(轮转)"
    _lp_add_file "${ROOT}/storage/.kodi/temp/skin-selfheal.log"            skin-selfheal.log            "皮肤自愈"
    _lp_add_file "${ROOT}/storage/.kodi/temp/skin-selfheal.log.old"        skin-selfheal.log.old        "皮肤自愈(轮转)"
    _lp_add_file "${ROOT}/storage/.kodi/temp/audio-passthrough-policy.log" audio-passthrough-policy.log "音频透传策略"
    # [R272/v6.10] 虚拟环绕配置/状态证据（可选，缺失不计入 MISS 噪音）
    [ -r "${ROOT}/storage/.config/vsurround.conf" ] && \
      _lp_add_file "${ROOT}/storage/.config/vsurround.conf" vsurround.conf "虚拟环绕配置(可选)"
    [ -r "${ROOT}/storage/.config/vsurround-asound.conf" ] && \
      _lp_add_file "${ROOT}/storage/.config/vsurround-asound.conf" vsurround-asound.conf "虚拟环绕覆盖(可选)"
    _lp_add_cmd vsurround-status.txt sh /usr/lib/coreelec/vsurround-ctl.sh status
    # [R217] 仅在确有清理动作时存在，可选采集，缺失不计入 MISS 噪音
    [ -r "${ROOT}/storage/.kodi/temp/filteredmovies-stale-cleanup.log" ] && \
      _lp_add_file "${ROOT}/storage/.kodi/temp/filteredmovies-stale-cleanup.log" filteredmovies-stale-cleanup.log "旧版 filteredmovies 清理"
    [ -r "${ROOT}/storage/.kodi/temp/legacy-addons-cleanup.log" ] && \
      _lp_add_file "${ROOT}/storage/.kodi/temp/legacy-addons-cleanup.log" legacy-addons-cleanup.log "旧插件残留清理(可选)"
    _lp_add_file "${ROOT}/storage/.config/aipq/preset"                     aipq_preset.txt              "AI PQ 持久化档位"
    _lp_add_file "${ROOT}/storage/.config/vxp/preset"                      vxp_preset.txt               "VXP 持久化档位"
    # 安全：不打包 /storage/.config/pppoe/pppoe.conf 与 /run/pppoe/*（含宽带密码）
    _lp_add_file "${ROOT}/storage/dovi5.log"                               dovi5.log                    "dovi5 主日志"
    _lp_add_file "${ROOT}/storage/dovi5.1.log"                             dovi5.1.log                  "dovi5 轮转"
    # [R66/v2.9] 移除 dovi5-apply.log：dovi5-prepare 从不产出该文件（只写 /storage/dovi5.log，
    #   已在上方采集），保留只会产生固定 MISS 噪音并误导 FEL 校验判定。
    _lp_add_file "${ROOT}/storage/.config/dovi5.conf"                      dovi5.conf                   "dovi5 配置(可选,默认ENABLE=yes)"
    if [ -r "${ROOT}/flash/device-guard.status" ]; then
      _lp_add_file "${ROOT}/flash/device-guard.status"                     device-guard.status          "设备门禁状态"
    else
      _lp_add_file "${ROOT}/run/device-guard.status"                       device-guard.status          "设备门禁状态(/run 兜底)"
    fi
    if [ -r "${ROOT}/flash/device-guard.model" ]; then
      _lp_add_file "${ROOT}/flash/device-guard.model"                      device-guard.model           "机型白名单"
    else
      _lp_add_file "${ROOT}/run/device-guard.model"                        device-guard.model           "机型白名单(/run 兜底)"
    fi
    _lp_add_file "${ROOT}/storage/.kodi/userdata/guisettings.xml"          guisettings.xml              "runtime Kodi 配置"
    _lp_add_file "${ROOT}/storage/.kodi/userdata/addon_data/skin.bluray/settings.xml" skin_settings.xml "皮肤主题/背景设置"
    _lp_add_cmd  journalctl.txt journalctl
    _lp_add_cmd  fw_printenv.txt fw_printenv
    _lp_add_cmd  lsmod.txt lsmod

    # boot-trace：按 mtime 取最新 3 份
    # [R66/v2.9] 原 sort -r 按文件名字典序取（boot-9/8/7），
    #   但真机本次启动写的是 boot-N.log 且 N 循环/重置时字典序≠新旧；
    #   实测抓到的 boot-9/8/7 全是 12-12 旧记录，今天启动的里程碑没进包。
    #   改为 ls -t 按修改时间排序，确保本次启动日志被采集，M2≤20s 才能验证。
    _lp_b1=""; _lp_b2=""; _lp_b3=""
    for _f in "${ROOT}"/flash/boot-trace/boot-*.log; do
      [ -r "$_f" ] || continue
      if [ -z "$_lp_b1" ] || [ "$_f" -nt "$_lp_b1" ]; then
        _lp_b3="$_lp_b2"; _lp_b2="$_lp_b1"; _lp_b1="$_f"
      elif [ -z "$_lp_b2" ] || [ "$_f" -nt "$_lp_b2" ]; then
        _lp_b3="$_lp_b2"; _lp_b2="$_f"
      elif [ -z "$_lp_b3" ] || [ "$_f" -nt "$_lp_b3" ]; then
        _lp_b3="$_f"
      fi
    done
    _lp_bfiles="$_lp_b1
$_lp_b2
$_lp_b3"
    _lp_bn=0
    for _lp_bf in $_lp_bfiles; do
      _lp_bn=$((_lp_bn+1))
      _lp_add_file "$_lp_bf" "boot-${_lp_bn}.log" "$(basename "$_lp_bf" 2>/dev/null)"
    done

    # 自检报告自身
    _lp_add_file "$LOG" "$(basename "$LOG" 2>/dev/null)" "本自检报告"

    # 生成 manifest（基于实际采集清单）
    _LP_MAN="$_LP_STAGE/00_MANIFEST.txt"
    {
      printf 'Dune HD Pro Vision 4K - 真机日志包\n'
      printf '生成时间 : %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
      printf '内核     : %s\n' "$(cmd_out uname_r)"
      printf '设备型号 : %s\n' "$MODEL"
      printf '打包脚本 : dune-selftest v%s\n' "$SELFTEST_VER"
      printf '采集结果 : 成功 %s / 缺失 %s\n' "$_LP_OK" "$_LP_MISS"
      printf '说明     : MISS 项为该日志不存在（未启用/未产生），非错误。\n'
      printf '\n== 文件清单（包内名 <= 来源）==\n'
      sed 's/\t/  <=  /g' "$_LP_LIST" 2>/dev/null
    } > "$_LP_MAN" 2>/dev/null

    rm -f "$_LP_LIST" 2>/dev/null
    if has tar && tar -czf "$_LP_OUT" -C "$_LP_STAGE" . 2>/dev/null && [ -s "$_LP_OUT" ]; then
      BUNDLE_ARCHIVE="$_LP_OUT"
      _lp_size="$(du -h "$_LP_OUT" 2>/dev/null | head -n1 | cut -f1)"
      pass "日志压缩包" "$_LP_OUT（$_lp_size，成功 $_LP_OK / 缺失 $_LP_MISS）"
      rm -rf "$_LP_STAGE" 2>/dev/null
    else
      fail "日志打包" "tar 创建失败，暂存目录保留在 $_LP_STAGE"
    fi
  fi
fi

report "================================================================"
report " 回传方式："
if [ -n "$BUNDLE_ARCHIVE" ]; then
  report "   ★ 首选：只回传这一个压缩包 → $BUNDLE_ARCHIVE"
  report "     （已含自检报告 + dmesg/ce-debug_info/kodi/kodi.old 四件套 + 其它关键日志）"
fi
report "   1) U 盘拷贝：把日志文件复制到 U 盘后发给我；"
report "   2) SSH：scp root@<设备IP>:<日志文件> ./ ；"
report "   3) 直接把日志全文粘贴到对话。"
report "================================================================"

exit 0
