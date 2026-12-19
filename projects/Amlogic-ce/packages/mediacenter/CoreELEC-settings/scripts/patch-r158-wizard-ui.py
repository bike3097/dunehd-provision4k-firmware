#!/usr/bin/env python3
"""[R158] 修复首次刷机设置向导 SSH/SMB 单选按钮文字垂直偏上问题。

上游 CoreELEC-settings 的 skins/Default/1080i/service-CoreELEC-Settings-wizard.xml
中 1406/1407 两个 radiobutton（SSH / Samba）未声明字体、文字色与垂直对齐，
在 1080p 皮肤字体下文字按默认顶部对齐绘制，看起来落在方框上沿/偏上。
本补丁为这两个控件显式补齐与 1401/1402 一致的 font13_title + 白色 + 垂直居中，
并保留 textoffsetx=45 与原有九宫格按钮贴图。

用法: patch-r158-wizard-ui.py <wizard.xml>
幂等：重复执行不会重复插入。
"""

import re
import sys
from pathlib import Path

MARKER = "R158_WIZARD_RADIO_ALIGN"
RADIO_RE = re.compile(
    r'<control type="radiobutton" id="(1406|1407)">.*?</control>',
    re.S,
)


def patch_block(match):
    block = match.group(0)
    if MARKER in block or "<aligny>center</aligny>" in block:
        return block
    label = re.search(r"[ \t]*<label\s*/>[^\n]*\n", block)
    if not label:
        return block
    indent_match = re.match(r"([ \t]*)", label.group(0))
    indent = indent_match.group(1) if indent_match else ""
    props = (
        f"{indent}<!-- {MARKER}: 显式垂直居中，避免文字偏上/落在方框外 -->\n"
        f"{indent}<font>font13_title</font>\n"
        f"{indent}<textcolor>white</textcolor>\n"
        f"{indent}<align>left</align>\n"
        f"{indent}<aligny>center</aligny>\n"
    )
    pos = label.end()
    return block[:pos] + props + block[pos:]


def main():
    if len(sys.argv) != 2:
        print("usage: patch-r158-wizard-ui.py <wizard.xml>", file=sys.stderr)
        return 2
    p = Path(sys.argv[1])
    if not p.is_file():
        print("[R158][WARN] 文件不存在: %s" % p, file=sys.stderr)
        return 1
    text = p.read_text(encoding="utf-8")
    found = RADIO_RE.findall(text)
    if len(found) != 2:
        print(
            "[R158][WARN] 未找到预期的 1406/1407 单选按钮（找到 %d 个）" % len(found),
            file=sys.stderr,
        )
        return 1
    new_text = RADIO_RE.sub(patch_block, text)
    if new_text != text:
        p.write_text(new_text, encoding="utf-8")
        print("[R158] %s: SSH/SMB 单选按钮对齐补丁成功" % p.name)
    else:
        print("[R158] %s: 已包含对齐补丁，跳过" % p.name)
    if all(
        MARKER in m.group(0) or "<aligny>center</aligny>" in m.group(0)
        for m in RADIO_RE.finditer(new_text)
    ):
        return 0
    print("[R158][WARN] 补丁后仍有单选按钮未垂直居中", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
