#!/usr/bin/env python3
"""[R217] CoreELEC-settings 关机/重启时 service.py 未在 Kodi 5 秒内退出修复。

用法: patch-r217-shutdown.py <src目录>

真机证据（beta75 kodi.old.log，2026-12-22 21:54:39–44）：
  CPythonInvoker(4, .../service.coreelec.settings/service.py): waiting on thread ...
  ... script didn't stop in 5 seconds - let's kill it
  ... threading.py _shutdown / SystemExit traceback
根因与修法：
1) service.py 退出末尾在 asyncio loop 线程已经停止后调用
   dbussy.dbus.dbus_connection_set_watch_functions/set_timeout_functions，
   该原生调用在 Kodi 21.3 关机阶段会长时间阻塞，脚本错过 5 秒停止窗口被 Kodi
   强杀。移除这段原生 watch/timeout 解绑（Kodi 进程本身即将退出，总线连接由
   内核回收），只做无阻塞的属性清理；同时为各清理阶段增加 R217_SHUTDOWN
   INFO 日志，后续真机日志可直接看到卡在哪一步。
2) 模块 stop_service 里对 D-Bus unregister/连接线程的 join(timeout=2) 最坏
   叠加可达 8 秒（bluetooth 3 个 + connman 1 个）。把 stop/exit 路径的 join
   上限收紧到 0.25s，asyncio LoopThread.join 收紧到 0.5s；相关线程均为 daemon
   或仅做退出清理，进程退出时 D-Bus 连接关闭会自动解除 agent 注册。
3) service_thread.stop() 给本地 socket 加 1s 超时，避免异常状态卡住 connect/send。

所有改动带幂等标记，重复执行不会叠加。
"""

import sys
from pathlib import Path

MARK = "R217_SHUTDOWN_FIX"

OLD_SOCKET_CONNECT = """            sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            sock.connect(self.socket_file)"""
NEW_SOCKET_CONNECT = """            sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            sock.settimeout(1.0)  # R217_SHUTDOWN_FIX: bound socket stop during Kodi shutdown
            sock.connect(self.socket_file)"""

OLD_TAIL = """if hasattr(oe, 'winOeMain') and hasattr(oe.winOeMain, 'visible'):
    if oe.winOeMain.visible == True:
        oe.winOeMain.close()

try:
    def _cancel_all_tasks():
        for task in asyncio.all_tasks(dbus_utils.LOOP):
            task.cancel()
    dbus_utils.LOOP.call_soon_threadsafe(_cancel_all_tasks)
except Exception:
    pass
oe.stop_service()
monitor.stop()
try:
    dbus_utils.LOOP.call_soon_threadsafe(dbus_utils.LOOP.stop)
    dbus_utils.LOOP_THREAD.stop()
except Exception:
    pass
try:
    import dbussy
    conn = dbus_utils.BUS.connection
    if conn._dbobj is not None and conn.loop is not None:
        dbussy.dbus.dbus_connection_set_watch_functions(
            conn._dbobj, None, None, None, None, None)
        dbussy.dbus.dbus_connection_set_timeout_functions(
            conn._dbobj, None, None, None, None, None)
        conn.loop = None
    dbus_utils.BUS._server_dispatch = None
    dbus_utils.BUS._client_dispatch = None
except Exception:
    pass"""

NEW_TAIL = """# R217_SHUTDOWN_FIX: bounded, observable shutdown. Never call libdbus watch/timeout
# unbinding after the asyncio loop thread has stopped: it blocked forever in beta75
# (kodi.old.log 21:54:39->44) and made Kodi kill service.py after 5 seconds.
def _r217_shutdown_log(msg):
    try:
        xbmc.log('## CoreELEC Addon ## R217_SHUTDOWN ## ' + msg, xbmc.LOGINFO)
    except Exception:
        pass

_r217_shutdown_log('begin')
if hasattr(oe, 'winOeMain') and hasattr(oe.winOeMain, 'visible'):
    if oe.winOeMain.visible == True:
        try:
            oe.winOeMain.close()
        except Exception:
            pass
_r217_shutdown_log('window_closed')

try:
    def _cancel_all_tasks():
        for task in asyncio.all_tasks(dbus_utils.LOOP):
            task.cancel()
    dbus_utils.LOOP.call_soon_threadsafe(_cancel_all_tasks)
except Exception:
    pass
_r217_shutdown_log('tasks_cancelled')
oe.stop_service()
_r217_shutdown_log('stop_service_done')
monitor.stop()
_r217_shutdown_log('monitor_stopped')
try:
    dbus_utils.LOOP.call_soon_threadsafe(dbus_utils.LOOP.stop)
except Exception:
    pass
try:
    dbus_utils.LOOP_THREAD.stop()
except Exception:
    pass
_r217_shutdown_log('loop_stopped')
try:
    _bus = getattr(dbus_utils, 'BUS', None)
    if _bus is not None:
        try:
            _bus._server_dispatch = None
        except Exception:
            pass
        try:
            _bus._client_dispatch = None
        except Exception:
            pass
except Exception:
    pass
_r217_shutdown_log('done')
"""


def patch_text(
    path: Path, mark: str, pairs, append_marker: bool = False, replace_all: bool = False
) -> bool:
    if not path.is_file():
        print("[R217][WARN] missing file: %s" % path, file=sys.stderr)
        return False
    text = path.read_text(encoding="utf-8")
    if mark in text:
        print("[R217] %s already patched" % path.name)
        return True
    new = text
    for old, rep, label in pairs:
        if old not in new:
            print("[R217][WARN] %s: anchor not found (%s)" % (path.name, label), file=sys.stderr)
            return False
        new = new.replace(old, rep) if replace_all else new.replace(old, rep, 1)
    if append_marker:
        new = new.rstrip("\n") + "\n# " + MARK + "\n"
    path.write_text(new, encoding="utf-8")
    print("[R217] patched %s" % path.name)
    return True


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: patch-r217-shutdown.py <src dir>", file=sys.stderr)
        return 2
    src = Path(sys.argv[1])
    rc = 0

    svc = src / "service.py"
    if not patch_text(
        svc,
        MARK,
        [
            (OLD_SOCKET_CONNECT, NEW_SOCKET_CONNECT, "service_thread.stop socket timeout"),
            (OLD_TAIL, NEW_TAIL, "shutdown tail"),
        ],
    ):
        rc = 1

    for rel in ("resources/lib/modules/bluetooth.py", "resources/lib/modules/connman.py"):
        p = src / rel
        if not patch_text(
            p,
            MARK,
            [("join(timeout=2)", "join(timeout=0.25)", "bounded join")],
            append_marker=True,
            replace_all=True,
        ):
            rc = 1

    p = src / "resources/lib/dbus_utils.py"
    if not patch_text(
        p,
        MARK,
        [("self.join(timeout=2)", "self.join(timeout=0.5)", "loop thread join")],
        append_marker=True,
    ):
        rc = 1
    return rc


if __name__ == "__main__":
    sys.exit(main())
