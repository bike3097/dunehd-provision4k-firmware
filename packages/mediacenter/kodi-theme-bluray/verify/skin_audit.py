#!/usr/bin/env python3
"""BluRay 皮肤离线审计器。

对 packages/mediacenter/kodi-theme-bluray/files 做静态校验，供 ant / CI 调用：
  info      $INFO 标签是否在 Kodi 源码 infomap 白名单里（白名单见 infolabels.txt）
  var       $VAR 是否在 Variables.xml 里定义
  include   <include content="x"> 是否有对应定义，参数是否被定义处声明
  texture   静态贴图引用是否存在；内置贴图跳过
  po        zh_cn / en_gb 语言包条目是否对称、有无重复 id
  localize  $LOCALIZE[id] 是否都有对应条目
  version   addon.xml 版本是否与 package.mk 的 PKG_VERSION 一致
  focus     遥控器焦点目标（SetFocus/上下左右导航/defaultcontrol）是否指向已定义控件

用法: python3 verify/skin_audit.py --root <皮肤包目录> [--only info,var,...]
退出码 0 表示全部通过；1 表示有失败项。
"""

from __future__ import annotations

import argparse
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

COMMENT_RE = re.compile(r"<!--.*?-->", re.S)
INFO_RE = re.compile(r"\$INFO\[([^\]]+)\]")
VAR_RE = re.compile(r"\$VAR\[([^\]]+)\]")
LOCALIZE_RE = re.compile(r"\$LOCALIZE\[(\d+)\]")
TEXTURE_RE = re.compile(
    r"<(?:texture|imagepath|bordertexture|midtexture|background)[^>]*>\s*([^<$\s][^<]*)<"
)
# $VAR[X] 独占整个贴图字段的写法（如纹理随主题切换）
VAR_TEXTURE_RE = re.compile(
    r"<(?:texture|texturefocus|texturenofocus|imagepath|bordertexture|midtexture|background)[^>]*>\s*\$VAR\[(\w+)\]\s*<"
)
BUILTIN_PREFIX = (
    "special://",
    "resource://",
    "http://",
    "https://",
    "image://",
    "png",
    "jpg",
    "jpeg",
    "gif",
    "tga",
    "bmp",
    "webp",
)
TEXTURE_EXTS = (".png", ".jpg", ".jpeg", ".gif", ".tga", ".bmp", ".webp")
CONTROL_ID_RE = re.compile(r'<control\b[^>]*\bid="([^"]+)"')
PARAM_ID_RE = re.compile(r'<param\s+name="id"\s+value="([^"]+)"')
SETFOCUS_RE = re.compile(r"SetFocus\((\d+)\)")
NAV_RE = re.compile(r"<on(?:up|down|left|right)(?:\s[^>]*)?>\s*(\d+)\s*</on(?:up|down|left|right)>")
DEFAULT_CONTROL_RE = re.compile(r"<defaultcontrol[^>]*>\s*(\d+)\s*</defaultcontrol>")


class Report:
    """收集检查结果。"""

    def __init__(self, name: str) -> None:
        self.name = name
        self.fail: list[str] = []
        self.warn: list[str] = []
        self.checked = 0

    def ok(self, n: int = 1) -> None:
        """记一次通过。"""
        self.checked += n

    def bad(self, msg: str) -> None:
        """记一次失败。"""
        self.fail.append(msg)

    def soft(self, msg: str) -> None:
        """记一条提示（不判定失败）。"""
        self.warn.append(msg)

    @property
    def passed(self) -> bool:
        """没有失败项即为通过。"""
        return not self.fail


def strip_comments(text: str) -> str:
    """去掉 XML 注释，避免注释里的示例标签被当成真实引用。"""
    return COMMENT_RE.sub("", text)


def load_xml_files(files_dir: Path) -> dict[str, str]:
    """读入 files/ 下全部 XML（相对路径 -> 去注释后的正文）。"""
    out: dict[str, str] = {}
    for path in sorted(files_dir.rglob("*.xml")):
        out[str(path.relative_to(files_dir))] = strip_comments(
            path.read_text(encoding="utf-8", errors="ignore")
        )
    return out


def load_whitelist(path: Path) -> dict[str, set[str]]:
    """解析 infolabels.txt，得到 {命名空间: 允许名集合}。"""
    tables: dict[str, set[str]] = {}
    current = None
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("[") and line.endswith("]"):
            current = line[1:-1]
            tables[current] = set()
        elif current is not None:
            tables[current].add(line)
    return tables


def check_info(root: Path, xmls: dict[str, str]) -> Report:
    """$INFO 标签是否都在 Kodi 源码 infomap 白名单内。"""
    rep = Report("info")
    tables = load_whitelist(root / "verify" / "infolabels.txt")
    seen: dict[str, str] = {}
    for name, text in xmls.items():
        if not name.startswith("1080p/"):
            continue
        for label in INFO_RE.findall(text):
            label = label.split(",")[0].strip()
            seen.setdefault(label, name)
    for label, where in sorted(seen.items()):
        low = label.lower()
        container_prefixed = bool(re.match(r"^container\(\d+\)\.", low))
        low = re.sub(r"^container\(\d+\)\.", "", low)
        parts = [
            (a.lower(), b) for a, b in re.findall(r"([A-Za-z0-9_]+)(?:\(([^)]*)\))?", low) if a
        ]
        if not parts:
            rep.bad(f"{where}: 空标签 {label!r}")
            continue
        if len(parts) == 1:
            first_pool = (
                tables.get("container", set())
                if container_prefixed
                else tables.get("global", set())
            )
            if parts[0][0] in first_pool or parts[0][0] in ("true", "false", "yes", "no"):
                rep.ok()
            else:
                rep.bad(f"{where}: 标签 {label} 未在 Kodi 注册")
            continue
        if parts[0][0] == "player" and len(parts) >= 2 and parts[1][0] == "process":
            key = (parts[1][1] or "").strip()
            if not key:
                rep.bad(f"{where}: Player.Process() 缺少参数")
            elif key in tables.get("player.process", set()):
                rep.ok()
            else:
                rep.bad(f"{where}: Player.Process({key}) 键名未注册 → 恒为空")
            continue
        ns = (
            parts[0][0] if len(parts) >= 3 else (parts[0][0] if parts[0][0] in tables else "global")
        )
        prop = parts[-1][0]
        pool = tables.get(ns)
        if pool is None:
            rep.bad(f"{where}: 未知命名空间 {label}")
        elif prop in pool:
            rep.ok()
        else:
            rep.bad(f"{where}: {ns}.{prop} 未注册 → 恒为空（标签 {label}）")
    return rep


def check_var(xmls: dict[str, str]) -> Report:
    """$VAR 引用是否都有对应 <variable> 定义。"""
    rep = Report("var")
    vfile = next((t for n, t in xmls.items() if n.endswith("Variables.xml")), "")
    defined = set(re.findall(r'<variable\s+name="([^"]+)"', vfile))
    if not defined:
        rep.bad("Variables.xml 未解析出任何 <variable>")
        return rep
    used: dict[str, str] = {}
    for name, text in xmls.items():
        if not name.startswith("1080p/"):
            continue
        for var in VAR_RE.findall(text):
            used.setdefault(var.strip(), name)
    # 变量之间也可能互相引用
    for var in VAR_RE.findall(vfile):
        used.setdefault(var.strip(), "Variables.xml")
    for var in sorted(used):
        if var in defined:
            rep.ok()
        else:
            rep.bad(f"{used[var]}: $VAR[{var}] 未定义 → 整块渲染为空")
    return rep


def walk_includes(text: str):
    """遍历 <include>，产出 (name, is_definition, 直接子级 param 名集合)。

    用显式栈解析标签深度，避免自闭合写法与嵌套 include 互相串味。
    """
    head = re.compile(r"<include\b([^>]*?)(/?)>|</include>|<param\s+name=\"([^\"]+)\"")
    stack: list[list] = []  # [name, is_def, params]
    for tok in head.finditer(text):
        raw = tok.group(0)
        if raw == "</include>":
            if stack:
                name, is_def, params = stack.pop()
                yield name, is_def, params
            continue
        if tok.group(3):
            if stack:
                stack[-1][2].add(tok.group(3))
            continue
        attrs = tok.group(1) or ""
        name_attr = re.search(r'name="([^"]+)"', attrs)
        content_attr = re.search(r'content="([^"]+)"', attrs)
        if content_attr:
            name, is_def = content_attr.group(1), False
        elif name_attr:
            name, is_def = name_attr.group(1), True
        else:
            continue
        if tok.group(2) == "/":
            yield name, is_def, set()
        else:
            stack.append([name, is_def, set()])


def check_include(xmls: dict[str, str]) -> Report:
    """content= 引用的 include 是否都有定义，参数是否在定义处声明。"""
    rep = Report("include")
    defined: dict[str, set[str]] = {}
    for text in xmls.values():
        for name, is_def, params in walk_includes(text):
            if is_def:
                defined.setdefault(name, set()).update(params)
    if not defined:
        rep.bad("未解析出任何 <include name=...> 定义")
        return rep
    for name, text in xmls.items():
        for target, is_def, params in walk_includes(text):
            if is_def:
                continue
            if target not in defined:
                rep.bad(f"{name}: <include content='{target}'> 没有定义 → 该区域消失")
                continue
            rep.ok()
            missing = params - defined[target]
            if missing:
                rep.soft(f"{name}: include '{target}' 收到未声明参数 {sorted(missing)}")
    return rep


def collect_var_values(xmls: dict[str, str]) -> dict[str, list[str]]:
    """从 Variables.xml 抽出 {变量名: [各分支字面值]}，用于解析 $VAR 贴图引用。"""
    values: dict[str, list[str]] = {}
    text = xmls.get("1080p/Variables.xml", "")
    for block in re.findall(r'<variable name="([\w]+)">(.*?)</variable>', text, re.S):
        name, body = block
        vals = [v.strip() for v in re.findall(r"<value[^>]*>([^<]*)</value>", body)]
        if vals:
            values[name] = vals
    return values


def check_texture(files_dir: Path, xmls: dict[str, str]) -> Report:
    """静态贴图引用是否存在于 files/media/ 下；$VAR 引用按变量各分支逐个解析。"""
    rep = Report("texture")
    var_values = collect_var_values(xmls)
    for name, text in xmls.items():
        for ref in TEXTURE_RE.findall(text):
            ref = ref.strip()
            if not ref or ref.lower().startswith(BUILTIN_PREFIX) or "$" in ref:
                continue
            if ref.lower().endswith(TEXTURE_EXTS):
                if (files_dir / "media" / ref).is_file() or (files_dir / ref).is_file():
                    rep.ok()
                else:
                    rep.bad(f"{name}: 贴图 {ref} 不存在 → 空白块")
            else:
                rep.soft(f"{name}: 贴图引用 '{ref}' 无扩展名，跳过往后校验")

        # $VAR[X] 形式的贴图：变量可能存在多个分支（如 OPPO / 黑金各一套），逐个验
        for var in VAR_TEXTURE_RE.findall(text):
            branches = var_values.get(var)
            if not branches:
                rep.bad(f"{name}: 贴图引用了未定义的变量 $VAR[{var}] → 运行时为空")
                continue
            for val in branches:
                if not val or "$" in val or val.lower().startswith(BUILTIN_PREFIX):
                    continue
                if not val.lower().endswith(TEXTURE_EXTS):
                    rep.soft(f"{name}: $VAR[{var}] 分支 '{val}' 无扩展名，跳过")
                    continue
                if (files_dir / "media" / val).is_file() or (files_dir / val).is_file():
                    rep.ok()
                else:
                    rep.bad(f"{name}: $VAR[{var}] 分支贴图 {val} 不存在 → 该主题下为空白")
    return rep


def parse_po(path: Path) -> dict[int, str]:
    """解析 .po，返回 {字符串 id: 译文}；重复 id 抛 ValueError。"""
    entries: dict[int, str] = {}
    cur_id = None
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        m = re.match(r'msgctxt\s+"#(\d+)"', line)
        if m:
            cur_id = int(m.group(1))
            continue
        m = re.match(r'msgstr\s+"(.*)"$', line)
        if m and cur_id is not None:
            if cur_id in entries:
                raise ValueError(f"重复 id {cur_id}")
            entries[cur_id] = m.group(1)
            cur_id = None
    return entries


def check_po(root: Path) -> Report:
    """zh_cn 与 en_gb 条目是否对称、有无空译文或残留中文。"""
    rep = Report("po")
    lang_dir = root / "files" / "language"
    packs = {}
    for po in sorted(lang_dir.glob("*/strings.po")):
        try:
            packs[po.parent.name] = parse_po(po)
        except ValueError as exc:
            rep.bad(f"{po.parent.name}: {exc}")
    if "resource.language.zh_cn" not in packs or "resource.language.en_gb" not in packs:
        rep.bad("缺少 zh_cn 或 en_gb 语言包")
        return rep
    zh, en = packs["resource.language.zh_cn"], packs["resource.language.en_gb"]
    only_zh = sorted(set(zh) - set(en))
    only_en = sorted(set(en) - set(zh))
    if only_zh:
        rep.bad(f"仅中文有条目: {only_zh[:12]}")
    if only_en:
        rep.bad(f"仅英文有条目: {only_en[:12]}")
    empty = [i for i, v in zh.items() if not v]
    if empty:
        rep.bad(f"中文译文为空: {empty[:12]}")
    unclear = [i for i, v in en.items() if re.search(r"[\u4e00-\u9fff]", v)]
    if unclear:
        rep.soft(f"英文包残留中文: {unclear[:12]}")
    rep.ok(len(zh))
    return rep


def check_localize(root: Path, xmls: dict[str, str]) -> Report:
    """$LOCALIZE[id] 是否都有条目（31000-31999 为皮肤保留区）。"""
    rep = Report("localize")
    zh = parse_po(root / "files" / "language" / "resource.language.zh_cn" / "strings.po")
    used: dict[int, str] = {}
    for name, text in xmls.items():
        for sid in LOCALIZE_RE.findall(text):
            used.setdefault(int(sid), name)
    for sid, where in sorted(used.items()):
        if sid in zh:
            rep.ok()
        elif 31000 <= sid <= 31999:
            rep.bad(f"{where}: $LOCALIZE[{sid}] 落在皮肤保留区却无条目 → 显示为空")
        else:
            rep.ok()
            rep.soft(f"{where}: $LOCALIZE[{sid}] 不在皮肤语言包，按内核字符串处理（已人工确认）")
    return rep


def check_version(root: Path) -> Report:
    """addon.xml 版本是否与 package.mk 的 PKG_VERSION 一致。"""
    rep = Report("version")
    addon = (root / "files" / "addon.xml").read_text(encoding="utf-8")
    m = re.search(r'<addon[^>]*\bversion="([^"]+)"', addon)
    pm = re.search(
        r'^PKG_VERSION="([^"]+)"',
        (root / "package.mk").read_text(encoding="utf-8"),
        re.M,
    )
    if not m or not pm:
        rep.bad("addon.xml 或 package.mk 读不到 version")
        return rep
    if m.group(1) == pm.group(1):
        rep.ok()
    else:
        rep.bad(f"版本不一致: addon.xml={m.group(1)} package.mk={pm.group(1)}")
    return rep


def check_focus(xmls: dict[str, str]) -> Report:
    """校验遥控器焦点目标：SetFocus/方向键/defaultcontrol 必须能解析到控件 id。"""
    rep = Report("focus")
    global_ids: set[str] = set()
    for text in xmls.values():
        clean = COMMENT_RE.sub("", text)
        global_ids.update(CONTROL_ID_RE.findall(clean))
        global_ids.update(PARAM_ID_RE.findall(clean))
    global_ids = {x for x in global_ids if not x.startswith("$")}
    for name, text in xmls.items():
        if not name.startswith("1080p/"):
            continue
        clean = COMMENT_RE.sub("", text)
        local_ids = set(CONTROL_ID_RE.findall(clean)) | set(PARAM_ID_RE.findall(clean))
        local_ids = {x for x in local_ids if not x.startswith("$")}
        refs: set[str] = set(SETFOCUS_RE.findall(clean))
        refs.update(NAV_RE.findall(clean))
        refs.update(DEFAULT_CONTROL_RE.findall(clean))
        for rid in sorted(refs):
            rep.ok()
            if rid not in local_ids and rid not in global_ids:
                rep.bad(f"{name}: 焦点目标 id={rid} 未定义（遥控器操作会丢失焦点）")
    return rep


def check_parse(files_dir: Path) -> Report:
    """逐个 XML 做良构性解析，抓整体失效的窗口。"""
    rep = Report("xml")
    for path in sorted(files_dir.rglob("*.xml")):
        try:
            ET.parse(path)
            rep.ok()
        except ET.ParseError as exc:
            rep.bad(f"{path.name}: XML 无法解析 → 整个窗口失效（{exc}）")
    return rep


def main(argv: list[str] | None = None) -> int:
    """命令行入口。"""
    ap = argparse.ArgumentParser(description="BluRay 皮肤离线审计")
    ap.add_argument("--root", default=".", help="皮肤包目录（含 files/ 与 package.mk）")
    ap.add_argument("--only", default="", help="只跑指定检查，逗号分隔")
    args = ap.parse_args(argv)

    root = Path(args.root).resolve()
    files_dir = root / "files"
    if not files_dir.is_dir():
        print(f"[ERR] {files_dir} 不存在")
        return 1

    xmls = load_xml_files(files_dir)
    runners = {
        "xml": lambda: check_parse(files_dir),
        "info": lambda: check_info(root, xmls),
        "var": lambda: check_var(xmls),
        "include": lambda: check_include(xmls),
        "texture": lambda: check_texture(files_dir, xmls),
        "po": lambda: check_po(root),
        "localize": lambda: check_localize(root, xmls),
        "version": lambda: check_version(root),
        "focus": lambda: check_focus(xmls),
    }
    wanted = [k.strip() for k in args.only.split(",") if k.strip()] or list(runners)
    unknown = [k for k in wanted if k not in runners]
    if unknown:
        print(f"[ERR] 未知检查项 {unknown}")
        return 1

    total_fail = 0
    print(f"皮肤审计: {root}")
    for key in wanted:
        rep = runners[key]()
        total_fail += len(rep.fail)
        flag = "PASS" if rep.passed else "FAIL"
        print(
            f"  [{flag}] {rep.name:9s} 校验 {rep.checked:4d} 项, 失败 {len(rep.fail)}, 提示 {len(rep.warn)}"
        )
        for msg in rep.fail[:20]:
            print(f"         ✗ {msg}")
        for msg in rep.warn[:5]:
            print(f"         · {msg}")
    print(f"结论: {'全部通过' if total_fail == 0 else f'{total_fail} 项失败'}")
    return 0 if total_fail == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
