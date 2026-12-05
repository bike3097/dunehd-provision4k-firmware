#!/usr/bin/env python3
# [Aurora4Pro] P5-1b: 在 VideoFullScreen.xml 播放控制条加"菜单"按钮（id=76）
# 显式 ActivateWindow(videoosd)，降低对遥控器 keymap 的 OSD 映射依赖。
# 门禁要求：新按钮必须接入现有 4 向导航链，无悬空目标。
# 幂等：检测 id=76 已存在则跳过。
# 用法: python3 patch-osd-entry.py
import os

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TREES = [
    os.path.join(BASE, 'skin.dunehd'),
    os.path.join(BASE, 'build-custom/packages/skin.dunehd/files'),
    os.path.join(BASE, 'CoreELEC-cpm/packages/mediacenter/kodi-theme-dunehd/files'),
]

MENU_BTN = '''        <control type="button" id="76">
          <posx>420</posx><posy>0</posy><width>60</width><height>50</height>
          <texturefocus colordiffuse="FF4A90D9">special_icons/controls_button_pop_up_icon_only.png</texturefocus>
          <texturenofocus>special_icons/controls_button_pop_up_icon_only.png</texturenofocus>
          <onclick>ActivateWindow(videoosd)</onclick>
          <onleft>74</onleft><onright>75</onright><onup>76</onup><ondown>76</ondown>
        </control>
'''


def patch(root):
    p = os.path.join(root, '1080p/VideoFullScreen.xml')
    txt = open(p, encoding='utf-8').read()
    if 'id="76"' in txt:
        print('  {}: id=76 已存在，跳过'.format(root))
        return
    # 74 按钮 onright 从 74 → 76（接入环）
    # 原: <onleft>73</onleft><onright>74</onright><onup>74</onup><ondown>74</ondown>
    old74 = '<onleft>73</onleft><onright>74</onright><onup>74</onup><ondown>74</ondown>'
    new74 = '<onleft>73</onleft><onright>76</onright><onup>74</onup><ondown>74</ondown>'
    if old74 not in txt:
        print('  !! {}: 74 导航锚点未命中'.format(root))
        return
    txt = txt.replace(old74, new74, 1)
    # 在 </control>（按钮 group 结束，即 id=74 之后那个）前插入菜单按钮
    anchor = '''        <control type="button" id="74">'''
    idx = txt.find(anchor)
    if idx < 0:
        print('  !! {}: 未找到 id=74'.format(root))
        return
    # 找 id=74 块结束 </control>
    end = txt.find('</control>', idx)
    end += len('</control>')
    txt = txt[:end] + '\n' + MENU_BTN.rstrip('\n') + txt[end:]
    open(p, 'w', encoding='utf-8').write(txt)
    print('  {}: +菜单按钮 id=76'.format(root))


def main():
    # 先重新生成 VideoOSD.xml（Close 修正）
    import subprocess
    import sys
    gen = os.path.join(BASE, 'scripts/gen_video_osd.py')
    subprocess.run([sys.executable, gen, '-o', os.path.join(TREES[0], '1080p/VideoOSD.xml')], check=True)
    import shutil
    for t in TREES[1:]:
        shutil.copy2(os.path.join(TREES[0], '1080p/VideoOSD.xml'), os.path.join(t, '1080p/VideoOSD.xml'))
    print('VideoOSD.xml 三树已更新（Close 修正）')
    for t in TREES:
        patch(t)


if __name__ == '__main__':
    main()
