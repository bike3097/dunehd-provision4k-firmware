"""[R207] 直播助手核心逻辑：纯标准库，不依赖 Kodi 模块，便于离线单测。

覆盖 P1 直播体验补全：
  - 频道号直输（5 / 5.1，前导 0 兼容，多个候选返回列表）；
  - 频道分组记忆与频道列表（当前/下一节目、录制/预约标记）；
  - 上次频道记忆（原子写入，0600）；
  - 当前/下一节目详情与定时录制冲突检测；
  - 录制开关、直播流信息入口在 default.py 中用 Kodi 原生接口完成。
"""

import datetime
import json
import os
import tempfile
import time

DEFAULT_STATE_DIR = "/storage/.config/dune-settings"
STATE_FILE = "live.json"
ACTIVE_TIMER_STATES = (1, 2, 3)  # NEW / RECORDING / CONFLICT 等未完成态（Kodi 枚举）

NOW_LABEL = "当前"
NEXT_LABEL = "下一节目"


class LiveError(Exception):
    """直播助手调用 JSON-RPC 失败。"""


def default_state_path():
    base = os.environ.get("DUNE_SETTINGS_DIR") or DEFAULT_STATE_DIR
    return os.path.join(base, STATE_FILE)


def number_label(channel):
    number = channel.get("channelnumber")
    if number in (None, "", 0, "0"):
        return str(number or "").strip()
    sub = channel.get("subchannelnumber")
    try:
        sub_num = int(sub or 0)
        num = int(number)
    except (TypeError, ValueError):
        return str(number)
    return f"{num}.{sub_num}" if sub_num > 0 else str(num)


def channel_name(channel):
    return str(channel.get("label") or channel.get("channelname") or "").strip()


def program_title(program):
    if not isinstance(program, dict):
        return ""
    return str(program.get("title") or program.get("label") or "").strip()


def program_time_range(program):
    if not isinstance(program, dict):
        return ""
    start = str(program.get("starttime") or "")
    end = str(program.get("endtime") or "")
    return f"{start[11:16]}–{end[11:16]}".strip("–") if start and end else ""


def normalize_query(text):
    return str(text or "").strip().replace("，", ".").replace("。", ".")


def find_by_number(channels, query):
    """按频道号查找：先精确匹配完整号，再匹配主频道号，最后前缀匹配。"""
    wanted = normalize_query(query)
    if not wanted:
        return []
    exact = []
    main = []
    prefix = []
    for item in channels or []:
        label = number_label(item)
        if not label:
            continue
        if label == wanted:
            exact.append(item)
            continue
        if wanted.isdigit() and label.split(".")[0] == str(int(wanted)):
            main.append(item)
        elif label.startswith(wanted):
            prefix.append(item)
    if exact:
        return exact
    if main:
        return sorted(main, key=lambda c: (c.get("subchannelnumber") or 0, channel_name(c)))
    return sorted(prefix, key=number_label)


def has_timer_mark(program):
    return bool(isinstance(program, dict) and (program.get("hastimer") or program.get("isactive")))


def channel_badges(channel, recording_text="", scheduled_text=""):
    badges = []
    if channel.get("isrecording") and recording_text:
        badges.append(recording_text)
    now = channel.get("broadcastnow")
    next_prog = channel.get("broadcastnext")
    if (has_timer_mark(now) or has_timer_mark(next_prog)) and scheduled_text:
        badges.append(scheduled_text)
    return badges


def format_channel_line(
    channel,
    current_id=None,
    now_prefix="",
    next_prefix="",
    recording_text="",
    scheduled_text="",
    current_text="",
):
    """生成列表行：频道号 频道名 ｜ 当前节目 · 下一节目 ｜ 状态徽标。"""
    parts = [number_label(channel), channel_name(channel)]
    now_title = program_title(channel.get("broadcastnow"))
    next_title = program_title(channel.get("broadcastnext"))
    epg = ""
    if now_title:
        epg = f"{now_prefix}{now_title}" if now_prefix else now_title
    if next_title:
        tail = f"{next_prefix}{next_title}" if next_prefix else next_title
        epg = f"{epg} · {tail}" if epg else tail
    if epg:
        parts.append(epg)
    badges = channel_badges(channel, recording_text, scheduled_text)
    if current_text and current_id is not None and channel.get("channelid") == current_id:
        badges.insert(0, current_text)
    if badges:
        parts.append(" ".join(f"[{b}]" for b in badges))
    return "  ".join(p for p in parts if p)


def epg_text(
    channel, now_label=NOW_LABEL, next_label=NEXT_LABEL, recording_text="", scheduled_text=""
):
    """当前/下一节目详情（含剧情简介、时间段、提示）。"""
    lines = [f"{number_label(channel)}  {channel_name(channel)}".strip()]
    badges = channel_badges(channel, recording_text, scheduled_text)
    if badges:
        lines.append(" / ".join(badges))
    for key, prefix in (("broadcastnow", now_label), ("broadcastnext", next_label)):
        program = channel.get(key)
        title = program_title(program)
        if not title:
            lines.append(f"\n【{prefix}】—")
            continue
        span = program_time_range(program)
        head = f"\n【{prefix}】{title}"
        if span:
            head += f"  ({span})"
        lines.append(head)
        plot = str(program.get("plot") or "").strip()
        if plot:
            lines.append(plot)
    return "\n".join(lines)


def parse_iso_time(value):
    text = str(value or "").strip()
    if not text:
        return None
    try:
        parsed = datetime.datetime.fromisoformat(text.replace("Z", "+00:00"))
    except ValueError:
        return None
    return parsed.replace(tzinfo=None)


def _overlaps(start_a, end_a, start_b, end_b):
    if not all((start_a, end_a, start_b, end_b)):
        return False
    return start_a < end_b and start_b < end_a


def find_timer_conflicts(channel, timers, broadcast_key="broadcastnow"):
    """返回与指定节目重叠、且位于其他频道的定时录制（仅未完成状态）。"""
    program = channel.get(broadcast_key) if isinstance(channel, dict) else None
    if not isinstance(program, dict) or not program_title(program):
        return []
    start = parse_iso_time(program.get("starttime"))
    end = parse_iso_time(program.get("endtime"))
    if not (start and end):
        return []
    channel_id = channel.get("channelid")
    conflicts = []
    for timer in timers or []:
        if not isinstance(timer, dict) or timer.get("isradio"):
            continue
        state = timer.get("state")
        if isinstance(state, int) and state not in ACTIVE_TIMER_STATES:
            continue
        if timer.get("channelid") is not None and timer.get("channelid") == channel_id:
            continue
        t_start = parse_iso_time(timer.get("starttime"))
        t_end = parse_iso_time(timer.get("endtime"))
        if _overlaps(start, end, t_start, t_end):
            conflicts.append(timer)
    return conflicts


def load_state(path=None):
    path = path or default_state_path()
    try:
        with open(path, encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        data = {}
    if not isinstance(data, dict):
        data = {}
    return {
        "version": 1,
        "group_id": data.get("group_id", -1),
        "last_channel": (
            data.get("last_channel") if isinstance(data.get("last_channel"), dict) else None
        ),
        "updated": data.get("updated", 0),
    }


def save_state(state, path=None):
    path = path or default_state_path()
    directory = os.path.dirname(path) or "."
    try:
        os.makedirs(directory, mode=0o700, exist_ok=True)
    except OSError:
        pass
    payload = dict(state)
    payload["version"] = 1
    payload["updated"] = int(time.time())
    fd, tmp = tempfile.mkstemp(prefix=".live-", suffix=".tmp", dir=directory)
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


class LiveAssistant:
    """对 JSON-RPC 的薄封装，状态文件持久化上次分组/上次频道。"""

    def __init__(self, rpc, state_path=None):
        self._rpc = rpc
        self.state_path = state_path or default_state_path()
        self.state = load_state(self.state_path)

    def call(self, method, params=None):
        response = self._rpc(method, params or {})
        if not isinstance(response, dict):
            raise LiveError("empty response")
        if response.get("error"):
            err = response["error"]
            message = err.get("message") if isinstance(err, dict) else str(err)
            raise LiveError(message or "rpc error")
        result = response.get("result")
        return result if result is not None else {}

    def groups(self):
        result = self.call("PVR.GetChannelGroups", {"channeltype": "tv"})
        groups = result.get("channelgroups") if isinstance(result, dict) else []
        return [g for g in (groups or []) if isinstance(g, dict)]

    def channels(self, group_id=-1):
        props = [
            "channelnumber",
            "subchannelnumber",
            "thumbnail",
            "broadcastnow",
            "broadcastnext",
            "isrecording",
        ]
        result = self.call(
            "PVR.GetChannels",
            {"channelgroupid": int(group_id), "properties": props},
        )
        channels = result.get("channels") if isinstance(result, dict) else []
        return [c for c in (channels or []) if isinstance(c, dict)]

    def all_channels(self):
        try:
            return self.channels(-1)
        except LiveError:
            merged = []
            for group in self.groups():
                merged.extend(self.channels(group.get("channelgroupid", -1)))
            return merged

    def timers(self):
        try:
            result = self.call(
                "PVR.GetTimers",
                {
                    "properties": [
                        "title",
                        "channelid",
                        "isradio",
                        "starttime",
                        "endtime",
                        "state",
                    ]
                },
            )
        except LiveError:
            return []
        timers = result.get("timers") if isinstance(result, dict) else []
        return [t for t in (timers or []) if isinstance(t, dict)]

    def remember_group(self, group_id):
        try:
            group_id = int(group_id)
        except (TypeError, ValueError):
            group_id = -1
        if self.state.get("group_id") != group_id:
            self.state["group_id"] = group_id
            self._safe_save()

    def group_id(self):
        try:
            return int(self.state.get("group_id", -1))
        except (TypeError, ValueError):
            return -1

    def remember_channel(self, channel):
        if not isinstance(channel, dict) or channel.get("channelid") is None:
            return
        entry = {
            "channelid": channel.get("channelid"),
            "number": number_label(channel),
            "label": channel_name(channel),
        }
        if self.state.get("last_channel") != entry:
            self.state["last_channel"] = entry
            self._safe_save()

    def last_channel(self):
        return self.state.get("last_channel")

    def record(self, action="toggle", channel_id=None):
        params = {"record": action}
        if channel_id is not None:
            params["channel"] = channel_id
        else:
            params["channel"] = "current"
        return self.call("PVR.Record", params)

    def _safe_save(self):
        try:
            save_state(self.state, self.state_path)
        except OSError:
            pass
