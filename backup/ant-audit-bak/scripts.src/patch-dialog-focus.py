#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# [Aurora4Pro / Phase 遥控器导航] 给 2 按钮对话框补左右/上下导航（幂等）
#   DialogConfirm.xml: id 50(Yes) / 51(No)
#   DialogVideoInfo.xml: id 50(Play) / 51(Close)
# 两个按钮互相环绕；list/单控件窗口不处理（Kodi 内建已覆盖）。
import re
import sys

FILES = {'DialogConfirm.xml', 'DialogVideoInfo.xml'}
BTN_RE = re.compile(r'(<control type="button" id="(50|51)">)')


def patch(path):
    name = path.rsplit('/', 1)[-1]
    if name not in FILES:
        return
    with open(path, 'r', encoding='utf-8') as f:
        s = f.read()
    if '<onleft>' in s:
        print('  SKIP (已修复): %s' % name)
        return
    # 在每个 button 的 </control> 前插入导航（用 button 块起点定位到最近 </control>）
    out, pos = [], 0
    for m in BTN_RE.finditer(s):
        cid = m.group(2)
        other = '51' if cid == '50' else '50'
        out.append(s[pos:m.start()])
        # 找该 button 块的结束 </control>
        end = s.find('</control>', m.end())
        block = s[m.start():end + len('</control>')]
        nav = ('\n      <onleft>%s</onleft><onright>%s</onright>'
               '<onup>%s</onup><ondown>%s</ondown>' % (other, other, cid, cid))
        out.append(block[:-len('</control>')] + nav + '\n    </control>')
        pos = end + len('</control>')
    out.append(s[pos:])
    s2 = ''.join(out)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(s2)
    print('  OK: %s' % name)


if __name__ == '__main__':
    for p in sys.argv[1:]:
        patch(p)
