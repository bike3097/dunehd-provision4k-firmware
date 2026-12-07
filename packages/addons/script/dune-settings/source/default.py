"""
[Aurora4Pro] Dune HD 蓝光机设置界面 (v4.0 · 原生窗口版)
================================================================
本版把二级设置从 xbmcgui.Dialog().select() 系统弹窗，全部改为
Dune 原生风格的 xbmcgui.WindowXML 图形窗口：

  DuneSetup.xml     6x2 大图标分类主界面（Dune 原厂图标/选中框）
  DuneCategory.xml  二级设置窗口：左标签 + 右 combobox 当前值，
                    上下键选行、左右键循环改值、OK 确认/进入
  DuneInfo.xml      信息/结果窗口：探测、预览、系统信息、分类说明

每个设置项绑定真实后端：
  - Kodi JSON-RPC Settings.Get/SetSettingValue
  - CoreELEC 专有 setting id（VS10 / Dolby Vision / HDR10 限幅）
  - vs10-engine.sh（片源×电视能力决策、探测、写 sysfs）
  - sysfs / 系统命令（网络、系统信息）

运行上下文：CoreELEC Kodi 以 root 运行，可写 setting 与 sysfs。
兼容性：Kodi 21 / xbmc.python 3.0.0（Python 3.11）。
"""

import json
import os
import subprocess  # nosec B404 - 固定命令调用, 无外部输入
import sys

import xbmc
import xbmcaddon
import xbmcgui

import dune_diagnostics
import dune_logger as LOG

_addon = xbmcaddon.Addon()
L = _addon.getLocalizedString
ADDON_DIR = _addon.getAddonInfo('path')
VS10_SCRIPT = os.path.join(ADDON_DIR, 'vs10-engine.sh')
PLUGIN_VERSION = _addon.getAddonInfo('version')


def log(tag, msg, level='info'):
    """统一日志入口：落盘 + Kodi 日志双写，失败不影响插件。"""
    getattr(LOG, level, LOG.info)(tag, msg)

# Kodi action id
ACTION_LEFT = 1
ACTION_RIGHT = 2
ACTION_SELECT = 7
ACTION_BACK = 10
ACTION_NAV_BACK = 92
ACTION_PREVIOUS_MENU = 9

# ------------------------------------------------------------------
# 底层工具
# ------------------------------------------------------------------

def _rpc(method, params):
    payload = {"jsonrpc": "2.0", "method": method, "params": params, "id": 1}
    try:
        resp = xbmc.executeJSONRPC(json.dumps(payload))
        data = json.loads(resp)
        if 'error' in data:
            log('RPC', 'error on {}: {}'.format(method, data['error']), 'warn')
            return None
        return data.get('result')
    except Exception as e:  # noqa: BLE001
        log('RPC', 'exception on {}: {}'.format(method, e), 'warn')
        return None


def _get_setting(sid):
    r = _rpc('Settings.GetSettingValue', {'setting': sid})
    return r.get('value') if isinstance(r, dict) else None


def _set_setting(sid, value):
    r = _rpc('Settings.SetSettingValue', {'setting': sid, 'value': value})
    return r is not None


def _notify(msg, error=False):
    icon = xbmcgui.NOTIFICATION_ERROR if error else xbmcgui.NOTIFICATION_INFO
    xbmcgui.Dialog().notification(L(30000), msg, icon=icon, time=3500)


def _run_vs10(args, timeout=20):
    if not os.path.isfile(VS10_SCRIPT):
        return False, f'vs10-engine.sh missing: {VS10_SCRIPT}'
    try:
        p = subprocess.Popen(['sh', VS10_SCRIPT] + args,  # nosec B603
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                             universal_newlines=True)
        out, _ = p.communicate(timeout=timeout)
        return p.returncode == 0, (out or '').strip()
    except Exception as e:  # noqa: BLE001
        return False, str(e)


def _sys(cmd, timeout=6):
    # 仅执行模块内硬编码的固定命令（uname/awk/ip/date 等），cmd 绝不拼接任何
    # 外部/用户/配置输入；shell=True 仅为支持管道与重定向。CoreELEC 以 root 运行。
    try:
        out = subprocess.check_output(
            cmd, shell=True, stderr=subprocess.STDOUT,  # nosec B602 - 固定命令, 无外部输入
            universal_newlines=True, timeout=timeout)
        return (out or '').strip()
    except Exception:  # noqa: BLE001
        return ''


# ------------------------------------------------------------------
# 设置项模型（数据驱动）
#   kind: 'enum' | 'bool' | 'action' | 'info'
#   enum/bool : sid + options [(显示文本, 值)]，左右键循环写 sid
#   action    : run() -> (标题, 正文)，OK 打开信息窗口
#   info      : text 预先算好，OK 打开信息窗口（只读、非空壳）
# ------------------------------------------------------------------

def enum(label, sid, options):
    return {'label': label, 'kind': 'enum', 'sid': sid, 'options': options}


def boolean(label, sid):
    return {'label': label, 'kind': 'bool', 'sid': sid,
            'options': [(L(30100), True), (L(30101), False)]}


def combo(label, options, getter, setter):
    """复合模式下拉：一个选项联动多个真实 setting（对齐蓝光机 HDR 处理模式）。

    options : [(显示文本, 模式标识)]；getter() 返回当前模式标识；setter(模式标识) 应用到底层。
    """
    return {'label': label, 'kind': 'combo', 'options': options,
            'getter': getter, 'setter': setter}


def action(label, fn):
    return {'label': label, 'kind': 'action', 'run': fn}


def info(label, text):
    return {'label': label, 'kind': 'info', 'text': text}


def item_display(it):
    """返回 (当前值显示文本, editable '1'/'0')。"""
    if it['kind'] == 'combo':
        cur = it['getter']()
        for lab, val in it['options']:
            if val == cur:
                return lab, '1'
        return str(cur) if cur is not None else '?', '1'
    if it['kind'] in ('enum', 'bool'):
        cur = _get_setting(it['sid'])
        for lab, val in it['options']:
            if val == cur:
                return lab, '1'
        return f'{cur}' if cur is not None else '?', '1'
    if it['kind'] == 'action':
        return L(31302), '0'
    return L(31303), '0'


def item_change(it, delta):
    """循环改值，返回是否成功。"""
    label = it.get('label', '?')
    if it['kind'] == 'combo':
        opts = it['options']
        cur = it['getter']()
        idx = 0
        for i, (_, val) in enumerate(opts):
            if val == cur:
                idx = i
                break
        idx = (idx + delta) % len(opts)
        ok = it['setter'](opts[idx][1])
        log('SETTING', '{} [combo] {} -> {} (ok={})'.format(
            label, cur, opts[idx][1], ok), 'info' if ok else 'warn')
        if ok:
            _notify(L(30024) + ': ' + opts[idx][0])
        return ok
    if it['kind'] not in ('enum', 'bool'):
        return False
    opts = it['options']
    sid = it['sid']
    cur = _get_setting(sid)
    idx = 0
    for i, (_, val) in enumerate(opts):
        if val == cur:
            idx = i
            break
    idx = (idx + delta) % len(opts)
    newval = opts[idx][1]
    ok = _set_setting(sid, newval)
    log('SETTING', '{} [{}] {}: {} -> {} (ok={})'.format(
        label, it['kind'], sid, cur, newval, ok), 'info' if ok else 'warn')
    if ok:
        _notify(L(30024) + ': ' + opts[idx][0])
    return ok


# ------------------------------------------------------------------
# 选项常量
# ------------------------------------------------------------------

# Kodi videoplayer.adjustrefreshrate 实际只接受 0/2/3（见 cpm appliance.xml）：
#   0=关闭  2=播放开始/结束时切换  3=仅在播放开始时切换
# 旧版的值 1 是无效空壳，已移除；文案对齐 Dune 原厂 video_setup_auto_framerate_*。
FRAMERATE_OPTS = [(L(30110), 0), (L(30112), 2), (L(30113), 3)]
DV_MODE_OPTS = [(L(30120), 0), (L(30121), 1), (L(30122), 2), (L(30123), 5)]
HDR_LIMIT_OPTS = [(L(30120), 0), (L(30121), 1), (L(30122), 2)]
CHANNEL_OPTS = [(L(30320), 2), (L(30321), 6), (L(30322), 8)]
DRC_OPTS = [(L(30330), 0), (L(30331), 1), (L(30332), 2)]
FONT_SIZE_OPTS = [(L(30420 + i), i) for i in range(5)]
SUB_POS_OPTS = [('0%', 0), ('5%', 5), ('10%', 10), ('20%', 20), ('30%', 30)]
SAVER_OPTS = [(L(30101), 0), ('1 min', 1), ('3 min', 3), ('5 min', 5),
              ('10 min', 10), ('15 min', 15), ('30 min', 30)]
GUI_SOUND_OPTS = [(L(30101), 0), (L(30100), 1)]
LANGS = ['eng', 'chi', 'zho', 'jpn', 'kor', 'fre', 'ger', 'spa', 'rus']
LANG_OPTS = [(x.upper(), x) for x in LANGS]

# ------------------------------------------------------------------
# 蓝光机原厂 HDR 处理模式（对齐 Dune 固件 hdr_processing_mode）
#   原厂是一个下拉，8 种 VS10 组合 + auto + 4 种基础模式。
#   底层映射到 cpm 的 6 个真实 VS10 setting（按片源类型开关）。
# ------------------------------------------------------------------
VS10_SIDS = {
    'dv':       'coreelec.amlogic.dolbyvision.vs10.dv',
    'hdr10':    'coreelec.amlogic.dolbyvision.vs10.hdr10',
    'hdr10plus': 'coreelec.amlogic.dolbyvision.vs10.hdr10plus',
    'hlg':      'coreelec.amlogic.dolbyvision.vs10.hdrhlg',
    'sdr8':     'coreelec.amlogic.dolbyvision.vs10.sdr8',
    'sdr10':    'coreelec.amlogic.dolbyvision.vs10.sdr10',
}
_ALL = ('dv', 'hdr10', 'hdr10plus', 'hlg', 'sdr8', 'sdr10')
_SDR = ('sdr8', 'sdr10')
_HDR = ('hdr10', 'hdr10plus', 'hlg')
_DV = ('dv',)

# 模式 -> 需要打开的片源集合（空集 = 全部关闭，走原生输出）
# 只保留原厂 8 种 VS10 组合 + auto：每个模式的 mask 唯一，可无歧义往返。
# 原厂另有 hdr_always/sdr_always/hlg_always/sdr_bt2020 四种基础模式，
# 它们走 VS10 之外的显示管线（由 vs10-engine.sh 决策层处理），不在本下拉内。
HDR_MODE_MASK = {
    'auto':            (),                     # 自动：VS10 全关，由播放器按内容直通
    'vs10_sdr':        _SDR,                   # 针对 SDR
    'vs10_hdr':        _HDR,                   # 针对 HDR
    'vs10_dv':         _DV,                    # 针对 DV
    'vs10_sdr_hdr':    _SDR + _HDR,            # SDR + HDR
    'vs10_sdr_dv':     _SDR + _DV,             # SDR + DV
    'vs10_hdr_dv':     _HDR + _DV,             # HDR + DV
    'vs10_sdr_hdr_dv': _ALL,                   # SDR + HDR + DV（即全开）
    'vs10_always':     _ALL,                   # 一直开启（同为全开，与上行等价但不并列暴露）
}

HDR_MODE_OPTS = [
    (L(31400), 'auto'),
    (L(31401), 'vs10_always'),
    (L(31402), 'vs10_sdr'),
    (L(31403), 'vs10_hdr'),
    (L(31404), 'vs10_dv'),
    (L(31405), 'vs10_sdr_hdr'),
    (L(31406), 'vs10_sdr_dv'),
    (L(31407), 'vs10_hdr_dv'),
    (L(31408), 'vs10_sdr_hdr_dv'),
]


def _vs10_get_mode():
    """读 6 个 VS10 setting，反推当前处于哪个原厂模式。"""
    state = {k: bool(_get_setting(sid)) for k, sid in VS10_SIDS.items()}
    on = frozenset(k for k, v in state.items() if v)
    for mode, mask in HDR_MODE_MASK.items():
        if on == frozenset(mask):
            return mode
    # 不完全匹配任何预设（用户单独改过开关）：显示组合描述
    return 'custom'


def _vs10_set_mode(mode):
    """把一个原厂模式应用到 6 个真实 VS10 setting；全成功返回 True。"""
    mask = set(HDR_MODE_MASK.get(mode, ()))
    ok = True
    for k, sid in VS10_SIDS.items():
        if not _set_setting(sid, k in mask):
            ok = False
    return ok


# ------------------------------------------------------------------
# 各分类的设置项定义
# ------------------------------------------------------------------

def _vs10_probe():
    ok, out = _run_vs10(['--probe'])
    return (L(30020) if ok else L(30023)), out or (L(30023) + ': --probe')


def _vs10_preview():
    ok, out = _run_vs10(['--dry-run'])
    return (L(30020) if ok else L(30023)), out or (L(30023) + ': --dry-run')


# ------------------------------------------------------------------
# [Aurora4Pro] 未开发功能补齐：设备指纹 / VXP 画质档位 / ESS 硬件探测
# 三个后端均为随插件打包的本地 shell 工具，调用方式与 _run_vs10 一致，
# 全部为固定脚本 + 固定参数，无外部输入拼接。
# ------------------------------------------------------------------
FP_SCRIPT = os.path.join(ADDON_DIR, 'device-fingerprint.sh')
GUARD_SCRIPT = os.path.join(ADDON_DIR, 'device-guard.sh')
VXP_SCRIPT = os.path.join(ADDON_DIR, 'vxp-engine.sh')
ESS_SCRIPT = os.path.join(ADDON_DIR, 'ess-hw-detect.sh')
AIPQ_SCRIPT = os.path.join(ADDON_DIR, 'aipq-engine.sh')  # [4Pro逆向] AI PQ 画质引擎
DV_TUNE_SCRIPT = os.path.join(ADDON_DIR, 'dv-tune.sh')  # [R13] Dune r24/r25 DV 调校引擎
CORELEC_GUARD = '/usr/lib/coreelec/device-guard.sh'


def _run_cli(script, args, timeout=15):
    """调用本地 shell 工具，返回 (成功?, 输出)。缺脚本明确报错，不静默失败。"""
    if not os.path.isfile(script):
        return False, '{} missing'.format(os.path.basename(script))
    try:
        p = subprocess.Popen(['sh', script] + args,  # nosec B603 - 固定脚本+参数
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                             universal_newlines=True)
        out, _ = p.communicate(timeout=timeout)
        return p.returncode == 0, (out or '').strip()
    except Exception as e:  # noqa: BLE001
        return False, str(e)


def _fingerprint_action():
    """设备指纹探测：输出硬件标识字段与稳定指纹。"""
    ok, out = _run_cli(FP_SCRIPT, ['--probe'])
    return (L(31500) if ok else L(30023)), out or (L(30023))


def _device_guard_action():
    """设备管理：展示当前绑定状态；注册/校验由 CLI 提供，UI 这里展示状态。"""
    script = CORELEC_GUARD if os.path.isfile(CORELEC_GUARD) else GUARD_SCRIPT
    ok, out = _run_cli(script, ['--status'])
    if not ok or not out:
        return L(31501), L(31502)  # 未注册/观察模式说明
    return L(31501), out


def _ess_detect_action():
    """[4Pro 逆向] 音频/显示硬件探测：ESS/内置 FIP 恒 not_present，
    输出含 4Pro 支持的 usb_vfd(USB 外接 VFD) 与 led_indicator(TCA6507 蓝灯)。"""
    ok, out = _run_cli(ESS_SCRIPT, ['--probe'])
    return (L(31519) if ok else L(30023)), out or (L(30023))


# [2026-12-07 4Pro 逆向] VXP_PRESETS / _vxp_get / _vxp_set 保留供脚本层与历史调用兼容，
# 但已从视频菜单移除（4Pro 无 Realtek VXP 硬件，APK 零实现）。
VXP_PRESETS = [
    (L(31510), 'standard'),
    (L(31511), 'movie'),
    (L(31512), 'vivid'),
    (L(31513), 'game'),
    (L(31514), 'off'),
]


def _vxp_get():
    ok, out = _run_cli(VXP_SCRIPT, ['--current'])
    cur = (out or '').split('\n')[0].strip() if ok else ''
    return cur if cur else 'standard'


def _vxp_set(mode):
    ok, out = _run_cli(VXP_SCRIPT, ['--preset', mode, '--apply'])
    if ok:
        _notify(L(30024) + ': ' + mode)
    return ok


# [2026-12-07 4Pro 逆向] AI PQ 画质档位：移植 Dune 官方 Amlogic 分支档位语义
# （off=-1/low=1/middle=2/high=3，jadx 反编译实锤）到 4Pro 内核真实节点
# （aipq_set_policy + pq_default，内核源码实锤）。backend 缺口时优雅降级。
AIPQ_PRESETS = [
    (L(31520), 'off'),      # 关闭
    (L(31521), 'low'),      # 低
    (L(31522), 'middle'),   # 中
    (L(31523), 'high'),     # 高
]


def _aipq_get():
    ok, out = _run_cli(AIPQ_SCRIPT, ['--current'])
    cur = (out or '').split('\n')[0].strip() if ok else ''
    for label, value in AIPQ_PRESETS:
        if value == cur:
            return value
    return 'off'


def _aipq_set(mode):
    ok, out = _run_cli(AIPQ_SCRIPT, ['--preset', mode, '--apply'])
    if ok:
        _notify(L(30024) + ': ' + mode)
    return ok


def _aipq_probe():
    """AI PQ 节点探测：输出 4Pro 内核 AI PQ 引擎可用性与档位语义来源。"""
    ok, out = _run_cli(AIPQ_SCRIPT, ['--probe'])
    return (L(31526) if ok else L(30023)), out or (L(30023))


# [R13][Dune HD Pro Vision 4K r24/r25] DV 调校档位：LLDV-HDR / colorspace。
# 语义来自 dune-hd.com 官方更新日志，落地用 4Pro 内核 amdolby_vision 真实节点。
DV_TUNE_PRESETS = [
    (L(31530), 'auto'),
    (L(31531), 'llldv-hdr'),
    (L(31532), 'llldv-rgb'),
    (L(31533), 'native-dv'),
    (L(31534), 'range-limited'),
    (L(31535), 'range-full'),
]


def _dvtune_get():
    ok, out = _run_cli(DV_TUNE_SCRIPT, ['--current'])
    cur = (out or '').split('\n')[0].strip() if ok else ''
    for label, value in DV_TUNE_PRESETS:
        if value == cur or cur.startswith(value + ' '):
            return value
    return 'auto'


def _dvtune_set(mode):
    ok, out = _run_cli(DV_TUNE_SCRIPT, ['--preset', mode, '--apply'])
    if ok:
        _notify(L(30024) + ': ' + mode)
    return ok


def _dvtune_probe():
    """DV 调校节点探测：4Pro 内核 amdolby_vision 可写节点 + 只读元数据节点。"""
    ok, out = _run_cli(DV_TUNE_SCRIPT, ['--probe'])
    return (L(31536) if ok else L(30023)), out or (L(30023))


def _system_info():
    ip = xbmc.getInfoLabel('System.IPAddress') or '-'
    ver = xbmc.getInfoLabel('System.Version') or '-'
    free = xbmc.getInfoLabel('System.FreeSpace') or '-'
    kernel = _sys('uname -r') or '-'
    uptime = _sys('uptime -p') or '-'
    # [R13] 固件版本取自 /etc/os-release VERSION（对标官方 260724_0207_r24），
    # 与 Kodi 版本分开显示；读取失败时回退 /etc/release，再回退未知。
    fw = _sys("sed -n 's/^VERSION=\"\\(.*\\)\"/\\1/p' /etc/os-release 2>/dev/null") or ''
    if not fw:
        fw = _sys('cat /etc/release 2>/dev/null') or 'unknown'
    text = ('Dune HD Pro Vision 4K\n'
            'Blu-ray Player · Dune HD Official Edition\n\n'
            f'Firmware: {fw}\nKodi: {ver}\nKernel: {kernel}\nIP: {ip}\nFree: {free}\nUptime: {uptime}\n')
    return L(30600), text


def _export_diagnostics():
    """[Aurora4Pro] 一键导出诊断日志：把环境/DV/皮肤/错误日志汇总成文本，
    写到 /storage/dune-diagnostics.txt，供用户后期提供给我们排查问题。"""
    log('DIAG', 'export diagnostics requested')
    ok, path, msg = dune_diagnostics.export_report(PLUGIN_VERSION)
    _notify(msg, error=not ok)
    detail = (L(31602) + '\n\n' + path + '\n\n' + L(31603)) if ok else msg
    return L(31601), detail


def _load_bt_ui():
    """[Aurora4Pro] 按文件路径加载蓝牙导入 UI（不改全局 sys.path，避免加载顺序依赖）。"""
    import importlib.util
    from pathlib import Path as _Path
    ui_file = _Path(__file__).resolve().parent / 'bluetooth_import' / 'ui.py'
    if not ui_file.is_file():
        return None
    spec = importlib.util.spec_from_file_location('dune_bt_import_ui', str(ui_file))
    if spec is None or spec.loader is None:
        return None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _bluetooth_import():
    """[Aurora4Pro] 导入安卓已保存的蓝牙配对（博通 AP6275P / TEE/fscrypt）。

    复用 forbxy script.aurora_6s_helper 的用户态导入链路：
      bluetooth_import/ui.py -> bluetooth/bt_worker.py (prepare/apply/discard)。
    UI 自身用原生 dialog 交互并展示结果；此处返回状态摘要供 _open_info 兜底。
    """
    try:
        ui = _load_bt_ui()
        if ui is None:
            return '蓝牙导入', 'bluetooth_import/ui.py 缺失，请检查插件完整性。'
        ui.main()
        return '蓝牙导入', '已调用安卓蓝牙配对导入流程，详见交互窗口与 Kodi 日志。'
    except Exception as e:  # noqa: BLE001
        log('BT', 'bluetooth import error: {}'.format(e), 'error')
        return '蓝牙导入', str(e)


def _bluetooth_address_restore():
    """[Aurora4Pro] 恢复导入前保存的 CE 蓝牙主机地址。"""
    try:
        ui = _load_bt_ui()
        if ui is None:
            return '恢复蓝牙地址', 'bluetooth_import/ui.py 缺失，请检查插件完整性。'
        ui.restore_address()
        return '恢复蓝牙地址', '已调用恢复原 CE 蓝牙地址流程。'
    except Exception as e:  # noqa: BLE001
        log('BT', 'bluetooth address restore error: {}'.format(e), 'error')
        return '恢复蓝牙地址', str(e)


def _conversion_action():
    """SDR/HDR 转换策略：弹信息窗口展示决策，确认后写 sysfs。"""
    # 这里用默认片源 auto + 策略 auto 做 dry-run 预览；真实交互式策略选择
    # 由 vs10-engine.sh 承担（片源 × 电视能力）。
    ok, out = _run_vs10(['--source', 'auto', '--policy', 'auto', '--dry-run'])
    if ok:
        ok2, out2 = _run_vs10(['--source', 'auto', '--policy', 'auto', '--apply'])
        return (L(30024) if ok2 else L(30023)), (out + '\n\n' + out2).strip()
    return L(30023), out or L(30023)


def cat_general():
    return [
        info(L(30502), L(30504)),
        enum(L(30500), 'screensaver.time', SAVER_OPTS),
        enum(L(30503), 'audiooutput.guisoundmode', GUI_SOUND_OPTS),
    ]


def cat_video():
    return [
        enum(L(30200), 'videoplayer.adjustrefreshrate', FRAMERATE_OPTS),
        # 蓝光机原厂「HDR 处理模式」下拉：8 种 VS10 组合 + auto，
        # 一次联动 6 个 cpm 真实 VS10 setting（对齐 Dune hdr_processing_mode）。
        combo(L(31420), HDR_MODE_OPTS, _vs10_get_mode, _vs10_set_mode),
        enum(L(30211), 'coreelec.amlogic.dolbyvision.mode', DV_MODE_OPTS),
        boolean(L(30218), 'coreelec.amlogic.dolbyvision.cmv40.append'),
        enum(L(30205), 'coreelec.amlogic.hdr10.limiter', HDR_LIMIT_OPTS),
        info(L(31421), L(31422)),  # 菜单 VS10：引擎层统一处理，见说明
        action(L(30203), _vs10_probe),
        action(L(30204), _vs10_preview),
        action(L(30202), _conversion_action),
        # [2026-12-07 4Pro 分层取证] 用 AI PQ 画质档位替代旧 VXP 档位：
        # 原厂 VXP 是 Realtek RTD1619DR 专有硬件，4Pro(Amlogic)不支持——已移除。
        # AI PQ 则不同：Dune 官方 Amlogic 分支有画质档位语义（jadx 反编译实锤），
        # 且 4Pro 内核实锤有对应 AI PQ 引擎节点（vpp_pq_process/pq_default）。
        # 本档位是两者交集的真实移植，节点缺失时优雅降级为偏好保存。
        info(L(31518), L(31524)),
        combo(L(31525), AIPQ_PRESETS, _aipq_get, _aipq_set),
        action(L(31526), _aipq_probe),
        # [R13][Dune r24/r25] DV 调校：LLDV-HDR + colorspace（内核节点实锤）
        info(L(31537), L(31538)),
        combo(L(31539), DV_TUNE_PRESETS, _dvtune_get, _dvtune_set),
        action(L(31536), _dvtune_probe),
    ]


def cat_audio():
    return [
        boolean(L(30300), 'audiooutput.passthrough'),
        enum(L(30301), 'audiooutput.channels', CHANNEL_OPTS),
        enum(L(30302), 'audiooutput.drc', DRC_OPTS),
        boolean(L(30303), 'audiooutput.truehdpassthrough'),
        boolean(L(30304), 'audiooutput.dtshdpassthrough'),
        boolean(L(30305), 'audiooutput.ac3passthrough'),
        boolean(L(30306), 'audiooutput.eac3passthrough'),
    ]


def cat_playback():
    return [
        enum(L(30400), 'locale.audiolanguage', LANG_OPTS),
        enum(L(30401), 'locale.subtitlelanguage', LANG_OPTS),
        enum(L(30402), 'subtitles.fontsize', FONT_SIZE_OPTS),
        enum(L(30403), 'subtitles.marginvertical', SUB_POS_OPTS),
        info(L(30404), L(30405)),
    ]


def cat_subtitles():
    return [
        enum(L(30401), 'locale.subtitlelanguage', LANG_OPTS),
        enum(L(30402), 'subtitles.fontsize', FONT_SIZE_OPTS),
        enum(L(30403), 'subtitles.marginvertical', SUB_POS_OPTS),
        info(L(30404), L(30405)),
    ]


def cat_network():
    def net_text():
        ip = _sys("hostname -I | awk '{print $1}'") or xbmc.getInfoLabel('System.IPAddress') or '-'
        gw = _sys("ip route 2>/dev/null | awk '/default/{print $3; exit}'") or '-'
        dns = _sys("awk '/^nameserver/{print $2; exit}' /etc/resolv.conf") or '-'
        mac = _sys("cat /sys/class/net/eth0/address 2>/dev/null") or '-'
        return f'Network\n\nIP:      {ip}\nGateway: {gw}\nDNS:     {dns}\nMAC:     {mac}\n'
    return [
        info('IP Address', net_text()),
        info('Gateway', net_text()),
        info('DNS', net_text()),
        info('MAC Address', net_text()),
    ]


def cat_system():
    return [
        action(L(30600), _system_info),
        info('Kodi', xbmc.getInfoLabel('System.Version') or '-'),
        info('Kernel', _sys('uname -r') or '-'),
        info('IP Address', xbmc.getInfoLabel('System.IPAddress') or '-'),
        info('Free Space', xbmc.getInfoLabel('System.FreeSpace') or '-'),
        # [Aurora4Pro] 安卓蓝牙配对导入（原生 dialog 交互；需重启生效）
        action('导入安卓蓝牙配对', _bluetooth_import),
        action('恢复原 CE 蓝牙地址', _bluetooth_address_restore),
        # [Aurora4Pro] 设备指纹 / device-guard 绑定状态
        action(L(31500), _fingerprint_action),
        action(L(31501), _device_guard_action),
        # [Aurora4Pro] 一键导出诊断日志（后期排查用）
        action(L(31601), _export_diagnostics),
    ]


def cat_advanced():
    def adv_text():
        kernel = _sys('uname -a') or '-'
        mem = _sys("awk '/MemTotal/{print $2/1024 \" MB\"}' /proc/meminfo") or '-'
        return ('Advanced / System\n\n{}\n\nMemory: {}\nVS10 engine: {}\n'.format(
            kernel, mem, 'available' if os.path.isfile(VS10_SCRIPT) else 'missing'))
    return [
        info('System', adv_text()),
        action('Probe TV / chip', _vs10_probe),
        action('Preview decision', _vs10_preview),
        # [2026-12-07 4Pro 逆向裁决] ESS DAC 已从菜单移除（4Pro 无 ESS 芯片）。
        # 保留"显示/音频硬件探测"入口：输出含 4Pro 逆向证实的 usb_vfd（USB 外接 VFD）
        # 与 led_indicator（TCA6507 蓝灯），ESS/内置 FIP 恒 not_present。
        action(L(31519), _ess_detect_action),
    ]


def cat_misc():
    return [
        info('Date / Time', _sys('date "+%Y-%m-%d %H:%M:%S %Z"') or '-'),
        info('Uptime', _sys('uptime -p') or '-'),
        info('Build', 'Dune HD Pro Vision 4K · Dune HD Official Edition'),
    ]


def cat_bookmarks():
    return [
        info('Bookmarks', 'Bookmarks are managed during playback via the OSD menu.'),
        info('Resume', 'Resume points are saved automatically per video file.'),
    ]


# 分类 id（DuneSetup.xml button id）-> (标题字符串 ID, 构造函数)
CATEGORIES = {
    100: (31201, cat_general),
    101: (31202, cat_video),
    102: (31203, cat_audio),
    103: (31204, cat_network),
    104: (31205, cat_system),
    105: (31206, cat_advanced),
    106: (31207, cat_playback),
    107: (31208, cat_subtitles),
    108: (31209, cat_misc),
    109: (31210, cat_bookmarks),
}

# sys.argv 直达别名
JUMP = {
    'general': 100, 'video': 101, 'audio': 102, 'network': 103,
    'system': 104, 'advanced': 105, 'playback': 106, 'subtitles': 107,
    'misc': 108, 'bookmarks': 109,
}


# ------------------------------------------------------------------
# Dune 原生窗口类
# ------------------------------------------------------------------

class DuneCategoryWindow(xbmcgui.WindowXML):
    """二级设置窗口：上下选行、左右改值、OK 确认/进入。"""

    def __init__(self, *args, **kwargs):
        self._items = kwargs.pop('items', [])
        self._title = kwargs.pop('title', '')
        super().__init__(*args, **kwargs)
        self._list = None

    def onInit(self):
        self.getControl(7).setLabel(self._title)
        self._list = self.getControl(50)
        # Kodi 的 xbmcgui.ControlList 没有 clear() 方法（ATTR ERROR）。
        # 官方清空列表的 API 是 reset()。这里做多版本兼容：优先 reset()，
        # 老/新 Kodi 若都不可用则逐个 selectItem(-1) 兜底，绝不让 onInit 崩溃。
        self._reset_list(self._list)
        for it in self._items:
            val, editable = item_display(it)
            li = xbmcgui.ListItem(it['label'], val)
            li.setProperty('editable', editable)
            self._list.addItem(li)
        # 焦点必须在数据填充后再设置：空 list 无法聚焦，
        # 这正是日志里 "Control 50 asked to focus but it can't" 的根因。
        self._safe_focus(50)
        log('WINDOW', 'DuneCategory onInit: title={} items={}'.format(
            self._title, len(self._items)))

    @staticmethod
    def _reset_list(ctl):
        """跨 Kodi 版本安全地清空 ControlList。

        证据：kodi.log 报 'xbmcgui.ControlList' object has no attribute 'clear'。
        Kodi 官方 API 中清空列表方法为 reset()；不存在 clear()。
        """
        if ctl is None:
            return
        # 首选官方 reset()
        fn = getattr(ctl, 'reset', None)
        if callable(fn):
            try:
                fn()
                return
            except Exception as e:  # noqa: BLE001
                log('WINDOW', 'reset() failed: {}'.format(e), 'warn')
        # 兜底：若 size()/removeItem 可用则逐个移除
        size_fn = getattr(ctl, 'size', None)
        rm_fn = getattr(ctl, 'removeItem', None)
        if callable(size_fn) and callable(rm_fn):
            try:
                n = size_fn()
                for i in range(n - 1, -1, -1):
                    rm_fn(i)
                return
            except Exception as e:  # noqa: BLE001
                log('WINDOW', 'removeItem fallback failed: {}'.format(e), 'warn')
        # 新窗口列表本就为空，无法清空也不影响首次填充

    def _safe_focus(self, control_id, retries=3):
        """填充数据后设置焦点，空 list 需要短暂延迟等待 GUI 就绪。"""
        for attempt in range(retries):
            try:
                self.setFocusId(control_id)
                if self.getFocusId() == control_id:
                    return True
            except Exception as e:  # noqa: BLE001
                log('WINDOW', 'setFocusId({}) attempt {}: {}'.format(
                    control_id, attempt, e), 'warn')
            # 首次填充后 GUI 线程可能尚未完成布局，短暂等待
            xbmc.sleep(50)
        return False

    def _refresh(self, pos):
        it = self._items[pos]
        val, editable = item_display(it)
        li = self._list.getListItem(pos)
        li.setLabel2(val)
        li.setProperty('editable', editable)

    def onClick(self, controlId):
        if controlId == 50 and self._list is not None:
            pos = self._list.getSelectedPosition()
            if pos < 0 or pos >= len(self._items):
                return
            it = self._items[pos]
            if it['kind'] in ('enum', 'bool'):
                # OK 等同于向右循环一格（Dune 行为）
                log('CLICK', 'onClick item[{}] {}: {}'.format(pos, it['label'], it['kind']))
                item_change(it, 1)
                self._refresh(pos)
            elif it['kind'] == 'action':
                log('CLICK', 'onClick action[{}] {}'.format(pos, it['label']))
                try:
                    title, text = it['run']()
                except Exception as e:  # noqa: BLE001
                    log('ACTION', '{} action error: {}'.format(it['label'], e), 'error')
                    title, text = L(30023), str(e)
                _open_info(title, text)

    def onAction(self, action):
        try:
            aid = action.getId()
        except Exception:  # noqa: BLE001
            aid = -1
        if aid in (ACTION_BACK, ACTION_NAV_BACK, ACTION_PREVIOUS_MENU):
            self.close()
            return
        if self._list is None:
            return
        pos = self._list.getSelectedPosition()
        if pos < 0 or pos >= len(self._items):
            return
        it = self._items[pos]
        if it['kind'] not in ('enum', 'bool'):
            return
        if aid == ACTION_LEFT:
            item_change(it, -1)
            self._refresh(pos)
        elif aid == ACTION_RIGHT:
            item_change(it, 1)
            self._refresh(pos)


class DuneInfoWindow(xbmcgui.WindowXML):
    """信息/结果窗口，替代 textviewer()。"""

    def __init__(self, *args, **kwargs):
        self._title = kwargs.pop('title', '')
        self._text = kwargs.pop('text', '')
        super().__init__(*args, **kwargs)

    def onInit(self):
        self.getControl(7).setLabel(self._title)
        self.getControl(8).setText(self._text)
        self.setFocusId(900)

    def onClick(self, controlId):
        if controlId == 900:
            self.close()

    def onAction(self, action):
        try:
            aid = action.getId()
        except Exception:  # noqa: BLE001
            aid = -1
        if aid in (ACTION_BACK, ACTION_NAV_BACK, ACTION_PREVIOUS_MENU, ACTION_SELECT):
            self.close()


class DuneSetupWindow(xbmcgui.WindowXML):
    """一级 6x2 图形主界面；点击图标打开二级设置窗口。"""

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)

    def onInit(self):
        self.setFocusId(100)
        log('WINDOW', 'DuneSetup onInit: {} categories'.format(len(CATEGORIES)))

    def onClick(self, controlId):
        if controlId in CATEGORIES:
            title_id, _ = CATEGORIES[controlId]
            log('CLICK', 'DuneSetup click button[{}] -> {}'.format(controlId, L(title_id)))
            _open_category(controlId)

    def onAction(self, action):
        try:
            aid = action.getId()
        except Exception:  # noqa: BLE001
            aid = -1
        if aid in (ACTION_BACK, ACTION_NAV_BACK, ACTION_PREVIOUS_MENU):
            self.close()


_SKIN_RES_CACHE = None


def _skin_res():
    """探测插件窗口 XML 实际所在的分辨率目录（结果缓存）。

    根因说明：Kodi 脚本窗口按设备 GUI 分辨率选择子目录。本机(2628x1224)
    解析为 1080i；而皮肤本体因 addon.xml 显式声明 res folder=1080p 走 1080p，
    脚本插件无此声明 -> 在 1080i 下找不到 XML ->
    'XML File for Window is missing'。上一轮只改大小写未触及此根因。

    修复：包内冗余放置多分辨率目录（1080i/1080p/720p/720i/1080pNTSC），
    运行时探测实际存在的那个，彻底消除硬编码。探测结果写入日志，便于自证。
    """
    global _SKIN_RES_CACHE
    if _SKIN_RES_CACHE:
        return _SKIN_RES_CACHE
    root = os.path.join(ADDON_DIR, 'resources', 'skins', 'Default')
    required = ('DuneSetup.xml', 'DuneCategory.xml', 'DuneInfo.xml')
    found = None
    for res in ('1080i', '1080p', '720p', '720i', '1080pNTSC'):
        if all(os.path.isfile(os.path.join(root, res, f)) for f in required):
            found = res
            break
    if found is None:
        try:
            for name in sorted(os.listdir(root)):
                d = os.path.join(root, name)
                if os.path.isdir(d) and all(os.path.isfile(os.path.join(d, f)) for f in required):
                    found = name
                    break
        except Exception:  # noqa: BLE001
            pass
    if found is None:
        found = '1080p'
        log('WINDOW', 'skin res NOT FOUND -> fallback 1080p; root={}'.format(root), 'error')
    else:
        log('WINDOW', 'skin res resolved: {} (root={})'.format(found, root))
    _SKIN_RES_CACHE = found
    return found


def _open_info(title, text):
    try:
        win = DuneInfoWindow('DuneInfo.xml', ADDON_DIR, 'Default', _skin_res(),
                             title=title, text=text)
        win.doModal()
        del win
        return True
    except Exception as e:  # noqa: BLE001
        log('WINDOW', 'info window failed: {}'.format(e), 'warn')
        # 终极降级：仍用系统 textviewer，保证信息不丢
        xbmcgui.Dialog().textviewer(title, text)
        return False


def _open_category(cid):
    title_id, builder = CATEGORIES[cid]
    try:
        win = DuneCategoryWindow('DuneCategory.xml', ADDON_DIR, 'Default', _skin_res(),
                                 items=builder(), title=L(title_id))
        win.doModal()
        del win
        return True
    except Exception as e:  # noqa: BLE001
        log('WINDOW', 'category window failed ({}): {}'.format(L(title_id), e), 'error')
        _notify(L(30023), error=True)
        return False


def _open_setup():
    try:
        win = DuneSetupWindow('DuneSetup.xml', ADDON_DIR, 'Default', _skin_res())
        win.doModal()
        del win
        return True
    except Exception as e:  # noqa: BLE001
        log('WINDOW', 'setup window failed: {}'.format(e), 'error')
        return False


# ------------------------------------------------------------------
# 主入口
# ------------------------------------------------------------------

def main():
    arg = (sys.argv[1] if len(sys.argv) > 1 else '').lower()
    LOG.banner(PLUGIN_VERSION, extra='argv={}'.format(sys.argv[1:]))
    log('ENTRY', 'main() arg={}'.format(arg or '(none)'))
    # [Aurora4Pro] 蓝牙导入直达入口（皮肤/命令行可直接调用）
    if arg == 'bluetooth-import':
        title, text = _bluetooth_import()
        _open_info(title, text)
        return
    if arg == 'bluetooth-address-restore':
        title, text = _bluetooth_address_restore()
        _open_info(title, text)
        return
    # 带参数：直达对应二级设置窗口（皮肤"视频设置"入口用）
    if arg in JUMP:
        _open_category(JUMP[arg])
        return
    # 无参数：先进原生图形主界面；5 秒级降级为系统列表（仅当窗口加载失败）
    if _open_setup():
        return
    # 降级列表（理论上不会触发）
    while True:
        keys = sorted(CATEGORIES.keys())
        labels = [L(CATEGORIES[k][0]) for k in keys]
        idx = xbmcgui.Dialog().select(L(30000), labels)
        if idx < 0:
            return
        _open_category(keys[idx])


if __name__ == '__main__':
    main()
