#!/usr/bin/python3
# -*- coding: utf-8 -*-
# SPDX-License-Identifier: GPL-2.0-or-later
#
# [R23] 生成初始 script-skinshortcuts-includes.xml 引导模板。
#
# 背景：R21 把皮肤目录里的 script-skinshortcuts-includes.xml 做成指向
# /storage/.kodi/userdata/ 的符号链接（为了绕开只读 squashfs 的 Errno30），但新刷机
# 时 userdata 里没有该目标文件 → 断链 → Kodi 加载皮肤 <include> 报 "Failed to open
# file"，主菜单 shortcut 全部 invalid，"关于"等按钮没有 onclick → 点击无反应。
#
# 方案：构建期根据 mainmenu.DATA.xml 生成一个完整、有效的初始 includes 文件，
# 放到 /usr/share/kodi/config/；kodi-config 在 Kodi 启动前把它复制到 userdata 目标，
# 保证符号链接从第一帧起就不是断链。之后 script.skinshortcuts 在 Home onload 时
# 会用真实数据覆盖它（写入经符号链接落到可写区），用户自定义主菜单也能持久保存。
#
# 输出格式对齐 script.skinshortcuts 的 build_element()：
#   <include name="skinshortcuts-mainmenu"> 内一组 <item>，每项含
#   property id / label / label2 / icon / onclick / visible；label 为纯数字 ID 时
#   按 Kodi 规则输出 $LOCALIZE[N]（31000-31999 为皮肤字符串，其余为内核字符串）。
"""Generate a valid initial script-skinshortcuts-includes.xml bootstrap file."""

import sys
import xml.etree.ElementTree as ET

USAGE = "usage: gen-skinshortcuts-bootstrap.py <mainmenu.DATA.xml> <output.xml>"


def localize(label):
    """Mirror script.skinshortcuts datafunctions.local()[1] for the XML build form."""
    if label is None:
        return ""
    label = label.strip()
    if label.isdigit():
        # 31000-31999 skin strings, 32000-32999 script strings, else Kodi core
        return "$LOCALIZE[%s]" % label
    return label


def main():
    if len(sys.argv) != 3:
        print(USAGE, file=sys.stderr)
        return 2

    src, dst = sys.argv[1], sys.argv[2]
    tree = ET.parse(src)
    shortcuts = tree.getroot().findall("shortcut")

    root = ET.Element("includes")
    mainmenu = ET.SubElement(root, "include")
    mainmenu.set("name", "skinshortcuts-mainmenu")

    # Empty include placeholders the skin references; skinshortcuts fills them on
    # first Home onload. Defining them as empty avoids "invalid include" warnings
    # on the very first frame before the real build runs.
    for name in (
        "skinshortcuts-submenu",
        "skinshortcuts-disabled",
        "skinshortcuts-includes",
        "skinshortcuts-template-PersonalWidgetList",
        "skinshortcuts-template-PersonalWidgetPanel",
        "skinshortcuts-template-PersonalWidgetVariable",
    ):
        inc = ET.SubElement(root, "include")
        inc.set("name", name)

    for idx, sc in enumerate(shortcuts, start=1):
        item = ET.SubElement(mainmenu, "item")
        item.set("id", str(idx))

        prop = ET.SubElement(item, "property")
        prop.set("name", "id")
        prop.text = "$NUMBER[%s]" % idx

        ET.SubElement(item, "label").text = localize(sc.findtext("label"))
        ET.SubElement(item, "label2").text = localize(sc.findtext("label2") or "Common Shortcut")

        icon = sc.findtext("icon")
        ET.SubElement(item, "icon").text = icon or "DefaultShortcut.png"

        for action in sc.findall("action"):
            ET.SubElement(item, "onclick").text = action.text

        visible = sc.findtext("visible")
        if visible:
            ET.SubElement(item, "visible").text = visible

        default_id = sc.findtext("defaultID")
        if default_id:
            p = ET.SubElement(item, "property")
            p.set("name", "defaultID")
            p.text = default_id

    out = ET.ElementTree(root)
    ET.indent(out, space="\t")
    out.write(dst, encoding="UTF-8", xml_declaration=True)
    print("generated %s (%d shortcuts)" % (dst, len(shortcuts)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
