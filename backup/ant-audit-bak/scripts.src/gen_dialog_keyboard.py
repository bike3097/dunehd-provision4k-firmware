#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# [Aurora4Pro] 生成 Dune 风格虚拟键盘 DialogKeyboard.xml（确定性、可复现）
#
# 机制依据（已取证，避免"死配置"）：
#   1) kodi.wiki List_of_Built_In_Controls → DialogKeyboard 标准 id：
#      edit=50, digits=100..109, A-Z=120..145, BackSpace=8, Done=300,
#      Cancel=301, Shift=302(radiobutton), Caps=303(radiobutton),
#      Symbols=304(radiobutton), CursorLeft=305, CursorRight=306, Space=310
#   2) 字母/数字按钮 label 带单引号（如 'A'），Kodi 键盘窗口内建：点击即把该字符
#      输入聚焦的 edit（skin.sio2 / reFocus 等真实皮肤均如此，无需 onclick）。
#   3) 功能键 onclick 用 kodi.wiki Action_IDs 中确认存在的 action：
#      BackSpace / Shift / Symbols / CursorLeft / CursorRight / Enter；
#      Cancel 用 Close。Space 用 label=' '（空格字符）。
#   4) 遥控器上下左右：每个按钮显式 onleft/onright/onup/ondown（几何最近邻，
#      同行/同列优先），保证方向键在键盘网格内正确移动。
#
# 用法: python3 gen_dialog_keyboard.py -o <out.xml>   （三树共用同一生成器）

import argparse

KEY_W, KEY_H = 94, 84
GAP_X, GAP_Y = 8, 8
GRID_X, GRID_Y = 420, 340

ROWS = [
    [('\'Q\'', 120), ('\'W\'', 121), ('\'E\'', 122), ('\'R\'', 123), ('\'T\'', 124),
     ('\'Y\'', 125), ('\'U\'', 126), ('\'I\'', 127), ('\'O\'', 128), ('\'P\'', 129)],
    [('\'A\'', 130), ('\'S\'', 131), ('\'D\'', 132), ('\'F\'', 133), ('\'G\'', 134),
     ('\'H\'', 135), ('\'J\'', 136), ('\'K\'', 137), ('\'L\'', 138)],
    [('\'Z\'', 139), ('\'X\'', 140), ('\'C\'', 141), ('\'V\'', 142), ('\'B\'', 143),
     ('\'N\'', 144), ('\'M\'', 145)],
]

POS = {}          # id -> (x, y, w, h)
NAV_PLACEHOLDER = '<!--NAV-{id}-->'


def btn(cid, label, x, y, w=KEY_W, h=KEY_H, onclick=None, ctype='button', indent='    '):
    POS[cid] = (x, y, w, h)
    oc = '      <onclick>%s</onclick>\n' % onclick if onclick else ''
    return (
        '{i}<control type="{t}" id="{id}">\n'
        '      <posx>{x}</posx><posy>{y}</posy><width>{w}</width><height>{h}</height>\n'
        '      <label>{label}</label>\n'
        '      <font>DuneIconLabel</font><align>center</align><aligny>center</aligny>\n'
        '      <texturenofocus colordiffuse="60FFFFFF">cut_images/selection.png</texturenofocus>\n'
        '      <texturefocus colordiffuse="FF4A90D9">cut_images/selection.png</texturefocus>\n'
        '      <textcolor>white</textcolor><textcolordim>dimwhite</textcolordim>\n'
        '{oc}      {nav}\n'
        '    </control>\n'
    ).format(i=indent, t=ctype, id=cid, x=x, y=y, w=w, h=h, label=label,
             oc=oc, nav=NAV_PLACEHOLDER.format(id=cid))


def nearest(cid, direction):
    x, y, w, h = POS[cid]
    cx, cy = x + w / 2, y + h / 2
    best, best_d = None, 1e18
    for oid, (ox, oy, ow, oh) in POS.items():
        if oid == cid:
            continue
        dx, dy = (ox + ow / 2) - cx, (oy + oh / 2) - cy
        if direction == 'left' and dx >= -1:
            continue
        if direction == 'right' and dx <= 1:
            continue
        if direction == 'up' and dy >= -1:
            continue
        if direction == 'down' and dy <= 1:
            continue
        main = abs(dx) if direction in ('left', 'right') else abs(dy)
        cross = abs(dy) if direction in ('left', 'right') else abs(dx)
        d = main + cross * 3
        if d < best_d:
            best, best_d = oid, d
    return best if best is not None else cid


def build():
    out = []
    out.append('<?xml version="1.0" encoding="UTF-8"?>\n')
    out.append('<window type="dialog">\n')
    out.append('  <defaultcontrol>50</defaultcontrol>\n')
    out.append('  <controls>\n')
    out.append('    <include>DuneColors</include>\n')
    out.append('    <control type="image"><posx>0</posx><posy>0</posy><width>1920</width><height>1080</height><texture colordiffuse="90080C12">black.png</texture></control>\n')
    out.append('    <control type="image"><posx>360</posx><posy>150</posy><width>1200</width><height>850</height><texture colordiffuse="F0151E29">black.png</texture></control>\n')
    out.append('    <control type="image"><posx>360</posx><posy>150</posy><width>1200</width><height>4</height><texture colordiffuse="FF4A90D9">black.png</texture></control>\n')
    out.append('    <control type="label"><posx>400</posx><posy>180</posy><width>1120</width><height>50</height><font>DuneTopBar</font><label>$INFO[Window.Property(header)]</label><textcolor>white</textcolor></control>\n')
    # 输入框：id=50；从输入框按 down 进入字母区第一行 Q(120)
    out.append('    <control type="edit" id="50"><posx>400</posx><posy>250</posy><width>1120</width><height>64</height><font>DuneOSD</font><texturefocus colordiffuse="804A90D9">cut_images/selection.png</texturefocus><texturenofocus colordiffuse="40FFFFFF">cut_images/selection.png</texturenofocus><textcolor>white</textcolor><onup>300</onup><ondown>120</ondown></control>\n')

    # QWERTY 三行
    for r, row in enumerate(ROWS):
        indent = GAP_X * 2 if r == 1 else (GAP_X * 5 if r == 2 else 0)
        for c, (label, cid) in enumerate(row):
            x = GRID_X + c * (KEY_W + GAP_X) + indent
            y = GRID_Y + r * (KEY_H + GAP_Y)
            out.append(btn(cid, label, x, y))

    # 数字行 1..9（id 100..108）
    y_digit = GRID_Y + 3 * (KEY_H + GAP_Y)
    for i in range(9):
        out.append(btn(100 + i, "'%d'" % (i + 1),
                       GRID_X + i * (KEY_W + GAP_X), y_digit))

    # 功能行：0 / Shift / Symbols / Space / ◀ / ▶ / Backspace / Done / Cancel
    y_fn = y_digit + (KEY_H + GAP_Y)
    fn = [
        (109, "'0'",       KEY_W,      None),
        (302, 'Shift',     KEY_W,      'Shift'),
        (304, 'Symbols',   KEY_W,      'Symbols'),
        (310, "' '",       KEY_W * 2 + GAP_X, None),
        (305, '◀',         KEY_W,      'CursorLeft'),
        (306, '▶',         KEY_W,      'CursorRight'),
        (8,   'Bksp',      KEY_W + GAP_X, 'BackSpace'),
        (300, 'Done',      KEY_W,      'Enter'),
        (301, 'Cancel',    KEY_W,      'Close'),
    ]
    fx = GRID_X
    for cid, label, w, onclick in fn:
        out.append(btn(cid, label, fx, y_fn, w=w, onclick=onclick))
        fx += w + GAP_X

    body = ''.join(out)
    # 填导航占位
    for cid in POS:
        nav = ('      <onleft>%d</onleft>\n'
               '      <onright>%d</onright>\n'
               '      <onup>%d</onup>\n'
               '      <ondown>%d</ondown>'
               % (nearest(cid, 'left'), nearest(cid, 'right'),
                  nearest(cid, 'up'), nearest(cid, 'down')))
        body = body.replace(NAV_PLACEHOLDER.format(id=cid), nav)
    body += '  </controls>\n'
    body += '</window>\n'
    return body


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('-o', '--output', help='输出文件（默认 stdout）')
    args = ap.parse_args()
    xml = build()
    if args.output:
        with open(args.output, 'w', encoding='utf-8') as f:
            f.write(xml)
        print('written: %s (%d bytes, %d buttons)' % (args.output, len(xml), len(POS)))
    else:
        print(xml)


if __name__ == '__main__':
    main()
