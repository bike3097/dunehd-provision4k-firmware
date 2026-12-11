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
CAP_PATHS = os.environ.get("AUD_CAP_PATHS", "").split(":") if os.environ.get("AUD_CAP_PATHS") else list(_default_caps)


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


def rpc_set(setting: str, value, timeout: int = 3):
    payload = json.dumps({
        "jsonrpc": "2.0",
        "method": "Settings.SetSettingValue",
        "params": {"setting": setting, "value": value},
        "id": 1,
    }).encode("utf-8")
    req = urllib.request.Request(
        RPC_URL, data=payload, headers={"Content-Type": "application/json"}
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            obj = json.loads(resp.read().decode("utf-8", "replace"))
        if "error" in obj:
            return False, str(obj["error"])
        return True, "ok"
    except Exception as exc:  # noqa: BLE001 - 网络/解析任何失败都降级为静默
        return False, str(exc)


def main() -> int:
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument("--source", default="manual", help="触发来源: udev/boot/manual")
    ap.add_argument("--force", action="store_true", help="忽略 cap 摘要比对，强制重算")
    args = ap.parse_args()

    cap = read_aud_cap()
    if not cap:
        log(f"source={args.source} aud_cap unavailable (early boot or sink not ready); no change, exit 0")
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
