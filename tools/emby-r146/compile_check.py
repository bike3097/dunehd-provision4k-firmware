#!/usr/bin/env python3
"""用 Kodi 真实交叉编译 flags 编译检查「补丁改到的每一个 cpp」。

设计要点（R147 交接 §1.3 / §3.3 的要求）：

1. **文件集合来自补丁**：解析补丁里的 ``+++ b/<path>`` 行，自动得到受检源文件，
   以后任何补丁改到的 .cpp 都会被纳入，不用手工维护名单。
2. **模板按目录取**：从 build 树的 compile_commands.json 里，为每个文件挑
   *同目录*的真实条目当编译模板（而不是统一拿 CurlFile.cpp 的模板，
   因为 xbmc/settings、xbmc/application 的 flags 与 xbmc/filesystem 不同）。
   补丁新增的文件在 compile_commands.json 里没有条目时，回退到目录最接近的条目，
   并追加该文件所在目录的 -I。
3. **不污染 build 树**：只替换 ``-c`` 的源文件与 ``-o`` 的目标文件，产物写到 --outdir。

  --repo-root   仓库根（默认取本文件的上两级）
  --build-dir   含 compile_commands.json 的 Kodi 构建目录（默认自动发现）
  --kodi-src    已应用 patch 的 Kodi 源码根目录（默认取 build-dir 的上级）
  --source-dir  解析相对文件名的基准目录（默认取 kodi-src）
  --outdir      目标文件输出目录（默认 build/emby_r146_obj）
  --patch       受检补丁，可重复；默认 kodi-102-native-emby.patch
  --files       手工指定受检文件（覆盖补丁推导），可重复
"""

import argparse
import json
import os
import shlex
import subprocess
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

DEFAULT_PATCH = "projects/Amlogic-ce/packages/mediacenter/kodi/patches/kodi-102-native-emby.patch"

# 只有真正能被编译单元覆盖的扩展名才纳入编译检查。
SOURCE_SUFFIXES = (".cpp", ".c")

# 非 C++ 文件跳过的原因说明（按后缀/文件名归类）。
SKIP_REASONS: Sequence[Tuple[str, str]] = (
    (".h", "头文件，无独立编译单元；由引用它的 .cpp 传递覆盖"),
    (".xml", "Kodi 设置描述文件，运行时才解析，不参与编译"),
    (".po", "翻译资源文件，需 msgfmt 而非编译"),
    (".txt", "构建描述/清单文件，由 cmake 处理而非编译"),
)


def parse_args() -> argparse.Namespace:
    repo_root = Path(__file__).resolve().parents[2]
    p = argparse.ArgumentParser(description="编译检查补丁改到的每一个 cpp")
    p.add_argument("--repo-root", default=os.environ.get("KODI_REPO_ROOT", str(repo_root)))
    p.add_argument("--build-dir", default=os.environ.get("KODI_BUILD_DIR", ""))
    p.add_argument("--kodi-src", default=os.environ.get("KODI_SRC", ""))
    p.add_argument("--source-dir", default=os.environ.get("EMBY_SRC_DIR", ""))
    p.add_argument("--outdir", default=os.environ.get("EMBY_OBJ_DIR", ""))
    p.add_argument(
        "--patch",
        action="append",
        default=None,
        help="受检补丁文件（相对 --repo-root 或绝对路径），可重复；默认 " + DEFAULT_PATCH,
    )
    p.add_argument(
        "--files",
        action="append",
        default=None,
        help="手工指定受检文件（覆盖补丁推导），可重复",
    )
    return p.parse_args()


def find_build_dir(repo_root: Path) -> str:
    """自动发现 Kodi 构建目录：build*/build/kodi-*/.armv8a-* 及其变体。"""
    candidates: List[Path] = []
    for pattern in ("build*/build/kodi-*/.armv8a-*", "build*/build/kodi-*/.*"):
        candidates.extend(p for p in repo_root.glob(pattern) if p.is_dir())
    # 只认真的有 compile_commands.json 的目录；同名时取路径最短的（最贴近仓库根）。
    usable = [p for p in candidates if (p / "compile_commands.json").is_file()]
    if not usable:
        return ""
    return str(sorted(usable, key=lambda p: (len(p.parts), str(p)))[0])


def find_kodi_src(build_dir: Path) -> Path:
    """从构建目录回推 Kodi 源码根（含 xbmc/ 的那一层）。"""
    for candidate in (build_dir.parent, build_dir.parent.parent, build_dir):
        if (candidate / "xbmc").is_dir():
            return candidate
    return build_dir.parent


def parse_patch_paths(patch: Path) -> List[str]:
    """从补丁文本里取出 ``+++ b/<path>`` 的路径列表（保持出现顺序、去重）。"""
    paths: List[str] = []
    seen = set()
    for line in patch.read_text(encoding="utf-8", errors="replace").splitlines():
        if not line.startswith("+++ "):
            continue
        target = line[4:].split("\t", 1)[0].strip()
        if target in ("/dev/null", "") or not target.startswith("b/"):
            continue
        rel = target[2:]
        if rel and rel not in seen:
            seen.add(rel)
            paths.append(rel)
    return paths


def load_entries(cc_file: Path) -> List[Dict[str, Any]]:
    entries = json.loads(cc_file.read_text(encoding="utf-8"))
    result: List[Dict[str, Any]] = []
    for raw in entries:
        directory = Path(raw.get("directory", "."))
        source = raw.get("file", "")
        if not source:
            continue
        src_path = Path(source)
        if not src_path.is_absolute():
            src_path = directory / src_path
        command = raw.get("command")
        if not command and raw.get("arguments"):
            command = shlex.join([str(a) for a in raw["arguments"]])
        if not command:
            continue
        result.append(
            {
                "source": src_path.resolve(),
                "command": command,
                "directory": directory,
            }
        )
    return result


def _common_prefix_len(a: Sequence[str], b: Sequence[str]) -> int:
    """两个相对路径的最长公共前缀层数（用于挑「最近似目录」）。"""
    n = 0
    for x, y in zip(a, b):
        if x != y:
            break
        n += 1
    return n


def _rel_parts(path: Path, root: Path) -> Optional[Tuple[str, ...]]:
    """把 path 换算成相对 root 的路径分段；不在 root 之下则返回 None。"""
    try:
        return path.relative_to(root).parts
    except ValueError:
        return None


def pick_template(
    entries: Sequence[Dict[str, Any]],
    target: Path,
    kodi_src: Path,
    build_kodi_src: Path,
) -> Tuple[Optional[Dict[str, Any]], List[str], str]:
    """为 target 挑一个编译模板。

    匹配一律基于「相对源码根的路径」，而不是绝对路径：受检树与构建树不同一份时
    （例如另开一份打了补丁的树来验），绝对路径前缀没有可比性，会挑到别的模块的
    条目去，宏定义对不上，编译结果失真。

    返回 (模板条目, 需要追加的 -I 目录, 选择方式说明)。
    """
    target_rel = _rel_parts(target, kodi_src)
    if target_rel is None:
        return None, [], "受检文件不在 Kodi 源码根之下"

    # 1) 同文件（最准）：编译数据库里已有该文件的条目。
    for entry in entries:
        entry_rel = _rel_parts(entry["source"], build_kodi_src)
        if entry_rel is not None and entry_rel == target_rel:
            return entry, [], "compile_commands.json 同文件条目"

    # 2) 同目录（次准）：同目录的兄弟文件，flags 与该目录一致。
    target_dir_rel = target_rel[:-1]
    same_dir: List[Tuple[Path, Dict[str, Any]]] = []
    for entry in entries:
        entry_rel = _rel_parts(entry["source"], build_kodi_src)
        if entry_rel is not None and entry_rel[:-1] == target_dir_rel:
            same_dir.append((entry["source"], entry))
    if same_dir:
        same_dir.sort(key=lambda item: str(item[0]))
        return same_dir[0][1], [], "compile_commands.json 同目录条目"

    # 3) 回退：目录最接近的条目 + 追加本文件所在目录的 -I。
    best: Optional[Dict[str, Any]] = None
    best_score = -1
    for entry in entries:
        entry_rel = _rel_parts(entry["source"], build_kodi_src)
        if entry_rel is None:
            continue
        score = _common_prefix_len(entry_rel[:-1], target_dir_rel)
        if score > best_score:
            best_score = score
            best = entry
    if best is None:
        return None, [], "compile_commands.json 中无可用条目"
    # 回退模板的 -I 不一定覆盖本文件：补齐 Kodi 的两个 include 根
    # （xbmc/ 根对应 "settings/Settings.h" 写法，源码根对应 "filesystem/..." 写法）
    # 以及本文件所在目录（对应同目录头文件）。
    extra_inc = [str(target.parent)]
    for root in (kodi_src, kodi_src / "xbmc"):
        if root.is_dir():
            extra_inc.append(str(root))
    return best, extra_inc, "compile_commands.json 最近似目录条目 + 追加 -I"


def _find_flag(parts: Sequence[str], flag: str) -> Tuple[int, int]:
    """定位 ``flag``；返回 (flag 下标, 值下标)。值下标为 -1 表示 -cfoo 连写形式。"""
    for i, token in enumerate(parts):
        if token == flag:
            return i, i + 1
        if token.startswith(flag) and len(token) > len(flag):
            return i, -1
    return -1, -1


def remap_include_paths(
    parts: List[str],
    build_kodi_src: Path,
    kodi_src: Path,
) -> List[str]:
    """把模板里指向构建树源码根的 -I 前缀改写成实际受检的源码根。

    模板命令里的 include 路径是编译数据库生成时那棵源码树；受检树与它不是同一棵时
    （例如另开一份打了补丁的树来验），不改写就会把头文件解析到错误的树上。
    """
    if build_kodi_src == kodi_src:
        return parts
    old = str(build_kodi_src)
    new = str(kodi_src)

    def remap_path(value: str) -> str:
        if not value.startswith(old):
            return value
        suffix = value[len(old) :]
        # 构建产物目录（如 <src>/.armv8a-libreelec-linux-gnueabihf/build）放的是
        # cmake 生成的头文件（DllPaths_generated.h 等），受检树里没有这些文件。
        # 这类路径必须保留在构建树，否则改写后指向不存在的目录，依赖生成头的
        # 源文件（VideoPlayer.cpp 等）会误报 "No such file or directory"。
        # 判据：相对 build_kodi_src 的首段以 ".armv8a" 开头（CMake 交叉构建目录）。
        first_seg = suffix.lstrip("/").split("/", 1)[0]
        if first_seg.startswith(".armv8a"):
            return value
        return new + suffix

    out: List[str] = []
    i = 0
    while i < len(parts):
        token = parts[i]
        if token in ("-I", "-isystem") and i + 1 < len(parts):
            out.append(token)
            out.append(remap_path(parts[i + 1]))
            i += 2
            continue
        if token.startswith("-I") and len(token) > 2:
            out.append("-I" + remap_path(token[2:]))
        elif token.startswith("-isystem") and len(token) > len("-isystem"):
            out.append("-isystem" + remap_path(token[len("-isystem") :]))
        else:
            out.append(token)
        i += 1
    return out


def render_command(
    template_command: str,
    source: Path,
    obj: Path,
    extra_includes: Sequence[str],
    build_kodi_src: Optional[Path] = None,
    kodi_src: Optional[Path] = None,
) -> List[str]:
    """把模板命令改写成编译 source 的命令，产物写到 obj。

    ``-c`` / ``-o`` 的先后顺序不固定（CMake 常见 -o 在前 -c 在后），统一按下标查找，
    不做位置假设；两者都缺失时补齐。
    """
    parts = shlex.split(template_command)
    if build_kodi_src is not None and kodi_src is not None:
        parts = remap_include_paths(parts, build_kodi_src, kodi_src)
    c_idx, c_val = _find_flag(parts, "-c")
    o_idx, o_val = _find_flag(parts, "-o")
    mf_idx, mf_val = _find_flag(parts, "-MF")

    if c_idx >= 0:
        if c_val < 0:
            parts[c_idx] = "-c" + str(source)
        else:
            parts[c_val] = str(source)
    else:
        parts += ["-c", str(source)]

    if o_idx >= 0:
        if o_val < 0:
            parts[o_idx] = "-o" + str(obj)
        else:
            parts[o_val] = str(obj)
    else:
        parts += ["-o", str(obj)]

    # 依赖文件也重定向，避免写进 build 树。
    if mf_idx >= 0:
        if mf_val < 0:
            parts[mf_idx] = "-MF" + str(obj.with_suffix(".d"))
        else:
            parts[mf_val] = str(obj.with_suffix(".d"))

    if extra_includes:
        # 追加在末尾：模板自带的 -I 优先级更高，追加项只做兜底。
        parts += ["-I" + d for d in extra_includes]
    return parts


def resolve_source(spec: str, kodi_src: Path, source_dir: Path) -> Path:
    """把文件描述解析成绝对路径：绝对路径直接用；否则先试 kodi-src 再试 source-dir。"""
    p = Path(spec)
    if p.is_absolute():
        return p
    for root in (kodi_src, source_dir):
        candidate = root / p
        if candidate.exists():
            return candidate.resolve()
    return (kodi_src / p).resolve()


def classify(spec: str) -> Optional[str]:
    """返回跳过原因；None 表示是 .cpp/.c，需要编译。"""
    name = Path(spec).name
    for suffix, reason in SKIP_REASONS:
        if name.endswith(suffix):
            return reason
    if name in ("CMakeLists.txt", "Makefile"):
        return "构建描述文件，由 cmake 处理而非编译"
    if Path(spec).suffix.lower() not in SOURCE_SUFFIXES:
        return "非 C/C++ 源文件，不参与编译检查"
    return None


def main() -> int:
    args = parse_args()
    repo_root = Path(args.repo_root)
    build_dir = Path(args.build_dir) if args.build_dir else Path(find_build_dir(repo_root))
    if not build_dir or not build_dir.is_dir():
        print("找不到 Kodi 构建目录，请用 --build-dir 指定")
        return 2
    cc_file = build_dir / "compile_commands.json"
    if not cc_file.is_file():
        print(f"缺少 {cc_file}")
        return 2

    kodi_src = Path(args.kodi_src) if args.kodi_src else find_kodi_src(build_dir)
    source_dir = Path(args.source_dir) if args.source_dir else kodi_src
    if not kodi_src.is_dir():
        print(f"找不到 Kodi 源码目录: {kodi_src}")
        return 2

    outdir = Path(args.outdir or os.path.join("build", "emby_r146_obj"))
    if not outdir.is_absolute():
        outdir = repo_root / outdir
    outdir.mkdir(parents=True, exist_ok=True)

    # ---- 受检文件集合 ----
    specs: List[str] = []
    if args.files:
        specs = [s.strip() for spec in args.files for s in spec.split(",") if s.strip()]
        source_desc = "--files 手工指定"
    else:
        patch_args = args.patch if args.patch else [DEFAULT_PATCH]
        for patch_spec in patch_args:
            patch_path = Path(patch_spec)
            if not patch_path.is_absolute():
                patch_path = repo_root / patch_path
            if not patch_path.is_file():
                print(f"补丁文件不存在: {patch_path}")
                return 2
            specs.extend(parse_patch_paths(patch_path))
        source_desc = "补丁 " + ", ".join(patch_args)

    if not specs:
        print("没有解析出任何受检文件")
        return 2

    entries = load_entries(cc_file)

    # 编译数据库是针对构建树里那棵源码生成的；受检树与之不同时要改写 -I 前缀。
    build_kodi_src = find_kodi_src(build_dir)
    if build_kodi_src != kodi_src:
        print(f"受检树与构建树源码根不同，改写 include 前缀: {build_kodi_src} -> {kodi_src}")

    print(f"Kodi 源码目录 : {kodi_src}")
    print(f"编译模板来源 : {cc_file}（{len(entries)} 条）")
    print(f"受检文件来源 : {source_desc}（{len(specs)} 个）")
    print(f"目标文件目录 : {outdir}")

    compiled = 0
    failed = 0
    skipped: List[Tuple[str, str]] = []
    seen: set = set()

    for spec in specs:
        if spec in seen:
            continue
        seen.add(spec)

        reason = classify(spec)
        if reason is not None:
            skipped.append((spec, reason))
            print(f"\n=== 跳过 {spec} ===\n  原因: {reason}")
            continue

        source = resolve_source(spec, kodi_src, source_dir)
        if not source.is_file():
            skipped.append((spec, f"源码树里不存在: {source}"))
            print(f"\n=== 跳过 {spec} ===\n  原因: 源码树里不存在: {source}")
            continue

        template, extra_inc, how = pick_template(entries, source, kodi_src, build_kodi_src)
        if template is None:
            skipped.append((spec, "compile_commands.json 中没有可用模板"))
            print(f"\n=== 跳过 {spec} ===\n  原因: compile_commands.json 中没有可用模板")
            continue

        obj = outdir / (spec.replace("/", "_") + ".o")
        cmd = render_command(
            template["command"],
            source,
            obj,
            extra_inc,
            build_kodi_src=build_kodi_src,
            kodi_src=kodi_src,
        )
        cwd = template["directory"] if template["directory"].is_dir() else kodi_src

        print(f"\n=== 编译 {spec} ===")
        print(f"  模板: {template['source']}（{how}）")
        result = subprocess.run(cmd, capture_output=True, text=True, check=False, cwd=str(cwd))
        if result.returncode == 0:
            compiled += 1
            print(f"  OK -> {obj}")
        else:
            failed += 1
            print(f"  FAIL (exit {result.returncode})")
            print(result.stderr[:6000])

    total = compiled + failed
    print(f"\n===== 编译检查: {compiled}/{total} 通过 =====")
    non_source_skipped = [(spec, reason) for spec, reason in skipped if classify(spec) is not None]
    blocking_skipped = [(spec, reason) for spec, reason in skipped if classify(spec) is None]
    if non_source_skipped:
        print(f"----- 跳过非 C/C++ 受检文件 {len(non_source_skipped)} 个 -----")
        for spec, reason in non_source_skipped:
            print(f"  {spec}: {reason}")
    if blocking_skipped:
        print(f"----- 失败：受检 C/C++ 文件未编译 {len(blocking_skipped)} 个 -----")
        for spec, reason in blocking_skipped:
            print(f"  {spec}: {reason}")
    if failed:
        print(f"----- 编译失败 {failed} 个 -----")
    if compiled == 0:
        print("FAIL: 没有任何受检 C/C++ 文件编译成功（拒绝 0/0 假通过）")
    return 1 if (failed or blocking_skipped or compiled == 0) else 0


if __name__ == "__main__":
    sys.exit(main())
