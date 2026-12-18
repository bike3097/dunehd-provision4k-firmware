#include "FastCurlFile.h"
#include "StreamFast/FastVFSCompat.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include <unistd.h>
#include <climits>

static int g_pass = 0, g_fail = 0;
#define CHECK(cond, ...) do { if (cond) { printf("  [PASS] "); printf(__VA_ARGS__); printf("\n"); ++g_pass; } else { printf("  [FAIL] "); printf(__VA_ARGS__); printf("\n"); ++g_fail; } } while(0)

static std::string base() {
  const char* env = getenv("FASTVFS_HARNESS_PORT");
  return std::string("http://127.0.0.1:") + (env && *env ? env : "18923");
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
