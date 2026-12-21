// Harness copy of upstream vfs.stream.fast v2.2.0 (CURLOPT_VERBOSE disabled)
#include "CurlBuffer.h"
#include <algorithm>
#include <string>
#include <cctype>
#include <cstdlib>
#include <cerrno>
#include <climits>
#include <limits>
#ifdef _WIN32
#include <Windows.h>
#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
#else
#include <unistd.h>
#include <ifaddrs.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#endif
#include <kodi/addon-instance/VFS.h> // for logging
#include <kodi/General.h>
#include <kodi/Network.h>
#include <mutex>
#include <thread>
#include <atomic>
#include <map>
#include <list>
#include <unordered_map>
#include <sstream>
#include <memory>
#include "tinyxml2.h"

std::atomic<size_t> CCurlBuffer::LRU_BLOCK_SIZE{1 * 1024 * 1024};
std::atomic<size_t> CCurlBuffer::LRU_TOTAL_SIZE{100 * 1024 * 1024};
std::atomic<size_t> CCurlBuffer::LRU_MAX_BLOCKS{100};

// 日志脱敏：抹除 scheme://user:pass@ 中的凭据，供无 VFSUrl 对象的字符串使用
static std::string RedactUrlString(const std::string &url)
{
  size_t scheme = url.find("://");
  if (scheme == std::string::npos)
    return url;
  size_t auth_start = scheme + 3;
  size_t slash = url.find('/', auth_start);
  size_t at = url.find('@', auth_start);
  if (at != std::string::npos && (slash == std::string::npos || at < slash))
    return url.substr(0, auth_start) + "***@" + url.substr(at + 1);
  return url;
}

// -----------------------------------------------------------------------------------------
// 全局 LRU 块缓存 (Global LRU Block Cache)
// -----------------------------------------------------------------------------------------
// 替代原有的 Head/Tail/Middle 静态缓存，使用统一的 LRU 块缓存
// 块大小 = 1MB (与 GetChunkSize 一致)，总容量 100MB = 100 块
// 支持多文件并发: 使用 (url, mod_time, block_num) 复合键，不同文件/版本的块共存于同一 LRU
// 块数据使用 shared_ptr，允许多个线程在锁外安全持有数据引用

struct LRUBlockKey
{
  std::string url;
  time_t mod_time;
  int64_t block_num;

  bool operator==(const LRUBlockKey &o) const
  {
    return block_num == o.block_num && mod_time == o.mod_time && url == o.url;
  }
};

struct LRUBlockKeyHash
{
  size_t operator()(const LRUBlockKey &k) const
  {
    size_t h1 = std::hash<std::string>{}(k.url);
    size_t h2 = std::hash<long long>{}(static_cast<long long>(k.mod_time));
    size_t h3 = std::hash<int64_t>{}(k.block_num);
    return h1 ^ (h2 * 2654435761ULL) ^ (h3 * 11400714819323198485ULL);
  }
};

struct LRUBlockCache
{
  // LRU 链表: front = 最近使用, back = 最久未用
  std::list<LRUBlockKey> lru_order;

  // (url, mod_time, block_num) -> { 在 lru_order 中的迭代器, 块数据(shared_ptr) }
  std::unordered_map<LRUBlockKey,
                     std::pair<std::list<LRUBlockKey>::iterator, std::shared_ptr<std::vector<uint8_t>>>,
                     LRUBlockKeyHash>
      blocks;

  // 查询块，命中则提升到 MRU 端，返回 shared_ptr (调用方可在锁外安全使用)
  std::shared_ptr<std::vector<uint8_t>> Get(const std::string &url, time_t mod_time, int64_t block_num)
  {
    LRUBlockKey key{url, mod_time, block_num};
    auto it = blocks.find(key);
    if (it == blocks.end())
      return nullptr;
    lru_order.splice(lru_order.begin(), lru_order, it->second.first);
    return it->second.second;
  }

  // 插入块 (自动驱逐最久未用的块)
  void Put(const std::string &url, time_t mod_time, int64_t block_num, const uint8_t *data, size_t size)
  {
    LRUBlockKey key{url, mod_time, block_num};
    auto it = blocks.find(key);
    if (it != blocks.end())
    {
      it->second.second = std::make_shared<std::vector<uint8_t>>(data, data + size);
      lru_order.splice(lru_order.begin(), lru_order, it->second.first);
      return;
    }
    while (blocks.size() >= CCurlBuffer::LRU_MAX_BLOCKS.load(std::memory_order_relaxed) && !lru_order.empty())
    {
      blocks.erase(lru_order.back());
      lru_order.pop_back();
    }
    lru_order.push_front(key);
    blocks[key] = {lru_order.begin(), std::make_shared<std::vector<uint8_t>>(data, data + size)};
  }

  size_t InvalidateUrlVersion(const std::string &url, time_t mod_time)
  {
    size_t removed = 0;
    for (auto it = lru_order.begin(); it != lru_order.end();)
    {
      if (it->url == url && it->mod_time != mod_time)
      {
        blocks.erase(*it);
        it = lru_order.erase(it);
        ++removed;
      }
      else
      {
        ++it;
      }
    }
    return removed;
  }

  void Clear()
  {
    lru_order.clear();
    blocks.clear();
  }
};

static LRUBlockCache g_lru_cache;
static std::mutex g_lru_cache_mutex;

void CCurlBuffer::UpdateLRUSettings(size_t block_size, size_t total_size)
{
  std::lock_guard<std::mutex> lock(g_lru_cache_mutex);
  if (LRU_BLOCK_SIZE.load(std::memory_order_relaxed) != block_size)
  {
    // 块大小改变会导致现有 block_num 计算失效，所以必须清空
    g_lru_cache.Clear();
  }

  LRU_BLOCK_SIZE.store(block_size, std::memory_order_relaxed);
  LRU_TOTAL_SIZE.store(total_size, std::memory_order_relaxed);

  if (LRU_BLOCK_SIZE.load(std::memory_order_relaxed) == 0)
    LRU_BLOCK_SIZE.store(1 * 1024 * 1024, std::memory_order_relaxed); // 兜底
  LRU_MAX_BLOCKS.store(LRU_TOTAL_SIZE.load(std::memory_order_relaxed) /
                           LRU_BLOCK_SIZE.load(std::memory_order_relaxed),
                       std::memory_order_relaxed);

  // 清理超出的块
  while (g_lru_cache.blocks.size() > LRU_MAX_BLOCKS.load(std::memory_order_relaxed) && !g_lru_cache.lru_order.empty())
  {
    g_lru_cache.blocks.erase(g_lru_cache.lru_order.back());
    g_lru_cache.lru_order.pop_back();
  }
}

// -----------------------------------------------------------------------------------------
// (Stat 缓存和 Redirect 缓存已移除，跳转地址改为实例变量 m_effective_url)
// -----------------------------------------------------------------------------------------

// 调试回调：用于打印发送的请求头以及连接信息
static int DebugCallback(CURL *handle, curl_infotype type, char *data, size_t size, void *userptr)
{
  (void)handle;
  (void)userptr;
  if (type == CURLINFO_HEADER_OUT)
  {
    std::string header(data, size);
    while (!header.empty() && (isspace((unsigned char)header.back())))
    {
      header.pop_back();
    }
    if (!header.empty())
    {
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: [Req Header] >> %s", header.c_str());
    }
  }
  else if (type == CURLINFO_HEADER_IN)
  {
    std::string header(data, size);
    while (!header.empty() && (isspace((unsigned char)header.back())))
    {
      header.pop_back();
    }
    if (!header.empty())
    {
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: [Resp Header] << %s", header.c_str());
    }
  }
  // 添加连接信息日志，验证 TCP 复用
  else if (type == CURLINFO_TEXT)
  {
    std::string text(data, size);
    // 过滤常见的连接信息关键字
    if (text.find("Connected to") != std::string::npos ||
        text.find("Re-using existing connection") != std::string::npos ||
        text.find("Connection #") != std::string::npos)
    {
      // 移除尾部换行
      while (!text.empty() && (isspace((unsigned char)text.back())))
      {
        text.pop_back();
      }
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: [Connection Info] %s", text.c_str());
    }
  }
  return 0;
}

// -----------------------------------------------------------------------------------------

// [New] 获取文件扩展名函数 (使用 libcurl URL API 解析)
std::string CCurlBuffer::GetFileExtensionFromUrl(const std::string &url)
{
  std::string extension = "unknown";
  CURLU *h = curl_url();
  if (!h)
    return extension;

  // 解析 URL
  CURLUcode rc = curl_url_set(h, CURLUPART_URL, url.c_str(), CURLU_NON_SUPPORT_SCHEME);
  if (!rc)
  {
    char *path = nullptr;
    // 提取 Path 部分 (会自动去除 ?query 和 #fragment)
    rc = curl_url_get(h, CURLUPART_PATH, &path, 0);
    if (!rc && path)
    {
      std::string path_str(path);

      // 1. 获取最后一段文件名 (Find last slash)
      size_t last_slash = path_str.rfind('/');
      std::string filename = (last_slash == std::string::npos) ? path_str : path_str.substr(last_slash + 1);

      // 2. 查找文件名中的最后一个点
      size_t dot_pos = filename.rfind('.');
      if (dot_pos != std::string::npos && dot_pos + 1 < filename.length())
      {
        extension = filename.substr(dot_pos + 1);
        // 转换为小写
        std::transform(extension.begin(), extension.end(), extension.begin(), ::tolower);
      }
      curl_free(path);
    }
  }
  curl_url_cleanup(h);
  return extension;
}

void CCurlBuffer::RefreshMediaTypeFromUrl(const std::string &url)
{
  const std::string ext = GetFileExtensionFromUrl(url);
  m_is_video = (ext == "mkv" || ext == "iso" || ext == "mp4" || ext == "m4v" || ext == "avi" ||
                ext == "mov" || ext == "wmv" || ext == "flv" || ext == "webm" ||
                ext == "m2ts" || ext == "mts" || ext == "m2v" || ext == "ts" ||
                ext == "bdmv" || ext == "ifo" || ext == "3gp" || ext == "3g2" ||
                ext == "rmvb" || ext == "rm" || ext == "vob" || ext == "mpg" ||
                ext == "mpeg" || ext == "divx" || ext == "asf" || ext == "ogm" ||
                ext == "ogv" || ext == "wtv" || ext == "dvr-ms" || ext == "strm");
  m_is_iso = (ext == "iso");
  kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Media type from URL ext=%s, is_video=%d, is_iso=%d",
            ext.c_str(), static_cast<int>(m_is_video.load()), static_cast<int>(m_is_iso.load()));
}

// libcurl has no native dav:// / webdav:// scheme handler: translate them to
// http(s) so the PROPFIND-based WebDAV path works. addon.xml advertises all
// four aliases (dav|davs|webdav|webdavs), so each must be recognized here.
static std::string FixDavProtocol(const std::string &url)
{
  std::string fixed = url;
  if (fixed.rfind("dav://", 0) == 0)
    fixed.replace(0, 6, "http://");
  else if (fixed.rfind("davs://", 0) == 0)
    fixed.replace(0, 7, "https://");
  else if (fixed.rfind("webdavs://", 0) == 0)
    fixed.replace(0, 10, "https://");
  else if (fixed.rfind("webdav://", 0) == 0)
    fixed.replace(0, 9, "http://");
  return fixed;
}

// True when URL uses any WebDAV alias declared in addon.xml.
static bool IsWebDavScheme(const std::string &url)
{
  return url.rfind("dav://", 0) == 0 || url.rfind("davs://", 0) == 0 ||
         url.rfind("webdav://", 0) == 0 || url.rfind("webdavs://", 0) == 0;
}

// libbluray 播放蓝光 ISO 时会把 ISO 当作虚拟文件系统，探测其中的内部结构路径，
// 例如 AACS/Unit_Key_RO.inf、BDMV/META/TN、CERTIFICATE/ 等。这些路径在真实
// WebDAV 服务端并不存在（它们是 ISO 内部路径），Stat 返回 404/500 属正常探测，
// 不是错误。识别这类 URL 以把日志降级为 DEBUG，避免 error 级刷屏污染日志。
static bool IsIsoInternalProbePath(const std::string &url)
{
  // URL 解码后查找 ".iso/" 后的子路径；同时覆盖被 Kodi 二次编码的场景
  const std::string marker = ".iso";
  size_t pos = url.find(marker);
  if (pos != std::string::npos)
  {
    size_t after = pos + marker.length();
    // .iso 后面必须紧跟路径分隔符（/ 或编码后的 %2f）再加子路径
    if (after < url.length())
    {
      char c = url[after];
      if (c == '/' && after + 1 < url.length())
        return true;
      // 编码形式 %2F / %2f
      if (c == '%' && after + 2 < url.length() &&
          (url[after + 1] == '2') && (url[after + 2] == 'F' || url[after + 2] == 'f') &&
          after + 3 < url.length())
        return true;
    }
  }

  // 部分媒体服务器（如 emby 本地代理）把 ISO 内容直接展开为根目录，
  // libbluray 探测的内部路径不带 ".iso/" 前缀，例如：
  //   http://127.0.0.1:57342/VIDEO_TS.IFO
  //   http://127.0.0.1:57342/VIDEO_TS/VIDEO_TS.IFO
  //   http://127.0.0.1:57342/index.bdmv / BDMV/index.bdmv
  // 这些路径在服务端通常不存在，Stat 失败属预期探测，降级 DEBUG 避免刷屏。
  // 只匹配蓝光/DVD 的标准内部探测文件名，避免把真实视频误判为探测。
  static const char *kIsoProbeNames[] = {
      "/VIDEO_TS.IFO", "/VIDEO_TS.VOB", "/INDEX.BDM", "/MOVIEOBJ.BDM",
      "/index.bdmv", "/movieobject.bdmv", "/AACS/UNIT_KEY_RO.INF",
      "/BDMV/INDEX.BDM", "/BDMV/MOVIEOBJ.BDM", "/BDMV/META/", "/CERTIFICATE/",
  };
  for (const char *name : kIsoProbeNames)
  {
    if (url.size() >= strlen(name))
    {
      // 大小写不敏感比较路径尾部（URL 中还可能带查询串，用 find 限制在路径段）
      size_t qpos = url.find('?');
      size_t path_len = (qpos == std::string::npos) ? url.size() : qpos;
      if (path_len >= strlen(name))
      {
        size_t tail = path_len - strlen(name);
        bool match = true;
        for (size_t i = 0; i < strlen(name); ++i)
        {
          char a = url[tail + i];
          char b = name[i];
          if (a >= 'A' && a <= 'Z') a = static_cast<char>(a - 'A' + 'a');
          if (b >= 'A' && b <= 'Z') b = static_cast<char>(b - 'A' + 'a');
          if (a != b) { match = false; break; }
        }
        if (match)
          return true;
      }
    }
  }
  return false;
}

// Kodi 会为每条媒体项探测封面/剧集图片 (folder.jpg / poster.jpg / fanart.jpg 等)。
// 本地代理或媒体服务器对这些路径返回 404 属预期 (没有封面), 不是故障。
// 旧实现把这种 404 记成 ERROR, 播放库扫描时刷屏。这里统一识别, 供 Stat 分级降级。
static bool IsArtworkProbePath(const std::string &url)
{
  static const char *kArtNames[] = {
      "folder.jpg", "folder.png", "poster.jpg", "poster.png",
      "fanart.jpg", "fanart.png", "thumb.jpg", "thumb.png",
      "cover.jpg", "cover.png", ".tbn",
  };
  size_t qpos = url.find('?');
  size_t path_len = (qpos == std::string::npos) ? url.size() : qpos;
  for (const char *name : kArtNames)
  {
    size_t n = strlen(name);
    if (path_len >= n)
    {
      bool match = true;
      for (size_t i = 0; i < n; ++i)
      {
        char a = url[path_len - n + i];
        char b = name[i];
        if (a >= 'A' && a <= 'Z') a = static_cast<char>(a - 'A' + 'a');
        if (b >= 'A' && b <= 'Z') b = static_cast<char>(b - 'A' + 'a');
        if (a != b) { match = false; break; }
      }
      if (match)
        return true;
    }
  }
  return false;
}

// -----------------------------------------------------------------------------------------
// Helper: Resolve Recursive Redirects
// -----------------------------------------------------------------------------------------

// -----------------------------------------------------------------------------------------
// CURL Handle Pool (reuse handles to keep TCP connections alive)
// -----------------------------------------------------------------------------------------
static std::vector<CURL *> g_curl_handle_pool;
static std::mutex g_curl_pool_mutex;

static CURL *GetCurlHandleFromPool()
{
  std::lock_guard<std::mutex> lock(g_curl_pool_mutex);
  if (!g_curl_handle_pool.empty())
  {
    CURL *handle = g_curl_handle_pool.back();
    g_curl_handle_pool.pop_back();
    return handle;
  }
  return curl_easy_init();
}

static void ReturnCurlHandleToPool(CURL *handle)
{
  if (!handle)
    return;
  std::lock_guard<std::mutex> lock(g_curl_pool_mutex);
  // Limit pool size to prevent infinite growth (though Kodi calls are serial usually)
  if (g_curl_handle_pool.size() < 5)
  {
    curl_easy_reset(handle); // Reset before reusing
    g_curl_handle_pool.push_back(handle);
  }
  else
  {
    curl_easy_cleanup(handle);
  }
}

// -----------------------------------------------------------------------------------------
// Helper: 从 CURL 有效 URL 更新实例的 m_effective_url
// -----------------------------------------------------------------------------------------
std::string CCurlBuffer::GetTargetUrl()
{
  std::lock_guard<std::mutex> state_lock(m_effective_url_mutex);
  return m_effective_url.empty() ? m_file_url : m_effective_url;
}

void CCurlBuffer::ClearEffectiveUrl()
{
  std::lock_guard<std::mutex> state_lock(m_effective_url_mutex);
  m_effective_url.clear();
}

void CCurlBuffer::UpdateEffectiveUrlFromCurl(CURL *curl, const std::string &original_url, const char *context_name)
{
  char *eff_url = nullptr;
  curl_easy_getinfo(curl, CURLINFO_EFFECTIVE_URL, &eff_url);
  if (eff_url)
  {
    std::string effective_url_str(eff_url);

    // 只有当有效 URL 与请求的 URL 不同时才认为是跳转
    if (original_url != effective_url_str)
    {
      bool redirect_changed = false;
      {
        std::lock_guard<std::mutex> state_lock(m_effective_url_mutex);
        if (m_effective_url != effective_url_str)
        {
          m_effective_url = effective_url_str;
          redirect_changed = true;
        }
      }
      if (redirect_changed)
      {
        kodi::Log(ADDON_LOG_DEBUG, "FastVFS: %s detected redirect: %s -> %s", context_name, original_url.c_str(), effective_url_str.c_str());

        // strm 直链常以 .strm / 无扩展名开头, 302 后才指向真正的媒体文件
        // (例如 ISO)。用最终 URL 重新识别媒体类型, 使 ISO 尾块预读 + LRU
        // 加速在 302 后同样生效 (用户要求: strm 302 ISO 播放并加速)。
        RefreshMediaTypeFromUrl(effective_url_str);
      }

      // 如果发生了跳转，尝试从最终响应中获取正确的文件大小
      int64_t new_size = 0;
      struct curl_header *h = nullptr;

      // 1. 尝试 Content-Range (Worker/DownloadRange 常用)
      if (curl_easy_header(curl, "Content-Range", 0, CURLH_HEADER, -1, &h) == CURLHE_OK)
      {
        if (h && h->value)
        {
          std::string cr(h->value);
          auto pos = cr.find('/');
          if (pos != std::string::npos)
          {
            std::string total_str = cr.substr(pos + 1);
            if (total_str != "*" && !total_str.empty())
            {
              try
              {
                new_size = std::stoll(total_str);
              }
              catch (const std::exception &)
              {
                // Content-Range 格式异常：保留原有 size 估算，不打断下载
                kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Invalid Content-Range total '%s', keeping current size",
                          total_str.c_str());
              }
            }
          }
        }
      }

      // 2. 如果没找到 Range，且是 200 OK (非 Partial)，尝试 Content-Length
      if (new_size <= 0)
      {
        long response_code = 0;
        curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &response_code);
        if (response_code == 200)
        {
          curl_off_t cl = -1;
          if (curl_easy_getinfo(curl, CURLINFO_CONTENT_LENGTH_DOWNLOAD_T, &cl) == CURLE_OK && cl > 0)
          {
            new_size = (int64_t)cl;
          }
          else
          {
            new_size = 0;
          }
        }
      }

      // 更新大小 (如果此时我们不知道大小，或者大小不一致)
      const int64_t old_size = m_total_size.load(std::memory_order_relaxed);
      if (new_size > 0 && (old_size == 0 || old_size != new_size))
      {
        kodi::Log(ADDON_LOG_DEBUG, "FastVFS: [%s] Redirect target provided new size: %lld (Old: %lld)", context_name, (long long)new_size, (long long)old_size);
        m_total_size.store(new_size, std::memory_order_relaxed);
      }
    }
  }
}

CCurlBuffer::CCurlBuffer()
    : m_user_agent(kodi::network::GetUserAgent())
{
}

CCurlBuffer::~CCurlBuffer()
{
  Close();
}

void CCurlBuffer::Close()
{
  // 防止析构函数与显式调用之间的双重关闭
  if (m_closed)
    return;
  m_closed = true;

  kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Close() called, logical pos=%lld, ForWrite=%d", m_logical_position, m_for_write);

  // ----- 写入模式清理 (Write Mode Cleanup) -----
  if (m_for_write)
  {
    // Signal EOF to UploadReadCallback so curl finishes the PUT request gracefully
    if (m_write_multi && m_write_curl && !m_write_error)
    {
      m_write_eof = true;
      m_write_paused = false;
      curl_easy_pause(m_write_curl, CURLPAUSE_CONT);

      // Drive multi until transfer completes
      int still_running = 1;
      while (still_running)
      {
        CURLMcode mc = curl_multi_perform(m_write_multi, &still_running);
        if (mc != CURLM_OK || !still_running)
          break;
        curl_multi_poll(m_write_multi, nullptr, 0, 1000, nullptr);
      }

      // Check final HTTP status
      CURLMsg *msg = nullptr;
      int msgs_left = 0;
      while ((msg = curl_multi_info_read(m_write_multi, &msgs_left)))
      {
        if (msg->msg == CURLMSG_DONE)
        {
          long code = 0;
          curl_easy_getinfo(m_write_curl, CURLINFO_RESPONSE_CODE, &code);
          if (msg->data.result != CURLE_OK || code >= 400)
            kodi::Log(ADDON_LOG_ERROR, "FastVFS: OpenForWrite upload finished with error. HTTP=%ld, CurlCode=%d", code, msg->data.result);
          else
            kodi::Log(ADDON_LOG_DEBUG, "FastVFS: OpenForWrite upload finished successfully. HTTP=%ld", code);
        }
      }
    }

    if (m_write_multi && m_write_curl)
    {
      curl_multi_remove_handle(m_write_multi, m_write_curl);
    }
    if (m_write_curl)
    {
      curl_easy_cleanup(m_write_curl);
      m_write_curl = nullptr;
    }
    if (m_write_multi)
    {
      curl_multi_cleanup(m_write_multi);
      m_write_multi = nullptr;
    }
    m_for_write = false;
    m_write_error = false;
    m_write_eof = false;
    m_write_buffer = nullptr;
    m_write_buffer_size = 0;
    m_write_buffer_pos = 0;
    m_write_paused = false;

    // 写模式同样需要释放自定义请求头
    if (m_custom_header_list)
    {
      curl_slist_free_all(m_custom_header_list);
      m_custom_header_list = nullptr;
    }
    return;
  }

  // ----- 读取模式清理 (Read Mode Cleanup) -----
  // 1. 停止标志：与 Wait 使用同一把锁修改，避免 predicate 检查与 wait 之间的丢失唤醒
  {
    std::lock_guard<std::mutex> lock(m_ring_buffer_mutex);
    m_is_running = false;
    m_cv_reader.notify_all();
    m_cv_writer.notify_all();
  }

  // 2. 等待工作线程结束
  // 3. (join)
  if (m_worker_thread.joinable())
  {
    auto t0 = std::chrono::steady_clock::now();
    m_worker_thread.join();
    auto t1 = std::chrono::steady_clock::now();
    auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(t1 - t0).count();
    kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Worker join wait time: %lld ms", (long long)ms);
  }

  // Cleanup custom header list from protocol options
  if (m_custom_header_list)
  {
    curl_slist_free_all(m_custom_header_list);
    m_custom_header_list = nullptr;
  }
}

// -----------------------------------------------------------------------------------------
// ResetForReuse: 延迟关闭复用时重置逻辑状态 (Worker 线程保持运行)
// -----------------------------------------------------------------------------------------
void CCurlBuffer::ResetForReuse()
{
  {
    std::lock_guard<std::mutex> lock(m_ring_buffer_mutex);
    m_logical_position = 0;
    m_closed = false; // 防御性重置: 确保复用后 Close() 能正常执行

    // 清除上一次会话遗留的瞬时状态，否则复用后 Read() 会在首帧立即误判 EOF/错误返回。
    // Worker 线程与 RingBuffer 中已缓存的数据保持原样，继续复用。
    m_has_error = false;
    m_is_eof = false;
    m_abort_transfer = false;
    m_trigger_reset = false;
    m_reset_target_pos = 0;
  }
  m_worker_http_status.store(0, std::memory_order_relaxed);

  // 注意: 不重置 m_is_first_read — 延迟关闭复用时已有缓存数据，无需快速首读
  // Read() 如需新位置数据会通过 m_trigger_reset 通知 Worker 跳转
  kodi::Log(ADDON_LOG_DEBUG, "FastVFS: ResetForReuse() -> logical pos reset, cleared prior EOF/error flags, worker kept running");
}

// -----------------------------------------------------------------------------------------
// Helper: Detect Double Encoding
// -----------------------------------------------------------------------------------------
static bool IsLikelyDoubleEncoded(const std::string &url)
{
  // 特征: 出现超过一次 %25 且后面紧跟两个十六进制字符 (0-9, A-F)
  // 根据请求：检测二次编码时，要出现两次 %25[HEX][HEX] 才认为是二次编码
  int count = 0;
  size_t pos = 0;
  while ((pos = url.find("%25", pos)) != std::string::npos)
  {
    if (pos + 4 < url.length())
    {
      char h1 = url[pos + 3];
      char h2 = url[pos + 4];
      if (isxdigit(h1) && isxdigit(h2))
      {
        count++;
        if (count >= 2)
          return true;
      }
    }
    pos += 3;
  }
  return false;
}

static void FixDoubleEncoding(std::string &url)
{
  // 安全修复: 仅当 %25 后面跟着两个 HEX 字符时，才将其替换为 %
  size_t pos = 0;
  while ((pos = url.find("%25", pos)) != std::string::npos)
  {
    bool is_double_encoded = false;
    if (pos + 4 < url.length())
    {
      char h1 = url[pos + 3];
      char h2 = url[pos + 4];
      if (isxdigit(h1) && isxdigit(h2))
      {
        is_double_encoded = true;
      }
    }

    if (is_double_encoded)
      url.replace(pos, 3, "%");
    // 替换后变成了 %XX，只向前推进 1，防止三重编码死循环；否则跳过整个 %XX。
    pos += is_double_encoded ? 1 : 3;
  }
}

static size_t DiscardWriteCallback(char *ptr, size_t size, size_t nmemb, void *userdata)
{
  (void)ptr;
  (void)userdata;
  return size * nmemb;
}

static std::string StripUrlCredentials(const std::string &url)
{
  const size_t scheme_end = url.find("://");
  if (scheme_end == std::string::npos)
    return url;

  const size_t authority_start = scheme_end + 3;
  const size_t path_start = url.find_first_of("/?#", authority_start);
  const size_t at = url.find('@', authority_start);
  if (at == std::string::npos || (path_start != std::string::npos && at > path_start))
    return url;

  return url.substr(0, authority_start) + url.substr(at + 1);
}

bool CCurlBuffer::ExecuteSimpleRequest(const kodi::addon::VFSUrl &url,
                                       const char *method,
                                       const std::vector<std::string> &headers)
{
  m_file_url = url.GetURL();
  m_safe_url = url.GetRedacted(); // 日志脱敏，避免泄露 URL 内嵌凭据
  ParseProtocolOptions(m_file_url);

  const size_t pipe_pos = m_file_url.find('|');
  if (pipe_pos != std::string::npos)
    m_file_url.resize(pipe_pos);

  if (IsLikelyDoubleEncoded(m_file_url))
    FixDoubleEncoding(m_file_url);

  ClearEffectiveUrl();
  m_username = url.GetUsername();
  m_password = url.GetPassword();

  CURL *curl = curl_easy_init();
  if (!curl)
    return false;

  // 先把 m_custom_header_list 的条目追加到 request_headers，再合并传入的 headers，
  // 避免 CURLOPT_HTTPHEADER 覆盖 SetupBaseCurlOptions 已设置的自定义协议头
  struct curl_slist *request_headers = nullptr;
  if (m_custom_header_list)
  {
    // curl_slist is an intrusive singly-linked list, not an STL container.
    // cppcheck-suppress useStlAlgorithm
    for (curl_slist *node = m_custom_header_list; node; node = node->next)
      request_headers = curl_slist_append(request_headers, node->data);
  }
  std::for_each(headers.begin(), headers.end(), [&](const std::string &header) {
    request_headers = curl_slist_append(request_headers, header.c_str());
  });

  SetupBaseCurlOptions(curl, FixDavProtocol(m_file_url));
  curl_easy_setopt(curl, CURLOPT_CUSTOMREQUEST, method);
  curl_easy_setopt(curl, CURLOPT_NOBODY, 1L);
  curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, DiscardWriteCallback);
  if (request_headers)
    curl_easy_setopt(curl, CURLOPT_HTTPHEADER, request_headers);

  CURLcode res = curl_easy_perform(curl);
  long response_code = 0;
  curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &response_code);

  if (request_headers)
    curl_slist_free_all(request_headers);
  curl_easy_cleanup(curl);

  const bool ok = (res == CURLE_OK && response_code >= 200 && response_code < 300);
  if (!ok)
  {
    kodi::Log(ADDON_LOG_WARNING,
              "FastVFS: %s failed. Curl=%d HTTP=%ld URL=%s",
              method, res, response_code, m_safe_url.c_str());
  }
  return ok;
}

// 安全整数解析：strtol 可报告非法输入/溢出，替换不检查错误的 atoi
static int ParseIntStrict(const char *text, int fallback = 0)
{
  if (!text || !*text)
    return fallback;
  char *end = nullptr;
  errno = 0;
  long value = std::strtol(text, &end, 10);
  if (errno != 0 || end == text || *end != '\0' ||
      value < INT_MIN || value > INT_MAX)
    return fallback;
  return static_cast<int>(value);
}

bool CCurlBuffer::DeleteUrl(const kodi::addon::VFSUrl &url)
{
  return ExecuteSimpleRequest(url, "DELETE");
}

bool CCurlBuffer::RenameUrl(const kodi::addon::VFSUrl &url, const kodi::addon::VFSUrl &url2)
{
  std::string destination = url2.GetURL();
  const size_t pipe_pos = destination.find('|');
  if (pipe_pos != std::string::npos)
    destination.resize(pipe_pos);
  if (IsLikelyDoubleEncoded(destination))
    FixDoubleEncoding(destination);

  destination = StripUrlCredentials(FixDavProtocol(destination));
  return ExecuteSimpleRequest(url, "MOVE", {"Destination: " + destination});
}

bool CCurlBuffer::DirectoryExistsUrl(const kodi::addon::VFSUrl &url)
{
  return Stat(url) && IsDirectory();
}

bool CCurlBuffer::RemoveDirectoryUrl(const kodi::addon::VFSUrl &url)
{
  return ExecuteSimpleRequest(url, "DELETE");
}

bool CCurlBuffer::CreateDirectoryUrl(const kodi::addon::VFSUrl &url)
{
  return ExecuteSimpleRequest(url, "MKCOL");
}

std::string CCurlBuffer::UrlDecode(const std::string &encoded)
{
  std::string result;
  result.reserve(encoded.size());
  for (size_t i = 0; i < encoded.size(); ++i)
  {
    if (encoded[i] == '%' && i + 2 < encoded.size() &&
        isxdigit(static_cast<unsigned char>(encoded[i + 1])) &&
        isxdigit(static_cast<unsigned char>(encoded[i + 2])))
    {
      const char hex[] = {encoded[i + 1], encoded[i + 2], '\0'}; // 常量数组 (cppcheck constVariable)
      result += static_cast<char>(std::strtol(hex, nullptr, 16));
      i += 2;
    }
    else if (encoded[i] == '+')
    {
      result += ' ';
    }
    else
    {
      result += encoded[i];
    }
  }
  return result;
}

void CCurlBuffer::ParseProtocolOptions(const std::string &original_url)
{
  // Reset all protocol options to defaults (match CurlFile constructor defaults)
  m_referer.clear();
  m_custom_accept_encoding.clear();
  m_httpauth.clear();
  m_cookie.clear();
  m_cipherlist.clear();
  m_custom_request.clear();
  m_connect_timeout_override = 0;
  m_redirect_limit = -1;
  m_fail_on_error = false;
  m_verify_peer = true;
  if (m_custom_header_list)
  {
    curl_slist_free_all(m_custom_header_list);
    m_custom_header_list = nullptr;
  }

  size_t pipe_pos = original_url.find('|');
  if (pipe_pos == std::string::npos)
    return;

  std::string options_str = original_url.substr(pipe_pos + 1);
  if (options_str.empty())
    return;

  kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Parsing protocol options (%zu bytes, values redacted)", options_str.size());

  size_t pos = 0;
  while (pos < options_str.size())
  {
    size_t amp_pos = options_str.find('&', pos);
    std::string token = options_str.substr(pos, amp_pos - pos);
    pos = (amp_pos == std::string::npos) ? options_str.size() : amp_pos + 1;

    if (token.empty())
      continue;

    size_t eq_pos = token.find('=');
    if (eq_pos == std::string::npos)
      continue;

    std::string key_decoded = UrlDecode(token.substr(0, eq_pos));
    std::string value = UrlDecode(token.substr(eq_pos + 1));

    std::string key = key_decoded;
    std::transform(key.begin(), key.end(), key.begin(), ::tolower);

    // ---- 精确匹配 Kodi CurlFile 支持的参数 ----
    if (key == "auth")
    {
      m_httpauth = value;
      std::transform(m_httpauth.begin(), m_httpauth.end(), m_httpauth.begin(), ::tolower);
      if (m_httpauth.empty())
        m_httpauth = "any";
    }
    else if (key == "referer")
    {
      m_referer = value;
    }
    else if (key == "user-agent")
    {
      m_user_agent = value;
    }
    else if (key == "cookie")
    {
      m_cookie = value;
    }
    else if (key == "acceptencoding" || key == "encoding")
    {
      m_custom_accept_encoding = (value == "all") ? "" : value;
    }
    else if (key == "accept-charset")
    {
      // FastVFS doesn't have charset handling, pass as custom header
      m_custom_header_list = curl_slist_append(m_custom_header_list,
                                               ("Accept-Charset: " + value).c_str());
    }
    else if (key == "noshout" && value == "true")
    {
      // icecast/shoutcast metadata skip — not applicable to FastVFS, ignore
    }
    else if (key == "seekable" && value == "0")
    {
      // icecast "seekable=0" 不涉及 FastVFS 的 Range 判定，忽略
    }
    else if (key == "sslcipherlist")
    {
      m_cipherlist = value;
    }
    else if (key == "connection-timeout")
    {
      m_connect_timeout_override = strtol(value.c_str(), nullptr, 10);
    }
    else if (key == "failonerror")
    {
      m_fail_on_error = (value == "true");
    }
    else if (key == "redirect-limit")
    {
      m_redirect_limit = strtol(value.c_str(), nullptr, 10);
    }
    else if (key == "verifypeer")
    {
      if (value == "false")
        m_verify_peer = false;
    }
    else if (key == "postdata")
    {
      // POST data — not applicable for streaming VFS, ignore
    }
    else if (key == "active-remote")
    {
      // DACP remote control — pass as header (match CurlFile behavior)
      m_custom_header_list = curl_slist_append(m_custom_header_list,
                                               ("active-remote: " + value).c_str());
    }
    else if (key == "customrequest")
    {
      // 与 CurlFile 一致: 存储 value，在 SetupBaseCurlOptions 中通过 CURLOPT_CUSTOMREQUEST 应用
      m_custom_request = value;
    }
    else
    {
      // ---- Fallback: 未匹配参数直接作为 HTTP 头 (与 CurlFile 一致) ----
      // 以 '!' 开头时去掉 '!' 后作为请求头名称（使用已解码的原始大小写）。
      const bool force_header = !key.empty() && key[0] == '!';
      const std::string header_name = force_header ? key_decoded.substr(1) : key_decoded;
      m_custom_header_list = curl_slist_append(m_custom_header_list,
                                               (header_name + ": " + value).c_str());
    }
  }
}

bool CCurlBuffer::Stat(const kodi::addon::VFSUrl &url)
{
  m_file_url = url.GetURL();
  m_safe_url = url.GetRedacted();   // 日志脱敏，避免泄露 URL 内嵌凭据
  m_original_kodi_url = m_file_url; // 保存原始 URL 用于延迟关闭缓存 key
  kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Stat() called, URL=%s", m_safe_url.c_str());

  // 每次 Stat 都重置这些由探测结果驱动的状态，避免沿用上一次实例状态
  ClearEffectiveUrl();
  m_total_size.store(0, std::memory_order_relaxed);
  m_support_range = false;
  m_is_directory = false;
  m_mod_time = 0;
  m_access_time = 0;
  m_worker_http_status.store(0, std::memory_order_relaxed);

  // Parse Kodi protocol options (after '|') before stripping them from the URL
  ParseProtocolOptions(m_file_url);

  // Remove Kodi options (after '|') from the URL for libcurl
  // libcurl doesn't handle '|' and would send it to the server causing 400 errors
  size_t pipe_pos = m_file_url.find('|');
  if (pipe_pos != std::string::npos)
  {
    m_file_url.resize(pipe_pos);
  }

  // [Detection] 检测二次编码
  if (IsLikelyDoubleEncoded(m_file_url))
  {
    kodi::Log(ADDON_LOG_WARNING, "FastVFS: [Warning] Possible double-encoded URL detected (Count >= 2)! (Contains %%25+Hex)");
    kodi::Log(ADDON_LOG_WARNING, "FastVFS: Original URL: %s", m_safe_url.c_str());

    std::string fixed_url_preview = m_file_url;
    FixDoubleEncoding(fixed_url_preview);
    kodi::Log(ADDON_LOG_WARNING, "FastVFS: Fixed URL (Preview): %s", RedactUrlString(fixed_url_preview).c_str());

    // [Reserved] 自动修复代码保留但不执行
    if (false)
      FixDoubleEncoding(m_file_url);
  }

  m_username = url.GetUsername();
  m_password = url.GetPassword();

  // [Init] 初始化 Video 标志 (覆盖主流视频/蓝光封装格式, 供加速范围判定)
  RefreshMediaTypeFromUrl(m_file_url);

  // 初始化通用变量
  bool success = false;
  int64_t final_size = 0;
  long response_code = 0;
  CURLcode res = CURLE_FAILED_INIT;

  CURL *curl = GetCurlHandleFromPool();
  if (!curl)
    return false;

  // 重置 Handle
  curl_easy_reset(curl);

  std::string target_url = m_file_url;

  // Determine WebDAV flag based on actual request target (after redirect resolution).
  // Covers all aliases declared in addon.xml: dav/davs/webdav/webdavs.
  bool isWebDav = IsWebDavScheme(target_url);

  // Fix dav:// -> http:// for curl compatibility
  target_url = FixDavProtocol(target_url);

  // =========================================================================
  // 策略分支: WebDAV (PROPFIND) vs HTTP (HEAD)
  // =========================================================================

  struct curl_slist *headers = nullptr;
  std::string resp_body;

  {
    char errbuf[CURL_ERROR_SIZE]; // 作用域收缩至使用它的块内 (cppcheck variableScope)
    curl_easy_reset(curl);
    errbuf[0] = 0;
    curl_easy_setopt(curl, CURLOPT_ERRORBUFFER, errbuf);

    if (isWebDav)
    {
      // WebDAV Setup
      SetupStatWebDavOptions(curl, target_url, &headers);

      curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, +[](void *buffer, size_t size, size_t nmemb, void *userp) -> size_t
                       {
                std::string* s = static_cast<std::string*>(userp);
                s->append(static_cast<const char*>(buffer), size * nmemb);
                return size * nmemb; });
      curl_easy_setopt(curl, CURLOPT_WRITEDATA, &resp_body);
    }
    else
    {
      // HTTP HEAD Setup
      SetupStatHeadOptions(curl, target_url);
    }

    res = curl_easy_perform(curl);
    curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &response_code);

    // Clean headers
    if (headers)
    {
      curl_slist_free_all(headers);
      headers = nullptr;
    }

    if (res != CURLE_OK)
    {
      // ISO 内部探测路径（如 emby 展开的 VIDEO_TS.IFO/index.bdmv）连接失败
      // 属正常探测：服务端没有该路径或本地代理尚未就绪，降级 DEBUG 避免刷屏。
      // 封面图片探测同理。真实视频文件的网络故障保留 ERROR 便于排障。
      // [Fix] CURLE_OPERATION_TIMEDOUT(28, 低速超时)在 Stat 探测阶段是瞬时的:
      // 探测请求只取头部/1 字节, 115 等网盘冷启动 5 秒内不足 1 字节很常见,
      // 后续有 GET fallback 兜底, 不影响播放, 降级 DEBUG 避免误报 ERROR。
      const bool expected = IsIsoInternalProbePath(m_file_url) || IsArtworkProbePath(m_file_url) ||
                            res == CURLE_OPERATION_TIMEDOUT;
      const ADDON_LOG level = expected ? ADDON_LOG_DEBUG : ADDON_LOG_ERROR;
      kodi::Log(level, "FastVFS: Stat %s Error %d. Detail: %s", isWebDav ? "WebDAV" : "HTTP", res, errbuf);
      ClearEffectiveUrl();
    }
  }

  if (isWebDav)
  {
    // --- 日志分级：ISO 内部探测路径的 404/500 是 libbluray 正常探测，降级 DEBUG ---
    // libbluray 把 ISO 当虚拟文件系统，会 Stat 其中的 AACS/Unit_Key_RO.inf、
    // BDMV/META/TN 等内部路径；这些在 WebDAV 服务端并不存在，404/500 属预期，
    // 用 ERROR 记录会造成刷屏（日志出现 "Skipped 153 duplicate messages"）。
    // 真实网络故障（curl 错误、非探测路径的 5xx）仍保留 ERROR，便于排障。
    if (res != CURLE_OK || (response_code != 200 && response_code != 207))
    {
      // 探测路径的任何失败（连接失败 Code 7 / 404 / 403 / 500）都属预期，降级 DEBUG。
      // 封面图片探测 (folder.jpg 等) 的失败同样是预期: 媒体项没有封面时服务端返回 404。
      // 真实视频路径的非 404 故障仍保留 ERROR。
      const bool iso_probe = IsIsoInternalProbePath(m_file_url);
      const bool art_probe = IsArtworkProbePath(m_file_url);
      const bool expected = iso_probe || art_probe || response_code == 404 || response_code == 410;
      const ADDON_LOG level = expected ? ADDON_LOG_DEBUG : ADDON_LOG_ERROR;
      kodi::Log(level, "FastVFS: Stat WebDAV %s! Res=%d, Code=%ld, URL=%s",
                expected ? "miss (expected)" : "Failed", res, response_code,
                m_safe_url.c_str());
      if (res != CURLE_OK && !expected)
        kodi::Log(ADDON_LOG_ERROR, "FastVFS: Curl Error: %s", curl_easy_strerror(res));
    }
    else
    {
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Stat WebDAV Success. Code=%ld, BodyLen=%zu", response_code, resp_body.size());
    }
    // ----------------------

    if (res == CURLE_OK && (response_code == 207 || response_code == 200))
    {
      // 假设 WebDAV 都支持 Range (通常如此)
      m_support_range = true;

      // 解析 XML Body
      std::string body_lower = resp_body;
      std::transform(body_lower.begin(), body_lower.end(), body_lower.begin(), ::tolower);

      // 1. 检查是否为目录
      if (body_lower.find(":collection/>") != std::string::npos || body_lower.find("<collection/>") != std::string::npos)
      {
        m_is_directory = true;
        final_size = 0;
      }
      else
      {
        m_is_directory = false;

        // 2. 解析大小 getcontentlength
        // 格式: <d:getcontentlength>12345</d:getcontentlength>
        size_t pos = body_lower.find("getcontentlength>");
        if (pos != std::string::npos)
        {
          size_t start = pos + 17; // len("getcontentlength>")
          size_t end = body_lower.find('<', start);
          if (end != std::string::npos)
          {
            std::string size_str = body_lower.substr(start, end - start);
            try
            {
              final_size = std::stoll(size_str);
            }
            catch (...)
            {
            }
          }
        }

        // 3. 解析时间 getlastmodified
        // 注意：这里需要去原始 resp_body 找，因为 curl_getdate 需要正确的大小写
        pos = body_lower.find("getlastmodified>");
        if (pos != std::string::npos)
        {
          size_t start = pos + 16;
          size_t end = body_lower.find('<', start);
          if (end != std::string::npos)
          {
            std::string date_str = resp_body.substr(start, end - start);
            time_t t = curl_getdate(date_str.c_str(), nullptr);
            if (t > 0)
              m_mod_time = t;
          }
        }
      }

      // 既然 PROPFIND 成功，我们将 response_code 视为 200 以兼容后续 Cache 逻辑
      if (response_code == 207)
        response_code = 200;
    }
  }
  else
  {
    // -------------------------------------------------------------
    // HTTP/HTTPS 通用路径: 解析 HEAD 请求结果
    // -------------------------------------------------------------
    // 注意：请求已在上方统一循环中执行，这里仅处理 Response Header

    struct curl_header *h = nullptr;
    int64_t content_length = -1;
    curl_off_t cl = -1;

    if (curl_easy_getinfo(curl, CURLINFO_CONTENT_LENGTH_DOWNLOAD_T, &cl) == CURLE_OK && cl >= 0)
      content_length = (int64_t)cl;

    // 获取 Last-Modified
    long file_time = -1;
    if (curl_easy_getinfo(curl, CURLINFO_FILETIME, &file_time) == CURLE_OK && file_time > 0)
      m_mod_time = (time_t)file_time;

    // 检查 Accept-Ranges
    bool explicit_accept_ranges = false;
    if (curl_easy_header(curl, "Accept-Ranges", 0, CURLH_HEADER, -1, &h) == CURLHE_OK)
    {
      if (h && h->value && std::string(h->value).find("bytes") != std::string::npos)
        explicit_accept_ranges = true;
    }

    // 检查 Transfer-Encoding: chunked (仅供日志)
    bool is_chunked = false;
    if (curl_easy_header(curl, "Transfer-Encoding", 0, CURLH_HEADER, -1, &h) == CURLHE_OK)
    {
      if (h && h->value && std::string(h->value).find("chunked") != std::string::npos)
        is_chunked = true;
    }
    kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Stat header probe: HTTP=%ld, Accept-Ranges=%s, Chunked=%s",
              response_code, explicit_accept_ranges ? "yes" : "no", is_chunked ? "yes" : "no");

    // 检查 Content-Range
    int64_t content_range_len = 0;
    if (curl_easy_header(curl, "Content-Range", 0, CURLH_HEADER, -1, &h) == CURLHE_OK)
    {
      // 格式: bytes 0-0/123456
      if (h && h->value)
      {
        std::string cr(h->value);
        auto pos = cr.find('/');
        if (pos != std::string::npos)
        {
          std::string total_str = cr.substr(pos + 1);
          if (total_str != "*" && !total_str.empty())
          {
            try
            {
              content_range_len = std::stoll(total_str);
            }
            catch (...)
            {
            }
          }
        }
      }
    }

    // 尝试判断是否为目录
    bool apparent_directory = false;
    char *ct = nullptr;
    if (curl_easy_getinfo(curl, CURLINFO_CONTENT_TYPE, &ct) == CURLE_OK && ct)
    {
      std::string contentType(ct);
      std::transform(contentType.begin(), contentType.end(), contentType.begin(), ::tolower);
      if (contentType.find("httpd/unix-directory") != std::string::npos)
      {
        apparent_directory = true;
      }

      // [Fix] Content-Type 兜底识别视频:
      // Emby/Jellyfin 直链常无扩展名 (如 .../m-207-363-m-546F...), URL 判定为
      // ext=unknown -> is_video=0 -> 不走 LRU/尾块加速, 4K 原盘吞吐跟不上。
      // 服务器在 HEAD 里明确返回 video/* 时补设视频标志, 让这类直链同样加速。
      // 只在尚未识别为视频时补; 图片 (image/*) / 文本 / 二进制不误判。
      if (!m_is_video.load() && !m_file_url.empty() && m_file_url.back() != '/' &&
          !IsArtworkProbePath(m_file_url) &&
          (contentType.rfind("video/", 0) == 0 ||
           contentType.find("application/matroska") != std::string::npos))
      {
        m_is_video = true;
        kodi::Log(ADDON_LOG_DEBUG,
                  "FastVFS: Media type refined from Content-Type=%s -> is_video=1 (no URL ext)",
                  ct);
      }
    }

    if ((!m_file_url.empty() && m_file_url.back() == '/') || apparent_directory)
    {
      m_is_directory = true;
    }
    else
    {
      m_is_directory = false;
    }

    // 提前定义 fallback 变量并检查文件类型
    bool need_fallback = false;

    // 对 .bdmv, .IFO, .BDM 等蓝光结构及图片文件，不做 fallback
    // 这些通常确实是小文件 且大多是kodi在频繁的扫文件夹，如果使用get，会穿透webdav缓存，直接访问源服务器，导致账号被风控
    std::string check_ext = GetFileExtensionFromUrl(m_file_url);
    bool is_sensitive_file = (check_ext == "bdmv" || check_ext == "ifo" || check_ext == "bdm" ||
                              check_ext == "jpg" || check_ext == "png" || check_ext == "tbn");

    // 检测 Emby-Next-Gen 图片占位响应 (Server: Emby-Next-Gen + Content-Type: image/unknown)
    // next-gen 的 HEAD 对图片返回 Content-Length: 0 的占位响应，不能 fallback GET，
    // 否则 GET 会消费掉一次性的 delayed_content，导致后续 Worker 下载时收到 404
    bool is_emby_nextgen_picture_placeholder = false;
    if (curl_easy_header(curl, "Server", 0, CURLH_HEADER, -1, &h) == CURLHE_OK && h && h->value)
    {
      std::string server_val(h->value);
      if (server_val.find("Emby-Next-Gen") != std::string::npos && ct)
      {
        std::string ct_lower(ct);
        std::transform(ct_lower.begin(), ct_lower.end(), ct_lower.begin(), ::tolower);
        if (ct_lower.find("image/unknown") != std::string::npos)
        {
          is_emby_nextgen_picture_placeholder = true;
        }
      }
    }

    if (res == CURLE_OK)
    {
      if (response_code == 206)
      {
        m_support_range = true;
        if (content_range_len > 0)
          final_size = content_range_len;
        else if (content_length > 0)
          final_size = content_length;
      }
      else if (response_code == 200)
      {
        if (explicit_accept_ranges)
          m_support_range = true;
        else
          m_support_range = false;

        if (content_length > 0)
        {
          final_size = content_length;
        }
        else
        {
          // [Important] 无法确定长度时，则默认给 0，依靠后续逻辑判断是否需要 fallback
          final_size = 0;
        }
      }

      // 一些服务器不支持 HEAD 请求，返回 4xx 错误码；
      // 另一些 302 跳转服务器 HEAD 不跳转，需要用 GET 触发跳转获取真实大小。
      if (!is_sensitive_file && !is_emby_nextgen_picture_placeholder &&
          ((response_code >= 400 && response_code < 500) ||
           (response_code == 200 && content_length <= 0)))
      {
        need_fallback = true;
      }
    }
    else if (res == CURLE_GOT_NOTHING && !is_sensitive_file)
    {
      // 服务器对 HEAD 返回空响应，直接判定为不支持 Range、长度未知
      kodi::Log(ADDON_LOG_WARNING, "FastVFS: Stat HEAD Error 52 (Empty Reply). Decision: Range unsupported, length unknown.");
      m_support_range = false;
      final_size = 0;
      response_code = 200; // 视为成功，让后续 Cache 逻辑正确处理
    }

    if (need_fallback)
    {
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Stat HEAD failed or Size=0 (%ld). Fallback to GET 0-1...", response_code);

      curl_easy_reset(curl);
      SetupStatGetFallbackOptions(curl, target_url);

      // [Safety] 必须防止服务器忽略 Range 直接发送全量文件 (返回 200 OK)
      // 如果是这样，curl_easy_perform 会一直下载直到文件结束，导致卡死
      // 我们设置一个回调，如果数据量超过阈值 (比如 10KB)，就强制断开
      struct FallbackCtx
      {
        size_t total_received = 0;
      } fb_ctx;

      curl_easy_setopt(curl, CURLOPT_WRITEDATA, &fb_ctx);
      curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, +[](void *buffer, size_t size, size_t nmemb, void *userp) -> size_t
                       {
                         (void)buffer;
                         FallbackCtx *ctx = static_cast<FallbackCtx *>(userp);
                         size_t real_size = size * nmemb;
                         ctx->total_received += real_size;

                         // 阈值设为 10KB (Range 0-1 理论只要 2 字节)
                         if (ctx->total_received > 10 * 1024)
                         {
                           // 返回 0 会触发 CURLE_WRITE_ERROR 中断传输
                           return 0;
                         }
                         return real_size; // 丢弃数据但告诉 libcurl 已消费
                       });

      res = curl_easy_perform(curl);
      curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &response_code);

      // [Safety] 如果是被我们主动中断的 (CURLE_WRITE_ERROR)，且是因为服务器发太多数据了
      // 这通常意味着服务器是 200 OK (不支持 Range)，但也意味着 Header 已经收到了
      if (res == CURLE_WRITE_ERROR && fb_ctx.total_received > 10 * 1024)
      {
        kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Fallback GET aborted (Too much data). Server likely ignores Range.");
        // 尝试继续使用已获取的 header 信息
        res = CURLE_OK;
      }

      if (res == CURLE_OK)
      {
        if (response_code == 206)
        {
          kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Fallback GET Success. Code=206");

          // 此时 Content-Range 是必须的
          if (curl_easy_header(curl, "Content-Range", 0, CURLH_HEADER, -1, &h) == CURLHE_OK)
          {
            if (h && h->value)
            {
              std::string cr(h->value);
              auto pos = cr.find('/');
              if (pos != std::string::npos)
              {
                try
                {
                  final_size = std::stoll(cr.substr(pos + 1));
                }
                catch (...)
                {
                }
              }
            }
          }
          m_support_range = true; // 能 206 就是支持
        }
        // 处理 200 OK 的情况 (有些服务器不支持 Range，直接返 200 和 Content-Length)
        // 如果文件非常大怎么办？
        else if (response_code == 200)
        {
          kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Fallback GET Success (No Range). Code=200");

          curl_off_t http_content_length = -1;
          if (curl_easy_getinfo(curl, CURLINFO_CONTENT_LENGTH_DOWNLOAD_T, &http_content_length) == CURLE_OK && http_content_length > 0)
          {
            final_size = (int64_t)http_content_length;
          }
          // 如果是 GET 0-1 返回了 200 OK，说明不支持 Range，且返回的是完整文件
          m_support_range = false;
        }
      }
    }
  } // End of else (HTTP/HTTPS block)

  // ---------------------------------------------------------
  // 更新实例跳转地址 (如果发生了跳转)
  // ---------------------------------------------------------
  if (res == CURLE_OK)
  {
    UpdateEffectiveUrlFromCurl(curl, m_file_url, "Stat");
  }

  // ---------------------------------------------------------
  // 3. 处理 Stat 结果
  // ---------------------------------------------------------
  if (response_code == 200 || response_code == 206)
  {
    success = true;
    m_total_size.store(final_size, std::memory_order_relaxed);

    {
      std::lock_guard<std::mutex> lru_lock(g_lru_cache_mutex);
      size_t removed = g_lru_cache.InvalidateUrlVersion(m_file_url, m_mod_time);
      if (removed > 0)
      {
        kodi::Log(ADDON_LOG_INFO,
                  "FastVFS: File cache version changed, cleared stale LRU blocks for URL. URL=%s, ModTime=%lld, Removed=%zu",
                  m_safe_url.c_str(), static_cast<long long>(m_mod_time), removed);
      }
    }

    kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Stat Success (%s). Size: %lld, Range: %d, Time: %lld, IsDir: %d",
              isWebDav ? "WebDAV" : "HTTP", (long long)final_size, static_cast<int>(m_support_range.load()), (long long)m_mod_time, m_is_directory);
  }
  else
  {
    // ISO 内部探测路径（AACS/Unit_Key_RO.inf、BDMV/META/TN，以及 emby 展开的
    // VIDEO_TS.IFO/index.bdmv 等）的失败是 libbluray 读取 ISO 虚拟文件系统的
    // 正常探测，服务端本就没有这些路径，连接失败(Code 7)、403、404、410、500
    // 统一降级 DEBUG，避免 error 级刷屏。真实视频路径故障保留原级别。
    const bool iso_probe = IsIsoInternalProbePath(m_file_url);
    if (iso_probe)
    {
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Stat ISO internal probe miss. Res=%d, Code=%ld, URL=%s",
                res, response_code, m_safe_url.c_str());
    }
    else if (res == CURLE_OK && (response_code == 404 || response_code == 410))
    {
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Stat Failed (404/410). Code=%ld", response_code);
    }
    else if (IsArtworkProbePath(m_file_url))
    {
      // 封面探测失败 (403/404/500 等) 属预期, 不值得 WARNING/ERROR。
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Stat artwork probe miss. Code=%ld, URL=%s",
                response_code, m_safe_url.c_str());
    }
    else if (res == CURLE_OK && response_code == 403)
    {
      // 直链 (如 115) 带时效签名, 停止播放后再去 Stat 必然 403, 属预期。
      // 不影响已播放内容, 降级 DEBUG 避免刷屏。
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Stat Failed (403, link likely expired). URL=%s", m_safe_url.c_str());
    }
    else if (res == CURLE_OPERATION_TIMEDOUT)
    {
      // [Fix] Stat 探测阶段低速超时(28)是瞬时的, 后续有 GET fallback 兜底,
      // 降级 DEBUG 避免误报 ERROR 刷屏 (115 网盘冷启动常见)。
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Stat low-speed timeout (expected, fallback follows). Code=%ld", response_code);
    }
    else if (res == CURLE_OK && (response_code >= 400 && response_code < 500))
    {
      kodi::Log(ADDON_LOG_WARNING, "FastVFS: Stat Failed. CurCode=%d, HTTP=%ld, URL=%s", res, response_code, m_safe_url.c_str());
    }
    else
    {
      kodi::Log(ADDON_LOG_ERROR, "FastVFS: Stat Error. CurCode=%d, HTTP=%ld, URL=%s", res, response_code, m_safe_url.c_str());
    }
    success = false;
  }

  ReturnCurlHandleToPool(curl);
  return success;
}

bool CCurlBuffer::Open(const kodi::addon::VFSUrl &url)
{
  const std::string safeUrl = url.GetRedacted();
  kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Opening file: %s", safeUrl.c_str());

  // Stat() 内部会处理 URL 清理、双重编码检测、协议修复、auth 提取
  if (!Stat(url))
  {
    return false;
  }

  // -------------------------------------------------------------
  // 动态内存策略 (Dynamic Memory Policy)
  // -------------------------------------------------------------

  // 1. 如果文件长度未知 (0)，使用保守的 Buffer 大小 (10MB)
  const int64_t total_size = m_total_size.load(std::memory_order_relaxed);
  if (total_size <= 0)
  {
    m_ring_buffer_size = 10 * 1024 * 1024; // 10MB Conservative Buffer
    kodi::Log(ADDON_LOG_DEBUG, "FastVFS: [Dynamic] Unknown length (0) -> ring buffer: %zu bytes (conservative mode)", m_ring_buffer_size);
  }
  // 2. RingBuffer 大小: 若文件小于配置的 RingBuffer 大小，Buffer 仅分配文件大小
  else if (total_size < (int64_t)m_cfg_ring_size)
  {
    // 向上对齐到 64KB
    size_t aligned_size = (size_t)((total_size + 65535) / 65536) * 65536;
    m_ring_buffer_size = aligned_size;
    kodi::Log(ADDON_LOG_DEBUG, "FastVFS: [Small-file optimization] %lld bytes < RingSize(%zu) -> ring buffer: %zu bytes", (long long)total_size, m_cfg_ring_size, m_ring_buffer_size);
  }
  else
  {
    m_ring_buffer_size = m_cfg_ring_size;
  }

  kodi::Log(ADDON_LOG_DEBUG, "FastVFS: File opened successfully, size=%lld. Buffer=%zu. URL: %s", (long long)total_size, m_ring_buffer_size, m_safe_url.c_str());

  // 初始化基础状态
  m_closed = false;
  m_logical_position = 0;
  m_is_first_read = true;
  m_abort_transfer = false;
  m_trigger_reset = false;
  m_worker_http_status.store(0, std::memory_order_relaxed);
  // 重置运行状态确保安全
  m_is_running = false;

  return true;
}

void CCurlBuffer::StartWorker()
{
  if (m_is_running.load(std::memory_order_acquire))
    return;

  // 上一轮 Worker 若已退出（例如 curl handle 获取失败），先 join 后再重启，避免 joinable 卡死
  if (m_worker_thread.joinable())
    m_worker_thread.join();

  if (m_ring_buffer_size == 0)
    return;

  kodi::Log(ADDON_LOG_DEBUG, "FastVFS: [Lazy Init] Allocating ring buffer and starting worker thread...");

  // 复用已关闭/调整过大小的对象时，ring_buffer 尺寸必须与新的 m_ring_buffer_size 一致
  if (ring_buffer.size() != m_ring_buffer_size)
    ring_buffer.resize(m_ring_buffer_size);

  m_is_running = true;
  m_abort_transfer = false;
  m_trigger_reset = false;
  m_worker_http_status.store(0, std::memory_order_relaxed);

  {
    std::lock_guard<std::mutex> lock(m_ring_buffer_mutex);
    m_is_eof = false;
    m_has_error = false;

    // 重置缓冲区指针
    m_rb_bytes_available = 0;
    m_ring_buffer_head = 0;
    m_ring_buffer_tail = 0;

    // 如果之前发生过 Seek，这里会自动从 Seek 后的位置开始，实现快速响应
    m_download_position = m_logical_position;
  }

  m_worker_thread = std::thread(&CCurlBuffer::WorkerThread, this);

  std::stringstream ss;
  ss << m_worker_thread.get_id();
  kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Worker Thread Started. TID: %s", ss.str().c_str());
}

// -----------------------------------------------------------------------------------------
// 独立的缓存下载逻辑
// -----------------------------------------------------------------------------------------
struct CacheContext
{
  std::vector<uint8_t> *buffer = nullptr;
  size_t offset = 0;
  size_t limit = 0;
};

// libcurl write callback ABI requires void*.
// cppcheck-suppress constParameterCallback
size_t CCurlBuffer::CacheWriteCallback(void *contents, size_t size, size_t nmemb, void *userp)
{
  size_t realsize = size * nmemb;
  CacheContext *ctx = static_cast<CacheContext *>(userp);

  // 防止 size_t 加法溢出绕过检查：改用减法形式，并先钳制 offset
  if (ctx->offset >= ctx->limit)
    return 0;
  if (realsize > ctx->limit - ctx->offset)
    realsize = ctx->limit - ctx->offset;

  if (realsize > 0)
  {
    memcpy(ctx->buffer->data() + ctx->offset, contents, realsize);
    ctx->offset += realsize;
  }
  return realsize;
}

// -----------------------------------------------------------------------------------------
// Helper: Extract Host from URL (used to detect cross-domain redirects)
// -----------------------------------------------------------------------------------------
static std::string ExtractHost(const std::string &url)
{
  size_t protocol_pos = url.find("://");
  if (protocol_pos == std::string::npos)
    return "";
  size_t start = protocol_pos + 3;

  // Check for user:pass@
  size_t at_pos = url.find('@', start);
  size_t slash_pos = url.find('/', start);

  // If @ exists and is before /, start after @
  if (at_pos != std::string::npos && (slash_pos == std::string::npos || at_pos < slash_pos))
  {
    start = at_pos + 1;
  }

  size_t end = url.find('/', start);
  if (end == std::string::npos)
    return url.substr(start);
  return url.substr(start, end - start);
}

// Strip port from host:port string, e.g. "192.168.1.1:5244" -> "192.168.1.1"
static std::string ExtractHostnameOnly(const std::string &host_and_port)
{
  // Handle IPv6 literal: [::1]:port
  if (!host_and_port.empty() && host_and_port[0] == '[')
  {
    size_t bracket = host_and_port.find(']');
    if (bracket != std::string::npos)
      return host_and_port.substr(1, bracket - 1);
  }
  size_t colon = host_and_port.rfind(':');
  if (colon == std::string::npos)
    return host_and_port;
  return host_and_port.substr(0, colon);
}

// Helper: case-insensitive string compare
static bool EqualsNoCase(const std::string &a, const std::string &b)
{
  if (a.size() != b.size())
    return false;
  for (size_t i = 0; i < a.size(); ++i)
  {
    if (std::tolower(static_cast<unsigned char>(a[i])) !=
        std::tolower(static_cast<unsigned char>(b[i])))
      return false;
  }
  return true;
}

// Check if the hostname is a loopback/localhost address or matches a local interface.
// Mirrors Kodi's CNetworkBase::IsLocalHost (xbmc/network/Network.cpp)
static bool IsLocalHost(const std::string &hostname)
{
  if (hostname.empty())
    return false;

  // 127.0.0.0/8 loopback range
  if (hostname.rfind("127.", 0) == 0)
    return true;

  // IPv6 loopback
  if (hostname == "::1")
    return true;

  // "localhost" (case-insensitive)
  if (EqualsNoCase(hostname, "localhost"))
    return true;

  // Check local machine hostname
  {
    char buf[256] = {};
    if (gethostname(buf, sizeof(buf)) == 0)
    {
      buf[sizeof(buf) - 1] = '\0';
      if (EqualsNoCase(hostname, std::string(buf)))
        return true;
    }
  }

  // Check local network interface IPs
#ifdef _WIN32
  {
    ULONG bufSize = 15000;
    PIP_ADAPTER_ADDRESSES addresses = nullptr;
    ULONG ret = ERROR_BUFFER_OVERFLOW;
    for (int tries = 0; tries < 3 && ret == ERROR_BUFFER_OVERFLOW; ++tries)
    {
      addresses = (PIP_ADAPTER_ADDRESSES)malloc(bufSize);
      if (!addresses)
        break;
      ret = GetAdaptersAddresses(AF_UNSPEC, GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER,
                                 nullptr, addresses, &bufSize);
      if (ret == ERROR_BUFFER_OVERFLOW)
      {
        free(addresses);
        addresses = nullptr;
      }
    }
    if (ret == NO_ERROR && addresses)
    {
      for (PIP_ADAPTER_ADDRESSES addr = addresses; addr; addr = addr->Next)
      {
        for (PIP_ADAPTER_UNICAST_ADDRESS ua = addr->FirstUnicastAddress; ua; ua = ua->Next)
        {
          char ip[INET6_ADDRSTRLEN] = {};
          if (ua->Address.lpSockaddr->sa_family == AF_INET)
          {
            inet_ntop(AF_INET, &reinterpret_cast<const struct sockaddr_in *>(ua->Address.lpSockaddr)->sin_addr, ip, sizeof(ip));
          }
          else if (ua->Address.lpSockaddr->sa_family == AF_INET6)
          {
            inet_ntop(AF_INET6, &reinterpret_cast<const struct sockaddr_in6 *>(ua->Address.lpSockaddr)->sin6_addr, ip, sizeof(ip));
          }
          if (ip[0] && hostname == ip)
          {
            free(addresses);
            return true;
          }
        }
      }
    }
    if (addresses)
      free(addresses);
  }
#else
  {
    struct ifaddrs *ifaddr = nullptr;
    if (getifaddrs(&ifaddr) == 0)
    {
      for (struct ifaddrs *ifa = ifaddr; ifa; ifa = ifa->ifa_next)
      {
        if (!ifa->ifa_addr)
          continue;
        char ip[INET6_ADDRSTRLEN] = {};
        if (ifa->ifa_addr->sa_family == AF_INET)
        {
          auto *sin = reinterpret_cast<const struct sockaddr_in *>(ifa->ifa_addr);
          inet_ntop(AF_INET, &sin->sin_addr, ip, sizeof(ip));
        }
        else if (ifa->ifa_addr->sa_family == AF_INET6)
        {
          auto *sin6 = reinterpret_cast<const struct sockaddr_in6 *>(ifa->ifa_addr);
          inet_ntop(AF_INET6, &sin6->sin6_addr, ip, sizeof(ip));
        }
        if (ip[0] && hostname == ip)
        {
          freeifaddrs(ifaddr);
          return true;
        }
      }
      freeifaddrs(ifaddr);
    }
  }
#endif

  return false;
}

bool CCurlBuffer::DownloadRange(CURL *curl, int64_t start, int64_t length, std::vector<uint8_t> &buffer)
{
  if (!curl)
    return false;

  if (start < 0 || length <= 0)
    return false;

  int retries = 0;
  long response_code = 0;
  CacheContext ctx;
  char errbuf[CURL_ERROR_SIZE];

  while (retries < m_net_max_retries)
  {
    // 复用 SetupCurlOptions 的部分逻辑，但需要手动设置 WriteFunction
    // [Retry] 每次重试前重置 handle 状态
    curl_easy_reset(curl);
    errbuf[0] = 0;

    // 设置错误信息缓冲区
    curl_easy_setopt(curl, CURLOPT_ERRORBUFFER, errbuf);

    std::string target_url = FixDavProtocol(GetTargetUrl());

    // Use new helper
    SetupDownloadRangeOptions(curl, target_url, start, length);

    if (retries == 0) // Reduce log spam
    {
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: DownloadRange sending Range: bytes=%lld-%lld (Expect %lld bytes)",
                start, start + length - 1, length);
    }
    else
    {
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: DownloadRange Retry %d/%d. Range: %lld-%lld",
                retries, m_net_max_retries, start, start + length - 1);
    }

    // 设置回调
    ctx.buffer = &buffer;
    ctx.offset = 0;
    ctx.limit = buffer.size(); // 确保安全

    curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, CCurlBuffer::CacheWriteCallback);
    curl_easy_setopt(curl, CURLOPT_WRITEDATA, &ctx);

    CURLcode res = curl_easy_perform(curl);

    curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &response_code);

    if (res == CURLE_OK)
    {
      // ---------------------------------------------------------
      // Update Redirect Cache (如果发生了跳转)
      // ---------------------------------------------------------
      UpdateEffectiveUrlFromCurl(curl, m_file_url, "DownloadRange");

      // 检查 HTTP Code
      if (response_code >= 200 && response_code < 300)
      {
        // [安全修正] 如果下载的数据少于预期 (Short Read)，必须调整 buffer 大小
        if (ctx.offset < buffer.size())
        {
          kodi::Log(ADDON_LOG_WARNING, "FastVFS: DownloadRange Short Read. Check: %zu < %zu", ctx.offset, buffer.size());
          buffer.resize(ctx.offset);
        }
        return true; // Success!
      }
    }

    // 403/401 是服务端永久拒绝，重试不会改变结果，只会浪费数秒并刷屏。
    // 典型场景：emby 本地代理对 ISO 尾块预取返回 403（无需鉴权的探测请求）。
    // 直接放弃本次预取，交给上层按需下载，避免无谓重试。
    if (res == CURLE_OK && (response_code == 403 || response_code == 401))
    {
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: DownloadRange HTTP %ld (permanent), skip retry. Range: %lld-%lld",
                response_code, start, start + length - 1);
      return false;
    }

    // Error handling for Retry
    if (res == CURLE_OPERATION_TIMEDOUT)
    {
      kodi::Log(ADDON_LOG_WARNING, "FastVFS: DownloadRange Low Speed/Timeout. Retry... (%d/%d). Detail: %s", retries + 1, m_net_max_retries, errbuf);
    }
    else
    {
      kodi::Log(ADDON_LOG_ERROR, "FastVFS: DownloadRange failed. Code=%d, HTTP=%ld. Retry (%d/%d). Detail: %s", res, response_code, retries + 1, m_net_max_retries, errbuf);
    }

    // 清除跳转地址，确保重试时使用原始 URL 重新触发重定向
    ClearEffectiveUrl();

    retries++;
    if (retries < m_net_max_retries)
    {
      std::this_thread::sleep_for(std::chrono::milliseconds(200));
    }
  }

  return false;
}

// -----------------------------------------------------------------------------------------
// 真正的工作函数：Worker Thread 下的 Progress Callback
// -----------------------------------------------------------------------------------------
// libcurl xferinfo callback ABI requires void*.
// cppcheck-suppress constParameterCallback
static int WorkerProgressCallback(void *clientp, curl_off_t dltotal, curl_off_t dlnow, curl_off_t ultotal, curl_off_t ulnow)
{
  (void)dltotal;
  (void)dlnow;
  (void)ultotal;
  (void)ulnow;
  const CCurlBuffer *self = static_cast<const CCurlBuffer *>(clientp);

  // 1. 检查是否完全停止
  if (self && !self->m_is_running)
  {
    return 1; // Abort
  }

  // 2. 检查是否收到"瞬移"打断信号
  if (self && self->IsTransferAborted())
  {
    // 返回非零值中止传输，但不意味着线程结束，只是这次 easy_perform 结束
    return 1;
  }

  return 0;
}

void CCurlBuffer::WorkerThread()
{
  CURL *curl = GetCurlHandleFromPool();
  if (!curl)
  {
    std::lock_guard<std::mutex> lock(m_ring_buffer_mutex);
    m_has_error = true;
    m_is_running = false;
    m_cv_reader.notify_all();
    return;
  }

  int retries = 0;
  char errbuf[CURL_ERROR_SIZE];

  while (m_is_running.load())
  {
    // ---------------------------------------------------------
    // 1. 检查并执行重置 (Reset Phase) - 响应式处理
    // ---------------------------------------------------------
    if (m_trigger_reset.load(std::memory_order_acquire))
    {
      int64_t reset_target = 0;
      {
        std::lock_guard<std::mutex> lock(m_ring_buffer_mutex);
        reset_target = m_reset_target_pos.load(std::memory_order_relaxed);
        // 彻底清空 RingBuffer，断臂求生
        m_ring_buffer_head = 0;
        m_ring_buffer_tail = 0;
        m_rb_bytes_available = 0;

        // 关键: 将下载指针瞬移到新目标
        m_download_position.store(reset_target, std::memory_order_relaxed);

        m_is_eof = false;
        // 如果之前有错，Seek 是最好的恢复机会
        m_has_error = false;
        retries = 0;

        // 必须在持锁时消费信号：Seek/Read 也在这把锁下写新目标并置位，
        // 否则会清掉并发到达的新一轮 Seek。
        m_trigger_reset.store(false, std::memory_order_release);
        m_abort_transfer.store(false, std::memory_order_release);
      }
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Worker handled seek signal (Reset Triggered). Target: %lld",
                (long long)reset_target);
    }

    // ---------------------------------------------------------
    // 2. 检查 EOF 状态 (Idle/Wait Phase)
    // ---------------------------------------------------------
    const int64_t total_size = m_total_size.load(std::memory_order_relaxed);
    if (m_download_position.load(std::memory_order_relaxed) >= total_size && total_size > 0)
    {
      {
        std::lock_guard<std::mutex> lock(m_ring_buffer_mutex);
        if (!m_is_eof.load(std::memory_order_relaxed))
          m_is_eof.store(true, std::memory_order_relaxed);
        m_cv_reader.notify_all(); // 通知 Read 可以读剩下的了
      }

      // 挂起等待唤醒 (等待 Reset 信号或者退出指令)
      std::unique_lock<std::mutex> lock(m_ring_buffer_mutex);
      // 只有当 reset 被触发 (意味着有新活了) 或者要关闭时才醒来
      m_cv_writer.wait(lock, [this]
                       { return m_trigger_reset.load() || !m_is_running.load(); });

      if (!m_is_running.load())
        break;
      continue; // 醒来后继续循环，自然会进入 Step 1 处理 Reset
    }

    // ---------------------------------------------------------
    // 3. 执行下载 (Download Phase)
    // ---------------------------------------------------------

    // 每次循环（重新发起请求前）重置 Handle 状态
    curl_easy_reset(curl);
    errbuf[0] = 0;
    curl_easy_setopt(curl, CURLOPT_ERRORBUFFER, errbuf);

    std::string target_url = FixDavProtocol(GetTargetUrl());
    const int64_t download_pos = m_download_position.load(std::memory_order_relaxed);

    SetupWorkerDownloadOptions(curl, target_url, download_pos);

    kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Worker started download. Pos: %lld", (long long)download_pos);

    CURLcode res = curl_easy_perform(curl);

    if (res != CURLE_OK)
    {
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Worker download ended (Error/Aborted). Res: %d. Detail: %s", res, errbuf);
    }

    // ---------------------------------------------------------
    // Update Redirect Cache (对所有已建立连接的情况都更新，不仅限于 CURLE_OK)
    // ---------------------------------------------------------
    {
      long resp_code = 0;
      curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &resp_code);
      if (resp_code > 0)
      {
        UpdateEffectiveUrlFromCurl(curl, m_file_url, "Worker");
      }
    }

    // 运行时动态纠偏 (CURLE_OK 后的冗余检查，Header 回调已提前处理)
    if (res == CURLE_OK && !m_support_range.load(std::memory_order_relaxed))
    {
      long response_code = 0;
      curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &response_code);

      bool supports_range_now = (response_code == 206);
      if (!supports_range_now)
      {
        struct curl_header *h = nullptr;
        if (curl_easy_header(curl, "Accept-Ranges", 0, CURLH_HEADER, -1, &h) == CURLHE_OK)
        {
          if (h && h->value && std::string(h->value).find("bytes") != std::string::npos)
            supports_range_now = true;
        }
      }

      if (supports_range_now)
      {
        m_support_range.store(true, std::memory_order_relaxed);
        kodi::Log(ADDON_LOG_DEBUG, "FastVFS: [Dynamic] Worker detected final URL supports Range, re-enabled LRU/Range mode");
      }
    }

    // ---------------------------------------------------------
    // 4. 结果处理
    // ---------------------------------------------------------

    // 如果是被我们自己的 Callback 打断的 (返回 1 -> CURLE_ABORTED_BY_CALLBACK)
    // 说明这是预期的中止: WorkerProgressCallback 仅在两种情况下返回 1 ——
    //   1) !m_is_running (停止播放/关闭)
    //   2) IsTransferAborted() (Seek/Reset 瞬移)
    // 两者都是设计内行为, 不是网络故障。
    if (res == CURLE_ABORTED_BY_CALLBACK)
    {
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Worker transfer aborted by callback (seek/stop), expected.");
      // 直接 Continue，让下一次循环的 Step 1 处理 Reset
      continue;
    }

    // [Fix] HTTP 4xx/5xx: 响应体是错误页 (如 115 直链偶发 403), HandleWrite 已拒收。
    // 4xx 不一定是永久错误：302 到带时效签名的 CDN 直链后，m_effective_url 缓存的是
    // 旧签名地址；签名过期会返回 401/403/404/410。此时必须清掉缓存地址并回到原始
    // URL 重新获取新签名（LitePan /api/strm 会重新 302），而不是永久挂起等 Seek。
    const long worker_status = m_worker_http_status.load(std::memory_order_relaxed);
    if (worker_status >= 400)
    {
      const bool retryable_status =
          (worker_status == 401 || worker_status == 403 || worker_status == 404 ||
           worker_status == 408 || worker_status == 410 || worker_status == 429 ||
           worker_status >= 500);
      if (retryable_status && retries < m_net_max_retries)
      {
        kodi::Log(ADDON_LOG_WARNING,
                  "FastVFS: Worker HTTP %ld, refreshing original URL and retrying (%d/%d).",
                  worker_status, retries + 1, m_net_max_retries);
        ClearEffectiveUrl();
        {
          std::unique_lock<std::mutex> lock(m_ring_buffer_mutex);
          m_has_error = false;
          m_cv_writer.wait_for(lock, std::chrono::milliseconds(250), [this]
                               { return m_trigger_reset.load() || !m_is_running.load(); });
        }
        if (m_trigger_reset.load(std::memory_order_acquire) ||
            !m_is_running.load(std::memory_order_acquire))
          continue;
        retries++;
        continue;
      }

      kodi::Log(ADDON_LOG_WARNING,
                "FastVFS: Worker HTTP %ld %s (wait for seek).", worker_status,
                retryable_status ? "retry limit reached" : "permanent error");
      ClearEffectiveUrl();

      std::unique_lock<std::mutex> lock(m_ring_buffer_mutex);
      m_has_error = true;
      m_cv_reader.notify_all();
      m_cv_writer.wait(lock, [this]
                       { return m_trigger_reset.load() || !m_is_running.load(); });
      continue;
    }

    if (res == CURLE_OK)
    {
      // [Fix] 成功完成一次传输（或者正常EOF），应该清零重试计数器
      // 否则在不稳定的网络下，多次的小中断累积起来会导致误判为"彻底没救"
      retries = 0;

      // [Auto-Detect Total Size]
      // 如果初始 Stat 失败导致 m_total_size 为 0，而我们现在成功完成了一次下载，
      // 那么当前的 m_download_position 很可能就是真实的文件大小 (EOF)。
      // 我们需要更新 m_total_size，否则 Step 2 的 EOF 检查永远无法通过，导致无限发起 "Pos: End" 的 Range 请求 (Error 33)
      const int64_t pos = m_download_position.load(std::memory_order_relaxed);
      if (m_total_size.load(std::memory_order_relaxed) == 0 && pos > 0)
      {
        // 既然 res==OK，说明服务器认为发完了。我们信任当前的下载位置为文件末尾。
        m_total_size.store(pos, std::memory_order_relaxed);
        kodi::Log(ADDON_LOG_DEBUG, "FastVFS: [Dynamic] Runtime file size fix: 0 -> %lld (Based on EOF)", (long long)pos);
      }

      // 正常结束，这通常意味着下载完了 (EOF)
      // 虽然我们在 Step 2 检查 EOF，但这里作为防御
      {
        std::lock_guard<std::mutex> lock(m_ring_buffer_mutex);
        m_is_eof = true;
        m_cv_reader.notify_all();
      }
    }
    else
    {
      // WriteCallback 因 reset/stop 主动返回 0 时不需要计失败重试
      if (res == CURLE_WRITE_ERROR &&
          (m_trigger_reset.load() || m_abort_transfer.load() || !m_is_running.load()))
      {
        continue;
      }
      if (res == CURLE_WRITE_ERROR)
      {
        kodi::Log(ADDON_LOG_WARNING, "FastVFS: Worker transfer stopped by write callback (buffer/error).");
      }

      // [New] 针对低速/超时错误的专门处理
      if (res == CURLE_OPERATION_TIMEDOUT)
      {
        kodi::Log(ADDON_LOG_WARNING, "FastVFS: Worker Low Speed/Timeout. Retry... (%d/%d)", retries + 1, m_net_max_retries);
      }
      else
      {
        kodi::Log(ADDON_LOG_ERROR, "FastVFS: Curl error: %d. Retry %d/%d", res, retries, m_net_max_retries);
      }

      // 发生错误时清除跳转地址，确保重试时使用原始 URL 重新触发重定向
      ClearEffectiveUrl();

      // [优化] 如果连接断开但缓冲区数据充足，先消耗缓冲区，避免立即重连
      // 场景: 暂停很久 -> 服务器断连 -> Keepalive 发现报错 -> 此时 Buffer 可能是满的
      // 如果立即重连，会因为 Buffer 满进入 HandleWrite 等待，导致新的连接又 Idle 很久再次被断
      {
        std::unique_lock<std::mutex> lock(m_ring_buffer_mutex);
        // 阈值设定: 90% RingBuffer
        // 注意: 设置为 90% 意味着只有缓冲非常满时才暂停重连。如果只想保持基本播放，可以调低比例。
        size_t wait_threshold = (size_t)(m_ring_buffer_size * 0.9);

        if (m_rb_bytes_available > wait_threshold)
        {
          kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Connection dropped but buffer sufficient (%zu > %zu). Pausing reconnect...", m_rb_bytes_available, wait_threshold);

          // 挂起 Worker，直到:
          // 1. 缓冲区数据下降到阈值以下 (说明开始播放消耗了)
          // 2. 收到 Reset 信号 (用户拖动进度条)
          // 3. 插件停止
          m_cv_writer.wait(lock, [this, wait_threshold]
                           { return m_rb_bytes_available < wait_threshold || m_trigger_reset.load() || !m_is_running.load(); });

          if (m_trigger_reset.load())
            kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Reset signal received during pause, reconnecting immediately...");
          else if (m_is_running.load())
            kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Buffer level dropped (below threshold), resuming reconnect...");
        }
      }

      // Seek/关闭到达时立刻回到 Step 1/退出，不要白等 1 秒退避
      if (m_trigger_reset.load() || !m_is_running.load())
        continue;

      retries++;
      if (retries > m_net_max_retries)
      {
        // 出错后挂起，等待 Seek 救活它
        std::unique_lock<std::mutex> lock(m_ring_buffer_mutex);
        m_has_error = true;
        m_cv_reader.notify_all();
        m_cv_writer.wait(lock, [this]
                         { return m_trigger_reset.load() || !m_is_running.load(); });
      }
      else
      {
        std::this_thread::sleep_for(std::chrono::milliseconds(1000));
      }
    }
  }

  kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Worker thread exited.");
  ReturnCurlHandleToPool(curl);
}

// -----------------------------------------------------------------------------------------
// LoadKodiProxySettings: 从 guisettings.xml 中解析 Kodi 全局代理设置
// -----------------------------------------------------------------------------------------
void CCurlBuffer::LoadKodiProxySettings()
{
  // guisettings.xml 路径 (special://userdata 在 Kodi 内部用 kodi::vfs::TranslateSpecialProtocol 解析)
  std::string guisettings_path = kodi::vfs::TranslateSpecialProtocol("special://userdata/guisettings.xml");
  if (guisettings_path.empty())
  {
    kodi::Log(ADDON_LOG_WARNING, "FastVFS: LoadKodiProxySettings - cannot resolve guisettings.xml path");
    return;
  }

  tinyxml2::XMLDocument doc;
  if (doc.LoadFile(guisettings_path.c_str()) != tinyxml2::XML_SUCCESS)
  {
    kodi::Log(ADDON_LOG_WARNING, "FastVFS: LoadKodiProxySettings - cannot load guisettings.xml: %s", guisettings_path.c_str());
    return;
  }

  tinyxml2::XMLElement *root = doc.FirstChildElement("settings");
  if (!root)
  {
    kodi::Log(ADDON_LOG_WARNING, "FastVFS: LoadKodiProxySettings - guisettings.xml root is not <settings>");
    return;
  }

  bool use_proxy = false;
  int proxy_type = 0;
  std::string proxy_server;
  int proxy_port = 0;
  std::string proxy_user;
  std::string proxy_pass;

  for (tinyxml2::XMLElement *setting = root->FirstChildElement("setting");
       setting != nullptr;
       setting = setting->NextSiblingElement("setting"))
  {
    const char *id = setting->Attribute("id");
    if (!id)
      continue;
    const char *text = setting->GetText();
    if (!text)
      continue;

    std::string sid(id);
    if (sid == "network.usehttpproxy")
      use_proxy = (std::string(text) == "true");
    else if (sid == "network.httpproxytype")
      proxy_type = ParseIntStrict(text);
    else if (sid == "network.httpproxyserver")
      proxy_server = text;
    else if (sid == "network.httpproxyport")
      proxy_port = ParseIntStrict(text);
    else if (sid == "network.httpproxyusername")
      proxy_user = text;
    else if (sid == "network.httpproxypassword")
      proxy_pass = text;
  }

  if (!use_proxy || proxy_server.empty())
  {
    kodi::Log(ADDON_LOG_DEBUG, "FastVFS: LoadKodiProxySettings - Kodi proxy disabled or server empty, skipping");
    m_use_kodi_proxy = false;
    return;
  }

  m_proxy_type = proxy_type;
  m_proxy_server = proxy_server;
  m_proxy_port = proxy_port;
  m_proxy_username = proxy_user;
  m_proxy_password = proxy_pass;

  kodi::Log(ADDON_LOG_INFO,
            "FastVFS: LoadKodiProxySettings - proxy loaded: type=%d, %s:%d, user=%s",
            proxy_type, proxy_server.c_str(), proxy_port,
            proxy_user.empty() ? "(none)" : proxy_user.c_str());
}

void CCurlBuffer::SetupBaseCurlOptions(CURL *curl, const std::string &target_url)
{
  // Common settings
  curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L); // Multithreading safety
  curl_easy_setopt(curl, CURLOPT_NOPROGRESS, 1L);
  curl_easy_setopt(curl, CURLOPT_XFERINFOFUNCTION, nullptr);
  curl_easy_setopt(curl, CURLOPT_XFERINFODATA, nullptr);

  // HTTP version: 默认 HTTP/1.1, 可通过设置启用 HTTP/2
  // CURL_HTTP_VERSION_2TLS: HTTPS 时通过 ALPN 协商 HTTP/2，不支持则自动降级 HTTP/1.1
  curl_easy_setopt(curl, CURLOPT_HTTP_VERSION, m_enable_http2 ? CURL_HTTP_VERSION_2TLS : CURL_HTTP_VERSION_1_1);

  curl_easy_setopt(curl, CURLOPT_USERAGENT, m_user_agent.c_str());
  // Accept-Encoding: use protocol option if set, otherwise default to "identity"
  if (!m_custom_accept_encoding.empty())
    curl_easy_setopt(curl, CURLOPT_ACCEPT_ENCODING, m_custom_accept_encoding.c_str());
  else
    curl_easy_setopt(curl, CURLOPT_ACCEPT_ENCODING, "identity");
  // Referer: apply protocol option header (match Kodi CurlFile behavior)
  if (!m_referer.empty())
  {
    curl_easy_setopt(curl, CURLOPT_REFERER, m_referer.c_str());
    curl_easy_setopt(curl, CURLOPT_AUTOREFERER, 0L);
  }
  else
  {
    curl_easy_setopt(curl, CURLOPT_REFERER, nullptr);
    curl_easy_setopt(curl, CURLOPT_AUTOREFERER, 0L);
  }
  // Fail on error: mirror Kodi's semantics (false = don't fail, which is curl default)
  curl_easy_setopt(curl, CURLOPT_FAILONERROR, m_fail_on_error ? 1L : 0L);
  // Custom HTTP headers from unknown protocol options
  if (m_custom_header_list)
    curl_easy_setopt(curl, CURLOPT_HTTPHEADER, m_custom_header_list);
  // Custom HTTP method from 'customrequest' protocol option (matches CurlFile behavior)
  if (!m_custom_request.empty())
    curl_easy_setopt(curl, CURLOPT_CUSTOMREQUEST, m_custom_request.c_str());
  curl_easy_setopt(curl, CURLOPT_VERBOSE, 0L);
  curl_easy_setopt(curl, CURLOPT_DEBUGFUNCTION, DebugCallback);

  // URL & Auth
  curl_easy_setopt(curl, CURLOPT_URL, target_url.c_str());

  // Don't send credentials to a different host (e.g. CDN after redirect)
  bool should_send_auth = true;
  {
    std::string host_origin = ExtractHost(m_file_url);
    std::string host_target = ExtractHost(target_url);
    if (!host_origin.empty() && !host_target.empty() && host_origin != host_target)
    {
      should_send_auth = false;
    }
  }

  // --- HTTP Auth ---
  // Priority: protocol option 'auth' > URL username-based BASIC > default ANY
  if (!m_username.empty() && should_send_auth)
  {
    curl_easy_setopt(curl, CURLOPT_USERNAME, m_username.c_str());
    curl_easy_setopt(curl, CURLOPT_PASSWORD, m_password.c_str());
  }

  bool auth_set = false;
  if (!m_httpauth.empty())
  {
    auth_set = true;
    if (m_httpauth == "any")
      curl_easy_setopt(curl, CURLOPT_HTTPAUTH, CURLAUTH_ANY);
    else if (m_httpauth == "anysafe")
      curl_easy_setopt(curl, CURLOPT_HTTPAUTH, CURLAUTH_ANYSAFE);
    else if (m_httpauth == "digest")
      curl_easy_setopt(curl, CURLOPT_HTTPAUTH, CURLAUTH_DIGEST);
    else if (m_httpauth == "ntlm")
      curl_easy_setopt(curl, CURLOPT_HTTPAUTH, CURLAUTH_NTLM);
    else if (m_httpauth == "basic")
      curl_easy_setopt(curl, CURLOPT_HTTPAUTH, CURLAUTH_BASIC);
    else
      auth_set = false;
  }
  if (!auth_set)
  {
    if (!m_username.empty() && should_send_auth)
      curl_easy_setopt(curl, CURLOPT_HTTPAUTH, CURLAUTH_BASIC);
    else
      curl_easy_setopt(curl, CURLOPT_HTTPAUTH, CURLAUTH_ANY);
  }

  // Cookie header from protocol option
  if (!m_cookie.empty())
    curl_easy_setopt(curl, CURLOPT_COOKIE, m_cookie.c_str());

  // [Fix] Allow sending credentials to redirected hosts (necessary when redirecting from Proxy to NAS with auth in URL)
  // curl_easy_setopt(curl, CURLOPT_UNRESTRICTED_AUTH, 1L);

  // SSL & Redirects
  // SSL verification enabled by default (libcurl defaults: VERIFYPEER=1, VERIFYHOST=2)
  // Consistent with Kodi's own CCurlFile behavior (m_verifyPeer = true)
  //
  // CA Certificate Bundle: Kodi sets the SSL_CERT_FILE environment variable at startup
  // (PlatformAndroid.cpp, WinSystemWin32.cpp, PlatformDarwin.cpp, etc.)
  // We read it here and set CURLOPT_CAINFO so libcurl can verify SSL certificates
  // on platforms where no default CA bundle is available (e.g. Android with OpenSSL backend).
  //
  // Reading method matches Kodi's CEnvironment::getenv (platform/win32/Environment.cpp):
  // 1. Try CRT getenv first
  // 2. On Windows, fallback to Win32 API GetEnvironmentVariable (process-level env block,
  //    shared across all DLLs regardless of CRT instance)
  {
    // C++11 函数局部静态初始化线程安全：避免 Worker 与主线程同时首次解析产生数据竞争
    static const std::string s_ca_cert_file = []()
    {
      std::string cert;
      const char *env_cert = std::getenv("SSL_CERT_FILE");
      if (env_cert && env_cert[0] != '\0')
      {
        cert = env_cert;
      }
#ifdef _WIN32
      // 2. Fallback to Win32 API (matches Kodi's CEnvironment::win_getenv)
      if (cert.empty())
      {
        DWORD size = GetEnvironmentVariableA("SSL_CERT_FILE", nullptr, 0);
        if (size > 0)
        {
          std::string buf(size, '\0');
          if (GetEnvironmentVariableA("SSL_CERT_FILE", &buf[0], size) == size - 1)
          {
            buf.resize(size - 1); // remove trailing null
            cert = buf;
          }
        }
      }
#endif
      return cert;
    }();
    if (!s_ca_cert_file.empty())
    {
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Using CA bundle from SSL_CERT_FILE: %s", s_ca_cert_file.c_str());
      curl_easy_setopt(curl, CURLOPT_CAINFO, s_ca_cert_file.c_str());
    }
  }

  // SSL verification — default on, protocol option 'verifypeer=false' can disable
  curl_easy_setopt(curl, CURLOPT_SSL_VERIFYPEER, m_verify_peer ? 1L : 0L);
  curl_easy_setopt(curl, CURLOPT_SSL_VERIFYHOST, m_verify_peer ? 2L : 0L);
  // SSL cipher list from protocol option
  if (!m_cipherlist.empty())
    curl_easy_setopt(curl, CURLOPT_SSL_CIPHER_LIST, m_cipherlist.c_str());

  // Redirects — 设置项 enable_redirect 控制是否跟随 302;
  // protocol option 'redirect-limit' overrides default (5)
  curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, m_enable_redirect ? 1L : 0L);
  curl_easy_setopt(curl, CURLOPT_MAXREDIRS, m_redirect_limit >= 0 ? m_redirect_limit : 5L);
  curl_easy_setopt(curl, CURLOPT_POSTREDIR, CURL_REDIR_POST_ALL);

  // Network & Timeouts — protocol option 'connection-timeout' overrides default
  curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT,
                   m_connect_timeout_override > 0 ? m_connect_timeout_override : m_net_connect_timeout_sec);

  curl_easy_setopt(curl, CURLOPT_TCP_KEEPALIVE, 1L);
  curl_easy_setopt(curl, CURLOPT_TCP_KEEPIDLE, 15L);
  curl_easy_setopt(curl, CURLOPT_TCP_KEEPINTVL, 5L);

  // Optimize TCP Window Strategy
  // Disable Nagle's algorithm for lower latency
  curl_easy_setopt(curl, CURLOPT_TCP_NODELAY, 1L);
  // Increase buffer size to 256KB (default is 16KB, max was 512KB in old libcurl)
  // Helps TCP window scaling for high latency high throughput (4K Remux)
  curl_easy_setopt(curl, CURLOPT_BUFFERSIZE, 256L * 1024L);

  curl_easy_setopt(curl, CURLOPT_LOW_SPEED_LIMIT, 1L);
  curl_easy_setopt(curl, CURLOPT_LOW_SPEED_TIME, m_net_low_speed_time_sec);

  // -----------------------------------------------------------------------
  // Kodi Proxy Settings
  // Bypass proxy for loopback/localhost, consistent with Kodi's CurlFile
  // -----------------------------------------------------------------------
  bool skip_proxy = false;
  if (m_use_kodi_proxy && !m_proxy_server.empty())
  {
    std::string host_with_port = ExtractHost(target_url);
    std::string hostname = ExtractHostnameOnly(host_with_port);
    skip_proxy = IsLocalHost(hostname);
    if (skip_proxy)
    {
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Skipping proxy (localhost/loopback): %s", hostname.c_str());
    }
  }
  if (m_use_kodi_proxy && !m_proxy_server.empty() && !skip_proxy)
  {
    // Map Kodi proxy type index to CURL proxy type constant
    // Kodi settings.xml 选项顺序: 0=HTTP, 1=SOCKS4, 2=SOCKS4A, 3=SOCKS5, 4=SOCKS5H(hostname)
    curl_proxytype curl_ptype = CURLPROXY_HTTP;
    switch (m_proxy_type)
    {
    case 0:
      curl_ptype = CURLPROXY_HTTP;
      break;
    case 1:
      curl_ptype = CURLPROXY_SOCKS4;
      break;
    case 2:
      curl_ptype = CURLPROXY_SOCKS4A;
      break;
    case 3:
      curl_ptype = CURLPROXY_SOCKS5;
      break;
    case 4:
      curl_ptype = CURLPROXY_SOCKS5_HOSTNAME;
      break;
    default:
      curl_ptype = CURLPROXY_HTTP;
      break;
    }
    curl_easy_setopt(curl, CURLOPT_PROXYTYPE, (long)curl_ptype);
    curl_easy_setopt(curl, CURLOPT_PROXY, m_proxy_server.c_str());
    curl_easy_setopt(curl, CURLOPT_PROXYPORT, (long)m_proxy_port);

    if (!m_proxy_username.empty())
    {
      std::string userpwd = m_proxy_username + ":" + m_proxy_password;
      curl_easy_setopt(curl, CURLOPT_PROXYUSERPWD, userpwd.c_str());
    }
  }
  else
  {
    // 明确清除代理，避免连接池中旧 handle 残留代理设置
    curl_easy_setopt(curl, CURLOPT_PROXY, "");
  }
}

void CCurlBuffer::SetupStatWebDavOptions(CURL *curl, const std::string &target_url, struct curl_slist **headers_out)
{
  SetupBaseCurlOptions(curl, target_url);

  curl_easy_setopt(curl, CURLOPT_CUSTOMREQUEST, "PROPFIND");
  curl_easy_setopt(curl, CURLOPT_NOBODY, 0L); // Need Body
  curl_easy_setopt(curl, CURLOPT_RANGE, nullptr);
  curl_easy_setopt(curl, CURLOPT_TIMEOUT, m_net_read_timeout_sec);

  if (headers_out)
  {
    // SetupBaseCurlOptions 设置了 m_custom_header_list；这里必须复制而不是覆盖，
    // 否则 PROPFIND 会丢掉 Kodi 协议选项里的自定义头（Authorization/Cookie 等）。
    if (m_custom_header_list)
    {
      for (struct curl_slist *node = m_custom_header_list; node; node = node->next)
        *headers_out = curl_slist_append(*headers_out, node->data);
    }
    *headers_out = curl_slist_append(*headers_out, "Depth: 0");
    curl_easy_setopt(curl, CURLOPT_HTTPHEADER, *headers_out);
  }
}

void CCurlBuffer::SetupStatHeadOptions(CURL *curl, const std::string &target_url)
{
  SetupBaseCurlOptions(curl, target_url);

  curl_easy_setopt(curl, CURLOPT_NOBODY, 1L);
  curl_easy_setopt(curl, CURLOPT_HEADER, 0L); // We read headers via api
  curl_easy_setopt(curl, CURLOPT_FILETIME, 1L);
  curl_easy_setopt(curl, CURLOPT_TIMEOUT, m_net_read_timeout_sec);
}

void CCurlBuffer::SetupStatGetFallbackOptions(CURL *curl, const std::string &target_url)
{
  SetupBaseCurlOptions(curl, target_url);

  curl_easy_setopt(curl, CURLOPT_RANGE, "0-1");
  curl_easy_setopt(curl, CURLOPT_NOBODY, 0L);
  curl_easy_setopt(curl, CURLOPT_TIMEOUT, m_net_read_timeout_sec);
}

void CCurlBuffer::SetupDownloadRangeOptions(CURL *curl, const std::string &target_url, int64_t start, int64_t length)
{
  SetupBaseCurlOptions(curl, target_url);

  // Probe specific timeouts
  curl_easy_setopt(curl, CURLOPT_TIMEOUT, m_net_range_total_timeout_sec);

  std::string range = std::to_string(start) + "-" + std::to_string(start + length - 1);
  curl_easy_setopt(curl, CURLOPT_RANGE, range.c_str());
}

size_t CCurlBuffer::WorkerHeaderCallback(char *buffer, size_t size, size_t nitems, void *userp)
{
  CCurlBuffer *self = static_cast<CCurlBuffer *>(userp);
  if (!self)
    return size * nitems;

  size_t total = size * nitems;
  std::string line(buffer, total);
  // HTTP 状态行形如 "HTTP/1.1 206 Partial Content" 或 "HTTP/2 200"
  if (line.rfind("HTTP/", 0) == 0)
  {
    const size_t sp1 = line.find(' ');
    if (sp1 != std::string::npos)
    {
      const size_t sp2 = line.find(' ', sp1 + 1);
      const std::string code_str = line.substr(sp1 + 1, sp2 == std::string::npos ? std::string::npos : sp2 - sp1 - 1);
      try
      {
        long code = std::stol(code_str);
        self->m_worker_http_status.store(code, std::memory_order_relaxed);
      }
      catch (const std::exception &)
      {
      }
    }
  }
  return total;
}

void CCurlBuffer::SetupWorkerDownloadOptions(CURL *curl, const std::string &target_url, int64_t start)
{
  SetupBaseCurlOptions(curl, target_url);

  // [Fix] 每次新建下载前重置 HTTP 状态, 避免沿用上一次的值
  m_worker_http_status.store(0, std::memory_order_relaxed);

  // [Fix] 挂载 header 回调, 让 HandleWrite 能识别 4xx/5xx 错误页
  curl_easy_setopt(curl, CURLOPT_HEADERFUNCTION, CCurlBuffer::WorkerHeaderCallback);
  curl_easy_setopt(curl, CURLOPT_HEADERDATA, this);

  // [New] 使用 Worker 专用的低速时间参数覆盖 Base 设置
  curl_easy_setopt(curl, CURLOPT_LOW_SPEED_TIME, m_net_worker_low_speed_time_sec);

  curl_easy_setopt(curl, CURLOPT_NOPROGRESS, 0L);
  curl_easy_setopt(curl, CURLOPT_XFERINFOFUNCTION, WorkerProgressCallback);
  curl_easy_setopt(curl, CURLOPT_XFERINFODATA, this);

  curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, CCurlBuffer::WriteCallback);
  curl_easy_setopt(curl, CURLOPT_WRITEDATA, this);
  curl_easy_setopt(curl, CURLOPT_BUFFERSIZE, 1 * 1024 * 1024);

  if (m_support_range.load(std::memory_order_relaxed))
  {
    // 不用 CURLOPT_RESUME_FROM_LARGE: libcurl 把 RESUME_FROM_LARGE(0) 视为 no-op,
    // 导致 start=0 时不发送 Range header, 服务器返回 200 全量而非 206.
    // 改用 CURLOPT_RANGE 可以正确发送 "Range: bytes=0-" 等所有情况.
    std::string range_str = std::to_string(start) + "-";
    curl_easy_setopt(curl, CURLOPT_RANGE, range_str.c_str());
  }
  else
  {
    // 不支持 Range 的流必须按顺序连续读取，不能带偏移续传
    curl_easy_setopt(curl, CURLOPT_RANGE, nullptr);
    curl_easy_setopt(curl, CURLOPT_RESUME_FROM_LARGE, (curl_off_t)0);
  }
}

// libcurl write callback ABI requires void*; contents is read-only here.
// cppcheck-suppress constParameterCallback
size_t CCurlBuffer::WriteCallback(void *contents, size_t size, size_t nmemb, void *userp)
{
  CCurlBuffer *self = static_cast<CCurlBuffer *>(userp);
  return self->HandleWrite(contents, size * nmemb);
}

size_t CCurlBuffer::HandleWrite(const void *contents, size_t size)
{
  if (!m_is_running)
    return 0;

  // [Fix] 拒绝 4xx/5xx 错误响应体进入 RingBuffer。
  // 典型场景: 115 网盘直链在频繁 seek 后偶发返回 403 Forbidden, 其 79 字节错误页
  // 曾被当成 ISO 数据写入 LRU Block#1。libbluray 随后 seek 到该块内偏移(远大于
  // 79 字节)时 Read 拷贝 0 字节, 最终触发 "CBlurayIsoCache callback returned
  // 4294967295 bytes (-1)" 错误。这里直接拒收错误页, 返回 0 让 curl 以
  // CURLE_WRITE_ERROR 结束本次传输, Worker 结果处理再按永久错误处置。
  const long http_status = m_worker_http_status.load(std::memory_order_relaxed);
  if (http_status >= 400)
  {
    kodi::Log(ADDON_LOG_DEBUG, "FastVFS: HandleWrite rejecting HTTP %ld error body (%zu bytes), not caching", http_status, size);
    return 0;
  }

  std::unique_lock<std::mutex> lock(m_ring_buffer_mutex);

  // 单个回调块大于整个 RingBuffer 时无法落盘，直接拒绝而不是永久等待空间（死锁）
  if (size > m_ring_buffer_size)
  {
    kodi::Log(ADDON_LOG_ERROR, "FastVFS: HandleWrite chunk %zu exceeds ring buffer %zu, aborting transfer",
              size, m_ring_buffer_size);
    return 0;
  }

  // ---------------------------------------------------------
  // 常规写入环形缓冲区 (Ring Buffer Write Only)
  // ---------------------------------------------------------
  // 移除所有 Snooping 逻辑，我们现在只关心 Ring Buffer

  // 背压 (Backpressure): 如果缓冲区满了，阻塞等待。
  while (m_rb_bytes_available + size > m_ring_buffer_size)
  {
    // 如果收到重置信号，立即返回 0 触发 CURLE_WRITE_ERROR 中断传输
    if (m_abort_transfer || m_trigger_reset)
    {
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: HandleWrite Interrupted by Reset Signal (Pre-wait).");
      return 0;
    }

    // kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Buffer Full (avail=%zu, size=%zu). Waiting...", m_rb_bytes_available, size);

    // 挂起等待 (可能被 Read 唤醒以进行重置，或被 Read 消费数据后唤醒)
    m_cv_writer.wait(lock);

    if (!m_is_running)
      return 0;

    // 唤醒后再次检查重置信号
    if (m_abort_transfer || m_trigger_reset)
    {
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: HandleWrite Interrupted by Reset Signal (Post-wait).");
      return 0;
    }
  }

  size_t written = 0;
  while (written < size)
  {
    size_t space_at_end = m_ring_buffer_size - m_ring_buffer_head;
    size_t toWrite = std::min(size - written, space_at_end);

    memcpy(ring_buffer.data() + m_ring_buffer_head, static_cast<const uint8_t *>(contents) + written, toWrite);

    m_ring_buffer_head = (m_ring_buffer_head + toWrite) % m_ring_buffer_size;
    written += toWrite;
  }

  m_rb_bytes_available += size;
  m_download_position += size;

  m_cv_reader.notify_one();

  return size;
}

ssize_t CCurlBuffer::Read(uint8_t *buffer, size_t size)
{
  if (!buffer && size > 0)
    return -1;
  const size_t max_read = static_cast<size_t>(std::numeric_limits<ssize_t>::max());
  if (size > max_read)
    size = max_read;
  kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Read() requested %zu bytes (Pos: %lld)", size, (long long)m_logical_position);

  // [EOF Check]
  const int64_t total_size_at_start = m_total_size.load(std::memory_order_relaxed);
  if (total_size_at_start > 0 && m_logical_position >= total_size_at_start)
  {
    kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Read() EOF Reached (Pos >= Total). Returning 0.");
    return 0;
  }

  size_t total_read = 0;

  // LRU 加速准入: 视频文件启用; 非视频文件仅在 accel_non_video 开启时启用。
  // 未准入时强制走顺序流 (与原生 VFS 行为一致, 不影响字幕/图片/插件资源等小文件)
  const bool use_lru_accel = m_support_range.load(std::memory_order_relaxed) &&
                             (m_is_video.load(std::memory_order_relaxed) || m_accel_non_video);

  while (total_read < size)
  {
    if (!use_lru_accel)
    {
      StartWorker();

      std::unique_lock<std::mutex> rb_lock(m_ring_buffer_mutex);

      while (m_rb_bytes_available == 0)
      {
        if (m_is_eof)
          return total_read;
        if (m_has_error)
          return total_read > 0 ? (ssize_t)total_read : -1;
        if (!m_is_running)
          return total_read > 0 ? (ssize_t)total_read : -1;

        if (m_cv_reader.wait_for(rb_lock, std::chrono::seconds(60)) == std::cv_status::timeout)
        {
          kodi::Log(ADDON_LOG_ERROR, "FastVFS: Sequential stream Read timed out (60s). Returning %s.",
                    total_read > 0 ? "partial data" : "error (-1)");
          return total_read > 0 ? (ssize_t)total_read : -1;
        }
      }

      size_t space_to_end = m_ring_buffer_size - m_ring_buffer_tail;
      size_t to_copy = std::min(size - total_read, std::min(m_rb_bytes_available, space_to_end));
      memcpy(buffer + total_read, ring_buffer.data() + m_ring_buffer_tail, to_copy);

      m_ring_buffer_tail = (m_ring_buffer_tail + to_copy) % m_ring_buffer_size;
      m_rb_bytes_available -= to_copy;
      total_read += to_copy;
      m_logical_position += to_copy;

      m_cv_writer.notify_one();
      continue;
    }

    int64_t current_pos = m_logical_position;

    // EOF 检查
    const int64_t total_size_now = m_total_size.load(std::memory_order_relaxed);
    if (total_size_now > 0 && current_pos >= total_size_now)
      break;

    int64_t block_num = current_pos / LRU_BLOCK_SIZE.load(std::memory_order_relaxed);
    size_t block_offset = (size_t)(current_pos % LRU_BLOCK_SIZE.load(std::memory_order_relaxed));

    // ---------------------------------------------------------
    // 1. 检查 LRU 块缓存
    // ---------------------------------------------------------
    {
      std::shared_ptr<std::vector<uint8_t>> block_ptr;
      {
        std::lock_guard<std::mutex> lru_lock(g_lru_cache_mutex);
        block_ptr = g_lru_cache.Get(m_file_url, m_mod_time, block_num);
      }
      // shared_ptr 允许在锁外安全使用数据，即使其他线程驱逐了该块
      if (block_ptr)
      {
        size_t block_valid_size = block_ptr->size();
        if (block_offset < block_valid_size)
        {
          size_t avail = block_valid_size - block_offset;
          size_t to_copy = std::min(size - total_read, avail);
          memcpy(buffer + total_read, block_ptr->data() + block_offset, to_copy);
          total_read += to_copy;
          m_logical_position += to_copy;
          kodi::Log(ADDON_LOG_DEBUG, "FastVFS: LRU hit Block#%lld, Offset: %zu, Copy: %zu", block_num, block_offset, to_copy);
          continue; // 处理下一块
        }
        // block_offset >= block_valid_size: 这是 EOF 处的部分块，且已经读过了
        break;
      }
    }

    // ---------------------------------------------------------
    // 2. LRU 未命中 - 小文件直接下载到 LRU (无需 Worker)
    // ---------------------------------------------------------
    if (total_size_now > 0 && total_size_now <= (int64_t)LRU_BLOCK_SIZE.load(std::memory_order_relaxed))
    {
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Small-file optimization (%lld bytes <= LRU_BLOCK_SIZE %zu), direct DownloadRange into LRU", (long long)total_size_now, LRU_BLOCK_SIZE.load(std::memory_order_relaxed));
      std::vector<uint8_t> file_data((size_t)total_size_now);
      CURL *dl_curl = GetCurlHandleFromPool();
      bool ok = DownloadRange(dl_curl, 0, total_size_now, file_data);
      ReturnCurlHandleToPool(dl_curl);

      if (ok && !file_data.empty())
      {
        {
          std::lock_guard<std::mutex> lru_lock(g_lru_cache_mutex);
          g_lru_cache.Put(m_file_url, m_mod_time, 0, file_data.data(), file_data.size());
        }
        // 从刚写入的数据直接拷贝到输出
        if (block_offset >= file_data.size())
          break;
        size_t avail = file_data.size() - block_offset;
        size_t to_copy = std::min(size - total_read, avail);
        memcpy(buffer + total_read, file_data.data() + block_offset, to_copy);
        total_read += to_copy;
        m_logical_position += to_copy;
        kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Small-file direct download succeeded, wrote LRU Block#0 (%zu bytes), Read %zu bytes", file_data.size(), to_copy);
        continue;
      }
      else
      {
        kodi::Log(ADDON_LOG_WARNING, "FastVFS: Small-file DownloadRange failed, falling back to worker mode");
      }
    }

    // ---------------------------------------------------------
    // 3. LRU 未命中 - 从 RingBuffer 获取数据填充 LRU
    // ---------------------------------------------------------

    // 延迟启动 Worker (从 block 对齐位置, 确保完整下载当前 LRU 块)
    if (!m_is_running.load(std::memory_order_relaxed))
    {
      const int64_t lru_block = (int64_t)LRU_BLOCK_SIZE.load(std::memory_order_relaxed);
      int64_t aligned_pos = (m_logical_position / lru_block) * lru_block;
      int64_t saved_pos = m_logical_position;
      m_logical_position = aligned_pos;
      StartWorker();
      m_logical_position = saved_pos;
    }

    // ---------------------------------------------------------
    // 首读优化: 预取文件尾块
    //   - ISO: 始终预取 (libbluray 需要读 UDF 文件系统表)
    //   - 其他视频: 仅在 accel_all_videos 开启时预取 (MKV/MP4 的 index/cues 常在尾部)
    // ---------------------------------------------------------
    // Worker 刚启动正在下载头部, 这里趁机用 DownloadRange 下载尾块。
    // 先查 LRU, miss 才下载。两个下载并行执行, 省去后续瞬移耗时。
    const int64_t total_for_prefetch = m_total_size.load(std::memory_order_relaxed);
    if (m_is_first_read &&
        (m_is_iso.load(std::memory_order_relaxed) ||
         (m_accel_all_videos && m_is_video.load(std::memory_order_relaxed))) &&
        m_support_range.load(std::memory_order_relaxed) &&
        total_for_prefetch > (int64_t)LRU_BLOCK_SIZE.load(std::memory_order_relaxed))
    {
      m_is_first_read = false;

      int64_t last_block_num = (total_for_prefetch - 1) / (int64_t)LRU_BLOCK_SIZE.load(std::memory_order_relaxed);
      if (last_block_num != block_num) // 尾块 != 当前块
      {
        std::shared_ptr<std::vector<uint8_t>> tail_cached;
        {
          std::lock_guard<std::mutex> lru_lock(g_lru_cache_mutex);
          tail_cached = g_lru_cache.Get(m_file_url, m_mod_time, last_block_num);
        }
        if (!tail_cached)
        {
          int64_t last_block_start = last_block_num * (int64_t)LRU_BLOCK_SIZE.load(std::memory_order_relaxed);
          int64_t last_block_size = total_for_prefetch - last_block_start;

          kodi::Log(ADDON_LOG_DEBUG, "FastVFS: ISO first-read tail prefetch: Block#%lld (pos %lld, size %lld)",
                    last_block_num, last_block_start, last_block_size);

          std::vector<uint8_t> tail_data((size_t)last_block_size);
          CURL *dl_curl = GetCurlHandleFromPool();
          bool ok = DownloadRange(dl_curl, last_block_start, last_block_size, tail_data);
          ReturnCurlHandleToPool(dl_curl);

          if (ok && !tail_data.empty())
          {
            std::lock_guard<std::mutex> lru_lock(g_lru_cache_mutex);
            g_lru_cache.Put(m_file_url, m_mod_time, last_block_num, tail_data.data(), tail_data.size());
            kodi::Log(ADDON_LOG_DEBUG, "FastVFS: ISO tail prefetch succeeded, wrote LRU Block#%lld (%zu bytes)",
                      last_block_num, tail_data.size());
          }
          else
          {
            kodi::Log(ADDON_LOG_WARNING, "FastVFS: ISO tail prefetch failed, will download on demand later");
          }
        }
      }
    }
    else
    {
      m_is_first_read = false;
    }

    // 计算目标块的绝对范围
    int64_t block_start = block_num * (int64_t)LRU_BLOCK_SIZE.load(std::memory_order_relaxed);
    int64_t block_end_ideal = block_start + (int64_t)LRU_BLOCK_SIZE.load(std::memory_order_relaxed);
    const int64_t total_for_block = m_total_size.load(std::memory_order_relaxed);
    if (total_for_block > 0)
      block_end_ideal = std::min(block_end_ideal, total_for_block);

    std::unique_lock<std::mutex> rb_lock(m_ring_buffer_mutex);

    // 内循环: 等待 RingBuffer 中出现完整块数据
    bool block_populated = false;
    while (true)
    {
      const int64_t download_end = m_download_position.load(std::memory_order_relaxed);
      int64_t buf_start = download_end - (int64_t)m_rb_bytes_available;
      int64_t buf_end = download_end;

      // 如果到了 EOF，调整块尾边界
      int64_t block_end = block_end_ideal;
      if (m_is_eof.load(std::memory_order_relaxed) && download_end < block_end)
        block_end = download_end;
      // 如果 total_size 在运行中被动态修正
      const int64_t total_size_live = m_total_size.load(std::memory_order_relaxed);
      if (total_size_live > 0 && block_end > total_size_live)
        block_end = total_size_live;

      size_t block_size = 0;
      if (block_end > block_start)
        block_size = (size_t)(block_end - block_start);

      // 检查 RingBuffer 是否覆盖了整个块
      if (block_size > 0 && block_start >= buf_start && block_end <= buf_end)
      {
        // ----- 从环形缓冲区提取块数据 -----
        std::vector<uint8_t> block_data(block_size);
        size_t offset_from_tail = (size_t)(block_start - buf_start);
        size_t read_ptr = (m_ring_buffer_tail + offset_from_tail) % m_ring_buffer_size;

        size_t copied = 0;
        while (copied < block_size)
        {
          size_t space_to_end = m_ring_buffer_size - read_ptr;
          size_t chunk = std::min(block_size - copied, space_to_end);
          memcpy(block_data.data() + copied, ring_buffer.data() + read_ptr, chunk);
          read_ptr = (read_ptr + chunk) % m_ring_buffer_size;
          copied += chunk;
        }

        // ----- Lazy Pruning: 释放 RingBuffer 中已读过的旧数据 -----
        {
          size_t bytes_to_drop = (size_t)(block_start - buf_start);
          if (bytes_to_drop > m_rb_bytes_available)
            bytes_to_drop = m_rb_bytes_available;
          if (bytes_to_drop > 0)
          {
            m_ring_buffer_tail = (m_ring_buffer_tail + bytes_to_drop) % m_ring_buffer_size;
            m_rb_bytes_available -= bytes_to_drop;
            m_cv_writer.notify_one();
          }
        }

        // 释放 RingBuffer 锁后写入 LRU (避免双锁)
        rb_lock.unlock();

        // ----- 写入 LRU 缓存 -----
        {
          std::lock_guard<std::mutex> lru_lock(g_lru_cache_mutex);
          g_lru_cache.Put(m_file_url, m_mod_time, block_num, block_data.data(), block_size);
        }

        // ----- 拷贝到输出 -----
        // [Fix] 若请求偏移落在块有效数据之外(block_offset >= block_size), 说明这是
        // 异常短块(如曾被 403 错误页污染的尾部块)。原先此分支不拷贝任何字节却
        // break, 外循环反复空转, 最终 Read 返回 -1, 被 libbluray 当作
        // 4294967295 字节 ("CBlurayIsoCache callback returned ...")。
        // 现在明确: 已读到数据就返回该数据; 一个字节都没读到则视作 EOF 返回 0,
        // 绝不再返回 -1, 也避免死循环。
        if (block_offset >= block_size)
        {
          kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Block#%lld offset %zu >= valid size %zu, no data (short block). Returning %zu bytes.",
                    block_num, block_offset, block_size, total_read);
          return total_read;
        }

        size_t avail = block_size - block_offset;
        size_t to_copy = std::min(size - total_read, avail);
        memcpy(buffer + total_read, block_data.data() + block_offset, to_copy);
        total_read += to_copy;
        m_logical_position += to_copy;

        kodi::Log(ADDON_LOG_DEBUG, "FastVFS: RingBuffer -> LRU Block#%lld (%zu bytes). Read %zu bytes.", block_num, block_size, total_read);
        block_populated = true;
        break; // 跳出内循环，继续外循环处理下一块
      }

      // ----- RingBuffer 中没有目标块数据，需要等待或重置 -----

      // 检查是否需要重置 RingBuffer
      bool need_reset = false;
      const int64_t ring_span = (int64_t)m_ring_buffer_size;
      int64_t plan_limit = (buf_end > std::numeric_limits<int64_t>::max() - ring_span)
                               ? std::numeric_limits<int64_t>::max()
                               : buf_end + ring_span;

      if (block_start < buf_start)
      {
        kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Read lagging. Block: %lld, BufStart: %lld. Triggering seek.", block_start, buf_start);
        need_reset = true;
      }
      else if (block_start > plan_limit || (block_start - buf_end) > (16LL * 1024 * 1024))
      {
        kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Read too far ahead (Gap > 16MB). Block: %lld, Limit: %lld, Gap: %lld. Triggering seek.",
                  block_start, plan_limit, (int64_t)(block_start - buf_end));
        need_reset = true;
      }

      if (need_reset)
      {
        m_reset_target_pos.store(block_start, std::memory_order_relaxed);
        m_trigger_reset.store(true, std::memory_order_release);
        m_abort_transfer.store(true, std::memory_order_release);
        m_has_error.store(false, std::memory_order_relaxed);
        m_is_eof.store(false, std::memory_order_relaxed);
        m_cv_writer.notify_all();
      }

      // 错误状态 (非重置触发的)
      if (m_has_error.load(std::memory_order_relaxed) && !need_reset)
      {
        return total_read > 0 ? (ssize_t)total_read : -1;
      }

      // EOF 且 RingBuffer 中无此块数据
      if (m_is_eof.load(std::memory_order_relaxed) &&
          block_start >= m_download_position.load(std::memory_order_relaxed))
      {
        return total_read;
      }

      // ----- 死锁预防: 主动释放 RingBuffer 中的旧数据为 Writer 腾出空间 -----
      {
        size_t bytes_to_drop = (size_t)(block_start - buf_start);
        if (bytes_to_drop > m_rb_bytes_available)
          bytes_to_drop = m_rb_bytes_available;
        if (bytes_to_drop > 0)
        {
          kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Read deadlock prevention - dropping %zu bytes. Avail Before: %zu", bytes_to_drop, m_rb_bytes_available);
          m_ring_buffer_tail = (m_ring_buffer_tail + bytes_to_drop) % m_ring_buffer_size;
          m_rb_bytes_available -= bytes_to_drop;
          m_cv_writer.notify_all();
        }
      }

      // ----- 等待 Worker 填充数据 -----
      if (m_is_eof.load(std::memory_order_relaxed))
        return total_read;
      if (m_has_error.load(std::memory_order_relaxed))
        return total_read > 0 ? (ssize_t)total_read : -1;

      if (m_cv_reader.wait_for(rb_lock, std::chrono::seconds(60)) == std::cv_status::timeout)
      {
        kodi::Log(ADDON_LOG_ERROR, "FastVFS: Read timed out (60s). Returning %s.",
                  total_read > 0 ? "partial data" : "error (-1)");
        return total_read > 0 ? (ssize_t)total_read : -1;
      }

      if (m_has_error.load(std::memory_order_relaxed))
        return total_read > 0 ? (ssize_t)total_read : -1;
      if (m_is_eof.load(std::memory_order_relaxed) && m_rb_bytes_available == 0)
        return total_read;
      if (!m_is_running.load(std::memory_order_relaxed))
        return total_read > 0 ? (ssize_t)total_read : -1;
      // 继续内循环，重新检查 RingBuffer
    }

    if (!block_populated)
      break; // 无法获取块数据，退出外循环
  }

  return total_read;
}

int64_t CCurlBuffer::Seek(int64_t position, int whence)
{
  // 针对不支持 Range (如 Emby 转码流) 的情况
  // 直接返回 -1 拒绝 Seek，告诉播放器不支持。
  // 例外：Seek 到 0 (通常是刚打开时) 需兼容
  if (!m_support_range.load(std::memory_order_relaxed))
  {
    if ((whence == SEEK_SET && position == 0) ||
        (whence == SEEK_CUR && position == 0))
    {
      // allowed: Seek(0) 和 IoControl(IOCTRL_SEEK_POSSIBLE) 兼容
    }
    else
    {
      // FastVFSLog(FVL_DEBUG, "FastVFS: Seek rejected (Range not supported).");
      return -1;
    }
  }

  std::unique_lock<std::mutex> lock(m_ring_buffer_mutex);

  const int64_t total_size = m_total_size.load(std::memory_order_relaxed);
  int64_t target_pos = 0;
  if (whence == SEEK_SET)
  {
    target_pos = position;
  }
  else if (whence == SEEK_CUR)
  {
    const int64_t base = m_logical_position;
    if (position > 0 && base > std::numeric_limits<int64_t>::max() - position)
      target_pos = std::numeric_limits<int64_t>::max();
    else if (position < 0 && base < std::numeric_limits<int64_t>::min() - position)
      target_pos = std::numeric_limits<int64_t>::min();
    else
      target_pos = base + position;
  }
  else if (whence == SEEK_END)
  {
    const int64_t base = total_size > 0 ? total_size : 0;
    if (position > 0 && base > std::numeric_limits<int64_t>::max() - position)
      target_pos = std::numeric_limits<int64_t>::max();
    else if (position < 0 && base < std::numeric_limits<int64_t>::min() - position)
      target_pos = std::numeric_limits<int64_t>::min();
    else
      target_pos = base + position;
  }
  else
  {
    return -1;
  }

  if (target_pos < 0)
    target_pos = 0;

  // 只有当 m_total_size 有效 (>0) 时才做越界检查
  if (total_size > 0 && target_pos > total_size)
    target_pos = total_size;

  kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Seek() requested %lld (whence: %d). Logical pos updated (was: %lld).",
            (long long)target_pos, whence, (long long)m_logical_position);

  m_logical_position = target_pos;

  // 续播/拖动进度条优化: 大跨度 Seek 时主动通知 Worker 立即从新位置下载,
  // 不再等 Read() 检测到 gap 后才回头重置。原来纯 Lazy Seek 要等读请求进来、
  // 发现目标块不在缓冲区、触发 reset、Worker 再重新建连下载 —— 这一串串行
  // 等待正是"续播卡顿"的来源。现在 Seek 阶段就把跳转信号发出, Worker 与
  // 解码器初始化并行下载, 显著缩短续播/跳转的首帧等待。
  // 仅当目标明显超出当前下载窗口时才触发, 小步 Seek 仍走原 Lazy 路径避免抖动。
  if (m_support_range.load(std::memory_order_relaxed) && m_worker_thread.joinable())
  {
    const int64_t block = (int64_t)LRU_BLOCK_SIZE.load(std::memory_order_relaxed);

    // [Fix] 目标块若已在 LRU 中, Read() 会直接命中缓存, 完全无需打断 Worker。
    const int64_t target_block = target_pos / block;
    {
      std::shared_ptr<std::vector<uint8_t>> cached;
      {
        std::lock_guard<std::mutex> lru_lock(g_lru_cache_mutex);
        cached = g_lru_cache.Get(m_file_url, m_mod_time, target_block);
      }
      if (cached && target_pos % block < (int64_t)cached->size())
      {
        kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Seek target Block#%lld already in LRU, skip worker reset",
                  (long long)target_block);
        return m_logical_position;
      }
    }

    const int64_t download_end = m_download_position.load(std::memory_order_relaxed);
    int64_t buf_start = download_end - (int64_t)m_rb_bytes_available;
    int64_t buf_end = download_end;
    int64_t ahead_gap = target_pos - buf_end;
    int64_t behind_gap = buf_start - target_pos;
    // 目标在前方超过一个块、或在后方(回退), 都值得立即重启下载
    if ((ahead_gap > block) || (behind_gap > 0))
    {
      // [Fix] 必须把下载起点向下对齐到 LRU 块边界。
      const int64_t aligned_target = target_block * block;
      m_reset_target_pos.store(aligned_target, std::memory_order_relaxed);
      m_trigger_reset.store(true, std::memory_order_release);
      m_abort_transfer.store(true, std::memory_order_release);
      m_has_error.store(false, std::memory_order_relaxed);
      m_is_eof.store(false, std::memory_order_relaxed);
      m_cv_writer.notify_all();
      kodi::Log(ADDON_LOG_DEBUG, "FastVFS: Seek pre-trigger worker reset to %lld (aligned=%lld, ahead=%lld, behind=%lld)",
                (long long)target_pos, (long long)aligned_target, (long long)ahead_gap, (long long)behind_gap);
    }
  }

  return m_logical_position;
}

// -----------------------------------------------------------------------------------------
// 写入接口 (Write Interface)
// -----------------------------------------------------------------------------------------
// 参考 Kodi 原生 CurlFile 的 multi-interface 模式:
// - OpenForWrite: 设置 CURLOPT_UPLOAD, 使用 curl_multi 驱动
// - Write: 通过 READFUNCTION 回调向服务器传递数据
// - UploadReadCallback: curl 拉取数据的回调，数据发完后 PAUSE
// -----------------------------------------------------------------------------------------

size_t CCurlBuffer::UploadReadCallback(char *buffer, size_t size, size_t nitems, void *userp)
{
  CCurlBuffer *self = static_cast<CCurlBuffer *>(userp);
  if (!self)
    return 0;

  // EOF signal: Close() sets m_write_buffer_size = 0 to indicate upload is done
  if (self->m_write_eof)
    return 0;

  if (self->m_write_buffer_pos >= self->m_write_buffer_size)
  {
    // 当前 Write() 的数据已全部发送，暂停传输等待下一次 Write()
    self->m_write_paused = true;
    return CURL_READFUNC_PAUSE;
  }

  size_t max_copy = size * nitems;
  size_t remaining = self->m_write_buffer_size - self->m_write_buffer_pos;
  size_t to_copy = std::min(max_copy, remaining);

  memcpy(buffer, self->m_write_buffer + self->m_write_buffer_pos, to_copy);
  self->m_write_buffer_pos += to_copy;

  return to_copy;
}

bool CCurlBuffer::OpenForWrite(const kodi::addon::VFSUrl &url, bool overWrite)
{
  m_file_url = url.GetURL();
  m_safe_url = url.GetRedacted(); // 日志脱敏，避免泄露 URL 内嵌凭据
  kodi::Log(ADDON_LOG_INFO, "FastVFS: OpenForWrite() URL=%s, OverWrite=%d", m_safe_url.c_str(), overWrite);

  // Parse protocol options then strip them from URL
  ParseProtocolOptions(m_file_url);

  size_t pipe_pos = m_file_url.find('|');
  if (pipe_pos != std::string::npos)
    m_file_url.resize(pipe_pos);

  m_username = url.GetUsername();
  m_password = url.GetPassword();

  // 检查文件是否已存在 (不覆写时拒绝)
  if (!overWrite)
  {
    CCurlBuffer probe;
    probe.m_net_connect_timeout_sec = m_net_connect_timeout_sec;
    probe.m_net_read_timeout_sec = m_net_read_timeout_sec;
    if (probe.Stat(url))
    {
      kodi::Log(ADDON_LOG_WARNING, "FastVFS: OpenForWrite rejected: file exists and overWrite=false");
      return false;
    }
  }

  // 初始化 curl multi 接口 (Kodi CurlFile 同样使用 multi 驱动上传)
  m_write_curl = curl_easy_init();
  if (!m_write_curl)
  {
    kodi::Log(ADDON_LOG_ERROR, "FastVFS: OpenForWrite curl_easy_init failed");
    return false;
  }

  m_write_multi = curl_multi_init();
  if (!m_write_multi)
  {
    curl_easy_cleanup(m_write_curl);
    m_write_curl = nullptr;
    kodi::Log(ADDON_LOG_ERROR, "FastVFS: OpenForWrite curl_multi_init failed");
    return false;
  }

  // 配置通用选项 (URL, auth, SSL, redirect, timeout 等)
  // 协议修复: dav:// -> http://, davs:// -> https:// (仅用于 curl 请求)
  SetupBaseCurlOptions(m_write_curl, FixDavProtocol(m_file_url));

  // 关键: 启用上传模式 (PUT)
  curl_easy_setopt(m_write_curl, CURLOPT_UPLOAD, 1L);
  curl_easy_setopt(m_write_curl, CURLOPT_READFUNCTION, UploadReadCallback);
  curl_easy_setopt(m_write_curl, CURLOPT_READDATA, this);

  // 将 easy handle 加入 multi
  const CURLMcode add_rc = curl_multi_add_handle(m_write_multi, m_write_curl);
  if (add_rc != CURLM_OK)
  {
    kodi::Log(ADDON_LOG_ERROR, "FastVFS: OpenForWrite curl_multi_add_handle failed: %d", add_rc);
    curl_easy_cleanup(m_write_curl);
    m_write_curl = nullptr;
    curl_multi_cleanup(m_write_multi);
    m_write_multi = nullptr;
    return false;
  }

  // 初始化写入状态
  m_closed = false;
  m_for_write = true;
  m_write_eof = false;
  m_write_error = false;
  m_logical_position = 0;
  m_write_buffer = nullptr;
  m_write_buffer_size = 0;
  m_write_buffer_pos = 0;
  m_write_paused = false;

  kodi::Log(ADDON_LOG_INFO, "FastVFS: OpenForWrite succeeded. URL=%s", m_safe_url.c_str());
  return true;
}

ssize_t CCurlBuffer::Write(const uint8_t *buffer, size_t size)
{
  if (!(m_for_write && m_write_multi && m_write_curl) || m_write_error)
    return -1;
  if (!buffer && size > 0)
    return -1;
  if (size == 0)
    return 0;

  // 设置本次 Write 的数据源
  m_write_buffer = buffer;
  m_write_buffer_size = size;
  m_write_buffer_pos = 0;
  m_write_paused = false;

  // 恢复传输 (UploadReadCallback 暂停后，需要恢复才能继续)
  curl_easy_pause(m_write_curl, CURLPAUSE_CONT);

  m_write_still_running = 1;

  // 驱动 multi-interface 直到本次数据全部发送或传输被暂停
  // m_write_paused is set asynchronously by UploadReadCallback.
  // cppcheck-suppress knownConditionTrueFalse
  while (m_write_still_running && !m_write_paused)
  {
    CURLMcode result = curl_multi_perform(m_write_multi, &m_write_still_running);

    if (!m_write_still_running)
      break;

    if (result != CURLM_OK)
    {
      long code = 0;
      curl_easy_getinfo(m_write_curl, CURLINFO_RESPONSE_CODE, &code);
      kodi::Log(ADDON_LOG_ERROR, "FastVFS: Write failed. HTTP=%ld, Multi Error=%d", code, result);
      m_write_error = true;
      return -1;
    }

    // Wait for socket activity to avoid busy-spin
    if (!m_write_paused)
      curl_multi_poll(m_write_multi, nullptr, 0, 1000, nullptr);
  }

  // Check if transfer completed prematurely (server error etc.)
  if (!m_write_still_running && m_write_buffer_pos < m_write_buffer_size)
  {
    bool saw_error = false;
    CURLcode curl_result = CURLE_OK;
    CURLMsg *msg = nullptr;
    int msgs_left = 0;
    while ((msg = curl_multi_info_read(m_write_multi, &msgs_left)))
    {
      if (msg->msg == CURLMSG_DONE)
      {
        curl_result = msg->data.result;
        if (curl_result != CURLE_OK)
          saw_error = true;
      }
    }
    long code = 0;
    curl_easy_getinfo(m_write_curl, CURLINFO_RESPONSE_CODE, &code);
    if (saw_error || code < 200 || code >= 300)
    {
      kodi::Log(ADDON_LOG_ERROR, "FastVFS: Write transfer ended prematurely. HTTP=%ld, CurlCode=%d",
                code, (int)curl_result);
      m_write_error = true;
      return -1;
    }
    // 服务器未消费完本次 Write 的数据但连接已结束：按错误处理，避免调用方误以为全部写入
    kodi::Log(ADDON_LOG_ERROR, "FastVFS: Write transfer finished before all bytes sent (%zu/%zu)",
              m_write_buffer_pos, m_write_buffer_size);
    m_write_error = true;
    return -1;
  }

  ssize_t written = (ssize_t)m_write_buffer_pos;
  m_logical_position += written;
  return written;
}

int CCurlBuffer::Truncate(int64_t /*size*/)
{
  // HTTP/WebDAV 不支持 Truncate, 与 Kodi CurlFile 行为一致
  return -1;
}
