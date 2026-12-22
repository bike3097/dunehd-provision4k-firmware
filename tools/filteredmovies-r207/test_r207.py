# mypy: disable-error-code="attr-defined"
# pylint: disable=import-error, wrong-import-position
"""P1-4 FilteredMovies 行为单测：时长/A-Z/关键词筛选 + 方案与最近搜索持久化。"""

import json
import pathlib
import sys

# pylint: disable=protected-access
import types

root = pathlib.Path(sys.argv[1]).resolve()
sys.path.insert(0, str(root))

home_props: dict[str, str] = {}
skin_strings: dict[str, str] = {}
state = {"skin": "skin.bluray", "ui_theme": "1"}


class FakeWindow:
    def __init__(self, *_args, **_kwargs):
        self._props = home_props

    def getProperty(self, key):
        return self._props.get(key, "")

    def setProperty(self, key, val):
        self._props[key] = val

    def clearProperty(self, key):
        self._props.pop(key, None)


xbmc = types.ModuleType("xbmc")
xbmc.LOGINFO = 1
xbmc.LOGWARNING = 2
xbmc.LOGERROR = 3
xbmc.log = lambda *_a, **_k: None
xbmc.sleep = lambda _ms: None
xbmc.getSkinDir = lambda: state["skin"]


def _getInfoLabel(label):
    if label == "Skin.String(ui.theme)":
        return state["ui_theme"]
    if label.startswith("Skin.String(") and label.endswith(")"):
        return skin_strings.get(label[len("Skin.String(") : -1], "")
    return ""


xbmc.getInfoLabel = _getInfoLabel


def _exec(builtin):
    if builtin.startswith("Skin.SetString(") and builtin.endswith(")"):
        body = builtin[len("Skin.SetString(") : -1]
        key, val = body.split(",", 1)
        skin_strings[key.strip()] = val.strip()


xbmc.executebuiltin = _exec

xbmcgui = types.ModuleType("xbmcgui")


class WindowXML:
    def __init__(self, *_args, **_kwargs):
        self.closed = False

    def close(self):
        self.closed = True


xbmcgui.WindowXML = WindowXML
xbmcgui.WindowXMLDialog = WindowXML
xbmcgui.Window = lambda _wid: FakeWindow()
xbmcgui.ListItem = lambda label="": types.SimpleNamespace(label=label)


LOCALIZED = {
    32052: "A-Z 快速定位",
    32053: "全部",
    32054: "搜索标题关键词",
    32055: "输入标题关键词",
    32056: "输入新搜索词…",
    32057: "清除关键词筛选",
    32058: "最近: %s",
    32059: "筛选方案",
    32060: "保存当前筛选为方案…",
    32061: "方案名称",
    32062: "删除方案…",
    32063: "删除筛选方案",
    32064: "未命名方案",
}


class FakeDialog:
    select_queue: list[int] = []
    input_queue: list[str | None] = []

    def select(self, _heading, items, **_kwargs):
        assert items
        return self.select_queue.pop(0)

    def input(self, _heading, default=""):
        val = self.input_queue.pop(0)
        return default if val is None else val


xbmcgui.Dialog = FakeDialog
xbmcvfs = types.ModuleType("xbmcvfs")
xbmcvfs.translatePath = lambda p: "/tmp/" + p
xbmcaddon = types.ModuleType("xbmcaddon")


class Addon:
    def __init__(self, *_args, **_kwargs):
        pass

    def getSetting(self, _key):
        return ""

    def getAddonInfo(self, _key):
        return str(root)

    def getLocalizedString(self, code):
        return LOCALIZED.get(code, str(code))


xbmcaddon.Addon = Addon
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

from lib import sqlite_library, video_library  # noqa: E402
from lib.window_handler import FilterWindow  # noqa: E402


def test_filter_rules():
    built = video_library.build_filter({"filter.duration": "30分钟以内"}, media_type="movie")
    assert built == {"and": [{"field": "runtime", "operator": "lessthan", "value": "30"}]}, built
    built = video_library.build_filter({"filter.duration": "120分钟以上"}, media_type="movie")
    assert built["and"][0] == {"field": "runtime", "operator": "greaterthan", "value": "120"}
    assert video_library.build_filter({"filter.duration": "30-60分钟"}, media_type="tvshow") is None
    built = video_library.build_filter(
        {"filter.az": "s", "filter.keyword": " 星际 "}, media_type="movie"
    )
    assert built == {
        "and": [
            {"field": "title", "operator": "startswith", "value": "S"},
            {"field": "title", "operator": "contains", "value": "星际"},
        ]
    }, built
    sql, args = sqlite_library._filter_sql(
        {"field": "runtime", "operator": "between", "value": ["30", "60"]}, "movie"
    )
    assert "BETWEEN" in sql and args == [30.0, 60.0], (sql, args)
    sql, args = sqlite_library._filter_sql(
        {"field": "runtime", "operator": "greaterthan", "value": "120"}, "movie"
    )
    assert ">" in sql and args == [120.0], (sql, args)


def test_filter_window_presets_and_search():
    w = FilterWindow("Custom_5111_MovieFilter.xml", str(root), "Default", "1080i")
    w.onInit()
    assert w.filter_state["filter.az"] == {"id": 7001, "value": ""}
    assert w.filter_state["filter.keyword"] == {"id": 7003, "value": ""}
    assert home_props["MFG.AZLabel"] == "A-Z"
    assert home_props["MFG.SearchLabel"] == "搜索"
    assert w.filter_state["filter.duration"] == {"id": 8001, "value": ""}

    # 时长筛选 + A-Z 弹窗
    w.onClick(8002)
    assert w.filter_state["filter.duration"]["value"] == "30分钟以内"
    FakeDialog.select_queue = [1]  # A
    w.onClick(7001)
    assert w.filter_state["filter.az"]["value"] == "A"
    assert home_props["MFG.AZLabel"] == "A-Z: A"
    assert home_props["MFG.ResetColor"] == home_props["MFG.AccentColor"]

    # 搜索最近记录：首次输入、再次点选最近
    skin_strings.pop("MFG.RecentSearch", None)
    FakeDialog.select_queue = [0]
    FakeDialog.input_queue = ["星际"]
    w.onClick(7003)
    assert w.filter_state["filter.keyword"]["value"] == "星际"
    recent_blob = skin_strings["MFG.RecentSearch"]
    import base64

    recent = json.loads(base64.b64decode(recent_blob).decode("utf-8"))
    assert recent == ["星际"], recent
    FakeDialog.select_queue = [0]
    w.onClick(7003)
    assert w.filter_state["filter.keyword"]["value"] == "星际"

    # 保存方案，再改变筛选并应用方案恢复
    FakeDialog.select_queue = [0]
    FakeDialog.input_queue = ["我的片单"]
    w.onClick(7002)
    preset_blob = skin_strings["MFG.Presets"]
    presets = json.loads(base64.b64decode(preset_blob).decode("utf-8"))
    assert presets[0]["name"] == "我的片单"
    w.onClick(1012)  # 排序切到影片评分
    w.onClick(2005)  # 类型切到科幻
    assert w.filter_state["filter.genre"]["value"] == "科幻"
    FakeDialog.select_queue = [1]
    w.onClick(7002)
    assert w.filter_state["filter.duration"]["value"] == "30分钟以内"
    assert w.filter_state["filter.az"]["value"] == "A"
    assert w.filter_state["filter.keyword"]["value"] == "星际"
    assert w.filter_state["filter.sort"]["value"] == "最新上线"
    assert w.filter_state["filter.genre"]["value"] == ""
    # 删除方案
    FakeDialog.select_queue = [2, 0]
    w.onClick(7002)
    presets = json.loads(base64.b64decode(skin_strings["MFG.Presets"]).decode("utf-8"))
    assert presets == []

    # 重置全部筛选
    w.onClick(6999)
    assert w.filter_state["filter.duration"]["id"] == 8001
    assert w.filter_state["filter.az"]["value"] == ""
    assert w.filter_state["filter.keyword"]["value"] == ""
    assert home_props["MFG.AZLabel"] == "A-Z"
    assert home_props["MFG.SearchLabel"] == "搜索"
    w.cleanup()


def main():
    test_filter_rules()
    test_filter_window_presets_and_search()
    print("PASS R207 FilteredMovies P1-4 tests: duration/A-Z/keyword, presets, recent search")


if __name__ == "__main__":
    main()
