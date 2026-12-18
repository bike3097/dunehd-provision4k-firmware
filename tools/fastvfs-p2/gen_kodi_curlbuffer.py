#!/usr/bin/env python3
"""把上游 vfs.stream.fast 2.2.0 的 CurlBuffer.{h,cpp} 机械转换为 Kodi 内置版 StreamFast/CurlBuffer.{h,cpp}。

变换规则（核心引擎逻辑保持上游 2.2.0 原样，只做集成适配）：
1. 去掉 Kodi addon SDK 头文件 / client.h，改 include FastVFSCompat.h；
2. curl 的 CURL 类型重命名为 CURL_HANDLE（Kodi 已有 class CURL）；
3. kodi::Log(ADDON_LOG_X, ...) -> FastVFSLog(FVL_X, ...)（printf 风格保留）；
4. kodi::addon::VFSUrl -> CFastVFSUrl；
5. kodi::network::GetUserAgent -> FastVFSGetUserAgent；
6. kodi::vfs::TranslateSpecialProtocol -> FastVFSTranslateSpecialProtocol；
7. 安全加固：默认关闭 CURLOPT_VERBOSE（不把 Authorization/Cookie 头写入日志）；
   日志中的 URL 统一去除 query / |协议选项（m_safe_url 由 CFastVFSUrl::GetRedacted 脱敏）。

用法：
  gen_kodi_curlbuffer.py <upstream_src/CurlBuffer.cpp> <kodi>/xbmc/filesystem/StreamFast/CurlBuffer.cpp
  gen_kodi_curlbuffer.py <upstream_src/CurlBuffer.h>   <kodi>/xbmc/filesystem/StreamFast/CurlBuffer.h
"""

import re
import sys

src_path, dst_path = sys.argv[1], sys.argv[2]
is_header = src_path.endswith(".h")
s = open(src_path, encoding="utf-8").read()

# 1. 头文件处理：去掉 curl/curl.h 与 kodi 头，先插入兼容层；cpp 去掉 kodi/client 头
s = s.replace('#include "client.h"', '#include "FastVFSCompat.h"')
s = re.sub(r"#include <kodi/[^>]+>[^\n]*\n", "", s)
if is_header:
    s = s.replace("#include <curl/curl.h>\n", "")

# 2. CURL 类型重命名（仅完整单词，不碰 CURLcode/CURLOPT_/CURLM）
s = re.sub(r"(?<![A-Za-z0-9_])CURL(?![A-Za-z0-9_])", "CURL_HANDLE", s)

# 3. 插入 FastVFSCompat.h（放在首次 #include 或 #pragma once 之后）
if '#include "FastVFSCompat.h"' not in s:
    lines = s.split("\n")
    if is_header:
        idx = next((i for i, l in enumerate(lines) if l.strip() == "#pragma once"), -1)
        lines.insert(idx + 1, '\n#include "FastVFSCompat.h"')
    else:
        idx = next((i for i, l in enumerate(lines) if l.startswith("#include")), 0)
        lines.insert(idx, '#include "FastVFSCompat.h"')
    s = "\n".join(lines)

s = s.replace("kodi::addon::VFSUrl", "CFastVFSUrl")

if not is_header:
    # 4. 日志
    level_map = {
        "ADDON_LOG_DEBUG": "FVL_DEBUG",
        "ADDON_LOG_INFO": "FVL_INFO",
        "ADDON_LOG_WARNING": "FVL_WARNING",
        "ADDON_LOG_ERROR": "FVL_ERROR",
    }

    def log_repl(m):
        return "FastVFSLog(%s, " % level_map.get(m.group(1), "FVL_INFO")

    s = re.sub(r"kodi::Log\((ADDON_LOG_[A-Z]+),\s*", log_repl, s)
    s = re.sub(r"kodi::Log\(\s*level,\s*", "FastVFSLog(level, ", s)

    # 4b. [R145/2.2.0] 引擎在 Stat 里直接声明 ADDON_LOG 类型变量做日志分级，
    #     Kodi 原生无此类型（仅插件 SDK 有），映射到兼容层 EFastVFSLogLevel/FVL_*。
    s = s.replace(
        "const ADDON_LOG level = expected ? ADDON_LOG_DEBUG : ADDON_LOG_ERROR;",
        "const EFastVFSLogLevel level = expected ? FVL_DEBUG : FVL_ERROR;",
    )

    # 5. VFSUrl / 其余 kodi API
    s = s.replace("kodi::network::GetUserAgent()", "FastVFSGetUserAgent()")
    s = s.replace("kodi::vfs::TranslateSpecialProtocol(", "FastVFSTranslateSpecialProtocol(")

    # 6. 安全加固：默认关闭 CURLOPT_VERBOSE（避免认证头进入 kodi.log）
    old_verbose = "curl_easy_setopt(curl, CURLOPT_VERBOSE, 1L);"
    if old_verbose in s:
        s = s.replace(
            old_verbose,
            "curl_easy_setopt(curl, CURLOPT_VERBOSE, 0L); // built-in: 默认关闭，避免日志泄露认证头",
        )

    # 7. 日志 URL 脱敏增强：抹掉 userinfo + query/|options
    old_redact = """static std::string RedactUrlString(const std::string &url)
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
}"""
    new_redact = """static std::string RedactUrlString(const std::string &url)
{
  // 日志脱敏：同时去掉 user:pass@ 与 ?query / |protocol-options（可能含 api_key/签名 token）
  size_t cut = url.find_first_of("?|");
  std::string base = (cut == std::string::npos) ? url : url.substr(0, cut);
  size_t scheme = base.find("://");
  if (scheme != std::string::npos)
  {
    size_t auth_start = scheme + 3;
    size_t slash = base.find('/', auth_start);
    size_t at = base.find('@', auth_start);
    if (at != std::string::npos && (slash == std::string::npos || at < slash))
      base = base.substr(0, auth_start) + "***@" + base.substr(at + 1);
  }
  return base;
}"""
    if old_redact in s:
        s = s.replace(old_redact, new_redact)

    # 重定向日志同样脱敏（original_url / effective_url 可能带签名 query）
    old_redirect_log = 'FastVFSLog(FVL_DEBUG, "FastVFS: %s detected redirect: %s -> %s", context_name, original_url.c_str(), effective_url_str.c_str());'
    if old_redirect_log in s:
        s = s.replace(
            old_redirect_log,
            'FastVFSLog(FVL_DEBUG, "FastVFS: %s detected redirect: %s -> %s", context_name, RedactUrlString(original_url).c_str(), RedactUrlString(effective_url_str).c_str());',
        )

# 8. 防御性重置：Open 时允许对象在 Close 后再次 Open（Kodi ReOpen 场景）
if not is_header:
    anchor = "  // 初始化基础状态\n  m_logical_position = 0;"
    if anchor in s:
        s = s.replace(
            anchor, "  // 初始化基础状态\n  m_closed = false;\n  m_logical_position = 0;", 1
        )

baseline = (
    "// Built-in FastVFS: generated from vfs.stream.fast v2.2.0 upstream source "
    "by tools/fastvfs-p2/gen_kodi_curlbuffer.py\n"
)
if not s.startswith("// Built-in FastVFS:"):
    if is_header and s.startswith("#pragma once\n"):
        s = "#pragma once\n" + baseline + s[len("#pragma once\n") :]
    else:
        s = baseline + s

open(dst_path, "w", encoding="utf-8").write(s)

print("生成:", dst_path)
print("剩余 kodi:: 出现次数:", s.count("kodi::"))
print("FastVFSLog 次数:", s.count("FastVFSLog("))
print("CFastVFSUrl 次数:", s.count("CFastVFSUrl"))
print("CURL 类型残留:", len(re.findall(r"(?<![A-Za-z0-9_])CURL(?![A-Za-z0-9_])", s)))
print("VERBOSE 1L 残留:", s.count("CURLOPT_VERBOSE, 1L"))
