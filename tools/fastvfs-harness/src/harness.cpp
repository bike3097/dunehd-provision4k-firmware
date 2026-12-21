// FastVFS P1 独立 harness：验证 CurlBuffer 在 Kodi 外可跑通
#include "CurlBuffer.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include <unistd.h>
#include <climits>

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
  CHECK(buf.Seek(4096, SEEK_SET) == -1, "无 Range 拒绝非零 Seek");
  CHECK(buf.Seek(0, SEEK_SET) == 0, "无 Range 允许 Seek(0)");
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


// 场景5：小文件直接进 LRU（<= 1LRU block）
static void test_small() {
  printf("\n=== 场景5: 小文件 LRU (small.iso) ===\n");
  CCurlBuffer buf;
  kodi::addon::VFSUrl url(base() + "/small.iso");
  CHECK(buf.Open(url), "Open(small.iso) 成功");
  CHECK(buf.GetLength() == 256 * 1024, "小文件 GetLength == 256KB");
  auto exp = expected(256 * 1024);
  std::vector<uint8_t> out(4096);
  ssize_t n = buf.Read(out.data(), out.size());
  bool ok = (n == (ssize_t)out.size());
  for (ssize_t i = 0; ok && i < n; ++i) if (out[i] != exp[i]) ok = false;
  CHECK(ok, "小文件首读内容正确");
  CHECK(buf.Seek(128 * 1024, SEEK_SET) == 128 * 1024, "小文件 Seek 生效");
  n = buf.Read(out.data(), out.size());
  ok = (n == (ssize_t)out.size());
  for (ssize_t i = 0; ok && i < n; ++i) if (out[i] != exp[128 * 1024 + i]) ok = false;
  CHECK(ok, "小文件 Seek 后内容正确");
  buf.Close();
}

// 场景6：边界参数/空 URL/Close 后重开
static void test_bounds_and_reopen() {
  printf("\n=== 场景6: 边界与重开 ===\n");
  CCurlBuffer empty;
  kodi::addon::VFSUrl emptyUrl("");
  CHECK(!empty.Open(emptyUrl), "空 URL 被安全拒绝");

  CCurlBuffer buf;
  kodi::addon::VFSUrl url(base() + "/final.iso");
  CHECK(buf.Open(url), "Open 用于边界测试");
  CHECK(buf.Read(nullptr, 0) == 0, "Read(nullptr,0) 返回 0");
  CHECK(buf.Read(nullptr, 16) == -1, "Read(nullptr,16) 返回 -1");
  CHECK(buf.Seek(0, 123456) == -1, "非法 whence 返回 -1");
  CHECK(buf.Seek(0, SEEK_SET) == 0, "Seek(0) 恢复位置");

  const int64_t total = buf.GetLength();
  CHECK(buf.Seek(INT64_MAX, SEEK_CUR) == total, "SEEK_CUR 溢出被钳制到 EOF");
  CHECK(buf.Seek(INT64_MIN, SEEK_END) == 0, "SEEK_END 溢出被钳制到 0");
  CHECK(buf.Write(reinterpret_cast<const uint8_t*>("x"), 1) == -1, "只读对象 Write 返回 -1");
  CHECK(buf.Truncate(0) == -1, "Truncate 返回 -1");

  std::vector<uint8_t> out(4096);
  ssize_t n = buf.Read(out.data(), out.size());
  auto exp = expected();
  bool ok = (n == (ssize_t)out.size());
  for (ssize_t i = 0; ok && i < n; ++i) if (out[i] != exp[i]) ok = false;
  CHECK(ok, "Seek 归零后读取内容正确");

  buf.Close();
  CHECK(buf.Open(url), "Close 后同对象再次 Open 成功");
  n = buf.Read(out.data(), out.size());
  ok = (n == (ssize_t)out.size());
  for (ssize_t i = 0; ok && i < n; ++i) if (out[i] != exp[i]) ok = false;
  CHECK(ok, "重开后首读内容正确");
  buf.Close();
}

// 场景7：Worker 并发 Seek/Read 压力（覆盖 reset 丢失唤醒/数据竞争路径）
static void test_concurrent_seek() {
  printf("\n=== 场景7: Seek/Read 压力 ===\n");
  CCurlBuffer buf;
  kodi::addon::VFSUrl url(base() + "/final.iso");
  CHECK(buf.Open(url), "Open(final.iso) 压测");
  auto exp = expected();
  std::vector<uint8_t> out(8192);
  bool ok = true;
  for (int i = 0; i < 48 && ok; ++i) {
    int64_t target = ((int64_t)(i * 7919) % 512) * 8192; // 4MB 对齐内随机
    int64_t pos = buf.Seek(target, SEEK_SET);
    if (pos != target) { ok = false; break; }
    ssize_t n = buf.Read(out.data(), out.size());
    if (n <= 0) { ok = false; break; }
    // 数据可能来自更早的块，只校验在文件范围内的实际字节
    for (ssize_t j = 0; j < n && target + j < (int64_t)exp.size(); ++j) {
      if (out[j] != exp[target + j]) { ok = false; break; }
    }
  }
  CHECK(ok, "48 次随机 Seek+Read 数据一致且无崩溃/死锁");
  buf.Close();
}

// 场景8：302 签名直链过期 403 -> 清缓存回原始 URL 换新签名重试
static void test_expired_redirect_403() {
  printf("\n=== 场景8: 302 签名直链 403 刷新重试 (expired-redirect.iso) ===\n");
  CCurlBuffer buf;
  kodi::addon::VFSUrl url(base() + "/expired-redirect.iso");
  CHECK(buf.Open(url), "Open(expired-redirect.iso) 成功（Stat 缓存的是旧签名直链）");
  auto exp = expected();
  std::vector<uint8_t> out(65536);
  ssize_t n = buf.Read(out.data(), out.size());
  bool ok = (n == (ssize_t)out.size());
  for (ssize_t i = 0; ok && i < n; ++i) if (out[i] != exp[i]) ok = false;
  CHECK(ok, "旧签名 403 后回原始 URL 重试并读出正确数据 (n=%zd)", n);
  int64_t target = 2u * 1024u * 1024u;
  CHECK(buf.Seek(target, SEEK_SET) == target, "刷新后 Seek 2MB 成功");
  n = buf.Read(out.data(), out.size());
  ok = (n == (ssize_t)out.size());
  for (ssize_t i = 0; ok && i < n; ++i) if (out[i] != exp[target + i]) ok = false;
  CHECK(ok, "刷新后的新签名地址可继续 Seek 读取");
  buf.Close();
}

// 场景9：原始 URL 也持续 403 -> 有界重试后返回错误而非永久挂起
static void test_always_403() {
  printf("\n=== 场景9: 持续 403 有界重试 (always-403.iso) ===\n");
  CCurlBuffer buf;
  kodi::addon::VFSUrl url(base() + "/always-403.iso");
  CHECK(buf.Open(url), "Open(always-403.iso) 成功（HEAD 可用）");
  std::vector<uint8_t> out(4096);
  ssize_t n = buf.Read(out.data(), out.size());
  CHECK(n < 0, "持续 403 达重试上限后 Read 返回错误（不挂起）: n=%zd", n);
  buf.Close();
}

int main() {
  printf("========== FastVFS P1 harness ==========\n");
  test_range();
  test_redirect();
  test_no_range();
  test_slow();
  test_small();
  test_bounds_and_reopen();
  test_concurrent_seek();
  test_expired_redirect_403();
  test_always_403();
  printf("\n========== 结果: PASS=%d FAIL=%d ==========\n", g_pass, g_fail);
  return g_fail == 0 ? 0 : 1;
}
