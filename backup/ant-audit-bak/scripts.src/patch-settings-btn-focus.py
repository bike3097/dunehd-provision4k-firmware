#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# [Aurora4Pro] 给 Home 右侧"视频设置"入口按钮（RunAddon）补 id=58 + 4 向导航。
# 系统化门禁 check-skin-focus.py 检出：该按钮无 id、无导航（P2-G5 引入时遗漏）。
# 幂等：检测 id=58 已存在则跳过。
import sys

OLD = ('    <control type="button">\n'
       '      <posx>1720</posx><posy>515</posy><width>160</width><height>50</height>\n'
       '      <font>DuneLight</font><label>$LOCALIZE[30133]</label>\n'
       '      <textcolor>accent</textcolor><aligny>center</aligny>\n'
       '      <texturefocus>-</texturefocus><texturenofocus>-</texturenofocus>\n'
       '      <onclick>RunAddon(script.dune-settings)</onclick>\n'
       '    </control>')
NEW = ('    <control type="button" id="58">\n'
       '      <posx>1720</posx><posy>515</posy><width>160</width><height>50</height>\n'
       '      <font>DuneLight</font><label>$LOCALIZE[30133]</label>\n'
       '      <textcolor>accent</textcolor><aligny>center</aligny>\n'
       '      <texturefocus>-</texturefocus><texturenofocus>-</texturenofocus>\n'
       '      <onclick>RunAddon(script.dune-settings)</onclick>\n'
       '      <onleft>58</onleft><onright>58</onright><onup>58</onup><ondown>58</ondown>\n'
       '    </control>')


def patch(path):
    with open(path, 'r', encoding='utf-8') as f:
        s = f.read()
    if '<control type="button" id="58">' in s:
        print('  SKIP: %s' % path)
        return
    if OLD not in s:
        print('  ⚠️ 锚点未找到: %s' % path)
        return
    s = s.replace(OLD, NEW, 1)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(s)
    print('  OK: %s' % path)


if __name__ == '__main__':
    for p in sys.argv[1:]:
        patch(p)
