#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro] 8080 远程控制通道自愈 —— 在 Kodi 启动前运行
# 背景：老用户 /storage/.kodi/userdata/guisettings.xml 可能残留 services.webserver=false，
#       或完全没有 services 段（旧镜像编译期未启用 webserver），导致新镜像的 8080
#       JSON-RPC 控制通道被旧用户配置覆盖而失效。
# 处理：强制把 webserver 组修正为「免密 + 8080 + 监听所有网卡」，同时保留用户其他设置。
#       兼容 Kodi 属性式 value="..." 与文本式 >value< 两种 guisettings 写法。

import os
import re
import sys

# 目标值：免密直连，供后期遥控器 app 通过 JSON-RPC 接入
DESIRED = {
    "services.webserver": "true",
    "services.webserverport": "8080",
    "services.webserverauthentication": "false",
    "services.webserverusername": "kodi",
    "services.webserverpassword": "",
    # webinterface.default 已裁剪，置空用 Kodi 内建极简界面
    "services.webskin": "",
}

TARGETS = [
    "/storage/.kodi/userdata/guisettings.xml",
    "/storage/.kodi.FAILED/userdata/guisettings.xml",
    # [R26] 与 skin-selfheal.sh 的 heal_file 保持一致：kodi-data RAM 盘
    # 持久化侧的配置副本同样要强制开启 8080，否则老用户重启后仍会失效。
    "/storage/.kodi-data.persist/config/guisettings.xml",
]


def heal(path):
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
    for sid, val in DESIRED.items():
        pat = re.compile(
            r'(<setting\b[^>]*\bid="' + re.escape(sid) + r'"[^>]*\bvalue=")[^"]*(")'
        )
        if pat.search(text):
            text = pat.sub(lambda m: m.group(1) + val + m.group(2), text)
            changed_ids.add(sid)

    # 情形2：文本式 <setting id="X" ...>Y</setting>
    for sid, val in DESIRED.items():
        if sid in changed_ids:
            continue
        pat = re.compile(
            r'(<setting\b[^>]*\bid="' + re.escape(sid) + r'"[^>]*>)[^<]*(</setting>)'
        )
        if pat.search(text):
            text = pat.sub(lambda m: m.group(1) + val + m.group(2), text)
            changed_ids.add(sid)

    # 情形3：整个 setting 节点缺失 -> 在 <services> 段（或 </settings> 前）补齐
    missing = [sid for sid in DESIRED if sid not in changed_ids]
    if missing:
        nodes = "".join(
            f'    <setting id="{sid}" value="{DESIRED[sid]}" />\n'
            for sid in missing
        )
        if "<services>" in text:
            text = text.replace("<services>", "<services>\n" + nodes, 1)
        elif "</settings>" in text:
            text = text.replace(
                "</settings>", "  <services>\n" + nodes + "  </services>\n</settings>", 1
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
            pass


for target in TARGETS:
    heal(target)

sys.exit(0)
