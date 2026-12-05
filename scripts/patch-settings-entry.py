#!/usr/bin/env python3
# [Aurora4Pro / Phase P2-G5] 在 Dune 皮肤 Home 右侧面板加"视频设置"入口，
# 点击 RunAddon(script.dune-settings) 打开 Dune 样式 HDR/DV/VS10 设置 addon。
# 同时向三树 zh_cn/en_gb strings.po 追加 #31133 字符串。幂等可重入。
import sys

# Home.xml 右侧面板里"系统信息"label 之后的锚点（用于插入可点击按钮）
ANCHOR = (
    '    <control type="label">\n'
    '      <posx>1720</posx><posy>200</posy><width>160</width><height>300</height>\n'
    '      <font>DuneDetail</font>\n'
    '      <label>$INFO[System.IPAddress]● $INFO[System.FreeSpace]● $INFO[System.Processor]● $INFO[System.MemoryUsage]</label>\n'
    '      <textcolor>steel</textcolor>\n'
    '    </control>\n'
)
NEW_BTN = (
    '    <!-- [Phase P2-G5] Dune 样式视频设置入口（HDR/DV/VS10/帧率） -->\n'
    '    <control type="button">\n'
    '      <posx>1720</posx><posy>515</posy><width>160</width><height>50</height>\n'
    '      <font>DuneLight</font><label>$LOCALIZE[31133]</label>\n'
    '      <textcolor>accent</textcolor><aligny>center</aligny>\n'
    '      <texturefocus></texturefocus><texturenofocus></texturenofocus>\n'
    '      <onclick>RunAddon(script.dune-settings)</onclick>\n'
    '    </control>\n'
)
MARKER = 'RunAddon(script.dune-settings)'

PO_ENTRY = {
    'zh_cn': '\nmsgctxt "#31133"\nmsgid "Video Settings / 视频设置"\nmsgstr "Video Settings / 视频设置"\n',
    'en_gb': '\nmsgctxt "#31133"\nmsgid "Video Settings / 视频设置"\nmsgstr "Video Settings / 视频设置"\n',
}


def patch_home(path):
    with open(path, 'r', encoding='utf-8') as f:
        s = f.read()
    if MARKER in s:
        print('  SKIP Home (已修改): {}'.format(path))
        return
    if ANCHOR not in s:
        print('  ⚠️ 锚点未找到，跳过: {}'.format(path))
        return
    s = s.replace(ANCHOR, ANCHOR + NEW_BTN, 1)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(s)
    print('  OK Home: {}'.format(path))


def patch_po(path, lang):
    with open(path, 'r', encoding='utf-8') as f:
        s = f.read()
    if '#31133' in s:
        print('  SKIP po (已修改): {}'.format(path))
        return
    s = s.rstrip('\n') + '\n' + PO_ENTRY[lang]
    with open(path, 'w', encoding='utf-8') as f:
        f.write(s)
    print('  OK po ({}): {}'.format(lang, path))


if __name__ == '__main__':
    # 用法: patch-settings-entry.py <skin_root> [<skin_root> ...]
    # skin_root 为皮肤 files/ 根（含 1080p/Home.xml 与 language/）
    if len(sys.argv) < 2:
        print('usage: patch-settings-entry.py <skin_root> [skin_root ...]')
        sys.exit(1)
    for root in sys.argv[1:]:
        patch_home('{}/1080p/Home.xml'.format(root))
        patch_po('{}/language/resource.language.zh_cn/strings/strings.po'.format(root), 'zh_cn')
        patch_po('{}/language/resource.language.en_gb/strings/strings.po'.format(root), 'en_gb')
