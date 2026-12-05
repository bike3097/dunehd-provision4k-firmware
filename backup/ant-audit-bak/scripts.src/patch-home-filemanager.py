#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# [Aurora4Pro / Phase P3-G7] Home.xml 导航修正（可重入）：
#   1) id=56 原 Apps(30110/ActivateWindow(Programs)) -> File Manager(30112/ActivateWindow(FileManager))，图标 folder.png
#   2) id=57 原 Setup 误用 30112 -> 修正为 30111（Setup 的正确 id）
# 对传入的每个 Home.xml 原地修改；已修改过则跳过（幂等）。
import sys

APPS_LABEL = '<param name="label">$LOCALIZE[30110]</param>'
SETUP_LABEL = '<param name="label">$LOCALIZE[30112]</param>'
SETUP_LABEL_FIX = '<param name="label">$LOCALIZE[30111]</param>'
FM_LABEL = '<param name="label">$LOCALIZE[30112]</param>'
APPS_ICON = '<param name="icon">large_icons/apps.png</param>'
FM_ICON = '<param name="icon">large_icons/folder.png</param>'
APPS_ONCLICK = '<onclick>ActivateWindow(Programs)</onclick>'
FM_ONCLICK = '<onclick>ActivateWindow(FileManager)</onclick>'


def patch(path):
    with open(path, 'r', encoding='utf-8') as f:
        s = f.read()
    orig = s
    changed = []

    # 幂等：若已是 FileManager 则不动
    if FM_ONCLICK in s:
        print('  SKIP (已修改): %s' % path)
        return False

    # 只替换 id=56 块内的 Apps 三要素（用精确字符串全量替换，因这三者在本文件中各唯一）
    if APPS_ONCLICK in s and APPS_ICON in s and APPS_LABEL in s:
        s = s.replace(APPS_ICON, FM_ICON, 1)
        s = s.replace(APPS_LABEL, FM_LABEL, 1)
        s = s.replace(APPS_ONCLICK, FM_ONCLICK, 1)
        changed.append('id56 Apps->FileManager')

    # Setup 误用 30112：此时 30112 已被 id56 占用，需把 id57 的 30112 改为 30111。
    # 因为 replace 上面已把 id56 的 30110 换成 30112，现在文件里有两个 30112；
    # 用带 setup 图标的上下文精确替换。
    setup_ctx = ('<param name="icon">large_icons/setup.png</param>\n'
                 '        <param name="label">$LOCALIZE[30112]</param>')
    setup_ctx_fix = ('<param name="icon">large_icons/setup.png</param>\n'
                     '        <param name="label">$LOCALIZE[30111]</param>')
    if setup_ctx in s:
        s = s.replace(setup_ctx, setup_ctx_fix, 1)
        changed.append('id57 Setup 30112->30111')

    if s != orig:
        with open(path, 'w', encoding='utf-8') as f:
            f.write(s)
        print('  OK: %s (%s)' % (path, ', '.join(changed)))
        return True
    print('  NOCHANGE: %s' % path)
    return False


if __name__ == '__main__':
    if len(sys.argv) < 2:
        print('usage: patch-home-filemanager.py <Home.xml> [Home.xml ...]')
        sys.exit(1)
    for p in sys.argv[1:]:
        patch(p)
