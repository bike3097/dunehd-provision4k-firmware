#!/usr/bin/env python3
"""本地 Emby mock 服务（HTTP/1.1，Content-Length），供 client_test.cpp 覆盖。

场景由「 userId / itemId / 用户名 / 路径片段」驱动，端口环境变量 EMBY_MOCK_PORT
传入（0=随机高端口），启动后打印 "PORT=<n>" 到 stdout 便于脚本读取。

场景（serverUrl 固定为 http://127.0.0.1:<port>）：
- POST /Users/AuthenticateByName: 用户名 "bad"/密码任意 -> 401；用户名 "nofields"
  -> 200 但缺 token/User；默认 -> 200 token/userId + User.Name。
- GET /System/Info/Public: 默认返回 ServerName/Version；路径含 "badjson" 时坏 JSON；
  路径含 "notobject" 时返回 JSON 数组（非对象）；路径含 "huge" 返回 >32MB 响应。
- GET /Users/{uid}/Items: uid 以 "paged" 开头 -> 正常 2 页（200 + 少量）；
  uid 以 "repeat" 开头 -> 忽略 StartIndex 恒返回同一满页；uid 以 "badjson"/"notobject"/
  "huge" 开头 -> 对应容错场景。
- POST /Items/{itemId}/PlaybackInfo: itemId "local" -> 本地 path；"remote" -> https path；
  iso* 用户 -> 顶层 .strm + MediaSources ISO / 带 query .ISO 等 ISO 判定用例；
  其他 -> 空 MediaSources。
- GET /*/ScheduledTasks: 路径前缀 running/items/fallback/negative/isrunning/missing/badjson/notarray
  驱动扫描进度解析场景（根数组、Items 对象、名称兜底、百分比 clamp、IsRunning、无任务、坏 JSON）。
- GET /__stats: 各 URL 的请求次数计数（JSON），用于断言分页次数。
"""

import base64
import hashlib
import json
import os
import struct
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

COUNTS: dict[str, int] = {}
COUNTS_LOCK = threading.Lock()
HUGE_BODY = b"x" * (32 * 1024 * 1024 + 1024)


def record(path):
    with COUNTS_LOCK:
        COUNTS[path] = COUNTS.get(path, 0) + 1


def ws_frame(text):
    payload = text.encode("utf-8")
    header = bytearray([0x81])
    if len(payload) < 126:
        header.append(len(payload))
    elif len(payload) <= 0xFFFF:
        header.append(126)
        header.extend(struct.pack(">H", len(payload)))
    else:
        header.append(127)
        header.extend(struct.pack(">Q", len(payload)))
    return bytes(header) + payload


def item(idx, uid):
    return {
        "Id": idx,
        "Name": "item-" + idx,
        "Type": "Movie",
        "Path": "/media/" + uid + "/" + idx + ".mkv",
        "Container": "mkv",
        "ProductionYear": 2024,
        "CommunityRating": 7.5,
        "Genres": ["Drama"],
        "UserData": {"Played": False, "IsFavorite": False},
    }


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def reply(self, code, body):
        if isinstance(body, str):
            body = body.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "keep-alive")
        self.end_headers()
        self.wfile.write(body)

    def handle_websocket(self):
        key = self.headers.get("Sec-WebSocket-Key", "")
        if not key or "websocket" not in self.headers.get("Upgrade", "").lower():
            self.reply(400, "{}")
            return
        accept = base64.b64encode(
            hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()
        ).decode()
        self.wfile.write(
            (
                "HTTP/1.1 101 Switching Protocols\r\n"
                "Upgrade: websocket\r\n"
                "Connection: Upgrade\r\n"
                "Sec-WebSocket-Accept: " + accept + "\r\n\r\n"
            ).encode()
        )
        self.wfile.flush()
        message = json.dumps(
            {
                "MessageType": "LibraryChanged",
                "Data": {
                    "ItemsAdded": ["item-added-1"],
                    "ItemsUpdated": ["item-updated-1"],
                    "ItemsRemoved": ["item-removed-1"],
                },
            }
        )
        self.wfile.write(ws_frame(message))
        self.wfile.flush()
        time.sleep(0.05)
        self.close_connection = True

    def do_GET(self):
        path = self.path
        record("GET " + path)
        parsed = urlparse(path)
        route = parsed.path

        if route == "/embywebsocket":
            self.handle_websocket()
            return

        if route == "/__stats":
            with COUNTS_LOCK:
                self.reply(200, json.dumps({"counts": dict(COUNTS)}))
            return

        if route == "/__reset":
            with COUNTS_LOCK:
                COUNTS.clear()
            self.reply(200, "{}")
            return

        if "System/Info/Public" in route:
            if "badjson" in route:
                self.reply(200, '{"ServerName": "MockEmby",')
            elif "notobject" in route:
                self.reply(200, "[1,2,3]")
            elif "huge" in route:
                self.reply(200, HUGE_BODY)
            else:
                self.reply(200, json.dumps({"ServerName": "MockEmby", "Version": "4.9.0.0"}))
            return

        if "/Items" in route and "/Users/" in route:
            uid = route.split("/Users/", 1)[1].split("/Items", 1)[0]
            query = parsed.query
            start = 0
            for part in query.split("&"):
                if part.startswith("StartIndex="):
                    start = int(part.split("=", 1)[1])
            if uid.startswith("manifest"):
                page = [
                    {"Id": "m1", "Type": "Movie", "Etag": "movie-etag-1"},
                    {"Id": "s1", "Type": "Series", "Etag": "series-etag-1"},
                    {"Id": "e1", "Type": "Episode", "SeriesId": "s1", "Etag": "episode-etag-1"},
                ]
                self.reply(200, json.dumps({"Items": page, "TotalRecordCount": len(page)}))
            elif uid.startswith("changed"):
                page = [
                    {
                        "Id": "m2",
                        "Name": "changed-movie",
                        "Type": "Movie",
                        "Etag": "movie-etag-2",
                        "Path": "/media/changed/m2.mkv",
                        "Container": "mkv",
                    }
                ]
                self.reply(200, json.dumps({"Items": page, "TotalRecordCount": 1}))
            elif uid.startswith("byids"):
                params = parse_qs(query)
                requested = [x for x in params.get("Ids", [""])[0].split(",") if x]
                catalog = {
                    "m1": {"Id": "m1", "Name": "movie-1", "Type": "Movie", "Path": "/m/m1.mkv"},
                    "s1": {"Id": "s1", "Name": "show-1", "Type": "Series"},
                    "e1": {
                        "Id": "e1",
                        "Name": "episode-1",
                        "Type": "Episode",
                        "SeriesId": "s1",
                        "Path": "/m/e1.mkv",
                    },
                }
                page = [catalog[i] for i in requested if i in catalog]
                self.reply(200, json.dumps({"Items": page, "TotalRecordCount": len(page)}))
            elif uid.startswith("badjson"):
                self.reply(200, '{"Items": [')
            elif uid.startswith("notobject"):
                self.reply(200, "[1,2,3]")
            elif uid.startswith("huge"):
                self.reply(200, HUGE_BODY)
            elif uid.startswith("repeat"):
                page = [item("id-%03d" % i, uid) for i in range(200)]
                self.reply(200, json.dumps({"Items": page, "TotalRecordCount": 100000}))
            elif uid.startswith("noid"):
                # 200 objects without a usable Id: client must stop after this page instead of
                # treating it as a full page and re-fetching forever.
                page = [{"Name": "no-id"} for _ in range(200)]
                self.reply(200, json.dumps({"Items": page, "TotalRecordCount": 200}))
            elif uid.startswith("types"):
                page = [
                    {
                        "Id": "typed-1",
                        "Name": "typed-1",
                        "Type": "Movie",
                        # JSON numbers with a decimal point are doubles in RapidJSON; bool fields
                        # and numeric overflow paths must still be parsed safely.
                        "IsFavorite": 1.0,
                        "ProductionYear": 1e20,
                        "ParentIndexNumber": 1e20,
                        "RunTimeTicks": 1e20,
                        "CommunityRating": "7.5",
                        "UserData": {
                            "Played": 1.0,
                            "IsFavorite": 1.0,
                            "PlaybackPositionTicks": "12345",
                        },
                    },
                    {
                        "Id": "typed-2",
                        "Name": "typed-2",
                        "Type": "Movie",
                        "IsFavorite": 0.0,
                        "ProductionYear": "2024",
                        "ParentIndexNumber": "bad",
                        "RunTimeTicks": "999999999999999999999999999999",
                        "UserData": {"Played": 0.0, "IsFavorite": 0.0},
                    },
                ]
                self.reply(200, json.dumps({"Items": page, "TotalRecordCount": 2}))
            elif uid.startswith("isofields"):
                page = [
                    {
                        "Id": "iso-strm-top",
                        "Name": "iso-strm-top",
                        "Type": "Movie",
                        # Top-level Path/Container describe the local .strm file; only
                        # MediaSources knows that the resolved stream is an ISO.
                        "Path": "/media/strm/foo.strm",
                        "Container": "strm",
                        "MediaSources": [
                            {
                                "Path": "https://cdn.example.com/foo.iso?sign=abc",
                                "Container": "iso",
                            }
                        ],
                    },
                    {
                        "Id": "iso-query-upper",
                        "Name": "iso-query-upper",
                        "Type": "Movie",
                        "Path": "https://cdn.example.com/bar.ISO?token=1",
                        "Container": "strm",
                    },
                    {
                        "Id": "iso-url-no-suffix",
                        "Name": "iso-url-no-suffix",
                        "Type": "Movie",
                        "Path": "/media/strm/baz.strm",
                        "Container": "strm",
                        "MediaSources": [
                            {
                                "Path": "https://cdn.example.com/raw/12345",
                                "Container": "iso",
                            }
                        ],
                    },
                    {
                        "Id": "iso-local",
                        "Name": "iso-local",
                        "Type": "Movie",
                        "Path": "/media/movies/local.iso",
                        "Container": "iso",
                    },
                    {
                        "Id": "not-iso",
                        "Name": "not-iso",
                        "Type": "Movie",
                        "Path": "/media/strm/normal.strm",
                        "Container": "strm",
                        "MediaSources": [
                            {
                                "Path": "https://cdn.example.com/normal.mkv?sign=abc",
                                "Container": "mkv",
                            }
                        ],
                    },
                ]
                self.reply(200, json.dumps({"Items": page, "TotalRecordCount": len(page)}))
            elif uid.startswith("paged"):
                if start == 0:
                    page = [item("id-%03d" % i, uid) for i in range(200)]
                else:
                    page = [item("id-%03d" % i, uid) for i in range(200, 205)]
                self.reply(200, json.dumps({"Items": page, "TotalRecordCount": 205}))
            else:
                self.reply(200, json.dumps({"Items": [], "TotalRecordCount": 0}))
            return

        if route.endswith("/ScheduledTasks"):
            parts = [p for p in route.split("/") if p]
            mode = parts[-2] if len(parts) >= 2 else ""
            if mode == "running":
                self.reply(
                    200,
                    json.dumps(
                        [
                            {"Key": "OtherTask", "Name": "Other", "State": "Idle"},
                            {
                                "Key": "RefreshLibrary",
                                "Name": "Scan media library",
                                "State": "Running",
                                "CurrentProgressPercentage": 42.7,
                            },
                        ]
                    ),
                )
            elif mode == "items":
                self.reply(
                    200,
                    json.dumps(
                        {
                            "Items": [
                                {
                                    "Key": "RefreshLibrary",
                                    "Name": "Scan media library",
                                    "State": "Idle",
                                    "CurrentProgressPercentage": 100,
                                },
                            ]
                        }
                    ),
                )
            elif mode == "fallback":
                self.reply(
                    200,
                    json.dumps(
                        [
                            {
                                "Key": "OtherTask",
                                "Name": "Scan Media Library",
                                "State": "Cancelling",
                                "CurrentProgressPercentage": 150,
                            },
                        ]
                    ),
                )
            elif mode == "negative":
                self.reply(
                    200,
                    json.dumps(
                        [
                            {
                                "Key": "RefreshLibrary",
                                "Name": "Scan media library",
                                "State": "Idle",
                                "CurrentProgressPercentage": -8,
                            },
                        ]
                    ),
                )
            elif mode == "isrunning":
                self.reply(
                    200,
                    json.dumps(
                        [
                            {
                                "Key": "RefreshLibrary",
                                "Name": "Refresh",
                                "IsRunning": True,
                                "CurrentProgressPercentage": 12.9,
                            },
                        ]
                    ),
                )
            elif mode == "missing":
                self.reply(
                    200, json.dumps([{"Key": "OtherTask", "Name": "Other", "State": "Idle"}])
                )
            elif mode == "badjson":
                self.reply(200, '{"Items": [')
            elif mode == "notarray":
                self.reply(200, '{"foo": 1}')
            else:
                self.reply(200, "[]")
            return

        self.reply(404, "{}")

    def do_POST(self):
        path = self.path
        record("POST " + path)
        parsed = urlparse(path)
        route = parsed.path
        length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(length) if length else b""

        if route.endswith("/Users/AuthenticateByName"):
            payload = json.loads(body.decode("utf-8") or "{}")
            user = payload.get("Username", "")
            if user == "bad":
                self.reply(401, json.dumps({"Message": "invalid"}))
            elif user == "nofields":
                self.reply(200, json.dumps({"User": {"Name": "nofields"}}))
            else:
                self.reply(
                    200,
                    json.dumps(
                        {
                            "AccessToken": "TOKEN-TEST-123",
                            "User": {"Id": "USER-ID-42", "Name": user},
                            "ServerName": "MockEmby",
                            "Version": "4.9.0.0",
                        }
                    ),
                )
            return

        if "/PlaybackInfo" in route:
            item_id = route.split("/Items/", 1)[1].split("/PlaybackInfo", 1)[0]
            if item_id == "local":
                sources = [
                    {
                        "Id": "ms-local",
                        "Path": "/media/movies/local.mkv",
                        "Container": "mkv",
                        "Protocol": "File",
                        "SupportsDirectPlay": True,
                        "SupportsDirectStream": False,
                    }
                ]
            elif item_id == "remote":
                sources = [
                    {
                        "Id": "ms-remote",
                        "Path": "https://cdn.example.com/movie.mkv",
                        "Container": "mp4",
                        "Protocol": "Http",
                        "SupportsDirectPlay": False,
                        "SupportsDirectStream": True,
                    }
                ]
            else:
                sources = []
            self.reply(200, json.dumps({"MediaSources": sources}))
            return

        self.reply(200, "{}")


def main():
    port = int(os.environ.get("EMBY_MOCK_PORT", "0"))
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    print("PORT=%d" % server.server_address[1], flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
