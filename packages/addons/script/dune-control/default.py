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
"""

import os
import subprocess  # nosec B404 - 固定脚本+固定参数，无外部拼接

import xbmc
import xbmcaddon
import xbmcgui

_addon = xbmcaddon.Addon()
L = _addon.getLocalizedString

# 系统脚本根目录（dune-features 包安装位置）；插件内置目录作 fallback。
SYS_DIR = "/usr/lib/coreelec"
ADDON_DIR = _addon.getAddonInfo("path")

SCRIPTS = {
    "vxp": "vxp-engine.sh",
    "aipq": "aipq-engine.sh",
    "fp": "device-fingerprint.sh",
    "guard": "device-guard.sh",
    "ess": "ess-hw-detect.sh",
}

# 档位值 -> (中英 label id)。VXP 已改名 Picture Preset；off 亦可选。
VXP_PRESETS = [
    ("standard", 30200), ("movie", 30201), ("vivid", 30202),
    ("game", 30203), ("off", 30204),
]
AIPQ_PRESETS = [
    ("off", 30210), ("low", 30211), ("middle", 30212), ("high", 30213),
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
        return False, "[missing] {}".format(SCRIPTS[key])
    try:
        p = subprocess.Popen(  # nosec B603
            ["sh", path] + list(args),
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            universal_newlines=True,
        )
        out, _ = p.communicate(timeout=timeout)
        return p.returncode == 0, (out or "").strip()
    except Exception as exc:  # noqa: BLE001
        return False, str(exc)


def _notify(msg, error=False):
    icon = xbmcgui.NOTIFICATION_ERROR if error else xbmcgui.NOTIFICATION_INFO
    xbmcgui.Dialog().notification(L(30000), msg, icon=icon, time=4000)


def _show(title_id, text):
    xbmcgui.Dialog().textviewer(L(title_id), text or L(30006))


def _pick_apply(key, presets, cur_key, title_id):
    """列出档位 -> 选一个 -> --apply -> 通知结果。"""
    ok, cur = _run(key, ["--current"])
    current = (cur or "").strip() if ok else ""
    labels = ["{} [{}] {}".format(L(tid), "✓" if val == current else "",
                                  L(30005) if val == current else "")
              for val, tid in presets]
    idx = xbmcgui.Dialog().select(L(title_id), labels)
    if idx < 0:
        return
    val = presets[idx][0]
    ok, out = _run(key, ["--preset", val, "--apply"])
    _notify("{}: {} — {}".format(L(title_id), val,
                                 L(30003) if ok else L(30004)), error=not ok)
    xbmc.log("[dune-control] apply {} {} -> {} | {}".format(
        key, val, ok, (out or "").replace("\n", " ")[:200]), xbmc.LOGINFO)


def menu_picture():
    """视频 → 画质档位 / AI PQ / 画质节点探测。"""
    items = [L(30200), L(30220), L(30230), L(30231)]  # 画质档位/AI PQ/VXP探测/AI PQ探测
    while True:
        idx = xbmcgui.Dialog().select(L(30101), items)  # 视频
        if idx < 0:
            return
        if idx == 0:
            _pick_apply("vxp", VXP_PRESETS, "vxp", 30200)
        elif idx == 1:
            _pick_apply("aipq", AIPQ_PRESETS, "aipq", 30220)
        elif idx == 2:
            ok, out = _run("vxp", ["--probe"])
            _show(30230, out if ok else "[vxp] " + out)
        elif idx == 3:
            ok, out = _run("aipq", ["--probe"])
            _show(30231, out if ok else "[aipq] " + out)


def menu_system():
    """系统 → 设备指纹 / 绑定状态 / 重新注册。"""
    items = [L(30300), L(30301), L(30302)]  # 指纹/绑定状态/注册设备
    while True:
        idx = xbmcgui.Dialog().select(L(30102), items)  # 系统
        if idx < 0:
            return
        if idx == 0:
            ok, out = _run("fp", ["--probe"])
            _show(30300, out if ok else "[fp] " + out)
        elif idx == 1:
            ok, out = _run("guard", ["--status"])
            _show(30301, out if ok else "[guard] " + out)
        elif idx == 2:
            confirmed = xbmcgui.Dialog().yesno(L(30302), L(30303))
            if confirmed:
                ok, out = _run("guard", ["--enroll"])
                _notify(L(30304) if ok else L(30004), error=not ok)


def menu_advanced():
    """高级 → 硬件探测（USB VFD 为主；ESS DAC 本机无硬件）。"""
    items = [L(30400), L(30401)]  # 硬件探测/USB VFD 状态
    while True:
        idx = xbmcgui.Dialog().select(L(30103), items)  # 高级
        if idx < 0:
            return
        if idx == 0:
            ok, out = _run("ess", ["--probe"])
            _show(30400, out if ok else "[ess] " + out)
        elif idx == 1:
            ok, out = _run("ess", ["--has", "usb_vfd"])
            state = L(30403) if ok else L(30404)
            _show(30401, "{}: {}".format(L(30402), state))


def main():
    xbmc.log("[dune-control] start v{}".format(_addon.getAddonInfo("version")),
             xbmc.LOGINFO)
    # 顶层菜单：视频 / 系统 / 高级（均使用 Kodi 原生对话框）
    top = [L(30101), L(30102), L(30103)]
    idx = xbmcgui.Dialog().select(L(30000), top)
    if idx == 0:
        menu_picture()
    elif idx == 1:
        menu_system()
    elif idx == 2:
        menu_advanced()


if __name__ == "__main__":
    main()
