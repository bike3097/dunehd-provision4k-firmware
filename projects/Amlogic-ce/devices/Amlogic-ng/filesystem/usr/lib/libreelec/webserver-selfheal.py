#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro] Kodi guisettings 启动前自愈（8080 控制通道 + 音频设备名 + R45 音频透传按 aud_cap 自动切换）
# 背景1：老用户 /storage/.kodi/userdata/guisettings.xml 可能残留 services.webserver=false，
#       或完全没有 services 段（旧镜像编译期未启用 webserver），导致新镜像的 8080
#       JSON-RPC 控制通道被旧用户配置覆盖而失效。
# 背景2：[R42] Kodi 21 ALSA 设备名新增卡描述后缀（|AML-AUGESOUND）。编译期默认已预置
#       新格式，但老用户 /storage 残留旧格式（...DEV=0）；Kodi 启动 ValidateOutputDevices
#       会在运行时把旧格式迁移到新格式，迁移瞬间旧 PCM fd 失效 -> snd_pcm_writei -77
#       (EBADFD) 连发（真机 beta5 日志证实 22:22:12 十连击）。启动时强制写新格式即可消除该竞态。
# 背景3：[R45/beta7] 编译期 passthrough 曾写死全开。真机 HDMI sink（电视）aud_cap 只有
#       PCM/2ch 时，全开会导致切音轨/换片源踩设备重配 -> -77。改为按 aud_cap 实际能力
#       决定各格式直通开关：sink 支持的才开 true，不支持的关 false；Kodi 播放时按音轨
#       格式 + 对应开关自动决定透传还是解码 PCM —— 即"用到透传就切，用不到就不切"。
#       aud_cap 由内核在 HPD/EDID 阶段填充，本脚本 Before=kodi.service 运行时已可读。
# 处理：强制把下列 setting 修正为镜像期望值，同时保留用户其他所有设置。
#       兼容 Kodi 属性式 value="..." 与文本式 >value< 两种 guisettings 写法。

import os
import re
import sys
import time
from functools import partial


def _repl(match: re.Match[str], value: str) -> str:
    """re.sub 替换函数：把 setting 的 value/文本替换为 value，绑定循环变量避免闭包陷阱。"""
    return match.group(1) + value + match.group(2)


# [R58/beta16][8080 口径修正] 不再强开免密通道，收敛到"默认关闭 + 不允许免密"。
# 本脚本名为 webserver-selfheal 是历史遗留；现仅承担两件事：
#   1) 把存量 runtime 里 beta13 强开的 webserver=true / authentication=false
#      收敛回 webserver=false + authentication=true（默认关闭，开启需用户名密码）；
#   2) 按 aud_cap 自动切换音频透传（下方 audio_desired，与本项无关，保持不动）。
# 用户如需 8080：自行在 Kodi 设置→服务→Web 服务填写用户名+密码开启，本脚本
# 只在开机收敛一次，不覆盖用户当次会话的主动开启。
# 注：services.webskin="" 为 Kodi 21 addon 型键（default=webinterface.default），
# 空值 FromString 失败；不写该键回落默认。
WS_DESIRED: dict[str, str] = {
    "services.webserver": "false",
    "services.webserverport": "8080",
    "services.webserverauthentication": "true",
}

# [R42] Kodi 21 ALSA 设备名新格式（带 |AML-AUGESOUND 卡描述后缀）。
# 与编译期 /usr/share/kodi/config/guisettings.xml 目标值一致；消除老用户
# 残留旧格式在启动迁移瞬间触发的 snd_pcm_writei -77 (EBADFD) 竞态。
DEV_SURROUND71 = "ALSA:surround71:CARD=AMLAUGESOUND,DEV=0|AML-AUGESOUND"
DEV_IEC958 = "ALSA:iec958:CARD=AMLAUGESOUND,DEV=0|AML-AUGESOUND"
DEV_HDMI = "ALSA:hdmi:CARD=AMLAUGESOUND,DEV=0|AML-AUGESOUND"

# aud_cap 里出现的编码名（内核 hdmi_tx_main.c aud_ct[]）到 Kodi passthrough setting 的映射
FORMAT_SETTINGS: dict[str, str] = {
    "AC-3": "audiooutput.ac3passthrough",
    "DOBLY_DIGITAL+": "audiooutput.eac3passthrough",  # 内核拼写即 Dobly_Digital+
    "DTS": "audiooutput.dtspassthrough",
    "DTS-HD": "audiooutput.dtshdpassthrough",
    "MAT": "audiooutput.truehdpassthrough",  # MAT = MLP/TrueHD
}

# aud_cap 读取路径（/sys/class 是 /sys/devices/virtual 的符号链接，两者互为兜底）
AUD_CAP_PATHS: list[str] = [
    "/sys/devices/virtual/amhdmitx/amhdmitx0/aud_cap",
    "/sys/class/amhdmitx/amhdmitx0/aud_cap",
]

TARGETS: list[str] = [
    "/storage/.kodi/userdata/guisettings.xml",
    "/storage/.kodi.FAILED/userdata/guisettings.xml",
    # [R26] 与 skin-selfheal.sh 的 heal_file 保持一致：kodi-data RAM 盘
    # 持久化侧的配置副本同样要强制开启 8080，否则老用户重启后仍会失效。
    "/storage/.kodi-data.persist/config/guisettings.xml",
]

# 审计日志：记录每次启动按 aud_cap 得出的音频策略，便于真机核对
POLICY_LOG = "/storage/.kodi/temp/audio-passthrough-policy.log"


def read_aud_cap() -> str:
    """读取 HDMI sink 音频能力表；开机早期偶发未就绪，做有界重试。"""
    for _ in range(8):
        for path in AUD_CAP_PATHS:
            try:
                with open(path, "r", encoding="utf-8", errors="replace") as fh:
                    text = fh.read()
            except OSError:
                continue
            # 有效内容应有编码表头和至少一种编码（PCM 也算子集）
            if "CodingType" in text and "ch" in text:
                return text
        time.sleep(0.25)
    return ""


def audio_desired(cap: str) -> dict[str, str]:
    """按 aud_cap 生成音频 setting 目标值。读不到能力时返回空（保持编译期默认，最安全）。"""
    if not cap:
        return {}
    up = cap.upper()
    supported = [name for name in FORMAT_SETTINGS if name in up]

    desired: dict[str, str] = {}
    if supported:
        # sink 报告了压缩格式：总开关开，只开 sink 支持的格式，走 iec958(SPDIF/功放)
        desired["audiooutput.passthrough"] = "true"
        for name, setting in FORMAT_SETTINGS.items():
            desired[setting] = "true" if name in supported else "false"
        desired["audiooutput.passthroughdevice"] = DEV_IEC958
        desired["audiooutput.audiodevice"] = DEV_SURROUND71
        policy = "passthrough=ON supported=[" + ",".join(supported) + "]"
    else:
        # sink 只有 PCM/2ch：全关直通走 HDMI 由 Kodi 混音，声道 2.0，避免设备重配 -77
        desired["audiooutput.passthrough"] = "false"
        for setting in FORMAT_SETTINGS.values():
            desired[setting] = "false"
        desired["audiooutput.audiodevice"] = DEV_HDMI
        desired["audiooutput.channels"] = "1"  # Kodi: 1=2.0
        policy = "passthrough=OFF (PCM-only sink), channels=2.0"

    try:
        os.makedirs(os.path.dirname(POLICY_LOG), exist_ok=True)
        with open(POLICY_LOG, "a", encoding="utf-8") as fh:
            fh.write(
                f"{time.strftime('%Y-%m-%d %H:%M:%S')} "
                f"aud_cap=[{' '.join(cap.split())}] {policy}\n"
            )
    except OSError:
        pass  # noqa: B110 - 日志写入失败不影响自愈主流程
    return desired


def heal(path: str, desired: dict[str, str]) -> None:
    if not os.path.isfile(path):
        return
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            text = fh.read()
    except OSError:
        return

    orig = text
    changed_ids = set()

    # 情形1：属性式 <setting id="X" ... value="Y" ... />
    for sid, val in desired.items():
        pat = re.compile(r'(<setting\b[^>]*\bid="' + re.escape(sid) + r'"[^>]*\bvalue=")[^"]*(")')
        if pat.search(text):
            text = pat.sub(partial(_repl, value=val), text)
            changed_ids.add(sid)

    # 情形2：文本式 <setting id="X" ...>Y</setting>
    for sid, val in desired.items():
        if sid in changed_ids:
            continue
        pat = re.compile(r'(<setting\b[^>]*\bid="' + re.escape(sid) + r'"[^>]*>)[^<]*(</setting>)')
        if pat.search(text):
            text = pat.sub(partial(_repl, value=val), text)
            changed_ids.add(sid)

    # 情形2b：自闭合但缺 value 属性 <setting id="X" ... />
    # 否则会被误判为"节点缺失"并追加一条重复 setting。
    for sid, val in desired.items():
        if sid in changed_ids:
            continue
        pat = re.compile(r'(<setting\b[^>]*\bid="' + re.escape(sid) + r'"[^>]*?)\s*/>')

        def _add_value(match, value=val):
            return match.group(1).rstrip() + f' value="{value}" />'

        if pat.search(text):
            text = pat.sub(_add_value, text)
            changed_ids.add(sid)

    # 情形3：整个 setting 节点缺失 -> 按前缀分组就近补齐（audiooutput / services / </settings>）
    # [R57 审计] 原实现要求 missing "全部"是 audiooutput 才写入 <audiooutput> 段；
    # 当 services.* 与 audiooutput.* 同时缺失时会把音频项一起塞进 <services> 段，
    # 破坏语义（Kodi 虽按 id 全局解析仍生效，但第三方工具/可读性受损）。改为分组补齐。
    missing = [sid for sid in desired if sid not in changed_ids]
    if missing:

        def _nodes(ids):
            return "".join(f'    <setting id="{sid}" value="{desired[sid]}" />\n' for sid in ids)

        groups = (
            ("audiooutput", [s for s in missing if s.startswith("audiooutput.")]),
            ("services", [s for s in missing if not s.startswith("audiooutput.")]),
        )
        for tag, ids in groups:
            if not ids:
                continue
            chunk = _nodes(ids)
            if f"<{tag}>" in text:
                text = text.replace(f"<{tag}>", f"<{tag}>\n" + chunk, 1)
            elif "</settings>" in text:
                text = text.replace(
                    "</settings>", f"  <{tag}>\n" + chunk + f"  </{tag}>\n</settings>", 1
                )
            else:
                return  # 结构异常，不动，避免破坏文件

    if text != orig:
        try:
            with open(path + ".webserver-selfheal.bak", "w", encoding="utf-8") as fh:
                fh.write(orig)
            with open(path, "w", encoding="utf-8") as fh:
                fh.write(text)
            os.sync()
        except OSError:
            pass  # noqa: B110 - 写回失败保留原文件，不影响其他目标


# 合并静态 8080 项与按 aud_cap 动态生成的音频项
DESIRED: dict[str, str] = dict(WS_DESIRED)
DESIRED.update(audio_desired(read_aud_cap()))

for target in TARGETS:
    heal(target, DESIRED)

sys.exit(0)
