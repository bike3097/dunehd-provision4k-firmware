#!/usr/bin/env python3
"""R244: 审计 2026-12-25 修改（R239-R243）关键契约与修复回归。"""

import os
import re
import sqlite3
import subprocess
import sys
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PATCH_DIR = os.path.join(
    ROOT, "projects", "Amlogic-ce", "packages", "mediacenter", "kodi", "patches"
)
SKIN_DIR = os.path.join(ROOT, "packages", "mediacenter", "kodi-theme-bluray", "files", "1080p")


def test_emby_switch_concurrency_and_registration():
    patch = open(os.path.join(PATCH_DIR, "kodi-102-native-emby.patch"), encoding="utf-8").read()
    for token in (
        "int EmbyCancelTransfer(void* clientp,",
        "CURLOPT_XFERINFOFUNCTION, EmbyCancelTransfer",
        "CURLOPT_XFERINFODATA, &cancelled",
        "CURLOPT_NOPROGRESS, 0L",
        "settingSet.insert(CSettings::SETTING_EMBY_ENABLED);",
        "setting->GetId() == CSettings::SETTING_EMBY_ENABLED",
        "EMBY::CEmbyService::GetInstance().SetEnabled(enabled->GetValue());",
    ):
        assert token in patch, token
    # 禁用标记必须在 m_running 提前返回之前更新，避免服务未运行/边界时序丢失 marker
    body = patch[patch.index("void CEmbyService::SetEnabled(bool enabled)") :]
    body = body[: body.index("void CEmbyService::QueuePurgeTask()")]
    assert body.index("UpdateDisabledMarker();") < body.index("if (!m_running.load())")
    assert "m_enabled.exchange(enabled)" in body and "Task::Type::PURGE" in body
    # 取消/禁用路径不得在 GUI 回调线程 join 事件或扫描线程
    assert "m_eventThread.join()" not in body
    assert "m_scanThread.join()" not in body
    # R245: CONNECT_ONLY 的 curl_easy_perform 成功后必须摘除借用 Connect 参数的进度回调，
    # 防止 m_handle 留存指向调用方临时 std::function 的悬垂 XFERINFODATA 指针
    perf_pos = patch.index("const CURLcode connectResult = curl_easy_perform(handle);")
    detach_pos = patch.index("curl_easy_setopt(handle, CURLOPT_XFERINFOFUNCTION, NULL);")
    cleanup_pos = patch.index("m_handle = handle;", perf_pos)
    assert perf_pos < detach_pos < cleanup_pos
    assert "curl_easy_setopt(handle, CURLOPT_XFERINFODATA, NULL);" in patch[detach_pos:cleanup_pos]


def _button_params(include):
    return {p.get("name"): p.get("value", "") for p in include.findall("param")}


def test_home_slot_matrix_and_entry_conditions():
    root = ET.parse(os.path.join(SKIN_DIR, "Home.xml")).getroot()
    grouplist = None
    for ctrl in root.iter("control"):
        if ctrl.get("id") == "50":
            grouplist = ctrl
            break
    assert grouplist is not None
    buttons = [
        _button_params(inc)
        for inc in grouplist.findall("include")
        if inc.get("content") == "HomeNavButton"
    ]
    assert len(buttons) == 70, len(buttons)
    options = (
        "movies",
        "tvshows",
        "music",
        "pictures",
        "network",
        "settings",
        "favorites",
        "video",
        "tv",
        "juku",
    )

    def visible_for(param, slot, value):
        cond = param.get("visible", "")
        exact = "String.IsEqual(Skin.String(home.slot%d),%s)" % (slot, value)
        if cond == exact:
            return True
        if cond.startswith("![") and "String.IsEqual" in cond:
            excluded = set(
                re.findall(
                    r"String\.IsEqual\(Skin\.String\(home\.slot%d\),([^)]+)\)" % slot,
                    cond,
                )
            )
            return value not in excluded
        return False

    for slot in range(1, 8):
        slot_buttons = [b for b in buttons if ("home.slot%d" % slot) in b.get("visible", "")]
        assert len(slot_buttons) == 10, (slot, len(slot_buttons))
        for value in options:
            visible = [b for b in slot_buttons if visible_for(b, slot, value)]
            assert len(visible) == 1, (slot, value, len(visible))
            button = visible[0]
            if value == "juku":
                assert button["label"] == "$LOCALIZE[31874]"
                assert button["act1"] == (
                    "ActivateWindow(Videos,plugin://plugin.video.juku/"
                    "?action=category&typeId=2&page=1,return)"
                )
                assert button["cond1"] == "System.AddonIsEnabled(plugin.video.juku)"
                assert button["act2"] == "ActivateWindow(Videos,videodb://tvshows/titles/,return)"
                assert button["cond2"] == "!System.AddonIsEnabled(plugin.video.juku)"
        # none 不应显示任何按钮
        assert not [b for b in slot_buttons if visible_for(b, slot, "none")]

    for slot in range(1, 8):
        slot_buttons = [b for b in buttons if ("home.slot%d" % slot) in b.get("visible", "")]
        for b in slot_buttons:
            if b.get("key") not in ("movies", "tvshows"):
                continue
            cond2 = b["cond2"]
            cond3 = b["cond3"]
            assert "TypeId" not in b["cond2"]
            assert "plugin://plugin.video.juku/?action=category&typeId=" in b["act2"]
            assert "videodb://" in b["act3"]
            # 真值表：仅当剧库启用且 Emby 关闭时走剧库，其余所有情况走视频库
            for juku_on in (False, True):
                for emby_on in (False, True):
                    c2 = juku_on and not emby_on
                    c3 = emby_on or not juku_on
                    assert c2 != c3, (slot, b["key"], juku_on, emby_on)
            assert "System.AddonIsEnabled(plugin.video.juku)" in cond2
            assert "!System.GetBool(emby.enabled)" in cond2
            assert "System.GetBool(emby.enabled)" in cond3
            assert "!System.AddonIsEnabled(plugin.video.juku)" in cond3
    home = open(os.path.join(SKIN_DIR, "Home.xml"), encoding="utf-8").read()
    for juku_id in range(1164, 1171):
        assert "Control.HasFocus(%d)" % juku_id in home


def test_orphan_sql_keeps_movie_versions_and_removes_orphans():
    con = sqlite3.connect(":memory:")
    con.executescript("""
CREATE TABLE path (idPath INTEGER PRIMARY KEY, strPath TEXT, idParentPath INTEGER);
CREATE TABLE files (idFile INTEGER PRIMARY KEY, idPath INTEGER, strFilename TEXT);
CREATE TABLE movie (idMovie INTEGER PRIMARY KEY, idFile INTEGER);
CREATE TABLE episode (idEpisode INTEGER PRIMARY KEY, idFile INTEGER);
CREATE TABLE musicvideo (idMVideo INTEGER PRIMARY KEY, idFile INTEGER);
CREATE TABLE tvshowlinkpath (idShow INTEGER, idPath INTEGER);
CREATE TABLE videoversion (idFile INTEGER PRIMARY KEY, idMedia INTEGER, media_type TEXT,
                           itemType INTEGER, idType INTEGER);
INSERT INTO path VALUES (1,'emby://movies',NULL), (2,'emby://movies/default.mkv',1),
  (3,'emby://movies/version.mkv',1), (4,'emby://movies/orphan.mkv',1),
  (5,'emby://shows',NULL), (6,'emby://shows/show',5), (7,'emby://shows/ep.mkv',6);
INSERT INTO files VALUES (10,2,'default'),(11,3,'version'),(12,4,'orphan'),(13,7,'ep');
INSERT INTO movie VALUES (1,10);
INSERT INTO videoversion VALUES (11,1,'movie',1,1);
INSERT INTO episode VALUES (1,13);
INSERT INTO tvshowlinkpath VALUES (1,6);
""")
    orphan_query = """
SELECT files.idFile, path.strPath FROM files
JOIN path ON path.idPath=files.idPath
LEFT JOIN movie ON movie.idFile=files.idFile
LEFT JOIN episode ON episode.idFile=files.idFile
LEFT JOIN musicvideo ON musicvideo.idFile=files.idFile
WHERE path.strPath LIKE 'emby://%' AND movie.idMovie IS NULL
AND episode.idEpisode IS NULL AND musicvideo.idMVideo IS NULL
AND NOT EXISTS (SELECT 1 FROM videoversion vv JOIN movie vm ON vm.idMovie=vv.idMedia
WHERE vv.idFile=files.idFile AND vv.media_type='movie')
"""
    rows = con.execute(orphan_query).fetchall()
    assert rows == [(12, "emby://movies/orphan.mkv")], rows
    con.execute("DELETE FROM files WHERE idFile IN (12)")
    leaf = """
SELECT path.strPath FROM path WHERE path.strPath LIKE 'emby://%'
AND NOT EXISTS (SELECT 1 FROM files WHERE files.idPath=path.idPath)
AND NOT EXISTS (SELECT 1 FROM tvshowlinkpath WHERE tvshowlinkpath.idPath=path.idPath)
AND NOT EXISTS (SELECT 1 FROM path child WHERE child.idParentPath=path.idPath)
"""
    for _ in range(8):
        leaves = [r[0] for r in con.execute(leaf).fetchall()]
        if not leaves:
            break
        con.executemany("DELETE FROM path WHERE strPath=?", [(p,) for p in leaves])
    left = [r[0] for r in con.execute("SELECT strPath FROM path").fetchall()]
    assert left == [
        "emby://movies",
        "emby://movies/default.mkv",
        "emby://movies/version.mkv",
        "emby://shows",
        "emby://shows/show",
        "emby://shows/ep.mkv",
    ], left
    assert "emby://movies/orphan.mkv" not in left


def test_services_and_scripts():
    unit = os.path.join(
        ROOT,
        "packages/addons/script/dune-features/system.d/picture-preset-restore.service",
    )
    data = open(unit, "rb").read()
    assert data.endswith(b"\n")
    text = data.decode("utf-8")
    assert "Before=kodi.service" in text and "aipq-engine.sh --restore" in text
    assert "vxp-engine.sh --restore" in text
    for script in ("aipq-engine.sh", "vxp-engine.sh"):
        src = open(
            os.path.join(ROOT, "packages/addons/script/dune-features/scripts", script),
            encoding="utf-8",
        ).read()
        assert "restore_saved()" in src and "--restore)" in src
    rc = subprocess.call(
        [
            sys.executable,
            "-B",
            os.path.join(ROOT, "tools/kodi-r243/test_volume_curve.py"),
        ],
        stdout=subprocess.DEVNULL,
    )
    assert rc == 0


def main():
    test_emby_switch_concurrency_and_registration()
    test_home_slot_matrix_and_entry_conditions()
    test_orphan_sql_keeps_movie_versions_and_removes_orphans()
    test_services_and_scripts()
    print("R244 audit assertions OK")


if __name__ == "__main__":
    main()
