/*
 *  Test-only stub of Kodi's xbmc/utils/log.h (+ xbmc/commons/ilog.h constants).
 *
 *  Scope: EmbyClient.cpp only uses CLog::Log(LOGDEBUG, ...) with "{}"
 *  placeholders. Log output goes to stderr and is silenced unless
 *  EMBY_TEST_VERBOSE=1 is set, so the harness output stays readable.
 */

#pragma once

#include <cstdlib>
#include <iostream>
#include <sstream>
#include <string>
#include <utility>

// Log levels, same numeric values as xbmc/commons/ilog.h.
constexpr int LOGDEBUG = 0;
constexpr int LOGINFO = 1;
constexpr int LOGWARNING = 2;
constexpr int LOGERROR = 3;
constexpr int LOGFATAL = 4;

class CLog
{
public:
  template<typename... Args>
  static void Log(int level, const std::string& format, Args&&... args)
  {
    (void)level;
    if (std::getenv("EMBY_TEST_VERBOSE") == nullptr)
      return;

    std::cerr << "[emby-test] " << format;
    AppendArgs(std::cerr, std::forward<Args>(args)...);
    std::cerr << std::endl;
  }

private:
  static void AppendArgs(std::ostream&) {}

  template<typename T, typename... Rest>
  static void AppendArgs(std::ostream& os, T&& value, Rest&&... rest)
  {
    os << ' ' << value;
    AppendArgs(os, std::forward<Rest>(rest)...);
  }
};
