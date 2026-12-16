#!/usr/bin/env python3
"""[R26] 修 CoreELEC-settings 三处真实缺陷（构建期 post_patch 调用）。

用法: patch-r26-fixes.py <service.py> <oe.py> <updates.py>

1) 「关于」点击无反应（真机 kodi.log 证据）：
   oe.py 文件末尾在模块导入时就预创建全局
       winOeMain = oeWindows.mainWindow(...)
   Kodi 21 下 xbmcgui.WindowXMLDialog 在构造阶段即回调 onInit()，把
   self.visible 置为 True；而 service.py 的 openConfigurationWindow 消息
   分支用 `if self.oe.winOeMain.visible != True` 作为 guard，于是服务从
   启动起就认为「配置窗口已打开」，永不调用 oe.openConfigurationWindow()。
   日志表现为 16 次 MESSAGE:openConfigurationWindow，却 0 次
   oe::openConfigurationWindow 执行、0 次窗口 Init、0 条异常。
   修法：收到消息时复位被误判的 visible 标志，用锁防并发，真正启动
   窗口线程，并输出可观测日志。

2) oe.openConfigurationWindow() 的 except 分支原来只记日志，不复位
   winOeMain.visible；一旦抛异常会留下同样的永久占用状态，补复位。

3) updates.check_updates_v2() 在离线时 fetch_update_json() 返回 None，
   `if update_json != ''` 对 None 成立 -> json.loads(None) 抛 TypeError。
   改为真值判断。

所有替换都带幂等标记，重复执行不会叠加。
"""

import sys
from pathlib import Path

MARK_SERVICE = "R26_CFG_GUARD_PATCHED"
MARK_OE = "R26_WIN_RESET_PATCHED"
MARK_UPDATES = "R26_UPDATE_NONE_GUARD"

SERVICE_OLD_INIT = """            self.stopped = False
            threading.Thread.__init__(self)"""
SERVICE_NEW_INIT = """            self.stopped = False
            self._cfg_lock = threading.Lock()  # R26_CFG_GUARD_PATCHED
            threading.Thread.__init__(self)"""

SERVICE_OLD_GUARD = """                if message == 'openConfigurationWindow':
                    if not hasattr(self.oe, 'winOeMain'):
                        threading.Thread(target=self.oe.openConfigurationWindow).start()
                    else:
                        if self.oe.winOeMain.visible != True:
                            threading.Thread(target=self.oe.openConfigurationWindow).start()"""

SERVICE_NEW_GUARD = """                if message == 'openConfigurationWindow':
                    # R26_CFG_GUARD_PATCHED: 修「关于」点击无反应
                    self.oe.dbg_log('_service_::run', 'OPEN_REQUEST', self.oe.LOGINFO)
                    try:
                        _win = getattr(self.oe, 'winOeMain', None)
                        if _win is not None:
                            try:
                                _win.visible = False
                            except Exception:
                                pass
                        if self._cfg_lock.acquire(False):
                            def _open_cfg():
                                try:
                                    self.oe.openConfigurationWindow()
                                finally:
                                    self._cfg_lock.release()
                            threading.Thread(target=_open_cfg, daemon=True).start()
                        else:
                            self.oe.dbg_log('_service_::run', 'OPEN_SKIPPED_BUSY', self.oe.LOGINFO)
                    except Exception as e:
                        self.oe.dbg_log('_service_::run', 'ERROR: (' + repr(e) + ')')"""

OE_OLD = """    except Exception as e:
        dbg_log('oe::openConfigurationWindow', 'ERROR: (' + repr(e) + ')')"""
OE_NEW = """    except Exception as e:
        dbg_log('oe::openConfigurationWindow', 'ERROR: (' + repr(e) + ')')
        # R26_WIN_RESET_PATCHED: 异常时复位可见标志，避免服务 guard 永久占用
        try:
            _w = globals().get('winOeMain')
            if _w is not None:
                _w.visible = False
        except Exception:
            pass"""

UPD_OLD = """            if update_json != '':
                update_json = json.loads(update_json)"""
UPD_NEW = """            if update_json:  # R26_UPDATE_NONE_GUARD: 离线返回 None 时不再 json.loads(None)
                update_json = json.loads(update_json)"""


def patch(path, mark, pairs):
    p = Path(path)
    if not p.is_file():
        print("[R26][WARN] 文件不存在: %s" % p, file=sys.stderr)
        return 1
    text = p.read_text(encoding="utf-8")
    if mark in text:
        print("[R26] %s: 已打过补丁，跳过" % p.name)
        return 0
    for old, new, label in pairs:
        if old not in text:
            print("[R26][WARN] %s: 未匹配到 %s，补丁跳过" % (p.name, label), file=sys.stderr)
            return 1
        text = text.replace(old, new, 1)
    p.write_text(text, encoding="utf-8")
    print("[R26] %s: 补丁成功" % p.name)
    return 0


def main():
    if len(sys.argv) != 4:
        print("usage: patch-r26-fixes.py <service.py> <oe.py> <updates.py>", file=sys.stderr)
        return 2
    svc, oe, upd = sys.argv[1:4]
    rc = 0
    rc |= patch(
        svc,
        MARK_SERVICE,
        [
            (SERVICE_OLD_INIT, SERVICE_NEW_INIT, "__init__"),
            (SERVICE_OLD_GUARD, SERVICE_NEW_GUARD, "openConfigurationWindow guard"),
        ],
    )
    rc |= patch(oe, MARK_OE, [(OE_OLD, OE_NEW, "openConfigurationWindow except")])
    rc |= patch(upd, MARK_UPDATES, [(UPD_OLD, UPD_NEW, "check_updates_v2")])
    return rc


if __name__ == "__main__":
    sys.exit(main())
