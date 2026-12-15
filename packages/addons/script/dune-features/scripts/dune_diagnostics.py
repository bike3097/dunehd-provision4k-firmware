"""
[Aurora4Pro] Dune HD 一键诊断报告 (dune_diagnostics)
================================================================
用户后期遇到问题时，在设置里点一下「导出诊断日志」，本模块把：
  - 设备 / 系统 / 内核 / Kodi 版本
  - 当前皮肤、Dune 皮肤加载状态
  - Dolby Vision / VS10 关键 setting
  - Kodi 主日志中的 ERROR 与皮肤 / 插件相关行
  - 插件自身结构化日志（dune_logger）
汇总为一个可读文本，写到固定路径，方便用户一次性提供给我们排查。

落盘路径：/storage/dune-diagnostics.txt
可用环境变量 DUNE_DIAG_PATH 覆盖（便于离线 / mock 测试）。
任何失败都不外抛异常，返回可读的错误说明。
"""

import datetime
import os
import re
import subprocess

import dune_logger as LOG
import xbmc

DIAG_PATH_ENV = "DUNE_DIAG_PATH"
DEFAULT_DIAG_PATH = "/storage/dune-diagnostics.txt"

# Kodi 主日志中我们希望抓取的关键行（皮肤加载 / 插件 / 错误）
_LOG_PATTERNS = (
    re.compile(r"dune", re.IGNORECASE),
    re.compile(r"skin\.dunehd", re.IGNORECASE),
    re.compile(r"LoadSkin|CSkinInfo", re.IGNORECASE),
    re.compile(r"\bERROR\b", re.IGNORECASE),
    re.compile(r"DOLBY|dovi|vs10", re.IGNORECASE),
)


def _diag_path():
    return os.environ.get(DIAG_PATH_ENV) or DEFAULT_DIAG_PATH


def _sys(cmd, timeout=6):
    """仅执行本模块硬编码的固定只读命令。"""
    try:
        out = subprocess.check_output(
            cmd,
            shell=True,
            stderr=subprocess.STDOUT,  # nosec B602 - 固定命令
            universal_newlines=True,
            timeout=timeout,
        )
        return (out or "").strip()
    except Exception:  # noqa: BLE001
        return "(unavailable)"


def _rpc(method, params):
    import json

    payload = {"jsonrpc": "2.0", "method": method, "params": params, "id": 1}
    try:
        data = json.loads(xbmc.executeJSONRPC(json.dumps(payload)))
        return data.get("result") if "error" not in data else None
    except Exception:  # noqa: BLE001
        return None


def _get_setting(sid):
    r = _rpc("Settings.GetSettingValue", {"setting": sid})
    return r.get("value") if isinstance(r, dict) else None


def _kodi_log_path():
    """定位 Kodi 主日志（special://logpath）。"""
    try:
        d = xbmc.translatePath("special://logpath/")
        p = os.path.join(d, "kodi.log")
        return p if os.path.isfile(p) else None
    except Exception:  # noqa: BLE001
        for cand in ("/storage/.kodi/temp/kodi.log", "/.kodi/temp/kodi.log"):
            if os.path.isfile(cand):
                return cand
        return None


def _collect_kodi_log(limit=120):
    """抓取 Kodi 主日志里与我们相关的行，避免整段贴出。"""
    path = _kodi_log_path()
    if not path:
        return ["(Kodi 主日志未找到)"]
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            lines = fh.readlines()
    except Exception as exc:  # noqa: BLE001
        return [f"(读取 Kodi 日志失败: {exc})"]
    hits = []
    for line in lines:
        if any(p.search(line) for p in _LOG_PATTERNS):
            hits.append(line.rstrip("\n"))
    if not hits:
        return ["(Kodi 日志中无 Dune / 皮肤 / ERROR 相关行)"]
    return hits[-limit:]


def _vs10_state():
    sids = {
        "DV mode": "coreelec.amlogic.dolbyvision.mode",
        "VS10 DV": "coreelec.amlogic.dolbyvision.vs10.dv",
        "VS10 HDR10": "coreelec.amlogic.dolbyvision.vs10.hdr10",
        "VS10 HDR10+": "coreelec.amlogic.dolbyvision.vs10.hdr10plus",
        "VS10 HLG": "coreelec.amlogic.dolbyvision.vs10.hdrhlg",
        "VS10 SDR8": "coreelec.amlogic.dolbyvision.vs10.sdr8",
        "VS10 SDR10": "coreelec.amlogic.dolbyvision.vs10.sdr10",
        "CMv4.0 append": "coreelec.amlogic.dolbyvision.cmv40.append",
        "HDR10 limiter": "coreelec.amlogic.hdr10.limiter",
    }
    out = []
    for label, sid in sids.items():
        out.append(f"  {label:<16}: {_get_setting(sid)}")
    return "\n".join(out)


def _dv_modules():
    lines = []
    lines.append("  dovi modules   : " + (_sys("lsmod 2>/dev/null | grep -i dovi || echo none")))
    lines.append(
        "  /proc/cmdline  : "
        + _sys("tr ' ' '\\n' </proc/cmdline | grep -iE 'dovi|dv_|vs10' || echo none")
    )
    return "\n".join(lines)


def build_report(version):
    """生成完整诊断报告文本。"""
    now = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    skin = _get_setting("lookandfeel.skin")
    lines = [
        "================================================================",
        " Dune HD Pro Vision 4K - 诊断报告 (diagnostics)",
        "================================================================",
        f"生成时间      : {now}",
        f"插件版本      : {version}",
        "Kodi 版本     : {}".format(xbmc.getInfoLabel("System.Version") or "-"),
        "内核版本      : {}".format(_sys("uname -r")),
        "设备型号      : {}".format(_sys("grep -m1 'model name' /proc/cpuinfo || echo Amlogic-ng")),
        "IP 地址       : {}".format(xbmc.getInfoLabel("System.IPAddress") or "-"),
        "当前皮肤      : {}".format(skin if skin else "(读取失败)"),
        "皮肤目录存在  : {}".format(
            "yes"
            if _sys("test -d /usr/share/kodi/addons/skin.bluray && echo yes || echo no") == "yes"
            else "no"
        ),
        "",
        "---- Dolby Vision / VS10 设置 ----",
        _vs10_state(),
        "",
        "---- DV 内核模块 ----",
        _dv_modules(),
        "",
        "---- Kodi 主日志关键行 (Dune/皮肤/ERROR/DV) ----",
    ]
    lines.extend(_collect_kodi_log())
    lines.extend(
        [
            "",
            "---- 插件日志 (dune-settings.log) ----",
            LOG.snapshot(400),
            "",
            "================================================================",
            " 报告结束 - 请把本文件内容提供给技术支持",
            "================================================================",
        ]
    )
    return "\n".join(lines)


def export_report(version):
    """把诊断报告写到固定路径，返回 (成功?, 路径, 简短说明)。"""
    path = _diag_path()
    try:
        report = build_report(version)
        directory = os.path.dirname(path)
        if directory and not os.path.isdir(directory):
            os.makedirs(directory, exist_ok=True)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(report)
        LOG.info("DIAG", f"diagnostics exported to {path}")
        return True, path, "诊断日志已导出"
    except Exception as exc:  # noqa: BLE001
        LOG.exception("DIAG", "export failed")
        return False, path, f"导出失败: {exc}"
