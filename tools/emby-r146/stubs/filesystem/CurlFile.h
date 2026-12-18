/*
 *  Test-only stub of Kodi's xbmc/filesystem/CurlFile.h.
 *
 *  Provides exactly the surface EmbyClient.cpp uses:
 *    - protected m_postdata / m_postdataset / m_httpresponse (CEmbyHttpFile touches them)
 *    - SetTimeout / SetLowSpeedTime / SetRequestHeader / SetMimeType / SetCustomRequest
 *    - Open(const CURL&) / Read(void*, size_t) / Close()
 *
 *  Transport is real libcurl (host 8.5.0 >= 7.83) talking to mock_emby.py. This
 *  is the minimal-interface stub: no Kodi dependency chain (no CFile/IFile,
 *  CServiceBroker, settings, HttpHeader, RingBuffer, DNS cache, etc.).
 *
 *  failonerror protocol option (EmbyClient appends "|failonerror=false") is
 *  honored so 401 bodies stay readable and the exact error text is produced by
 *  the real EmbyClient.cpp code path.
 */

#pragma once

#include "URL.h"

// Kodi 用 typedef void CURL_HANDLE 规避 libcurl 的 `typedef void CURL` 与自家
// class CURL 的冲突；这里用同样的别名手法：在包含 curl.h 时把 CURL 改名。
#define CURL CURL_HANDLE
#include <curl/curl.h>
#undef CURL

#include <algorithm>
#include <cstddef>
#include <cstring>
#include <map>
#include <string>
#include <sys/types.h>

namespace XFILE
{

class CCurlFile
{
public:
  virtual ~CCurlFile() = default;

  bool Open(const CURL& url)
  {
    m_body.clear();
    m_pos = 0;
    m_httpresponse = 0;

    std::map<std::string, std::string> opts;
    url.GetProtocolOptions(opts);
    bool failOnError = true;
    const auto it = opts.find("failonerror");
    if (it != opts.end())
      failOnError = (it->second == "true");

    CURL_HANDLE* easy = curl_easy_init();
    if (easy == nullptr)
      return false;

    const std::string target = url.GetWithoutOptions();
    curl_easy_setopt(easy, CURLOPT_URL, target.c_str());
    curl_easy_setopt(easy, CURLOPT_WRITEFUNCTION, &CCurlFile::WriteCallback);
    curl_easy_setopt(easy, CURLOPT_WRITEDATA, this);
    curl_easy_setopt(easy, CURLOPT_FAILONERROR, failOnError ? 1L : 0L);
    curl_easy_setopt(easy, CURLOPT_FOLLOWLOCATION, 1L);
    curl_easy_setopt(easy, CURLOPT_TIMEOUT, m_timeout > 0 ? m_timeout : 15L);
    curl_easy_setopt(easy, CURLOPT_NOSIGNAL, 1L);

    curl_slist* headers = nullptr;
    for (const auto& h : m_requestheaders)
    {
      const std::string line = h.first + ": " + h.second;
      headers = curl_slist_append(headers, line.c_str());
    }
    if (headers != nullptr)
      curl_easy_setopt(easy, CURLOPT_HTTPHEADER, headers);

    if (m_postdataset)
    {
      curl_easy_setopt(easy, CURLOPT_POSTFIELDS, m_postdata.c_str());
      curl_easy_setopt(easy, CURLOPT_POSTFIELDSIZE, static_cast<long>(m_postdata.size()));
    }
    if (!m_customrequest.empty())
      curl_easy_setopt(easy, CURLOPT_CUSTOMREQUEST, m_customrequest.c_str());
    if (m_lowspeedtime > 0)
      curl_easy_setopt(easy, CURLOPT_LOW_SPEED_TIME, m_lowspeedtime);

    const CURLcode rc = curl_easy_perform(easy);
    long code = 0;
    curl_easy_getinfo(easy, CURLINFO_RESPONSE_CODE, &code);
    curl_easy_cleanup(easy);
    if (headers != nullptr)
      curl_slist_free_all(headers);

    m_httpresponse = (rc == CURLE_OK) ? code : ((code > 0) ? code : 0);
    if (rc != CURLE_OK && m_httpresponse == 0)
      return false;
    if (m_httpresponse <= 0 || (failOnError && m_httpresponse >= 400))
      return false;
    return true;
  }

  void Close()
  {
    m_body.clear();
    m_pos = 0;
  }

  ssize_t Read(void* lpBuf, size_t uiBufSize)
  {
    if (m_pos >= m_body.size())
      return 0;
    const size_t n = std::min(uiBufSize, m_body.size() - m_pos);
    std::memcpy(lpBuf, m_body.data() + m_pos, n);
    m_pos += n;
    return static_cast<ssize_t>(n);
  }

  void SetCustomRequest(const std::string& request) { m_customrequest = request; }
  void SetTimeout(int connecttimeout) { m_timeout = connecttimeout; }
  void SetLowSpeedTime(int lowspeedtime) { m_lowspeedtime = lowspeedtime; }
  void SetPostData(const std::string& postdata) { m_postdata = postdata; }
  void SetMimeType(const std::string& mimetype) { SetRequestHeader("Content-Type", mimetype); }

  void SetRequestHeader(const std::string& header, const std::string& value)
  {
    m_requestheaders[header] = value;
  }

  void SetRequestHeader(const std::string& header, long value)
  {
    m_requestheaders[header] = std::to_string(value);
  }

protected:
  std::string m_postdata;
  bool m_postdataset = false;
  long m_httpresponse = 0;

private:
  static size_t WriteCallback(char* ptr, size_t size, size_t nmemb, void* userdata)
  {
    CCurlFile* self = static_cast<CCurlFile*>(userdata);
    const size_t bytes = size * nmemb;
    self->m_body.append(ptr, bytes);
    return bytes;
  }

  std::string m_body;
  size_t m_pos = 0;
  std::map<std::string, std::string> m_requestheaders;
  std::string m_customrequest;
  long m_timeout = 15;
  long m_lowspeedtime = 0;
};

} // namespace XFILE
