#!/usr/bin/env python3
"""从 fastvfs 补丁中提取内置层新文件，生成 builtin harness 的临时源码树。

用法: gen_builtin_test_tree.py <fastvfs.patch> <out_dir>
只处理补丁中的 new file（--- /dev/null）段；其余 hunk 忽略。
"""

import os
import subprocess
import sys

NEW_FILES = (
    "xbmc/filesystem/FastCurlFile.cpp",
    "xbmc/filesystem/FastCurlFile.h",
    "xbmc/filesystem/StreamFast/CurlBuffer.cpp",
    "xbmc/filesystem/StreamFast/CurlBuffer.h",
    "xbmc/filesystem/StreamFast/FastVFSCompat.cpp",
    "xbmc/filesystem/StreamFast/FastVFSCompat.h",
    "xbmc/filesystem/StreamFast/tinyxml2.cpp",
    "xbmc/filesystem/StreamFast/tinyxml2.h",
)


def extract_patch_new_files(patch_path: str, out_dir: str) -> None:
    """解析 unified diff，写出 new file 内容；缺文件时抛 RuntimeError。"""
    with open(patch_path, encoding="utf-8") as fh:
        lines = fh.readlines()

    found: set[str] = set()
    i = 0
    while i < len(lines):
        line = lines[i]
        if not line.startswith("diff --git "):
            i += 1
            continue
        parts = line.split()
        if len(parts) < 4:
            i += 1
            continue
        path = parts[3][2:] if parts[3].startswith("b/") else parts[3]
        # 找到这个文件的 hunk 起点
        i += 1
        is_new = False
        hunk_idx = -1
        while i < len(lines) and not lines[i].startswith("diff --git "):
            if lines[i].startswith("new file mode"):
                is_new = True
            if lines[i].startswith("@@ "):
                hunk_idx = i
                break
            i += 1
        if not is_new or hunk_idx < 0:
            continue
        body: list[str] = []
        i = hunk_idx + 1
        while i < len(lines) and not lines[i].startswith("diff --git "):
            cur = lines[i]
            if cur.startswith("+"):
                body.append(cur[1:])
            elif cur.startswith("\\"):
                pass
            elif cur.startswith("-"):
                raise RuntimeError(f"new file {path} has unexpected '-' line")
            elif cur.startswith(" "):
                body.append(cur[1:])
            i += 1
        dst = os.path.join(out_dir, path)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        with open(dst, "w", encoding="utf-8", newline="") as out:
            out.writelines(body)
        found.add(path)

    missing = [p for p in NEW_FILES if p not in found]
    if missing:
        raise RuntimeError("patch missing expected new files: " + ", ".join(missing))


def overlay_existing_files(patch_path: str, out_dir: str) -> None:
    """把后续补丁中落到已提取文件（如 CurlBuffer.*）的 hunk 应用到临时源码树。"""
    with open(patch_path, encoding="utf-8") as fh:
        text = fh.read()
    chunks = text.split("diff --git ")
    for chunk in chunks[1:]:
        header = chunk.split("\n", 1)[0].split()
        if len(header) < 2:
            continue
        rel = header[1][2:] if header[1].startswith("b/") else header[1]
        if not os.path.exists(os.path.join(out_dir, rel)):
            continue
        payload = ("diff --git " + chunk).encode("utf-8")
        proc = subprocess.run(
            ["patch", "-p1", "--batch", "--fuzz=0", "-d", out_dir],
            input=payload,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            check=False,
        )
        if proc.returncode != 0:
            raise RuntimeError(
                f"overlay patch failed for {rel}: {proc.stdout.decode('utf-8', errors='replace')}"
            )


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    try:
        extract_patch_new_files(sys.argv[1], sys.argv[2])
        for extra_patch in sys.argv[3:]:
            overlay_existing_files(extra_patch, sys.argv[2])
    except (OSError, RuntimeError) as exc:
        print(f"extract failed: {exc}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
