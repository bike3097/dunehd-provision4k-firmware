#!/bin/sh
# ============================================================
# CoreELEC 开机自启动 — 蓝光机驱动加载
# 部署到: /storage/.config/autostart.sh  (chmod +x)
# 平台: CoreELEC 21.3-Omega / S905X4-J (SC2) —— 迁移目标 CE-NG 4.9（见 NG_MIGRATION.md）
# ============================================================

LOG=/storage/.config/aurora-autostart.log
log() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }

log "========== Aurora 启动开始 =========="

EXTRA=/storage/.config/extra
mkdir -p "$EXTRA"

# ---------- 1. Dolby Vision FEL (CE-NG 4.9) ----------
# CE-NG 路径：dovi.ko 由引导层从 /storage/dovi.ko 自动加载（CE-NG 官方机制），
# 脚本不手动 insmod。本段只做部署状态检测与诊断，避免重复加载/版本误配。
# 正确 ko = backup/dovi/dovi_s905x4_ce-ng.ko（vermagic 4.9.y, SC2, stb2.4），见 NG_MIGRATION.md。
DOVI_DEPLOY=/storage/dovi.ko
if [ -f "$DOVI_DEPLOY" ]; then
    # 校验 vermagic 是否为 4.9.y（CE-NG 内核），不匹配时给出明确告警
    DV_VER=$(strings "$DOVI_DEPLOY" 2>/dev/null | grep -oE 'vermagic=[^ ]+' | head -1)
    case "$DV_VER" in
        vermagic=4.9.y*) log "Dolby Vision: /storage/dovi.ko 就绪 ($DV_VER)" ;;
        *) log "警告: /storage/dovi.ko vermagic=[$DV_VER] 非 4.9.y，CE-NG 可能无法加载（见 NG_MIGRATION.md）" ;;
    esac
else
    log "警告: 未找到 /storage/dovi.ko —— CE-NG 上 DV FEL 需要此模块，请按 NG_MIGRATION.md §1.4 部署"
fi

# DV 节点/模块状态检测（CE-NG 加载成功后体现）
if grep -qi '^dovi' /proc/modules 2>/dev/null || [ -d /sys/module/dovi ]; then
    log "Dolby Vision: dovi 模块已加载"
elif [ -d /sys/module/amdolby_vision ]; then
    log "Dolby Vision: amdolby_vision 节点存在"
else
    log "Dolby Vision: DV 节点未检出，需实机确认 FEL（播放 FEL 测试片看 camera woman）"
fi

# 兼容旧位置：extra/dovi.ko 仅作提示，不再手动加载
[ -f "$EXTRA/dovi.ko" ] && log "提示: 检测到 $EXTRA/dovi.ko（旧位置），CE-NG 推荐放 /storage/dovi.ko"
[ -f "$EXTRA/dovi_fw.bin" ] && log "dovi_fw.bin 就绪"

# ---------- 2. Broadcom PCIe WiFi 驱动 ----------
if [ -f "$EXTRA/dhdpci.ko" ]; then
    if ! lsmod | grep -q '^dhdpci'; then
        # 用显式 if/else：A && B || C 在 B 失败时会连着跑 C，
        # 日志会同时出现"加载成功"和"加载失败"，误导排障。
        if insmod "$EXTRA/dhdpci.ko" 2>>"$LOG"; then
            log "dhdpci.ko 加载成功"
        else
            log "dhdpci.ko 加载失败"
        fi
    fi
fi

# ---------- 3. 其他按需加载的 Amlogic 模块 ----------
for m in aml_chcon firmware; do
    [ -f "$EXTRA/$m.ko" ] && insmod "$EXTRA/$m.ko" 2>>"$LOG" && log "$m.ko 加载"
done

# ---------- 4. 遥控器响应（国内社区标配） ----------
# 默认重复延迟偏高，长按方向键像"卡住"，国内教程一律调 -D 200 -P 100。
# 设备不存在或不带 v4l-utils 时静默跳过，不影响启动。
if command -v ir-keytable >/dev/null 2>&1; then
    if ir-keytable -D 200 -P 100 >>"$LOG" 2>&1; then
        log "遥控重复延迟已设为 200ms/100ms"
    else
        log "提示: ir-keytable 调参失败（可能无 rc 设备）"
    fi
else
    log "提示: 未找到 ir-keytable，跳过遥控调参"
fi

# ---------- 5. WiFi 监管域（运行时国家码 00 -> CN） ----------
# config.txt 里 ccode=CN 只作用于驱动加载期；实机 `iw reg get` 仍报 country 00
# （world domain，dfs-UNSET），5GHz 高段信道与功率上限会按最保守值走。
# 这里在启动后补一次 iw reg set CN；无 iw 命令或已为 CN 时静默跳过。
if command -v iw >/dev/null 2>&1; then
    CUR_REG=$(iw reg get 2>/dev/null | sed -n 's/^country \(..\):.*/\1/p' | head -1)
    if [ "$CUR_REG" = "CN" ]; then
        log "WiFi 监管域已为 CN，无需设置"
    elif iw reg set CN >/dev/null 2>&1; then
        log "WiFi 监管域已设为 CN（原为 ${CUR_REG:-00}）"
    else
        log "提示: iw reg set CN 失败（可能无权限或无无线设备）"
    fi
else
    log "提示: 未找到 iw，跳过 WiFi 监管域设置"
fi

# ---------- 6. 完成 ----------
log "========== Aurora 启动完成 =========="
