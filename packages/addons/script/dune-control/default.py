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
"""

import json
import os
import subprocess  # nosec B404 - 固定脚本+固定参数，无外部拼接

import dune_menu_log as LOG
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
}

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

# 档位值 -> (中英 label id)。VXP 已改名 Picture Preset；off 亦可选。
VXP_PRESETS = [
    ("standard", 30210),
    ("movie", 30201),
    ("vivid", 30202),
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
        )
        try:
            out, _ = p.communicate(timeout=timeout)
            ok = p.returncode == 0
        except subprocess.TimeoutExpired:
            # [R57 审计] 超时必须 kill + 回收，否则子进程与 stdout pipe fd 泄漏、
            # 累积僵尸进程；嵌入式设备长期运行会耗尽 fd。
            LOG.error("SCRIPT", f"[{key}] 超时 {timeout}s，终止子进程")
            p.kill()
            out, _ = p.communicate()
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


def _run_super(args, timeout=90):
    """运行只读 android-super.py features（Python 脚本，固定参数，不经过 shell）。"""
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
        )
        try:
            out, _ = p.communicate(timeout=timeout)
            ok = p.returncode == 0
        except subprocess.TimeoutExpired:
            LOG.error("SUPER", f"超时 {timeout}s，终止子进程")
            p.kill()
            out, _ = p.communicate()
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


def _setting_bool_get(setting):
    """读取布尔设置；RPC 失败/缺 result/非布尔返回 None，供 UI 诚实报错。"""
    data = _rpc("Settings.GetSettingValue", {"setting": setting})
    result = data.get("result")
    if not isinstance(result, dict) or "value" not in result:
        return None
    value = result.get("value")
    if isinstance(value, bool):
        return value
    if isinstance(value, str):
        token = value.strip().lower()
        if token in ("true", "1", "yes"):
            return True
        if token in ("false", "0", "no"):
            return False
    return None


def _setting_bool_set(setting, value):
    """写入布尔设置；与 _charset_set 同判据：无 error 且 result 非空才算成功。"""
    data = _rpc("Settings.SetSettingValue", {"setting": setting, "value": bool(value)})
    return "error" not in data and data.get("result") is not None


def _show(title_id, text):
    LOG.debug("SHOW", f"#{title_id} len={len(text or '')}")
    xbmcgui.Dialog().textviewer(L(title_id), text or L(30006))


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
    labels = [
        "{} [{}] {}".format(
            L(tid), "✓" if val == current_token else "", L(30005) if val == current_token else ""
        )
        for val, tid in presets
    ]
    idx = xbmcgui.Dialog().select(L(title_id), labels)
    if idx < 0:
        LOG.info("PICK", f"[{key}] 用户取消（未修改）")
        return
    val, label_id = presets[idx]
    ok, out = _run(key, ["--preset", val, "--apply"])
    LOG.info(
        "APPLY",
        f"[{key}] 应用档位 {val} -> {'成功' if ok else '失败'} | " f"{(out or '').strip()[:200]}",
    )
    _notify(f"{L(title_id)}: {L(label_id)} — {L(30003) if ok else L(30004)}", error=not ok)


def _pick_charset():
    """[R88] 字幕编码快捷切换：Read当前值 -> 勾选列表 -> SetSettingValue。"""
    current = _charset_get()
    LOG.info("CHARSET", f"当前字幕编码={current!r}")
    labels = [
        "{} [{}] {}".format(
            L(tid), "✓" if val == current else "", L(30005) if val == current else ""
        )
        for val, tid in CHARSETS
    ]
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
    if current is None:
        _notify(L(30004), error=True)
        return
    options = [(True, 30511), (False, 30512)]
    labels = [
        "{} [{}] {}".format(
            L(tid), "✓" if val == current else "", L(30005) if val == current else ""
        )
        for val, tid in options
    ]
    idx = xbmcgui.Dialog().select(L(30510), labels)
    if idx < 0:
        LOG.info("AUDIO", "用户取消（未修改）")
        return
    target, state_id = options[idx]
    if target == current:
        LOG.info("AUDIO", f"AC3 转码保持 {target}（无需写入）")
        return
    ok = _setting_bool_set(AUDIO_SETTING_AC3_TRANSCODE, target)
    LOG.info("AUDIO", f"设置 AC3 转码={target} -> {'成功' if ok else '失败'}")
    _notify(L(30513) % L(state_id) if ok else L(30004), error=not ok)


def menu_audio():
    """音频 → AC3 转码独立开关（Kodi 原生设置，不改 passthrough 策略）。"""
    items = [L(30510)]
    while True:
        idx = xbmcgui.Dialog().select(L(30104), items)  # 音频
        LOG.info("NAV", f"音频菜单选择 idx={idx}")
        if idx < 0:
            return
        if idx == 0:
            _pick_ac3_transcode()


def menu_picture():
    """视频 → 画质档位 / AI PQ / 画质节点探测。"""
    items = [
        L(30200),
        L(30220),
        L(30230),
        L(30231),
        L(30500),
    ]  # 画质档位/AI PQ/VXP探测/AI PQ探测/字幕编码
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


def menu_system():
    """系统 → 设备指纹 / 绑定状态 / 注册设备 / 清除注册 / 安卓分区特性。"""
    items = [L(30300), L(30301), L(30302), L(30306), L(30309)]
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


def main():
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


if __name__ == "__main__":
    main()
