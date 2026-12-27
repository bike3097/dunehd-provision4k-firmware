#!/usr/bin/env python3
"""R207 P1 离线单测：直播助手 / Emby 回写与规则 / 播放器记忆与常驻服务。"""

import importlib.util
import json
import os
import sqlite3
import sys
import tempfile
import types
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
ADDON = REPO / "packages/addons/script/dune-control"
sys.path.insert(0, str(ADDON))


def load_module(name, filename):
    spec = importlib.util.spec_from_file_location(name, ADDON / filename)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    spec.loader.exec_module(mod)
    return mod


live = load_module("live_assistant", "live_assistant.py")
pm = load_module("player_memory", "player_memory.py")
rules = load_module("emby_rules", "emby_rules.py")
wb = load_module("emby_writeback", "emby_writeback.py")


class LiveAssistantTest(unittest.TestCase):
    def test_number_matching(self):
        channels = [
            {"channelid": 1, "channelnumber": 5, "subchannelnumber": 1, "label": "CCTV5+"},
            {"channelid": 2, "channelnumber": 5, "subchannelnumber": 0, "label": "CCTV5"},
            {"channelid": 3, "channelnumber": 12, "label": "Test"},
        ]
        self.assertEqual([c["channelid"] for c in live.find_by_number(channels, "5.1")], [1])
        self.assertEqual([c["channelid"] for c in live.find_by_number(channels, "05")], [2, 1])
        self.assertEqual([c["channelid"] for c in live.find_by_number(channels, "1")], [3])
        self.assertEqual(live.find_by_number(channels, ""), [])
        self.assertEqual(live.number_label(channels[0]), "5.1")

    def test_format_and_epg_and_conflicts(self):
        now = {
            "title": "新闻",
            "plot": "摘要",
            "starttime": "2026-12-22T20:00:00",
            "endtime": "2026-12-22T20:30:00",
            "hastimer": True,
        }
        channel = {
            "channelid": 10,
            "channelnumber": 1,
            "label": "CCTV1",
            "broadcastnow": now,
            "broadcastnext": {"title": "电视剧"},
            "isrecording": True,
        }
        line = live.format_channel_line(
            channel,
            current_id=10,
            now_prefix="当前: ",
            next_prefix="下一: ",
            recording_text="录制",
            scheduled_text="预约",
            current_text="正在播放",
        )
        self.assertIn("CCTV1", line)
        self.assertIn("新闻", line)
        self.assertIn("正在播放", line)
        self.assertIn("录制", line)
        self.assertIn("预约", line)
        epg = live.epg_text(channel, "当前", "下一", "录制", "预约")
        self.assertIn("摘要", epg)
        self.assertIn("20:00–20:30", epg)
        timers = [
            {
                "channelid": 99,
                "title": "冲突节目",
                "starttime": "2026-12-22T20:15:00",
                "endtime": "2026-12-22T21:00:00",
                "state": 1,
            },
            {
                "channelid": 99,
                "title": "已结束",
                "starttime": "2026-12-22T20:15:00",
                "endtime": "2026-12-22T21:00:00",
                "state": 4,
            },
            {
                "channelid": 10,
                "title": "同频道",
                "starttime": "2026-12-22T20:15:00",
                "endtime": "2026-12-22T21:00:00",
                "state": 1,
            },
        ]
        conflicts = live.find_timer_conflicts(channel, timers)
        self.assertEqual([t["title"] for t in conflicts], ["冲突节目"])

    def test_rpc_and_state(self):
        calls = []

        def fake_rpc(method, params):
            calls.append((method, params))
            if method == "PVR.GetTimers":
                return {"result": {"timers": []}}
            return {"result": {}}

        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "live.json")
            assistant = live.LiveAssistant(fake_rpc, state_path=path)
            assistant.remember_channel({"channelid": 7, "channelnumber": 3, "label": "TV"})
            assistant.remember_group(2)
            reloaded = live.LiveAssistant(fake_rpc, state_path=path)
            self.assertEqual(reloaded.last_channel()["channelid"], 7)
            self.assertEqual(reloaded.group_id(), 2)
            reloaded.record("on", channel_id=7)
            self.assertEqual(calls[-1], ("PVR.Record", {"record": "on", "channel": 7}))
            reloaded.timers()
            method, params = calls[-1]
            self.assertEqual(method, "PVR.GetTimers")
            for prop in ("starttime", "endtime", "state"):
                self.assertIn(prop, params["properties"])


class EmbyRulesTest(unittest.TestCase):
    def test_priority_and_modes(self):
        base = {"id": "55", "name": "周杰伦演唱会", "genres": ["音乐"]}
        self.assertTrue(rules.is_concert_series(base))
        self.assertFalse(rules.is_concert_series(base, {"mode": "off", "force_concert": ["55"]}))
        self.assertFalse(
            rules.is_concert_series(base, {"mode": "auto", "force_not_concert": ["周杰伦演唱会"]})
        )
        self.assertTrue(
            rules.is_concert_series(
                {"id": "1", "name": "X", "genres": ["Drama"]},
                {"mode": "strict", "force_concert": ["1"]},
            )
        )
        self.assertFalse(rules.is_concert_series(base, {"mode": "strict"}))
        self.assertTrue(
            rules.is_concert_series(
                {"id": "2", "name": "Live at Budokan", "genres": ["Drama"]},
                {"mode": "strict", "include_keywords": ["live at"]},
            )
        )
        self.assertFalse(
            rules.is_concert_series(base, {"mode": "auto", "exclude_genres": ["音乐"]})
        )
        self.assertTrue(
            rules.is_concert_series(
                {"id": "3", "name": "Concert", "genres": ["Drama"]},
                {"mode": "auto", "exclude_keywords": ["opera"]},
            )
        )

    def test_save_load_and_edit(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "emby_rules.json")
            r = rules.default_rules()
            r = rules.add_rule(r, "include_keywords", "Live")
            r = rules.add_rule(r, "include_keywords", "live")
            self.assertEqual(r["include_keywords"], ["Live"])
            r = rules.add_rule(r, "force_concert", "42")
            r = rules.remove_rule(r, "include_keywords", 0)
            saved = rules.save_rules(r, path)
            loaded = rules.load_rules(path)
            self.assertEqual(saved["force_concert"], ["42"])
            self.assertEqual(loaded["force_concert"], ["42"])
            self.assertEqual(loaded["include_keywords"], [])
            with self.assertRaises(ValueError):
                rules.add_rule(r, "bogus", "x")
            self.assertIn("mode=auto", rules.rules_summary(loaded))


class PlayerMemoryTest(unittest.TestCase):
    def test_rounding_and_parse(self):
        self.assertEqual(pm.round_audio_delay(0.049), 0.05)
        self.assertEqual(pm.round_audio_delay(-10.0), -10.0)
        self.assertEqual(pm.round_audio_delay(99), 10.0)
        self.assertEqual(pm.round_subtitle_delay(0.24), 0.2)
        self.assertEqual(pm.parse_delay_label("-100 ms"), -0.1)
        self.assertEqual(pm.parse_delay_label("0.150"), 0.15)
        self.assertEqual(pm.parse_delay_label(""), 0.0)
        self.assertEqual(pm.subtitle_actions(0.0, 0.3), (3, 0))
        self.assertEqual(pm.subtitle_actions(0.2, 0.0), (0, 2))
        self.assertEqual(pm.subtitle_actions(0.2, 0.2), (0, 0))

    def test_keys_and_stream_matching(self):
        key, title = pm.make_item_key(
            {"type": "episode", "tvshowid": 5, "showtitle": "Show", "season": 2, "episode": 3}
        )
        self.assertEqual(key, "show:5")
        self.assertEqual(title, "Show S02E03")
        key2, _ = pm.make_item_key(
            {"type": "episode", "tvshowid": 5, "showtitle": "Show", "season": 3, "episode": 1}
        )
        self.assertEqual(key, key2)
        self.assertEqual(pm.make_item_key({"type": "movie", "id": 9, "title": "M"})[0], "movie:9")
        self.assertEqual(
            pm.make_item_key({"type": "channel", "id": 12, "label": "TV"})[0], "channel-id:12"
        )
        self.assertEqual(
            pm.make_item_key({"type": "channel", "channelnumber": 6, "label": "CCTV6"})[0],
            "channel:6",
        )
        streams = [
            {"index": 0, "language": "eng", "name": "Stereo"},
            {"index": 1, "language": "zho", "name": "AC3 5.1"},
            {"index": 2, "language": "und", "name": ""},
        ]
        self.assertEqual(
            pm.find_stream_index(streams, {"language": "zho", "name": "AC3 5.1", "index": 0}), 1
        )
        self.assertEqual(pm.find_stream_index(streams, {"language": "und", "index": 2}), 2)
        self.assertEqual(pm.find_stream_index(streams, {"language": "jpn", "index": 0}), 0)
        self.assertIsNone(pm.find_stream_index(streams, {"language": "jpn", "index": 9}))

    def test_state_and_remember(self):
        with tempfile.TemporaryDirectory() as tmp:
            old = os.environ.get("DUNE_SETTINGS_DIR")
            os.environ["DUNE_SETTINGS_DIR"] = tmp
            try:
                state = pm.load_state()
                self.assertTrue(state["enabled"])
                item = {"type": "movie", "id": 3, "title": "Film"}
                props = {
                    "currentaudiostream": {"index": 1, "language": "zho", "name": "AC3"},
                    "subtitleenabled": True,
                    "currentsubtitle": {"index": 0, "language": "zho", "name": "简体"},
                }
                key, title = pm.make_item_key(item)
                snap = pm.capture_snapshot(item, props, 0.05, -0.2)
                self.assertTrue(pm.remember(state, key, title, snap))
                pm.save_state(state)
                reloaded = pm.load_state()
                self.assertEqual(reloaded["items"]["movie:3"]["audio"]["language"], "zho")
                self.assertEqual(reloaded["items"]["movie:3"]["subtitle_delay"], -0.2)
                self.assertEqual(pm.clear_items(reloaded, ["movie:3"]), 1)
                self.assertEqual(reloaded["items"], {})
            finally:
                if old is None:
                    os.environ.pop("DUNE_SETTINGS_DIR", None)
                else:
                    os.environ["DUNE_SETTINGS_DIR"] = old


class FakeXbmc:  # pylint: disable=protected-access
    calls: list = []
    LOGDEBUG = 1
    LOGINFO = 2
    LOGWARNING = 3

    class Player:
        pass

    class Monitor:
        def abortRequested(self):
            return True

        def waitForAbort(self, _timeout):
            return True

    @classmethod
    def log(cls, message, level=0):
        cls.calls.append(("log", message, level))

    @classmethod
    def executeJSONRPC(cls, request):
        data = json.loads(request)
        cls.calls.append(("rpc", data["method"], data.get("params")))
        if data["method"] == "Player.GetItem":
            return json.dumps({"result": {"item": {"type": "movie", "id": 8, "title": "Film"}}})
        if data["method"] == "Player.GetProperties":
            return json.dumps(
                {
                    "result": {
                        "currentaudiostream": {"index": 0, "language": "eng"},
                        "audiostreams": [
                            {"index": 0, "language": "eng"},
                            {"index": 1, "language": "zho"},
                        ],
                        "subtitleenabled": False,
                        "currentsubtitle": {"index": 0},
                        "subtitles": [],
                    }
                }
            )
        return json.dumps({"result": {}})

    @classmethod
    def getInfoLabel(cls, name):
        if name == "Player.AudioDelay":
            return "0.000"
        if name == "Player.SubtitleDelay":
            return "0.000"
        return ""

    @classmethod
    def executebuiltin(cls, command):
        cls.calls.append(("builtin", command))


class ServiceTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        os.environ["DUNE_SETTINGS_DIR"] = self.tmp.name
        FakeXbmc.calls = []
        fake = types.ModuleType("xbmc")
        for attr in ("LOGDEBUG", "LOGINFO", "LOGWARNING"):
            setattr(fake, attr, getattr(FakeXbmc, attr))
        for attr in (
            "Player",
            "Monitor",
            "log",
            "executeJSONRPC",
            "getInfoLabel",
            "executebuiltin",
        ):
            setattr(fake, attr, getattr(FakeXbmc, attr))
        self._old_xbmc = sys.modules.get("xbmc")
        sys.modules["xbmc"] = fake
        self.service = load_module("dune_control_service", "service.py")

    def tearDown(self):
        if self._old_xbmc is not None:
            sys.modules["xbmc"] = self._old_xbmc
        else:
            sys.modules.pop("xbmc", None)
        os.environ.pop("DUNE_SETTINGS_DIR", None)
        self.tmp.cleanup()

    # pylint: disable=protected-access
    def test_apply_and_snapshot(self):
        svc = self.service.PlayerMemoryService()
        svc.state = {
            "version": 1,
            "enabled": True,
            "items": {
                "movie:8": {
                    "audio": {"language": "zho", "name": "", "index": 1},
                    "subtitle_enabled": False,
                    "subtitle": None,
                    "audio_delay": 0.05,
                    "subtitle_delay": 0.0,
                    "title": "Film",
                }
            },
        }
        svc._apply_preferences()
        rpc_calls = [c for c in FakeXbmc.calls if c[0] == "rpc"]
        methods = [c[1] for c in rpc_calls]
        self.assertIn("Player.SetAudioStream", methods)
        self.assertIn("Player.SetAudioDelay", methods)
        snapshot = svc._poll_snapshot()
        self.assertEqual(snapshot["audio"]["language"], "eng")
        self.assertEqual(svc.current_key, "movie:8")
        svc._flush_snapshot()
        saved = pm.load_state(os.path.join(self.tmp.name, "player_memory.json"))
        self.assertEqual(saved["items"]["movie:8"]["audio"]["language"], "eng")


class EmbyWritebackTest(unittest.TestCase):
    def test_read_library_split_path(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = os.path.join(tmp, "MyVideos131.db")
            conn = sqlite3.connect(db)
            conn.executescript("""
                CREATE TABLE movie_view (
                    idMovie INTEGER, strFileName TEXT, strPath TEXT,
                    playCount INTEGER, resumeTimeInSeconds INTEGER, totalTimeInSeconds INTEGER
                );
                CREATE TABLE episode_view (
                    idEpisode INTEGER, strFileName TEXT, strPath TEXT,
                    playCount INTEGER, resumeTimeInSeconds INTEGER, totalTimeInSeconds INTEGER
                );
                CREATE TABLE musicvideo_view (
                    idMVideo INTEGER, strFileName TEXT, strPath TEXT,
                    playCount INTEGER, resumeTimeInSeconds INTEGER, totalTimeInSeconds INTEGER
                );
                CREATE TABLE tvshow_view (idShow INTEGER, strPath TEXT);
                INSERT INTO movie_view VALUES (1, 'abc123.iso', 'emby://play/', 1, 0, 3600);
                INSERT INTO episode_view VALUES (2, 'ep999', 'emby://play/', 0, 120, 2400);
                INSERT INTO musicvideo_view VALUES (3, 'mv77', 'emby://play/', 1, 0, 300);
                INSERT INTO tvshow_view VALUES (10, 'emby://series/show55/');
                """)
            conn.commit()
            conn.close()
            media, maps = wb.read_kodi_library(db)
            self.assertTrue(media["abc123"]["played"])
            self.assertEqual(media["ep999"]["position"], 120)
            self.assertEqual(maps["movies"][1], "abc123")
            self.assertEqual(maps["episodes"][2], "ep999")
            self.assertEqual(maps["musicvideos"][3], "mv77")
            self.assertEqual(maps["shows"][10], "show55")

    def test_read_library_corrupt_db_raises(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = os.path.join(tmp, "MyVideos131.db")
            with open(db, "wb") as handle:
                handle.write(b"not a sqlite database")
            with self.assertRaises(wb.KodiLibraryReadError):
                wb.read_kodi_library(db)

    def test_sync_once_library_unavailable_preserves_favorites(self):
        with tempfile.TemporaryDirectory() as tmp:
            corrupt_db = os.path.join(tmp, "MyVideos131.db")
            with open(corrupt_db, "wb") as handle:
                handle.write(b"not a sqlite database")
            fav_path = os.path.join(tmp, "favourites.xml")
            with open(fav_path, "w", encoding="utf-8") as handle:
                handle.write(
                    '<favourites><favourite name="Show 10" '
                    'path="videodb://tvshows/titles/10/"></favourite></favourites>'
                )
            session_path = os.path.join(tmp, "session.json")
            with open(session_path, "w", encoding="utf-8") as handle:
                json.dump(
                    {"serverUrl": "http://127.0.0.1:1", "userId": "u", "accessToken": "t"},
                    handle,
                )

            class Api:
                def __init__(self):
                    self.calls = 0

                def apply(self, _action):
                    self.calls += 1
                    return {}

            for index, db_path in enumerate((corrupt_db, "")):
                state_path = os.path.join(tmp, f"state-{index}.json")
                lock_path = os.path.join(tmp, f"sync-{index}.lock")
                state = wb.empty_state()
                state["baseline"]["show55"] = {
                    "played": False,
                    "position": 0,
                    "favorite": True,
                }
                wb.save_state(state, state_path)
                api = Api()
                result = wb.sync_once(
                    state_path=state_path,
                    session_path=session_path,
                    db_path=db_path,
                    fav_path=fav_path,
                    lock_path=lock_path,
                    api=api,
                    now=100,
                )
                saved = wb.load_state(state_path)
                self.assertFalse(result["ok"])
                self.assertEqual(result["status"], "queued")
                self.assertEqual(result["last_error"], "library_unavailable")
                self.assertEqual(result["pending"], 0)
                self.assertEqual(api.calls, 0)
                self.assertEqual(saved["pending"], {})
                self.assertTrue(saved["baseline"]["show55"]["favorite"])

    def test_prepare_actions_and_pending_preserve(self):
        state = wb.empty_state()
        media = {"a": {"played": False, "position": 0, "total": 100}}
        fav = set()
        self.assertEqual(wb.prepare_actions(state, media, fav, 100), 0)
        state["baseline"]["a"] = {"played": False, "position": 20, "favorite": False}
        state["pending"]["a:position"] = {
            "id": "a",
            "kind": "position",
            "value": 50,
            "attempts": 2,
            "next_retry": 200,
            "created": 50,
        }
        # 本地库暂时为空（库被锁/刷新）时不能丢弃离线队列
        self.assertEqual(wb.prepare_actions(state, {}, set(), 150), 0)
        self.assertIn("a:position", state["pending"])
        # 条目重新出现且本地已回到基线 => 撤销该动作
        media2 = {"a": {"played": False, "position": 20, "total": 100}}
        wb.prepare_actions(state, media2, set(), 160)
        self.assertNotIn("a:position", state["pending"])
        # 变成已播时同时清空远端续播位置
        media3 = {"a": {"played": True, "position": 0, "total": 100}}
        wb.prepare_actions(state, media3, set(), 170)
        self.assertEqual(state["pending"]["a:played"]["value"], True)
        self.assertEqual(state["pending"]["a:position"]["value"], 0)

    # pylint: disable=protected-access
    def test_apply_pending_short_circuit(self):
        state = wb.empty_state()
        for idx in range(3):
            state["pending"][f"id{idx}:position"] = {
                "id": f"id{idx}",
                "kind": "position",
                "value": 10,
                "attempts": 0,
                "next_retry": 0,
            }

        class NetApi:
            calls = 0

            def apply(self, _action):
                NetApi.calls += 1
                raise wb.EmbyHttpError(0, "offline")

        result = wb._apply_pending(state, NetApi(), 1000)
        self.assertEqual(NetApi.calls, 1)
        self.assertEqual(result["failed"], 3)
        self.assertEqual(result["last_error"], "network")
        for action in state["pending"].values():
            self.assertGreater(action["next_retry"], 1000)

        class AuthApi:
            calls = 0

            def apply(self, _action):
                AuthApi.calls += 1
                raise wb.EmbyHttpError(401, "expired")

        state2 = wb.empty_state()
        state2["pending"] = {
            f"id{idx}:favorite": {
                "id": f"id{idx}",
                "kind": "favorite",
                "value": True,
                "attempts": 0,
                "next_retry": 0,
            }
            for idx in range(2)
        }
        result2 = wb._apply_pending(state2, AuthApi(), 2000)
        self.assertEqual(AuthApi.calls, 1)
        self.assertTrue(result2["auth_error"])
        self.assertEqual(result2["last_error"], "auth")

    def test_sync_once_library_failure_keeps_queue(self):
        with tempfile.TemporaryDirectory() as tmp:
            state_path = os.path.join(tmp, "state.json")
            session_path = os.path.join(tmp, "session.json")
            fav_path = os.path.join(tmp, "favourites.xml")
            lock_path = os.path.join(tmp, "sync.lock")
            with open(session_path, "w", encoding="utf-8") as handle:
                json.dump(
                    {
                        "serverUrl": "http://127.0.0.1:1",
                        "userId": "u",
                        "accessToken": "t",
                    },
                    handle,
                )
            state = wb.empty_state()
            state["baseline"]["a"] = {"played": False, "position": 0, "favorite": False}
            state["pending"]["a:position"] = {
                "id": "a",
                "kind": "position",
                "value": 30,
                "attempts": 0,
                "next_retry": 0,
            }
            wb.save_state(state, state_path)

            class OkApi:
                def apply(self, _action):
                    return {}

            result = wb.sync_once(
                state_path=state_path,
                session_path=session_path,
                db_path=os.path.join(tmp, "missing.db"),
                fav_path=fav_path,
                lock_path=lock_path,
                api=OkApi(),
                now=100,
            )
            saved = wb.load_state(state_path)
            self.assertEqual(result["pushed"], 1)
            self.assertEqual(saved["pending"], {})


if __name__ == "__main__":
    unittest.main(verbosity=2)
