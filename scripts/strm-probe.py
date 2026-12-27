#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# [Aurora4Pro R73] strm / 302 / ISO 起播链路探针
#
# 用途：把"起播慢"拆成可量化的几段，而不是靠感觉。
#       Kodi 内部计时混杂了 UI、解码器初始化、UDF 展开，本机日志里也只看到
#       "GetDirectory udf:// 16 秒"这种结果，看不到时间花在哪一跳。
#       本脚本绕开 Kodi，直接从盒子出发走一遍同样的网络路径，逐跳计时。
#
# 为什么不用 HEAD 探测：实机日志里 FastVFS 的 HEAD 探测被上游回 403
#   （FastVFS: Stat Failed. HTTP=403），HEAD 在很多 CDN/反代上是被禁的。
#   这里改用 GET + Range: bytes=0-0，只要服务器支持 Range 就等价且更可靠。
#
# 用法：
#   python3 strm-probe.py /storage/movies/xxx.strm      # 直接读 .strm 里的 URL
#   python3 strm-probe.py "http://nas:8080/a.iso"       # 或直接给 URL
#   python3 strm-probe.py URL --range 8388608           # 采样 8 MB（默认 2 MB）
#   python3 strm-probe.py URL --timeout 20
#
# 输出（示例）：
#   [1] 跳转链
#       hop0  200  ...  0.012s  <- 直接命中
#       hop0  302  ...  0.031s  Location: http://...
#       hop1  200  ...  0.408s  <- 最终
#   [2] 最终响应头      Accept-Ranges / Content-Length / Content-Type / Server
#   [3] 首字节(TTFB)    0.408s
#   [4] 读 2.0 MB        0.930s  ->  2.15 MB/s
#
# 判读：
#   TTFB 大而吞吐高      -> 建连/302 跳转/鉴权慢，与缓存无关，关缓存也没用
#   TTFB 小而吞吐低      -> 带宽真不够，这时候需要的是缓存（别关）
#   Accept-Ranges: none  -> ISO 随机读没法做，UDF 展开会退化成整段下载
#   Content-Length 缺失  -> 播放器无法算总时长，起播判定会被拖到最后

import os
import socket
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

# [R74] 默认 8MB：实机实测 2MB 样本只测出 3.04 MB/s，同一个 URL 换成 20MB
# 样本是 13.7 MB/s —— 差 4.5 倍，全是 TCP 慢启动吃掉的。样本太小会得出
# "带宽不够"的错误结论，进而做出错误的调优决定（比如白开缓存）。
MIN_TRUSTED_SAMPLE = 8 * 1024 * 1024
DEFAULT_RANGE = MIN_TRUSTED_SAMPLE  # 默认采样量同“可信样本”下限，避免重复魔数
MAX_HOPS = 6
UA = "strm-probe/1.0 (Kodi/21 CoreELEC)"


class NoRedirect(urllib.request.HTTPRedirectHandler):
    """手动跟跳转，才能逐跳计时；urllib 默认会自动跟完，时间就混成一段。"""

    def redirect_request(self, _req, _fp, _code, _msg, _headers, _newurl):
        return None


def read_url_arg(arg):
    """参数是 .strm 文件就读第一行 URL（Kodi 也是只认第一行）。"""
    if os.path.isfile(arg) and arg.lower().endswith(".strm"):
        with open(arg, encoding="utf-8", errors="replace") as fh:
            for line in fh:
                line = line.strip()
                if line and not line.startswith("#"):
                    return line, arg
        raise SystemExit("strm 文件是空的: %s" % arg)
    return arg, None


def fmt_t(sec):
    return "%.3fs" % sec


def fmt_size(n):
    if n >= 1024 * 1024:
        return "%.1f MB" % (n / 1024.0 / 1024.0)
    if n >= 1024:
        return "%.1f KB" % (n / 1024.0)
    return "%d B" % n


def probe(url, want, timeout):
    opener = urllib.request.build_opener(NoRedirect)
    cur = url
    hops = []
    resp = None

    print("[1] 跳转链")
    for i in range(MAX_HOPS):
        req = urllib.request.Request(
            cur,
            headers={
                "User-Agent": UA,
                "Range": "bytes=0-0",
                "Accept": "*/*",
            },
        )
        t0 = time.perf_counter()
        try:
            resp = opener.open(req, timeout=timeout)
        except urllib.error.HTTPError as exc:
            ttfb = time.perf_counter() - t0
            code = exc.code
            loc = exc.headers.get("Location")
            hops.append((i, code, ttfb, cur, loc))
            print("    hop%d  %3d  %s  %s" % (i, code, fmt_t(ttfb), cur))
            if code in (301, 302, 303, 307, 308) and loc:
                print("            -> %s" % loc)
                cur = urllib.parse.urljoin(cur, loc)
                try:
                    exc.close()
                except OSError:
                    pass
                continue
            # 403/404 等：不再往下走，但把状态留给调用方判读
            return hops, None, cur, exc
        except (urllib.error.URLError, socket.timeout) as exc:
            ttfb = time.perf_counter() - t0
            hops.append((i, "ERR", ttfb, cur, None))
            print("    hop%d  ERR  %s  %s  (%s)" % (i, fmt_t(ttfb), cur, exc))
            return hops, None, cur, exc

        ttfb = time.perf_counter() - t0
        hops.append((i, resp.status if hasattr(resp, "status") else resp.code, ttfb, cur, None))
        print(
            "    hop%d  %3d  %s  %s"
            % (
                i,
                resp.status if hasattr(resp, "status") else resp.code,
                fmt_t(ttfb),
                cur,
            )
        )
        break

    if resp is None:
        if hops:
            return hops, None, cur, "重定向次数超过上限（MAX_HOPS=%d）" % MAX_HOPS
        return hops, None, cur, "没有收到任何响应"

    h = resp.headers
    try:
        resp.close()
    except OSError:
        pass
    print()
    print("[2] 最终响应头（取自 Range: bytes=0-0 的探测响应）")
    for k in ("Accept-Ranges", "Content-Type", "Content-Range", "Server"):
        print("    %-16s %s" % (k + ":", h.get(k, "（缺失）")))
    # 源总大小只能从 Content-Range 的 "/总长" 拿；Content-Length 是本次 Range 的长度
    cr = h.get("Content-Range") or ""
    total = cr.rsplit("/", 1)[-1] if "/" in cr else None
    if total and total.isdigit():
        print(
            "    %-16s %s（由 Content-Range 反推的源总大小）" % ("源总大小:", fmt_size(int(total)))
        )
    else:
        print("    %-16s %s" % ("源总大小:", "未知（服务器未给 Content-Range）"))

    ttfb_final = hops[-1][2]
    print()
    print("[3] 首字节 TTFB  %s" % fmt_t(ttfb_final))
    print("    注意：只统计「发出请求 -> 收到响应头」，不含 DNS 之前的系统唤醒。")

    # 第二段请求：真正读一段数据量吞吐。不能复用上面那只读到 1 字节的响应。
    print()
    print("[4] 采样读取 %s（独立请求，Range: bytes=0-%d）" % (fmt_size(want), want - 1))
    req2 = urllib.request.Request(
        cur,
        headers={
            "User-Agent": UA,
            "Range": "bytes=0-%d" % (want - 1),
            "Accept": "*/*",
        },
    )
    got = 0
    dt = 0.0
    ttfb2 = 0.0
    try:
        t0 = time.perf_counter()
        with urllib.request.urlopen(req2, timeout=timeout) as r2:
            ttfb2 = time.perf_counter() - t0
            t1 = time.perf_counter()
            while got < want:
                chunk = r2.read(min(262144, want - got))
                if not chunk:
                    break
                got += len(chunk)
            dt = time.perf_counter() - t1
    except (socket.timeout, urllib.error.URLError, urllib.error.HTTPError) as exc:
        print("    读取出错: %s（已读 %s）" % (exc, fmt_size(got)))

    if dt > 0 and got:
        mbps = got / 1024.0 / 1024.0 / dt
        print("    建连 %.3fs，随后 %s / %.3fs -> %.2f MB/s" % (ttfb2, fmt_size(got), dt, mbps))
        if want < MIN_TRUSTED_SAMPLE:
            print(
                "    注意：样本只有 %s（< %s），TCP 慢启动还没跑完，"
                "这个速度多半被低估。判带宽请用 --range %d。"
                % (fmt_size(want), fmt_size(MIN_TRUSTED_SAMPLE), MIN_TRUSTED_SAMPLE)
            )
        if got < want:
            # 短读说明连接提前结束或服务器只给了一段，此时吞吐数字不可当带宽看
            print(
                "    注意：只读到 %s，不足请求的 %s——服务器截断了响应，"
                "这个吞吐不能当带宽用。" % (fmt_size(got), fmt_size(want))
            )
        else:
            # 按 80 Mbit/s 的 4K 蓝光原盘估一下够不够
            need = 80 / 8.0
            print(
                "    对照：4K 原盘约 80 Mbit/s = %.1f MB/s，当前 %s"
                % (need, "够" if mbps >= need else "不够（会卡）")
            )
    else:
        print("    没读到数据（服务器可能拒绝了 Range 或返回了空体）")
    return hops, resp.headers, cur, None


def main():
    args = sys.argv[1:]
    if not args or args[0] in ("-h", "--help"):
        print(__doc__)
        return 0
    want = DEFAULT_RANGE
    timeout = 15.0
    if "--range" in args:
        i = args.index("--range")
        try:
            want = int(args[i + 1])
        except (IndexError, ValueError):
            print("--range 需要字节数", file=sys.stderr)
            return 2
        del args[i : i + 2]
    if "--timeout" in args:
        i = args.index("--timeout")
        try:
            timeout = float(args[i + 1])
        except (IndexError, ValueError):
            print("--timeout 需要秒数", file=sys.stderr)
            return 2
        del args[i : i + 2]
    if not args:
        print("缺少 URL", file=sys.stderr)
        return 2

    url, src = read_url_arg(args[0])
    print("目标: %s" % url)
    if src:
        print("来源: %s" % src)
    print()

    hops, headers, final_url, err = probe(url, want, timeout)

    print()
    print("[5] 判读")
    if final_url and final_url != url:
        print("    跳转后的真实地址: %s" % final_url)
        print("    （链越长，每跳都要重走一次 TCP+TLS，起播会被成倍放大）")
    if err is not None:
        if isinstance(err, str):
            print("    错误: %s" % err)
        print("    请求没走通，先解决连通性/鉴权，再谈起播速度。")
        return 1
    if not hops:
        print("    没有任何响应。")
        return 1
    redirects = [x for x in hops if x[1] in (301, 302, 303, 307, 308)]
    if redirects:
        hops_time = fmt_t(sum(x[2] for x in redirects))
        print(
            f"    有 {len(redirects)} 次跳转，累计 {hops_time}。strm+302 的起播时间至少包含这一段。"
        )
    else:
        print("    没有跳转，直连。")
    if headers is not None:
        ar = (headers.get("Accept-Ranges") or "").lower()
        if ar in ("bytes", ""):
            if ar != "bytes":
                print("    服务器没报 Accept-Ranges —— ISO 随机读可能退化为整段下载，")
                print("    这才是 UDF 展开要 16 秒的常见原因，跟缓存无关。")
        cl = headers.get("Content-Range")
        if not cl and redirects:
            print("    没有 Content-Range：ISO 场景下播放器算不出源总大小，")
            print("    进度条和时长会异常，起播判定也可能被拖到最后。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
