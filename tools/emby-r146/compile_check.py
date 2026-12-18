#!/usr/bin/env python3
"""用 Kodi 真实交叉编译 flags 单独编译 R146 新增的 Emby cpp，做语法/类型检查。

沿用 tools/fastvfs-p2/compile_check.py 的参数来源策略：从 build 树的
compile_commands.json 取 CurlFile.cpp 的编译命令作为模板，替换源文件与
include 路径，不污染 build 树。

  --build-dir   含 compile_commands.json 的 Kodi 构建目录
  --kodi-src    已应用 patch 的 Kodi 源码目录（需含 xbmc/filesystem/Emby）
  --source-dir  待检查的 xbmc/filesystem 源码目录（默认取 kodi-src）
  --outdir      目标文件目录
"""

import argparse
import json
import os
import shlex
import subprocess
import sys
from pathlib import Path


def parse_args():
    repo_root = Path(__file__).resolve().parents[2]
    p = argparse.ArgumentParser(description="编译检查 R146 内置 Emby 源码")
    p.add_argument("--repo-root", default=os.environ.get("KODI_REPO_ROOT", str(repo_root)))
    p.add_argument("--build-dir", default=os.environ.get("KODI_BUILD_DIR", ""))
    p.add_argument("--kodi-src", default=os.environ.get("KODI_SRC", ""))
    p.add_argument("--source-dir", default=os.environ.get("EMBY_SRC_DIR", ""))
    p.add_argument("--outdir", default=os.environ.get("EMBY_OBJ_DIR", ""))
    return p.parse_args()


def find_build_dir(repo_root):
    matches = sorted(repo_root.glob("build.*/build/kodi-*/.armv8a-*"))
    return str(matches[0]) if matches else ""


def main():
    args = parse_args()
    repo_root = Path(args.repo_root)
    build_dir = Path(args.build_dir or find_build_dir(repo_root))
    if not build_dir:
        print("找不到 Kodi 构建目录，请用 --build-dir 指定")
        return 2
    cc_file = build_dir / "compile_commands.json"
    if not cc_file.is_file():
        print(f"缺少 {cc_file}")
        return 2

    kodi_src = Path(args.kodi_src) if args.kodi_src else build_dir.parent.parent
    source_dir = Path(args.source_dir) if args.source_dir else kodi_src / "xbmc" / "filesystem"
    if not (source_dir / "Emby" / "EmbyClient.cpp").is_file():
        print(f"找不到内置 Emby 源码: {source_dir}/Emby/EmbyClient.cpp")
        return 2

    outdir = Path(args.outdir or os.path.join("build", "emby_r146_obj"))
    if not outdir.is_absolute():
        outdir = repo_root / outdir
    outdir.mkdir(parents=True, exist_ok=True)

    entries = json.loads(cc_file.read_text(encoding="utf-8"))
    template = next(
        (e["command"] for e in entries if e["file"].endswith("filesystem/CurlFile.cpp")), None
    )
    if not template:
        print("compile_commands.json 中找不到 CurlFile.cpp 的编译命令")
        return 2

    parts = shlex.split(template)
    src_idx = parts.index("-c") + 1
    out_idx = parts.index("-o") + 1
    new_files = [
        "Emby/EmbyClient.cpp",
        "Emby/EmbyLibrary.cpp",
        "Emby/EmbyFile.cpp",
        "Emby/EmbyService.cpp",
    ]
    extra_inc = ["-I" + str(source_dir), "-I" + str(source_dir / "Emby")]
    fails = 0
    for rel in new_files:
        src = source_dir / rel
        obj = outdir / (rel.replace("/", "_") + ".o")
        cmd = parts[:]
        cmd[src_idx] = str(src)
        cmd[out_idx] = str(obj)
        first_i = cmd.index("-I") if "-I" in cmd else 1
        cmd = cmd[:first_i] + extra_inc + cmd[first_i:]
        print(f"\n=== 编译 {rel} ===")
        result = subprocess.run(cmd, capture_output=True, text=True, check=False)
        if result.returncode == 0:
            print(f"  OK -> {obj}")
        else:
            fails += 1
            print(f"  FAIL (exit {result.returncode})")
            print(result.stderr[:6000])
    print(f"\n===== Emby 编译检查: {len(new_files) - fails}/{len(new_files)} 通过 =====")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
