#pragma once
// Harness stub: 模拟 Kodi addon-instance/VFS.h 中 CurlBuffer 用到的最小子集
#include <string>
#include <cstdarg>
#include <cstdio>
#include <ctime>

// 日志级别（对齐 kodi 的 ADDON_LOG_*）
enum AddonLogLevel {
  ADDON_LOG_DEBUG = 0,
  ADDON_LOG_INFO = 1,
  ADDON_LOG_WARNING = 2,
  ADDON_LOG_ERROR = 3,
  ADDON_LOG_FATAL = 4
};
typedef AddonLogLevel ADDON_LOG;

namespace kodi {

// printf 风格日志：harness 下输出到 stderr，带级别前缀
inline void Log(int level, const char* fmt, ...) {
  static const char* tags[] = {"DEBUG", "INFO", "WARNING", "ERROR", "FATAL"};
  fprintf(stderr, "[FastVFS:%s] ", tags[level >= 0 && level <= 4 ? level : 4]);
  va_list args;
  va_start(args, fmt);
  vfprintf(stderr, fmt, args);
  va_end(args);
  fprintf(stderr, "\n");
}

namespace addon {

// VFSUrl 在真实 SDK 中继承 std::string，这里等价实现 + 三个 getter
class VFSUrl : public std::string {
public:
  using std::string::string;
  VFSUrl() = default;
  VFSUrl(const std::string& s) : std::string(s) {}
  const std::string& GetURL() const { return *this; }
  std::string GetUsername() const { return m_username; }
  std::string GetPassword() const { return m_password; }
  // 日志脱敏：模拟 Kodi VFSUrl::GetRedacted（去掉 userinfo 与 query/|options）
  std::string GetRedacted() const {
    const size_t cut = find_first_of("?|");
    std::string base = (cut == std::string::npos) ? static_cast<std::string>(*this) : substr(0, cut);
    const size_t scheme = base.find("://");
    if (scheme != std::string::npos) {
      const size_t auth = scheme + 3;
      const size_t slash = base.find('/', auth);
      const size_t at = base.find('@', auth);
      if (at != std::string::npos && (slash == std::string::npos || at < slash))
        base = base.substr(0, auth) + "***@" + base.substr(at + 1);
    }
    return base;
  }
  void SetCredentials(const std::string& u, const std::string& p) {
    m_username = u; m_password = p;
  }
private:
  std::string m_username;
  std::string m_password;
};

} // namespace addon

namespace vfs {
struct FileStatus {
  time_t m_time{0};
  int64_t m_size{0};
  bool m_isdir{false};
};
inline std::string TranslateSpecialProtocol(const std::string& path) {
  // harness: 把 special://userdata/ 映射到当前工作目录下的临时配置
  const std::string key = "special://userdata/";
  if (path.rfind(key, 0) == 0) return "./harness_userdata/" + path.substr(key.size());
  return path;
}
} // namespace vfs

} // namespace kodi
