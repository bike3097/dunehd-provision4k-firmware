"""
[R32] DuneHD 增强功能控制入口（精简 script addon）
==================================================
设计原则：
  - 只做"菜单入口"，挂到 Kodi 官方「插件/程序」菜单；
  - 用 Kodi 原生 Dialog().select()/input() 呈现，不自研窗口、不改官方皮肤；
  - 所有功能调用 /usr/lib/coreelec/ 下已安装的 dune-features 系统脚本；
  - 中英双语（resources/language/*/strings.po），随 Kodi 语言切换；
  - 能力诚实标注：Amlogic 4Pro 无 Realtek VXP / ESS 硬件，档位为软件近似。

契约（dune-features 脚本，均 --help 可查）：
  vxp-engine.sh          --probe | --list | --current | --preset <p> [--apply]
  aipq-engine.sh         --probe | --list | --current | --preset <p> [--apply]
  device-fingerprint.sh  --probe | --id | --short | --json
  device-guard.sh        --status | --enroll | --check | --reset
  ess-hw-detect.sh       --probe | --json | --has <cap>

字幕编码（[R88]）：通过 Kodi 原生 JSON-RPC Settings.Get/SetSettingValue 读写
  settings 项 subtitles.charset（DEFAULT/GBK/BIG5/BIG5-HKSCS），即时生效且持久化。
AC3 转码（[R77]）：读写 Kodi 原生设置 audiooutput.ac3transcode（多声道/EAC3/DTS→AC3），
  与 audio-hotplug.py 管理的 passthrough 设置互不覆盖。
PPPoE 备用拨号（[R78]）：配置账号/网口到 /storage/.config/pppoe/pppoe.conf（0600），
  通过 pppoe-ctl.sh 连接/断开/查看状态；密码仅通过隐藏键盘输入，不写入日志。
"""

import fcntl
import json
import os
import re
import signal
import subprocess
import sys  # nosec B404 - 固定脚本+固定参数，无外部拼接
import time
import xml.etree.ElementTree as ET

import dune_menu_log as LOG
import state_store
import xbmc
import xbmcaddon
import xbmcgui

_addon = xbmcaddon.Addon()
L = _addon.getLocalizedString

# 系统脚本根目录（dune-features 包安装位置）；插件内置目录作 fallback。
SYS_DIR = "/usr/lib/coreelec"
ADDON_DIR = _addon.getAddonInfo("path")
ANDROID_SUPER_SCRIPT = "/usr/lib/libreelec/android-super.py"

SCRIPTS = {
    "vxp": "vxp-engine.sh",
    "aipq": "aipq-engine.sh",
    "fp": "device-fingerprint.sh",
    "guard": "device-guard.sh",
    "ess": "ess-hw-detect.sh",
    "pppoe": "pppoe-ctl.sh",
    "vsurround": "vsurround-ctl.sh",
}

# [R276] 延迟到菜单对话框关闭、插件脚本退出后再调度 Kodi 重启：避免 Kodi 关闭
# 模态对话框时 5 秒内等不到 Python 脚本退出而强杀解释器线程，导致重启拖到
# systemd TimeoutStopSec 才被 SIGKILL（真机表现：开启虚拟环绕后黑屏约 34 秒）。
_DEFERRED_RESTART = {"pending": False}

# [R88] 字幕编码选项：值来自 Kodi 21.3 g_charsets 表（无 UTF-8 项）。
# 默认 DEFAULT 让 Kodi 自动检测（覆盖绝大多数现代 UTF-8 字幕）；
# 仅老 GBK/BIG5 字幕需要手动切到对应编码。
CHARSETS = [
    ("DEFAULT", 30501),
    ("GBK", 30502),
    ("BIG5", 30503),
    ("BIG5-HKSCS", 30504),
]
CHARSET_SETTING = "subtitles.charset"
# [R77] Kodi 原生 AC3 转码开关（对应 Dune ro.dunehd.eac3_convert 的本机可移植能力）。
AUDIO_SETTING_AC3_TRANSCODE = "audiooutput.ac3transcode"
# [R261] audiooutput.ac3transcode 在 Kodi 中是 audiooutput.ac3passthrough 的子项，
# 直通/AC3 直通未开启时 JSON-RPC 会拒绝 Get/SetSettingValue(-32602 Invalid params)。
# 读取回退到 Kodi 持久化文件，保证菜单能显示真实状态；写入被依赖隐藏时给出可操作提示。
GUISETTINGS_XML = (
    os.environ.get("DUNE_GUISETTINGS_XML") or "/storage/.kodi/userdata/guisettings.xml"
)
AC3_HIDDEN_HINT = (
    "AC3 转码仅在开启「音频直通」和「AC3 直通」后生效：请先在 设置→播放→音频 中开启这两项。"
)

# [R78] PPPoE 备用拨号配置（与 pppoe-ctl.sh 保持同路径/同 key）。
PPPOE_DIR = "/storage/.config/pppoe"
PPPOE_CONF = os.path.join(PPPOE_DIR, "pppoe.conf")
PPPOE_IFACE_RE = re.compile(r"^[A-Za-z0-9_.:-]{1,15}$")

# 档位值 -> (中英 label id)。VXP 已改名 Picture Preset；off 亦可选。
VXP_PRESETS = [
    ("standard", 30210),
    ("movie", 30201),
    ("vivid", 30202),
    ("vivid_max", 30205),
    ("game", 30203),
    ("off", 30204),
]
# AI PQ 只保留低/中/高三档强度，与真机三档选择对话框一致；
# 不作为"关闭"档位出现。底层 aipq-engine.sh 仍完整保留 off（还原默认策略/PQ 表）
# 供脚本/降级路径调用，UI 层不暴露。
AIPQ_PRESETS = [
    ("low", 30211),
    ("middle", 30212),
    ("high", 30213),
]

# [R205] 底部导航入口选择：替代皮肤设置里逐次盲点循环。
# 顺序与皮肤 SkinSettings/Home 槽位语义一致；none 表示该槽位留空。
SLOT_COMMAND = "slot"
SLOT_OPTIONS = [
    ("movies", 30641),
    ("tvshows", 30642),
    ("music", 30643),
    ("tv", 30644),
    ("video", 30645),
    ("pictures", 30646),
    ("network", 30647),
    ("settings", 30648),
    ("favorites", 30649),
    ("none", 30650),
]


def _script_path(key):
    """优先系统脚本，其次插件内置（离线/未安装 dune-features 时）。"""
    name = SCRIPTS[key]
    for base in (SYS_DIR, ADDON_DIR):
        p = os.path.join(base, name)
        if os.path.isfile(p):
            return p
    return None


def _run(key, args, timeout=20):
    """固定脚本 + 固定参数列表，subprocess 不用 shell，杜绝注入。"""
    path = _script_path(key)
    if not path:
        LOG.error("SCRIPT", f"[{key}] 缺失脚本: {SCRIPTS[key]}")
        return False, f"[missing] {SCRIPTS[key]}"
    LOG.debug("SCRIPT", f"[{key}] exec path={path} args={list(args)}")
    try:
        p = subprocess.Popen(  # nosec B603
            ["sh", path] + list(args),
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            # [R52-fix] 显式 UTF-8 解码：旧用 universal_newlines=True 会走 locale
            # 默认编码（Kodi 环境常为 ASCII），脚本输出中文时抛
            # "'ascii' codec can't decode byte 0xe6"，导致 --apply/--probe 全失败；
            # --current 因输出英文侥幸成功。errors="replace" 兜底异常字节不中断。
            encoding="utf-8",
            errors="replace",
            start_new_session=True,
        )
        try:
            out, _ = p.communicate(timeout=timeout)
            ok = p.returncode == 0
        except subprocess.TimeoutExpired:
            # [R57 审计] 超时必须 kill + 回收；R216 改为杀进程组 + 有限等待，
            # 避免内核 I/O 阻塞时 communicate() 再次无限卡住 UI 线程。
            LOG.error("SCRIPT", f"[{key}] 超时 {timeout}s，终止子进程")
            reaped, out = _kill_process_tree(p)
            if not reaped:
                LOG.error("SCRIPT", f"[{key}] 子进程未在 3s 内退出，已放弃等待")
            ok = False
            out = (out or "") + "\n[timeout]"
        LOG.info(
            "SCRIPT",
            f"[{key}] rc={p.returncode} ok={ok} args={list(args)} "
            f"out={(out or '').strip()[:200]}",
        )
        return ok, (out or "").strip()
    except Exception as exc:  # noqa: BLE001
        LOG.error("SCRIPT", f"[{key}] 执行异常: {exc}")
        return False, str(exc)


def _kill_process_tree(p, timeout=3):
    """[R216] 超时终止：先杀进程组，再有限等待回收；子进程卡 D 状态时绝不无限
    communicate() 阻塞 Kodi 主线程（旧实现 p.kill + communicate() 会二次卡住）。"""
    try:
        os.killpg(p.pid, signal.SIGKILL)
    except OSError:
        try:
            p.kill()
        except OSError:
            pass
    try:
        p.wait(timeout=timeout)
    except subprocess.TimeoutExpired:
        if p.stdout is not None:
            try:
                p.stdout.close()
            except OSError:
                pass
        return False, ""
    out = ""
    if p.stdout is not None:
        try:
            out = p.stdout.read()
        except (OSError, ValueError):
            out = ""
        try:
            p.stdout.close()
        except OSError:
            pass
    return True, out


def _run_super(args, timeout=240):
    """运行只读 android-super.py features（Python 脚本，固定参数，不经过 shell）。
    [R216] 真机首次 features 需导出 ~1.2GB 多段 ext4 镜像并扫描，耗时可能 90-180s；
    超时从 90s 调至 240s，android-super.py 自带单实例锁防止并发重复导出。"""
    LOG.debug("SUPER", f"exec {ANDROID_SUPER_SCRIPT} args={list(args)}")
    if not os.path.isfile(ANDROID_SUPER_SCRIPT):
        LOG.error("SUPER", f"缺失脚本: {ANDROID_SUPER_SCRIPT}")
        return False, "[missing] android-super.py"
    try:
        p = subprocess.Popen(  # nosec B603
            ["/usr/bin/python3", ANDROID_SUPER_SCRIPT] + list(args),
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            encoding="utf-8",
            errors="replace",
            start_new_session=True,
        )
        try:
            out, _ = p.communicate(timeout=timeout)
            ok = p.returncode == 0
        except subprocess.TimeoutExpired:
            LOG.error("SUPER", f"超时 {timeout}s，终止子进程组")
            reaped, out = _kill_process_tree(p)
            if not reaped:
                LOG.error("SUPER", "子进程未在 3s 内退出（可能阻塞在内核 I/O），已放弃等待")
            ok = False
            out = (out or "") + "\n[timeout]"
        LOG.info("SUPER", f"rc={p.returncode} ok={ok} out={(out or '').strip()[:200]}")
        return ok, (out or "").strip()
    except Exception as exc:  # noqa: BLE001
        LOG.error("SUPER", f"执行异常: {exc}")
        return False, str(exc)


def _notify(msg, error=False):
    icon = xbmcgui.NOTIFICATION_ERROR if error else xbmcgui.NOTIFICATION_INFO
    if error:
        LOG.warn("NOTIFY", msg)
    else:
        LOG.info("NOTIFY", msg)
    xbmcgui.Dialog().notification(L(30000), msg, icon=icon, time=4000)


def _rpc(method, params):
    """Kodi 原生 JSON-RPC；失败返回空字典，绝不抛异常打断 UI。"""
    req = json.dumps({"jsonrpc": "2.0", "method": method, "params": params, "id": 1})
    try:
        return json.loads(xbmc.executeJSONRPC(req) or "{}")
    except Exception as exc:  # noqa: BLE001
        LOG.error("RPC", f"{method} failed: {exc}")
        return {}


def _charset_get():
    data = _rpc("Settings.GetSettingValue", {"setting": CHARSET_SETTING})
    return (data.get("result") or {}).get("value", "")


def _charset_set(value):
    """[R89] 必须看到 result 才算成功。

    _rpc 在异常/空返回时给的是 {}，旧判据 "没有 error 键就是成功" 会把
    JSON-RPC 失败报成成功：界面弹"已设为 GBK"，实际一个字没改，用户排查半天。
    """
    data = _rpc("Settings.SetSettingValue", {"setting": CHARSET_SETTING, "value": value})
    return "error" not in data and data.get("result") is not None


def _parse_bool_token(value):
    if isinstance(value, bool):
        return value
    if isinstance(value, str):
        token = value.strip().lower()
        if token in ("true", "1", "yes"):
            return True
        if token in ("false", "0", "no"):
            return False
    return None


def _guisettings_bool(setting):
    """[R261] RPC 因父项依赖隐藏而拒绝时，回退读取 guisettings.xml 的真实持久化值。"""
    try:
        root = ET.parse(GUISETTINGS_XML).getroot()
    except (OSError, ET.ParseError):
        return None
    for node in root.findall("setting"):
        if node.get("id") == setting:
            raw = node.get("value")
            if raw is None:
                raw = (node.text or "").strip()
            return _parse_bool_token(raw)
    return None


def _setting_bool_get(setting):
    """读取布尔设置；RPC 失败时回退 guisettings.xml，仍失败返回 None。"""
    data = _rpc("Settings.GetSettingValue", {"setting": setting})
    result = data.get("result")
    if isinstance(result, dict) and "value" in result:
        value = _parse_bool_token(result.get("value"))
        if value is not None:
            return value
    fallback = _guisettings_bool(setting)
    if fallback is not None:
        LOG.debug("AUDIO", f"GetSettingValue {setting} 隐藏，已从 guisettings.xml 读取={fallback}")
        return fallback
    if "error" in data:
        LOG.warn("RPC", f"GetSettingValue {setting} failed: {data.get('error')!r}")
    return None


def _setting_bool_set_detail(setting, value):
    """[R216] 写入布尔设置并返回 (ok, 详情)，用于失败时把 RPC 原始错误展示/记日志。"""
    data = _rpc("Settings.SetSettingValue", {"setting": setting, "value": bool(value)})
    ok = "error" not in data and data.get("result") is not None
    detail = json.dumps(data, ensure_ascii=False)
    if not ok:
        err = data.get("error") if isinstance(data, dict) else None
        if isinstance(err, dict) and err.get("code") == -32602:
            detail = f"{detail}\n{AC3_HIDDEN_HINT}"
            LOG.info("AUDIO", f"SetSettingValue {setting} 因设置项当前不可见被拒，已提示依赖项")
        else:
            LOG.warn("RPC", f"SetSettingValue {setting}={bool(value)} failed: {err!r}")
    return ok, detail


def _show(title_id, text):
    LOG.debug("SHOW", f"#{title_id} len={len(text or '')}")
    xbmcgui.Dialog().textviewer(L(title_id), text or L(30006))


def _choice_label(label_id, is_current):
    """R132：仅当前项显示「[✓]（当前）」，非当前项不再输出空括号 `[]`。"""
    if is_current:
        return f"{L(label_id)} [✓] {L(30005)}"
    return L(label_id)


def _pick_apply(key, presets, title_id):
    """列出档位 -> 选一个 -> --apply -> 通知结果。"""
    ok, cur = _run(key, ["--current"])
    current = (cur or "").strip() if ok else ""
    # [R57 审计] --current 可能返回 "standard (default, not persisted)" 等带后缀文本，
    # 取首词与档位值比较，避免精确匹配导致当前档位勾选标记失效。
    current_token = current.split()[0] if current else ""
    LOG.info(
        "PICK",
        f"[{key}] 打开档位选择, 当前={current!r} token={current_token!r}, 选项数={len(presets)}",
    )
    labels = [_choice_label(tid, val == current_token) for val, tid in presets]
    idx = xbmcgui.Dialog().select(L(title_id), labels)
    if idx < 0:
        LOG.info("PICK", f"[{key}] 用户取消（未修改）")
        return
    val, label_id = presets[idx]
    ok, out = _run(key, ["--preset", val, "--apply"])
    LOG.info(
        "APPLY",
        f"[{key}] 应用档位 {val} -> {'成功' if ok else '失败'} | {(out or '').strip()[:200]}",
    )
    _notify(f"{L(title_id)}: {L(label_id)} — {L(30003) if ok else L(30004)}", error=not ok)
    # R132：应用失败（节点缺失/只读/权限）时把脚本输出展示给用户，不再只有一句「失败」。
    if not ok and out:
        _show(title_id, out)


def _toggle_vivid_plus():
    """一键 Vivid+（SDR 软件近似）：VXP vivid_max + AI PQ high 同时开关。"""
    ok_cur, cur = _run("vxp", ["--current"])
    current = (cur or "").strip() if ok_cur else ""
    current_token = current.split()[0] if current else ""
    turning_on = current_token != "vivid_max"
    if turning_on:
        ok1, out1 = _run("vxp", ["--preset", "vivid_max", "--apply"])
        ok2, out2 = _run("aipq", ["--preset", "high", "--apply"])
    else:
        ok1, out1 = _run("vxp", ["--preset", "standard", "--apply"])
        ok2, out2 = _run("aipq", ["--preset", "off", "--apply"])
    ok = ok1 and ok2
    LOG.info(
        "VIVID_PLUS",
        f"toggle {'on' if turning_on else 'off'} -> vxp={'ok' if ok1 else 'fail'}, "
        f"aipq={'ok' if ok2 else 'fail'}",
    )
    if ok:
        _notify(L(30206) if turning_on else L(30207))
        return
    _notify(f"{L(30205)}: {L(30004)}", error=True)
    detail = "\n".join(x for x in ((out1 or "").strip(), (out2 or "").strip()) if x)
    _show(30205, detail or L(30006))


def _pick_charset():
    """[R88] 字幕编码快捷切换：Read当前值 -> 勾选列表 -> SetSettingValue。"""
    current = _charset_get()
    LOG.info("CHARSET", f"当前字幕编码={current!r}")
    labels = [_choice_label(tid, val == current) for val, tid in CHARSETS]
    idx = xbmcgui.Dialog().select(L(30500), labels)
    if idx < 0:
        LOG.info("CHARSET", "用户取消（未修改）")
        return
    val = CHARSETS[idx][0]
    ok = _charset_set(val)
    LOG.info("CHARSET", f"设置 {val} -> {'成功' if ok else '失败'}")
    _notify(L(30505) % L(CHARSETS[idx][1]) if ok else L(30004), error=not ok)


def _pick_ac3_transcode():
    """[R77] AC3 转码开关：读当前值 -> 开启/关闭列表 -> SetSettingValue。"""
    current = _setting_bool_get(AUDIO_SETTING_AC3_TRANSCODE)
    LOG.info("AUDIO", f"当前 AC3 转码={current!r}")
    options = [(True, 30511), (False, 30512)]
    if current is None:
        # [R216] 真机日志显示 GetSettingValue 返回失败，旧逻辑直接弹「失败」导致音频
        # 菜单三项全不可用；这里仍允许用户手动选择目标值并尝试写入，失败时展示
        # RPC 原始错误，便于定位是设置项不可用还是写入被拒。
        LOG.warn("AUDIO", "读取当前 AC3 转码失败，允许手动选择目标值")
        labels = [L(tid) for _, tid in options]
    else:
        labels = [_choice_label(tid, val == current) for val, tid in options]
    idx = xbmcgui.Dialog().select(L(30510), labels)
    if idx < 0:
        LOG.info("AUDIO", "用户取消（未修改）")
        return
    target, state_id = options[idx]
    if current is not None and target == current:
        LOG.info("AUDIO", f"AC3 转码保持 {target}（无需写入）")
        return
    ok, detail = _setting_bool_set_detail(AUDIO_SETTING_AC3_TRANSCODE, target)
    LOG.info("AUDIO", f"设置 AC3 转码={target} -> {'成功' if ok else '失败'} | {detail[:200]}")
    _notify(L(30513) % L(state_id) if ok else L(30004), error=not ok)
    if not ok:
        _show(30510, detail or L(30004))


def _pick_vsurround():
    """[R269] TV stereo virtual surround toggle (vsurround-ctl.sh)."""
    ok, out = _run("vsurround", ["status"], timeout=5)
    current = "on" if ok and out.startswith("vsurround: on") else "off"
    LOG.info("AUDIO", f"当前虚拟环绕={current!r} ({out[:120]})")
    options = [("on", 30521), ("off", 30522)]
    labels = [_choice_label(tid, val == current) for val, tid in options]
    idx = xbmcgui.Dialog().select(L(30520), labels)
    if idx < 0:
        LOG.info("AUDIO", "用户取消虚拟环绕设置")
        return
    target, state_id = options[idx]
    if target == current:
        LOG.info("AUDIO", f"虚拟环绕保持 {target}（无需重启）")
        return
    # Kodi caches ALSA config per process: restart Kodi after switching the
    # opt-in override so the stock/overridden PCM chain is reloaded.
    # [R276] 先只改配置，重启延后到菜单关闭、脚本退出后再调度。
    ok, out = _run("vsurround", [target], timeout=5)
    LOG.info("AUDIO", f"设置虚拟环绕={target} -> {'成功' if ok else '失败'} | {out[:160]}")
    if ok:
        _defer_kodi_restart()
    _notify(L(30523) % L(state_id) if ok else L(30004), error=not ok)
    if not ok:
        _show(30520, out or L(30004))


def _defer_kodi_restart():
    """[R276] 标记需要重启 Kodi，由 main 在菜单脚本干净退出前统一调度。"""
    _DEFERRED_RESTART["pending"] = True


def _finish_deferred_restart():
    """[R276] 菜单/对话框已关闭后，再调用 vsurround-ctl.sh restart 安排重启。

    vsurround-ctl.sh 会通过 systemd-run 的瞬态定时器（独立于 kodi.service cgroup）
    在约 2 秒后执行 systemctl restart，避免 Python 插件被 Kodi 强杀、关机阶段
    卡在解释器线程清理。
    """
    _DEFERRED_RESTART["pending"] = False
    _notify(L(30766))
    ok, out = _run("vsurround", ["restart"], timeout=5)
    LOG.info("AUDIO", f"Kodi 重启调度 -> {'成功' if ok else '失败'} | {(out or '').strip()[:160]}")
    if not ok:
        _notify(L(30004), error=True)


def _pick_vsurround_preset():
    """[R272] Virtual surround listening preset (light/standard/strong)."""
    ok, out = _run("vsurround", ["status"], timeout=5)
    active = ok and out.startswith("vsurround: on")
    ok_cur, cur_out = _run("vsurround", ["preset"], timeout=5)
    current = "custom"
    if ok_cur:
        m = re.search(r"preset=([a-z]+)", cur_out)
        if m:
            current = m.group(1)
    LOG.info("AUDIO", f"当前虚拟环绕预设={current!r} active={active}")
    options = [("light", 30525), ("standard", 30526), ("strong", 30527)]
    labels = [_choice_label(tid, val == current) for val, tid in options]
    idx = xbmcgui.Dialog().select(L(30524), labels)
    if idx < 0:
        LOG.info("AUDIO", "用户取消虚拟环绕预设")
        return
    target, state_id = options[idx]
    if target == current:
        LOG.info("AUDIO", f"虚拟环绕预设保持 {target}（无需重启）")
        return
    args = ["preset", target]
    ok, out = _run("vsurround", args, timeout=5)
    LOG.info("AUDIO", f"设置虚拟环绕预设={target} -> {'成功' if ok else '失败'} | {out[:160]}")
    if ok:
        if active:
            _defer_kodi_restart()
            message = L(30528) % L(state_id)
        else:
            message = L(30529)
    else:
        message = L(30004)
    _notify(message, error=not ok)
    if not ok:
        _show(30524, out or L(30004))


def menu_audio():
    """音频 → AC3 转码 / TV 立体声虚拟环绕开关 / 虚拟环绕预设。"""
    items = [L(30510), L(30520), L(30524)]
    while True:
        idx = xbmcgui.Dialog().select(L(30104), items)  # 音频
        LOG.info("NAV", f"音频菜单选择 idx={idx}")
        if idx < 0:
            return
        if idx == 0:
            _pick_ac3_transcode()
        elif idx == 1:
            _pick_vsurround()
        elif idx == 2:
            _pick_vsurround_preset()
        if _DEFERRED_RESTART["pending"]:
            return


def menu_picture():
    """视频 → 画质档位 / AI PQ / 画质节点探测。"""
    items = [
        L(30200),
        L(30220),
        L(30230),
        L(30231),
        L(30500),
        L(30205),
    ]  # 画质档位/AI PQ/VXP探测/AI PQ探测/字幕编码/Vivid+一键增强
    while True:
        idx = xbmcgui.Dialog().select(L(30101), items)  # 视频
        LOG.info("NAV", f"视频菜单选择 idx={idx}")
        if idx < 0:
            return
        if idx == 0:
            _pick_apply("vxp", VXP_PRESETS, 30200)
        elif idx == 1:
            _pick_apply("aipq", AIPQ_PRESETS, 30220)
        elif idx == 2:
            ok, out = _run("vxp", ["--probe"])
            _show(30230, out if ok else "[vxp] " + out)
        elif idx == 3:
            ok, out = _run("aipq", ["--probe"])
            _show(30231, out if ok else "[aipq] " + out)
        elif idx == 4:
            _pick_charset()
        elif idx == 5:
            _toggle_vivid_plus()


def _register_device():
    """注册设备；已注册时不再走确认框，直接提示设备已注册。"""
    already, _ = _run("guard", ["--enrolled"])
    if already:
        LOG.info("GUARD", "设备已注册，跳过重复注册")
        _notify(L(30305))
        return
    if not xbmcgui.Dialog().yesno(L(30302), L(30303)):
        LOG.info("GUARD", "用户取消注册")
        return
    ok, out = _run("guard", ["--enroll"])
    LOG.info(
        "GUARD",
        f"注册设备 -> {'成功' if ok else '失败'} | {(out or '').strip()[:200]}",
    )
    if ok:
        # 极端并发下 --enrolled 与 --enroll 之间被别的进程注册：--enroll 仍幂等返回 0，
        # 输出里有"无需重复注册"时按已注册提示。
        if "无需重复注册" in (out or ""):
            _notify(L(30305))
        else:
            _notify(L(30304))
    else:
        _notify(L(30004), error=True)
        if out:
            _show(30302, out)


def _reset_registration():
    if not xbmcgui.Dialog().yesno(L(30306), L(30307)):
        LOG.info("GUARD", "用户取消清除注册")
        return
    ok, out = _run("guard", ["--reset"])
    LOG.info(
        "GUARD",
        f"清除设备注册 -> {'成功' if ok else '失败'} | {(out or '').strip()[:200]}",
    )
    _notify(L(30308) if ok else L(30004), error=not ok)


def _android_super_features():
    """系统 → 安卓分区特性：只读扫描 super 内 Android 属性/APK/init 并与本机对照。"""
    ok, out = _run_super(["features"])
    LOG.info("SUPER", f"features -> {'成功' if ok else '失败'}")
    _show(30309, out if out else "[super] " + L(30006))


def _pppoe_valid_field(value, limit=255):
    return bool(value) and len(value) <= limit and "\n" not in value and "\r" not in value


def _pppoe_valid_iface(iface):
    return bool(PPPOE_IFACE_RE.match(iface or ""))


def _pppoe_read_config():
    cfg = {}
    try:
        with open(PPPOE_CONF, "r", encoding="utf-8") as fh:
            for line in fh:
                line = line.rstrip("\r\n")
                if not line or line.startswith("#") or "=" not in line:
                    continue
                key, value = line.split("=", 1)
                if key in (
                    "PPPOE_ENABLED",
                    "PPPOE_IFACE",
                    "PPPOE_USER",
                    "PPPOE_PASSWORD",
                    "PPPOE_MTU",
                ):
                    cfg[key] = value
    except OSError:
        return {}
    return cfg


def _pppoe_is_configured(cfg=None):
    if cfg is None:
        cfg = _pppoe_read_config()
    return (
        _pppoe_valid_field(cfg.get("PPPOE_USER", ""))
        and _pppoe_valid_field(cfg.get("PPPOE_PASSWORD", ""))
        and _pppoe_valid_iface(cfg.get("PPPOE_IFACE", ""))
    )


def _pppoe_write_config(cfg):
    keys = ("PPPOE_ENABLED", "PPPOE_IFACE", "PPPOE_USER", "PPPOE_PASSWORD", "PPPOE_MTU")
    for key in keys:
        value = str(cfg.get(key, ""))
        if "\n" in value or "\r" in value:
            LOG.error("PPPOE", f"拒绝写入非法换行字段: {key}")
            return False
    tmp = f"{PPPOE_CONF}.tmp.{os.getpid()}"
    try:
        os.makedirs(PPPOE_DIR, mode=0o700, exist_ok=True)
        try:
            os.chmod(PPPOE_DIR, 0o700)
        except OSError:
            pass
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            for key in keys:
                fh.write(f"{key}={cfg.get(key, '')}\n")
        os.chmod(tmp, 0o600)
        os.replace(tmp, PPPOE_CONF)
        return True
    except OSError as exc:
        LOG.error("PPPOE", f"写入配置失败: {exc}")
        try:
            os.unlink(tmp)
        except OSError:
            pass
        return False


def _keyboard_input(heading, default="", hidden=False):
    """Kodi 原生键盘；返回 None 表示用户取消。"""
    kb = xbmc.Keyboard(default, heading, hidden)
    kb.doModal()
    if not kb.isConfirmed():
        return None
    return kb.getText()


def _configure_pppoe():
    old = _pppoe_read_config()
    user = _keyboard_input(L(30604), old.get("PPPOE_USER", ""))
    if user is None:
        LOG.info("PPPOE", "用户取消配置（账号输入）")
        return
    user = user.strip()
    if not _pppoe_valid_field(user):
        _notify(L(30609), error=True)
        return
    pwd = _keyboard_input(L(30605), "", True)
    if pwd is None:
        LOG.info("PPPOE", "用户取消配置（密码输入）")
        return
    if not _pppoe_valid_field(pwd):
        _notify(L(30609), error=True)
        return
    iface = _keyboard_input(L(30603), old.get("PPPOE_IFACE", "eth0") or "eth0")
    if iface is None:
        LOG.info("PPPOE", "用户取消配置（网口输入）")
        return
    iface = iface.strip()
    if not _pppoe_valid_iface(iface):
        _notify(L(30609), error=True)
        return
    mtu = old.get("PPPOE_MTU", "1492")
    if not mtu.isdigit() or not (576 <= int(mtu) <= 1492):
        mtu = "1492"
    cfg = {
        "PPPOE_ENABLED": "1",
        "PPPOE_IFACE": iface,
        "PPPOE_USER": user,
        "PPPOE_PASSWORD": pwd,
        "PPPOE_MTU": mtu,
    }
    if not _pppoe_write_config(cfg):
        _notify(L(30004), error=True)
        return
    LOG.info("PPPOE", f"保存配置 iface={iface} user={user}（密码不记录）")
    ok, out = _run("pppoe", ["--connect"], timeout=30)
    LOG.info("PPPOE", f"启动拨号 -> {'成功' if ok else '失败'} | {(out or '').strip()[:200]}")
    if ok:
        _notify(L(30608))
    else:
        _notify(L(30004), error=True)
        if out:
            _show(30600, out)


def _pppoe_connect():
    ok, out = _run("pppoe", ["--connect"], timeout=30)
    LOG.info("PPPOE", f"连接/重拨 -> {'成功' if ok else '失败'} | {(out or '').strip()[:200]}")
    if ok:
        _notify(L(30608))
    else:
        _notify(L(30004), error=True)
        if out:
            _show(30601, out)


def _pppoe_disconnect():
    ok, out = _run("pppoe", ["--disconnect"], timeout=30)
    LOG.info("PPPOE", f"断开 PPPoE -> {'成功' if ok else '失败'} | {(out or '').strip()[:200]}")
    if ok:
        _notify(L(30610))
    else:
        _notify(L(30004), error=True)
        if out:
            _show(30601, out)


def _pppoe_status():
    ok, out = _run("pppoe", ["--status"])
    LOG.info("PPPOE", f"状态查询 -> {'成功' if ok else '失败'}")
    _show(30601, out if out else "[pppoe] " + L(30006))


def menu_pppoe():
    """系统 → PPPoE 备用拨号：状态 / 配置 / 连接 / 断开。"""
    while True:
        cfg = _pppoe_read_config()
        items = [L(30601), L(30602)]
        if _pppoe_is_configured(cfg):
            items.extend([L(30606), L(30607)])
        idx = xbmcgui.Dialog().select(L(30600), items)
        LOG.info("NAV", f"PPPoE 菜单选择 idx={idx}")
        if idx < 0:
            return
        if idx == 0:
            _pppoe_status()
        elif idx == 1:
            _configure_pppoe()
        elif idx == 2:
            _pppoe_connect()
        elif idx == 3:
            _pppoe_disconnect()


def menu_system():
    """系统 → 指纹/绑定/注册/安卓特性/PPPoE 备用拨号/设置备份与恢复。"""
    items = [L(30300), L(30301), L(30302), L(30306), L(30309), L(30600), L(30660), L(30758)]
    while True:
        idx = xbmcgui.Dialog().select(L(30102), items)  # 系统
        LOG.info("NAV", f"系统菜单选择 idx={idx}")
        if idx < 0:
            return
        if idx == 0:
            ok, out = _run("fp", ["--probe"])
            _show(30300, out if ok else "[fp] " + out)
        elif idx == 1:
            _run("guard", ["--check"])  # 刷新最近一次校验状态后再展示
            ok, out = _run("guard", ["--status"])
            _show(30301, out if ok else "[guard] " + out)
        elif idx == 2:
            _register_device()
        elif idx == 3:
            _reset_registration()
        elif idx == 4:
            _android_super_features()
        elif idx == 5:
            menu_pppoe()
        elif idx == 6:
            menu_backup()
        elif idx == 7:
            menu_ops()


# [R206] 设置备份/恢复：皮肤设置页/系统菜单调用；纯标准库模块，文件校验+恢复前快照+回滚。
BACKUP_COMMAND = "backup"
_BACKUP_ERROR_IDS = {
    "busy": 30674,
    "no_files": 30675,
    "invalid_archive": 30676,
    "invalid_manifest": 30676,
    "unsupported_format": 30676,
    "checksum_mismatch": 30676,
    "unsafe_path": 30676,
    "too_large": 30676,
    "too_many": 30676,
    "io_error": 30680,
}


def _backup_module():
    """延迟导入，避免旧测试 mock 未把插件目录加入 sys.path 时受牵连。"""
    import settings_backup  # pylint: disable=import-error,import-outside-toplevel

    return settings_backup


def _backup_manager():
    root = os.environ.get("DUNE_STORAGE_ROOT") or "/storage"
    backup_dir = os.environ.get("DUNE_BACKUP_DIR") or None
    return _backup_module().SettingsBackup(root, backup_dir)


def _backup_versions():
    try:
        app_version = _addon.getAddonInfo("version") or ""
    except Exception:  # noqa: BLE001 - 元数据读取失败不阻断备份
        app_version = ""
    try:
        kodi_version = xbmc.getInfoLabel("System.BuildVersion") or ""
    except Exception:  # noqa: BLE001 - 旧 mock/无 GUI 环境下元数据可缺省
        kodi_version = ""
    return str(app_version), str(kodi_version)


def _format_size(size):
    value = float(size or 0)
    if value >= 1024 * 1024:
        return f"{value / (1024 * 1024):.1f} MB"
    if value >= 1024:
        return f"{value / 1024:.1f} KB"
    return f"{int(value)} B"


def _backup_err_text(exc):
    sid = _BACKUP_ERROR_IDS.get(getattr(exc, "code", ""), 30680)
    return L(sid)


def _backup_now(manager, error_cls):
    if not xbmcgui.Dialog().yesno(L(30664), L(30665).format(path=str(manager.backup_dir))):
        LOG.info("BACKUP", "user cancelled backup")
        return
    app_version, kodi_version = _backup_versions()
    try:
        result = manager.create_backup(app_version=app_version, kodi_version=kodi_version)
    except error_cls as exc:
        LOG.warn("BACKUP", f"create failed code={getattr(exc, 'code', '')} detail={exc.detail}")
        _show(30669, _backup_err_text(exc))
        _notify(L(30669), error=True)
        return
    LOG.info(
        "BACKUP",
        f"created name={result['name']} files={result['files']} size={result['size']}",
    )
    text = L(30677).format(
        name=result["name"],
        count=result["files"],
        size=_format_size(result["size"]),
        path=result["path"],
    )
    _show(30660, text)
    _notify(L(30668))


def _restore_from_backup(manager, error_cls):
    backups = manager.list_backups()
    if not backups:
        LOG.info("BACKUP", "restore skipped: no backups")
        _show(30660, L(30673))
        return
    labels = []
    for item in backups:
        stamp = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(item["mtime"]))
        label = f"{stamp} · {_format_size(item['size'])}"
        if item.get("pre_restore"):
            label += f" · {L(30678)}"
        labels.append(label)
    idx = xbmcgui.Dialog().select(L(30663), labels)
    if idx < 0 or idx >= len(backups):
        LOG.info("BACKUP", "user cancelled restore selection")
        return
    chosen = backups[idx]
    if not xbmcgui.Dialog().yesno(L(30666), L(30667).format(name=chosen["name"])):
        LOG.info("BACKUP", "user cancelled restore confirm")
        return
    app_version, kodi_version = _backup_versions()
    try:
        result = manager.restore_backup(
            chosen["path"], app_version=app_version, kodi_version=kodi_version
        )
    except error_cls as exc:
        LOG.warn("BACKUP", f"restore failed code={getattr(exc, 'code', '')} detail={exc.detail}")
        _show(30671, _backup_err_text(exc))
        _notify(L(30671), error=True)
        return
    snapshot = result.get("safety_backup") or "-"
    LOG.info(
        "BACKUP",
        f"restored source={chosen['name']} files={result['restored']} snapshot={snapshot}",
    )
    _show(30670, L(30672).format(count=result["restored"], snapshot=snapshot))
    _notify(L(30670))


def menu_backup():
    """设置备份与恢复菜单：立即备份 / 选择备份恢复。"""
    error_cls = _backup_module().BackupError
    manager = _backup_manager()
    items = [L(30661), L(30662)]
    while True:
        idx = xbmcgui.Dialog().select(L(30660), items)
        LOG.info("NAV", f"备份菜单选择 idx={idx}")
        if idx < 0:
            return
        if idx == 0:
            _backup_now(manager, error_cls)
        elif idx == 1:
            _restore_from_backup(manager, error_cls)


# [R207] P1：直播助手 / Emby 双向同步与归类规则 / 播放器记忆。
LIVE_COMMAND = "live"
EMBY_SYNC_COMMAND = "emby-sync"
EMBY_STATUS_COMMAND = "emby-status"
EMBY_RULES_COMMAND = "emby-rules"
EMBY_MENU_COMMAND = "emby"
EMBY_TOGGLE_COMMAND = "emby-toggle"
EMBY_SETTING_ENABLED = "emby.enabled"
PLAYER_MEMORY_COMMAND = "player-memory"

_EMBY_STATUS_IDS = {
    "ok": 30749,
    "queued": 30751,
    "auth_error": 30752,
    "no_session": 30753,
    "busy": 30750,
}
_EMBY_STATUS_FALLBACK_ID = 30754
_LIVE_ITEM_IDS = [30682, 30683, 30684, 30685, 30687, 30694, 30696]
_RULE_ADD_ITEMS = [
    ("include_keywords", 30714),
    ("include_genres", 30715),
    ("exclude_keywords", 30716),
    ("exclude_genres", 30717),
    ("force_concert", 30735),
    ("force_not_concert", 30736),
]
_RULE_FIELDS = [
    ("mode", 30710),
    ("include_keywords", 30714),
    ("include_genres", 30715),
    ("exclude_keywords", 30716),
    ("exclude_genres", 30717),
    ("force_concert", 30735),
    ("force_not_concert", 30736),
]


def _live_module():
    import live_assistant  # pylint: disable=import-error,import-outside-toplevel

    return live_assistant


def _emby_module():
    import emby_writeback  # pylint: disable=import-error,import-outside-toplevel

    return emby_writeback


def _rules_module():
    import emby_rules  # pylint: disable=import-error,import-outside-toplevel

    return emby_rules


def _player_memory_module():
    import player_memory  # pylint: disable=import-error,import-outside-toplevel

    return player_memory


def _jsonrpc_raw(method, params):
    req = json.dumps({"jsonrpc": "2.0", "method": method, "params": params, "id": 1})
    try:
        return json.loads(xbmc.executeJSONRPC(req) or "{}")
    except Exception as exc:  # noqa: BLE001 - RPC 失败按错误响应返回
        return {"error": {"message": str(exc)}}


def _info_label(name):
    try:
        return str(xbmc.getInfoLabel(name) or "").strip()
    except Exception:  # noqa: BLE001 - 旧 mock/无 GUI 环境标签不可用
        return ""


def _live_current_channel(mod, channels):
    number = _info_label("VideoPlayer.ChannelNumberLabel") or _info_label(
        "Player.ChannelNumberLabel"
    )
    name = _info_label("VideoPlayer.ChannelName") or _info_label("Player.ChannelName")
    for item in channels or []:
        if number and mod.number_label(item) == number:
            return item
        if name and mod.channel_name(item) == name:
            return item
    return None


def _live_open_channel(assistant, mod, channel):
    name = mod.channel_name(channel)
    try:
        channels = assistant.all_channels()
        current = _live_current_channel(mod, channels)
        if current:
            if current.get("channelid") == channel.get("channelid"):
                _notify(L(30699).format(name=name))
                return True
            assistant.remember_channel(current)
    except mod.LiveError:
        pass
    response = _jsonrpc_raw("Player.Open", {"item": {"channelid": channel.get("channelid")}})
    if response.get("error"):
        LOG.warn("LIVE", f"Player.Open failed: {response.get('error')}")
        _notify(L(30699).format(name=name), error=True)
        return False
    _notify(L(30699).format(name=name))
    return True


def _live_format_line(mod, channel, current_id=None):
    return mod.format_channel_line(
        channel,
        current_id=current_id,
        now_prefix=f"{L(30691)}: ",
        next_prefix=f"{L(30692)}: ",
        recording_text=L(30702),
        scheduled_text=L(30701),
        current_text=L(30005),
    )


def _live_pick_channel(assistant, mod, group_id):
    try:
        channels = assistant.channels(group_id)
    except mod.LiveError as exc:
        LOG.warn("LIVE", f"PVR.GetChannels failed: {exc}")
        _notify(L(30700), error=True)
        return
    if not channels:
        _notify(L(30688), error=True)
        return
    current = _live_current_channel(mod, channels)
    current_id = current.get("channelid") if current else None
    labels = [_live_format_line(mod, item, current_id) for item in channels]
    idx = xbmcgui.Dialog().select(L(30683), labels)
    if idx < 0 or idx >= len(channels):
        return
    _live_open_channel(assistant, mod, channels[idx])


def _live_input_channel(assistant, mod):
    keyboard_type = getattr(xbmcgui, "INPUT_NUMERIC", 1)
    text = xbmcgui.Dialog().input(L(30690), "", type=keyboard_type)
    if not text:
        return
    try:
        channels = assistant.all_channels()
    except mod.LiveError as exc:
        LOG.warn("LIVE", f"all_channels failed: {exc}")
        _notify(L(30700), error=True)
        return
    matches = mod.find_by_number(channels, text)
    if not matches:
        _notify(L(30689), error=True)
        return
    chosen = matches[0]
    if len(matches) > 1:
        labels = [_live_format_line(mod, item) for item in matches]
        idx = xbmcgui.Dialog().select(L(30682), labels)
        if idx < 0 or idx >= len(matches):
            return
        chosen = matches[idx]
    _live_open_channel(assistant, mod, chosen)


def _live_pick_group(assistant, mod):
    try:
        groups = assistant.groups()
    except mod.LiveError as exc:
        LOG.warn("LIVE", f"PVR.GetChannelGroups failed: {exc}")
        _notify(L(30700), error=True)
        return
    if not groups:
        _notify(L(30688), error=True)
        return
    current_gid = assistant.group_id()
    labels = []
    preselect = 0
    for idx, group in enumerate(groups):
        gid = group.get("channelgroupid", -1)
        label = str(group.get("label") or group.get("channelgroupname") or gid)
        if gid == current_gid:
            label = f"{label} {L(30005)}"
            preselect = idx
        labels.append(label)
    idx = xbmcgui.Dialog().select(L(30684), labels, preselect=preselect)
    if idx < 0 or idx >= len(groups):
        return
    gid = groups[idx].get("channelgroupid", -1)
    assistant.remember_group(gid)
    LOG.info("LIVE", f"group selected id={gid}")
    _live_pick_channel(assistant, mod, gid)


def _live_open_last(assistant, mod):
    last = assistant.last_channel()
    if not isinstance(last, dict) or last.get("channelid") is None:
        _notify(L(30693), error=True)
        return
    try:
        current = _live_current_channel(mod, assistant.all_channels())
        if current:
            assistant.remember_channel(current)
    except mod.LiveError:
        pass
    response = _jsonrpc_raw("Player.Open", {"item": {"channelid": last.get("channelid")}})
    if response.get("error"):
        LOG.warn("LIVE", f"open last failed: {response.get('error')}")
        _notify(L(30699).format(name=last.get("label") or last.get("number") or ""), error=True)
        return
    _notify(L(30699).format(name=last.get("label") or last.get("number") or ""))


def _live_current_details_channel(assistant, mod):
    channels = assistant.all_channels()
    current = _live_current_channel(mod, channels)
    if current:
        return channels, current
    last = assistant.last_channel()
    if isinstance(last, dict) and last.get("channelid") is not None:
        for item in channels:
            if item.get("channelid") == last.get("channelid"):
                return channels, item
    return channels, None


def _live_epg_details(assistant, mod):
    try:
        _channels, channel = _live_current_details_channel(assistant, mod)
    except mod.LiveError as exc:
        LOG.warn("LIVE", f"epg details failed: {exc}")
        _notify(L(30700), error=True)
        return
    if not channel:
        _notify(L(30688), error=True)
        return
    text = mod.epg_text(channel, L(30691), L(30692), L(30702), L(30701))
    conflicts = []
    try:
        timers = assistant.timers()
        for key in ("broadcastnow", "broadcastnext"):
            for timer in mod.find_timer_conflicts(channel, timers, key):
                title = str(timer.get("title") or timer.get("label") or "").strip()
                if title and title not in conflicts:
                    conflicts.append(title)
    except mod.LiveError:
        pass
    if conflicts:
        text += "\n\n" + L(30756).format(titles=" / ".join(conflicts))
    _show(30687, text)


def _live_stream_info():
    try:
        playing = xbmc.Player().isPlayingVideo()
    except Exception:  # noqa: BLE001 - 无播放器实例时按未播放处理
        playing = False
    if not playing:
        _notify(L(30695), error=True)
        return
    xbmc.executebuiltin("Action(PlayerProcessInfo)")


def _live_record_current(assistant, mod):
    try:
        _channels, channel = _live_current_details_channel(assistant, mod)
    except mod.LiveError as exc:
        LOG.warn("LIVE", f"record lookup failed: {exc}")
        _notify(L(30700), error=True)
        return
    if not channel:
        _notify(L(30755), error=True)
        return
    titles = []
    try:
        for timer in mod.find_timer_conflicts(channel, assistant.timers(), "broadcastnow"):
            title = str(timer.get("title") or timer.get("label") or "").strip()
            if title and title not in titles:
                titles.append(title)
    except mod.LiveError:
        pass
    if titles and not xbmcgui.Dialog().yesno(L(30698), L(30703).format(titles=" / ".join(titles))):
        return
    try:
        assistant.record("toggle")
    except mod.LiveError as exc:
        LOG.warn("LIVE", f"PVR.Record failed: {exc}")
        _notify(L(30700), error=True)
        return
    _notify(L(30697))


def handle_live_command(_args=None):
    mod = _live_module()
    assistant = mod.LiveAssistant(_jsonrpc_raw)
    items = [L(item_id) for item_id in _LIVE_ITEM_IDS]
    while True:
        idx = xbmcgui.Dialog().select(L(30681), items)
        LOG.info("LIVE", f"menu select idx={idx}")
        if idx < 0:
            return
        try:
            if idx == 0:
                _live_input_channel(assistant, mod)
            elif idx == 1:
                _live_pick_channel(assistant, mod, assistant.group_id())
            elif idx == 2:
                _live_pick_group(assistant, mod)
            elif idx == 3:
                _live_open_last(assistant, mod)
            elif idx == 4:
                _live_epg_details(assistant, mod)
            elif idx == 5:
                _live_stream_info()
            elif idx == 6:
                _live_record_current(assistant, mod)
        except Exception as exc:  # noqa: BLE001 - 顶层兜底不中断菜单
            LOG.error("LIVE", f"action idx={idx} failed: {exc}")
            _notify(L(30700), error=True)


def _emby_status_label(status):
    return L(_EMBY_STATUS_IDS.get(str(status or ""), _EMBY_STATUS_FALLBACK_ID))


def _format_timestamp(value):
    try:
        number = int(value or 0)
    except (TypeError, ValueError):
        number = 0
    if number <= 0:
        return "—"
    return time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(number))


def _emby_status_text(state):
    lines = [
        L(30748).format(status=_emby_status_label(state.get("last_result") or "")),
        L(30743).format(value=_format_timestamp(state.get("last_run"))),
        L(30744).format(value=_format_timestamp(state.get("last_success"))),
        L(30745).format(
            changes=int(state.get("last_changes") or 0),
            pushed=int(state.get("last_pushed") or 0),
        ),
        L(30746).format(pending=len(state.get("pending") or {})),
    ]
    if state.get("last_error"):
        lines.append(L(30747).format(error=state["last_error"]))
    return "\n".join(lines)


def _emby_is_enabled():
    """Emby 总开关（Kodi 设置 emby.enabled）；RPC 读不到时以回写禁用标记兜底。"""
    value = _setting_bool_get(EMBY_SETTING_ENABLED)
    if value is not None:
        return value
    try:
        return _emby_module().is_emby_enabled()
    except Exception:  # noqa: BLE001 - 兜底视为开启，由 sync_once 再判标记
        return True


def handle_emby_toggle_command(_args=None):
    """设置页 Emby 开关：写 Kodi 原生 emby.enabled，C++/回写服务即时响应。"""
    current = _setting_bool_get(EMBY_SETTING_ENABLED)
    if current is None:
        LOG.error("EMBY", "toggle: Settings.GetSettingValue failed")
        _notify(L(30807).format(detail="Settings.GetSettingValue failed"), error=True)
        return False
    target = not current
    ok, detail = _setting_bool_set_detail(EMBY_SETTING_ENABLED, target)
    if not ok:
        _notify(L(30807).format(detail=detail[:160]), error=True)
        return False
    LOG.info("EMBY", f"toggle {EMBY_SETTING_ENABLED}={target}")
    _notify(L(30805 if target else 30806))
    return True


def _emby_sync_and_show(verbose=True):
    mod = _emby_module()
    if not _emby_is_enabled():
        if verbose:
            _show(30705, L(30804))
        else:
            _notify(L(30804), error=True)
        return
    try:
        result = mod.sync_once()
    except Exception as exc:  # noqa: BLE001 - 同步异常反馈到 UI
        LOG.error("EMBY", f"sync_once exception: {exc}")
        _notify(L(30742).format(error=exc), error=True)
        return
    status = str(result.get("status") or "")
    if status == "disabled":
        if verbose:
            _show(30705, L(30804))
        else:
            _notify(L(30804), error=True)
        return
    if status == "no_session":
        if verbose:
            _show(30705, L(30708))
        else:
            _notify(L(30708), error=True)
        return
    if status == "busy":
        _notify(L(30750), error=True)
        return
    summary = L(30741).format(
        status=_emby_status_label(status),
        pushed=int(result.get("pushed") or 0),
        pending=int(result.get("pending") or 0),
        failed=int(result.get("failed") or 0),
    )
    LOG.info(
        "EMBY",
        f"sync result status={status} pushed={result.get('pushed')} pending={result.get('pending')}",
    )
    if verbose:
        state = mod.load_state()
        _show(30705, summary + "\n\n" + _emby_status_text(state))
    elif status == "ok":
        _notify(summary)
    else:
        _notify(summary, error=True)


def handle_emby_sync_command(_args=None):
    _emby_sync_and_show(True)


def handle_emby_status_command(_args=None):
    mod = _emby_module()
    state = mod.load_state()
    text = _emby_status_text(state)
    if not _emby_is_enabled():
        text += "\n\n" + L(30808)
    if mod.load_session() is None:
        text += "\n\n" + L(30708)
    _show(30706, text)


def _rules_detail(rules):
    lines = [L(30739)]
    mode_labels = {"auto": 30711, "strict": 30712, "off": 30713}
    for field, label_id in _RULE_FIELDS:
        if field == "mode":
            lines.append(f"{L(label_id)}：{L(mode_labels.get(rules.get('mode'), 30711))}")
            continue
        values = rules.get(field) or []
        if values:
            lines.append(f"{L(label_id)}：{' / '.join(values)}")
        else:
            lines.append(f"{L(label_id)}：（—）")
    return "\n".join(lines)


def _save_rules(mod, rules):
    try:
        mod.save_rules(rules)
    except Exception as exc:  # noqa: BLE001 - 文件写入失败反馈 UI
        LOG.error("RULES", f"save_rules failed: {exc}")
        _notify(L(30740), error=True)
        return False
    _notify(L(30720))
    return True


def menu_emby_rules():
    mod = _rules_module()
    items = [
        L(30724),
        L(30710),
        L(30714),
        L(30715),
        L(30716),
        L(30717),
        L(30735),
        L(30736),
        L(30718),
        L(30721),
        L(30739),
    ]
    while True:
        rules = mod.load_rules()
        idx = xbmcgui.Dialog().select(L(30709), items)
        LOG.info("RULES", f"menu select idx={idx}")
        if idx < 0:
            return
        if idx == 0:
            _show(30724, _rules_detail(rules))
        elif idx == 1:
            modes = ["auto", "strict", "off"]
            labels = [L(30711), L(30712), L(30713)]
            current = modes.index(rules.get("mode")) if rules.get("mode") in modes else 0
            choice = xbmcgui.Dialog().select(L(30710), labels, preselect=current)
            if 0 <= choice < len(modes):
                rules["mode"] = modes[choice]
                _save_rules(mod, rules)
        elif 2 <= idx <= 7:
            field, label_id = _RULE_ADD_ITEMS[idx - 2]
            value = _keyboard_input(L(label_id))
            if value is None:
                continue
            try:
                rules = mod.add_rule(rules, field, value)
            except ValueError as exc:
                LOG.warn("RULES", f"add invalid field={field}: {exc}")
                _notify(L(30723), error=True)
                continue
            _save_rules(mod, rules)
        elif idx == 8:
            entries = []
            for field, label_id in _RULE_FIELDS:
                if field == "mode":
                    continue
                for rule_idx, value in enumerate(rules.get(field) or []):
                    entries.append((field, rule_idx, f"{L(label_id)}：{value}"))
            if not entries:
                _notify(L(30722), error=True)
                continue
            choice = xbmcgui.Dialog().select(
                L(30718), [label for _field, _rule_idx, label in entries]
            )
            if 0 <= choice < len(entries):
                field, rule_idx, _label = entries[choice]
                rules = mod.remove_rule(rules, field, rule_idx)
                _save_rules(mod, rules)
        elif idx == 9:
            if xbmcgui.Dialog().yesno(L(30721), L(30739)):
                _save_rules(mod, mod.default_rules())
        elif idx == 10:
            _show(30739, L(30739))


def handle_emby_menu_command(_args=None):
    mod = _emby_module()
    while True:
        state = mod.load_state()
        status_line = L(30748).format(status=_emby_status_label(state.get("last_result") or ""))
        items = [status_line, L(30705), L(30709)]
        idx = xbmcgui.Dialog().select(L(30704), items)
        LOG.info("EMBY", f"menu select idx={idx}")
        if idx < 0:
            return
        if idx == 0:
            handle_emby_status_command()
        elif idx == 1:
            _emby_sync_and_show(True)
        elif idx == 2:
            menu_emby_rules()


def _pm_format_entry(key, entry):
    audio = entry.get("audio") if isinstance(entry.get("audio"), dict) else {}
    audio_label = audio.get("language") or audio.get("name") or "?"
    if entry.get("subtitle_enabled"):
        subtitle = entry.get("subtitle") if isinstance(entry.get("subtitle"), dict) else {}
        sub_label = subtitle.get("language") or subtitle.get("name") or "ON"
    else:
        sub_label = "OFF"
    title = str(entry.get("title") or key)
    return (
        f"{title}\n  AUDIO: {audio_label}  SUB: {sub_label}  "
        f"AD: {float(entry.get('audio_delay') or 0):+.2f}s  "
        f"SD: {float(entry.get('subtitle_delay') or 0):+.2f}s"
    )


def _pm_sorted_items(state):
    items = state.get("items") if isinstance(state.get("items"), dict) else {}
    return sorted(
        items.items(), key=lambda kv: int((kv[1] or {}).get("updated") or 0), reverse=True
    )


def menu_player_memory():
    mod = _player_memory_module()
    while True:
        state = mod.load_state()
        enabled = bool(state.get("enabled", True))
        count = len(state.get("items") or {})
        toggle_label = L(30728) if enabled else L(30727)
        items = [toggle_label, L(30729), L(30730), L(30731)]
        heading = L(30726).format(state=L(30737) if enabled else L(30738), count=count)
        idx = xbmcgui.Dialog().select(heading, items)
        LOG.info("PMEM", f"menu select idx={idx}")
        if idx < 0:
            return
        if idx == 0:
            state["enabled"] = not enabled
            try:
                mod.save_state(state)
            except OSError as exc:
                LOG.error("PMEM", f"save enabled failed: {exc}")
                _notify(L(30757), error=True)
                continue
            _notify(L(30737) if state["enabled"] else L(30738))
        elif idx == 1:
            ordered = _pm_sorted_items(state)
            if not ordered:
                _notify(L(30732), error=True)
                continue
            text = "\n\n".join(_pm_format_entry(key, entry) for key, entry in ordered[:100])
            _show(30725, text)
        elif idx == 2:
            ordered = _pm_sorted_items(state)
            if not ordered:
                _notify(L(30732), error=True)
                continue
            labels = [str((entry or {}).get("title") or key) for key, entry in ordered]
            choice = xbmcgui.Dialog().select(L(30730), labels)
            if 0 <= choice < len(ordered):
                key = ordered[choice][0]
                removed = mod.clear_items(state, [key])
                try:
                    mod.save_state(state)
                except OSError as exc:
                    LOG.error("PMEM", f"save remove failed: {exc}")
                    _notify(L(30757), error=True)
                    continue
                if removed:
                    _notify(L(30734).format(count=removed))
        elif idx == 3:
            count = len(state.get("items") or {})
            if count == 0:
                _notify(L(30732), error=True)
                continue
            if xbmcgui.Dialog().yesno(L(30731), L(30733).format(count=count)):
                removed = mod.clear_items(state)
                try:
                    mod.save_state(state)
                except OSError as exc:
                    LOG.error("PMEM", f"save clear failed: {exc}")
                    _notify(L(30757), error=True)
                    continue
                _notify(L(30734).format(count=removed))


def menu_advanced():
    """高级 → 硬件探测（USB VFD 为主；ESS DAC 本机无硬件）。"""
    items = [L(30400), L(30401)]  # 硬件探测/USB VFD 状态
    while True:
        idx = xbmcgui.Dialog().select(L(30103), items)  # 高级
        LOG.info("NAV", f"高级菜单选择 idx={idx}")
        if idx < 0:
            return
        if idx == 0:
            ok, out = _run("ess", ["--probe"])
            _show(30400, out if ok else "[ess] " + out)
        elif idx == 1:
            ok, out = _run("ess", ["--has", "usb_vfd"])
            state = L(30403) if ok else L(30404)
            _show(30401, f"{L(30402)}: {state}")


# [R124] 播放页导航：剧集上一集/下一集 + 返回电影/连续剧页。
# 背景：
#   1) Kodi 21 从「视频信息」对话框点播放时，若 videoplayer.autoplaynextitem 未包含
#      episodes，Kodi 只把当前单集放进 TYPE_NONE 单曲播放列表，PlayerControl(Next)
#      实际落到「下一章节」，无法切下一集；这里用本地视频库按 (season, episode)
#      排序后直接 Player.Open 目标 episodeid，不依赖该设置和播放列表长度。
#   2) 全屏播放按返回键由 keymap 转到 back 命令，停止播放后按片源类型/上次入口
#      回到电影库或剧集库，并同步 media.root 供 MyVideoNav 标题与主页高亮使用。
PLAYBACK_COMMANDS = ("next", "prev", "back", "stop", "osdback", "episodes")
# [R156] 遥控连按保护：keymap/OSD 的每个按键都会 RunScript 新起一个插件实例。
# 无保护时快速连按会并发执行 Player.Stop/Player.Open/Dialog.Close/ReplaceWindow，
# 造成脚本堆积、窗口切换竞态甚至 Kodi 界面卡死。用跨进程 flock 单实例锁 + 同类
# 命令短时间内防抖，超出的连按直接丢弃；锁只覆盖单条短命令，不阻塞正常操作。
_PLAYBACK_LOCK_DIR = os.environ.get("DUNE_CONTROL_LOCK_DIR") or state_store.temp_dir()
_PLAYBACK_LOCK_PATH = os.path.join(_PLAYBACK_LOCK_DIR, "dune-control-playback.lock")
_PLAYBACK_COOLDOWNS = {
    "next": 0.15,
    "prev": 0.15,
    "back": 0.30,
    "stop": 0.30,
    "osdback": 0.25,
    "episodes": 0.30,
    "favorite": 0.35,
}
HOME_WINDOW_ID = 10000
# 更多浮层/画质二级浮层内的控件 ID（R125）：这些控件有焦点时按返回只收浮层，不关 OSD。
OSD_MAIN_FOCUS_ID = "70002"
OSD_QUALITY_ROW_ID = "70013"
OSD_QUALITY_IDS = ("70031", "70032", "70033")
OSD_PANEL_IDS = (
    "70046",
    "70010",
    "70027",
    "70021",
    "70028",
    "70018",
    "70012",
    "70041",
    "70019",
    "70020",
    OSD_QUALITY_ROW_ID,
    "70023",
    "70024",
    "70025",
    "70026",
)
PLAYBACK_NAV_ROOTS = {
    "movies": "videodb://movies/titles/",
    "tvshows": "videodb://tvshows/titles/",
}


def _safe_int(value, default=-1):
    """把 Kodi InfoLabel/JSON 值转 int；坏值返回默认值，不让遥控键崩脚本。"""
    try:
        return int(str(value).strip())
    except (TypeError, ValueError):
        return default


def _playback_root_name():
    """按正在播放的内容判电影/连续剧页；无标签时回退到皮肤记住的入口。"""
    if xbmc.getCondVisibility("VideoPlayer.Content(episodes)"):
        return "tvshows"
    if xbmc.getCondVisibility("VideoPlayer.Content(movies)"):
        return "movies"
    if xbmc.getCondVisibility("String.IsEqual(Window(home).Property(media.root),tvshows)"):
        return "tvshows"
    return "movies"


def _playback_stop(action="back"):
    """停播并回电影/连续剧库；back（返回键）与 stop（更多浮层停止键）共用。"""
    root = _playback_root_name()
    target = PLAYBACK_NAV_ROOTS[root]
    LOG.info("PLAYBACK", f"{action} start root={root} target={target}")
    if xbmc.getCondVisibility("Player.HasVideo"):
        data = _rpc("Player.Stop", {"playerid": 1})
        if "error" in data:
            LOG.warn("PLAYBACK", f"Player.Stop error={data.get('error')}")
    # 等全屏关闭/播放器释放，再切页面；最多等 2 秒，不无限阻塞。
    for _ in range(20):
        if not xbmc.getCondVisibility("Window.IsActive(fullscreenvideo) | Player.HasVideo"):
            break
        xbmc.sleep(100)
    else:
        LOG.warn("PLAYBACK", f"{action} player still active after 2s, continue navigation")
    # [R156] 改用 Home 窗口内存属性（Window(10000)）记录 media.root/home.section。
    # 旧实现 Skin.SetString 每次都会同步 Save() 整个 guisettings.xml 到 /storage，
    # 快速操作时与键鼠事件竞争慢盘 I/O，正是 UI 卡顿/无响应的主要来源之一。
    try:
        home = xbmcgui.Window(HOME_WINDOW_ID)
        home.setProperty("media.root", root)
        home.setProperty("home.section", root)
    except Exception as exc:  # noqa: BLE001
        LOG.warn("PLAYBACK", f"{action} set Home window property failed: {exc}")
    if xbmc.getCondVisibility("Window.IsActive(home)"):
        xbmc.executebuiltin(f"ActivateWindow(Videos,{target},return)")
    else:
        # 停播如已由 Kodi 回到 Videos，ReplaceWindow 保持历史 [Home, Videos]；
        # 如从插件窗/其他页进来，也把中间页替换成目标库，返回键再回主页。
        xbmc.executebuiltin(f"ReplaceWindow(Videos,{target})")
    LOG.info("PLAYBACK", f"{action} done root={root}")


def _playback_back():
    """全屏返回：停播后回电影/连续剧库；已在主页时压栈，避免 Back 退出 Kodi。"""
    _playback_stop("back")


def _playback_stop_button():
    """更多浮层「停止」：停播后与返回键一致回电影/连续剧库（电影/连续剧统一）。"""
    _playback_stop("stop")


def _playback_playlist_step(delta):
    """有现成多曲播放列表时退回 Kodi 原生切项（兼容插件自己建队列的场景）。"""
    if xbmc.getCondVisibility("Integer.IsGreater(Playlist.Length(video),1)"):
        xbmc.executebuiltin("PlayerControl(Next)" if delta > 0 else "PlayerControl(Previous)")
        return True
    return False


def _playback_step(delta):
    """切上一集/下一集；delta=-1 上一集，+1 下一集。返回是否已发起播放。

    也供全屏 remote 的 skipplus/skipminus 复用：非剧集直接走 Kodi 原生 Next/Prev
    （电影仍是下一章节/快进语义），不破坏原遥控行为。
    """
    is_episode = xbmc.getCondVisibility("VideoPlayer.Content(episodes)") or (
        _safe_int(xbmc.getInfoLabel("VideoPlayer.TVShowDBID")) >= 0
    )
    if not is_episode:
        xbmc.executebuiltin("PlayerControl(Next)" if delta > 0 else "PlayerControl(Previous)")
        return True
    tvshowid = _safe_int(xbmc.getInfoLabel("VideoPlayer.TVShowDBID"))
    episodeid = _safe_int(xbmc.getInfoLabel("VideoPlayer.DBID"))
    season = _safe_int(xbmc.getInfoLabel("VideoPlayer.Season"))
    episode = _safe_int(xbmc.getInfoLabel("VideoPlayer.Episode"))
    if tvshowid < 0 or episodeid < 0:
        LOG.warn("PLAYBACK", f"missing ids tvshowid={tvshowid} episodeid={episodeid}")
        if _playback_playlist_step(delta):
            return True
        _notify(L(30623), error=True)
        return False
    data = _rpc(
        "VideoLibrary.GetEpisodes",
        {
            "tvshowid": tvshowid,
            "properties": ["season", "episode", "title"],
        },
    )
    result = data.get("result") if isinstance(data, dict) else None
    episodes = (result or {}).get("episodes") if isinstance(result, dict) else None
    if "error" in data or not isinstance(episodes, list):
        LOG.warn("PLAYBACK", f"GetEpisodes failed tvshowid={tvshowid} resp={data}")
        if _playback_playlist_step(delta):
            return True
        _notify(L(30623), error=True)
        return False
    episodes = sorted(
        episodes,
        key=lambda e: (
            _safe_int(e.get("season"), 0),
            _safe_int(e.get("episode"), 0),
            _safe_int(e.get("episodeid"), 0),
        ),
    )
    idx = -1
    for i, item in enumerate(episodes):
        if _safe_int(item.get("episodeid")) == episodeid:
            idx = i
            break
    if idx < 0 and season >= 0 and episode >= 0:
        for i, item in enumerate(episodes):
            if (
                _safe_int(item.get("season")) == season
                and _safe_int(item.get("episode")) == episode
            ):
                idx = i
                break
    if idx < 0:
        LOG.warn("PLAYBACK", f"current episode not in library episodeid={episodeid}")
        if _playback_playlist_step(delta):
            return True
        _notify(L(30623), error=True)
        return False
    new_idx = idx + delta
    if new_idx < 0:
        _notify(L(30621), error=True)
        return False
    if new_idx >= len(episodes):
        _notify(L(30620), error=True)
        return False
    target_id = _safe_int(episodes[new_idx].get("episodeid"))
    if target_id < 0:
        _notify(L(30623), error=True)
        return False
    xbmc.executebuiltin("Dialog.Close(all,true)")
    xbmc.sleep(120)
    res = _rpc("Player.Open", {"item": {"episodeid": target_id}})
    if "error" in res or res.get("result") is None:
        LOG.warn("PLAYBACK", f"Player.Open failed id={target_id} resp={res}")
        _notify(L(30623), error=True)
        return False
    LOG.info(
        "PLAYBACK",
        f"step delta={delta} idx={idx}->{new_idx} episodeid={target_id}/{len(episodes)}",
    )
    return True


def _playback_osd_back():
    """OSD 打开时返回键逐级返回：画质子层→更多菜单→OSD 主栏→关 OSD；纯播放再返回才退播。

    keymap 仅在 VideoOSD 窗口生效：
    - 焦点在画质三档(70031..70033)：只收起画质子面板，焦点回「更多」浮层的画质行(70013)；
    - 焦点在「更多」其他行：收起更多浮层，焦点回 OSD 主栏播放暂停键(70002)；
    - 焦点已在 OSD 主栏：关闭全部 OSD 模态窗，保持播放；全屏纯净态再返回才由 back 停播回库。
    """
    for cid in OSD_QUALITY_IDS:
        if xbmc.getCondVisibility(f"Control.HasFocus({cid})"):
            LOG.info("PLAYBACK", f"osdback close quality subpanel focus={cid}")
            xbmc.executebuiltin(f"SetFocus({OSD_QUALITY_ROW_ID})")
            return True
    for cid in OSD_PANEL_IDS:
        if xbmc.getCondVisibility(f"Control.HasFocus({cid})"):
            LOG.info("PLAYBACK", f"osdback close more panel focus={cid}")
            xbmc.executebuiltin(f"SetFocus({OSD_MAIN_FOCUS_ID})")
            return True
    LOG.info("PLAYBACK", "osdback close osd")
    xbmc.executebuiltin("Dialog.Close(all,true)")
    return True


def _playback_episodes():
    """剧集选集抽屉（规格 v2.1）：列出当前剧集全部集，选择后直接 Player.Open。"""
    tvshowid = _safe_int(xbmc.getInfoLabel("VideoPlayer.TVShowDBID"))
    episodeid = _safe_int(xbmc.getInfoLabel("VideoPlayer.DBID"))
    season = _safe_int(xbmc.getInfoLabel("VideoPlayer.Season"))
    episode = _safe_int(xbmc.getInfoLabel("VideoPlayer.Episode"))
    if tvshowid < 0:
        _notify(L(30622), error=True)
        return False
    data = _rpc(
        "VideoLibrary.GetEpisodes",
        {
            "tvshowid": tvshowid,
            "properties": ["season", "episode", "title"],
        },
    )
    result = data.get("result") if isinstance(data, dict) else None
    episodes = (result or {}).get("episodes") if isinstance(result, dict) else None
    if "error" in data or not isinstance(episodes, list) or not episodes:
        LOG.warn("PLAYBACK", f"GetEpisodes failed tvshowid={tvshowid} resp={data}")
        _notify(L(30623), error=True)
        return False
    episodes = sorted(
        episodes,
        key=lambda e: (
            _safe_int(e.get("season"), 0),
            _safe_int(e.get("episode"), 0),
            _safe_int(e.get("episodeid"), 0),
        ),
    )
    labels = []
    preselect = -1
    for i, item in enumerate(episodes):
        s = _safe_int(item.get("season"), 0)
        ep = _safe_int(item.get("episode"), 0)
        title = str(item.get("title") or "").strip()
        labels.append(f"S{s:02d}E{ep:02d}  {title}".strip())
        if preselect < 0 and (
            _safe_int(item.get("episodeid")) == episodeid or (s == season and ep == episode)
        ):
            preselect = i
    show_title = xbmc.getInfoLabel("VideoPlayer.TVShowTitle").strip()
    heading = f"{show_title} · {L(30624)}" if show_title else L(30624)
    xbmc.executebuiltin("Dialog.Close(all,true)")
    xbmc.sleep(120)
    try:
        choice = xbmcgui.Dialog().select(heading, labels, preselect=preselect)
    except TypeError:
        choice = xbmcgui.Dialog().select(heading, labels)
    if choice is None or choice < 0 or choice >= len(episodes):
        LOG.info("PLAYBACK", f"episodes picker cancelled choice={choice}")
        return False
    target_id = _safe_int(episodes[choice].get("episodeid"))
    if target_id < 0:
        _notify(L(30623), error=True)
        return False
    res = _rpc("Player.Open", {"item": {"episodeid": target_id}})
    if "error" in res or res.get("result") is None:
        LOG.warn("PLAYBACK", f"Player.Open failed id={target_id} resp={res}")
        _notify(L(30623), error=True)
        return False
    LOG.info("PLAYBACK", f"episodes pick {preselect}->{choice} id={target_id}")
    return True


FAVORITE_COMMAND = "favorite"


def _favorite_thumb(art):
    if not isinstance(art, dict):
        return ""
    return art.get("poster") or art.get("fanart") or art.get("thumb") or ""


def _favorite_video_details(dbtype, dbid):
    """按 DBType/DBID 取真实文件路径、标题与海报；失败返回空字典。"""
    if dbid < 0:
        return {}
    if dbtype == "movie":
        method, params, key = "VideoLibrary.GetMovieDetails", {"movieid": dbid}, "moviedetails"
    elif dbtype == "episode":
        method, params, key = (
            "VideoLibrary.GetEpisodeDetails",
            {"episodeid": dbid},
            "episodedetails",
        )
    else:
        return {}
    params["properties"] = ["file", "title", "art"]
    data = _rpc(method, params)
    return (data.get("result") or {}).get(key) or {}


def _resolve_favorite_target(args):
    """把详情页传入的 InfoLabel 解析成 Favourites.AddFavourite 的目标。

    args: dbtype, dbid, tvshowid, season, filenameandpath, label
    - 电影/单集：用视频库真实文件路径，按 media 收藏（与原生右键收藏一致，点击即播）；
    - 剧集/季：用 videodb 路径，按 window(videos) 收藏（点击打开对应列表）；
    - 插件项/缺库信息：回退文件名路径或 videodb 路径，仍不可用则拒绝。
    """
    dbtype = (args[0] if len(args) > 0 else "").strip().lower()
    dbid = _safe_int(args[1] if len(args) > 1 else "")
    tvshowid = _safe_int(args[2] if len(args) > 2 else "")
    season = _safe_int(args[3] if len(args) > 3 else "")
    path = (args[4] if len(args) > 4 else "").strip()
    label = (args[5] if len(args) > 5 else "").strip()
    thumb = ""

    details = _favorite_video_details(dbtype, dbid)
    if details:
        path = (details.get("file") or path).strip()
        label = (details.get("title") or label).strip()
        thumb = _favorite_thumb(details.get("art") or {})

    if dbtype in ("tvshow", "season"):
        target_path = ""
        show = {}
        if dbtype == "tvshow" and dbid >= 0:
            target_path = f"videodb://tvshows/titles/{dbid}/?tvshowid={dbid}"
            data = _rpc(
                "VideoLibrary.GetTVShowDetails", {"tvshowid": dbid, "properties": ["title", "art"]}
            )
            show = (data.get("result") or {}).get("tvshowdetails") or {}
            label = (show.get("title") or label).strip()
        elif tvshowid >= 0 and season >= 0:
            target_path = f"videodb://tvshows/titles/{tvshowid}/{season}/?tvshowid={tvshowid}"
            data = _rpc(
                "VideoLibrary.GetTVShowDetails",
                {"tvshowid": tvshowid, "properties": ["title", "art"]},
            )
            show = (data.get("result") or {}).get("tvshowdetails") or {}
            show_title = (show.get("title") or label).strip()
            label = f"{show_title} S{season:02d}" if show_title else f"S{season:02d}"
        if target_path:
            thumb = _favorite_thumb(show.get("art") or {})
            return {
                "type": "window",
                "window": "videos",
                "path": target_path,
                "title": label or target_path,
                "thumbnail": thumb,
            }

    if path:
        if path.startswith("videodb://"):
            return {
                "type": "window",
                "window": "videos",
                "path": path,
                "title": label or path,
                "thumbnail": thumb,
            }
        title = label or os.path.basename(path.rstrip("/")) or path
        return {"type": "media", "path": path, "title": title, "thumbnail": thumb}
    return None


def _favorite_exists(target):
    """探测目标是否已在收藏夹：True/False；RPC 失败返回 None（不谎报状态）。"""
    data = _rpc(
        "Favourites.GetFavourites",
        {"type": target["type"], "properties": ["path", "window", "windowparameter"]},
    )
    result = data.get("result")
    if "error" in data or not isinstance(result, dict):
        return None
    for fav in result.get("favourites") or []:
        if target["type"] == "media":
            if fav.get("path") == target["path"]:
                return True
        else:
            if (fav.get("window") or "").lower() == target["window"].lower() and fav.get(
                "windowparameter"
            ) == target["path"]:
                return True
    return False


def _toggle_video_favorite(args):
    """R186：详情页心形按钮 -> 真正加入/移出 Kodi 收藏夹，并给出结果通知。"""
    target = _resolve_favorite_target(args)
    if not target:
        LOG.warn("FAVORITE", f"无法解析收藏目标 args={list(args)}")
        _notify(L(30632), error=True)
        return False
    existed = _favorite_exists(target)
    params = {"type": target["type"], "title": target["title"]}
    if target["thumbnail"]:
        params["thumbnail"] = target["thumbnail"]
    if target["type"] == "media":
        params["path"] = target["path"]
    else:
        params["window"] = target["window"]
        params["windowparameter"] = target["path"]
    LOG.info(
        "FAVORITE",
        f"toggle type={target['type']} title={target['title']!r} "
        f"path={target['path']!r} existed={existed}",
    )
    data = _rpc("Favourites.AddFavourite", params)
    if "error" in data or data.get("result") != "OK":
        LOG.warn("FAVORITE", f"AddFavourite failed: {data}")
        _notify(L(30632), error=True)
        return False
    if existed is True:
        _notify(L(30631))
    elif existed is False:
        _notify(L(30630))
    else:
        _notify(L(30633))
    return True


def handle_favorite_command(args):
    """详情页收藏按钮命令入口：沿用播放命令的跨进程锁，防止连按重复切换。"""
    slot = _acquire_playback_slot(FAVORITE_COMMAND)
    if slot is None:
        return True
    try:
        return _toggle_video_favorite(args)
    finally:
        _release_playback_slot(slot)


def _acquire_playback_slot(cmd):
    """获取跨进程播放命令槽位；并发/连按返回 None（丢弃本次）。

    锁文件内容只保存“最近一次真正执行的命令 + monotonic 秒”，方便对同类
    命令做短防抖，避免连按把重复的 back/stop/next 排进执行队列。
    """
    try:
        fd = os.open(_PLAYBACK_LOCK_PATH, os.O_CREAT | os.O_RDWR, 0o600)
    except OSError:
        return None
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        os.close(fd)
        return None
    now = time.monotonic()
    try:
        os.lseek(fd, 0, os.SEEK_SET)
        raw = os.read(fd, 128).decode("ascii", "ignore").strip().split()
        if len(raw) == 2 and raw[0] == cmd:
            last = float(raw[1])
            cooldown = _PLAYBACK_COOLDOWNS.get(cmd, 0.25)
            # 允许微秒级取整误差（旧实现 .3f 会向上进位，now-last 可能为 -0.0003）
            if -1.0 <= now - last < cooldown:
                os.close(fd)
                return None
    except Exception:  # noqa: BLE001 - 损坏状态文件按首次执行处理
        pass
    try:
        os.lseek(fd, 0, os.SEEK_SET)
        os.ftruncate(fd, 0)
        os.write(fd, f"{cmd} {now:.6f}\n".encode("ascii"))
    except OSError:
        pass
    return fd


def _release_playback_slot(fd):
    if fd is None:
        return
    try:
        fcntl.flock(fd, fcntl.LOCK_UN)
    except OSError:
        pass
    try:
        os.close(fd)
    except OSError:
        pass


def handle_playback_command(command):
    """处理 keymap/OSD 触发的单次播放导航命令（带跨进程互斥与防抖）。"""
    cmd = (command or "").strip().lower()
    if cmd not in PLAYBACK_COMMANDS:
        return False
    slot = _acquire_playback_slot(cmd)
    if slot is None:
        # 重入/连按：直接消费掉这次 key 事件，不再叠加第二套窗口/播放器动作；
        # 也刻意不写日志，避免连按被丢弃时反而产生额外落盘。
        return True
    try:
        LOG.info("PLAYBACK", f"command={cmd}")
        if cmd == "back":
            _playback_back()
            return True
        if cmd == "stop":
            _playback_stop_button()
            return True
        if cmd == "osdback":
            return _playback_osd_back()
        if cmd == "episodes":
            return _playback_episodes()
        if cmd == "next":
            return _playback_step(1)
        if cmd == "prev":
            return _playback_step(-1)
        return False
    finally:
        _release_playback_slot(slot)


def _slot_current_index(slot):
    """返回当前槽位值在 SLOT_OPTIONS 中的序号；未知/为空返回 -1。"""
    cond = getattr(xbmc, "getCondVisibility", None)
    if not callable(cond):
        return -1
    for idx, (value, _label_id) in enumerate(SLOT_OPTIONS):
        try:
            if cond(f"String.IsEqual(Skin.String(home.slot{slot}),{value})"):
                return idx
        except Exception:  # noqa: BLE001 - 条件接口异常时按未选中处理
            return -1
    return -1


def handle_slot_command(args):
    """皮肤设置调用：弹出原生选择框替换指定底部导航槽位（1..7）。"""
    try:
        slot = int(args[0]) if args else 0
    except (TypeError, ValueError):
        slot = 0
    if slot < 1 or slot > 7:
        LOG.warn("SLOT", f"invalid slot args={args!r}")
        return False
    current = _slot_current_index(slot)
    items = []
    for idx, (_value, label_id) in enumerate(SLOT_OPTIONS):
        label = L(label_id)
        if idx == current:
            label = f"{label} {L(30005)}"
        items.append(label)
    heading = f"{L(30640)} {slot}"
    idx = xbmcgui.Dialog().select(heading, items, preselect=current)
    if idx < 0 or idx >= len(SLOT_OPTIONS):
        LOG.info("SLOT", f"slot={slot} cancelled")
        return True
    value = SLOT_OPTIONS[idx][0]
    xbmc.executebuiltin(f"Skin.SetString(home.slot{slot},{value})")
    LOG.info("SLOT", f"slot={slot} selected={value} prev={current}")
    return True


# [R208] P2：系统运维与可观测（诊断包 / FastVFS / 存储 USB 录像 / SMB NFS 挂载 / 仅清皮肤设置）。
OPS_COMMAND = "ops"


def _ops_module():
    """延迟导入，避免离线单测 mock 时受牵连。"""
    import ops_tools  # pylint: disable=import-error,import-outside-toplevel

    return ops_tools


def _ops_root():
    return os.environ.get("DUNE_STORAGE_ROOT") or "/storage"


def _ops_ask(title_id, default=""):
    """读取文本输入，返回 None 表示取消。"""
    return _keyboard_input(L(title_id), default)


def _ops_error(exc):
    detail = str(exc) or exc.__class__.__name__
    LOG.warn("OPS", detail)
    _show(30783, L(30783).format(detail=detail))


def _ops_export_diagnostics():
    ops = _ops_module()
    _notify(L(30760))
    try:
        result = ops.export_diagnostics(_ops_root())
    except Exception as exc:  # noqa: BLE001 - 菜单必须兜底
        _ops_error(exc)
        return
    text = L(30761).format(
        path=result["path"],
        size=ops.human_size(result["bytes"]),
        files=result["files"],
    )
    text += "\n" + L(30798).format(status=result.get("selftest", "unknown"))
    _show(30759, text)


def _ops_fastvfs_menu():
    ops = _ops_module()
    try:
        stats = ops.fastvfs_stats(_ops_root())
    except Exception as exc:  # noqa: BLE001
        _ops_error(exc)
        return
    _show(30763, ops.format_fastvfs_report(stats))
    if not xbmcgui.Dialog().yesno(L(30764), L(30765)):
        return
    try:
        ops.restart_kodi()
    except Exception as exc:  # noqa: BLE001
        _ops_error(exc)
        return
    _notify(L(30766))


def _ops_storage_report():
    ops = _ops_module()
    root = _ops_root()
    paths = [root, os.path.join(root, "recordings")]
    mounts_dir = os.path.join(root, "mounts")
    if os.path.isdir(mounts_dir):
        for name in sorted(os.listdir(mounts_dir)):
            paths.append(os.path.join(mounts_dir, name))
    text = ops.format_disk_report(ops.disk_snapshot(paths))
    text += "\n\n" + ops.format_usb_report(ops.usb_storage_snapshot())
    _show(30767, text)


def _ops_recordings_menu():
    ops = _ops_module()
    root = os.environ.get("DUNE_RECORDINGS_DIR") or os.path.join(_ops_root(), "recordings")
    while True:
        try:
            info = ops.recordings_snapshot(root)
        except Exception as exc:  # noqa: BLE001
            _ops_error(exc)
            return
        if not info["files"]:
            _show(30768, ops.format_recordings_report(info))
            return
        labels = [
            "{}  {}".format(ops.human_size(item["bytes"]), os.path.basename(item["path"]))
            for item in info["files"]
        ]
        labels.append(L(30005))
        idx = xbmcgui.Dialog().select(L(30768), labels)
        LOG.info("OPS", f"录制菜单选择 idx={idx}")
        if idx < 0:
            return
        if idx == len(info["files"]):
            _show(30768, ops.format_recordings_report(info))
            continue
        chosen = info["files"][idx]
        confirm = L(30800).format(
            name=os.path.basename(chosen["path"]), size=ops.human_size(chosen["bytes"])
        )
        if not xbmcgui.Dialog().yesno(L(30768), confirm):
            continue
        try:
            freed = ops.delete_recording(chosen["path"], root)
        except Exception as exc:  # noqa: BLE001
            _ops_error(exc)
            continue
        _notify(L(30792).format(name=os.path.basename(chosen["path"]), size=ops.human_size(freed)))


def _ops_mounts_report(mounts):
    if not mounts:
        return L(30770)
    return "\n".join(
        "{} [{}] {} → {}".format(item["name"], item["type"], item["what"], item["where"])
        for item in mounts
    )


def _ops_add_mount(kind):
    ops = _ops_module()
    root = _ops_root()
    name = _ops_ask(30775)
    if name is None:
        return
    host = _ops_ask(30776)
    if host is None:
        return
    share = _ops_ask(30777)
    if share is None:
        return
    username = ""
    password = ""
    domain = ""
    if kind == "smb":
        username = _ops_ask(30778)
        if username is None:
            return
        password = _keyboard_input(L(30779), "", hidden=True)
        if password is None:
            return
        domain = _keyboard_input(L(30780), "", hidden=False)
        if domain is None:
            return
    read_only = xbmcgui.Dialog().yesno(L(30781), L(30781))
    try:
        spec = ops.MountSpec(
            kind=kind,
            name=name,
            host=host,
            share=share,
            username=username,
            password=password,
            domain=domain,
            read_only=read_only,
        )
        result = ops.apply_mount(spec, root)
    except Exception as exc:  # noqa: BLE001
        _ops_error(exc)
        return
    LOG.info("OPS", f"挂载已添加 unit={result['unit']} where={result['where']}")
    _show(30782, L(30782).format(unit=result["unit"], where=result["where"]))


def _ops_speed_test(mounts):
    ops = _ops_module()
    labels = [item["where"] for item in mounts] + [L(30796)]
    if len(labels) == 1:
        idx = 0
    else:
        idx = xbmcgui.Dialog().select(L(30773), labels)
    if idx < 0:
        return
    if idx < len(mounts):
        path = mounts[idx]["where"]
    else:
        path = _ops_ask(30795, _ops_root())
        if path is None or not path.strip():
            return
    try:
        result = ops.speed_test(path.strip(), 16)
    except Exception as exc:  # noqa: BLE001
        _ops_error(exc)
        return
    _show(30785, L(30785).format(write=result["write_mb_s"], read=result["read_mb_s"]))


def _ops_delete_mount(mounts):
    ops = _ops_module()
    if not mounts:
        _notify(L(30770))
        return
    idx = xbmcgui.Dialog().select(L(30789), [item["name"] for item in mounts])
    if idx < 0:
        return
    name = mounts[idx]["name"]
    if not xbmcgui.Dialog().yesno(L(30774), L(30803).format(name=name)):
        return
    try:
        ops.remove_mount(name, _ops_root())
    except Exception as exc:  # noqa: BLE001
        _ops_error(exc)
        return
    _notify(L(30790).format(name=name))


def menu_ops_mounts():
    ops = _ops_module()
    items = [L(30802), L(30771), L(30772), L(30773), L(30774)]
    while True:
        idx = xbmcgui.Dialog().select(L(30769), items)
        LOG.info("NAV", f"网络挂载菜单选择 idx={idx}")
        if idx < 0:
            return
        try:
            mounts = ops.list_mounts(_ops_root())
        except Exception as exc:  # noqa: BLE001
            _ops_error(exc)
            continue
        if idx == 0:
            _show(30769, _ops_mounts_report(mounts))
        elif idx == 1:
            _ops_add_mount("smb")
        elif idx == 2:
            _ops_add_mount("nfs")
        elif idx == 3:
            _ops_speed_test(mounts)
        elif idx == 4:
            _ops_delete_mount(mounts)


def _ops_reset_skin():
    ops = _ops_module()
    if not xbmcgui.Dialog().yesno(L(30786), L(30787)):
        return
    try:
        plan = ops.schedule_skin_reset(_ops_root())
    except Exception as exc:  # noqa: BLE001
        _ops_error(exc)
        return
    backup = plan.get("backup") or "-"
    text = L(30788).format(backup=backup)
    if xbmcgui.Dialog().yesno(L(30786), text):
        try:
            ops.restart_kodi()
        except Exception as exc:  # noqa: BLE001
            _ops_error(exc)
            return
        _notify(L(30766))
    else:
        _show(30786, text)


def menu_ops():
    """P2 系统运维菜单：诊断包 / FastVFS / 存储 / 录像 / 网络挂载 / 重置皮肤。"""
    items = [L(30759), L(30764), L(30767), L(30768), L(30769), L(30786)]
    while True:
        idx = xbmcgui.Dialog().select(L(30758), items)
        LOG.info("NAV", f"系统运维菜单选择 idx={idx}")
        if idx < 0:
            return
        if idx == 0:
            _ops_export_diagnostics()
        elif idx == 1:
            _ops_fastvfs_menu()
        elif idx == 2:
            _ops_storage_report()
        elif idx == 3:
            _ops_recordings_menu()
        elif idx == 4:
            menu_ops_mounts()
        elif idx == 5:
            _ops_reset_skin()


def main():
    # 非交互命令（OSD 上一集/下一集、全屏返回 keymap）不弹主菜单。
    cmd = sys.argv[1].strip().lower() if len(sys.argv) > 1 else ""
    if cmd == SLOT_COMMAND:
        handle_slot_command(sys.argv[2:])
        return
    if cmd == BACKUP_COMMAND:
        menu_backup()
        return
    if cmd == OPS_COMMAND:
        menu_ops()
        return
    if cmd in PLAYBACK_COMMANDS:
        handle_playback_command(cmd)
        return
    if cmd == FAVORITE_COMMAND:
        handle_favorite_command(sys.argv[2:])
        return
    if cmd == LIVE_COMMAND:
        handle_live_command(sys.argv[2:])
        return
    if cmd == EMBY_TOGGLE_COMMAND:
        handle_emby_toggle_command(sys.argv[2:])
        return
    if cmd == EMBY_SYNC_COMMAND:
        handle_emby_sync_command(sys.argv[2:])
        return
    if cmd == EMBY_STATUS_COMMAND:
        handle_emby_status_command(sys.argv[2:])
        return
    if cmd == EMBY_RULES_COMMAND:
        menu_emby_rules()
        return
    if cmd == EMBY_MENU_COMMAND:
        handle_emby_menu_command(sys.argv[2:])
        return
    if cmd == PLAYER_MEMORY_COMMAND:
        menu_player_memory()
        return
    version = _addon.getAddonInfo("version")
    LOG.banner(version, extra=f"language={_addon.getLocalizedString(30000)!r}")
    # 顶层菜单：视频 / 音频 / 系统 / 高级（均使用 Kodi 原生对话框）
    top = [L(30101), L(30104), L(30102), L(30103)]
    idx = xbmcgui.Dialog().select(L(30000), top)
    LOG.info("NAV", f"顶层菜单选择 idx={idx}")
    if idx == 0:
        menu_picture()
    elif idx == 1:
        menu_audio()
    elif idx == 2:
        menu_system()
    elif idx == 3:
        menu_advanced()
    # [R276] 菜单对话框和脚本已收尾，最后再调度 Kodi 重启。
    if _DEFERRED_RESTART["pending"]:
        _finish_deferred_restart()


if __name__ == "__main__":
    main()
