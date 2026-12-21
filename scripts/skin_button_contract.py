#!/usr/bin/env python3
"""R135 内置皮肤按钮样式与点击契约静态审计。

依据 Kodi 21.3 官方源码：
  xbmc/dialogs/GUIDialogBoxBase.h/.cpp、GUIDialogYesNo.cpp、GUIDialogOK.cpp、GUIDialogProgress.cpp
  xbmc/dialogs/GUIDialogSelect.cpp、GUIDialogKeyboardGeneric.cpp、GUIDialogSettingsBase.h/.cpp
  xbmc/addons/gui/GUIDialogAddonSettings.cpp、xbmc/dialogs/GUIDialogFileBrowser.cpp
  xbmc/dialogs/GUIDialogMediaSource.cpp、xbmc/playlists/GUIDialogSmartPlaylist*.cpp
规则：
  - C++ 通过 GUI_MSG_CLICKED sender id 分发的按钮：必须存在且按钮上不得写 onclick（避免动作冲突/旧 noop 注入）。
  - 自关闭按钮（DlgCloseButton）才写 Action(close)。
"""

from pathlib import Path
import copy
import re
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parent.parent
SKIN = ROOT / "packages/mediacenter/kodi-theme-bluray/files/1080p"
MEDIA = ROOT / "packages/mediacenter/kodi-theme-bluray/files/media"
errors = []
stats = {"checks": 0}


def ok(_msg):
    stats["checks"] += 1


def _load_include_defs():
    root = ET.parse(SKIN / "Includes.xml").getroot()
    return {i.get("name"): i for i in root.iter("include") if i.get("name")}


_INCLUDE_DEFS = _load_include_defs()
_PARAM_RE = re.compile(r"\$PARAM\[([^\]]+)\]")


def _sub_params(node, params):
    for elem in node.iter():
        for attr, val in list(elem.attrib.items()):
            if "$PARAM[" in val:
                elem.set(attr, _PARAM_RE.sub(lambda m: params.get(m.group(1), m.group(0)), val))
        if elem.text and "$PARAM[" in elem.text:
            elem.text = _PARAM_RE.sub(lambda m: params.get(m.group(1), m.group(0)), elem.text)
        if elem.tail and "$PARAM[" in elem.tail:
            elem.tail = _PARAM_RE.sub(lambda m: params.get(m.group(1), m.group(0)), elem.tail)
    return node


def _expand_node(parent):
    out = []
    for child in list(parent):
        if child.tag == "include" and child.get("name") is None and child.get("file") is None:
            name = child.get("content") or (child.text or "").strip()
            inc_def = _INCLUDE_DEFS.get(name)
            if inc_def is None:
                out.append(child)
                continue
            defaults = {p.get("name"): (p.text or "").strip() for p in inc_def.findall("param")}
            overrides = {p.get("name"): p.get("value", "") for p in child.findall("param")}
            params = {**defaults, **overrides}
            definition = inc_def.find("definition")
            src = definition if definition is not None else inc_def
            for d in list(src):
                if d.tag == "param":
                    continue
                clone = _sub_params(copy.deepcopy(d), params)
                if clone.tag == "include" and clone.get("name") is None:
                    holder = ET.Element("holder")
                    holder.append(clone)
                    _expand_node(holder)
                    out.extend(list(holder))
                    continue
                if len(clone):
                    _expand_node(clone)
                out.append(clone)
        else:
            if child.get("name") is None:
                _expand_node(child)
            out.append(child)
    for c in list(parent):
        parent.remove(c)
    for c in out:
        parent.append(c)
    return parent


def tree(name):
    root = ET.parse(SKIN / name).getroot()
    if name != "Includes.xml":
        _expand_node(root)
    return root


def ctrl(root, control_id, ctype=None):
    for node in root.iter("control"):
        if node.get("id") == str(control_id) and (ctype is None or node.get("type") == ctype):
            return node
    return None


def text(node, tag):
    elem = node.find(tag) if node is not None else None
    return (elem.text or "").strip() if elem is not None else ""


def no_onclick(root, control_id, label):
    node = ctrl(root, control_id)
    if node is None:
        errors.append(f"{label}: 缺少 button id={control_id}")
    elif node.find("onclick") is not None:
        errors.append(f"{label}: C++ 分发的 button id={control_id} 不应写 onclick")
    else:
        ok(f"{label} id={control_id}")


# 1) DialogConfirm: 标题/正文/进度/三按钮契约（YesNo/OK/Progress 共用）
r = tree("DialogConfirm.xml")
if ctrl(r, 1, "label") is None:
    errors.append("DialogConfirm: 缺少 heading label id=1（SetHeading 无控件可写）")
else:
    ok("confirm heading")
if ctrl(r, 9, "textbox") is None:
    errors.append("DialogConfirm: 缺少正文 textbox id=9")
else:
    ok("confirm textbox")
if ctrl(r, 20, "progress") is None:
    errors.append("DialogConfirm: 缺少 progress id=20")
else:
    ok("confirm progress")
for cid in (10, 11, 12):
    no_onclick(r, cid, "DialogConfirm")
if "106" not in text(ctrl(r, 10), "label"):
    errors.append("DialogConfirm: id=10 应为否/取消(106)")
if "107" not in text(ctrl(r, 11), "label"):
    errors.append("DialogConfirm: id=11 应为是/确定(107/186)")
if text(ctrl(r, 12), "label") != "":
    errors.append("DialogConfirm: id=12 自定义按钮默认 label 必须为空（禁止写死 106）")
else:
    ok("confirm custom label empty")

# 2) DialogSelect: 3/6 列表 + 7 取消 / 5 确定 / 8 额外；列表右方向先到最左可见按钮
r = tree("DialogSelect.xml")
for cid in (3, 6):
    if ctrl(r, cid, "list") is None:
        errors.append(f"DialogSelect: 缺少 list id={cid}")
    else:
        ok(f"select list {cid}")
for cid in (5, 7, 8):
    no_onclick(r, cid, "DialogSelect")
if "222" not in text(ctrl(r, 7), "label"):
    errors.append("DialogSelect: id=7 应为取消(222)")
if "186" not in text(ctrl(r, 5), "label"):
    errors.append("DialogSelect: id=5 应为确定(186)")
for cid in (3, 6):
    list_node = ctrl(r, cid)
    rs = [(ep.get("condition", ""), (ep.text or "").strip()) for ep in list_node.findall("onright")]
    if not any(dst == "7" for _, dst in rs):
        errors.append(f"DialogSelect: list id={cid} 的 onright 未覆盖 id=7 取消")
    else:
        ok(f"select list {cid} onright reaches cancel")

# 3) DialogSettings 28/29/30；DialogAddonSettings 走 DlgActionButton
for fname, settings_ids in (("DialogSettings.xml", (28, 29, 30)),):
    r = tree(fname)
    for cid in settings_ids:
        no_onclick(r, cid, fname)
inc = tree("Includes.xml")
dlg = None
for i in inc.iter("include"):
    if i.get("name") == "DlgActionButton":
        dlg = i
        break
if dlg is None:
    errors.append("Includes.xml: 缺少 DlgActionButton include")
else:
    if dlg.find(".//onclick") is not None:
        errors.append("DlgActionButton: 不应内置 onclick（含旧默认 noop）")
    else:
        ok("DlgActionButton no onclick")
    if dlg.find(".//param[@name='onclick']") is not None:
        errors.append("DlgActionButton: 不应声明 onclick 参数")
    else:
        ok("DlgActionButton no onclick param")
cl = None
for i in inc.iter("include"):
    if i.get("name") == "DlgCloseButton":
        cl = i
        break
if (
    cl is None
    or cl.find(".//onclick") is None
    or "close" not in (cl.find(".//onclick").text or "").lower()
):
    errors.append("DlgCloseButton: 必须显式 Action(close)")
else:
    ok("DlgCloseButton close action")

# 4) 其他 C++ sender id 派发的动作按钮（确认/确定/取消/操作）
contracts: dict[str, tuple[int, ...]] = {
    "FileBrowser.xml": (413, 414, 415, 416),
    "DialogMediaSource.xml": (11, 13, 14, 18, 19, 20),
    "SmartPlaylistEditor.xml": (13, 14, 15, 20, 21),
    "SmartPlaylistRule.xml": (18, 19, 20),
    "DialogAddonInfo.xml": (6, 7, 8, 9, 10, 12, 13, 14),
    "DialogSettings.xml": (28, 29, 30),
    "customEmby.xml": (28, 29, 30),
    "DialogPVRChannelManager.xml": (4, 5, 6, 9, 30, 31, 35),
    "DialogPVRGroupManager.xml": (26, 27, 28, 29, 35),
    "DialogPVRGuideSearch.xml": (25, 26, 28, 29),
}
for fname, ids in contracts.items():
    r = tree(fname)
    for cid in ids:
        no_onclick(r, cid, fname)

# DlgActionButton 调用方：仅 DlgCloseButton 可带 Action(close)
for fn in (
    "DialogMusicInfo.xml",
    "DialogTextViewer.xml",
    "DialogVideoManager.xml",
    "EventLog.xml",
    "VideoOSDBookmarks.xml",
):
    r = ET.parse(SKIN / fn).getroot()
    for i in r.iter("include"):
        if i.get("content") == "DlgActionButton":
            if i.find("param[@name='onclick']") is not None:
                errors.append(f"{fn}: DlgActionButton 仍带 onclick 参数")
                break
            ok(f"{fn} DlgActionButton clean")

# 5) 键盘 300 完成 / 301 取消走 KeyboardKeyCell（不写 onclick，由 C++ 处理）
r = tree("DialogKeyboard.xml")
seen = {n.get("id") for n in r.iter("control") if n.get("id")}
for key_id in ("300", "301"):
    if key_id not in seen:
        errors.append(f"DialogKeyboard: 缺少 KeyboardKeyCell id={key_id}")
    else:
        ok(f"keyboard key {key_id}")

# 6) 新按钮纹理存在
for tex in ("button_action.png", "button_action_focus.png"):
    if not (MEDIA / tex).is_file():
        errors.append(f"缺少按钮纹理 {tex}")
    else:
        ok(tex)

if errors:
    print("SKIN BUTTON CONTRACT: FAIL")
    for e in errors:
        print("  ✗", e)
    sys.exit(1)
print(f"SKIN BUTTON CONTRACT: PASS ({stats['checks']} checks)")
