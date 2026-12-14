#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro R64] 国内操作习惯默认值一次性迁移
#
# 背景：编译期 /usr/share/kodi/config/guisettings.xml 的默认值只对全新 /storage 生效；
#       老用户 /storage/.kodi/userdata/guisettings.xml 里已经写死了旧值（例如
#       locale.country="Beijing (12h)"、audiooutput.guisoundmode=1、bluray.playerregion=1），
#       Kodi 不会回头读系统默认，升级镜像后这些"反操作"依旧存在。
#
# 做法：开机前（Before=kodi.service，由 skin-selfheal.sh 调用）一次性把三项改成国内口径，
#       随后落一个标记文件，此后永不再改 —— 用户事后在 Kodi 界面里改回 12 小时制、
#       重新打开按键音、或换区码，都不会被本脚本覆盖（与 webserver-selfheal.py 的
#       "每次开机强制收敛"语义刻意不同，那是安全项，这是偏好项）。
#
# 三项依据（实机日志 + 国内社区共识，详见 docs/fix/CN_UX_DEFAULTS.md）：
#   1) locale.use24hourclock：zh_cn 语言包把 country 默认成 "Beijing (12h)"，
#      国内用户普遍 24 小时制；该键优先级高于 country 串。
#   2) audiooutput.guisoundmode：CoreELEC 默认 1（每次按键都响），国内教程标配是关掉。
#   3) bluray.playerregion：默认 1 = A 区（美洲/日韩港台），国行影碟是 C 区，改 3。
#      放全区碟不受影响；用户若主要看海外 A 区正版碟，可在 Kodi 界面改回 1。

import os
import re
import sys
from functools import partial

# 一次性标记：存在即跳过。放 /storage/.config 而非 /storage/.kodi，避免被"重置 Kodi 配置"清掉
MARKER = "/storage/.config/.cn-defaults-r64-applied"

# 与 webserver-selfheal.py 保持同一批目标文件（含 kodi-data RAM 盘持久化副本）
TARGETS = [
    "/storage/.kodi/userdata/guisettings.xml",
    "/storage/.kodi.FAILED/userdata/guisettings.xml",
    "/storage/.kodi-data.persist/config/guisettings.xml",
]

DESIRED = {
    # 24 小时制（true/false；regional 表示跟随 country 串）
    "locale.use24hourclock": "true",
    # GUI 按键音：0=Never 1=Always
    "audiooutput.guisoundmode": "0",
    "audiooutput.guisoundvolume": "0",
    # 蓝光区码：1=A 2=B 3=C
    "bluray.playerregion": "3",
}

# setting id 前缀 -> guisettings 段名，用于节点缺失时就近补齐
GROUP_OF = {
    "locale.": "locale",
    "audiooutput.": "audiooutput",
    "bluray.": "bluray",
}
FALLBACK_GROUP = "misc"


def _repl(match, value):
    """re.sub 替换函数：保留前后缀，只换中间值（绑定循环变量避免闭包陷阱）。"""
    return match.group(1) + value + match.group(2)


def heal(path, desired):
    if not os.path.isfile(path):
        return False
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            text = fh.read()
    except OSError:
        return False

    orig = text
    changed = set()

    # 情形1：属性式 <setting id="X" ... value="Y" ... />
    for sid, val in desired.items():
        pat = re.compile(r'(<setting\b[^>]*\bid="' + re.escape(sid) + r'"[^>]*\bvalue=")[^"]*(")')
        if pat.search(text):
            text = pat.sub(partial(_repl, value=val), text)
            changed.add(sid)

    # 情形2：文本式 <setting id="X" ...>Y</setting>
    for sid, val in desired.items():
        if sid in changed:
            continue
        pat = re.compile(r'(<setting\b[^>]*\bid="' + re.escape(sid) + r'"[^>]*>)[^<]*(</setting>)')
        if pat.search(text):
            text = pat.sub(partial(_repl, value=val), text)
            changed.add(sid)

    # 情形3：节点缺失 -> 按前缀分组补齐（组存在则插在组开头，否则新建组）
    missing = [sid for sid in desired if sid not in changed]
    if missing:
        buckets = {}
        for sid in missing:
            group = next((g for p, g in GROUP_OF.items() if sid.startswith(p)), FALLBACK_GROUP)
            buckets.setdefault(group, []).append(sid)
        for group, ids in buckets.items():
            chunk = "".join(f'    <setting id="{sid}" value="{desired[sid]}" />\n' for sid in ids)
            if f"<{group}>" in text:
                text = text.replace(f"<{group}>", f"<{group}>\n" + chunk, 1)
            elif "</settings>" in text:
                text = text.replace(
                    "</settings>", f"  <{group}>\n" + chunk + f"  </{group}>\n</settings>", 1
                )
            else:
                return False  # 结构异常，不动，避免破坏文件

    if text == orig:
        return True

    try:
        with open(path + ".cn-defaults-heal.bak", "w", encoding="utf-8") as fh:
            fh.write(orig)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(text)
        os.sync()
    except OSError:
        return False
    return True


def main():
    if os.path.exists(MARKER):
        return 0
    touched = False
    for target in TARGETS:
        if heal(target, DESIRED):
            touched = True
    # 一个有目标文件都没写（全新机器由编译期模板负责），也落标记，避免每次开机空转
    try:
        os.makedirs(os.path.dirname(MARKER), exist_ok=True)
        with open(MARKER, "w", encoding="utf-8") as fh:
            fh.write(
                "R64 国内默认值已应用: "
                + ",".join(f"{k}={v}" for k, v in DESIRED.items())
                + f" (touched={touched})\n"
            )
    except OSError as exc:
        # 别静默退出：调用方是 skin-selfheal.sh，只看到退出码 1 无从查起。
        # /storage 不存在（容器/开发机）或只读时都走这里，设备上正常不会有。
        sys.stderr.write(f"cn-defaults-heal: 无法写入标记 {MARKER}: {exc}\n")
        return 1
    return 0


sys.exit(main())
