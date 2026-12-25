#!/usr/bin/env python3
"""R242: dune-control Emby 总开关 / 回写禁用标记 / 槽位新增剧库 回归测试（纯离线 mock）。"""

import importlib.util
import json
import os
import sys
import tempfile
import types
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DC_DIR = ROOT / "packages/addons/script/dune-control"
sys.path.insert(0, str(DC_DIR))


def load_module(name, filename):
    spec = importlib.util.spec_from_file_location(name, DC_DIR / filename)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def test_emby_writeback_marker():
    wb = load_module("emby_writeback_r242", "emby_writeback.py")
    with tempfile.TemporaryDirectory(prefix="r242_wb_") as tmp:
        marker = os.path.join(tmp, "emby_disabled")
        assert wb.is_emby_enabled(marker) is True
        Path(marker).write_text("disabled\n", encoding="utf-8")
        assert wb.is_emby_enabled(marker) is False

        state = os.path.join(tmp, "emby_writeback.json")
        session = os.path.join(tmp, "emby_session.json")
        lock = os.path.join(tmp, "wb.lock")
        Path(state).write_text(json.dumps({"pending": {"x": {"id": "x"}}}), encoding="utf-8")
        Path(session).write_text(
            json.dumps({"serverUrl": "http://127.0.0.1:9", "userId": "u", "accessToken": "t"}),
            encoding="utf-8",
        )

        sentinel_api = object()
        result = wb.sync_once(
            state_path=state,
            session_path=session,
            lock_path=lock,
            api=sentinel_api,
            marker_path=marker,
        )
        assert (
            result["status"] == "disabled" and result["ok"] is True and result["pushed"] == 0
        ), result
        # 原状态文件不被禁用状态改写
        assert json.loads(Path(state).read_text(encoding="utf-8")).get(
            "pending"
        ), "pending queue must be preserved"
        assert "已关闭" in wb.status_text({}, enabled=False)

        os.environ["DUNE_EMBY_ENABLED"] = "1"
        try:
            assert wb.is_emby_enabled(marker) is True
        finally:
            os.environ.pop("DUNE_EMBY_ENABLED", None)


def test_default_toggle_and_slot():
    os.environ["DUNE_MENU_LOG_DIR"] = tempfile.mkdtemp(prefix="r242_log_")
    commands = []
    notifications = []
    shown = []
    rpc_calls = []
    rpc_state = {"enabled": True, "fail_get": False, "fail_set": False}

    def fake_rpc(request):
        req = json.loads(request)
        rpc_calls.append(req)
        method = req.get("method")
        if method == "Settings.GetSettingValue":
            if rpc_state["fail_get"]:
                return json.dumps({"error": {"code": -1, "message": "boom"}})
            return json.dumps({"result": {"value": rpc_state["enabled"]}})
        if method == "Settings.SetSettingValue":
            if rpc_state["fail_set"]:
                return json.dumps({"error": {"code": -1, "message": "denied"}})
            rpc_state["enabled"] = bool(req["params"]["value"])
            return json.dumps({"result": req["params"]["value"]})
        return json.dumps({"result": {}})

    class FakeAddon:
        def __init__(self):
            self.version = "1.0.16"

        def getAddonInfo(self, key):
            return self.version if key == "version" else str(DC_DIR)

        def getLocalizedString(self, sid):
            return f"L{sid}"

    class FakeDialog:
        seq = []

        def select(self, heading, items, *_args, **kwargs):
            FakeDialog.last = (heading, list(items), kwargs)
            return self.seq.pop(0) if self.seq else -1

        def notification(self, *args, **kwargs):
            notifications.append((args, kwargs))

        def textviewer(self, *args, **_kwargs):
            shown.append(args)

        def ok(self, *_args, **_kwargs):
            pass

    fake_xbmc = types.ModuleType("xbmc")
    fake_xbmc.LOGDEBUG = 0
    fake_xbmc.LOGINFO = 1
    fake_xbmc.LOGWARNING = 2
    fake_xbmc.LOGERROR = 3
    fake_xbmc.log = lambda *args, **kwargs: None  # pylint: disable=unnecessary-lambda
    fake_xbmc.executebuiltin = commands.append
    fake_xbmc.executeJSONRPC = fake_rpc
    fake_xbmc.getCondVisibility = lambda cond: False  # pylint: disable=unnecessary-lambda
    fake_xbmc.getInfoLabel = lambda label: ""  # pylint: disable=unnecessary-lambda
    sys.modules["xbmc"] = fake_xbmc
    fa = types.ModuleType("xbmcaddon")
    fa.Addon = FakeAddon
    sys.modules["xbmcaddon"] = fa
    fg = types.ModuleType("xbmcgui")
    fg.NOTIFICATION_INFO = "info"
    fg.NOTIFICATION_ERROR = "error"
    fg.Dialog = FakeDialog
    sys.modules["xbmcgui"] = fg

    dc = load_module("dc_r242", "default.py")

    # 开关：on -> off -> on
    assert dc.handle_emby_toggle_command([]) is True
    assert rpc_state["enabled"] is False
    assert rpc_calls[-1]["params"] == {"setting": "emby.enabled", "value": False}
    assert notifications[-1][0][0] == "L30000" and notifications[-1][0][1] == "L30806"
    assert dc.handle_emby_toggle_command([]) is True
    assert rpc_state["enabled"] is True
    assert notifications[-1][0][1] == "L30805"

    # 读失败不能假装切换成功
    rpc_state["fail_get"] = True
    before = len(rpc_calls)
    assert dc.handle_emby_toggle_command([]) is False
    assert len(rpc_calls) == before + 1
    rpc_state["fail_get"] = False

    # 写失败要报错且不改状态
    rpc_state["fail_set"] = True
    assert dc.handle_emby_toggle_command([]) is False
    assert notifications[-1][1].get("icon") == "error"
    assert rpc_state["enabled"] is True
    rpc_state["fail_set"] = False

    # 关闭状态下禁止回写同步，不调用 sync_once
    called = {"sync": 0}
    real_emby_module = dc._emby_module  # pylint: disable=protected-access

    class FakeWB:
        @staticmethod
        def sync_once():
            called["sync"] += 1
            return {"status": "ok"}

    dc._emby_module = lambda: FakeWB  # pylint: disable=protected-access,unnecessary-lambda
    rpc_state["enabled"] = False
    dc._emby_sync_and_show(True)  # pylint: disable=protected-access
    assert called["sync"] == 0
    assert shown and shown[-1][0] == dc.L(30705) and shown[-1][1] == dc.L(30804)
    rpc_state["enabled"] = True
    dc._emby_sync_and_show(False)  # pylint: disable=protected-access
    assert called["sync"] == 1
    dc._emby_module = real_emby_module  # pylint: disable=protected-access

    # 槽位选项：11 项，剧库在留空之前，选中写入 home.slotN=juku
    values = [v for v, _lbl in dc.SLOT_OPTIONS]
    assert values == [
        "movies",
        "tvshows",
        "music",
        "tv",
        "video",
        "pictures",
        "network",
        "settings",
        "favorites",
        "juku",
        "none",
    ], values
    FakeDialog.seq = [values.index("juku")]
    assert dc.handle_slot_command(["2"]) is True
    assert commands[-1] == "Skin.SetString(home.slot2,juku)"
    assert len(FakeDialog.last[1]) == 11


def test_service_unit_and_skin_contracts():
    unit = (DC_DIR / "system.d/dune-emby-writeback.service").read_text(encoding="utf-8")
    assert "ConditionPathExists=!/storage/.kodi/userdata/emby_disabled" in unit
    assert "ConditionPathExists=/storage/.kodi/userdata/emby_session.json" in unit

    skin = ROOT / "packages/mediacenter/kodi-theme-bluray/files/1080p"
    home = (skin / "Home.xml").read_text(encoding="utf-8")
    assert home.count('content="HomeNavButton"') == 70
    assert home.count("plugin://plugin.video.juku/?action=category&amp;typeId=1&amp;page=1") == 7
    assert home.count("plugin://plugin.video.juku/?action=category&amp;typeId=2&amp;page=1") == 7
    assert home.count("RunAddon(plugin.video.juku)") == 7
    assert home.count("System.GetBool(emby.enabled)") == 28
    settings = (skin / "Settings.xml").read_text(encoding="utf-8")
    assert "RunScript(script.dune-control,emby-toggle)" in settings
    assert "$VAR[EmbyEnabledLabelVar]" in settings
    includes = (skin / "Includes.xml").read_text(encoding="utf-8")
    assert (
        '<param name="act3">noop</param>' in includes
        and '<param name="cond3">false</param>' in includes
    )
    assert '<onclick condition="$PARAM[cond3]">$PARAM[act3]</onclick>' in includes
    myvideo = (skin / "MyVideoNav.xml").read_text(encoding="utf-8")
    assert (
        "$INFO[ListItem.Art(poster)]" in myvideo
        and "<aspectratio>scale</aspectratio>" not in myvideo
    )

    p119 = (
        ROOT
        / "projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-119-r233-video-group-nav-fallback.patch"
    ).read_text(encoding="utf-8")
    assert "if (item.IsPlugin())" in p119 and "return true;" in p119
    p102 = (
        ROOT / "projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch"
    ).read_text(encoding="utf-8")
    for tok in (
        'setting id="emby.enabled"',
        "SETTING_EMBY_ENABLED",
        "SetEnabled(bool enabled)",
        "STR_EMBY_DISABLED_STATUS",
        "emby_disabled",
        "Task::Type::PURGE",
        "PurgeLibrary",
    ):
        assert tok in p102, tok


if __name__ == "__main__":
    test_emby_writeback_marker()
    test_default_toggle_and_slot()
    test_service_unit_and_skin_contracts()
    print("R242 Emby switch / writeback marker / Juku slot assertions OK")
