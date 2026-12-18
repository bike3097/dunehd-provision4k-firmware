#!/usr/bin/env python3
"""用 Kodi 真实交叉编译 flags 单独编译新增的 cpp，做语法/类型检查。

不污染 build 树；默认自动寻找仓库下 build.*/build/kodi-*/.armv8a-* 目录。
可用参数或环境变量指定：
  --build-dir  含 compile_commands.json 的 Kodi 构建目录（或 KODI_BUILD_DIR）
  --kodi-src   Kodi 源码目录（或 KODI_SRC）
  --source-dir 待检查的 xbmc/filesystem 源码目录（默认 xbmc/filesystem）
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
    parser = argparse.ArgumentParser(description="编译检查 FastVFS 内置源码")
    parser.add_argument(
        "--repo-root",
        default=os.environ.get("KODI_REPO_ROOT", str(repo_root)),
        help="固件仓库根目录（默认自动定位）",
    )
    parser.add_argument("--build-dir", default=os.environ.get("KODI_BUILD_DIR", ""))
    parser.add_argument("--kodi-src", default=os.environ.get("KODI_SRC", ""))
    parser.add_argument("--source-dir", default=os.environ.get("FASTVFS_SRC_DIR", ""))
    parser.add_argument(
        "--outdir",
        default=os.environ.get("FASTVFS_OBJ_DIR", ""),
        help="目标文件目录（默认仓库相对路径 build/fastvfs_p2_obj）",
    )
    return parser.parse_args()


def find_build_dir(repo_root):
    matches = sorted(repo_root.glob("build.*/build/kodi-*/.armv8a-*"))
    return str(matches[0]) if matches else ""


def main():
    args = parse_args()
    repo_root = Path(args.repo_root)
    build_dir = Path(args.build_dir or find_build_dir(repo_root))
    if not build_dir:
        print(
            "找不到 Kodi 构建目录，请用 --build-dir 或 KODI_BUILD_DIR 指定（需含 compile_commands.json）"
        )
        return 2
    cc_file = build_dir / "compile_commands.json"
    if not cc_file.is_file():
        print(f"缺少 {cc_file}")
        return 2

    kodi_src = (
        Path(args.kodi_src)
        if args.kodi_src
        else Path(
            str(build_dir).split("/build/kodi-")[0]
            + "/build/"
            + str(build_dir).split("/build/kodi-")[1].split("/")[0]
        )
    )
    source_dir = Path(args.source_dir) if args.source_dir else kodi_src / "xbmc" / "filesystem"
    if not (source_dir / "FastCurlFile.cpp").is_file():
        print(f"找不到内置 FastVFS 源码: {source_dir}/FastCurlFile.cpp")
        return 2

    outdir = Path(args.outdir or os.path.join("build", "fastvfs_p2_obj"))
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
        "StreamFast/FastVFSCompat.cpp",
        "StreamFast/CurlBuffer.cpp",
        "StreamFast/tinyxml2.cpp",
        "FastCurlFile.cpp",
    ]
    extra_inc = ["-I" + str(source_dir), "-I" + str(source_dir / "StreamFast")]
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
            print(result.stderr[:4000])
    print(f"\n===== 编译检查: {len(new_files) - fails}/{len(new_files)} 通过 =====")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
