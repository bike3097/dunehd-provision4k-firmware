#!/usr/bin/env python3
"""从 harness 的 CurlBuffer.cpp 机械变换出 Kodi 原生版 StreamFast/CurlBuffer.cpp。

变换规则（尽量少改动核心逻辑）：
1. #include "client.h" -> #include "FastVFSCompat.h"
2. #include <kodi/...>  -> #include "FastVFSCompat.h"
3. kodi::Log(ADDON_LOG_X, ...) -> FastVFSLog(FVL_X, ...)   （printf 风格保持不变）
4. kodi::addon::VFSUrl -> CFastVFSUrl（兼容 CURL 的轻量串类）
5. #include "tinyxml2.h" 保留（代理读取用）
核心引擎逻辑（Range/环形缓冲/LRU/ISO 预取/Seek）一行不动。
"""
import sys, re

src = sys.argv[1]
dst = sys.argv[2]
s = open(src, encoding="utf-8").read()

# 1. include 替换
s = s.replace('#include "client.h"', '#include "FastVFSCompat.h"')
s = re.sub(r'#include <kodi/[^>]+>//?[^\n]*\n', '', s)
s = re.sub(r'#include <kodi/[^>]+>\n', '', s)
# 确保 compat 头在 tinyxml2 之前出现一次
if '#include "FastVFSCompat.h"' not in s:
    lines = s.split('\n')
    idx = next((i for i,l in enumerate(lines) if l.startswith('#include')), 0)
    lines.insert(idx, '#include "FastVFSCompat.h"')
    s = '\n'.join(lines)

# 2. 日志：printf 风格保留，只换函数名与级别宏
level_map = {
    'ADDON_LOG_DEBUG': 'FVL_DEBUG',
    'ADDON_LOG_INFO': 'FVL_INFO',
    'ADDON_LOG_WARNING': 'FVL_WARNING',
    'ADDON_LOG_ERROR': 'FVL_ERROR',
}
def log_repl(m):
    lvl = level_map.get(m.group(1), 'FVL_INFO')
    return 'FastVFSLog(%s, ' % lvl
s = re.sub(r'kodi::Log\((ADDON_LOG_[A-Z]+),\s*', log_repl, s)

# 3. VFSUrl 兼容类
s = s.replace('kodi::addon::VFSUrl', 'CFastVFSUrl')

# 4. 其余 kodi:: API 通过 compat 头承接（GetUserAgent/TranslateSpecialProtocol）
s = s.replace('kodi::network::GetUserAgent()', 'FastVFSGetUserAgent()')
s = s.replace('kodi::vfs::TranslateSpecialProtocol(', 'FastVFSTranslateSpecialProtocol(')

open(dst, 'w', encoding="utf-8").write(s)

# 统计
print("生成:", dst)
print("剩余 kodi:: 出现次数:", s.count('kodi::'))
print("FastVFSLog 次数:", s.count('FastVFSLog('))
print("CFastVFSUrl 次数:", s.count('CFastVFSUrl'))
