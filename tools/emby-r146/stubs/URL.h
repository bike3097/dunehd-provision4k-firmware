/*
 *  Test-only stub of Kodi's xbmc/URL.h.
 *
 *  Scope: only what xbmc/filesystem/Emby/EmbyClient.cpp actually uses.
 *  Kept in sync with the real header by reading it in the patched source tree;
 *  the semantics that EmbyClient depends on are preserved:
 *    - CURL::Encode() keeps ASCII alphanumerics plus "-._!()" (RFC1738),
 *      everything else becomes lowercase %xx.
 *    - The part after '|' are protocol options ("failonerror=false", ...),
 *      the rest is scheme://host[:port]/path[?query].
 *  Deliberate simplification: query string stays inside the file name
 *  (real Kodi splits it into m_strOptions) because the stub transport only
 *  needs a ready-to-send request target.
 */

#pragma once

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <map>
#include <string>
#include <string_view>

// Locale independent ASCII alphanumerics, mirrors StringUtils::isasciialphanum.
inline bool isascii_alnum(char chr)
{
  return (chr >= '0' && chr <= '9') || (chr >= 'a' && chr <= 'z') || (chr >= 'A' && chr <= 'Z');
}

class CURL
{
public:
  explicit CURL(std::string strURL) { Parse(std::move(strURL)); }

  CURL() = default;
  virtual ~CURL(void) = default;

  void Reset()
  {
    m_iPort = 0;
    m_strHostName.clear();
    m_strFileName.clear();
    m_strProtocol.clear();
    m_strOptions.clear();
    m_strProtocolOptions.clear();
    m_protocolOptions.clear();
  }

  void Parse(std::string strURL);

  const std::string& GetHostName() const { return m_strHostName; }
  int GetPort() const { return m_iPort; }
  const std::string& GetProtocol() const { return m_strProtocol; }
  const std::string& GetFileName() const { return m_strFileName; }
  const std::string& GetOptions() const { return m_strOptions; }
  const std::string& GetProtocolOptions() const { return m_strProtocolOptions; }

  std::string Get() const;
  std::string GetWithoutOptions() const;

  void GetProtocolOptions(std::map<std::string, std::string>& options) const;
  bool HasProtocolOption(const std::string& key) const;
  std::string GetProtocolOption(const std::string& key) const;

  static std::string Encode(std::string_view strURLData);
  static std::string Decode(std::string_view strURLData);

private:
  // Parse one "key=value" pair out of a protocol option list.
  void AddProtocolOption(const std::string& item, std::string& key, std::string& value)
  {
    if (item.empty())
      return;
    const size_t eqPos = item.find('=');
    std::string rawKey = (eqPos == std::string::npos) ? item : item.substr(0, eqPos);
    const std::string rawValue = (eqPos == std::string::npos) ? "" : item.substr(eqPos + 1);
    std::transform(rawKey.begin(), rawKey.end(), rawKey.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    key = rawKey;
    value = rawValue;
    m_protocolOptions[key] = value;
  }

  int m_iPort = 0;
  std::string m_strHostName;
  std::string m_strFileName;
  std::string m_strProtocol;
  std::string m_strOptions;
  std::string m_strProtocolOptions;
  std::map<std::string, std::string> m_protocolOptions;
};

inline void CURL::Parse(std::string strURL)
{
  Reset();

  const size_t schemePos = strURL.find("://");
  if (schemePos == std::string::npos)
  {
    m_strFileName = std::move(strURL);
    return;
  }

  m_strProtocol = strURL.substr(0, schemePos);
  std::transform(m_strProtocol.begin(), m_strProtocol.end(), m_strProtocol.begin(),
                 [](unsigned char c) { return static_cast<char>(std::tolower(c)); });

  std::string rest = strURL.substr(schemePos + 3);

  // Protocol options are separated by '|' (e.g. "|failonerror=false").
  const size_t protoOptPos = rest.find('|');
  if (protoOptPos != std::string::npos)
  {
    m_strProtocolOptions = rest.substr(protoOptPos + 1);
    rest = rest.substr(0, protoOptPos);
    std::string key;
    std::string value;
    std::string item;
    for (char c : m_strProtocolOptions)
    {
      if (c == '&')
      {
        AddProtocolOption(item, key, value);
        item.clear();
        continue;
      }
      item.push_back(c);
    }
    AddProtocolOption(item, key, value);
  }

  // Strip optional user:password@ part.
  const size_t atPos = rest.find('@');
  const size_t slashPos = rest.find('/');
  if (atPos != std::string::npos && (slashPos == std::string::npos || atPos < slashPos))
    rest = rest.substr(atPos + 1);

  std::string authority;
  if (slashPos == std::string::npos)
  {
    authority = rest;
    m_strFileName = "/";
  }
  else
  {
    authority = rest.substr(0, rest.find('/'));
    m_strFileName = rest.substr(rest.find('/'));
  }

  const size_t colonPos = authority.rfind(':');
  if (colonPos != std::string::npos)
  {
    m_strHostName = authority.substr(0, colonPos);
    m_iPort = std::atoi(authority.c_str() + colonPos + 1);
  }
  else
  {
    m_strHostName = authority;
    m_iPort = (m_strProtocol == "https") ? 443 : 80;
  }

  if (m_strHostName.empty())
  {
    m_iPort = 0;
    m_strFileName = "/";
  }
}

inline std::string CURL::Get() const
{
  if (m_strProtocol.empty())
    return m_strFileName;

  std::string url = m_strProtocol + "://" + m_strHostName;
  if (m_iPort != 0 && m_iPort != 80 && m_iPort != 443)
    url += ":" + std::to_string(m_iPort);
  url += m_strFileName;
  if (!m_strProtocolOptions.empty())
    url += "|" + m_strProtocolOptions;
  return url;
}

inline std::string CURL::GetWithoutOptions() const
{
  if (m_strProtocol.empty())
    return m_strFileName;
  std::string url = m_strProtocol + "://" + m_strHostName;
  if (m_iPort != 0 && m_iPort != 80 && m_iPort != 443)
    url += ":" + std::to_string(m_iPort);
  url += m_strFileName;
  return url;
}

inline void CURL::GetProtocolOptions(std::map<std::string, std::string>& options) const
{
  options = m_protocolOptions;
}

inline bool CURL::HasProtocolOption(const std::string& key) const
{
  return m_protocolOptions.find(key) != m_protocolOptions.end();
}

inline std::string CURL::GetProtocolOption(const std::string& key) const
{
  const auto it = m_protocolOptions.find(key);
  return it == m_protocolOptions.end() ? std::string{} : it->second;
}

inline std::string CURL::Encode(std::string_view strURLData)
{
  std::string strResult;
  strResult.reserve(strURLData.length() * 2);

  for (auto kar : strURLData)
  {
    // Don't URL encode "-_.!()" according to RFC1738
    if (isascii_alnum(kar) || kar == '-' || kar == '.' || kar == '_' || kar == '!' || kar == '(' ||
        kar == ')')
      strResult.push_back(kar);
    else
    {
      static const char* hexDigits = "0123456789abcdef";
      strResult.push_back('%');
      strResult.push_back(hexDigits[(static_cast<unsigned char>(kar) >> 4) & 0x0F]);
      strResult.push_back(hexDigits[static_cast<unsigned char>(kar) & 0x0F]);
    }
  }

  return strResult;
}

inline std::string CURL::Decode(std::string_view strURLData)
{
  std::string strResult;
  strResult.reserve(strURLData.length());

  for (size_t i = 0; i < strURLData.size(); ++i)
  {
    if (strURLData[i] == '%' && i + 2 < strURLData.size())
    {
      const std::string hex(strURLData.substr(i + 1, 2));
      strResult.push_back(static_cast<char>(std::strtol(hex.c_str(), nullptr, 16)));
      i += 2;
      continue;
    }
    strResult.push_back(strURLData[i]);
  }

  return strResult;
}
