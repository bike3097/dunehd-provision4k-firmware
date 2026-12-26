#pragma once
#include <string>
#include <vector>
#include <utility>
#include <sstream>
#include <mutex>
#define LOGDEBUG 0
#define LOGINFO 1
#define LOGWARNING 2
#define LOGERROR 3
#define LOGFATAL 4
namespace fvtest {
struct Store {
  std::mutex mu;
  std::vector<std::pair<int, std::string>> logs;
};
inline Store& GetStore() {
  // Intentionally process-lifetime: DeferredSessions may log during static destruction.
  static Store* store = new Store();
  return *store;
}
inline void AddLog(int level, std::string msg) {
  std::lock_guard<std::mutex> lock(GetStore().mu);
  GetStore().logs.emplace_back(level, std::move(msg));
}
inline std::vector<std::pair<int, std::string>> Snapshot() {
  std::lock_guard<std::mutex> lock(GetStore().mu);
  return GetStore().logs;
}
inline void Clear() {
  std::lock_guard<std::mutex> lock(GetStore().mu);
  GetStore().logs.clear();
}
}
class CLog {
public:
  template<typename... Args>
  static void Log(int level, const char* fmt, Args&&... args) {
    std::string out = fmt ? fmt : "";
    ((out += ToStr(args)), ...);
    fvtest::AddLog(level, std::move(out));
  }
  bool IsLogLevelLogged(int) const { return true; }
private:
  template<typename T> static std::string ToStr(const T& v) { std::ostringstream os; os << " " << v; return os.str(); }
};
