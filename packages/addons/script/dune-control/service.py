"""[R207] 播放器记忆常驻服务（P1-5）。

作为 script.dune-control 的 xbmc.service 扩展随 Kodi 启动：
  - 新播放/切集后等待 1 秒，按剧集或电影/频道读取已保存偏好并应用；
  - 播放期间每秒采样当前音轨/字幕/延迟快照，每 10 秒落盘一次，停播/播完时立即落盘；
  - 用户播放中手动切换的轨道/延迟会在下一次采样覆盖旧偏好（以用户最后操作为准）；
  - 所有 Kodi API 调用均兜底，异常只写日志，不打断播放。
"""

import json
import time

import xbmc

import player_memory as pm

LOG_PREFIX = "[script.dune-control/memory]"
POLL_INTERVAL = 1.0
FLUSH_INTERVAL = 10.0
PLAYER_ID = 1


def _log(level, message):
    try:
        xbmc.log(f"{LOG_PREFIX} {message}", level)
    except Exception:  # noqa: BLE001 - 日志不可用不阻断
        pass


def _rpc(method, params):
    request = json.dumps({"jsonrpc": "2.0", "method": method, "params": params, "id": 1})
    try:
        raw = xbmc.executeJSONRPC(request) or "{}"
        data = json.loads(raw)
    except Exception as exc:  # noqa: BLE001 - JSON-RPC 不可用按失败处理
        _log(xbmc.LOGWARNING, f"rpc {method} error: {exc}")
        return {}
    if data.get("error"):
        _log(xbmc.LOGWARNING, f"rpc {method} failed: {data['error'].get('message')}")
        return {}
    result = data.get("result")
    return result if isinstance(result, dict) else {}


def _info_label(name):
    try:
        return xbmc.getInfoLabel(name) or ""
    except Exception:  # noqa: BLE001 - 旧版/无 GUI 环境标签不可用按 0 处理
        return ""


class PlayerMemoryService(xbmc.Player):
    """监听播放事件，应用并记录播放器偏好。"""

    def __init__(self):
        super().__init__()
        self.monitor = xbmc.Monitor()
        self.state = pm.load_state()
        self.current_key = None
        self.current_title = ""
        self.snapshot = None
        self.dirty = False
        self.pending_apply = False
        self.pending_apply_at = 0.0
        self.last_flush = time.time()

    # ---- 播放回调 ----
    def onAVStarted(self):  # noqa: N802 - Kodi 回调命名
        self.pending_apply = True
        self.pending_apply_at = time.time() + 1.0
        self.snapshot = None
        self.dirty = False

    def _finish_playback(self):
        self._flush_snapshot()
        self._reset_playback()

    def onPlayBackStopped(self):  # noqa: N802
        self._finish_playback()

    def onPlayBackEnded(self):  # noqa: N802
        self._finish_playback()

    def onPlayBackError(self):  # noqa: N802
        self._finish_playback()

    def _reset_playback(self):
        self.current_key = None
        self.current_title = ""
        self.snapshot = None
        self.dirty = False
        self.pending_apply = False

    # ---- 读取当前播放状态 ----
    def _read_item(self):
        result = _rpc(
            "Player.GetItem",
            {
                "playerid": PLAYER_ID,
                "properties": [
                    "title",
                    "tvshowid",
                    "showtitle",
                    "season",
                    "episode",
                    "channelnumber",
                    "file",
                    # R228: List.Fields.All 不含 movieid，传入会被 JSON-RPC 判为
                    # Invalid params；Player.GetItem 顶层始终回传 id，播放记忆
                    # make_item_key() 的电影键已按 id 兜底。
                ],
            },
        )
        item = result.get("item")
        return item if isinstance(item, dict) and item else None

    def _read_properties(self):
        return _rpc(
            "Player.GetProperties",
            {
                "playerid": PLAYER_ID,
                "properties": [
                    "currentaudiostream",
                    "audiostreams",
                    "subtitleenabled",
                    "currentsubtitle",
                    "subtitles",
                ],
            },
        )

    def _read_delays(self):
        audio = pm.parse_delay_label(_info_label("Player.AudioDelay"))
        subtitle = pm.parse_delay_label(_info_label("Player.SubtitleDelay"))
        return audio, subtitle

    def _poll_snapshot(self):
        item = self._read_item()
        props = self._read_properties()
        if not item or not props:
            return None
        key, title = pm.make_item_key(item)
        if not key:
            return None
        self.current_key = key
        self.current_title = title
        audio_delay, subtitle_delay = self._read_delays()
        snapshot = pm.capture_snapshot(item, props, audio_delay, subtitle_delay)
        if snapshot is not None:
            self.snapshot = snapshot
            self.dirty = True
        return snapshot

    # ---- 应用偏好 ----
    def _apply_delay(self, pref):
        audio_target = pm.round_audio_delay(pref.get("audio_delay", 0.0))
        audio_now, subtitle_now = self._read_delays()
        if pm.needs_apply(audio_now, audio_target):
            _rpc("Player.SetAudioDelay", {"playerid": PLAYER_ID, "offset": audio_target})
        subtitle_target = pm.round_subtitle_delay(pref.get("subtitle_delay", 0.0))
        plus, minus = pm.subtitle_actions(subtitle_now, subtitle_target)
        for _ in range(plus):
            xbmc.executebuiltin("Action(subtitledelayplus)")
        for _ in range(minus):
            xbmc.executebuiltin("Action(subtitledelayminus)")

    def _apply_audio(self, pref, props):
        audio_pref = pref.get("audio")
        streams = props.get("audiostreams") or []
        index = pm.find_stream_index(streams, audio_pref)
        current = props.get("currentaudiostream") or {}
        current_index = current.get("index")
        if index is not None and index != current_index:
            _rpc("Player.SetAudioStream", {"playerid": PLAYER_ID, "stream": index})

    def _apply_subtitle(self, pref, props):
        enabled_now = bool(props.get("subtitleenabled"))
        if not pref.get("subtitle_enabled", False):
            if enabled_now:
                _rpc(
                    "Player.SetSubtitle",
                    {"playerid": PLAYER_ID, "subtitle": "off", "enable": False},
                )
            return
        streams = props.get("subtitles") or []
        index = pm.find_stream_index(streams, pref.get("subtitle"))
        current = props.get("currentsubtitle") or {}
        current_index = current.get("index")
        if index is None:
            if current_index is not None and current_index >= 0:
                index = current_index
            else:
                return
        if not enabled_now or index != current_index:
            _rpc("Player.SetSubtitle", {"playerid": PLAYER_ID, "subtitle": index, "enable": True})

    def _apply_preferences(self):
        if not self.state.get("enabled", True):
            return
        item = self._read_item()
        props = self._read_properties()
        if not item or not props:
            return
        key, title = pm.make_item_key(item)
        if not key:
            return
        self.current_key = key
        self.current_title = title
        pref = (self.state.get("items") or {}).get(key)
        if not isinstance(pref, dict):
            return
        try:
            self._apply_audio(pref, props)
            self._apply_subtitle(pref, props)
            self._apply_delay(pref)
            _log(xbmc.LOGDEBUG, f"applied key={key}")
        except Exception as exc:  # noqa: BLE001 - 应用失败不影响播放
            _log(xbmc.LOGWARNING, f"apply key={key} failed: {exc}")

    # ---- 保存 ----
    def _flush_snapshot(self):
        if not self.snapshot or not self.current_key or not self.dirty:
            return
        try:
            pm.remember(self.state, self.current_key, self.current_title, self.snapshot)
            pm.save_state(self.state)
            self.dirty = False
            self.last_flush = time.time()
        except Exception as exc:  # noqa: BLE001 - 写盘失败仅记录日志
            _log(xbmc.LOGWARNING, f"save failed: {exc}")

    # ---- 主循环 ----
    def run(self):
        last_poll = 0.0
        _log(xbmc.LOGINFO, "service started")
        while not self.monitor.abortRequested():
            now = time.time()
            try:
                if self.isPlayingVideo():
                    if self.pending_apply and now >= self.pending_apply_at:
                        self.pending_apply = False
                        self._apply_preferences()
                        # 应用后稍后再采样，避免把应用前的旧轨道写回
                        last_poll = 0.0
                    if last_poll == 0.0 or now - last_poll >= POLL_INTERVAL:
                        if not self.pending_apply:
                            last_poll = now
                            self._poll_snapshot()
                    if self.dirty and now - self.last_flush >= FLUSH_INTERVAL:
                        self._flush_snapshot()
                elif self.snapshot and self.current_key:
                    self._flush_snapshot()
                    self._reset_playback()
            except Exception as exc:  # noqa: BLE001 - 服务循环不因单次异常退出
                _log(xbmc.LOGWARNING, f"loop error: {exc}")
            if self.monitor.waitForAbort(0.5):
                break
        self._flush_snapshot()
        _log(xbmc.LOGINFO, "service stopped")


def main():
    PlayerMemoryService().run()


if __name__ == "__main__":
    main()
