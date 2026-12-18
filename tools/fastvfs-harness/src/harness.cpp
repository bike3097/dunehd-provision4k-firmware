// FastVFS P1 独立 harness：验证 CurlBuffer 在 Kodi 外可跑通
#include "CurlBuffer.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include <unistd.h>

static int g_pass = 0, g_fail = 0;
#define CHECK(cond, ...) do { \
  if (cond) { printf("  [PASS] "); printf(__VA_ARGS__); printf("\n"); g_pass++; } \
  else { printf("  [FAIL] "); printf(__VA_ARGS__); printf("\n"); g_fail++; } \
} while(0)

// 期望数据生成器，须与 test_server.py 的 PAYLOAD 一致
static std::vector<uint8_t> expected(size_t total = 4u * 1024u * 1024u) {
  std::vector<uint8_t> v(total);
  const char* pat = "FASTVFS-HARNESS-PATTERN-";
  size_t plen = strlen(pat);
  for (size_t i = 0; i < total; ++i) v[i] = (uint8_t)pat[i % plen];
  return v;
}

static std::string base() {
  const char* env = getenv("FASTVFS_HARNESS_PORT");
  return std::string("http://127.0.0.1:") + (env && *env ? env : "18923");
}

// 场景1：标准 206 Range + 顺序读取 + Seek
static void test_range() {
  printf("\n=== 场景1: 206 Range (final.iso) ===\n");
  CCurlBuffer buf;
  kodi::addon::VFSUrl url(base() + "/final.iso");
  CHECK(buf.Open(url), "Open(final.iso) 成功");
  printf("  info: length=%lld range=%d seekable=%d\n",
         (long long)buf.GetLength(), buf.IsRangeSupported(), buf.IsRangeSupported());
  CHECK(buf.GetLength() == 4u * 1024u * 1024u, "GetLength == 4MB");
  CHECK(buf.IsRangeSupported(), "IsRangeSupported == true");

  std::vector<uint8_t> out(65536);
  ssize_t n = buf.Read(out.data(), out.size());
  printf("  info: first Read=%zd\n", n);
  CHECK(n > 0, "首次 Read 返回 >0");

  auto exp = expected();
  bool ok = true;
  for (ssize_t i = 0; i < n; ++i) if (out[i] != exp[i]) { ok = false; break; }
  CHECK(ok, "首次 Read 数据内容正确");

  // Seek 到中部再读
  int64_t target = 2u * 1024u * 1024u;
  int64_t pos = buf.Seek(target, SEEK_SET);
  printf("  info: Seek(%lld) -> %lld\n", (long long)target, (long long)pos);
  CHECK(pos == target, "Seek 返回目标位置");
  n = buf.Read(out.data(), out.size());
  ok = true;
  for (ssize_t i = 0; i < n; ++i) if (out[i] != exp[target + i]) { ok = false; break; }
  CHECK(n > 0 && ok, "Seek 后 Read 数据内容正确");
  buf.Close();
  printf("  [PASS] Close 正常返回\n"); g_pass++;
}

// 场景2：HTTP 302 跟随
static void test_redirect() {
  printf("\n=== 场景2: HTTP 302 跟随 (redirect.iso) ===\n");
  CCurlBuffer buf;
  kodi::addon::VFSUrl url(base() + "/redirect.iso");
  CHECK(buf.Open(url), "Open(redirect.iso) 成功");
  printf("  info: effective length=%lld\n", (long long)buf.GetLength());
  std::vector<uint8_t> out(4096);
  ssize_t n = buf.Read(out.data(), out.size());
  CHECK(n > 0, "302 后 Read 返回 >0");
  buf.Close();
}

// 场景3：服务器不支持 Range -> 降级
static void test_no_range() {
  printf("\n=== 场景3: 无 Range 支持 (norange.iso) ===\n");
  CCurlBuffer buf;
  kodi::addon::VFSUrl url(base() + "/norange.iso");
  CHECK(buf.Open(url), "Open(norange.iso) 成功");
  printf("  info: range=%d seekable=%d length=%lld\n",
         buf.IsRangeSupported(), buf.IsRangeSupported(), (long long)buf.GetLength());
  std::vector<uint8_t> out(8192);
  ssize_t n = buf.Read(out.data(), out.size());
  CHECK(n > 0, "无 Range 场景 Read 返回 >0");
  buf.Close();
}

// 场景4：慢速/断流
static void test_slow() {
  printf("\n=== 场景4: 慢速响应 (slow.iso) ===\n");
  CCurlBuffer buf;
  kodi::addon::VFSUrl url(base() + "/slow.iso");
  CHECK(buf.Open(url), "Open(slow.iso) 成功");
  std::vector<uint8_t> out(8192);
  ssize_t n = buf.Read(out.data(), out.size());
  CHECK(n >= 0, "慢速场景 Read 未崩溃且返回 >=0 (n=%zd)", n);
  buf.Close();
}

int main() {
  printf("========== FastVFS P1 harness ==========\n");
  test_range();
  test_redirect();
  test_no_range();
  test_slow();
  printf("\n========== 结果: PASS=%d FAIL=%d ==========\n", g_pass, g_fail);
  return g_fail == 0 ? 0 : 1;
}
