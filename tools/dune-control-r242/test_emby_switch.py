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
    assert home.count("plugin://plugin.video.juku/?action=category&amp;typeId=2&amp;page=1") == 14
    assert home.count("RunAddon(plugin.video.juku)") == 0
    assert home.count("ActivateWindow(AddonBrowser)") == 0
    assert home.count("ActivateWindow(Videos,videodb://tvshows/titles/,return)") == 14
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


def test_writeback_disable_mid_sync():
    wb = load_module("emby_writeback_r245", "emby_writeback.py")
    saved_override = os.environ.pop("DUNE_EMBY_ENABLED", None)
    try:
        with tempfile.TemporaryDirectory(prefix="r245_wb_") as tmp:
            marker = os.path.join(tmp, "emby_disabled")
            state = wb.empty_state()
            for idx in range(4):
                state["pending"][f"id{idx}:position"] = {
                    "id": f"id{idx}",
                    "kind": "position",
                    "value": 30,
                    "attempts": 0,
                    "next_retry": 0,
                }

            class DisableOnFirstApi:
                def __init__(self, marker_file):
                    self.marker_file = marker_file
                    self.calls = []

                def apply(self, action):
                    self.calls.append(action["id"])
                    Path(self.marker_file).write_text("disabled\n", encoding="utf-8")
                    return {}

            api = DisableOnFirstApi(marker)
            # pylint: disable-next=protected-access
            result = wb._apply_pending(state, api, 1000, marker)
            assert api.calls == ["id0"], api.calls
            assert result["disabled"] is True and result["pushed"] == 1, result
            assert result["failed"] == 0, result
            assert sorted(state["pending"]) == [
                "id1:position",
                "id2:position",
                "id3:position",
            ], state["pending"]
            for item in state["pending"].values():
                assert item["attempts"] == 0 and item["next_retry"] == 0

            # sync_once：循环内首条推送后出现 marker -> 中止本轮并落盘保留剩余队列
            os.remove(marker)
            state2 = wb.empty_state()
            for idx in range(4):
                state2["pending"][f"id{idx}:position"] = {
                    "id": f"id{idx}",
                    "kind": "position",
                    "value": 30,
                    "attempts": 0,
                    "next_retry": 0,
                }
            state_path = os.path.join(tmp, "state.json")
            session_path = os.path.join(tmp, "session.json")
            lock_path = os.path.join(tmp, "wb.lock")
            wb.save_state(state2, state_path)
            Path(session_path).write_text(
                json.dumps({"serverUrl": "http://127.0.0.1:9", "userId": "u", "accessToken": "t"}),
                encoding="utf-8",
            )
            sync_api = DisableOnFirstApi(marker)
            sync_result = wb.sync_once(
                state_path=state_path,
                session_path=session_path,
                db_path=os.path.join(tmp, "missing.db"),
                fav_path=os.path.join(tmp, "fav.xml"),
                lock_path=lock_path,
                api=sync_api,
                now=2000,
                marker_path=marker,
            )
            assert sync_result["status"] == "disabled" and sync_result["ok"] is True
            assert sync_result["pushed"] == 1 and len(sync_api.calls) == 1, sync_result
            saved = wb.load_state(state_path)
            assert len(saved["pending"]) == 3, saved
            assert saved["pending_count"] == 3 and saved["last_result"] == "disabled", saved

            # sync_once：初始检查通过后、_apply_pending 前出现 marker -> 0 次推送且原队列不动
            os.remove(marker)
            state_path2 = os.path.join(tmp, "state2.json")
            wb.save_state(state, state_path2)
            real_read = wb.read_kodi_library

            def read_then_disable(db):
                out = real_read(db)
                Path(marker).write_text("disabled\n", encoding="utf-8")
                return out

            wb.read_kodi_library = read_then_disable
            pre_api = DisableOnFirstApi(os.path.join(tmp, "must_not_exist"))
            try:
                pre_result = wb.sync_once(
                    state_path=state_path2,
                    session_path=session_path,
                    db_path=os.path.join(tmp, "missing.db"),
                    fav_path=os.path.join(tmp, "fav.xml"),
                    lock_path=lock_path,
                    api=pre_api,
                    now=3000,
                    marker_path=marker,
                )
            finally:
                wb.read_kodi_library = real_read
            assert pre_result["status"] == "disabled" and pre_result["pushed"] == 0
            assert pre_api.calls == [], pre_api.calls
            assert not os.path.exists(os.path.join(tmp, "must_not_exist"))
            saved2 = wb.load_state(state_path2)
            assert sorted(saved2["pending"]) == [
                "id1:position",
                "id2:position",
                "id3:position",
            ], saved2["pending"]
    finally:
        if saved_override is not None:
            os.environ["DUNE_EMBY_ENABLED"] = saved_override


if __name__ == "__main__":
    test_emby_writeback_marker()
    test_writeback_disable_mid_sync()
    test_default_toggle_and_slot()
    test_service_unit_and_skin_contracts()
    print("R242 Emby switch / writeback marker / Juku slot assertions OK")
