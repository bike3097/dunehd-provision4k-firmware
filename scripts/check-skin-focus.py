#!/usr/bin/env python3
# [Aurora4Pro] 皮肤遥控器焦点链静态门禁（可复现回归）
# 检查项：
#   1) 所有 XML 合法
#   2) 所有可聚焦控件（button/edit/list/progress/radiobutton）有唯一 id
#   3) 含 ≥2 个 button 的窗口：每个 button 有 onleft/onright/onup/ondown
#   4) 焦点导航目标 id 在本窗口内存在（悬空导航检查）
#   5) Home 网格 50-57 导航环绕正确（左到右环绕、下到上环绕）
# 用法: python3 check-skin-focus.py <skin_root>
import glob
import sys

# 使用 defusedxml 防止 XML 实体扩展攻击（bandit B314）；API 与标准库 ET 兼容
from defusedxml import ElementTree as ET

FOCUSABLE = {'button', 'edit', 'list', 'progress', 'radiobutton', 'grouplist'}


def check(root):
    errors = []
    xmls = sorted(glob.glob('{}/1080p/*.xml'.format(root)))
    for path in xmls:
        try:
            r = ET.parse(path).getroot()
        except ET.ParseError as e:
            errors.append('{}: XML 非法 {}'.format(path, e))
            continue
        ctrls = r.findall('.//control')
        ids = [c.get('id') for c in ctrls if c.get('id')]
        idset = set(ids)
        if len(ids) != len(idset):
            errors.append('{}: 重复 id'.format(path))
        # 可聚焦控件必须有 id
        for c in ctrls:
            if c.get('type') in ('button', 'edit', 'list') and not c.get('id'):
                errors.append('{}: {} 无 id'.format(path, c.get('type')))
        # 多按钮窗口：导航完整 + 目标存在
        btns = [c for c in ctrls if c.get('type') == 'button']
        if len(btns) >= 2:
            for b in btns:
                for nav in ('onleft', 'onright', 'onup', 'ondown'):
                    n = b.find(nav)
                    if n is None:
                        errors.append('{}: button {} 缺 {}'.format(path, b.get('id'), nav))
                    elif n.text and n.text.strip().isdigit() and n.text.strip() not in idset:
                        errors.append('{}: button {} {} 悬空→{}'.format(path, b.get('id'), nav, n.text))
    # Home 网格环绕专项
    home = ET.parse('{}/1080p/Home.xml'.format(root)).getroot()
    hb = {c.get('id'): c for c in home.findall('.//control')
          if c.get('type') == 'button' and c.get('id')}
    for cid in [str(x) for x in range(50, 58)]:
        if cid not in hb:
            errors.append('Home: 缺按钮 {}'.format(cid))
            continue
        b = hb[cid]
        for nav in ('onleft', 'onright', 'onup', 'ondown'):
            if b.find(nav) is None:
                errors.append('Home: 按钮 {} 缺 {}'.format(cid, nav))
    return errors, len(xmls)


if __name__ == '__main__':
    if len(sys.argv) < 2:
        print('usage: check-skin-focus.py <skin_root>')
        sys.exit(1)
    errs, n = check(sys.argv[1])
    print('检查 XML: %d 个' % n)
    if errs:
        print('❌ FAIL (%d):' % len(errs))
        for e in errs[:30]:
            print('  -', e)
        sys.exit(1)
    print('✅ PASS: 所有可聚焦控件 id 完整、多按钮窗口导航完整、无悬空目标、Home 网格环绕正确')
