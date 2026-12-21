#!/usr/bin/env python3
"""Expand Kodi skin <include> calls (including nested + params) into compact XML.

Used by smoke-test-dune to assert resolved controls instead of raw include call syntax.
Usage: skin_xml_expand.py <window.xml> <Includes.xml>
"""

import copy
import html
import re
import sys
import xml.etree.ElementTree as ET

PARAM_RE = re.compile(r"\$PARAM\[([^\]]+)\]")


def load_defs(includes_path):
    root = ET.parse(includes_path).getroot()
    return {i.get("name"): i for i in root.iter("include") if i.get("name")}


def sub_params(node, params):
    for elem in node.iter():
        for attr, val in list(elem.attrib.items()):
            if "$PARAM[" in val:
                elem.set(attr, PARAM_RE.sub(lambda m: params.get(m.group(1), m.group(0)), val))
        if elem.text and "$PARAM[" in elem.text:
            elem.text = PARAM_RE.sub(lambda m: params.get(m.group(1), m.group(0)), elem.text)
        if elem.tail and "$PARAM[" in elem.tail:
            elem.tail = PARAM_RE.sub(lambda m: params.get(m.group(1), m.group(0)), elem.tail)
    return node


def expand_node(parent, defs):
    out = []
    for child in list(parent):
        if child.tag == "include" and child.get("name") is None and child.get("file") is None:
            name = child.get("content") or (child.text or "").strip()
            inc_def = defs.get(name)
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
                clone = sub_params(copy.deepcopy(d), params)
                if clone.tag == "include" and clone.get("name") is None:
                    holder = ET.Element("holder")
                    holder.append(clone)
                    expand_node(holder, defs)
                    out.extend(list(holder))
                    continue
                if len(clone):
                    expand_node(clone, defs)
                out.append(clone)
        else:
            if child.get("name") is None:
                expand_node(child, defs)
            out.append(child)
    for c in list(parent):
        parent.remove(c)
    for c in out:
        parent.append(c)


def compact(elem):
    attrs = "".join(f' {k}="{html.escape(v, quote=True)}"' for k, v in elem.attrib.items())
    if len(elem):
        inner = "".join(compact(c) for c in elem)
        text = (elem.text or "").strip()
        return f"<{elem.tag}{attrs}>{text}{inner}</{elem.tag}>"
    text = elem.text or ""
    return f"<{elem.tag}{attrs}>{text}</{elem.tag}>"


def main():
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    window_path, includes_path = sys.argv[1], sys.argv[2]
    root = ET.parse(window_path).getroot()
    if not window_path.endswith("Includes.xml"):
        expand_node(root, load_defs(includes_path))
    print(compact(root))


if __name__ == "__main__":
    main()
