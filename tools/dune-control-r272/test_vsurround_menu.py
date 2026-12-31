#!/usr/bin/env python3
"""R272: dune-control virtual surround preset menu regression (offline xbmc stubs)."""

# pylint: disable=protected-access,unused-argument
import importlib.util
import sys
import types
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DC_DIR = ROOT / "packages/addons/script/dune-control"
sys.path.insert(0, str(DC_DIR))


def install_stubs(dialog):
    xbmc = types.ModuleType("xbmc")

    class Monitor:
        def __getattr__(self, name):
            return lambda *a, **k: None

    xbmc.Monitor = Monitor
    xbmc.executeJSONRPC = lambda *a, **k: "{}"
    xbmc.sleep = lambda *a: None
    sys.modules["xbmc"] = xbmc

    xbmcaddon = types.ModuleType("xbmcaddon")

    class Addon:
        def getLocalizedString(self, i):
            if i == 30528:
                return "预设：%s"
            if i == 30523:
                return "环绕：%s"
            return f"T{i}"

        def getAddonInfo(self, k):
            return "/tmp/addon"

    xbmcaddon.Addon = Addon
    sys.modules["xbmcaddon"] = xbmcaddon

    class Dialog:
        def select(self, *a, **k):
            return dialog.selection

    xbmcgui = types.ModuleType("xbmcgui")
    xbmcgui.Dialog = Dialog
    sys.modules["xbmcgui"] = xbmcgui

    log = types.ModuleType("dune_menu_log")
    for name in ("info", "debug", "error", "warn", "warning"):
        setattr(log, name, lambda *a, **k: None)
    sys.modules["dune_menu_log"] = log


def load_default():
    spec = importlib.util.spec_from_file_location("dc_default_r272", DC_DIR / "default.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def main():
    dialog = types.SimpleNamespace(selection=0)
    install_stubs(dialog)
    mod = load_default()
    calls = []
    notes = []
    shows = []

    def fake_run(status_line, preset_line, target_ok=True):
        def run(key, args, timeout=20):
            calls.append((key, list(args)))
            if args == ["status"]:
                return True, status_line
            if args == ["preset"]:
                return True, preset_line
            if args[:1] == ["preset"]:
                return target_ok, "vsurround: preset applied"
            return True, ""

        return run

    mod._notify = lambda msg, error=False: notes.append((msg, error))
    mod._show = lambda tid, text: shows.append((tid, text))

    # active: standard -> strong saves preset only, restart is deferred until
    # the menu dialog is closed and the addon script is about to exit (R276)
    mod._run = fake_run(
        "vsurround: on (plugin present, override present, config x)",
        "vsurround: preset=standard width=1.45 ambience=0.30",
    )
    dialog.selection = 2
    calls.clear()
    notes.clear()
    shows.clear()
    assert mod._DEFERRED_RESTART["pending"] is False
    mod._pick_vsurround_preset()
    assert ("vsurround", ["preset", "strong"]) in calls, calls
    assert ("vsurround", ["preset", "strong", "--restart"]) not in calls, calls
    assert mod._DEFERRED_RESTART["pending"] is True
    assert notes and notes[0][0] == "预设：T30527", notes
    calls.clear()
    notes.clear()
    mod._finish_deferred_restart()
    assert ("vsurround", ["restart"]) in calls, calls
    assert mod._DEFERRED_RESTART["pending"] is False
    assert any(n[0] == "T30766" for n in notes), notes

    # toggle on -> off: config is changed without --restart, restart deferred
    mod._run = fake_run(
        "vsurround: on (plugin present, override present, config x)",
        "vsurround: preset=standard width=1.45 ambience=0.30",
    )
    dialog.selection = 1
    calls.clear()
    notes.clear()
    mod._pick_vsurround()
    assert ("vsurround", ["off"]) in calls, calls
    assert mod._DEFERRED_RESTART["pending"] is True
    assert notes and notes[0][0] == "环绕：T30522", notes
    calls.clear()
    notes.clear()
    mod._finish_deferred_restart()
    assert ("vsurround", ["restart"]) in calls, calls
    assert mod._DEFERRED_RESTART["pending"] is False

    # inactive: light -> standard, no restart, must not crash on 30529 without %s
    mod._run = fake_run(
        "vsurround: off (plugin present, override absent, config x)",
        "vsurround: preset=light width=1.20 ambience=0.15",
    )
    dialog.selection = 1
    calls.clear()
    notes.clear()
    shows.clear()
    mod._pick_vsurround_preset()
    assert ("vsurround", ["preset", "standard"]) in calls, calls
    assert mod._DEFERRED_RESTART["pending"] is False
    assert notes and notes[0][0] == "T30529", notes

    # current selection: no second preset call, no notification
    dialog.selection = 0
    calls.clear()
    notes.clear()
    mod._pick_vsurround_preset()
    assert calls == [("vsurround", ["status"]), ("vsurround", ["preset"])], calls
    assert not notes

    # failure: detail dialog shows the script error
    mod._run = fake_run(
        "vsurround: off (plugin present, override absent, config x)",
        "vsurround: preset=light width=1.20 ambience=0.15",
        target_ok=False,
    )
    dialog.selection = 1
    calls.clear()
    notes.clear()
    shows.clear()
    mod._pick_vsurround_preset()
    assert shows and shows[0][0] == 30524, shows
    assert notes and notes[0][1] is True, notes
    assert mod._DEFERRED_RESTART["pending"] is False


if __name__ == "__main__":
    main()
    print("dune-control _pick_vsurround_preset behavior OK (active/inactive/current/failure)")
