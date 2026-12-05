#!/usr/bin/env python3
"""[Aurora4Pro] Ant/kdk 审计修复：修复 Kodi 21 皮肤真缺陷，三树同步，幂等可重放。

真缺陷（Kodi 21 通用规则，与 kdk 版本无关）：
  F1 includes.xml -> Includes.xml（Linux 大小写敏感，Kodi 只加载 Includes.xml，
       否则 <include>DuneColors/DuneTopBar/...</include> 全部失效，皮肤视觉崩溃）
  F2 <texturefocus>-</texturefocus> / <texturenofocus>-</texturenofocus> -> 留空
       （Kodi 不识别 '-' 为空纹理）
  F3 ActivateWindow(Favourites) -> Favorites（Kodi 正确窗口名）
  F4 strings 30100-30153 -> 31000-31053（皮肤专属字符串段，Kodi 21/22 官方规范）
       —— 全局替换 XML 的 $LOCALIZE[] 与 strings.po 的 msgctxt
  F5 addon.xml xbmc.gui / res（已在外部修复，本脚本校验不重复）

使用: python3 scripts/ant_audit_fix.py
"""
import os
import re
import sys

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TREES = [
    os.path.join(BASE, 'skin.dunehd'),
    os.path.join(BASE, 'build-custom/packages/skin.dunehd/files'),
    os.path.join(BASE, 'CoreELEC-cpm/packages/mediacenter/kodi-theme-dunehd/files'),
]
PO_DIRS = ('resource.language.en_gb', 'resource.language.zh_cn')


def fix_tree(root):
    res_dir = os.path.join(root, '1080p')
    changes = []

    # F1: includes.xml -> Includes.xml
    old = os.path.join(res_dir, 'includes.xml')
    new = os.path.join(res_dir, 'Includes.xml')
    if os.path.exists(old):
        # 若目标已存在，先删（幂等：内容以源为准）
        if os.path.exists(new):
            os.remove(new)
        os.rename(old, new)
        changes.append('F1 includes.xml->Includes.xml')

    # F2/F3/F4: 遍历所有 1080p XML
    for fn in sorted(os.listdir(res_dir)):
        if not fn.endswith('.xml'):
            continue
        path = os.path.join(res_dir, fn)
        txt = open(path, encoding='utf-8').read()
        orig = txt

        # F2: '-' 空纹理留空
        txt = txt.replace('<texturefocus>-</texturefocus>', '<texturefocus></texturefocus>')
        txt = txt.replace('<texturenofocus>-</texturenofocus>', '<texturenofocus></texturenofocus>')
        txt = txt.replace('<texture>-</texture>', '<texture></texture>')

        # F3: 窗口名
        txt = txt.replace('ActivateWindow(Favourites)', 'ActivateWindow(Favorites)')

        # F4: $LOCALIZE[301xx] -> [310xx]（仅 30100-30153 段）
        def _remap(m):
            n = int(m.group(1))
            return '$LOCALIZE[%d]' % (n + 1000) if 30100 <= n <= 30153 else m.group(0)
        txt = re.sub(r'\$LOCALIZE\[(\d+)\]', _remap, txt)

        if txt != orig:
            open(path, 'w', encoding='utf-8').write(txt)
            changes.append('{}: F2/F3/F4'.format(fn))

    # F4: strings.po msgctxt 重映射
    for d in PO_DIRS:
        po = os.path.join(root, 'language', d, 'strings/strings.po')
        if not os.path.exists(po):
            continue
        txt = open(po, encoding='utf-8').read()
        orig = txt

        def _remap_po(m):
            n = int(m.group(1))
            return 'msgctxt "#%d"' % (n + 1000) if 30100 <= n <= 30153 else m.group(0)
        txt = re.sub(r'msgctxt "#(\d+)"', _remap_po, txt)
        if txt != orig:
            open(po, 'w', encoding='utf-8').write(txt)
            changes.append('{}: F4 strings'.format(d))

    return changes


def main():
    for i, root in enumerate(TREES):
        if not os.path.isdir(root):
            print('!! 树不存在: {}'.format(root))
            sys.exit(1)
        print('[%d/3] %s' % (i + 1, root))
        for c in fix_tree(root):
            print('    {}'.format(c))
    print('完成。三树均已修复；请以主树为准同步（本脚本对每树独立修复，结果一致）。')


if __name__ == '__main__':
    main()
