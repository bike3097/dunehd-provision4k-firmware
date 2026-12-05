#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# [Aurora4Pro] P5-1: 生成 Dune 风格播放页 OSD 菜单 VideoOSD.xml（可复现、可验证）
#
# 系统化定位根因（有证据）：
#   Dune 固件 3917 行官方翻译表 osd_menu_* 定义 24+ 项播放菜单
#   （Playlist/Audio tracks/Subtitles/Time search/Zoom/Picture settings/
#    Audio sync/Deinterlacing/Teletext/3D/Information/DVD menu/Angle）。
#   当前皮肤 VideoFullScreen.xml 只有 6 个播放按钮，无任何 OSD 菜单入口。
#
# 修复机制（全部经 kodi.wiki Action_IDs / Window_IDs 取证，避免死配置）：
#   ActivateWindow(videoplaylist / seekbar / osdvideosettings / teletext)  —— Window IDs 表确认存在
#   Action(AudioNextLanguage/NextSubtitle/AspectRatio/audiodelay/StereoMode/  —— Action IDs 表确认存在
#          CodecInfo/PlayerProcessInfo/ShowVideoMenu/OSD)
#   VideoOSD.xml = Kodi 标准视频 OSD 菜单窗口（WINDOW_DIALOG_VIDEO_OSD, 12901），
#   播放时遥控器"菜单"键（OSD action）即弹出，符合 Dune 交互。
#
# 用法: python3 gen_video_osd.py -o <VideoOSD.xml>
import argparse

# (控件 id, 双语 string id, 官方 key, onclick) —— key 来自 Dune 翻译表，action 来自 Kodi Wiki
MENU = [
    (50, 30135, 'osd_menu_action_playlist',    'ActivateWindow(videoplaylist)'),
    (51, 30136, 'osd_menu_action_audio',       'Action(AudioNextLanguage)'),
    (52, 30137, 'osd_menu_action_subtitles',   'Action(NextSubtitle)'),
    (53, 30138, 'osd_menu_action_time_search', 'ActivateWindow(seekbar)'),
    (54, 30139, 'osd_menu_action_zoom',        'Action(AspectRatio)'),
    (55, 30140, 'osd_menu_action_picadj',      'ActivateWindow(osdvideosettings)'),
    (56, 30141, 'osd_menu_action_av_offset',   'Action(audiodelay)'),
    (57, 30142, 'osd_menu_action_deinterlacing_mode', 'ActivateWindow(osdvideosettings)'),
    (58, 30143, 'osd_menu_action_teletext',    'ActivateWindow(teletext)'),
    (59, 30144, 'osd_menu_action_3d_mode',     'Action(StereoMode)'),
    (60, 30145, 'osd_menu_action_info',        'Action(CodecInfo)'),
    (61, 30146, 'osd_menu_action_ext_epg',     'Action(PlayerProcessInfo)'),
    (62, 30147, 'osd_menu_action_dvd_root_menu', 'Action(ShowVideoMenu)'),
    (63, 30148, 'osd_menu_action_dvd_angle_switching', 'Action(ShowVideoMenu)'),
    (64, 30153, 'close',                       'Close'),
]

# 2 列网格：col0 = 50..57 (8 项), col1 = 58..64 (7 项)
COLS = [[50, 51, 52, 53, 54, 55, 56, 57], [58, 59, 60, 61, 62, 63, 64]]
POS = {cid: (c, r) for c, col in enumerate(COLS) for r, cid in enumerate(col)}


def neighbor(cid, direction):
    """计算 4 向导航目标；越界环绕，同行无对位则指向自身（门禁合法）。"""
    c, r = POS[cid]
    col = COLS[c]
    if direction in ('up', 'down'):
        return col[(r - 1) % len(col)] if direction == 'up' else col[(r + 1) % len(col)]
    other = COLS[1 - c]
    return other[r] if r < len(other) else cid


def build():
    by_id = {cid: (sid, key, click) for cid, sid, key, click in MENU}
    o = []
    o.append('<?xml version="1.0" encoding="UTF-8"?>\n')
    o.append('<!-- Dune 风格播放 OSD 菜单；菜单项取自 Dune 官方翻译表，action 取自 Kodi 21 官方 Action/Window IDs -->\n')
    o.append('<window type="dialog">\n')
    o.append('  <defaultcontrol>50</defaultcontrol>\n')
    o.append('  <allowoverlay>yes</allowoverlay>\n')
    o.append('  <controls>\n')
    o.append('    <include>DuneColors</include>\n')
    # 遮罩
    o.append('    <control type="image"><posx>0</posx><posy>0</posy><width>1920</width><height>1080</height><texture colordiffuse="C0080C12">black.png</texture></control>\n')
    # 面板
    o.append('    <control type="image"><posx>480</posx><posy>120</posy><width>960</width><height>840</height><texture colordiffuse="F0151E29">black.png</texture></control>\n')
    o.append('    <control type="image"><posx>480</posx><posy>120</posy><width>960</width><height>4</height><texture colordiffuse="FF4A90D9">black.png</texture></control>\n')
    # 标题
    o.append('    <control type="label"><posx>520</posx><posy>150</posy><width>880</width><height>60</height><font>DunePosterTitle</font><label>$LOCALIZE[30134]</label><textcolor>accent</textcolor><align>center</align></control>\n')
    # 菜单按钮（2 列）
    x0, y0, rowh, colw, btnw = 520, 240, 52, 440, 420
    for c in (0, 1):
        for r, cid in enumerate(COLS[c]):
            sid, key, click = by_id[cid]
            x = x0 + c * colw
            y = y0 + r * rowh
            up, down = neighbor(cid, 'up'), neighbor(cid, 'down')
            left, right = neighbor(cid, 'left'), neighbor(cid, 'right')
            o.append('    <!-- %s -->\n' % key)
            o.append('    <control type="button" id="%d">\n' % cid)
            o.append('      <posx>%d</posx><posy>%d</posy><width>%d</width><height>46</height>\n' % (x, y, btnw))
            o.append('      <font>DuneIconLabel</font><label>$LOCALIZE[%d]</label><textcolor>white</textcolor>\n' % sid)
            o.append('      <texturefocus colordiffuse="804A90D9">cut_images/selection.png</texturefocus><texturenofocus>-</texturenofocus>\n')
            o.append('      <align>center</align><aligny>center</aligny>\n')
            o.append('      <onclick>%s</onclick>\n' % click)
            o.append('      <onleft>%d</onleft><onright>%d</onright><onup>%d</onup><ondown>%d</ondown>\n' % (left, right, up, down))
            o.append('    </control>\n')
    o.append('  </controls>\n')
    o.append('</window>\n')
    return ''.join(o)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('-o', '--output')
    args = ap.parse_args()
    xml = build()
    if args.output:
        with open(args.output, 'w', encoding='utf-8') as f:
            f.write(xml)
        print('written: %s (%d bytes, %d menu items)' % (args.output, len(xml), len(MENU)))
    else:
        print(xml)


if __name__ == '__main__':
    main()
