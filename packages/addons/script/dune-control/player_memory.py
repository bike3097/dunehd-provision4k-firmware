"""[R207] 播放器记忆（P1-5）：按剧集/电影/频道记忆音轨、字幕、音画/字幕延迟。

纯标准库实现，供 service.py（Kodi 常驻服务）与 default.py（查看/清理菜单）共用：
  - 剧集按 tvshowid 归并（同一部剧所有单集共享偏好），电影/音乐视频/直播频道按条目；
  - 每条目保存音轨（语言/名称/索引）、字幕开关与轨道、音频延迟（±10s，0.025 步进）、
    字幕延迟（±10s，0.1 步进由 Kodi Action(subtitledelayplus/minus) 应用）；
  - 状态文件原子写入，目录 0700、文件 0600，最多保留 300 条；
  - 自动下一集/跳过片头片尾由 FilteredMovies 负责；VS10/HDR 策略由现有画质档位负责，
    本模块只在设置中提供状态说明，不越权改 VS10 节点。
"""

import json
import os
import re
import tempfile
import time

DEFAULT_STATE_DIR = "/storage/.config/dune-settings"
STATE_FILE = "player_memory.json"
MAX_ITEMS = 300
AUDIO_DELAY_STEP = 0.025
SUBTITLE_DELAY_STEP = 0.1
DELAY_LIMIT = 10.0
DELAY_EPSILON = 0.011


def default_state_path():
    base = os.environ.get("DUNE_SETTINGS_DIR") or DEFAULT_STATE_DIR
    return os.path.join(base, STATE_FILE)


def _clean_text(value):
    return str(value or "").strip()


def _clean_lang(value):
    return _clean_text(value).lower()


def _safe_number(value, default=0.0):
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


def round_audio_delay(value):
    value = max(-DELAY_LIMIT, min(DELAY_LIMIT, _safe_number(value)))
    value = round(value / AUDIO_DELAY_STEP) * AUDIO_DELAY_STEP
    value = round(value, 3)
    return 0.0 if abs(value) < DELAY_EPSILON else value


def round_subtitle_delay(value):
    value = max(-DELAY_LIMIT, min(DELAY_LIMIT, _safe_number(value)))
    value = round(value / SUBTITLE_DELAY_STEP) * SUBTITLE_DELAY_STEP
    value = round(value, 3)
    return 0.0 if abs(value) < DELAY_EPSILON else value


def parse_delay_label(text):
    """解析 InfoLabel（如 "0.000" / "-100 ms" / "0.1 s"）为秒。"""
    raw = _clean_text(text).lower().replace(",", ".")
    match = re.search(r"-?\d+(?:\.\d+)?", raw)
    if not match:
        return 0.0
    value = _safe_number(match.group(0))
    if "ms" in raw:
        value /= 1000.0
    return value


def make_item_key(item):
    """返回 (key, 显示标题)。失败/无条目返回 (None, "")。"""
    if not isinstance(item, dict):
        return None, ""
    item_type = _clean_text(item.get("type")).lower()
    title = _clean_text(item.get("title") or item.get("label"))
    if item_type == "episode":
        show = _clean_text(item.get("showtitle"))
        show_id = item.get("tvshowid")
        if isinstance(show_id, int) and show_id > 0:
            key = f"show:{show_id}"
        elif show:
            key = f"show-title:{show.lower()}"
        else:
            key = None
        season = item.get("season")
        episode = item.get("episode")
        if show and season is not None and episode is not None:
            title = f"{show} S{int(season):02d}E{int(episode):02d}"
        elif show:
            title = show
        return key, title
    if item_type == "channel":
        number = _clean_text(item.get("channelnumber"))
        channel_id = item.get("id") or item.get("channelid")
        if number:
            key = f"channel:{number}"
        elif channel_id not in (None, ""):
            key = f"channel-id:{channel_id}"
        else:
            key = f"channel-name:{title.lower()}" if title else None
        return key, title or f"频道 {number}".strip()
    if item_type in ("movie", "musicvideo", "video"):
        ident = item.get(f"{item_type}id") or item.get("id")
        if item_type == "movie" and isinstance(ident, int) and ident > 0:
            key = f"movie:{ident}"
        elif item_type == "musicvideo" and ident not in (None, "", -1):
            key = f"musicvideo:{ident}"
        elif title:
            key = f"{item_type}-title:{title.lower()}"
        else:
            key = None
        return key, title
    path = _clean_text(item.get("file"))
    if path:
        return f"file:{path}", title or os.path.basename(path)
    if title:
        return f"title:{item_type}:{title.lower()}", title
    return None, ""


def default_state():
    return {"version": 1, "enabled": True, "items": {}}


def sanitize_state(data):
    state = default_state()
    if not isinstance(data, dict):
        return state
    state["enabled"] = bool(data.get("enabled", True))
    items = data.get("items")
    if isinstance(items, dict):
        for key, entry in items.items():
            if isinstance(key, str) and isinstance(entry, dict):
                state["items"][key] = entry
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
    payload["version"] = 1
    items = payload["items"]
    if len(items) > MAX_ITEMS:
        ordered = sorted(
            items.items(), key=lambda kv: _safe_number(kv[1].get("updated")), reverse=True
        )
        payload["items"] = dict(ordered[:MAX_ITEMS])
    fd, tmp = tempfile.mkstemp(prefix=".pmem-", suffix=".tmp", dir=directory)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(payload, handle, ensure_ascii=False, sort_keys=True)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(tmp, path)
    except OSError:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def stream_pref(stream):
    """从 Player 流对象提取可持久化的最小字段。"""
    if not isinstance(stream, dict):
        return None
    language = _clean_text(stream.get("language"))
    name = _clean_text(stream.get("name"))
    index = stream.get("index")
    if not isinstance(index, int) or index < 0:
        index = None
    if not language and not name and index is None:
        return None
    return {"language": language, "name": name, "index": index}


def find_stream_index(streams, pref):
    """按语言+名称 → 语言 → 名称 → 索引选择流；不匹配返回 None。"""
    if not isinstance(pref, dict) or not isinstance(streams, list) or not streams:
        return None
    lang = _clean_lang(pref.get("language"))
    name = _clean_text(pref.get("name")).lower()
    index = pref.get("index") if isinstance(pref.get("index"), int) else None

    def _lang(item):
        return _clean_lang(item.get("language"))

    def _name(item):
        return _clean_text(item.get("name")).lower()

    if lang and name:
        for item in streams:
            if _lang(item) == lang and _name(item) == name:
                return item.get("index")
    if lang and lang not in ("und", "unknown"):
        candidates = [item for item in streams if _lang(item) == lang]
        if candidates:
            if name:
                for item in candidates:
                    if _name(item) == name:
                        return item.get("index")
            if index is not None:
                for item in candidates:
                    if item.get("index") == index:
                        return index
            return candidates[0].get("index")
    if name:
        candidates = [item for item in streams if _name(item) == name]
        if candidates:
            return candidates[0].get("index")
    if index is not None:
        for item in streams:
            if item.get("index") == index:
                return index
        # 语言/名称缺失（und、无名字幕）才允许按索引兜底，避免错配到其它语言
        if not lang and not name and 0 <= index < len(streams):
            return streams[index].get("index")
    return None


def capture_snapshot(_item, props, audio_delay=0.0, subtitle_delay=0.0, updated=None):
    """由 Player.GetProperties 结果生成待保存条目；没有音轨时返回 None。"""
    if not isinstance(props, dict):
        return None
    audio = stream_pref(props.get("currentaudiostream"))
    if audio is None:
        return None
    subtitle_enabled = bool(props.get("subtitleenabled"))
    subtitle = stream_pref(props.get("currentsubtitle")) if subtitle_enabled else None
    if subtitle_enabled and subtitle is None:
        subtitle = {"language": "", "name": "", "index": None}
    return {
        "audio": audio,
        "subtitle_enabled": subtitle_enabled,
        "subtitle": subtitle,
        "audio_delay": round_audio_delay(audio_delay),
        "subtitle_delay": round_subtitle_delay(subtitle_delay),
        "updated": int(updated if updated is not None else time.time()),
    }


def remember(state, key, title, snapshot):
    """合并新偏好到状态（enabled 关闭时仍记录最新值但不应用）。"""
    if not key or not isinstance(snapshot, dict):
        return False
    entry = dict(snapshot)
    entry["title"] = _clean_text(title)
    entry["updated"] = int(entry.get("updated") or time.time())
    state.setdefault("items", {})[key] = entry
    return True


def clear_items(state, keys=None):
    items = state.get("items")
    if not isinstance(items, dict):
        return 0
    if keys is None:
        count = len(items)
        state["items"] = {}
        return count
    count = 0
    for key in keys:
        if key in items:
            del items[key]
            count += 1
    return count


def needs_apply(current, target, epsilon=DELAY_EPSILON):
    return abs(_safe_number(current) - _safe_number(target)) > epsilon


def subtitle_actions(current_delay, target_delay):
    """计算字幕延迟需要执行的 Action 次数：(plus, minus)，每步 0.1s。"""
    delta = round_subtitle_delay(target_delay) - _safe_number(current_delay)
    if abs(delta) < DELAY_EPSILON:
        return 0, 0
    steps = max(1, min(200, int(round(abs(delta) / SUBTITLE_DELAY_STEP))))
    return (steps, 0) if delta > 0 else (0, steps)
