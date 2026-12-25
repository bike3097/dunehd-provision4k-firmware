#!/usr/bin/env python3
"""R181 皮肤「0 重复 / 0 死代码 / 0 死文件」质量门禁。

在 kdk（语法/属性）和 skin_audit.py（语义）之外的补充检查：
  - include 定义/调用闭环：未定义、未使用、未声明参数、死默认参数、未知传参
  - variable 定义/引用闭环：重复、未使用、未定义
  - 展开后的控件 id 重复（跳过 itemlayout/focusedlayout 等合法局部作用域）
  - 静态贴图：缺失、未引用（死文件）
  - 公用类收口数量：HomeNavButton / OsdMenuRow / OsdQualityRow / PosterSortRow /
    GlassDivider，以及可转换的内联动作按钮必须为 0
  - 字体：kdk-ignore 必须为 0，兼容字体名必须由真实控件引用
  - 字符串：strings.po 条目必须被 $LOCALIZE[] 或 fontset idloc 引用（清理死字符串）
  - 版本：package.mk / addon.xml 一致，news 不超 1500 字符

用法: python3 scripts/verify-skin-clean.py [--root packages/mediacenter/kodi-theme-bluray]
退出码 0 = 全部通过；1 = 有失败项。
"""

from __future__ import annotations

import argparse
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import skin_xml_expand as xe  # noqa: E402

COMMENT_RE = re.compile(r"<!--.*?-->", re.S)
MEDIA_RE = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_.-]*\.(?:png|jpg|jpeg|gif|tga|bmp|webp)", re.I)
PROFILE_ASSETS = {"bluray_custom.jpg", "bluray_menu_bg.jpg"}
# Kodi 会按 CFileItem art("icon") 的 Default*.png 名称动态加载皮肤默认图标；
# 这些文件不在 XML 里静态出现，但属于运行时资产（R231 补齐，消除 missing texture）。
KODI_DEFAULT_ICONS = {
    "DefaultFolder.png",
    "DefaultFolderBack.png",
    "DefaultHardDisk.png",
    "DefaultFile.png",
    "DefaultAddSource.png",
    "DefaultAddonVideo.png",
    "DefaultAddonInfoProvider.png",
    "DefaultAddonLookAndFeel.png",
    "DefaultAddonPVRClient.png",
    "DefaultAddonInputstream.png",
    "DefaultAddonRepository.png",
    "DefaultAddonService.png",
    "DefaultAddonAudioDecoder.png",
    "DefaultAddonProgram.png",
    "DefaultMovies.png",
    "DefaultVideoPlaylists.png",
    "DefaultTVShows.png",
    "DefaultNetwork.png",
    "DefaultVideo.png",
    "DefaultIconInfo.png",
    "DefaultGenre.png",
    "DefaultMovieTitle.png",
    "DefaultYear.png",
    "DefaultActor.png",
    "DefaultDirector.png",
    "DefaultStudios.png",
    "DefaultCountry.png",
    "DefaultTags.png",
    "DefaultVideoVersions.png",
    "DefaultPartyMode.png",
    "DefaultPlaylist.png",
    "DefaultMusicVideos.png",
    "DefaultSets.png",
    "DefaultDVDRom.png",
    "DefaultDVDFull.png",
    "DefaultBluray.png",
    "DefaultRemovableDisk.png",
    "DefaultRecentlyAddedMovies.png",
    "DefaultRecentlyAddedEpisodes.png",
    "DefaultInProgressShows.png",
    "DefaultCDDA.png",
}
LAYOUT_TAGS = {
    "itemlayout",
    "focusedlayout",
    "channellayout",
    "rulerlayout",
    "focusedchannellayout",
}
COMPAT_FONTS = ("font23_narrow", "font12_title", "font12", "font13_title", "font32", "font24_title")
SHARED_USAGE = {
    "1080p/Home.xml": {"HomeNavButton": 63},
    "1080p/VideoOSD.xml": {"OsdMenuRow": 15, "OsdQualityRow": 3, "OsdGlassTitle": 2},
    "1080p/MyVideoNav.xml": {"PosterSortRow": 8, "GlassDivider": 8},
}
# 外部插件窗口也会按宿主皮肤 Includes.xml 解析 include（R196）：
# plugin.video.filteredmovies/resources/skins/Default/1080i/Custom_5111_MovieFilter.xml
# 第 14 行固定引用 DefaultBackground。
EXTERNAL_PLUGIN_INCLUDES = {"DefaultBackground"}
EXCEPTION_BUTTON_FILES = {
    "1080p/DialogConfirm.xml": 3,
    "1080p/DialogProgress.xml": 1,
    "1080p/DialogSelect.xml": 3,
    "1080p/DialogSubtitles.xml": 1,
}


def strip_comments(text: str) -> str:
    """去掉 XML 注释，避免示例被当成引用。"""
    return COMMENT_RE.sub("", text)


def expanded_text(path: Path, defs: dict[str, ET.Element]) -> tuple[str, ET.Element]:
    """展开 include 后返回 (紧凑 XML 文本, 根元素)。"""
    root = ET.parse(path).getroot()
    xe.expand_node(root, defs)
    return xe.compact(root), root


def check_include_contracts(
    xml_files: dict[str, ET.Element], defs: dict[str, ET.Element]
) -> list[str]:
    """include 定义/调用闭环 + 参数契约检查。"""
    errs: list[str] = []
    refs_by_file: dict[str, set[str]] = {}
    calls: list[tuple[str, str, set[str]]] = []
    for fn, root in xml_files.items():
        refs: set[str] = set()
        for inc in root.iter("include"):
            if inc.get("name") is not None or inc.get("file") is not None:
                continue
            name = inc.get("content") or (inc.text or "").strip()
            if not name:
                continue
            refs.add(name)
            calls.append((fn, name, {p.get("name") or "" for p in inc.findall("param")}))
        refs_by_file[fn] = refs
    def_refs: dict[str, set[str]] = {}
    for name, elem in defs.items():
        refs = set()
        for inc in elem.iter("include"):
            if inc.get("name") is not None or inc.get("file") is not None:
                continue
            refs.add(inc.get("content") or (inc.text or "").strip())
        def_refs[name] = refs
    reachable = {
        n for fn, rs in refs_by_file.items() if fn != "1080p/Includes.xml" for n in rs if n
    }
    changed = True
    while changed:
        changed = False
        for name in list(reachable):
            for nxt in def_refs.get(name, set()):
                if nxt and nxt not in reachable:
                    reachable.add(nxt)
                    changed = True
    for fn, name, overrides in calls:
        if name not in defs:
            errs.append(f"include 未定义: {name}（{fn}）")
            continue
        params = {p.get("name") for p in defs[name].findall("param")}
        undeclared = sorted(x for x in overrides if x not in params)
        if undeclared:
            errs.append(f"include {name} 收到未声明参数 {undeclared}（{fn}）")
    for name in sorted(EXTERNAL_PLUGIN_INCLUDES):
        if name not in defs:
            errs.append(f"外部插件依赖 include 未定义: {name}")
        else:
            reachable.add(name)
    for name, elem in defs.items():
        if name not in reachable:
            errs.append(f"include 定义未使用（死代码）: {name}")
        definition = elem.find("definition")
        src = definition if definition is not None else elem
        body_t = ET.tostring(src).decode("utf-8", "ignore")
        for p in elem.findall("param"):
            pn = p.get("name")
            if pn and f"$PARAM[{pn}]" not in body_t:
                errs.append(f"include {name} 默认参数未使用（死参数）: {pn}")
    return errs


def check_variables(xml_files: dict[str, ET.Element], raw: dict[str, str]) -> list[str]:
    """variable 定义/引用闭环。"""
    errs: list[str] = []
    names: list[str] = []
    for var in xml_files["1080p/Variables.xml"].iter("variable"):
        if var.get("name"):
            names.append(var.get("name", ""))
    seen: set[str] = set()
    for n in names:
        if n in seen:
            errs.append(f"variable 重复定义: {n}")
        seen.add(n)
    refs = set()
    for txt in raw.values():
        refs.update(re.findall(r"\$VAR\[([^\]]+)\]", txt))
    for n in sorted(seen - refs):
        errs.append(f"variable 未使用（死代码）: {n}")
    for n in sorted(refs - seen):
        errs.append(f"variable 未定义: {n}")
    return errs


def check_strings(files_dir: Path, raw: dict[str, str]) -> list[str]:
    """strings.po 条目闭环：皮肤保留区字符串必须被 $LOCALIZE 或 idloc 引用。"""
    errs: list[str] = []
    refs: set[str] = set()
    for txt in raw.values():
        refs.update(re.findall(r"\$LOCALIZE\[(\d+)\]", txt))
        refs.update(re.findall(r'\bidloc="(\d+)"', txt))
    for po_path in sorted((files_dir / "language").glob("*/strings.po")):
        ids: list[str] = []
        for line in po_path.read_text(encoding="utf-8", errors="ignore").splitlines():
            mm = re.match(r'\s*msgctxt\s+"#(\d+)"', line)
            if mm:
                ids.append(mm.group(1))
        for sid in sorted(set(ids) - refs, key=int):
            errs.append(f"{po_path.parent.name}: 字符串 #{sid} 未引用（死字符串）")
    return errs


def check_duplicate_ids(expanded_roots: dict[str, ET.Element]) -> list[str]:
    """展开后的窗口控件 id 唯一（布局模板内部局部 id 除外）。"""
    errs: list[str] = []
    for fn, root in expanded_roots.items():
        if fn == "1080p/Includes.xml":
            continue
        seen: set[str] = set()
        stack = [root]
        while stack:
            elem = stack.pop()
            if elem.tag in LAYOUT_TAGS:
                continue
            if elem.tag == "control" and (elem.get("id") or "").isdigit():
                cid = elem.get("id") or ""
                if cid in seen:
                    errs.append(f"控件 id 重复: {cid}（{fn}）")
                seen.add(cid)
            stack.extend(list(elem))
    return errs


def check_media(files_dir: Path, expanded_texts: dict[str, str]) -> list[str]:
    """贴图缺失 / 未引用（死文件）。"""
    errs: list[str] = []
    media_dir = files_dir / "media"
    assets = {p.name for p in media_dir.rglob("*") if p.is_file() and not p.name.startswith(".")}
    refs: set[str] = set()
    for fn, txt in expanded_texts.items():
        if fn == "1080p/Includes.xml":
            continue
        for m in MEDIA_RE.findall(txt):
            refs.add(m)
    refs -= PROFILE_ASSETS
    for name in sorted(refs - assets):
        errs.append(f"贴图缺失: {name}")
    for name in sorted(assets - refs - KODI_DEFAULT_ICONS):
        errs.append(f"贴图未引用（死文件）: media/{name}")
    return errs


def raw_buttons_without_action_style(txt: str) -> list[str]:
    """返回所有内联动作按钮块（button_action_focus + button_action + ThemeFocusVar）。"""
    out = []
    for m in re.finditer(r"<control\b[^>]*\btype=\"button\"[^>]*>.*?</control>", txt, re.S):
        blk = m.group(0)
        if (
            "button_action_focus.png" in blk
            and "button_action.png" in blk
            and "ThemeFocusVar" in blk
            and "DlgActionButton" not in blk
        ):
            out.append(blk)
    return out


def check_shared_classes(raw: dict[str, str]) -> list[str]:
    """公用类收口数量与内联动作按钮零残留。"""
    errs: list[str] = []
    for fn, counts in SHARED_USAGE.items():
        txt = raw[fn]
        for cls, want in counts.items():
            got = len(re.findall(rf'<include\s+content="{cls}"', txt))
            if got != want:
                errs.append(f"公用类 {cls} 在 {fn} 调用数 {got} != {want}")
    for fn, txt in raw.items():
        if fn == "1080p/Includes.xml" or not fn.startswith("1080p/"):
            continue
        blocks = raw_buttons_without_action_style(txt)
        if blocks and fn not in EXCEPTION_BUTTON_FILES:
            errs.append(f"{fn} 仍有 {len(blocks)} 个可收口的内联动作按钮")
        elif blocks and len(blocks) != EXCEPTION_BUTTON_FILES[fn]:
            errs.append(f"{fn} 例外动作按钮数 {len(blocks)} != {EXCEPTION_BUTTON_FILES[fn]}")
    for fn in EXCEPTION_BUTTON_FILES:
        blocks = raw_buttons_without_action_style(raw.get(fn, ""))
        if len(blocks) != EXCEPTION_BUTTON_FILES[fn]:
            if not any(fn in e for e in errs):
                errs.append(f"{fn} 例外动作按钮数 {len(blocks)} != {EXCEPTION_BUTTON_FILES[fn]}")
    # 特定窗口不得残留旧内联结构
    if re.search(r'<control\s+type="radiobutton"\s+id="9[01]\d\d"', raw["1080p/MyVideoNav.xml"]):
        errs.append("MyVideoNav.xml 残留内联排序 radiobutton")
    vosd = raw["1080p/VideoOSD.xml"]
    if '<control type="radiobutton"' in vosd:
        errs.append("VideoOSD.xml 仍有内联 radiobutton")
    return errs


def check_fonts(files_dir: Path, raw: dict[str, str], expanded_texts: dict[str, str]) -> list[str]:
    """字体零 ignore + 兼容字体名被真实控件引用。"""
    errs: list[str] = []
    for path in sorted((files_dir / "1080p").rglob("*.xml")):
        if "kdk-ignore" in path.read_text(encoding="utf-8", errors="ignore"):
            errs.append(f"{path.name} 仍有 kdk-ignore")
    font_root = ET.fromstring(raw["1080p/Font.xml"])
    defined = {(n.text or "").strip() for n in font_root.iter("name") if n.text and n.text.strip()}
    for f in font_root.iter("font"):
        nm = f.find("name")
        if nm is not None and (nm.text or "").strip():
            defined.add((nm.text or "").strip())
    used = set()
    for fn, txt in expanded_texts.items():
        if fn != "1080p/Includes.xml":
            used.update(re.findall(r"<font>([^<]+)</font>", txt))
    for name in sorted(used - defined):
        errs.append(f"字体未定义: {name}")
    for name in COMPAT_FONTS:
        if name not in defined:
            errs.append(f"兼容字体未定义: {name}")
        if name not in used:
            errs.append(f"兼容字体未被真实控件引用: {name}")
    return errs


def check_transparent_texture(xml_files: dict[str, ET.Element]) -> list[str]:
    """R194：Kodi CGUIInfoColor 把 0x00000000 当未设置，实贴图会回退白色；
    透明底必须留空贴图标签，禁止 colordiffuse=transparent/00000000 + 非空贴图。"""
    errs: list[str] = []
    for fn, root in xml_files.items():
        for elem in root.iter():
            diffuse = (elem.get("colordiffuse") or "").strip().lower()
            filename = (elem.text or "").strip()
            if diffuse in {"transparent", "00000000"} and filename:
                errs.append(
                    f"{fn} <{elem.tag}> 透明误用 colordiffuse={diffuse} + {filename}"
                    "（Kodi 会渲染成白色实块，应改为空贴图标签）"
                )
    return errs


def check_p1_states(files_dir: Path, raw: dict[str, str]) -> list[str]:
    """R207 P1-6：空态/网络失败/插件缺失/加载中统一主题，字体缩放，PO 无重复 id。"""
    errs: list[str] = []
    need_notice = (
        "MyVideoNav.xml",
        "AddonBrowser.xml",
        "MyPVRChannels.xml",
        "MyPVRRecordings.xml",
        "MyPVRTimers.xml",
        "MyPVRSearch.xml",
        "MyMusicNav.xml",
        "MyPrograms.xml",
        "MyFavourites.xml",
        "MyPics.xml",
    )
    for name in need_notice:
        txt = raw.get(f"1080p/{name}", "")
        if 'content="StateNotice"' not in txt:
            errs.append(f"{name}: 空态未调用公用 StateNotice")
    video_nav = raw.get("1080p/MyVideoNav.xml", "")
    if "System.HasNetwork" not in video_nav or "$LOCALIZE[31865]" not in video_nav:
        errs.append("MyVideoNav.xml: 缺少网络失败态文案/条件")
    pvr = raw.get("1080p/MyPVRChannels.xml", "")
    if "System.HasPVRAddon" not in pvr or "$LOCALIZE[31866]" not in pvr:
        errs.append("MyPVRChannels.xml: 缺少插件缺失态文案/条件")
    defaults = raw.get("1080p/Defaults.xml", "")
    for token in (
        '<default type="textbox">',
        "<font>Body</font>",
        "<textcolor>$VAR[ThemePrimaryVar]</textcolor>",
        '<midtexture colordiffuse="$VAR[ThemeAccentVar]">solid.png</midtexture>',
    ):
        if token not in defaults:
            errs.append("Defaults.xml: 公用控件主题默认值缺失 " + token)
    emby = raw.get("1080p/customEmby.xml", "")
    idx = emby.find('id="101"')
    if idx < 0 or "texturebg" not in emby[idx : idx + 500]:
        errs.append("customEmby.xml: 同步进度条 101 缺少主题底纹")
    if "textcolor" not in emby[emby.find('id="100"') - 100 : emby.find('id="100"') + 300]:
        errs.append("customEmby.xml: 同步状态 label 100 缺少主题文字色")
    confirm = raw.get("1080p/DialogConfirm.xml", "")
    if 'id="9"' not in confirm or 'id="11"' not in confirm:
        errs.append("DialogConfirm.xml: 缺少正文/按钮主题契约控件")
    notif = raw.get("1080p/DialogNotification.xml", "")
    if "ThemeAccentVar" not in notif or 'id="402"' not in notif:
        errs.append("DialogNotification.xml: 通知条未接入主题强调色/正文")
    ext = raw.get("1080p/DialogExtendedProgressBar.xml", "")
    if "ThemeSecondaryVar" not in ext or 'id="32"' not in ext:
        errs.append("DialogExtendedProgressBar.xml: 进度条/任务文字未统一主题")
    fonts = ET.fromstring(raw["1080p/Font.xml"])
    fsets = {f.get("id"): f for f in fonts.findall("fontset")}
    if "Large" not in fsets:
        errs.append("Font.xml: 缺少 Large 大字体集（字体缩放）")
    else:

        def sizes(fs):
            out = {}
            for f in fs.findall("font"):
                n, sz = f.findtext("name"), f.findtext("size")
                if n and sz:
                    out[n.strip()] = int(sz)
            return out

        base, large = sizes(fsets.get("Default", fsets["Large"])), sizes(fsets["Large"])
        for name in ("Body", "Menu", "Title", "Small"):
            if name in base and large.get(name, 0) <= base[name]:
                errs.append(f"Font.xml: Large 字体 {name} 未放大")
    # 皮肤 PO 重复 id（Kodi 会丢弃后一条）
    for po in sorted((files_dir / "language").glob("*/strings.po")):
        seen: set[str] = set()
        for line in po.read_text(encoding="utf-8", errors="ignore").splitlines():
            mm = re.match(r'\s*msgctxt\s+"#(\d+)"', line)
            if mm:
                if mm.group(1) in seen:
                    errs.append(f"{po}: 重复 msgctxt #{mm.group(1)}")
                seen.add(mm.group(1))
    return errs


def check_version(pkg: Path) -> list[str]:
    """版本一致 + news 长度。"""
    errs: list[str] = []
    mk = (pkg / "package.mk").read_text(encoding="utf-8")
    addon = (pkg / "files" / "addon.xml").read_text(encoding="utf-8")
    m = re.search(r'PKG_VERSION="([^"]+)"', mk)
    ver = m.group(1) if m else ""
    if not ver or f'version="{ver}"' not in addon:
        errs.append("package.mk 与 addon.xml 版本不一致")
    news = re.search(r"<news>(.*?)</news>", addon, re.S)
    if not news:
        errs.append("addon.xml 缺少 news")
    elif len(news.group(1)) > 1500:
        errs.append(f"addon.xml news 超长 {len(news.group(1))} > 1500")
    return errs


def main() -> int:
    """入口。"""
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default="packages/mediacenter/kodi-theme-bluray")
    args = ap.parse_args()
    pkg = Path(args.root)
    files_dir = pkg / "files"
    xml_files: dict[str, ET.Element] = {}
    raw: dict[str, str] = {}
    for path in sorted(files_dir.rglob("*.xml")):
        rel = str(path.relative_to(files_dir))
        raw[rel] = strip_comments(path.read_text(encoding="utf-8", errors="ignore"))
        xml_files[rel] = ET.fromstring(raw[rel])
    defs = xe.load_defs(files_dir / "1080p" / "Includes.xml")
    # 重复 include 定义
    errs: list[str] = []
    inc_names: list[str] = []
    for inc in xml_files["1080p/Includes.xml"].iter("include"):
        nm = inc.get("name")
        if nm:
            inc_names.append(nm)
    for n in sorted({x for x in inc_names if inc_names.count(x) > 1}):
        errs.append(f"include 重复定义: {n}")
    expanded_texts: dict[str, str] = {}
    expanded_roots: dict[str, ET.Element] = {}
    for path in sorted((files_dir / "1080p").glob("*.xml")):
        rel = path.name
        if rel == "Includes.xml":
            txt = raw[f"1080p/{rel}"]
            root = xml_files[f"1080p/{rel}"]
        else:
            txt, root = expanded_text(path, defs)
        expanded_texts[f"1080p/{rel}"] = txt
        expanded_roots[f"1080p/{rel}"] = root
    errs += check_include_contracts(xml_files, defs)
    errs += check_variables(xml_files, raw)
    errs += check_strings(files_dir, raw)
    errs += check_transparent_texture(xml_files)
    errs += check_duplicate_ids(expanded_roots)
    errs += check_media(files_dir, expanded_texts)
    errs += check_shared_classes(raw)
    errs += check_fonts(files_dir, raw, expanded_texts)
    errs += check_version(pkg)
    errs += check_p1_states(files_dir, raw)
    if errs:
        print(f"皮肤清理门禁 FAIL: {len(errs)} 项")
        for e in errs:
            print(f"  - {e}")
        return 1
    print(
        "皮肤清理门禁 PASS: include %d 个全部被使用且参数契约完整；variable 无死项；"
        "控件 id 无重复；media %d 个全部被引用；字符串无死项；透明误用 0；公用类收口达标；内联可收口按钮 0；"
        "kdk-ignore 0；字体引用完整；版本一致；P1-6 空态/网络/插件/字体缩放统一"
        % (len(defs), len({p.name for p in (files_dir / "media").rglob("*") if p.is_file()}))
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
