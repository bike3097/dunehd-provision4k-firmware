#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""把 zhcn-extra.json 中的补充中文翻译合并进 Kodi zh_cn strings.po。

- 幂等：已存在且已翻译的 ID 不动；存在但 msgstr 为空的补上；不存在的追加。
- msgid 直接取 Kodi 核心英文包原始转义形式，保证与核心 ID 100% 匹配。
- 仅追加/补全翻译，不改动语言包原有任何条目。
用法: patch-zhcn.py <strings.po> <zhcn-extra.json>
"""
import json
import sys
from pathlib import Path


def po_escape(text: str) -> str:
    """把中文译文转成 PO 字符串内容（不含外层引号）。"""
    return text.replace("\\", "\\\\").replace('"', '\\"')


def load_translations(json_path: Path) -> dict:
    with open(json_path, encoding="utf-8") as f:
        data = json.load(f)
    return data


def scan_existing(po_text: str) -> dict:
    """返回 {msgctxt: msgstr}（仅记录已解析出的 msgstr 内容）。"""
    result = {}
    ctxt = None
    msgstr = None
    mode = None
    for line in po_text.splitlines():
        if line.startswith("msgctxt \""):
            if ctxt is not None:
                result[ctxt] = msgstr or ""
            ctxt = line[9:-1]
            msgstr = None
            mode = None
        elif line.startswith("msgid \""):
            mode = "id"
        elif line.startswith("msgstr \""):
            if ctxt is not None:
                msgstr = line[8:-1]
            mode = "str"
        elif line.startswith("\""):
            if mode == "str" and ctxt is not None:
                msgstr = (msgstr or "") + line[1:-1]
    if ctxt is not None:
        result[ctxt] = msgstr or ""
    return result


def fill_empty_msgstr(po_text: str, trans: dict) -> str:
    """对手头语言包里已存在但 msgstr 为空的 ID，就地填入译文。"""
    lines = po_text.splitlines(keepends=True)
    out = []
    i = 0
    filled = 0
    while i < len(lines):
        line = lines[i]
        if line.startswith("msgctxt \""):
            ctxt = line[9:-1].rstrip("\n")
            # 收集这一条目的行，直到下一个 msgctxt
            block = [line]
            i += 1
            while i < len(lines) and not lines[i].startswith("msgctxt \""):
                block.append(lines[i])
                i += 1
            if ctxt in trans and any(b.startswith("msgstr \"\"") for b in block):
                zh = po_escape(trans[ctxt]["zh"])
                newblock = []
                for b in block:
                    if b.startswith("msgstr \"\""):
                        newblock.append('msgstr "' + zh + '"\n')
                        filled += 1
                    else:
                        newblock.append(b)
                out.extend(newblock)
            else:
                out.extend(block)
            continue
        out.append(line)
        i += 1
    return "".join(out), filled


def main():
    if len(sys.argv) != 3:
        print("用法: patch-zhcn.py <strings.po> <zhcn-extra.json>", file=sys.stderr)
        sys.exit(2)
    po_path = Path(sys.argv[1])
    json_path = Path(sys.argv[2])
    if not po_path.is_file():
        print(f"[R26-i18n] 跳过：{po_path} 不存在", file=sys.stderr)
        sys.exit(0)
    trans = load_translations(json_path)
    po_text = po_path.read_text(encoding="utf-8")

    existing = scan_existing(po_text)

    # 1) 已存在但为空的，就地补
    po_text, filled = fill_empty_msgstr(po_text, trans)

    # 2) 完全不存在的，追加到文件末尾
    existing_after = scan_existing(po_text)
    to_append = []
    for ctxt, item in trans.items():
        if ctxt in existing_after and existing_after[ctxt]:
            continue
        msgid = item["en"]      # 已是 PO 原始转义形式
        zh = po_escape(item["zh"])
        to_append.append(f'\nmsgctxt "{ctxt}"\nmsgid "{msgid}"\nmsgstr "{zh}"\n')

    if to_append:
        # 保证末尾有换行再追加
        if not po_text.endswith("\n"):
            po_text += "\n"
        po_text += "".join(to_append)

    po_path.write_text(po_text, encoding="utf-8")
    print(f"[R26-i18n] zh_cn 补充翻译：就地补全 {filled} 条，追加 {len(to_append)} 条，共 {len(trans)} 条")


if __name__ == "__main__":
    main()
