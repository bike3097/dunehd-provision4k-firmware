#include "FastCurlFile.h"
#include "StreamFast/FastVFSCompat.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include <unistd.h>
#include <climits>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>

static int g_pass = 0, g_fail = 0;
#define CHECK(cond, ...) do { if (cond) { printf("  [PASS] "); printf(__VA_ARGS__); printf("\n"); ++g_pass; } else { printf("  [FAIL] "); printf(__VA_ARGS__); printf("\n"); ++g_fail; } } while(0)

static std::string base() {
  const char* env = getenv("FASTVFS_HARNESS_PORT");
  return std::string("http://127.0.0.1:") + (env && *env ? env : "18923");
}
static int fetch_large_max_active() {
  const char* env = getenv("FASTVFS_HARNESS_PORT");
  const int port = (env && *env) ? atoi(env) : 18923;
  const int fd = socket(AF_INET, SOCK_STREAM, 0);
  if (fd < 0) return -1;
  sockaddr_in addr{};
  addr.sin_family = AF_INET;
  addr.sin_port = htons((uint16_t)port);
  addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  if (connect(fd, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) != 0) { close(fd); return -1; }
  const char req[] = "GET /stats HTTP/1.0\r\nHost: localhost\r\n\r\n";
  if (send(fd, req, sizeof(req) - 1, 0) < 0) { close(fd); return -1; }
  std::string body;
  char buf[1024];
  for (;;) {
    ssize_t n = recv(fd, buf, sizeof(buf), 0);
    if (n <= 0) break;
    body.append(buf, (size_t)n);
  }
  close(fd);
  const size_t pos = body.find("max_active_large=");
  if (pos == std::string::npos) return -1;
  return atoi(body.c_str() + pos + strlen("max_active_large="));
}
static std::vector<uint8_t> expected(size_t total) {
  std::vector<uint8_t> v(total);
  const char* pat = "FASTVFS-HARNESS-PATTERN-";
  size_t plen = strlen(pat);
  for (size_t i = 0; i < total; ++i) v[i] = (uint8_t)pat[i % plen];
  return v;
}

int main() {
  printf("=== 内置 VFS 原生层测试 ===\n");
  // IsEligible
  CHECK(CFastCurlFile::IsEligible(CURL("http://host/movie.mkv?token=abc")), "IsEligible: mkv + query 命中");
  CHECK(CFastCurlFile::IsEligible(CURL("https://host/movie.iso|auth=basic")), "IsEligible: iso + |选项 命中");
  CHECK(CFastCurlFile::IsEligible(CURL("http://host/emby/videos/123/stream?api_key=x")), "IsEligible: Emby 视频流命中");
  CHECK(CFastCurlFile::IsEligible(CURL("http://127.0.0.1:8096/BDMV/index.bdmv")), "IsEligible: ISO 虚拟目录命中");
  CHECK(!CFastCurlFile::IsEligible(CURL("http://host/images/poster.jpg")), "IsEligible: 海报拒绝");
  CHECK(!CFastCurlFile::IsEligible(CURL("http://host/api/item.json?x=1")), "IsEligible: JSON 拒绝");
  CHECK(!CFastCurlFile::IsEligible(CURL("ftp://host/movie.mkv")), "IsEligible: 非 HTTP 协议拒绝");
  CHECK(!CFastCurlFile::IsEligible(CURL("smb://nas/movie.mkv")), "IsEligible: SMB NAS 不进入 FastVFS");
  CHECK(!CFastCurlFile::IsEligible(CURL("nfs://nas/movie.iso")), "IsEligible: NFS NAS 不进入 FastVFS");
  CHECK(!CFastCurlFile::IsEligible(CURL("http://host/notes.txt")), "IsEligible: 非媒体拒绝");

  // Open/Read/Seek/Close + 延迟会话复用
  fvtest::Clear();
  CFastCurlFile f;
  CURL url(base() + "/final.iso");
  CHECK(f.Open(url), "CFastCurlFile::Open(final.iso)");
  CHECK(f.GetLength() == 4 * 1024 * 1024, "GetLength == 4MB");
  CHECK(f.GetChunkSize() == 256 * 1024, "GetChunkSize == 256KB");
  CHECK(f.IoControl(XFILE::IOCTRL_SEEK_POSSIBLE, nullptr) == 1, "IoControl SEEK_POSSIBLE == 1");
  auto exp = expected(4 * 1024 * 1024);
  std::vector<uint8_t> out(65536);
  ssize_t n = f.Read(out.data(), out.size());
  bool ok = n == (ssize_t)out.size();
  for (ssize_t i = 0; ok && i < n; ++i) if (out[i] != exp[i]) ok = false;
  CHECK(ok, "Read 首段内容正确");
  CHECK(f.Seek(2 * 1024 * 1024, SEEK_SET) == 2 * 1024 * 1024, "Seek 2MB");
  n = f.Read(out.data(), out.size());
  ok = n == (ssize_t)out.size();
  for (ssize_t i = 0; ok && i < n; ++i) if (out[i] != exp[2 * 1024 * 1024 + i]) ok = false;
  CHECK(ok, "Seek 后 Read 内容正确");
  f.Close();
  // 1.5s 窗口内同 URL 重开应走 DeferredSessions::Take + ResetForReuse
  CFastCurlFile f2;
  CHECK(f2.Open(url), "延迟关闭后同 URL 重开成功");
  CHECK(f2.GetPosition() == 0, "复用时位置重置为 0");
  n = f2.Read(out.data(), out.size());
  ok = n == (ssize_t)out.size();
  for (ssize_t i = 0; ok && i < n; ++i) if (out[i] != exp[i]) ok = false;
  CHECK(ok, "复用会话首读内容正确");
  struct __stat64 st{};
  CHECK(f2.Stat(url, &st) == 0 && st.st_size == 4 * 1024 * 1024, "已打开实例 Stat 返回长度");
  f2.Close();
  usleep(1700000); // 等 DeferredSessions 过期清理线程回收旧 buffer
  CFastCurlFile f3;
  CHECK(f3.Open(url), "延迟会话过期后重新打开成功");
  n = f3.Read(out.data(), out.size());
  ok = n == (ssize_t)out.size();
  for (ssize_t i = 0; ok && i < n; ++i) if (out[i] != exp[i]) ok = false;
  CHECK(ok, "过期重开首读内容正确");
  f3.Close();

  // Range 响应校验回归：服务器对显式区间请求返回 200 前缀 / 错误起点 206 / 短读 206，
  // 旧实现会把错误数据写进 LRU 尾块，随后 Seek 3MB 读到错位或 0 字节。
  auto check_range_guard = [&](const char* path, const char* label) {
    CFastCurlFile g;
    CURL gurl(base() + path);
    CHECK(g.Open(gurl), "%s Open", label);
    std::vector<uint8_t> gbuf(65536);
    ssize_t gn = g.Read(gbuf.data(), gbuf.size());
    bool gok = gn == (ssize_t)gbuf.size();
    for (ssize_t i = 0; gok && i < gn; ++i) if (gbuf[i] != exp[i]) gok = false;
    CHECK(gok, "%s 首段内容正确", label);
    CHECK(g.Seek(3 * 1024 * 1024, SEEK_SET) == 3 * 1024 * 1024, "%s Seek 3MB", label);
    gn = g.Read(gbuf.data(), gbuf.size());
    gok = gn == (ssize_t)gbuf.size();
    for (ssize_t i = 0; gok && i < gn; ++i)
      if (gbuf[i] != exp[3 * 1024 * 1024 + i]) gok = false;
    CHECK(gok, "%s 错误 Range 响应未污染 LRU（3MB 内容正确）", label);
    g.Close();
  };
  check_range_guard("/liar200.iso", "HTTP200忽略Range");
  check_range_guard("/liar206.iso", "HTTP206起点错误");
  check_range_guard("/short206.iso", "HTTP206短读");

  // CDN 把单个开区间 206 截到 1MB 后正常结束：Worker 必须继续拉下一段，
  // 不能把第一次 206 结束当作整个文件 EOF（否则 ISO 后续块读不到）。
  {
    CFastCurlFile fc;
    CURL curl(base() + "/capped.iso");
    CHECK(fc.Open(curl), "CDN capped 206 Open");
    std::vector<uint8_t> cbuf(65536);
    ssize_t cn = fc.Read(cbuf.data(), cbuf.size());
    CHECK(cn == (ssize_t)cbuf.size() && cbuf[0] == exp[0], "CDN capped 206 首段内容正确");
    CHECK(fc.Seek(1536 * 1024, SEEK_SET) == 1536 * 1024, "CDN capped 206 Seek 1.5MB");
    cn = fc.Read(cbuf.data(), cbuf.size());
    bool cok = cn == (ssize_t)cbuf.size();
    for (ssize_t i = 0; cok && i < cn; ++i)
      if (cbuf[i] != exp[1536 * 1024 + i]) cok = false;
    CHECK(cok, "CDN capped 206 跨段读取内容正确");
    fc.Close();
  }

  // 302 签名直链过期 403：必须清掉缓存的旧 effective URL，回原始 URL 重新 302 刷新签名。
  {
    CFastCurlFile fe;
    CURL curl(base() + "/expired-redirect.iso");
    CHECK(fe.Open(curl), "过期签名直链 Open 成功");
    std::vector<uint8_t> ebuf(65536);
    ssize_t en = fe.Read(ebuf.data(), ebuf.size());
    bool eok = en == (ssize_t)ebuf.size();
    for (ssize_t i = 0; eok && i < en; ++i)
      if (ebuf[i] != exp[i]) eok = false;
    CHECK(eok, "旧签名 403 后刷新原始 URL 重试并读出正确数据");
    CHECK(fe.Seek(3 * 1024 * 1024, SEEK_SET) == 3 * 1024 * 1024, "过期刷新后 Seek 3MB");
    en = fe.Read(ebuf.data(), ebuf.size());
    eok = en == (ssize_t)ebuf.size();
    for (ssize_t i = 0; eok && i < en; ++i)
      if (ebuf[i] != exp[3 * 1024 * 1024 + i]) eok = false;
    CHECK(eok, "刷新后的新签名地址可继续 Seek 读取");
    fe.Close();
  }
  {
    CFastCurlFile f403;
    CURL curl(base() + "/always-403.iso");
    CHECK(f403.Open(curl), "持续 403 端点 Open 成功");
    std::vector<uint8_t> b403(4096);
    ssize_t n403 = f403.Read(b403.data(), b403.size());
    CHECK(n403 < 0, "持续 403 达重试上限后 Read 返回错误（不挂起）: n=%zd", n403);
    f403.Close();
  }

  // R211: MKV 仍保留首读尾块预取（cues/index 常在尾部）；ISO 改走 direct-range 后不再预取尾块。
  {
    CFastCurlFile fm;
    CURL curl(base() + "/final.mkv");
    CHECK(fm.Open(curl), "MKV Open(final.mkv) 成功");
    std::vector<uint8_t> mbuf(65536);
    ssize_t mn = fm.Read(mbuf.data(), mbuf.size());
    bool mok = mn == (ssize_t)mbuf.size();
    for (ssize_t i = 0; mok && i < mn; ++i) if (mbuf[i] != exp[i]) mok = false;
    CHECK(mok, "MKV 首段读取内容正确（尾块预取路径保留）");
    fm.Close();
  }

  // R211: ISO 顺序读启动 Worker 后，远端随机块直取不能触发 worker reset（不打断预读）。
  {
    CFastCurlFile fb;
    CURL curl(base() + "/big.iso");
    CHECK(fb.Open(curl), "R211 32MB big.iso Open");
    std::vector<uint8_t> b0(65536);
    ssize_t nb0 = fb.Read(b0.data(), b0.size());
    CHECK(nb0 == (ssize_t)b0.size() && b0[0] == exp[0], "R211 big.iso 首块直取正确");
    CHECK(fb.Seek(2 * 1024 * 1024, SEEK_SET) == 2 * 1024 * 1024, "R211 Seek 2MB（相邻块启动 Worker）");
    ssize_t nb1 = fb.Read(b0.data(), b0.size());
    CHECK(nb1 == (ssize_t)b0.size() && b0[0] == exp[2 * 1024 * 1024], "R211 相邻块走 Worker 内容正确");
    CHECK(fb.Seek(24 * 1024 * 1024, SEEK_SET) == 24 * 1024 * 1024, "R211 Seek 24MB（远端随机块）");
    ssize_t nb2 = fb.Read(b0.data(), b0.size());
    bool bok = nb2 == (ssize_t)b0.size();
    for (ssize_t i = 0; bok && i < nb2; ++i) if (b0[i] != exp[(24 * 1024 * 1024 + i) % exp.size()]) bok = false;
    CHECK(bok, "R211 远端随机块直取内容正确（不打断顺序 Worker）");
    fb.Close();
  }

  // R247: >=64MB ISO 顺序读走 4 连接并行预取（4MB Range 分块直接写 LRU）；seek 重定位后内容一致
  {
    const size_t large_bytes = 80 * 1024 * 1024;
    CFastCurlFile fl;
    CURL lcurl(base() + "/large.iso");
    CHECK(fl.Open(lcurl), "R247 large.iso(80MB) Open");
    CHECK(fl.GetLength() == (int64_t)large_bytes, "R247 large.iso GetLength == 80MB");
    std::vector<uint8_t> lb(256 * 1024);
    const char* kPat = "FASTVFS-HARNESS-PATTERN-";
    const size_t kPatLen = strlen(kPat);
    bool seq_ok = true;
    for (size_t off = 0; off < 24 * 1024 * 1024; off += lb.size()) {
      ssize_t rn = fl.Read(lb.data(), lb.size());
      if (rn != (ssize_t)lb.size()) { seq_ok = false; break; }
      for (size_t i = 0; i < lb.size(); ++i)
        if (lb[i] != (uint8_t)kPat[(off + i) % kPatLen]) { seq_ok = false; break; }
      if (!seq_ok) break;
    }
    CHECK(seq_ok, "R247 large.iso 顺序读 24MB（触发多连接并行预取）内容正确");
    const size_t seek_off = 64 * 1024 * 1024;
    CHECK(fl.Seek((int64_t)seek_off, SEEK_SET) == (int64_t)seek_off, "R247 Seek 64MB 重定位预取窗口");
    bool seek_ok = true;
    for (int k = 0; k < 2; ++k) {
      const size_t off = seek_off + (size_t)k * lb.size();
      ssize_t rn = fl.Read(lb.data(), lb.size());
      if (rn != (ssize_t)lb.size()) { seek_ok = false; break; }
      for (size_t i = 0; i < lb.size(); ++i)
        if (lb[i] != (uint8_t)kPat[(off + i) % kPatLen]) { seek_ok = false; break; }
    }
    CHECK(seek_ok, "R247 64MB 处读取内容正确");
    const size_t back_off = 8 * 1024 * 1024;
    CHECK(fl.Seek((int64_t)back_off, SEEK_SET) == (int64_t)back_off, "R247 回退 Seek 8MB");
    ssize_t bn = fl.Read(lb.data(), lb.size());
    bool back_ok = bn == (ssize_t)lb.size();
    for (size_t i = 0; back_ok && i < lb.size(); ++i)
      if (lb[i] != (uint8_t)kPat[(back_off + i) % kPatLen]) back_ok = false;
    CHECK(back_ok, "R247 回退读取内容正确");
    fl.Close();
    const int max_active = fetch_large_max_active();
    CHECK(max_active >= 2, "R247 服务器观测到并行 Range 连接（max_active=%d）", max_active);
  }

  // R248: 大 MKV 同样启用多连接并行预取（不再只限 ISO）
  {
    const size_t mkv_read = 12 * 1024 * 1024;
    CFastCurlFile fl;
    CURL lcurl(base() + "/large.mkv");
    CHECK(fl.Open(lcurl), "R248 large.mkv(80MB) Open");
    CHECK(fl.GetLength() == (int64_t)(80 * 1024 * 1024), "R248 large.mkv GetLength == 80MB");
    std::vector<uint8_t> mb(256 * 1024);
    const char* kPat = "FASTVFS-HARNESS-PATTERN-";
    const size_t kPatLen = strlen(kPat);
    bool mkv_ok = true;
    for (size_t off = 0; off < mkv_read; off += mb.size()) {
      ssize_t rn = fl.Read(mb.data(), mb.size());
      if (rn != (ssize_t)mb.size()) { mkv_ok = false; break; }
      for (size_t i = 0; i < mb.size(); ++i)
        if (mb[i] != (uint8_t)kPat[(off + i) % kPatLen]) { mkv_ok = false; break; }
      if (!mkv_ok) break;
    }
    CHECK(mkv_ok, "R248 large.mkv 顺序读 12MB（触发并行预取）内容正确");
    fl.Close();
  }

  usleep(1700000); // 等 DeferredSessions 过期，收集各会话 close summary
  bool info_opened = false, info_lru = false, info_tail = false, info_summary = false;
  bool big_lazy_worker = false, big_no_reset_direct = false;
  bool info_iso_direct = false, info_direct_fill = false, info_direct_summary = false;
  bool info_prefetch_active = false, info_prefetch_stats = false, info_prefetch_reseek = false;
  bool info_prefetch_mkv = false, info_prefetch_mkv_stats = false;
  bool warn_range_guard = false;
  bool warn_403_retry = false;
  bool warn_403_limit = false;
  for (const auto& kv : fvtest::Snapshot()) {
    const std::string& m = kv.second;
    if (kv.first == LOGINFO) {
      if (m.find("FastVFS: opened size=") != std::string::npos) info_opened = true;
      if (m.find("/big.iso") != std::string::npos && m.find("worker start pos=2097152") != std::string::npos)
        big_lazy_worker = true;
      if (m.find("/big.iso") != std::string::npos && m.find("summary reads=") != std::string::npos &&
          m.find("resets=0") != std::string::npos && m.find("direct=2") != std::string::npos)
        big_no_reset_direct = true;
      if (m.find("FastVFS: LRU first hit") != std::string::npos) info_lru = true;
      if (m.find("FastVFS: tail prefetch ok") != std::string::npos) info_tail = true;
      if (m.find("summary reads=") != std::string::npos) info_summary = true;
      if (m.find("FastVFS: ISO direct-range mode active") != std::string::npos) info_iso_direct = true;
      if (m.find("source=direct-range") != std::string::npos) info_direct_fill = true;
      if (m.find("summary reads=") != std::string::npos && m.find("direct=") != std::string::npos) info_direct_summary = true;
      if (m.find("/large.iso") != std::string::npos &&
          m.find("video parallel prefetch active conns=4 chunk=4MB window=48MB") != std::string::npos)
        info_prefetch_active = true;
      if (m.find("/large.iso") != std::string::npos && m.find("summary reads=") != std::string::npos &&
          m.find("prefetch_ok=") != std::string::npos && m.find("prefetch_ok=0 ") == std::string::npos &&
          m.find("prefetch_fail=0 ") != std::string::npos)
        info_prefetch_stats = true;
      if (m.find("/large.iso") != std::string::npos && m.find("reseek=") != std::string::npos &&
          m.find("reseek=0 ") == std::string::npos)
        info_prefetch_reseek = true;
      if (m.find("/large.mkv") != std::string::npos &&
          m.find("video parallel prefetch active conns=4 chunk=4MB window=48MB") != std::string::npos)
        info_prefetch_mkv = true;
      if (m.find("/large.mkv") != std::string::npos && m.find("summary reads=") != std::string::npos &&
          m.find("prefetch_ok=") != std::string::npos && m.find("prefetch_ok=0 ") == std::string::npos &&
          m.find("prefetch_fail=0 ") != std::string::npos)
        info_prefetch_mkv_stats = true;
    }
    if (kv.first == LOGWARNING &&
        (m.find("DownloadRange server ignored Range") != std::string::npos ||
         m.find("DownloadRange Content-Range mismatch") != std::string::npos ||
         m.find("DownloadRange short/malformed response") != std::string::npos))
      warn_range_guard = true;
    if (kv.first == LOGWARNING && m.find("refreshing original URL and retrying") != std::string::npos)
      warn_403_retry = true;
    if (kv.first == LOGWARNING && m.find("retry limit reached (wait for seek)") != std::string::npos)
      warn_403_limit = true;
  }
  CHECK(info_opened, "正常级别 INFO 可见 FastVFS opened 摘要");
  CHECK(info_lru, "正常级别 INFO 可见 LRU 首次命中");
  CHECK(info_tail, "正常级别 INFO 可见 MKV 尾块预取结果");
  CHECK(info_summary, "正常级别 INFO 可见关闭会话统计");
  CHECK(info_iso_direct, "正常级别 INFO 可见 ISO 直取模式启用");
  CHECK(info_direct_fill, "正常级别 INFO 可见 ISO 直取块填充");
  CHECK(info_direct_summary, "正常级别 INFO summary 包含直取统计 direct=");
  CHECK(info_prefetch_active, "R247/R248 正常级别 INFO 可见视频并行预取启用(4 连接/4MB 分块/48MB 窗口)");
  CHECK(info_prefetch_stats, "R247 summary 包含并行预取成功统计且无失败(prefetch_ok>0/prefetch_fail=0)");
  CHECK(info_prefetch_reseek, "R247 大跨度 Seek 触发预取窗口重定位(reseek>0)");
  CHECK(info_prefetch_mkv, "R248 大 MKV 启用并行预取（video parallel prefetch active）");
  CHECK(info_prefetch_mkv_stats, "R248 大 MKV summary prefetch_ok>0/prefetch_fail=0");
  CHECK(big_lazy_worker, "R211 ISO Worker 在相邻块才启动（pos=2MB，不从 0 空转）");
  CHECK(big_no_reset_direct, "R211 远端随机块直取后 Worker resets=0 且 direct=2");
  CHECK(warn_range_guard, "Range 异常响应产生正常级别 WARNING");
  CHECK(warn_403_retry, "403 刷新原始 URL 重试产生正常级别 WARNING");
  CHECK(warn_403_limit, "持续 403 达到重试上限产生正常级别 WARNING");

  // 日志脱敏测试
  fvtest::Clear();
  FastVFSLog(FVL_DEBUG, "FastVFS: url=%s%s", "http://alice:secret@example.com/media/movie.iso?token=TOPSECRET|auth=basic", " ok");
  FastVFSLog(FVL_DEBUG, "FastVFS: [Req Header] Authorization: Bearer TOPSECRET\nCookie: session=abc\nOther: keep");
  bool redacted_url = false, redacted_hdr = false, kept_other = false;
  for (const auto& kv : fvtest::Snapshot()) {
    const std::string& m = kv.second;
    if (m.find("example.com") != std::string::npos) {
      redacted_url = m.find("TOPSECRET") == std::string::npos && m.find("secret") == std::string::npos && m.find("***@") != std::string::npos;
    }
    if (m.find("Authorization") != std::string::npos) {
      redacted_hdr = (m.find("Bearer") == std::string::npos && m.find("session=abc") == std::string::npos);
      kept_other = m.find("Other: keep") != std::string::npos;
    }
  }
  CHECK(redacted_url, "FastVFSLog 脱敏 URL query/userinfo");
  CHECK(redacted_hdr, "FastVFSLog 脱敏 Authorization/Cookie");
  CHECK(kept_other, "FastVFSLog 保留非敏感行");
  printf("RESULT PASS=%d FAIL=%d\n", g_pass, g_fail);
  return g_fail ? 1 : 0;
}
