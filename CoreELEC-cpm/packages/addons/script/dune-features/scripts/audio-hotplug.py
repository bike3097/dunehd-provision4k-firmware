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
import hashlib
import json
import os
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
RPC_URL = os.environ.get("RPC_URL", "http://127.0.0.1:8080/jsonrpc")
POLICY_LOG = SYSROOT + "/storage/.kodi/temp/audio-passthrough-policy.log"
LAST_CAP = SYSROOT + "/storage/.kodi/temp/audio-last-cap"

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
    req = urllib.request.Request(
        RPC_URL, data=payload, headers={"Content-Type": "application/json"}
    )
    try:
        # nosec B310 - RPC_URL 是本机固定常量 http://127.0.0.1:8080/jsonrpc
        # （测试时经 env 注入其它 http loopback 端口），非外部可控 scheme。
        with urllib.request.urlopen(req, timeout=timeout) as resp:  # nosec B310
            obj = json.loads(resp.read().decode("utf-8", "replace"))
        if "error" in obj:
            return False, str(obj["error"])
        return True, "ok"
    except Exception as exc:  # noqa: BLE001  pylint: disable=broad-exception-caught
        # 这里必须宽：urlopen 可能抛 URLError/TimeoutError/ConnectionResetError/
        # json.JSONDecodeError 等十余种，逐一列举无收益；调用方只关心成功与否。
        return False, str(exc)


def wait_rpc_ready(max_wait: float = 30.0, interval: float = 1.5) -> bool:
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
            log(
                f"rpc_not_ready after {attempt} probes / {max_wait:.0f}s; "
                "webserver 默认关闭（R58 口径：默认关且不许免密），实时推送不可用；"
                "策略留待下次开机由 webserver-selfheal.py 落盘生效，exit 0"
            )
            return False
        time.sleep(interval)


def rpc_set(setting: str, value, timeout: int = 3):
    return _rpc_call(
        "Settings.SetSettingValue", {"setting": setting, "value": value}, timeout=timeout
    )


def main() -> int:
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument("--source", default="manual", help="触发来源: udev/boot/manual")
    ap.add_argument("--force", action="store_true", help="忽略 cap 摘要比对，强制重算")
    args = ap.parse_args()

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

    ok = fail = 0
    fails = []
    for setting, val in desired.items():
        success, info = rpc_set(setting, json_value(val))
        if success:
            ok += 1
        else:
            fail += 1
            fails.append(f"{setting}:{info}")

    log(
        f"source={args.source} cap_sha={digest} aud_cap=[{compact}] "
        f"applied ok={ok} fail={fail} policy={'+'.join(k.split('.')[-1] for k in desired)}"
    )
    for f in fails[:3]:
        log(f"  rpc_fail {f}")

    # 只有至少推送成功一项才更新基线；全失败则保留旧基线，下次事件可重试
    if ok > 0:
        try:
            os.makedirs(os.path.dirname(LAST_CAP), exist_ok=True)
            with open(LAST_CAP, "w", encoding="utf-8") as fh:
                fh.write(digest + "\n")
        except OSError:
            pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
