#!/usr/bin/env python3
"""用 Kodi 真实交叉编译 flags 单独编译新增的 4 个 cpp，做语法/类型检查。
不污染 build 树：输出到 /tmp，include 优先指向 p2 工作区。"""
import json, subprocess, sys, os, shlex

BUILDDIR = "/workspace/blu-ray-player-system-backup/CoreELEC-cpm/build.DuneHD-Amlogic-ng.arm-21/build/kodi-e0614d7a6713369bbcfe42152223f1cdaec3dbf1/.armv8a-libreelec-linux-gnueabihf"
P2NEW = "/root/.codebuddy/artifact/2f8a7d30-9c21-4f0b-1d8c-03cac3c96000/fastvfs-p2/kodi-new/xbmc/filesystem"
KODI_SRC = "/workspace/blu-ray-player-system-backup/CoreELEC-cpm/build.DuneHD-Amlogic-ng.arm-21/build/kodi-e0614d7a6713369bbcfe42152223f1cdaec3dbf1"
OUTDIR = "/tmp/fastvfs_p2_obj"
os.makedirs(OUTDIR, exist_ok=True)

cc = json.load(open(f"{BUILDDIR}/compile_commands.json"))
tmpl = None
for e in cc:
    if e["file"].endswith("filesystem/CurlFile.cpp"):
        tmpl = e["command"]
        break
assert tmpl, "找不到 CurlFile.cpp 编译命令"

# 拆分命令，定位源文件与 -o 输出，替换
parts = shlex.split(tmpl)
src_idx = parts.index("-c") + 1
o_idx = parts.index("-o") + 1
base_flags = parts[:]

new_files = [
    "StreamFast/FastVFSCompat.cpp",
    "StreamFast/CurlBuffer.cpp",
    "StreamFast/tinyxml2.cpp",
    "FastCurlFile.cpp",
]

# 追加最高优先级 include，让 "FastCurlFile.h"/"StreamFast/..." 解析到 p2 工作区
extra_inc = ["-I" + P2NEW, "-I" + KODI_SRC + "/xbmc/filesystem", "-I" + P2NEW + "/StreamFast"]

fails = 0
for rel in new_files:
    src = f"{P2NEW}/{rel}"
    obj = f"{OUTDIR}/{rel.replace('/', '_')}.o"
    cmd = base_flags[:]
    cmd[src_idx] = src
    cmd[o_idx] = obj
    # 在第一个 -I 前插入额外 include
    first_i = cmd.index("-I") if "-I" in cmd else 1
    cmd = cmd[:first_i] + extra_inc + cmd[first_i:]
    print(f"\n=== 编译 {rel} ===")
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode == 0:
        print(f"  OK -> {obj}")
    else:
        fails += 1
        print(f"  FAIL (exit {r.returncode})")
        print(r.stderr[:4000])
print(f"\n===== 编译检查: {len(new_files)-fails}/{len(new_files)} 通过 =====")
sys.exit(1 if fails else 0)
