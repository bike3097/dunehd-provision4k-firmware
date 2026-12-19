#!/usr/bin/env python3
"""[R164] 修复首次刷机向导焦点失败（Control 1500 in window 13001 has been asked to focus, but it can't）。

根因：upstream wizard XML 的 button 1500/1501 同时写了
  <visible>true</visible>
  <visible>!String.IsEmpty(Control.GetLabel(1500))</visible>
Kodi 解析会叠加 visible 条件；wizard.onInit() 里 showButton(1, ...) 设 label 后同一帧立即
setFocusId(1500)，此时 Control.GetLabel(1500) 尚未刷新为空 → 按钮被判定不可见 → 焦点失败 →
向导无焦点，遥控/UI 仿佛死机。去掉动态 visible，只保留 <visible>true</visible>；
按钮在 onInit 中由 Python 的 setVisible(False) 控制 1503/1504 等，不受影响。

用法: patch-r164-wizard-focus.py <wizard.xml>
幂等：重复执行不会重复插入。
"""

import re
import sys
from pathlib import Path

BLOCK_RE = re.compile(r'<control type="button" id="(1500|1501)">.*?</control>', re.S)
MARKER = "R164_WIZARD_FOCUS"


def patch_block(match):
    block = match.group(0)
    cid = match.group(1)
    if MARKER in block:
        return block
    dyn_re = re.compile(
        r"[ \t]*<visible>!String\.IsEmpty\(Control\.GetLabel\("
        + cid
        + r"\)\)</visible>[ \t]*\r?\n?"
    )
    new_block = dyn_re.sub("", block)
    # 只保留一个静态 visible=true；若缺失则在 </height> 后补
    if "<visible>true</visible>" not in new_block:
        if "</height>" in new_block:
            new_block = re.sub(
                r"([ \t]*</height>[ \t]*\r?\n)",
                r"\1                <visible>true</visible>\n",
                new_block,
                count=1,
            )
        else:
            new_block = new_block.replace(">", ">\n                <visible>true</visible>", 1)
    # 去掉可能存在的重复 <visible>true</visible>（只保留第一条）
    vis_true = re.compile(r"[ \t]*<visible>true</visible>[ \t]*\r?\n?")
    matches = list(vis_true.finditer(new_block))
    if len(matches) > 1:
        first = matches[0]
        for mt in reversed(matches[1:]):
            new_block = new_block[: mt.start()] + new_block[mt.end() :]
        new_block = new_block[: first.start()] + new_block[first.start() :]
    # 记录补丁标记（XML 注释，位于 control 内合法位置）
    if MARKER not in new_block:
        new_block = new_block.replace(
            ">",
            ">\n                <!-- %s: 移除动态 visible，避免 onInit setFocus 时被判定不可见 -->"
            % MARKER,
            1,
        )
    return new_block


def main():
    if len(sys.argv) != 2:
        print("usage: patch-r164-wizard-focus.py <wizard.xml>", file=sys.stderr)
        return 2
    p = Path(sys.argv[1])
    if not p.is_file():
        print("[R164][WARN] 文件不存在: %s" % p, file=sys.stderr)
        return 1
    text = p.read_text(encoding="utf-8")
    matches = list(BLOCK_RE.finditer(text))
    if len(matches) != 2:
        print(
            "[R164][WARN] 未找到预期的 1500/1501 按钮（找到 %d 个）" % len(matches),
            file=sys.stderr,
        )
        return 1
    new_text = BLOCK_RE.sub(patch_block, text)
    if new_text != text:
        p.write_text(new_text, encoding="utf-8")
        print("[R164] %s: 向导 1500/1501 焦点可见性补丁成功" % p.name)
    else:
        print("[R164] %s: 已包含焦点可见性补丁，跳过" % p.name)

    ok = True
    for m in BLOCK_RE.finditer(new_text):
        block = m.group(0)
        cid = m.group(1)
        if "<visible>true</visible>" not in block:
            ok = False
            print("[R164][WARN] button %s 缺少静态 visible=true" % cid, file=sys.stderr)
        if ("Control.GetLabel(%s)" % cid) in block:
            ok = False
            print("[R164][WARN] button %s 仍含依赖 GetLabel 的动态 visible" % cid, file=sys.stderr)
    if not ok:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
