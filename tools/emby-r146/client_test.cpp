/*
 *  Real xbmc/filesystem/Emby/EmbyClient.cpp driver with stub Kodi layer.
 *  HTTP goes through stub XFILE::CCurlFile -> mock_emby.py.
 *
 *  Assertion framework: PASS/FAIL counters; prints expected vs actual on failure.
 *  Exit code: 0 all pass, 1 any failure.
 */

#include "EmbyClient.h"

#include <curl/curl.h>

#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <iostream>
#include <limits>
#include <string>
#include <vector>

using namespace EMBY;

static int g_pass = 0;
static int g_fail = 0;

static void Check(bool cond, const std::string& name, const std::string& expected = "true",
                  const std::string& actual = "true")
{
  if (cond)
  {
    ++g_pass;
    std::cout << "PASS " << name << std::endl;
  }
  else
  {
    ++g_fail;
    std::cout << "FAIL " << name << " expected=[" << expected << "] actual=[" << actual << "]"
              << std::endl;
  }
}

static void CheckEq(const std::string& actual, const std::string& expected, const std::string& name)
{
  Check(actual == expected, name, expected, actual);
}

static std::string BaseUrl()
{
  const char* env = std::getenv("EMBY_MOCK_URL");
  return env == nullptr ? "http://127.0.0.1:18988" : std::string(env);
}

static size_t StatsWrite(char* ptr, size_t size, size_t nmemb, void* userdata)
{
  static_cast<std::string*>(userdata)->append(ptr, size * nmemb);
  return size * nmemb;
}

static std::string GetStats(const std::string& base)
{
  CURL* easy = curl_easy_init();
  std::string body;
  if (easy != nullptr)
  {
    const std::string url = base + "/__stats";
    curl_easy_setopt(easy, CURLOPT_URL, url.c_str());
    curl_easy_setopt(easy, CURLOPT_WRITEFUNCTION, &StatsWrite);
    curl_easy_setopt(easy, CURLOPT_WRITEDATA, &body);
    curl_easy_perform(easy);
    curl_easy_cleanup(easy);
  }
  return body;
}

static int CountItemsRequests(const std::string& stats)
{
  int count = 0;
  size_t pos = 0;
  while ((pos = stats.find("GET /Users/", pos)) != std::string::npos)
  {
    const size_t end = stats.find('"', pos);
    if (end != std::string::npos && stats.substr(pos, end - pos).find("/Items") != std::string::npos)
      ++count;
    pos += 10;
  }
  return count;
}

static EmbySession Session(const std::string& serverUrl, const std::string& userId)
{
  EmbySession s;
  s.serverUrl = serverUrl;
  s.userId = userId;
  s.deviceId = "test-device";
  return s;
}

int main()
{
  const std::string base = BaseUrl();

  // 1. 登录成功：token / userId / serverName
  {
    CEmbyClient c(Session(base, ""));
    EmbySession out;
    std::string error;
    const bool ok = c.Authenticate("tester", "pw", out, error);
    Check(ok, "auth success returns true", "true", ok ? "true" : "false");
    CheckEq(error, "", "auth success error empty");
    CheckEq(out.accessToken, "TOKEN-TEST-123", "auth token");
    CheckEq(out.userId, "USER-ID-42", "auth userId");
    CheckEq(out.serverName, "MockEmby", "auth serverName (GetPublicInfo)");
  }

  // 2. 401 文案
  {
    CEmbyClient c(Session(base, ""));
    EmbySession out;
    std::string error;
    const bool ok = c.Authenticate("bad", "pw", out, error);
    Check(!ok, "auth 401 returns false", "false", ok ? "true" : "false");
    CheckEq(error, "Emby 认证失败（HTTP 401），请重新登录", "auth 401 error text");
  }

  // 3. 登录响应缺字段
  {
    CEmbyClient c(Session(base, ""));
    EmbySession out;
    std::string error;
    const bool ok = c.Authenticate("nofields", "pw", out, error);
    Check(!ok, "auth missing-fields returns false", "false", ok ? "true" : "false");
    CheckEq(error, "Emby 登录响应缺少访问令牌或用户信息", "auth missing-fields error");
  }

  // 4. 正常分页 2 页取全
  {
    CEmbyClient c(Session(base, "paged-user"));
    std::vector<EmbyItem> items;
    std::string error;
    const bool ok = c.GetItems("Movie", items, error);
    Check(ok, "paged GetItems returns true", "true", ok ? "true" : "false");
    CheckEq(error, "", "paged GetItems error empty");
    Check(items.size() == 205, "paged items count", "205", std::to_string(items.size()));
    Check(!items.empty() && items.front().id == "id-000", "paged first id", "id-000",
          items.empty() ? "<empty>" : items.front().id);
    Check(!items.empty() && items.back().id == "id-204", "paged last id", "id-204",
          items.empty() ? "<empty>" : items.back().id);
  }

  // 5. 服务端忽略 StartIndex：只取有限页并退出（R147 保护）
  {
    // 重置 mock 计数，确保只统计本用例的 Items 请求。
    CURL* easy = curl_easy_init();
    if (easy != nullptr)
    {
      const std::string url = base + "/__reset";
      std::string ignored;
      curl_easy_setopt(easy, CURLOPT_URL, url.c_str());
      curl_easy_setopt(easy, CURLOPT_WRITEFUNCTION, &StatsWrite);
      curl_easy_setopt(easy, CURLOPT_WRITEDATA, &ignored);
      curl_easy_perform(easy);
      curl_easy_cleanup(easy);
    }
    CEmbyClient c(Session(base, "repeat-user"));
    std::vector<EmbyItem> items;
    std::string error;
    const bool ok = c.GetItems("Movie", items, error);
    Check(ok, "repeat GetItems returns true", "true", ok ? "true" : "false");
    CheckEq(error, "", "repeat GetItems error empty");
    const int requests = CountItemsRequests(GetStats(base));
    Check(requests == 2, "repeat stops after 2nd page (R147 guard)", "2", std::to_string(requests));
    Check(items.size() == 200, "repeat duplicate page is dropped before push (R148 guard)", "200",
          std::to_string(items.size()));
  }

  // 5b. 整页对象都没有 Id：只请求一次就停止，不能因为 pageCount==200 重复拉取
  {
    CURL* easy = curl_easy_init();
    if (easy != nullptr)
    {
      const std::string url = base + "/__reset";
      std::string ignored;
      curl_easy_setopt(easy, CURLOPT_URL, url.c_str());
      curl_easy_setopt(easy, CURLOPT_WRITEFUNCTION, &StatsWrite);
      curl_easy_setopt(easy, CURLOPT_WRITEDATA, &ignored);
      curl_easy_perform(easy);
      curl_easy_cleanup(easy);
    }
    CEmbyClient c(Session(base, "noid-user"));
    std::vector<EmbyItem> items;
    std::string error;
    const bool ok = c.GetItems("Movie", items, error);
    Check(ok, "noid GetItems returns true", "true", ok ? "true" : "false");
    Check(items.empty(), "noid page has no items", "0", std::to_string(items.size()));
    const int requests = CountItemsRequests(GetStats(base));
    Check(requests == 1, "noid stops after 1 page", "1", std::to_string(requests));
  }

  // 6. PlaybackInfo 本地 path 分支
  {
    CEmbyClient c(Session(base, "u"));
    std::vector<EmbyPlaybackSource> sources;
    std::string error;
    int code = 0;
    const bool ok = c.GetPlaybackSources("local", sources, error, code);
    Check(ok, "playback local returns true", "true", ok ? "true" : "false");
    Check(code == 200, "playback local http code", "200", std::to_string(code));
    Check(sources.size() == 1, "playback local source count", "1", std::to_string(sources.size()));
    if (!sources.empty())
    {
      CheckEq(sources[0].path, "/media/movies/local.mkv", "playback local path");
      CheckEq(sources[0].protocol, "File", "playback local protocol");
      Check(sources[0].supportsDirectPlay, "playback local directplay", "true", "true");
    }
  }

  // 7. PlaybackInfo 外部 https path 分支
  {
    CEmbyClient c(Session(base, "u"));
    std::vector<EmbyPlaybackSource> sources;
    std::string error;
    int code = 0;
    const bool ok = c.GetPlaybackSources("remote", sources, error, code);
    Check(ok, "playback remote returns true", "true", ok ? "true" : "false");
    Check(sources.size() == 1, "playback remote source count", "1", std::to_string(sources.size()));
    if (!sources.empty())
    {
      CheckEq(sources[0].path, "https://cdn.example.com/movie.mkv", "playback remote path");
      CheckEq(sources[0].protocol, "Http", "playback remote protocol");
      Check(!sources[0].supportsDirectPlay, "playback remote directplay false", "false", "false");
    }
  }

  // 8. 坏 JSON 不崩
  {
    CEmbyClient c(Session(base, "badjson-user"));
    std::vector<EmbyItem> items;
    std::string error;
    const bool ok = c.GetItems("Movie", items, error);
    Check(!ok, "badjson returns false", "false", ok ? "true" : "false");
    Check(error.find("Emby JSON 解析失败") != std::string::npos, "badjson error text",
          "contains Emby JSON 解析失败", error);
  }

  // 9. JSON 非对象不崩
  {
    CEmbyClient c(Session(base, "notobject-user"));
    std::vector<EmbyItem> items;
    std::string error;
    const bool ok = c.GetItems("Movie", items, error);
    Check(!ok, "notobject returns false", "false", ok ? "true" : "false");
    CheckEq(error, "Emby 响应不是 JSON 对象", "notobject error text");
  }

  // 10. 超大响应（>32MB）不崩
  {
    CEmbyClient c(Session(base, "huge-user"));
    std::vector<EmbyItem> items;
    std::string error;
    const bool ok = c.GetItems("Movie", items, error);
    Check(!ok, "huge returns false", "false", ok ? "true" : "false");
    CheckEq(error, "Emby 响应过大", "huge error text");
  }

  // 11. 字段缺失（item 无 Name / ProductionYear 等）不崩，仍能解析出 id
  {
    CEmbyClient c(Session(base, "missing-user"));
    std::vector<EmbyItem> items;
    std::string error;
    const bool ok = c.GetItems("Movie", items, error);
    Check(ok, "missing-fields GetItems returns true", "true", ok ? "true" : "false");
    CheckEq(error, "", "missing-fields error empty");
  }

  // 12. 数值类型边界：double 布尔、超大数、数字字符串、非法字符串
  {
    CEmbyClient c(Session(base, "types-user"));
    std::vector<EmbyItem> items;
    std::string error;
    const bool ok = c.GetItems("Movie", items, error);
    Check(ok, "types GetItems returns true", "true", ok ? "true" : "false");
    Check(items.size() == 2, "types item count", "2", std::to_string(items.size()));
    if (items.size() == 2)
    {
      const EmbyItem& a = items[0];
      Check(a.isFavorite, "types IsFavorite 1.0 is true");
      Check(a.played, "types UserData.Played 1.0 is true");
      Check(a.playbackPositionTicks == 12345, "types numeric string playback ticks", "12345",
            std::to_string(a.playbackPositionTicks));
      Check(a.productionYear == std::numeric_limits<int>::max(), "types huge int clamped to INT_MAX",
            std::to_string(std::numeric_limits<int>::max()), std::to_string(a.productionYear));
      Check(a.parentIndexNumber == std::numeric_limits<int>::max(),
            "types huge parent index clamped to INT_MAX",
            std::to_string(std::numeric_limits<int>::max()), std::to_string(a.parentIndexNumber));
      Check(a.runtimeTicks == std::numeric_limits<int64_t>::max(),
            "types huge ticks clamped to INT64_MAX",
            std::to_string(std::numeric_limits<int64_t>::max()), std::to_string(a.runtimeTicks));
      Check(a.communityRating == 7.5, "types numeric string rating", "7.5",
            std::to_string(a.communityRating));
      const EmbyItem& b = items[1];
      Check(!b.isFavorite, "types IsFavorite 0.0 is false");
      Check(!b.played, "types UserData.Played 0.0 is false");
      Check(b.productionYear == 2024, "types numeric string year", "2024",
            std::to_string(b.productionYear));
      Check(b.parentIndexNumber == -1, "types invalid string uses default (-1)", "-1",
            std::to_string(b.parentIndexNumber));
      Check(b.runtimeTicks == std::numeric_limits<int64_t>::max(),
            "types string overflow clamped to INT64_MAX",
            std::to_string(std::numeric_limits<int64_t>::max()), std::to_string(b.runtimeTicks));
    }
  }

  // 12b. ISO 路径识别（R173）：顶层 .strm/Container 不能遮蔽 MediaSources 的 ISO 标记，
  // 且带签名 query 的 URL 仍须以 .iso 结尾判定（否则 emby://play/{id} 缺 .iso 后缀，
  // Kodi 不进入 udf/libbluray 分支，FFmpeg 直接探测裸 ISO 报 error probing input format）。
  {
    CEmbyClient c(Session(base, "isofields-user"));
    std::vector<EmbyItem> items;
    std::string error;
    const bool ok = c.GetItems("Movie", items, error);
    Check(ok, "isofields GetItems returns true", "true", ok ? "true" : "false");
    CheckEq(error, "", "isofields error empty");
    Check(items.size() == 5, "isofields item count", "5", std::to_string(items.size()));
    if (items.size() == 5)
    {
      Check(items[0].isIso, "iso: strm top-level + MediaSources iso/?query detected");
      Check(items[1].isIso, "iso: top-level URL .ISO?token detected");
      Check(items[2].isIso, "iso: MediaSources container=iso + opaque URL detected");
      Check(items[3].isIso, "iso: local .iso path detected");
      Check(!items[4].isIso, "iso: plain mkv strm must not be flagged iso");
    }
  }

  // 13. ScheduledTasks 扫描任务状态解析（R168 进度条数据源）
  {
    bool found = false, running = false;
    int percent = -1;
    std::string taskName, error;
    CEmbyClient c(Session(base + "/running", ""));
    const bool ok = c.GetLibraryScanStatus(found, running, percent, taskName, error);
    Check(ok, "scan running returns true", "true", ok ? "true" : "false");
    Check(found && running, "scan running state");
    Check(percent == 42, "scan running percent truncates 42.7 -> 42", "42", std::to_string(percent));
    CheckEq(taskName, "Scan media library", "scan running task name");
    CheckEq(error, "", "scan running error empty");
  }
  {
    bool found = false, running = false;
    int percent = -1;
    std::string taskName, error;
    CEmbyClient c(Session(base + "/items", ""));
    const bool ok = c.GetLibraryScanStatus(found, running, percent, taskName, error);
    Check(ok && found && !running && percent == 100, "scan items object idle 100");
  }
  {
    bool found = false, running = false;
    int percent = -1;
    std::string taskName, error;
    CEmbyClient c(Session(base + "/fallback", ""));
    const bool ok = c.GetLibraryScanStatus(found, running, percent, taskName, error);
    Check(ok && found && running, "scan fallback name/Cancelling");
    Check(percent == 100, "scan percent clamps >100 to 100", "100", std::to_string(percent));
    CheckEq(taskName, "Scan Media Library", "scan fallback task name");
  }
  {
    bool found = false, running = false;
    int percent = -1;
    std::string taskName, error;
    CEmbyClient c(Session(base + "/negative", ""));
    const bool ok = c.GetLibraryScanStatus(found, running, percent, taskName, error);
    Check(ok && found && !running && percent == 0, "scan percent clamps negative to 0");
  }
  {
    bool found = false, running = false;
    int percent = -1;
    std::string taskName, error;
    CEmbyClient c(Session(base + "/isrunning", ""));
    const bool ok = c.GetLibraryScanStatus(found, running, percent, taskName, error);
    Check(ok && found && running && percent == 12, "scan IsRunning bool and 12.9 -> 12");
  }
  {
    bool found = true, running = true;
    int percent = 99;
    std::string taskName = "x", error;
    CEmbyClient c(Session(base + "/missing", ""));
    const bool ok = c.GetLibraryScanStatus(found, running, percent, taskName, error);
    Check(ok && !found && !running && percent == 0 && taskName.empty(),
          "scan missing task resets outputs");
  }
  {
    bool found = false, running = false;
    int percent = -1;
    std::string taskName, error;
    CEmbyClient c(Session(base + "/badjson", ""));
    const bool ok = c.GetLibraryScanStatus(found, running, percent, taskName, error);
    Check(!ok, "scan badjson returns false", "false", ok ? "true" : "false");
    Check(error.find("扫描任务 JSON 解析失败") != std::string::npos, "scan badjson error text",
          "contains 扫描任务 JSON 解析失败", error);
  }
  {
    bool found = false, running = false;
    int percent = -1;
    std::string taskName, error;
    CEmbyClient c(Session(base + "/notarray", ""));
    const bool ok = c.GetLibraryScanStatus(found, running, percent, taskName, error);
    Check(!ok, "scan notarray returns false", "false", ok ? "true" : "false");
    CheckEq(error, "Emby 扫描任务响应格式异常", "scan notarray error text");
  }

  // 14. R197: 轻量清单 / 增量变化 / 按 ID 补拉
  {
    CEmbyClient c(Session(base, "manifest-user"));
    std::vector<EmbyItem> items;
    std::string error;
    const bool ok = c.GetItemManifest("Movie,Series,Episode", items, error);
    Check(ok, "manifest returns true", "true", ok ? "true" : "false");
    Check(items.size() == 3, "manifest item count", "3", std::to_string(items.size()));
    if (items.size() == 3)
    {
      CheckEq(items[0].id, "m1", "manifest first id");
      CheckEq(items[0].etag, "movie-etag-1", "manifest movie etag");
      CheckEq(items[2].seriesId, "s1", "manifest episode seriesId");
    }
    const std::string stats = GetStats(base);
    Check(stats.find("EnableImages=false") != std::string::npos,
          "manifest request disables images");
    Check(stats.find("EnableUserData=false") != std::string::npos,
          "manifest request disables user data");
  }
  {
    CEmbyClient c(Session(base, "changed-user"));
    std::vector<EmbyItem> items;
    std::string error;
    const bool emptyOk =
        c.GetChangedItems("Movie,Series,Episode", "", items, error);
    Check(!emptyOk, "changed with empty cursor returns false");
    const bool ok = c.GetChangedItems("Movie,Series,Episode", "2026-01-01T00:00:00+00:00", items,
                                      error);
    Check(ok, "changed returns true", "true", ok ? "true" : "false");
    Check(items.size() == 1, "changed item count", "1", std::to_string(items.size()));
    if (!items.empty())
    {
      CheckEq(items[0].id, "m2", "changed item id");
      CheckEq(items[0].etag, "movie-etag-2", "changed item etag");
    }
    const std::string stats = GetStats(base);
    Check(stats.find("MinDateLastSavedForUser=") != std::string::npos,
          "changed request sends MinDateLastSavedForUser cursor");
  }
  {
    CEmbyClient c(Session(base, "byids-user"));
    std::vector<EmbyItem> items;
    std::string error;
    const bool ok = c.GetItemsByIds({"m1", "s1", "e1", "missing"}, items, error);
    Check(ok, "byids returns true", "true", ok ? "true" : "false");
    Check(items.size() == 3, "byids resolves existing ids", "3", std::to_string(items.size()));
    const std::string stats = GetStats(base);
    Check(stats.find("Ids=") != std::string::npos, "byids request sends Ids filter");
  }

  // 15. R197: Emby WebSocket 握手 + LibraryChanged 消息接收
  {
    EmbySession wsSession = Session(base, "ws-user");
    wsSession.accessToken = "TOKEN-TEST-123";
    wsSession.serverName = "MockEmby";
    CEmbyWebSocket socket(wsSession);
    std::string error;
    const bool connected = socket.Connect(error);
    Check(connected, "websocket connect returns true", "true", connected ? "true" : "false");
    CheckEq(error, "", "websocket connect error empty");
    if (connected)
    {
      std::string message;
      const int result = socket.ReadMessage(message, error);
      Check(result == 1, "websocket read message result", "1", std::to_string(result));
      Check(message.find("LibraryChanged") != std::string::npos,
            "websocket message is LibraryChanged");
      Check(message.find("item-added-1") != std::string::npos,
            "websocket message carries ItemsAdded");
      socket.Close();
    }
  }

  std::cout << "PASS=" << g_pass << " FAIL=" << g_fail << std::endl;
  return g_fail == 0 ? 0 : 1;
}
