#!/usr/bin/env python3
"""Harness HTTP 测试服务器：覆盖 206 Range / 302 / 无 Range / 慢速断流 / 小文件 5 种响应。
严格对齐 scripts/strm-probe.py 的测试方法，但不修改该脚本。"""

import http.server
import socketserver
import sys
import threading
import time

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 18923
PATTERN = b"FASTVFS-HARNESS-PATTERN-"  # 24 bytes
PAYLOAD = (PATTERN * ((4 * 1024 * 1024) // len(PATTERN) + 1))[: 4 * 1024 * 1024]  # 精确 4MB
BIG_SIZE = 32 * 1024 * 1024
BIG_PAYLOAD = (PATTERN * (BIG_SIZE // len(PATTERN) + 1))[:BIG_SIZE]  # R211 随机读直取测试
# R247: >=64MB 大 ISO 走多连接并行预取；每 256KB 延迟 20ms（约 12.8MB/s/连接）以制造可观测的并发覆盖
LARGE_SIZE = 80 * 1024 * 1024
LARGE_PAYLOAD = (PATTERN * (LARGE_SIZE // len(PATTERN) + 1))[:LARGE_SIZE]
_LARGE_LOCK = threading.Lock()
_LARGE_STATE = {"active": 0, "max": 0}


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def _body(self, path=None):
        if path == "/small.iso":
            return PAYLOAD[: 256 * 1024]
        if path == "/big.iso":
            return BIG_PAYLOAD
        if path in ("/large.iso", "/large.mkv"):
            return LARGE_PAYLOAD
        return PAYLOAD

    def do_HEAD(self):
        path = self.path.split("?", 1)[0]
        if path == "/expired-redirect.iso":
            # Stat 只拿到旧的带签名直链；Worker 首次 GET 会命中 /signed/1.iso 的 403。
            self.send_response(302)
            self.send_header("Location", "http://127.0.0.1:%d/signed/1.iso" % PORT)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        body = self._body(path)
        if path in ("/norange.iso", "/slow.iso"):
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Accept-Ranges", "none")
            self.end_headers()
        else:
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Accept-Ranges", "bytes")
            self.end_headers()

    def _send_range(self, start, end, path=None):
        body = self._body(path)
        data = body[start : end + 1]
        self.send_response(206)
        self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, len(body)))
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Accept-Ranges", "bytes")
        self.end_headers()
        try:
            self.wfile.write(data)
        except BrokenPipeError:
            pass

    def _handle_large_range(self, path_only):
        body = self._body(path_only)
        rng = self.headers.get("Range")
        if not (rng and rng.startswith("bytes=")):
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Accept-Ranges", "bytes")
            self.end_headers()
            return
        spec = rng.split("=", 1)[1].split(",")[0]
        parts = spec.split("-")
        start = int(parts[0]) if parts[0] else 0
        end = min(int(parts[1]), len(body) - 1) if len(parts) > 1 and parts[1] else len(body) - 1
        if start > end:
            self.send_response(416)
            self.send_header("Content-Range", "bytes */%d" % len(body))
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        data = body[start : end + 1]
        with _LARGE_LOCK:
            _LARGE_STATE["active"] += 1
            _LARGE_STATE["max"] = max(_LARGE_STATE["max"], _LARGE_STATE["active"])
        try:
            self.send_response(206)
            self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, len(body)))
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Accept-Ranges", "bytes")
            self.end_headers()
            for off in range(0, len(data), 256 * 1024):
                if off > 0:
                    time.sleep(0.02)
                self.wfile.write(data[off : off + 256 * 1024])
                self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError):
            pass
        finally:
            with _LARGE_LOCK:
                _LARGE_STATE["active"] -= 1

    def do_GET(self):
        path_only = self.path.split("?", 1)[0]
        if path_only in ("/large.iso", "/large.mkv"):
            self._handle_large_range(path_only)
            return
        if path_only == "/stats":
            with _LARGE_LOCK:
                body = ("max_active_large=%d\n" % _LARGE_STATE["max"]).encode("ascii")
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if path_only == "/expired-redirect.iso":
            # 清除旧签名缓存后重新访问原始 URL，应 302 到新鲜的 /signed/2.iso。
            self.send_response(302)
            self.send_header("Location", "http://127.0.0.1:%d/signed/2.iso" % PORT)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if path_only in ("/signed/1.iso", "/always-403.iso"):
            body = b"403 Forbidden - signed url expired"
            self.send_response(403)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            try:
                self.wfile.write(body)
            except BrokenPipeError:
                pass
            return
        if path_only == "/redirect.iso":
            self.send_response(302)
            self.send_header("Location", "http://127.0.0.1:%d/final.iso" % PORT)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        body = self._body(path_only)
        if path_only == "/norange.iso":
            # 不支持 Range：忽略 Range 头，整段 200 返回
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Accept-Ranges", "none")
            self.end_headers()
            try:
                self.wfile.write(body)
            except BrokenPipeError:
                pass
            return
        rng = self.headers.get("Range")
        if path_only in ("/liar200.iso", "/liar206.iso", "/short206.iso"):
            if rng and rng.startswith("bytes="):
                spec = rng.split("=", 1)[1].split(",")[0]
                parts = spec.split("-")
                # 只对带显式结束位置的请求（DownloadRange 尾块/小文件）返回恶意响应；
                # Worker 使用开区间 "bytes=0-" 时仍返回正确 206，避免整条流真的损坏。
                if len(parts) > 1 and parts[1]:
                    start = int(parts[0]) if parts[0] else 0
                    end = min(int(parts[1]), len(body) - 1)
                    req_len = max(1, end - start + 1)
                    if path_only == "/liar200.iso":
                        data = body[:req_len]
                        self.send_response(200)
                        self.send_header("Content-Length", str(len(data)))
                        self.send_header("Accept-Ranges", "bytes")
                        self.end_headers()
                    elif path_only == "/liar206.iso":
                        data = body[:req_len]
                        self.send_response(206)
                        self.send_header(
                            "Content-Range", "bytes 0-%d/%d" % (len(data) - 1, len(body))
                        )
                        self.send_header("Content-Length", str(len(data)))
                        self.send_header("Accept-Ranges", "bytes")
                        self.end_headers()
                    else:  # /short206.iso: 头部声明完整区间，但正文只发一半
                        data = body[: max(1, req_len // 2)]
                        self.send_response(206)
                        self.send_header(
                            "Content-Range", "bytes %d-%d/%d" % (start, end, len(body))
                        )
                        self.send_header("Content-Length", str(len(data)))
                        self.send_header("Accept-Ranges", "bytes")
                        self.end_headers()
                    try:
                        self.wfile.write(data)
                    except BrokenPipeError:
                        pass
                    return
        if path_only == "/capped.iso":
            if rng and rng.startswith("bytes="):
                spec = rng.split("=", 1)[1].split(",")[0]
                parts = spec.split("-")
                start = int(parts[0]) if parts[0] else 0
                if len(parts) > 1 and parts[1]:
                    end = min(int(parts[1]), len(body) - 1)
                else:
                    # Worker 开区间请求每次只返回 1MB（模拟 CDN 单次 206 上限）
                    end = min(start + 1024 * 1024 - 1, len(body) - 1)
                if start <= end:
                    self._send_range(start, end, path_only)
                    return
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Accept-Ranges", "bytes")
            self.end_headers()
            try:
                self.wfile.write(body)
            except BrokenPipeError:
                pass
            return
        if path_only == "/slow.iso":
            rng = self.headers.get("Range")
            if rng and rng.startswith("bytes="):
                start = int(rng.split("=")[1].split("-")[0])
                end = min(start + 65535, len(body) - 1)
                chunk = body[start : end + 1]
                self.send_response(206)
                self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, len(body)))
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
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Accept-Ranges", "bytes")
                self.end_headers()
                for i in range(0, len(body), 8192):
                    try:
                        self.wfile.write(body[i : i + 8192])
                    except BrokenPipeError:
                        return
                    time.sleep(0.05)
            return
        # R211 /big.iso：显式区间（直取块）立即返回；开区间（Worker 顺序流）限速，
        # 保证测试能在 Worker 尚未追到远端块时发起随机读，验证“随机直取不打断 Worker”。
        if path_only == "/big.iso":
            rng = self.headers.get("Range")
            if rng and rng.startswith("bytes="):
                spec = rng.split("=", 1)[1].split(",")[0]
                parts = spec.split("-")
                start = int(parts[0]) if parts[0] else 0
                has_end = len(parts) > 1 and parts[1] != ""
                end = min(int(parts[1]), len(BIG_PAYLOAD) - 1) if has_end else len(BIG_PAYLOAD) - 1
                if start > end:
                    self.send_response(416)
                    self.send_header("Content-Range", "bytes */%d" % len(BIG_PAYLOAD))
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                    return
                data = BIG_PAYLOAD[start : end + 1]
                self.send_response(206)
                self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, len(BIG_PAYLOAD)))
                self.send_header("Content-Length", str(len(data)))
                self.send_header("Accept-Ranges", "bytes")
                self.end_headers()
                try:
                    if has_end:
                        self.wfile.write(data)
                    else:
                        for off in range(0, len(data), 256 * 1024):
                            self.wfile.write(data[off : off + 256 * 1024])
                            self.wfile.flush()
                            time.sleep(0.06)
                except (BrokenPipeError, ConnectionResetError):
                    pass
                return
        # final.iso / small.iso / 默认：标准 206 Range 支持
        rng = self.headers.get("Range")
        if rng and rng.startswith("bytes="):
            spec = rng.split("=", 1)[1]
            if "," in spec:
                spec = spec.split(",")[0]
            parts = spec.split("-")
            start = int(parts[0]) if parts[0] else 0
            end = int(parts[1]) if len(parts) > 1 and parts[1] else len(body) - 1
            end = min(end, len(body) - 1)
            if start > end:
                self.send_response(416)
                self.send_header("Content-Range", "bytes */%d" % len(body))
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            self._send_range(start, end, path_only)
        else:
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Accept-Ranges", "bytes")
            self.end_headers()
            try:
                self.wfile.write(body)
            except BrokenPipeError:
                pass


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    srv = Server(("127.0.0.1", PORT), Handler)
    print("READY %d" % PORT, flush=True)
    srv.serve_forever()
