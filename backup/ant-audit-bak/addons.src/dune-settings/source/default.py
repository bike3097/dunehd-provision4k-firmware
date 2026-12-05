# -*- coding: utf-8 -*-
# [Aurora4Pro] Dune HD 样式视频设置 addon
# 菜单文案对齐 Dune 原厂翻译表（dune_language_english.txt），
# 实际转换调用 vs10-engine.sh（复刻 cpm AMLUtils.cpp 决策矩阵）。
#
# 运行上下文：CoreELEC 上 Kodi 以 root 运行，脚本可写 dolby_vision_mode sysfs。
# 沙箱无 Kodi，本文件通过 python3 -m py_compile + 桩 xbmc 模块做语法/流程自检。

import os
import subprocess
import xbmc
import xbmcaddon
import xbmcgui

_addon = xbmcaddon.Addon()
L = _addon.getLocalizedString
ADDON_DIR = _addon.getAddonInfo('path')
VS10_SCRIPT = os.path.join(ADDON_DIR, 'vs10-engine.sh')

# 与 vs10-engine.sh 的 --policy 取值一一对应（见 VS10_ENGINE.md §4.1）
POLICIES = [
    ('auto',    30003),   # Auto → 按片源×电视能力自动决策
    ('bypass',  30006),   # 直通（原生 DV/HDR）
    ('hdr10',   30004),   # 强制转换到 HDR10
    ('sdr',     30005),   # 强制转换到 SDR
]

# 片源类型（对应 --source）
SOURCES = [
    ('auto',      30003),
    ('dv',        30026),
    ('hdr10',     30027),
    ('hdr10plus', 30028),
    ('hlg',       30029),
    ('sdr8',      30030),
    ('sdr10',     30031),
]


def _notify(msg):
    xbmcgui.Dialog().notification(L(30000), msg, icon=xbmcgui.NOTIFICATION_INFO, time=4000)


def _run_vs10(args):
    """调用 vs10-engine.sh，返回 (ok, output)。"""
    if not os.path.isfile(VS10_SCRIPT):
        return False, 'vs10-engine.sh missing: %s' % VS10_SCRIPT
    try:
        proc = subprocess.Popen(
            ['sh', VS10_SCRIPT] + args,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            universal_newlines=True,
        )
        out, _ = proc.communicate(timeout=20)
        return proc.returncode == 0, (out or '').strip()
    except Exception as e:  # noqa: BLE001 - addon 层需兜底任何异常
        return False, str(e)


def _show_result(ok, out, apply=False):
    title = L(30022) if (ok and apply) else (L(30023) if not ok else L(30020))
    xbmcgui.Dialog().textviewer(title, out or '(no output)')


def menu_conversion():
    """SDR/HDR 转换 + VS10 策略（Dune: video_setup_sdr_hdr_conversion）。"""
    labels = [L(sid) for _, sid in POLICIES]
    idx = xbmcgui.Dialog().select(L(30002), labels)
    if idx < 0:
        return
    policy = POLICIES[idx][0]

    # 片源类型
    src_labels = [L(sid) for _, sid in SOURCES]
    sidx = xbmcgui.Dialog().select(L(30007), src_labels)
    if sidx < 0:
        return
    source = SOURCES[sidx][0]

    # 先 dry-run 展示决策，再确认是否应用
    ok, out = _run_vs10(['--source', source, '--policy', policy, '--dry-run'])
    if not ok:
        _show_result(False, out)
        return
    if xbmcgui.Dialog().yesno(L(30001), out + '\n\n' + L(30032)):
        ok2, out2 = _run_vs10(['--source', source, '--policy', policy, '--apply'])
        _show_result(ok2, out2, apply=True)


def menu_probe():
    """探测电视/芯片 HDR/DV 能力（Dune: hdr_and_dovi_settings_dialog_title）。"""
    ok, out = _run_vs10(['--probe'])
    _show_result(ok, out)


def menu_preview():
    """查看当前自动决策（dry-run，不写节点）。"""
    ok, out = _run_vs10(['--dry-run'])
    _show_result(ok, out)


def _get_framerate_setting():
    """通过 JSON-RPC 读取 Kodi 自动帧率设置（video.adjustframerate）。"""
    rpc = ('{"jsonrpc":"2.0","method":"Settings.GetSettingValue",'
           '"params":{"setting":"video.adjustframerate"},"id":1}')
    try:
        import json
        resp = xbmc.executeJSONRPC(rpc)
        return json.loads(resp).get('result', {}).get('value')
    except Exception:  # noqa: BLE001
        return None


def _set_framerate_setting(value):
    rpc = ('{"jsonrpc":"2.0","method":"Settings.SetSettingValue",'
           '"params":{"setting":"video.adjustframerate","value":%s},"id":1}' % str(value))
    try:
        xbmc.executeJSONRPC(rpc)
        return True
    except Exception:  # noqa: BLE001
        return False


def menu_framerate():
    """自动帧率（Dune: video_setup_auto_framerate）——透传 Kodi 原生设置。"""
    cur = _get_framerate_setting()
    labels = [L(30015), L(30017), L(30018)]  # Off / On(start-stop) / Always
    values = [0, 1, 2]
    idx = xbmcgui.Dialog().select(
        '%s (%s: %s)' % (L(30012), L(30016), cur if cur is not None else '?'), labels)
    if idx < 0:
        return
    if _set_framerate_setting(values[idx]):
        _notify(L(30024) + ': ' + labels[idx])
    else:
        _notify(L(30023))


def main():
    items = [
        (L(30002), menu_conversion),   # SDR/HDR conversion
        (L(30012), menu_framerate),    # Auto framerate
        (L(30009), menu_probe),        # Probe capability
        (L(30010), menu_preview),      # Preview decision
    ]
    idx = xbmcgui.Dialog().select(L(30001), [x[0] for x in items])
    if idx >= 0:
        items[idx][1]()


if __name__ == '__main__':
    main()
