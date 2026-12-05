#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""[Aurora4Pro] 同步生成器模板与已修复的皮肤产物，防止重跑生成器回退缺陷。

背景：ant_audit_fix.py 修复了产物（301xx->311xx 字符串段、'-'空纹理留空、
Favourites->Favorites），但生成器/补丁脚本的模板仍是旧值，重跑会回退。
本脚本把同样的规则应用到 scripts/*.py 的模板字符串，幂等可重放。

使用: python3 scripts/sync_generators.py
"""
import os
import re

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS = os.path.join(BASE, 'scripts')

# 需要跳过自身（ant_audit_fix 用 30100-30153 作为匹配区间，不能改）
SKIP = {'ant_audit_fix.py', 'sync_generators.py'}


def remap_source(txt):
    changes = 0
    # 1) $LOCALIZE[301xx] -> [311xx]（仅在字符串字面量中，全局数值替换安全：30100-30153段）
    def _loc(m):
        n = int(m.group(1))
        return '$LOCALIZE[%d]' % (n + 1000) if 30100 <= n <= 30153 else m.group(0)
    new = re.sub(r'\$LOCALIZE\[(\d+)\]', _loc, txt)

    # 2) 模板中裸的 301xx 字符串 id（如 MENU_ITEMS 元组第二列、NEWS dict key）
    #    仅匹配独立整数 30100-30153，避免误伤注释里的年份/其他数字
    def _bare(m):
        n = int(m.group(0))
        return str(n + 1000) if 30100 <= n <= 30153 else m.group(0)
    new = re.sub(r'\b30(?:1\d\d)\b', _bare, new)

    # 3) '-' 空纹理 -> 留空（模板 XML 字符串）
    new = new.replace('<texturefocus>-</texturefocus>', '<texturefocus></texturefocus>')
    new = new.replace('<texturenofocus>-</texturenofocus>', '<texturenofocus></texturenofocus>')
    new = new.replace('<texture>-</texture>', '<texture></texture>')
    new = new.replace('<overlaytexture>-</overlaytexture>', '<overlaytexture></overlaytexture>')

    # 4) 窗口名
    new = new.replace('ActivateWindow(Favourites)', 'ActivateWindow(Favorites)')

    if new != txt:
        changes = 1
    return new, changes


def main():
    total = 0
    for fn in sorted(os.listdir(SCRIPTS)):
        if not fn.endswith('.py') or fn in SKIP:
            continue
        path = os.path.join(SCRIPTS, fn)
        txt = open(path, encoding='utf-8').read()
        new, ch = remap_source(txt)
        if ch:
            open(path, 'w', encoding='utf-8').write(new)
            print('  同步 %s' % fn)
            total += 1
    print('完成，同步 %d 个生成器。' % total)


if __name__ == '__main__':
    main()
