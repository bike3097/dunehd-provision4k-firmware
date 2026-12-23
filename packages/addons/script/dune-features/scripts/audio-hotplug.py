#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# [R51/beta11] HDMI 热插拔后音频透传策略"实时重算"（豆包 P0-1）。
#
# 背景：webserver-selfheal.py 仅在开机前读一次 aud_cap 写 guisettings.xml，
#       HDMI 热插拔（换电视/功放/拔插）后 sink 能力变了，passthrough 开关不重算，
#       可能出现"功放拔了仍开源码透传"导致无声/设备重配 -77。
# 关键：Kodi 运行时内存态会覆盖对 guisettings.xml 文件的直接改写，
#       因此运行时重算必须走 JSON-RPC Settings.SetSettingValue 推送到运行中的 Kodi，
#       由 Kodi 自己实时生效并持久化（开机前的那次仍由 webserver-selfheal.py 兜底）。
#
# 触发通道（尽力而为，均记 source 到日志供真机核验）：
#   1) udev → audio-hotplug.service：HDMI change 事件（内核是否发 uevent 取决于预编译驱动，
#      本脚本不假设必然触发；真机在 policy.log 看 source=udev 即可确认）
#   2) 开机兜底：webserver-selfheal.py（既有，写文件）
#   3) 手动：sh/python3 audio-hotplug.py --source=manual（回归矩阵可主动验证）
#
# 幂等：以 aud_cap 摘要比对上次推送值，相同则跳过，避免 udev 抖动重复推送。
# 失败静默：JSON-RPC 不通/无 aud_cap 时记日志后 exit 0，绝不影响系统播放。
# 测试：SYSROOT 覆盖 /storage 根，AUD_CAP_PATHS/ RPC_URL 环境变量可注入 mock。

import argparse
import base64
import hashlib
import html
import json
import os
import re
import sys
import time
import urllib.request

# 与 webserver-selfheal.py 保持一致（改动需同步两处）
FORMAT_SETTINGS = {
    "AC-3": "audiooutput.ac3passthrough",
    "DOBLY_DIGITAL+": "audiooutput.eac3passthrough",
    "DTS": "audiooutput.dtspassthrough",
    "DTS-HD": "audiooutput.dtshdpassthrough",
    "MAT": "audiooutput.truehdpassthrough",
}
DEV_SURROUND71 = "ALSA:surround71:CARD=AMLAUGESOUND,DEV=0|AML-AUGESOUND"
DEV_IEC958 = "ALSA:iec958:CARD=AMLAUGESOUND,DEV=0|AML-AUGESOUND"
DEV_HDMI = "ALSA:hdmi:CARD=AMLAUGESOUND,DEV=0|AML-AUGESOUND"

SYSROOT = os.environ.get("SYSROOT", "")
POLICY_LOG = SYSROOT + "/storage/.kodi/temp/audio-passthrough-policy.log"
LAST_CAP = SYSROOT + "/storage/.kodi/temp/audio-last-cap"
GUI_SETTINGS = SYSROOT + "/storage/.kodi/userdata/guisettings.xml"


def read_guisetting(text: str, sid: str) -> str | None:
    """读取 guisettings 单值，兼容属性式/文本式/自闭合。"""
    m = re.search(r'<setting\b[^>]*\bid="' + re.escape(sid) + r'"[^>]*?>', text)
    if not m:
        return None
    tag = m.group(0)
    vm = re.search(r'\bvalue="([^"]*)"', tag)
    if vm:
        return html.unescape(vm.group(1))
    if tag.rstrip().endswith("/>"):
        return ""
    end = text.find("</setting>", m.end())
    if end < 0:
        return ""
    return html.unescape(text[m.end() : end].strip())


def _load_rpc_config() -> tuple[str, dict[str, str]]:
    """[R120] 读取 guisettings 的 8080 端口与认证凭据，用户安全开启后 hotplug 也能推送。"""
    headers = {"Content-Type": "application/json"}
    env_url = os.environ.get("RPC_URL", "")
    if env_url:
        return env_url, headers
    port = "8080"
    user = ""
    pwd = ""
    try:
        with open(GUI_SETTINGS, "r", encoding="utf-8", errors="replace") as fh:
            text = fh.read()
        p = (read_guisetting(text, "services.webserverport") or "").strip()
        if p.isdigit():
            port = p
        auth = (read_guisetting(text, "services.webserverauthentication") or "").strip().lower()
        if auth == "true":
            user = (read_guisetting(text, "services.webserverusername") or "").strip()
            pwd = (read_guisetting(text, "services.webserverpassword") or "").strip()
    except OSError:
        pass
    if user and pwd:
        token = base64.b64encode(f"{user}:{pwd}".encode("utf-8")).decode("ascii")
        headers["Authorization"] = "Basic " + token
    return f"http://127.0.0.1:{port}/jsonrpc", headers


RPC_URL, RPC_HEADERS = _load_rpc_config()

_default_caps = (
    "/sys/devices/virtual/amhdmitx/amhdmitx0/aud_cap",
    "/sys/class/amhdmitx/amhdmitx0/aud_cap",
)
CAP_PATHS = (
    os.environ.get("AUD_CAP_PATHS", "").split(":")
    if os.environ.get("AUD_CAP_PATHS")
    else list(_default_caps)
)

# [R52-fix/beta12] JSONRPC 就绪等待窗口（秒）：真机开机 udev→JSONRPC 约 16s 差距，
# 默认 30s 覆盖并留余量；可通过环境变量注入缩短（测试）或延长（慢机器）。
RPC_READY_MAX_WAIT = float(os.environ.get("RPC_READY_MAX_WAIT", "30"))
RPC_READY_INTERVAL = float(os.environ.get("RPC_READY_INTERVAL", "1.5"))


def log(msg: str) -> None:
    line = f"{time.strftime('%Y-%m-%d %H:%M:%S')} [hotplug] {msg}\n"
    try:
        os.makedirs(os.path.dirname(POLICY_LOG), exist_ok=True)
        with open(POLICY_LOG, "a", encoding="utf-8") as fh:
            fh.write(line)
    except OSError:
        pass
    print(line, end="", file=sys.stderr)


def read_aud_cap() -> str:
    for _ in range(8):
        for path in CAP_PATHS:
            p = SYSROOT + path if SYSROOT and path.startswith("/") else path
            try:
                with open(p, "r", encoding="utf-8", errors="replace") as fh:
                    text = fh.read()
            except OSError:
                continue
            if "CodingType" in text and "ch" in text:
                return text
        time.sleep(0.25)
    return ""


def compute_desired(cap: str) -> dict:
    """按 aud_cap 生成 setting→目标值（与 webserver-selfheal.py audio_desired 同口径）。"""
    if not cap:
        return {}
    up = cap.upper()
    supported = [name for name in FORMAT_SETTINGS if name in up]
    desired = {}
    if supported:
        desired["audiooutput.passthrough"] = "true"
        for name, setting in FORMAT_SETTINGS.items():
            desired[setting] = "true" if name in supported else "false"
        desired["audiooutput.passthroughdevice"] = DEV_IEC958
        desired["audiooutput.audiodevice"] = DEV_SURROUND71
    else:
        desired["audiooutput.passthrough"] = "false"
        for setting in FORMAT_SETTINGS.values():
            desired[setting] = "false"
        desired["audiooutput.audiodevice"] = DEV_HDMI
        desired["audiooutput.channels"] = "1"
    return desired


def json_value(v: str):
    """guisettings 字符串值 → Kodi JSON-RPC 原生类型。"""
    if v == "true":
        return True
    if v == "false":
        return False
    if v.isdigit():
        return int(v)
    return v


def _rpc_call(method: str, params: dict, timeout: int = 3):
    """单次 JSON-RPC 调用，返回 (ok, info)。网络/解析任何失败都降级为静默。"""
    payload = json.dumps(
        {
            "jsonrpc": "2.0",
            "method": method,
            "params": params,
            "id": 1,
        }
    ).encode("utf-8")
    req = urllib.request.Request(RPC_URL, data=payload, headers=RPC_HEADERS)
    try:
        # nosec B310 - RPC_URL 是本机固定常量 http://127.0.0.1:8080/jsonrpc
        # （测试时经 env 注入其它 http loopback 端口），非外部可控 scheme。
        with urllib.request.urlopen(req, timeout=timeout) as resp:  # nosec B310
            obj = json.loads(resp.read().decode("utf-8", "replace"))
        if "error" in obj:
            # [R164] 保留结构化 error（含 code=-32602），供调用方把“隐藏设置不支持”
            # 识别为 skip 而不是真实失败，避免 PCM-only 环境反复 applied fail 基线不更新。
            return False, obj["error"]
        return True, "ok"
    except Exception as exc:  # noqa: BLE001
        return False, str(exc)


def wait_rpc_ready(max_wait: float, interval: float) -> bool:
    """[R52-fix/beta12] 等 Kodi 8080 JSONRPC 就绪后再推送。

    开机时序：udev 在 kodi.service Started 同秒触发（真机 18:20:41），
    但 JSONRPC 要到 ~18:20:57 才 Successfully initialized（差 16s），
    此前直接 urlopen 必得 Errno 111 Connection refused（ok=0 fail=8）。
    用轻量 JSONRPC.Ping 轮询，有界等待（默认 30s，interval 1.5s），
    覆盖开机窗口；就绪返回 True，超时返回 False（调用方静默 exit 0）。
    只读探测、不写任何设置，不触碰 guisettings.xml（避免 Kodi 内存态覆盖老坑）。
    """
    deadline = time.monotonic() + max_wait
    attempt = 0
    while True:
        attempt += 1
        ok, _info = _rpc_call("JSONRPC.Ping", {}, timeout=2)
        if ok:
            if attempt > 1:
                log(f"rpc_ready after {attempt} probes (~{(attempt-1)*interval:.0f}s wait)")
            return True
        if time.monotonic() >= deadline:
            log(f"rpc_not_ready after {attempt} probes / {max_wait:.0f}s; skip push, exit 0")
            return False
        time.sleep(interval)


def rpc_set(setting: str, value, timeout: int = 3):
    return _rpc_call(
        "Settings.SetSettingValue", {"setting": setting, "value": value}, timeout=timeout
    )


def is_ignored_setting_error(info) -> bool:
    """[R164] JSON-RPC -32602 Invalid params → 该设置当前隐藏/不可用，视为 skip（中性）。

    Kodi 对 passthrough.eac3/dtshd/truehd 等设置：当 audiooutput.audiodevice 处于
    PCM-only 设备（如 ALSA:hdmi=AML-AUGESOUND）下，JSON-RPC Settings.SetSettingValue
    返回 -32602。隐藏设置不是错误，不应计入 fail，也不应阻止 aud_cap 基线更新。
    """
    if isinstance(info, dict):
        try:
            return int(info.get("code", 0)) == -32602
        except (TypeError, ValueError):
            return False
    text = str(info)
    return "-32602" in text and ("Invalid params" in text or "code" in text)


def apply_policy(desired: dict, setter) -> tuple[int, int, int, list[str], list[str]]:
    """按 setting 逐项推送并分类：ok / skip(-32602 隐藏设置) / fail(真实失败)。"""
    ok = skip = fail = 0
    fails: list[str] = []
    skips: list[str] = []
    for setting, val in desired.items():
        success, info = setter(setting, json_value(val))
        if success:
            ok += 1
        elif is_ignored_setting_error(info):
            skip += 1
            skips.append(setting)
        else:
            fail += 1
            fails.append(f"{setting}:{info}")
    return ok, skip, fail, fails, skips


def _self_test() -> int:
    """[R164] 隐藏设置 -32602 归类与基线更新条件单测（不访问网络/磁盘）。"""
    desired = {"audiooutput.a": "true", "audiooutput.b": "true", "audiooutput.c": "false"}
    responses = iter(
        [
            (True, "ok"),
            (False, {"code": -32602, "message": "Invalid params."}),
            (True, "ok"),
        ]
    )
    ok, skip, fail, fails, skips = apply_policy(desired, lambda _s, _v: next(responses))
    assert (ok, skip, fail) == (2, 1, 0), (ok, skip, fail)
    assert skips == ["audiooutput.b"] and not fails, (skips, fails)
    assert is_ignored_setting_error({"code": -32602, "message": "Invalid params."})
    assert is_ignored_setting_error('{"code": -32602, "message": "Invalid params."}')
    assert not is_ignored_setting_error({"code": -32603, "message": "Internal error"})
    responses2 = iter([(False, {"code": -32602}), (False, {"code": -32603})])
    ok2, skip2, fail2, fails2, skips2 = apply_policy(
        {"x": "true", "y": "true"}, lambda _s, _v: next(responses2)
    )
    assert (ok2, skip2, fail2) == (0, 1, 1), (ok2, skip2, fail2)
    assert skips2 == ["x"] and len(fails2) == 1
    # 基线更新条件：ok>0 且 fail==0（skip 中性）
    assert ok > 0 and fail == 0
    assert not (ok2 > 0 and fail2 == 0)
    print("audio-hotplug self-test: PASS")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument("--source", default="manual", help="触发来源: udev/boot/manual")
    ap.add_argument("--force", action="store_true", help="忽略 cap 摘要比对，强制重算")
    ap.add_argument("--self-test", action="store_true", help=argparse.SUPPRESS)
    args = ap.parse_args()
    if args.self_test:
        return _self_test()

    cap = read_aud_cap()
    if not cap:
        log(
            f"source={args.source} aud_cap unavailable (early boot or sink not ready); no change, exit 0"
        )
        return 0

    compact = " ".join(cap.split())
    digest = hashlib.sha256(compact.encode("utf-8")).hexdigest()[:16]
    try:
        with open(LAST_CAP, "r", encoding="utf-8") as fh:
            prev = fh.read().strip()
    except OSError:
        prev = ""

    if digest == prev and not args.force:
        log(f"source={args.source} cap unchanged (sha={digest}); skip push (idempotent)")
        return 0

    desired = compute_desired(cap)
    if not desired:
        log(f"source={args.source} no policy derived; exit 0")
        return 0

    # [R52-fix/beta12] 开机时 udev 早于 Kodi webserver 就绪 ~16s，先等 RPC 可用再推送。
    # manual 触发（桌面后）通常一次 Ping 即就绪，几乎无额外延迟。
    if not wait_rpc_ready(max_wait=RPC_READY_MAX_WAIT, interval=RPC_READY_INTERVAL):
        return 0

    ok, skip, fail, fails, _skips = apply_policy(desired, rpc_set)

    log(
        f"source={args.source} cap_sha={digest} aud_cap=[{compact}] "
        f"applied ok={ok} skip={skip} fail={fail} policy={'+'.join(k.split('.')[-1] for k in desired)}"
    )
    # [R218] Hidden passthrough settings (-32602) are counted in skip= but not logged
    # individually: PCM-only sinks legitimately hide eac3/dtshd/truehd on every boot,
    # and per-setting skip lines were pure noise. Real failures still get a detail line.
    for f in fails[:3]:
        log(f"  rpc_fail {f}")

    # [R164] 只有真实失败才阻止基线更新；-32602 隐藏设置按 skip 中性处理，
    # 避免 PCM-only 环境因 eac3/dtshd/truehd 隐藏而反复重试、日志刷屏。
    if ok > 0 and fail == 0:
        try:
            os.makedirs(os.path.dirname(LAST_CAP), exist_ok=True)
            with open(LAST_CAP, "w", encoding="utf-8") as fh:
                fh.write(digest + "\n")
        except OSError:
            pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
