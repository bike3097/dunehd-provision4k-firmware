#!/usr/bin/env python3
# [Aurora4Pro / Phase 遥控器导航] 修复 Home.xml 主菜单焦点链
#
# 根因（取证）：8 个 group 有 id=50..57，但真正接收焦点的 <button> 无 id；
#   高亮 <visible>Control.HasFocus($PARAM[buttonid])</visible> 检测的是 group id，
#   group 不可聚焦 → 高亮永不亮、方向键导航失效。
# 修复：group 去掉 id，button 用 50..57（defaultcontrol=50 仍指向首个按钮），
#   并按 4 列×2 行网格补 onleft/onright/onup/ondown（含首尾环绕）。
#
# 幂等：检测到 button 已带 id 则跳过。三树共用本脚本。
import re
import sys

# id -> (left, right, up, down)
NAV = {
    50: (53, 51, 54, 54),
    51: (50, 52, 55, 55),
    52: (51, 53, 56, 56),
    53: (52, 50, 57, 57),
    54: (57, 55, 50, 50),
    55: (54, 56, 51, 51),
    56: (55, 57, 52, 52),
    57: (56, 54, 53, 53),
}

GROUP_RE = re.compile(r'<control type="group" id="(5[0-7])">')
BUTTON_RE = re.compile(
    r'(      <control type="button">\n'
    r'        <posx>0</posx><posy>0</posy><width>280</width><height>290</height>\n'
    r'        <texturefocus></texturefocus><texturenofocus></texturenofocus>\n'
    r'        <onclick>[^<]*</onclick>\n)'
    r'(      </control>)'
)


def patch(path):
    with open(path, 'r', encoding='utf-8') as f:
        s = f.read()

    if '<control type="button" id="50">' in s:
        print('  SKIP (已修复): {}'.format(path))
        return

    # 1) group 去掉 id（保留注释与结构）
    s, n_group = GROUP_RE.subn('<control type="group">', s)

    # 2) 按顺序给 8 个 button 加 id + 4 向导航
    counter = {'i': 0}

    def repl(m):
        i = counter['i']
        if i >= 8:
            return m.group(0)
        cid = 50 + i
        counter['i'] += 1
        nav_l, nav_r, nav_u, nav_d = NAV[cid]
        nav = (
            '        <onleft>%d</onleft>\n'
            '        <onright>%d</onright>\n'
            '        <onup>%d</onup>\n'
            '        <ondown>%d</ondown>\n' % (nav_l, nav_r, nav_u, nav_d)
        )
        new_btn = m.group(1).replace(
            '      <control type="button">',
            '      <control type="button" id="%d">' % cid, 1)
        # nav 插在 onclick 之后、</control> 之前
        return new_btn + nav + m.group(2)

    s, n_btn = BUTTON_RE.subn(repl, s)

    if n_group != 8 or n_btn != 8:
        print('  ⚠️ 匹配数异常 group=%d button=%d，跳过写入: %s' % (n_group, n_btn, path))
        return

    with open(path, 'w', encoding='utf-8') as f:
        f.write(s)
    print('  OK: %s (group=%d, button=%d)' % (path, n_group, n_btn))


if __name__ == '__main__':
    if len(sys.argv) < 2:
        print('usage: patch-home-focus.py <Home.xml> [Home.xml ...]')
        sys.exit(1)
    for p in sys.argv[1:]:
        patch(p)
