#!/usr/bin/env python3
# [Aurora4Pro] 生成 Dune 风格播放页 VideoFullScreen.xml（可复现、可验证）
#
# 修复点（取证根因）：
#   1) 原 defaultcontrol=- 且 4 个按钮无 4 向导航 → 遥控器左右无法在控制条移动；
#      保持 defaultcontrol=-（Kodi 播放页惯例：不自动抢焦点，按方向键唤出 OSD），
#      但每个按钮补 onleft/onright/onup/ondown。
#   2) 新增快进(74)/快退(75)按钮，左右移动覆盖：75↔70↔71↔72↔73↔74（线性环绕）。
#   3) 按钮 onclick 用 kodi.wiki Action_IDs 确认的 PlayerControl(Forward)/PlayerControl(Rewind)
#      —— 与现有 PlayerControl(Previous/Play/Stop/Next) 同族，沙箱无法实机但 action 名取证可靠。
#   4) 保留原 OSD 顶部信息条/进度条/DV 标识/时间显示结构。
#
# 用法: python3 gen_videofullscreen.py -o <out.xml>

import argparse

# 按钮：id -> (label图标, x偏移, onclick, left, right, up, down)
BUTTONS = [
    (75, 'rewind.png',       0,   'PlayerControl(Rewind)',    75, 70, 75, 75),
    (70, 'prev.png',         70,  'PlayerControl(Previous)',  75, 71, 70, 70),
    (71, 'play.png',         140, 'PlayerControl(Play)',      70, 72, 71, 71),
    (72, 'stop.png',         210, 'PlayerControl(Stop)',      71, 73, 72, 72),
    (73, 'next.png',         280, 'PlayerControl(Next)',      72, 74, 73, 73),
    (74, 'fast_forward.png', 350, 'PlayerControl(Forward)',   73, 74, 74, 74),
]


def build():
    o = []
    o.append('<?xml version="1.0" encoding="UTF-8"?>\n')
    o.append('<window>\n')
    o.append('  <defaultcontrol>-</defaultcontrol>\n')
    o.append('  <allowoverlay>yes</allowoverlay>\n')
    o.append('  <controls>\n')
    o.append('    <include>DuneColors</include>\n')
    o.append('    <!-- 播放 OSD：Player.HasMedia 时可见 -->\n')
    o.append('    <control type="group">\n')
    o.append('      <visible>Player.HasMedia</visible>\n')
    o.append('      <animation type="Fade"><effect type="fade" start="0" end="100" time="200"/></animation>\n')
    # 顶部信息条
    o.append('      <control type="image"><posx>0</posx><posy>0</posy><width>1920</width><height>110</height><texture colordiffuse="B010141A">black.png</texture></control>\n')
    o.append('      <control type="label"><posx>50</posx><posy>18</posy><width>1400</width><height>50</height><font>DuneOSD</font><label>$INFO[VideoPlayer.Title]</label><textcolor>white</textcolor></control>\n')
    o.append('      <control type="label"><posx>50</posx><posy>68</posy><width>1400</width><height>36</height><font>DuneDetail</font><label>$INFO[VideoPlayer.VideoCodec] · $INFO[VideoPlayer.VideoResolution] · $INFO[VideoPlayer.AudioCodec] · $INFO[VideoPlayer.AudioChannels]</label><textcolor>steel</textcolor></control>\n')
    o.append('      <control type="label"><posx>1600</posx><posy>30</posy><width>280</width><height>50</height><font>DuneTopBar</font><label>DOLBY VISION</label><textcolor>accent</textcolor><align>right</align><visible>Player.HasMedia</visible></control>\n')
    # 底部进度条
    o.append('      <control type="image"><posx>0</posx><posy>960</posy><width>1920</width><height>120</height><texture colordiffuse="E010141A">black.png</texture></control>\n')
    o.append('      <control type="progress" id="60"><posx>60</posx><posy>975</posy><width>1800</width><height>16</height><info>Player.Percent</info><texturebg colordiffuse="60FFFFFF">black.png</texturebg><lefttexture colordiffuse="FF4A90D9">black.png</lefttexture><midtexture colordiffuse="FF4A90D9">black.png</midtexture><righttexture colordiffuse="FF4A90D9">black.png</righttexture><overlaytexture></overlaytexture></control>\n')
    o.append('      <control type="label"><posx>60</posx><posy>1000</posy><width>200</width><height>40</height><font>DuneDetail</font><label>$INFO[Player.Time]</label><textcolor>white</textcolor></control>\n')
    o.append('      <control type="label"><posx>1660</posx><posy>1000</posy><width>200</width><height>40</height><font>DuneDetail</font><label>$INFO[Player.Duration]</label><textcolor>white</textcolor><align>right</align></control>\n')
    # 控制按钮行
    o.append('      <control type="group">\n')
    o.append('        <posx>700</posx><posy>995</posy>\n')
    for cid, icon, x, onclick, nav_l, nav_r, nav_u, nav_d in BUTTONS:
        o.append('        <control type="button" id="%d">\n' % cid)
        o.append('          <posx>%d</posx><posy>0</posy><width>60</width><height>50</height>\n' % x)
        o.append('          <texturefocus colordiffuse="FF4A90D9">osd_icons/{}</texturefocus>\n'.format(icon))
        o.append('          <texturenofocus>osd_icons/{}</texturenofocus>\n'.format(icon))
        o.append('          <onclick>{}</onclick>\n'.format(onclick))
        o.append('          <onleft>%d</onleft><onright>%d</onright><onup>%d</onup><ondown>%d</ondown>\n' % (nav_l, nav_r, nav_u, nav_d))
        o.append('        </control>\n')
    o.append('      </control>\n')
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
        print('written: %s (%d bytes)' % (args.output, len(xml)))
    else:
        print(xml)


if __name__ == '__main__':
    main()
