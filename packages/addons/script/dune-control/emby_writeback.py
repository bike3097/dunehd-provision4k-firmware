"""[R207] Emby 双向同步回写（P1-2）：Kodi 已播/续播进度/收藏 → Emby。

运行方式：
  - dune-control 设置页「立即同步」直接 import 调用 `sync_once()`；
  - dune-emby-writeback.timer 每 2 分钟调用本文件 `--sync`；
  - 纯标准库，可离线单测（注入 fake api / 临时 SQLite 与 favourites.xml）。

设计要点：
  - 基线 `baseline` 记录上次同步后的 Kodi 状态；只有本地相对基线发生变化才回写，
    本地变化优先（冲突时覆盖远端）；远端变化仍由现有 Emby→Kodi 同步负责落回本地；
    首次遇到条目仅以当前 Kodi 状态建立基线（不覆盖远端），避免旧本地状态误覆盖远端。
  - 失败动作进入 `pending` 离线队列，指数退避（30s → 1800s 封顶），重启/断网后继续重试；
  - 进程锁避免定时器与手动同步并发；状态目录 0700、文件 0600，不保存/不打印 token；
  - Emby 接口：PlayedItems POST/DELETE、FavoriteItems POST/DELETE、
    Items/{id}/UserData POST {"PlaybackPositionTicks": ...}（1 秒 = 10,000,000 ticks）。
"""

import contextlib
import fcntl
import json
import os
import re
import socket
import sqlite3
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

DEFAULT_STATE_DIR = "/storage/.config/dune-settings"
STATE_FILE = "emby_writeback.json"
DISABLED_MARKER_FILE = "emby_disabled"
TICKS_PER_SECOND = 10_000_000
POSITION_TOLERANCE_SECONDS = 5
MAX_BASELINE = 5000
BACKOFF_STEPS = (30, 60, 120, 240, 480, 960, 1800)
EMBY_PLAY_RE = re.compile(r"emby://(?:play|series)/([^/?#'\"\s,)]+)", re.IGNORECASE)
VIDEODB_SHOW_RE = re.compile(r"videodb://tvshows/titles/(\d+)", re.IGNORECASE)
VIDEODB_MOVIE_RE = re.compile(r"videodb://movies/titles/(\d+)", re.IGNORECASE)
VIDEODB_EPISODE_RE = re.compile(r"videodb://episodes/[^/\s]*/(\d+)", re.IGNORECASE)
STATE_VERSION = 1


class EmbyHttpError(Exception):
    """Emby HTTP 请求失败；status=0 表示网络/超时错误。"""

    def __init__(self, status, message="", retryable=None):
        self.status = int(status or 0)
        self.retryable = self.retryable_default() if retryable is None else bool(retryable)
        self.message = str(message or "")
        super().__init__(self.message or f"HTTP {self.status}")

    def retryable_default(self):
        return self.status in (0, 408, 425, 429) or self.status >= 500


class KodiLibraryReadError(Exception):
    """Kodi 视频库存在但只读访问失败；调用方必须保留基线，不能按空库处理。"""


def default_settings_dir():
    if os.environ.get("DUNE_SETTINGS_DIR"):
        return os.environ["DUNE_SETTINGS_DIR"]
    root = os.environ.get("DUNE_STORAGE_ROOT") or "/storage"
    return os.path.join(root, ".config", "dune-settings")


def default_state_path():
    return os.environ.get("DUNE_EMBY_STATE_FILE") or os.path.join(
        default_settings_dir(), STATE_FILE
    )


def default_session_path():
    if os.environ.get("DUNE_EMBY_SESSION_FILE"):
        return os.environ["DUNE_EMBY_SESSION_FILE"]
    root = os.environ.get("DUNE_STORAGE_ROOT") or "/storage"
    return os.path.join(root, ".kodi", "userdata", "emby_session.json")


def default_disabled_marker_path():
    if os.environ.get("DUNE_EMBY_DISABLED_MARKER"):
        return os.environ["DUNE_EMBY_DISABLED_MARKER"]
    root = os.environ.get("DUNE_STORAGE_ROOT") or "/storage"
    return os.path.join(root, ".kodi", "userdata", DISABLED_MARKER_FILE)


def is_emby_enabled(marker_path=None):
    """Emby 总开关由原生 C++ 服务写 profile/emby_disabled 标记镜像；标记存在即禁用。"""
    override = os.environ.get("DUNE_EMBY_ENABLED")
    if override is not None:
        return str(override).strip().lower() not in ("0", "false", "no", "off", "disabled")
    return not os.path.exists(marker_path or default_disabled_marker_path())


def default_favourites_path():
    if os.environ.get("DUNE_FAVOURITES_XML"):
        return os.environ["DUNE_FAVOURITES_XML"]
    root = os.environ.get("DUNE_STORAGE_ROOT") or "/storage"
    return os.path.join(root, ".kodi", "userdata", "favourites.xml")


def find_videos_db(root=None):
    if os.environ.get("DUNE_KODI_DB"):
        return os.environ["DUNE_KODI_DB"]
    storage = root or os.environ.get("DUNE_STORAGE_ROOT") or "/storage"
    directory = os.path.join(storage, ".kodi", "userdata", "Database")
    try:
        names = os.listdir(directory)
    except OSError:
        return ""
    best = ("", -1)
    for name in names:
        match = re.match(r"^MyVideos(\d+)\.db$", name)
        if match and os.path.isfile(os.path.join(directory, name)):
            version = int(match.group(1))
            if version > best[1]:
                best = (os.path.join(directory, name), version)
    return best[0]


def default_lock_path():
    return os.environ.get("DUNE_EMBY_LOCK_PATH") or "/tmp/dune-emby-writeback.lock"


def load_session(path=None):
    path = path or default_session_path()
    try:
        with open(path, encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        return None
    if not isinstance(data, dict):
        return None
    required = ("serverUrl", "userId", "accessToken")
    if any(not str(data.get(key) or "").strip() for key in required):
        return None
    server = str(data.get("serverUrl") or "").strip().rstrip("/")
    if not re.match(r"^https?://[^\s/]+", server, re.IGNORECASE):
        return None
    return {
        "serverUrl": server,
        "userId": str(data.get("userId") or "").strip(),
        "accessToken": str(data.get("accessToken") or "").strip(),
        "deviceId": str(data.get("deviceId") or "").strip(),
        "serverName": str(data.get("serverName") or "").strip(),
        "username": str(data.get("username") or "").strip(),
    }


def empty_state():
    return {
        "version": STATE_VERSION,
        "baseline": {},
        "pending": {},
        "last_run": 0,
        "last_success": 0,
        "last_result": "",
        "last_error": "",
        "last_pushed": 0,
        "last_changes": 0,
        "pending_count": 0,
    }


def sanitize_state(data):
    state = empty_state()
    if not isinstance(data, dict):
        return state
    if isinstance(data.get("baseline"), dict):
        for key, value in data["baseline"].items():
            if isinstance(key, str) and isinstance(value, dict):
                state["baseline"][key] = value
    if isinstance(data.get("pending"), dict):
        for key, value in data["pending"].items():
            if isinstance(key, str) and isinstance(value, dict) and value.get("id"):
                state["pending"][key] = value
    for field in ("last_run", "last_success", "last_pushed", "last_changes", "pending_count"):
        try:
            state[field] = int(data.get(field) or 0)
        except (TypeError, ValueError):
            state[field] = 0
    for field in ("last_result", "last_error"):
        state[field] = str(data.get(field) or "")
    state["pending_count"] = len(state["pending"])
    return state


def load_state(path=None):
    path = path or default_state_path()
    try:
        with open(path, encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        data = None
    return sanitize_state(data)


def save_state(state, path=None):
    path = path or default_state_path()
    directory = os.path.dirname(path) or "."
    try:
        os.makedirs(directory, mode=0o700, exist_ok=True)
    except OSError:
        pass
    payload = sanitize_state(state)
    baseline = payload["baseline"]
    if len(baseline) > MAX_BASELINE:
        active = {action.get("id") for action in payload["pending"].values()}
        keep = list(active)
        others = [key for key in baseline if key not in active]
        keep.extend(others[-(MAX_BASELINE - len(keep)) :])
        payload["baseline"] = {key: baseline[key] for key in keep if key in baseline}
    fd, tmp = tempfile.mkstemp(prefix=".emby-wb-", suffix=".tmp", dir=directory)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(payload, handle, ensure_ascii=False, indent=2, sort_keys=True)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(tmp, path)
    except OSError:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise
    return payload


def parse_emby_id(path):
    """解析 emby://play/<id>[.iso] 或 emby://series/<id>/ → Emby item id。"""
    text = str(path or "").strip()
    if not text.lower().startswith("emby://"):
        return ""
    match = EMBY_PLAY_RE.search(text)
    if not match:
        return ""
    ident = match.group(1).strip()
    for suffix in (".iso", ".strm"):
        if ident.lower().endswith(suffix):
            ident = ident[: -len(suffix)]
    return ident if re.match(r"^[A-Za-z0-9_-]{1,64}$", ident) else ""


def decode_favourite_path(raw):
    text = str(raw or "")
    for _ in range(2):
        decoded = urllib.parse.unquote(text)
        if decoded == text:
            break
        text = decoded
    return text


def resolve_favourite_target(raw, maps):
    """把 favourites.xml 的 path（favourites://... 编码串）解析成 Emby item id。"""
    text = decode_favourite_path(raw)
    match = EMBY_PLAY_RE.search(text)
    if match:
        return parse_emby_id(match.group(0))
    match = VIDEODB_SHOW_RE.search(text)
    if match:
        return str((maps.get("shows") or {}).get(int(match.group(1))) or "")
    match = VIDEODB_MOVIE_RE.search(text)
    if match:
        return str((maps.get("movies") or {}).get(int(match.group(1))) or "")
    match = VIDEODB_EPISODE_RE.search(text)
    if match:
        return str((maps.get("episodes") or {}).get(int(match.group(1))) or "")
    return ""


def _table_columns(conn, name):
    try:
        rows = conn.execute(f"PRAGMA table_info({name})").fetchall()
    except sqlite3.Error as exc:
        raise KodiLibraryReadError(f"PRAGMA table_info({name}) failed: {exc}") from exc
    return {str(row[1]) for row in rows}


def read_kodi_library(db_path):
    """只读扫描 Kodi 视频库，返回 (media_by_emby_id, favourites_id_maps)。

    库文件不存在时返回空结果；已存在的库打不开或查询失败时抛 KodiLibraryReadError，
    避免上层把暂时读不到的库误当成“空库”而清掉 Emby 收藏/进度基线。
    """
    media = {}
    maps = {"shows": {}, "movies": {}, "episodes": {}, "musicvideos": {}}
    if not db_path or not os.path.isfile(db_path):
        return media, maps
    try:
        conn = sqlite3.connect(f"file:{urllib.parse.quote(db_path)}?mode=ro", uri=True, timeout=2.0)
    except sqlite3.Error as exc:
        raise KodiLibraryReadError(f"open failed: {exc}") from exc
    try:
        views = [
            ("movie_view", "idMovie", "movies"),
            ("episode_view", "idEpisode", "episodes"),
            ("musicvideo_view", "idMVideo", "musicvideos"),
        ]
        for view, id_col, map_key in views:
            cols = _table_columns(conn, view)
            if id_col not in cols or "strFileName" not in cols:
                continue
            path_expr = "strPath" if "strPath" in cols else "''"
            play_expr = "playCount" if "playCount" in cols else "0"
            resume_expr = "resumeTimeInSeconds" if "resumeTimeInSeconds" in cols else "0"
            total_expr = "totalTimeInSeconds" if "totalTimeInSeconds" in cols else "0"
            query = (
                f"SELECT {id_col}, strFileName, {path_expr}, {play_expr}, {resume_expr}, {total_expr} "
                f"FROM {view}"
            )
            try:
                rows = conn.execute(query).fetchall()
            except sqlite3.Error as exc:
                raise KodiLibraryReadError(f"query {view} failed: {exc}") from exc
            for row in rows:
                file_name = str(row[1] or "").strip()
                dir_path = str(row[2] or "").strip()
                raw_path = file_name
                if dir_path.lower().startswith("emby://") and not file_name.lower().startswith(
                    "emby://"
                ):
                    raw_path = dir_path.rstrip("/") + "/" + file_name.lstrip("/")
                emby_id = parse_emby_id(raw_path)
                if not emby_id:
                    continue
                try:
                    row_id = int(row[0])
                    play_count = int(row[3] or 0)
                    resume = max(0, int(float(row[4] or 0)))
                    total = max(0, int(float(row[5] or 0)))
                except (TypeError, ValueError):
                    continue
                if map_key and row_id > 0:
                    maps[map_key][row_id] = emby_id
                played = play_count > 0
                media[emby_id] = {
                    "played": played,
                    "position": 0 if played else resume,
                    "total": total,
                }
        cols = _table_columns(conn, "tvshow_view")
        if "idShow" in cols and "strPath" in cols:
            try:
                rows = conn.execute("SELECT idShow, strPath FROM tvshow_view").fetchall()
            except sqlite3.Error as exc:
                raise KodiLibraryReadError(f"query tvshow_view failed: {exc}") from exc
            for row in rows:
                try:
                    show_id = int(row[0] or 0)
                except (TypeError, ValueError):
                    continue
                emby_id = parse_emby_id(row[1])
                if emby_id and show_id > 0:
                    maps["shows"][show_id] = emby_id
    finally:
        try:
            conn.close()
        except sqlite3.Error:
            pass
    return media, maps


def read_kodi_favorites(fav_path, maps):
    """解析 favourites.xml 中指向 Emby 条目的收藏集合；文件损坏/不可读返回 None。"""
    if not fav_path:
        return set()
    if not os.path.exists(fav_path):
        return set()
    try:
        root = ET.parse(fav_path).getroot()
    except (ET.ParseError, OSError):
        return None
    favorite_ids = set()
    for node in root.iter("favourite"):
        target = node.get("path") or ""
        emby_id = resolve_favourite_target(target, maps)
        if emby_id:
            favorite_ids.add(emby_id)
    return favorite_ids


def _position_changed(base_pos, local_pos):
    if base_pos == local_pos:
        return False
    if base_pos == 0 or local_pos == 0:
        return abs(base_pos - local_pos) >= 1
    return abs(base_pos - local_pos) >= POSITION_TOLERANCE_SECONDS


def _backoff_seconds(attempts):
    index = max(0, min(len(BACKOFF_STEPS) - 1, int(attempts or 1) - 1))
    return BACKOFF_STEPS[index]


def prepare_actions(state, media, fav_ids, now):
    """根据基线与 Kodi 当前状态更新 state["pending"]，返回本次检测到的变化数。"""
    baseline = state.setdefault("baseline", {})
    old_pending = state.get("pending") if isinstance(state.get("pending"), dict) else {}
    # 1) 首次遇到的条目：只建立基线，不覆盖 Emby 远端
    for emby_id, local in media.items():
        base = baseline.setdefault(emby_id, {})
        if "played" not in base:
            base["played"] = bool(local["played"])
            base["position"] = 0 if local["played"] else int(local["position"])
        if "favorite" not in base and fav_ids is not None:
            base["favorite"] = emby_id in fav_ids
    if fav_ids is not None:
        for emby_id in fav_ids:
            base = baseline.setdefault(emby_id, {})
            if "favorite" not in base:
                base["favorite"] = True

    # 2) 计算本地相对基线的变化
    desired = {}
    for emby_id, local in media.items():
        base = baseline.get(emby_id) or {}
        base_played = bool(base.get("played", False))
        local_played = bool(local["played"])
        base_pos = int(base.get("position") or 0)
        local_pos = 0 if local_played else int(local["position"])
        if local_played != base_played:
            desired[f"{emby_id}:played"] = {
                "id": emby_id,
                "kind": "played",
                "value": local_played,
            }
            if not local_played and base_pos > 0:
                desired[f"{emby_id}:position"] = {
                    "id": emby_id,
                    "kind": "position",
                    "value": local_pos,
                }
            elif local_played and base_pos > 0:
                desired[f"{emby_id}:position"] = {
                    "id": emby_id,
                    "kind": "position",
                    "value": 0,
                }
        elif not local_played and _position_changed(base_pos, local_pos):
            desired[f"{emby_id}:position"] = {
                "id": emby_id,
                "kind": "position",
                "value": local_pos,
            }
    if fav_ids is not None:
        for emby_id, base in baseline.items():
            if "favorite" not in base:
                continue
            local_fav = emby_id in fav_ids
            base_fav = bool(base.get("favorite", False))
            if local_fav != base_fav:
                desired[f"{emby_id}:favorite"] = {
                    "id": emby_id,
                    "kind": "favorite",
                    "value": local_fav,
                }

    # 3) 合并离线队列：相同动作保留退避状态；本地已撤销的动作移除
    new_pending = {}
    for key, action in desired.items():
        prev = old_pending.get(key)
        entry = dict(action)
        if (
            isinstance(prev, dict)
            and prev.get("value") == action["value"]
            and isinstance(prev.get("attempts"), int)
        ):
            entry["attempts"] = prev["attempts"]
            entry["next_retry"] = prev.get("next_retry", 0)
            entry["created"] = prev.get("created", now)
        else:
            entry["attempts"] = 0
            entry["next_retry"] = 0
            entry["created"] = now
        new_pending[key] = entry
    for key, prev in old_pending.items():
        if key in new_pending or not isinstance(prev, dict):
            continue
        emby_id = prev.get("id")
        # 条目暂时不在本地库视图（如库被锁/Emby 同步清理）时保留待重试动作，
        # 只有本地仍存在该条目且已回到基线（用户撤销）时才移除。
        if emby_id and emby_id not in media:
            new_pending[key] = prev
    state["pending"] = new_pending
    state["pending_count"] = len(new_pending)
    return len(desired)


def _api_quote(value):
    return urllib.parse.quote(str(value), safe="")


class EmbyApi:
    """最小 Emby REST 客户端；opener 可注入用于离线测试。"""

    def __init__(self, session, timeout=5.0, opener=None):
        self.base = session["serverUrl"].rstrip("/")
        self.user_id = session["userId"]
        self.token = session["accessToken"]
        self.device_id = session.get("deviceId") or "dune-kodi"
        self.timeout = timeout
        self.opener = opener or urllib.request.urlopen

    def _headers(self, has_body):
        auth = (
            f'Emby Client="Kodi", Device="CoreELEC", ' f'DeviceId="{self.device_id}", Version="1.0"'
        )
        headers = {
            "Accept": "application/json",
            "User-Agent": "DuneHD-Kodi/1.0",
            "X-Emby-Token": self.token,
            "X-MediaBrowser-Token": self.token,
            "X-Emby-Authorization": auth,
        }
        if has_body:
            headers["Content-Type"] = "application/json"
        return headers

    def request(self, method, path, payload=None):
        url = self.base + path
        data = None
        if payload is not None:
            data = json.dumps(payload).encode("utf-8")
        request = urllib.request.Request(
            url, data=data, headers=self._headers(payload is not None), method=method
        )
        try:
            with self.opener(request, timeout=self.timeout) as response:
                status = getattr(response, "status", 200) or 200
                if status >= 400:
                    raise EmbyHttpError(status)
                try:
                    body = response.read()
                except OSError:
                    body = b""
                if body:
                    try:
                        return json.loads(body.decode("utf-8"))
                    except (UnicodeDecodeError, ValueError):
                        return {}
                return {}
        except urllib.error.HTTPError as exc:
            raise EmbyHttpError(exc.code, str(exc.reason or "")) from exc
        except (urllib.error.URLError, socket.timeout, TimeoutError, OSError) as exc:
            raise EmbyHttpError(0, str(exc), retryable=True) from exc

    def apply(self, action):
        emby_id = _api_quote(action["id"])
        user = _api_quote(self.user_id)
        kind = action["kind"]
        value = action["value"]
        if kind == "played":
            path = f"/Users/{user}/PlayedItems/{emby_id}"
            self.request("POST" if value else "DELETE", path, {} if value else None)
        elif kind == "position":
            ticks = max(0, int(round(float(value) * TICKS_PER_SECOND)))
            path = f"/Users/{user}/Items/{emby_id}/UserData"
            self.request("POST", path, {"PlaybackPositionTicks": ticks})
        elif kind == "favorite":
            path = f"/Users/{user}/FavoriteItems/{emby_id}"
            self.request("POST" if value else "DELETE", path, {} if value else None)
        else:
            raise EmbyHttpError(400, f"unknown action kind {kind}", retryable=False)


def _apply_pending(state, api, now, marker_path=None):
    pending = state.setdefault("pending", {})
    baseline = state.setdefault("baseline", {})
    pushed = 0
    failed = 0
    skipped = 0
    auth_error = False
    network_blocked = False
    disabled = False
    last_error = ""
    for key in sorted(list(pending)):
        action = pending.get(key)
        if not isinstance(action, dict):
            pending.pop(key, None)
            continue
        try:
            if float(action.get("next_retry") or 0) > now:
                skipped += 1
                continue
        except (TypeError, ValueError):
            action["next_retry"] = 0
        if auth_error:
            # 同一轮内已确认登录失效，后续动作不再逐个请求，统一推迟一小时重试
            failed += 1
            action["next_retry"] = now + 3600
            continue
        if network_blocked:
            # 服务端不可达/超时后短路本轮，避免每条待重试动作重复等待超时
            failed += 1
            action["attempts"] = int(action.get("attempts") or 0) + 1
            action["next_retry"] = now + _backoff_seconds(action["attempts"])
            continue
        if not is_emby_enabled(marker_path):
            # 用户在回写途中关闭 Emby：保留剩余 pending 队列与重试参数，安全中止推送
            disabled = True
            break
        try:
            api.apply(action)
        except EmbyHttpError as exc:
            failed += 1
            action["attempts"] = int(action.get("attempts") or 0) + 1
            if exc.status in (401, 403):
                auth_error = True
                action["next_retry"] = now + 3600
                last_error = "auth"
                continue
            if exc.status == 0:
                network_blocked = True
                action["next_retry"] = now + _backoff_seconds(action["attempts"])
                last_error = "network"
                continue
            if exc.status == 404:
                # 远端条目已不存在：放弃该动作并把基线对齐到本地，避免死循环
                pending.pop(key, None)
                base = baseline.setdefault(action["id"], {})
                if action["kind"] == "played":
                    base["played"] = bool(action["value"])
                    if action["value"]:
                        base["position"] = 0
                elif action["kind"] == "position":
                    base["position"] = int(action["value"] or 0)
                elif action["kind"] == "favorite":
                    base["favorite"] = bool(action["value"])
                last_error = "not_found"
                continue
            action["next_retry"] = now + _backoff_seconds(action["attempts"])
            last_error = "http_%s" % (exc.status or "network")
            continue
        pushed += 1
        pending.pop(key, None)
        base = baseline.setdefault(action["id"], {})
        if action["kind"] == "played":
            base["played"] = bool(action["value"])
            if action["value"]:
                base["position"] = 0
        elif action["kind"] == "position":
            base["position"] = int(action["value"] or 0)
        elif action["kind"] == "favorite":
            base["favorite"] = bool(action["value"])
    return {
        "pushed": pushed,
        "failed": failed,
        "skipped": skipped,
        "auth_error": auth_error,
        "last_error": last_error,
        "disabled": disabled,
    }


@contextlib.contextmanager
def _sync_lock(path=None):
    path = path or default_lock_path()
    fd = None
    try:
        fd = os.open(path, os.O_CREAT | os.O_RDWR, 0o600)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            yield False
            return
        yield True
    finally:
        if fd is not None:
            try:
                fcntl.flock(fd, fcntl.LOCK_UN)
            except OSError:
                pass
            try:
                os.close(fd)
            except OSError:
                pass


def sync_once(
    state_path=None,
    session_path=None,
    db_path=None,
    fav_path=None,
    lock_path=None,
    api=None,
    now=None,
    timeout=5.0,
    marker_path=None,
):
    """执行一次同步；返回状态字典，不抛网络/文件异常（顶层兜底由调用方记录）。"""
    now = float(now if now is not None else time.time())
    state_path = state_path or default_state_path()
    session_path = session_path or default_session_path()
    lock_path = lock_path or default_lock_path()
    with _sync_lock(lock_path) as acquired:
        if not acquired:
            state = load_state(state_path)
            return {
                "ok": False,
                "status": "busy",
                "pending": len(state.get("pending") or {}),
                "pushed": 0,
                "failed": 0,
                "changes": 0,
                "last_success": state.get("last_success", 0),
            }
        state = load_state(state_path)
        if not is_emby_enabled(marker_path):
            return {
                "ok": True,
                "status": "disabled",
                "pending": len(state.get("pending") or {}),
                "pushed": 0,
                "failed": 0,
                "changes": 0,
                "last_success": state.get("last_success", 0),
            }
        session = load_session(session_path)
        if session is None:
            state["last_run"] = int(now)
            state["last_result"] = "no_session"
            state["last_error"] = ""
            state["pending_count"] = len(state.get("pending") or {})
            try:
                save_state(state, state_path)
            except OSError:
                pass
            return {
                "ok": False,
                "status": "no_session",
                "pending": state["pending_count"],
                "pushed": 0,
                "failed": 0,
                "changes": 0,
                "last_success": state.get("last_success", 0),
            }
        if db_path is None:
            db_path = find_videos_db()
        if fav_path is None:
            fav_path = default_favourites_path()
        library_ok = True
        try:
            media, maps = read_kodi_library(db_path)
        except Exception:  # noqa: BLE001 - 库被占用/损坏时保留队列
            media, maps = {}, {}
            library_ok = False
        if library_ok and (not db_path or not os.path.isfile(db_path)):
            library_ok = False
        fav_ids = read_kodi_favorites(fav_path, maps)
        changes = prepare_actions(state, media, fav_ids, now) if library_ok else 0
        client = api if api is not None else EmbyApi(session, timeout=timeout)
        if not is_emby_enabled(marker_path):
            return {
                "ok": True,
                "status": "disabled",
                "pending": len(state.get("pending") or {}),
                "pushed": 0,
                "failed": 0,
                "changes": changes,
                "last_error": "",
                "last_success": state.get("last_success", 0),
            }
        result = _apply_pending(state, client, now, marker_path)
        pending_count = len(state.get("pending") or {})
        if result["disabled"] or not is_emby_enabled(marker_path):
            state["last_run"] = int(now)
            state["last_result"] = "disabled"
            state["last_error"] = ""
            state["last_pushed"] = result["pushed"]
            state["last_changes"] = changes
            state["pending_count"] = pending_count
            try:
                save_state(state, state_path)
            except OSError:
                pass
            return {
                "ok": True,
                "status": "disabled",
                "pending": pending_count,
                "pushed": result["pushed"],
                "failed": result["failed"],
                "skipped": result["skipped"],
                "changes": changes,
                "last_error": "",
                "last_success": state.get("last_success", 0),
            }
        if result["auth_error"]:
            status = "auth_error"
        elif result["failed"] or pending_count:
            status = "queued"
        elif not library_ok:
            status = "queued"
        else:
            status = "ok"
        state["last_run"] = int(now)
        state["last_result"] = status
        state["last_error"] = result["last_error"]
        if not library_ok and not result["last_error"]:
            state["last_error"] = "library_unavailable"
        state["last_pushed"] = result["pushed"]
        state["last_changes"] = changes
        state["pending_count"] = pending_count
        if result["failed"] == 0 and library_ok:
            state["last_success"] = int(now)
        try:
            save_state(state, state_path)
        except OSError:
            pass
        return {
            "ok": status == "ok",
            "status": status,
            "pending": pending_count,
            "pushed": result["pushed"],
            "failed": result["failed"],
            "skipped": result["skipped"],
            "changes": changes,
            "last_error": state["last_error"],
            "last_success": state.get("last_success", 0),
        }


def status_text(state, enabled=None):
    """生成设置页展示用的多行状态文本（时间为本地时间）。"""

    def _fmt(value):
        try:
            value = int(value or 0)
        except (TypeError, ValueError):
            value = 0
        if value <= 0:
            return "—"
        return time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(value))

    result = state.get("last_result") or "—"
    lines = [
        f"上次尝试：{_fmt(state.get('last_run'))}",
        f"上次成功：{_fmt(state.get('last_success'))}",
        f"状态：{result}",
        f"上次回写变化：{int(state.get('last_changes') or 0)}（成功 {int(state.get('last_pushed') or 0)}）",
        f"待重试队列：{len(state.get('pending') or {})}",
    ]
    if state.get("last_error"):
        lines.append(f"最近错误：{state['last_error']}")
    if enabled is False or (enabled is None and not is_emby_enabled()):
        lines.append("Emby 开关：已关闭（回写与同步已暂停）")
    return "\n".join(lines)


def _cli_main(argv):
    action = argv[1].strip().lower() if len(argv) > 1 else "--sync"
    state_path = default_state_path()
    if action == "--status":
        state = load_state(state_path)
        print(status_text(state))
        return 0
    result = sync_once(state_path=state_path)
    # 只打印状态字段，绝不打印 session/token
    print(json.dumps(result, ensure_ascii=False, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(_cli_main(sys.argv))
