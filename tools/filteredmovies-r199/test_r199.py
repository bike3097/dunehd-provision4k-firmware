# mypy: disable-error-code="attr-defined"
# pylint: disable=import-error, wrong-import-position
import os
import pathlib
import shutil
import sqlite3
import sys
import tempfile
import time
import types

root = pathlib.Path(sys.argv[1]).resolve()
tmp_root = pathlib.Path(tempfile.mkdtemp(prefix="fm-r199-test-"))


class FakeMonitor:
    def waitForAbort(self, _timeout=None):
        return False

    def abortRequested(self):
        return False


builtins_called: list[str] = []
xbmc = types.ModuleType("xbmc")
xbmc.LOGINFO = 1
xbmc.LOGWARNING = 2
xbmc.LOGERROR = 3
xbmc.log = lambda *args, **kwargs: None
xbmc.sleep = lambda _ms: None
xbmc.Monitor = FakeMonitor
xbmc.Player = object
xbmc.getInfoLabel = lambda label: ""
xbmc.getCondVisibility = lambda label: False
xbmc.executebuiltin = builtins_called.append
xbmc.getSkinDir = lambda: "skin.bluray"


class FakeDialog:
    choice = 0

    def contextmenu(self, _options):
        return self.choice

    def notification(self, *args, **kwargs):
        pass


xbmcgui = types.ModuleType("xbmcgui")
xbmcgui.WindowXML = object
xbmcgui.WindowXMLDialog = object
xbmcgui.Window = lambda _wid: None
xbmcgui.ListItem = object
xbmcgui.Dialog = FakeDialog

xbmcvfs = types.ModuleType("xbmcvfs")


def fake_translate_path(path):
    if path.startswith("special://"):
        return str(tmp_root / path.replace("://", "_").strip("/"))
    return path


xbmcvfs.translatePath = fake_translate_path
xbmcvfs.exists = lambda path: False
xbmcvfs.listdir = lambda path: ([], [])

xbmcaddon = types.ModuleType("xbmcaddon")


class FakeAddon:
    def __init__(self, *_args, **_kwargs):
        pass

    def getSetting(self, _key):
        return ""

    def getAddonInfo(self, _key):
        return str(root)


xbmcaddon.Addon = FakeAddon
xbmcplugin = types.ModuleType("xbmcplugin")
sys.modules.update(
    {
        "xbmc": xbmc,
        "xbmcgui": xbmcgui,
        "xbmcvfs": xbmcvfs,
        "xbmcaddon": xbmcaddon,
        "xbmcplugin": xbmcplugin,
    }
)
sys.path.insert(0, str(root))

from lib import video_library  # noqa: E402  pylint: disable=import-error


class FakeSQLite:
    def __init__(self, path):
        self.path = path


class FakeAccess:
    mode = "sqlite"
    available = True

    def __init__(self, key, sqlite_library=None):
        self._key = key
        self.sqlite = sqlite_library

    @property
    def cache_key(self):
        return ["sqlite", self._key]


def rating_rules(filters):
    built = video_library.build_filter(filters, media_type="movie")
    assert built and "and" in built, built
    return [rule for rule in built["and"] if rule.get("field") == "rating" or "or" in rule]


def test_rating_ranges():
    rules = rating_rules({"filter.rating.9-8": True})
    assert rules == [{"field": "rating", "operator": "between", "value": ["8.0", "8.999"]}], rules
    rules = rating_rules({"filter.rating.8-7": True})
    assert rules[0]["value"] == ["7.0", "7.999"], rules
    assert float(rules[0]["value"][1]) < 8.0
    rules = rating_rules({"filter.rating.10-9": True})
    assert rules[0]["value"] == ["9.0", "10.0"], rules
    rules = rating_rules({"filter.rating.6分以下": True})
    assert rules == [{"field": "rating", "operator": "lessthan", "value": "6.0"}], rules
    rules = rating_rules({"filter.rating.6分以下": True, "filter.rating.7-6": True})
    assert rules == [{"field": "rating", "operator": "lessthan", "value": "7.0"}], rules
    rules = rating_rules({"filter.rating.9-8": True, "filter.rating.8-7": True})
    assert rules[0]["value"] == ["7.0", "8.999"], rules
    rules = rating_rules({"filter.rating.10-9": True, "filter.rating.9-8": True})
    assert rules[0]["value"] == ["8.0", "10.0"], rules
    rules = rating_rules(
        {
            "filter.rating.10-9": True,
            "filter.rating.9-8": True,
            "filter.rating.8-7": True,
            "filter.rating.7-6": True,
            "filter.rating.6分以下": True,
        }
    )
    assert rules == [{"field": "rating", "operator": "lessthan", "value": "10.01"}], rules


def make_mixed_reader(counter):
    movie = {
        "movieid": 1,
        "title": "Movie",
        "art": {},
        "rating": 8.0,
        "year": 2020,
        "resume": {},
        "runtime": 100,
        "lastplayed": "",
        "playcount": 0,
        "dateadded": "2020-01-01",
    }
    tvshow = {
        "tvshowid": 7,
        "title": "Show",
        "art": {},
        "rating": 9.0,
        "year": 2021,
        "episode": 10,
        "watchedepisodes": 2,
        "lastplayed": "2024-01-01",
        "playcount": 0,
        "dateadded": "2021-01-01",
    }

    def read(payload):
        if isinstance(payload, list):
            result = []
            for command in payload:
                if command["method"] == "VideoLibrary.GetMovies":
                    result.append({"id": command["id"], "result": {"movies": [movie]}})
                elif command["method"] == "VideoLibrary.GetTVShows":
                    result.append({"id": command["id"], "result": {"tvshows": [tvshow]}})
            return result
        method = payload["method"]
        if method == "VideoLibrary.GetMovies":
            return {"movies": [movie]}
        if method == "VideoLibrary.GetTVShows":
            return {"tvshows": [tvshow]}
        if method == "VideoLibrary.GetEpisodes":
            counter["episodes"] += 1
            return {
                "episodes": [
                    {"tvshowid": 7, "resume": {"position": 1000, "total": 2000}},
                    {"tvshowid": 7, "resume": {"position": 500, "total": 2000}},
                ]
            }
        return {}

    return read


def test_mixed_and_documentary_progress_cache():
    counter = {"episodes": 0}
    read = make_mixed_reader(counter)
    access = FakeAccess("mixed")
    items = video_library.get_mixed_items(read, {}, 10, access=access)
    tv_item = next(item for item in items if item["media_type"] == "tvshow")
    assert abs(tv_item["partial_progress"] - 0.75) < 1e-6, tv_item
    assert counter["episodes"] == 1
    items = video_library.get_mixed_items(read, {}, 10, access=access)
    tv_item = next(item for item in items if item["media_type"] == "tvshow")
    assert abs(tv_item["partial_progress"] - 0.75) < 1e-6, tv_item
    assert counter["episodes"] == 1, "progress map should be served from cache"

    doc_access = FakeAccess("doc")
    doc_items = video_library.get_documentary_items(read, {}, 10, access=doc_access)
    doc_tv = next(item for item in doc_items if item["media_type"] == "tvshow")
    assert abs(doc_tv["partial_progress"] - 0.75) < 1e-6, doc_tv
    assert counter["episodes"] == 2


def test_sqlite_mtime_invalidates_cache():
    db_path = tmp_root / "video.db"
    db_path.write_bytes(b"v1")
    access = FakeAccess("db", FakeSQLite(str(db_path)))
    counter = {"episodes": 0}
    read = make_mixed_reader(counter)
    video_library.get_mixed_items(read, {}, 10, access=access)
    video_library.get_mixed_items(read, {}, 10, access=access)
    assert counter["episodes"] == 1
    future = time.time() + 5
    os.utime(db_path, (future, future))
    video_library.get_mixed_items(read, {}, 10, access=access)
    assert counter["episodes"] == 2


def test_sqlite_wal_invalidates_cache():
    db_path = tmp_root / "wal-video.db"
    db_path.write_bytes(b"v1")
    wal_path = pathlib.Path(f"{db_path}-wal")
    wal_path.write_bytes(b"w1")
    access = FakeAccess("wal", FakeSQLite(str(db_path)))
    counter = {"episodes": 0}
    read = make_mixed_reader(counter)
    video_library.get_mixed_items(read, {}, 10, access=access)
    video_library.get_mixed_items(read, {}, 10, access=access)
    assert counter["episodes"] == 1
    future = time.time() + 5
    os.utime(wal_path, (future, future))
    video_library.get_mixed_items(read, {}, 10, access=access)
    assert counter["episodes"] == 2, "WAL sidecar mtime change must invalidate cache"
    wal_path.write_bytes(b"w2-larger")
    video_library.get_mixed_items(read, {}, 10, access=access)
    assert counter["episodes"] == 3, "WAL sidecar size change must invalidate cache"


def test_bluray_home_background():
    from lib import default_entry

    image = tmp_root / "fanart.jpg"
    image.write_bytes(b"fanart-bytes")
    FakeDialog.choice = 0
    builtins_called.clear()
    default_entry.set_home_background(str(image))
    profile = tmp_root / "special_profile"
    assert (profile / "bluray_custom.jpg").read_bytes() == b"fanart-bytes"
    assert (profile / "bluray_menu_bg.jpg").read_bytes() == b"fanart-bytes"
    assert "Skin.SetString(bg_style,4)" in builtins_called
    assert "Skin.SetString(menu.bg_theme,2)" in builtins_called
    FakeDialog.choice = 1
    builtins_called.clear()
    default_entry.set_home_background(str(image))
    assert "Skin.SetString(bg_style,0)" in builtins_called
    assert "Skin.SetString(menu.bg_theme,0)" in builtins_called


def test_set_progress_cache():
    counter = {"set_movies": 0}

    def read(payload):
        method = payload["method"]
        if method == "VideoLibrary.GetMovieSets":
            return {
                "sets": [
                    {"setid": 5, "title": "Set A", "art": {}, "plot": ""},
                    {"setid": 6, "title": "Single", "art": {}, "plot": ""},
                ]
            }
        if method == "VideoLibrary.GetMovies":
            counter["set_movies"] += 1
            return {
                "movies": [
                    {"setid": 5, "playcount": 1, "resume": {}, "runtime": 100, "rating": 8.0},
                    {
                        "setid": 5,
                        "playcount": 0,
                        "resume": {"position": 500, "total": 1000},
                        "runtime": 100,
                        "rating": 6.0,
                    },
                    {"setid": 6, "playcount": 0, "resume": {}, "runtime": 100, "rating": 7.0},
                ]
            }
        return {}

    access = FakeAccess("sets")
    items = video_library.get_set_items(read, {}, 10, access=access)
    assert len(items) == 1 and items[0]["setid"] == 5, items
    assert items[0]["total"] == 2
    assert items[0]["watched"] == 1
    assert abs(items[0]["partial_progress"] - 0.5) < 1e-6
    assert items[0]["rating"] == 7.0
    assert counter["set_movies"] == 1
    items = video_library.get_set_items(read, {}, 10, access=access)
    assert len(items) == 1 and counter["set_movies"] == 1

    access_jsonrpc = FakeAccess("sets-json")
    video_library.get_set_items(read, {}, 10, access=access_jsonrpc)
    video_library.get_set_items(read, {}, 10, access=access_jsonrpc)
    assert counter["set_movies"] == 2


def test_sqlite_concert_genre_filter():
    from lib import sqlite_library

    db_path = tmp_root / "videodb-concert.sqlite"
    conn = sqlite3.connect(db_path)
    conn.executescript("""
        CREATE TABLE version (idVersion INTEGER);
        INSERT INTO version VALUES (131);
        CREATE TABLE movie_view (
            idMovie INTEGER PRIMARY KEY,
            c00 TEXT,
            strPath TEXT DEFAULT '/videos/',
            strFileName TEXT DEFAULT 'movie.mkv',
            playCount INTEGER DEFAULT 0,
            lastPlayed TEXT DEFAULT '',
            dateAdded TEXT DEFAULT '2026-01-01 00:00:00',
            resumeTimeInSeconds INTEGER DEFAULT 0,
            totalTimeInSeconds INTEGER DEFAULT 0,
            rating REAL DEFAULT 0.0,
            premiered TEXT DEFAULT '2020-01-01',
            c11 INTEGER DEFAULT 0,
            isDefaultVersion INTEGER DEFAULT 1,
            idSet INTEGER DEFAULT NULL,
            strSet TEXT DEFAULT ''
        );
        CREATE TABLE genre (genre_id INTEGER PRIMARY KEY, name TEXT);
        CREATE TABLE genre_link (genre_id INTEGER, media_id INTEGER, media_type TEXT);
        CREATE TABLE art (
            art_id INTEGER PRIMARY KEY, media_id INTEGER, media_type TEXT,
            type TEXT, url TEXT
        );
        INSERT INTO movie_view (idMovie, c00) VALUES
            (1, 'Concert One'), (2, 'Mixed Genre'), (3, 'Drama Movie');
        INSERT INTO genre VALUES (1, '音乐'), (2, '剧情');
        INSERT INTO genre_link VALUES
            (1, 1, 'movie'), (1, 2, 'movie'), (2, 2, 'movie'), (2, 3, 'movie');
        """)
    conn.commit()
    conn.close()
    access = sqlite_library.SQLiteLibrary(db_path, 131)
    items = video_library.get_concert_items(access.read, {}, 50)
    assert [item["title"] for item in items] == ["Concert One"], items


def test_sqlite_like_escape_title_sort_and_invalid_filters():
    from lib import sqlite_library

    db_path = tmp_root / "videodb-r240.sqlite"
    conn = sqlite3.connect(db_path)
    conn.executescript("""
        CREATE TABLE version (idVersion INTEGER);
        INSERT INTO version VALUES (131);
        CREATE TABLE movie_view (
            idMovie INTEGER PRIMARY KEY,
            c00 TEXT,
            strPath TEXT DEFAULT '/videos/',
            strFileName TEXT DEFAULT 'movie.mkv',
            isDefaultVersion INTEGER DEFAULT 1
        );
        INSERT INTO movie_view (idMovie, c00) VALUES
            (4, '100% Pure'), (3, '100X Pure'), (2, 'under_score'), (1, 'underXscore');
        """)
    conn.commit()
    conn.close()
    access = sqlite_library.SQLiteLibrary(db_path, 131)

    def titles(value, operator="contains", sort=None):
        params = {
            "properties": ["title"],
            "filter": {"field": "title", "operator": operator, "value": value},
        }
        if sort:
            params["sort"] = sort
        result = access.read(
            {"jsonrpc": "2.0", "id": "movies", "method": "VideoLibrary.GetMovies", "params": params}
        )
        return [item["title"] for item in result["movies"]]

    assert titles("%") == ["100% Pure"], "percent must be a literal in LIKE filters"
    assert titles("_") == ["under_score"], "underscore must be a literal in LIKE filters"
    assert titles("100%") == ["100% Pure"]
    assert titles("under_") == ["under_score"]
    assert titles("' OR 1=1 --") == [], "SQL 注入字符必须按普通字面值处理"
    assert titles("", "doesnotcontain") == []
    assert titles("%", "doesnotcontain", {"method": "title", "order": "ascending"}) == [
        "100X Pure",
        "under_score",
        "underXscore",
    ]
    assert titles("100%", "startswith", {"method": "title", "order": "ascending"}) == ["100% Pure"]
    all_titles = access.read(
        {
            "jsonrpc": "2.0",
            "id": "movies",
            "method": "VideoLibrary.GetMovies",
            "params": {
                "properties": ["title"],
                "sort": {"method": "title", "order": "ascending"},
            },
        }
    )["movies"]
    assert [item["title"] for item in all_titles] == [
        "100% Pure",
        "100X Pure",
        "under_score",
        "underXscore",
    ], all_titles

    for rule in (
        {"field": "not_a_field", "operator": "is", "value": "x"},
        {"field": "title", "operator": "not_an_operator", "value": "x"},
        {"field": "year", "operator": "between", "value": ["bad", "2020"]},
        {"field": "year", "operator": "between", "value": ["2020"]},
    ):
        try:
            access.read(
                {
                    "jsonrpc": "2.0",
                    "id": "movies",
                    "method": "VideoLibrary.GetMovies",
                    "params": {"properties": ["title"], "filter": rule},
                }
            )
        except sqlite_library.SQLiteLibraryError:
            pass
        else:
            raise AssertionError(f"invalid filter must raise SQLiteLibraryError: {rule}")


def test_mixed_and_documentary_tvshow_playcount():
    seen = []

    def read(payload):
        if isinstance(payload, dict):
            return {"episodes": []}
        seen.extend(payload)
        results = []
        for req in payload:
            if req["id"] == "movies":
                results.append(
                    {
                        "jsonrpc": "2.0",
                        "id": "movies",
                        "result": {
                            "movies": [
                                {
                                    "movieid": 10,
                                    "title": "Movie",
                                    "year": 2020,
                                    "dateadded": "2024-01-01",
                                    "playcount": 2,
                                }
                            ]
                        },
                    }
                )
            else:
                results.append(
                    {
                        "jsonrpc": "2.0",
                        "id": "tvshows",
                        "result": {
                            "tvshows": [
                                {
                                    "tvshowid": 20,
                                    "title": "Show",
                                    "year": 2020,
                                    "dateadded": "2024-01-01",
                                    "episode": 10,
                                    "watchedepisodes": 10,
                                    "playcount": 9,
                                }
                            ]
                        },
                    }
                )
        return results

    mixed = video_library.get_mixed_items(read, {}, 10, access=FakeAccess("mixed"))
    assert mixed and mixed[0]["media_type"] == "tvshow", mixed
    assert mixed[0]["playcount"] == 9
    tv_requests = [r for r in seen if r["method"] == "VideoLibrary.GetTVShows"]
    assert tv_requests and "playcount" in tv_requests[0]["params"]["properties"]
    seen.clear()
    doc = video_library.get_documentary_items(read, {}, 10, access=FakeAccess("doc"))
    assert doc and doc[0]["media_type"] == "tvshow", doc
    tv_requests = [r for r in seen if r["method"] == "VideoLibrary.GetTVShows"]
    assert tv_requests and "playcount" in tv_requests[0]["params"]["properties"]


try:
    test_rating_ranges()
    test_mixed_and_documentary_progress_cache()
    test_sqlite_mtime_invalidates_cache()
    test_sqlite_wal_invalidates_cache()
    test_set_progress_cache()
    test_bluray_home_background()
    test_sqlite_concert_genre_filter()
    test_sqlite_like_escape_title_sort_and_invalid_filters()
    test_mixed_and_documentary_tvshow_playcount()
    print(
        "PASS R199/R202/R240 library tests: rating ranges, progress, cache/WAL, background, "
        "SQLite genre, LIKE escape/title sort/invalid filters, TV playcount"
    )
finally:
    shutil.rmtree(tmp_root, ignore_errors=True)
