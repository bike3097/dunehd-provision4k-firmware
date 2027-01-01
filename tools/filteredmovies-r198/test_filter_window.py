# mypy: disable-error-code="attr-defined"
# pylint: disable=import-error, wrong-import-position
import base64
import json
import pathlib
import sys
import types

root = pathlib.Path(sys.argv[1]).resolve()
sys.path.insert(0, str(root))

home_props: dict[str, str] = {}
skin_strings: dict[str, str] = {}
state: dict[str, str] = {"skin": "skin.bluray", "ui_theme": "1"}


class FakeWindow:
    def __init__(self, *_args, **_kwargs):
        self._props = home_props
        self.closed = False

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


def _log(_msg, _level=1):
    pass


xbmc.log = _log
xbmc.sleep = lambda _ms: None
xbmc.getSkinDir = lambda: state["skin"]


def _getInfoLabel(label):
    if label == "Skin.String(ui.theme)":
        return state["ui_theme"]
    if label.startswith("Skin.String(") and label.endswith(")"):
        key = label[len("Skin.String(") : -1]
        return skin_strings.get(key, "")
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


class ListItem:
    def __init__(self, label=""):
        self.label = label
        self.props = {}

    def setProperty(self, k, v):
        self.props[k] = v


xbmcgui.ListItem = ListItem


class Action:
    def __init__(self, aid, code=0):
        self._id = aid
        self._code = code

    def getId(self):
        return self._id

    def getButtonCode(self):
        return self._code


xbmcgui.Action = Action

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

from lib.window_handler import FilterWindow  # noqa: E402  pylint: disable=import-error

w = FilterWindow("Custom_5111_MovieFilter.xml", str(root), "Default", "1080i")
w.onInit()
st = w.filter_state
assert st["filter.sort"] == {"id": 1011, "value": "最新上线"}
assert st["filter.mediatype"] == {"id": 6001, "value": ""}
assert st["filter.rating"] == [{"id": 5001, "value": ""}]
assert home_props["MFG.AccentColor"] == "FF7FB4E0"
assert home_props["MFG.FocusBgColor"] == "FF2E5C88"
assert home_props["MFG.FilterColor.1011"] == "FF7FB4E0"
assert home_props["MFG.ResetColor"] == "FFD6DEE8"
assert home_props["MFG.FilterColor.1013"] == "FFFFFFFF"
assert home_props["MFG.ShowMediaIcons"] == "true"
assert home_props["MFG.ResetColor"] == "FFD6DEE8"

# genre single select
w.onClick(2005)
assert w.filter_state["filter.genre"]["id"] == 2005
assert home_props["MFG.FilterColor.2005"] == "FF7FB4E0"
assert home_props["MFG.FilterColor.2001"] == "FFFFFFFF"
assert home_props["MFG.ResetColor"] == "FF7FB4E0"
# media type hides icon for single type
w.onClick(6002)
assert home_props["MFG.ShowMediaIcons"] == "false"
assert home_props["MFG.FilterColor.6002"] == "FF7FB4E0"
w.onClick(6001)
assert home_props["MFG.ShowMediaIcons"] == "true"
# rating multi select and auto-remove 默认
w.onClick(5004)
assert [x["id"] for x in w.filter_state["filter.rating"]] == [5004]
w.onClick(5005)
assert [x["id"] for x in w.filter_state["filter.rating"]] == [5004, 5005]
assert home_props["MFG.FilterColor.5004"] == "FF7FB4E0"
assert home_props["MFG.FilterColor.5001"] == "FFFFFFFF"
w.onClick(5004)
assert [x["id"] for x in w.filter_state["filter.rating"]] == [5005]
w.onClick(5001)
assert w.filter_state["filter.rating"] == [{"id": 5001, "value": ""}]
# click selected non-rating is no-op
w.onClick(2005)
assert w.filter_state["filter.genre"]["id"] == 2005
# state persisted to skin string
blob = skin_strings["MFG.State"]
saved = json.loads(base64.b64decode(blob).decode())
assert saved["filter.genre"]["id"] == 2005 and saved["filter.mediatype"]["id"] == 6001
# reset resets all
old_reload = home_props.get("MFG.ReloadID")
w.onClick(6999)
assert w.filter_state == w._default_state()  # pylint: disable=protected-access
assert home_props["MFG.FilterColor.2005"] == "FFFFFFFF"
assert home_props["MFG.FilterColor.2001"] == "FF7FB4E0"
assert home_props["MFG.FilterColor.1011"] == "FF7FB4E0"
assert home_props["MFG.ReloadID"] != old_reload
# gold theme dynamic update
state["ui_theme"] = "0"
w.onInit()
assert home_props["MFG.AccentColor"] == "FFF0D696"
assert home_props["MFG.FocusBgColor"] == "FF7A6537"
w.onClick(1012)
assert home_props["MFG.FilterColor.1012"] == "FFF0D696"
# malformed saved state sanitized
skin_strings["MFG.State"] = base64.b64encode(
    json.dumps(
        {
            "filter.rating": [{"id": 9999, "value": "bogus"}],
            "filter.genre": "bad",
            "filter.year": {"id": 4005, "value": "2000年代"},
            "filter.region": {"id": 1011, "value": "wrong-group"},
        }
    ).encode()
).decode()
w.onInit()
assert w.filter_state["filter.rating"] == [{"id": 5001, "value": ""}]
assert w.filter_state["filter.year"] == {"id": 4005, "value": "2000年代"}
assert w.filter_state["filter.region"] == {"id": 3001, "value": ""}
# ESC close, unrelated action ignored
w.onAction(Action(3, 0))
assert not w.closed
w.onAction(Action(10, 0))
assert w.closed
# cleanup clears media icons
w.cleanup()
assert "MFG.ShowMediaIcons" not in home_props
assert "MFG.ResetColor" not in home_props and "MFG.ResultCount" not in home_props
print("PASS R198 FilterWindow mock tests: defaults/click/rating/reset/theme/sanitize/close")
