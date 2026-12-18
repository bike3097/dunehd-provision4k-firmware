#!/usr/bin/env python3
"""Harness HTTP 测试服务器：覆盖 302/206 Range/无 Range/慢速断流 4 种响应。
严格对齐 scripts/strm-probe.py 的测试方法，但不修改该脚本。"""

import http.server
import socketserver
import sys
import time

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 18923
PATTERN = b"FASTVFS-HARNESS-PATTERN-"  # 24 bytes
PAYLOAD = (PATTERN * ((4 * 1024 * 1024) // len(PATTERN) + 1))[: 4 * 1024 * 1024]  # 精确 4MB


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def _body(self):
        return PAYLOAD

    def do_HEAD(self):
        path = self.path.split("?", 1)[0]
        if path in ("/norange.iso", "/slow.iso"):
            self.send_response(200)
            self.send_header("Content-Length", str(len(self._body())))
            self.send_header("Accept-Ranges", "none")
            self.end_headers()
        else:
            self.send_response(200)
            self.send_header("Content-Length", str(len(self._body())))
            self.send_header("Accept-Ranges", "bytes")
            self.end_headers()

    def _send_range(self, start, end):
        data = self._body()[start : end + 1]
        self.send_response(206)
        self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, len(self._body())))
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Accept-Ranges", "bytes")
        self.end_headers()
        try:
            self.wfile.write(data)
        except BrokenPipeError:
            pass

    def do_GET(self):
        path_only = self.path.split("?", 1)[0]
        if path_only == "/redirect.iso":
            self.send_response(302)
            self.send_header("Location", "http://127.0.0.1:%d/final.iso" % PORT)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if path_only == "/norange.iso":
            # 不支持 Range：忽略 Range 头，整段 200 返回
            data = self._body()
            self.send_response(200)
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Accept-Ranges", "none")
            self.end_headers()
            try:
                self.wfile.write(data)
            except BrokenPipeError:
                pass
            return
        if path_only == "/slow.iso":
            rng = self.headers.get("Range")
            if rng and rng.startswith("bytes="):
                start = int(rng.split("=")[1].split("-")[0])
                end = min(start + 65535, len(self._body()) - 1)
                chunk = self._body()[start : end + 1]
                self.send_response(206)
                self.send_header(
                    "Content-Range", "bytes %d-%d/%d" % (start, end, len(self._body()))
                )
                self.send_header("Content-Length", str(len(chunk)))
                self.send_header("Accept-Ranges", "bytes")
                self.end_headers()
                for i in range(0, len(chunk), 8192):
                    try:
                        self.wfile.write(chunk[i : i + 8192])
                        self.wfile.flush()
                    except BrokenPipeError:
                        return
                    time.sleep(0.05)
            else:
                data = self._body()
                self.send_response(200)
                self.send_header("Content-Length", str(len(data)))
                self.send_header("Accept-Ranges", "bytes")
                self.end_headers()
                for i in range(0, len(data), 8192):
                    try:
                        self.wfile.write(data[i : i + 8192])
                    except BrokenPipeError:
                        return
                    time.sleep(0.05)
            return
        # final.iso / 默认：标准 206 Range 支持
        rng = self.headers.get("Range")
        if rng and rng.startswith("bytes="):
            spec = rng.split("=", 1)[1]
            if "," in spec:
                spec = spec.split(",")[0]
            parts = spec.split("-")
            start = int(parts[0]) if parts[0] else 0
            end = int(parts[1]) if len(parts) > 1 and parts[1] else len(self._body()) - 1
            end = min(end, len(self._body()) - 1)
            if start > end:
                self.send_response(416)
                self.send_header("Content-Range", "bytes */%d" % len(self._body()))
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            self._send_range(start, end)
        else:
            data = self._body()
            self.send_response(200)
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Accept-Ranges", "bytes")
            self.end_headers()
            try:
                self.wfile.write(data)
            except BrokenPipeError:
                pass


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    srv = Server(("127.0.0.1", PORT), Handler)
    print("READY %d" % PORT, flush=True)
    srv.serve_forever()
