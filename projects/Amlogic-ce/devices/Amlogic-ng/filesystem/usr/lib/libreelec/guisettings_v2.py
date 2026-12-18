#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Kodi 21 guisettings.xml (CSettingsManager v2) XML helpers.

Kodi 21's CSettingsManager::LoadSetting() only accepts:
  * v1 legacy format: <category><subtag>value</subtag></category>
  * v2 format: <settings version="2"><setting id="category.setting">value</setting>...</settings>

Settings nested in a category wrapper with a full id and value="..." attribute
(<locale><setting id="locale.language" value="resource.language.zh_cn"/></locale>)
match neither parser path and are silently ignored by Kodi.  This module
normalizes such files to the v2 flat format before they are read by Kodi.
"""

from __future__ import annotations

import os
import shutil
import tempfile
from xml.etree import ElementTree as ET
from xml.etree.ElementTree import Element, ElementTree

SETTING_TAG = "setting"
# Sub-settings owned by CSettings::ISubSettings; their XML schema is NOT
# CSettingsManager v2 and must be preserved as-is.
PRESERVE_ROOT_TAGS = frozenset({"general", "resolutions", "viewstates"})


def _is_setting(node: Element) -> bool:
    return node.tag == SETTING_TAG


def _value_of(node: Element) -> str:
    return node.text if node.text is not None else ""


def _new_parser() -> ET.XMLParser:
    # Keep comments so a user's guisettings comments survive normalization.
    return ET.XMLParser(target=ET.TreeBuilder(insert_comments=True))


def parse_file(path: str) -> tuple[ElementTree[Element], Element]:
    tree = ET.parse(path, parser=_new_parser())
    root = tree.getroot()
    if root is None or root.tag != "settings":
        raise ValueError(f"unexpected root tag: {getattr(root, 'tag', None)!r}")
    return tree, root


def parse_text(text: str) -> Element:
    root = ET.fromstring(text, parser=_new_parser())
    if root.tag != "settings":
        raise ValueError(f"unexpected root tag: {root.tag!r}")
    return root


def validate_root(root: Element) -> None:
    """Reject structures Kodi cannot read: nested/duplicate/missing-id settings."""
    if root.tag != "settings":
        raise ValueError(f"unexpected root tag: {root.tag!r}")

    seen: set[str] = set()
    for parent in root.iter():
        if parent is root:
            continue
        for child in parent:
            if _is_setting(child):
                raise ValueError("nested <setting> is not valid in guisettings v2")

    for child in root:
        if not _is_setting(child):
            continue
        sid = child.get("id")
        if not sid:
            raise ValueError("direct <setting> has no id attribute")
        if sid in seen:
            raise ValueError(f"duplicate setting id: {sid}")
        seen.add(sid)


def normalize_root(root: Element) -> bool:
    """Convert legacy/hybrid layouts to Kodi-guardable v2 flat settings.

    Returns True when the tree was modified.  The caller must serialize/save
    when True is returned.  Validation runs at the end and raises ValueError
    on unrepairable corruption, before anything is written to disk.
    """
    changed = False

    # 1) Move nested <setting> nodes (v1-ish category wrappers) to root.
    for parent in list(root.iter()):
        if parent is root:
            continue
        for child in list(parent):
            if _is_setting(child):
                parent.remove(child)
                root.append(child)
                changed = True

    # 2) Drop emptied legacy wrapper elements (keep Kodi sub-settings nodes).
    for child in list(root):
        if not isinstance(child.tag, str):
            continue  # ET.Comment
        if child.tag in PRESERVE_ROOT_TAGS or child.tag == SETTING_TAG:
            continue
        if len(child) == 0 and not (child.text or "").strip():
            root.remove(child)
            changed = True

    # 3) Convert attribute-style value="..." to v2 text content.
    for node in [el for el in root if _is_setting(el)]:
        if "value" in node.attrib:
            value = node.attrib.pop("value")
            if not _value_of(node):
                node.text = value
            changed = True

    # 4) Drop duplicate direct settings; prefer the non-default entry.
    seen: dict[str, Element] = {}
    for node in [el for el in list(root) if _is_setting(el)]:
        sid = node.get("id")
        if not sid:
            continue
        if sid not in seen:
            seen[sid] = node
            continue
        kept = seen[sid]
        kept_default = kept.attrib.get("default", "").lower() == "true"
        node_default = node.attrib.get("default", "").lower() == "true"
        if kept_default and not node_default:
            kept.text = node.text
            kept.attrib.pop("default", None)
        root.remove(node)
        changed = True

    validate_root(root)
    return changed


def get_setting(root: Element, sid: str) -> Element | None:
    for node in root:
        if _is_setting(node) and node.get("id") == sid:
            return node
    return None


def get_text(root: Element, sid: str) -> str | None:
    node = get_setting(root, sid)
    if node is None:
        return None
    return _value_of(node)


def set_setting(
    root: Element,
    sid: str,
    value: str,
    only_if_default: bool = False,
) -> bool:
    """Set a v2 direct setting; returns True when the tree changed."""
    node = get_setting(root, sid)
    if node is None:
        new_node = ET.Element(SETTING_TAG, {"id": sid})
        new_node.text = value
        root.append(new_node)
        return True
    if only_if_default and node.attrib.get("default", "").lower() != "true":
        return False
    changed = _value_of(node) != value or "default" in node.attrib
    if _value_of(node) != value:
        node.text = value
    node.attrib.pop("default", None)
    return changed


def serialize(root: Element) -> str:
    validate_root(root)
    if hasattr(ET, "indent"):
        ET.indent(root, space="  ")
    body = ET.tostring(root, encoding="unicode")
    # Self-check before backup/write so a malformed write is impossible.
    parse_text(body)
    return '<?xml version="1.0" encoding="utf-8"?>\n' + body + "\n"


def save_settings(path: str, root: Element, backup_suffix: str = "") -> None:
    """Atomically replace path with the serialized tree; optional backup."""
    data = serialize(root)
    if backup_suffix:
        shutil.copy2(path, path + backup_suffix)
    directory = os.path.dirname(path) or "."
    fd, tmp_path = tempfile.mkstemp(prefix=".guisettings-", suffix=".tmp", dir=directory)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(data)
            fh.flush()
            os.fsync(fh.fileno())
        try:
            mode = os.stat(path).st_mode & 0o7777
            os.chmod(tmp_path, mode)
        except OSError:
            pass
        os.replace(tmp_path, path)
        try:
            dir_fd = os.open(directory, os.O_RDONLY)
            try:
                os.fsync(dir_fd)
            finally:
                os.close(dir_fd)
        except OSError:
            pass
    except OSError:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise
