/*
 *  Test-only stub of Kodi's xbmc/utils/StringUtils.h.
 *
 *  Scope: only the members used by xbmc/filesystem/Emby/EmbyClient.cpp:
 *    Format()      -> "{}" placeholders with fmt::format semantics
 *    Trim()        -> in-place whitespace trim
 *    StartsWithNoCase() / EqualsNoCase() -> case insensitive compares
 *
 *  Format() is re-implemented with a tiny printf-free formatter instead of
 *  pulling in libfmt, so the host build of the harness needs nothing but a
 *  C++17 compiler. "{}" consumes one argument in order, "{{" / "}}" are the
 *  escaped braces, matching fmt::format.
 */

#pragma once

#include <algorithm>
#include <cctype>
#include <sstream>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

class StringUtils
{
public:
  template<typename... Args>
  static std::string Format(const std::string& fmt, Args&&... args)
  {
    std::vector<std::string> values;
    Collect(values, std::forward<Args>(args)...);
    return FormatImpl(fmt, values);
  }

  static std::string& Trim(std::string& str)
  {
    const auto notSpace = [](unsigned char c) { return std::isspace(c) == 0; };
    str.erase(str.begin(),
              std::find_if(str.begin(), str.end(), [&](char c) { return notSpace(static_cast<unsigned char>(c)); }));
    str.erase(std::find_if(str.rbegin(), str.rend(), [&](char c) { return notSpace(static_cast<unsigned char>(c)); }).base(),
              str.end());
    return str;
  }

  static bool StartsWithNoCase(const std::string& str1, const char* s2)
  {
    const std::string other(s2 == nullptr ? "" : s2);
    if (str1.size() < other.size())
      return false;
    return EqualsNoCase(str1.substr(0, other.size()), other);
  }

  static bool EqualsNoCase(const std::string& str1, const char* s2)
  {
    const std::string other(s2 == nullptr ? "" : s2);
    if (str1.size() != other.size())
      return false;
    for (size_t i = 0; i < str1.size(); ++i)
    {
      if (std::tolower(static_cast<unsigned char>(str1[i])) !=
          std::tolower(static_cast<unsigned char>(other[i])))
        return false;
    }
    return true;
  }

  static bool EqualsNoCase(const std::string& str1, const std::string& str2)
  {
    return EqualsNoCase(str1, str2.c_str());
  }

private:
  // Convert one argument to its string form the way fmt would render it.
  template<typename T>
  static std::string ToString(const T& value)
  {
    std::ostringstream oss;
    oss << value;
    return oss.str();
  }

  static std::string ToString(const std::string& value) { return value; }
  static std::string ToString(const char* value) { return value == nullptr ? "" : std::string(value); }

  static void Collect(std::vector<std::string>&) {}

  template<typename T, typename... Rest>
  static void Collect(std::vector<std::string>& values, T&& value, Rest&&... rest)
  {
    values.push_back(ToString(std::forward<T>(value)));
    Collect(values, std::forward<Rest>(rest)...);
  }

  static std::string FormatImpl(const std::string& fmt, const std::vector<std::string>& values)
  {
    std::string out;
    out.reserve(fmt.size() + 16);

    size_t nextArg = 0;
    for (size_t i = 0; i < fmt.size(); ++i)
    {
      const char c = fmt[i];
      if (c == '{')
      {
        if (i + 1 < fmt.size() && fmt[i + 1] == '{')
        {
          out.push_back('{');
          ++i;
          continue;
        }
        if (i + 1 < fmt.size() && fmt[i + 1] == '}')
        {
          if (nextArg < values.size())
            out += values[nextArg++];
          ++i;
          continue;
        }
        // Unknown placeholder: keep it verbatim, fmt would raise here.
        out.push_back(c);
        continue;
      }
      if (c == '}' && i + 1 < fmt.size() && fmt[i + 1] == '}')
      {
        out.push_back('}');
        ++i;
        continue;
      }
      out.push_back(c);
    }
    return out;
  }
};
