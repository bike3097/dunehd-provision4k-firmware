#!/usr/bin/env python3
"""展开 DTS 文件的 #include "..." 指令（递归），保留其他内容原样输出。"""
import os
import re
import sys

# 简单的 #include "path" 匹配（不处理 #include <path>，DTS 里不用）
INC_RE = re.compile(r'^\s*#include\s+"([^"]+)"\s*$')

def expand(path, search_dirs, seen=None):
    if seen is None:
        seen = set()
    path = os.path.abspath(path)
    if path in seen:
        return f"/* circular include: {path} */\n"
    seen.add(path)

    # 找到文件: 先绝对路径, 再 search_dirs
    found = None
    if os.path.isfile(path):
        found = path
    else:
        for d in search_dirs:
            cand = os.path.join(d, os.path.basename(path))
            if os.path.isfile(cand):
                found = cand
                break
    if not found:
        return f"/* include not found: {path} */\n"

    cur_dir = os.path.dirname(found)
    out = []
    with open(found, 'r') as f:
        for line in f:
            m = INC_RE.match(line)
            if m:
                inc_path = m.group(1)
                # include 搜索: 当前文件目录 优先, 然后 search_dirs
                extra_dirs = [cur_dir] + search_dirs
                out.append(f"/* >>> include {inc_path} */\n")
                out.append(expand(inc_path, extra_dirs, seen.copy()))
                out.append(f"/* <<< end include {inc_path} */\n")
            else:
                out.append(line)
    return ''.join(out)

if __name__ == '__main__':
    if len(sys.argv) < 3:
        print(f"用法: {sys.argv[0]} <input.dts> <out.dts> [search_dir ...]")
        sys.exit(1)
    src = sys.argv[1]
    dst = sys.argv[2]
    dirs = sys.argv[3:]
    result = expand(src, [os.path.dirname(src)] + dirs)
    with open(dst, 'w') as f:
        f.write(result)
    print(f"展开完成: {len(result.splitlines())} 行 → {dst}")
