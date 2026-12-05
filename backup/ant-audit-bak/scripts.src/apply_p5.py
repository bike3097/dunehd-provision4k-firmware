#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# [Aurora4Pro] P5 皮肤 1:1 补全（系统化定位 → 最小修复 → 三树同步）
#
# 补全项（Dune 官方翻译表 osd_menu_*/controls_button_* 取证）：
#   P5-1 播放页 OSD 菜单 VideoOSD.xml（调用 gen_video_osd.py）
#   P5-2 播放页/主页红绿黄蓝功能键提示条（special_icons/controls_button_*.png 已存在）
#   P5-3 DialogVideoInfo 硬编码中文 → $LOCALIZE 双语（复用 30128/30129）
#   P5-4 strings.po 追加 OSD 菜单 30134-30148 + 关闭 30153 + 功能键 30149-30152
#
# 三树：skin.dunehd / build-custom/.../skin.dunehd/files / CoreELEC-cpm/.../kodi-theme-dunehd/files
# 用法: python3 apply_p5.py
import os
import re
import shutil
import subprocess
import sys

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TREES = [
    os.path.join(BASE, 'skin.dunehd'),
    os.path.join(BASE, 'build-custom/packages/skin.dunehd/files'),
    os.path.join(BASE, 'CoreELEC-cpm/packages/mediacenter/kodi-theme-dunehd/files'),
]
BAK = os.path.join(BASE, 'backup/p5-osd-bak')

# 双语字符串：string id -> (English, 中文)  —— 全部来自 Dune 官方翻译表
NEWS = {
    30134: ('Menu', '菜单'),
    30135: ('Playlist', '播放列表'),
    30136: ('Audio tracks', '音频曲目'),
    30137: ('Subtitles', '字幕'),
    30138: ('Time search', '时间搜寻'),
    30139: ('Zoom', '缩放'),
    30140: ('Picture settings', '图片设定'),
    30141: ('Audio sync correction', '音频同步处理校正'),
    30142: ('Deinterlacing mode', '取消隔行扫描模式'),
    30143: ('Teletext', '图文电视'),
    30144: ('3D mode', '3D 模式'),
    30145: ('Information', '信息'),
    30146: ('Extended information', '延展信息'),
    30147: ('DVD menu', 'DVD 菜单'),
    30148: ('Angle selection', '角度选项'),
    30149: ('Help', '帮助'),
    30150: ('Style', '风格'),
    30151: ('Skin', '皮肤'),
    30152: ('View', '浏览'),
    30153: ('Close', '关闭'),
}


def ensure_bak():
    os.makedirs(BAK, exist_ok=True)


def patch_strings(root):
    for lang in ('resource.language.en_gb', 'resource.language.zh_cn'):
        p = os.path.join(root, 'language', lang, 'strings/strings.po')
        if not os.path.exists(p):
            print('  !! 缺文件 %s' % p)
            continue
        txt = open(p, encoding='utf-8').read()
        existing = set(int(m) for m in re.findall(r'msgctxt "#(\d+)"', txt))
        add = []
        for sid in sorted(NEWS):
            if sid in existing:
                continue
            en, zh = NEWS[sid]
            # 双语固定字符串：两种语言文件 msgstr 均为 "English / 中文"（沿用现有惯例）
            label = '%s / %s' % (en, zh)
            add.append('\nmsgctxt "#%d"\nmsgid "%s"\nmsgstr "%s"\n' % (sid, label, label))
        if add:
            txt = txt.rstrip('\n') + '\n' + ''.join(add)
            open(p, 'w', encoding='utf-8').write(txt)
            print('  %s: +%d 条字符串' % (lang, len(add)))


def patch_videoinfo(root):
    p = os.path.join(root, '1080p/DialogVideoInfo.xml')
    if not os.path.exists(p):
        return
    txt = open(p, encoding='utf-8').read()
    txt = txt.replace('<label>播放</label>', '<label>$LOCALIZE[30128]</label>')
    txt = txt.replace('<label>返回</label>', '<label>$LOCALIZE[30129]</label>')
    open(p, 'w', encoding='utf-8').write(txt)
    print('  DialogVideoInfo: 硬编码中文 → $LOCALIZE')


def add_function_keys(xml_text, anchor, posx, posy):
    """生成红绿黄蓝功能键提示条（Dune controls_button_* + 双语 label）"""
    keys = [
        ('controls_button_red.png', 30149),
        ('controls_button_green.png', 30150),
        ('controls_button_yellow.png', 30151),
        ('controls_button_blue.png', 30152),
    ]
    lines = ['    <!-- [P5-2] Dune 红绿黄蓝功能键提示条 -->',
             '    <control type="group">',
             '      <posx>%d</posx><posy>%d</posy>' % (posx, posy)]
    for i, (icon, sid) in enumerate(keys):
        x = i * 150
        lines.append('      <control type="image"><posx>%d</posx><posy>0</posy><width>26</width><height>26</height><texture>special_icons/%s</texture></control>' % (x, icon))
        lines.append('      <control type="label"><posx>%d</posx><posy>0</posy><width>120</width><height>26</height><font>DuneLight</font><label>$LOCALIZE[%d]</label><textcolor>steel</textcolor><aligny>center</aligny></control>' % (x + 30, sid))
    lines.append('    </control>')
    bar = '\n'.join(lines) + '\n'
    return xml_text.replace(anchor, bar + anchor, 1)


def patch_videofullscreen(root):
    p = os.path.join(root, '1080p/VideoFullScreen.xml')
    if not os.path.exists(p):
        return
    txt = open(p, encoding='utf-8').read()
    if '[P5-2]' in txt:
        print('  VideoFullScreen: 功能键条已存在，跳过')
        return
    # 插在播放控制按钮 group 之后、外层 group 结束前；锚点用底部时间显示行
    anchor = '      <control type="label"><posx>1660</posx><posy>1000</posy>'
    if anchor in txt:
        txt = add_function_keys(txt, anchor, 700, 930)
        open(p, 'w', encoding='utf-8').write(txt)
        print('  VideoFullScreen: +功能键提示条')
    else:
        print('  !! VideoFullScreen 锚点未命中')


def gen_video_osd(root):
    out = os.path.join(root, '1080p/VideoOSD.xml')
    script = os.path.join(BASE, 'scripts/gen_video_osd.py')
    subprocess.run([sys.executable, script, '-o', out], check=True)
    print('  VideoOSD.xml 已生成')


def main():
    ensure_bak()
    src = TREES[0]
    for t in TREES:
        if not os.path.isdir(t):
            print('缺失皮肤树:', t)
            sys.exit(1)

    print('[1/4] 以主树生成 VideoOSD.xml:', src)
    gen_video_osd(src)

    print('[2/4] 三树补丁：strings / VideoInfo / VideoFullScreen')
    for t in TREES:
        print(' -', t)
        patch_strings(t)
        patch_videoinfo(t)
        patch_videofullscreen(t)

    print('[3/4] 三树同步 VideoOSD.xml')
    src_osd = os.path.join(src, '1080p/VideoOSD.xml')
    for t in TREES[1:]:
        shutil.copy2(src_osd, os.path.join(t, '1080p/VideoOSD.xml'))

    print('[4/4] 三树同步 strings（以主树为准）')
    for lang in ('resource.language.en_gb', 'resource.language.zh_cn'):
        src_po = os.path.join(src, 'language', lang, 'strings/strings.po')
        for t in TREES[1:]:
            shutil.copy2(src_po, os.path.join(t, 'language', lang, 'strings/strings.po'))
    print('完成。')


if __name__ == '__main__':
    main()
