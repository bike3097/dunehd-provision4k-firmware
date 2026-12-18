#pragma once
#include <string>
class CURL {
public:
  CURL() = default;
  explicit CURL(std::string s) : m_raw(std::move(s)) { Parse(); }
  const std::string& GetUserName() const { return m_user; }
  const std::string& GetPassWord() const { return m_pass; }
  const std::string& GetFileName() const { return m_file; }
  const std::string& GetProtocol() const { return m_protocol; }
  std::string Get() const { return m_raw; }
private:
  void Parse() {
    size_t p = m_raw.find("://");
    if (p != std::string::npos) {
      m_protocol = m_raw.substr(0, p);
      size_t authStart = p + 3;
      size_t slash = m_raw.find('/', authStart);
      std::string auth = m_raw.substr(authStart, (slash == std::string::npos ? m_raw.size() : slash) - authStart);
      size_t at = auth.rfind('@');
      if (at != std::string::npos) {
        std::string userinfo = auth.substr(0, at);
        size_t colon = userinfo.find(':');
        m_user = userinfo.substr(0, colon);
        if (colon != std::string::npos) m_pass = userinfo.substr(colon + 1);
      }
      m_file = (slash == std::string::npos) ? "/" : m_raw.substr(slash);
    } else {
      m_file = m_raw;
    }
  }
  std::string m_raw, m_protocol, m_user, m_pass, m_file;
};
