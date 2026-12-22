"""[R207] Emby 音乐会归类规则（P1-3）：可选 JSON 配置 + 纯 Python 判定/校验。

配置文件：/storage/.config/dune-settings/emby_rules.json（Kodi C++ EmbyLibrary 同步时读取；
可用 DUNE_EMBY_RULES_FILE 覆盖路径）。字段：
  mode: "auto"（默认，R203 启发式 + 用户追加规则）| "strict"（仅用户规则）| "off"（关闭归类）
  include_keywords / exclude_keywords: 片名/原名包含的关键词（忽略大小写）
  include_genres / exclude_genres: 类型精确匹配（忽略大小写）
  force_concert / force_not_concert: 剧集 ID 或剧集名称（精确匹配，忽略大小写）
优先级：off > force_not > force_concert > exclude > (strict: include) > auto 启发式。
"""

import json
import os
import tempfile
import time

DEFAULT_RULES_PATH = "/storage/.config/dune-settings/emby_rules.json"
MODES = ("auto", "strict", "off")
LIST_FIELDS = (
    "include_keywords",
    "exclude_keywords",
    "include_genres",
    "exclude_genres",
    "force_concert",
    "force_not_concert",
)
MAX_PER_FIELD = 64
MAX_ITEM_LEN = 80
BUILTIN_CONCERT_GENRES = {"音乐会", "演唱会", "演奏会", "concert", "concerts", "live concert"}
BUILTIN_MUSIC_GENRES = {"音乐", "music"}
BUILTIN_CONCERT_KEYWORDS = ("音乐会", "演唱会", "演奏会", "concert")


def default_rules_path():
    return os.environ.get("DUNE_EMBY_RULES_FILE") or DEFAULT_RULES_PATH


def normalize_text(value):
    return str(value or "").strip().lower()


def default_rules():
    return {"version": 1, "mode": "auto", **{field: [] for field in LIST_FIELDS}}


def _clean_list(values):
    cleaned = []
    seen = set()
    if not isinstance(values, list):
        return cleaned
    for raw in values:
        text = str(raw or "").strip()[:MAX_ITEM_LEN]
        key = text.casefold()
        if not text or key in seen:
            continue
        seen.add(key)
        cleaned.append(text)
        if len(cleaned) >= MAX_PER_FIELD:
            break
    return cleaned


def normalize_rules(data):
    rules = default_rules()
    if not isinstance(data, dict):
        return rules
    mode = str(data.get("mode") or "auto").strip().lower()
    rules["mode"] = mode if mode in MODES else "auto"
    for field in LIST_FIELDS:
        rules[field] = _clean_list(data.get(field))
    return rules


def load_rules(path=None):
    path = path or default_rules_path()
    try:
        with open(path, encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        return default_rules()
    return normalize_rules(data)


def save_rules(rules, path=None):
    path = path or default_rules_path()
    normalized = normalize_rules(rules)
    normalized["version"] = 1
    normalized["updated"] = int(time.time())
    directory = os.path.dirname(path) or "."
    try:
        os.makedirs(directory, mode=0o700, exist_ok=True)
    except OSError:
        pass
    fd, tmp = tempfile.mkstemp(prefix=".emby-rules-", suffix=".tmp", dir=directory)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(normalized, handle, ensure_ascii=False, indent=2, sort_keys=True)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(tmp, path)
    except OSError:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise
    return normalized


def _matches_list(values, text):
    key = normalize_text(text)
    return bool(key) and any(normalize_text(item) == key for item in values or [])


def _keyword_hit(text, keywords):
    haystack = normalize_text(text)
    if not haystack:
        return False
    for keyword in keywords or []:
        needle = normalize_text(keyword)
        if needle and needle in haystack:
            return True
    return False


def _forced(series, values):
    series_id = str(series.get("id") or "").strip().casefold()
    names = [
        normalize_text(series.get("name")),
        normalize_text(series.get("original_title") or series.get("originalTitle")),
    ]
    for value in values or []:
        needle = normalize_text(value)
        if not needle:
            continue
        if series_id and needle == series_id:
            return True
        if needle in names:
            return True
    return False


def is_concert_series(series, rules=None):
    """与 C++ EmbyLibrary::IsConcertSeries 保持相同判定语义。"""
    if not isinstance(series, dict):
        return False
    rules = normalize_rules(rules if rules is not None else default_rules())
    if rules["mode"] == "off":
        return False
    if _forced(series, rules["force_not_concert"]):
        return False
    if _forced(series, rules["force_concert"]):
        return True
    genres = [str(g or "").strip() for g in (series.get("genres") or []) if str(g or "").strip()]
    genre_keys = {normalize_text(g) for g in genres}
    name = str(series.get("name") or "")
    original = str(series.get("original_title") or series.get("originalTitle") or "")
    for genre in genres:
        if _matches_list(rules["exclude_genres"], genre):
            return False
    if _keyword_hit(name, rules["exclude_keywords"]) or _keyword_hit(
        original, rules["exclude_keywords"]
    ):
        return False
    include_genre = any(_matches_list(rules["include_genres"], g) for g in genres)
    include_keyword = _keyword_hit(name, rules["include_keywords"]) or _keyword_hit(
        original, rules["include_keywords"]
    )
    if include_genre or include_keyword:
        return True
    if rules["mode"] == "strict":
        return False
    if genre_keys & BUILTIN_CONCERT_GENRES:
        return True
    for keyword in BUILTIN_CONCERT_KEYWORDS:
        if keyword in normalize_text(name) or keyword in normalize_text(original):
            return True
    return len(genres) == 1 and normalize_text(genres[0]) in BUILTIN_MUSIC_GENRES


def add_rule(rules, field, value):
    rules = normalize_rules(rules)
    if field not in LIST_FIELDS:
        raise ValueError(f"unknown rule field: {field}")
    text = str(value or "").strip()
    if not text:
        raise ValueError("empty rule value")
    values = list(rules[field])
    if not any(normalize_text(v) == normalize_text(text) for v in values):
        if len(values) >= MAX_PER_FIELD:
            raise ValueError("too many rules")
        values.append(text[:MAX_ITEM_LEN])
    rules[field] = values
    return rules


def remove_rule(rules, field, index):
    rules = normalize_rules(rules)
    if field not in LIST_FIELDS:
        raise ValueError(f"unknown rule field: {field}")
    values = list(rules[field])
    if 0 <= index < len(values):
        values.pop(index)
    rules[field] = values
    return rules


def rules_summary(rules):
    rules = normalize_rules(rules)
    parts = [f"mode={rules['mode']}"]
    for field in LIST_FIELDS:
        if rules[field]:
            parts.append(f"{field}({len(rules[field])})")
    return " · ".join(parts)
