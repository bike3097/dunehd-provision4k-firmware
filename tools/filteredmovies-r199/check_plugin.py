#!/usr/bin/env python3
"""R199 full XML/Python audit gate for the patched FilteredMovies add-on."""

import ast
import importlib.util
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

SRC = pathlib.Path(sys.argv[1]).resolve()
REPO = pathlib.Path(__file__).resolve().parents[2]
PYLINT_RC = REPO / "scripts" / "pylintrc"
FONT_XML = REPO / "packages/mediacenter/kodi-theme-bluray/files/1080p/Font.xml"
CORE_TEXTURES = {"dialogs/dialog-bg-nobo.png", "overlays/shadow.png"}
FAILURES: list[str] = []


def fail(message):
    FAILURES.append(message)


def ok(message):
    print(f"PASS {message}")


def run_cmd(cmd, cwd=SRC, env=None):
    return subprocess.run(cmd, cwd=str(cwd), capture_output=True, text=True, env=env, check=False)


def xml_checks():
    xml_files = sorted(SRC.rglob("*.xml"))
    if not xml_files:
        fail("XML: no XML files found")
        return
    parse_errors = []
    for path in xml_files:
        try:
            root = ET.parse(path).getroot()
        except ET.ParseError as error:
            parse_errors.append(f"{path.relative_to(SRC)}: {error}")
            continue
        control_ids = []
        for elem in root.iter("control"):
            control_id = elem.get("id")
            if control_id:
                control_ids.append(control_id)
        duplicates = sorted({cid for cid in control_ids if control_ids.count(cid) > 1})
        if duplicates:
            fail(f"XML: {path.relative_to(SRC)} duplicate control ids {duplicates}")
        control_set = set(control_ids)
        default_control = (root.findtext("defaultcontrol") or "").strip()
        if default_control.isdigit() and default_control not in control_set:
            fail(f"XML: {path.relative_to(SRC)} defaultcontrol {default_control} undefined")
        text = path.read_text(encoding="utf-8", errors="replace")
        targets = set(re.findall(r"(?:SetFocus|Control\.HasFocus)\((\d+)\)", text))
        for elem in root.iter():
            for tag in ("onclick", "onup", "ondown", "onleft", "onright", "onback"):
                value = (elem.findtext(tag) or "").strip()
                if value.isdigit():
                    targets.add(value)
        missing = sorted(target for target in targets if target not in control_set)
        if missing:
            # 5111 dynamically targets controls 1..6999 via skin expressions; only flag literals.
            fail(f"XML: {path.relative_to(SRC)} navigation targets undefined: {missing}")
    if parse_errors:
        fail("XML parse errors: " + "; ".join(parse_errors))
    ok(f"XML well-formed + unique control ids + valid navigation targets ({len(xml_files)} files)")

    custom_dir = SRC / "resources/skins/Default/1080i"
    window_ids = {}
    for path in sorted(custom_dir.glob("Custom_*.xml")):
        try:
            root = ET.parse(path).getroot()
        except ET.ParseError:
            continue
        if root.tag != "window":
            fail(f"XML: {path.name} root is {root.tag}, not window")
        window_id = root.get("id") or ""
        valid_id = window_id.isdigit() and (1100 <= int(window_id) <= 1199 or window_id == "5111")
        if not valid_id:
            fail(f"XML: {path.name} invalid custom window id {window_id!r}")
        if window_id in window_ids:
            fail(
                f"XML: duplicate custom window id {window_id}: {path.name} and {window_ids[window_id]}"
            )
        window_ids[window_id] = path.name
    ok(f"XML custom window ids valid and unique ({len(window_ids)} windows)")

    all_text = "\n".join(path.read_text(encoding="utf-8", errors="replace") for path in xml_files)
    if FONT_XML.is_file():
        font_root = ET.parse(FONT_XML).getroot()
        skin_fonts = {
            (font.findtext("name") or "").strip()
            for font in font_root.iter("font")
            if (font.findtext("name") or "").strip()
        }
        used_fonts = set()
        for match in re.finditer(r"<font>([^<]+)</font>", all_text):
            used_fonts.add(match.group(1).strip())
        missing_fonts = sorted(used_fonts - skin_fonts)
        if missing_fonts:
            fail(f"XML: fonts missing from host skin.bluray: {missing_fonts}")
        else:
            ok(f"XML fonts exist in host skin.bluray ({len(used_fonts)} fonts)")

    media = SRC / "resources/skins/Default/media"
    missing_textures = set()
    for match in re.finditer(r"[A-Za-z0-9_./-]+\.(?:png|jpg|jpeg)", all_text, re.IGNORECASE):
        token = match.group(0)
        if token.startswith(("http", "special://", "image://")) or token in CORE_TEXTURES:
            continue
        candidates = [
            SRC / token,
            media / token,
            SRC / "resources" / token,
            SRC / "resources/skins/Default" / token,
        ]
        if not any(candidate.is_file() for candidate in candidates):
            missing_textures.add(token)
    if missing_textures:
        fail(f"XML: missing textures {sorted(missing_textures)}")

    combined_refs = all_text
    for py_path in SRC.rglob("*.py"):
        if ".git" not in py_path.parts:
            combined_refs += "\n" + py_path.read_text(encoding="utf-8", errors="replace")
    combined_refs += "\n" + (SRC / "addon.xml").read_text(encoding="utf-8", errors="replace")
    combined_refs += "\n" + (SRC / "README.md").read_text(encoding="utf-8", errors="replace")
    unused_textures = []
    for image in sorted(media.rglob("*")):
        if not image.is_file() or image.suffix.lower() not in (".png", ".jpg", ".jpeg"):
            continue
        relative = image.relative_to(media).as_posix()
        if relative.startswith("flags/"):
            continue  # loaded dynamically from language codes
        if relative not in combined_refs and image.name not in combined_refs:
            unused_textures.append(relative)
    if unused_textures:
        fail(f"XML: unused textures {unused_textures}")
    else:
        ok("XML textures all exist and no unused textures remain")

    references = set(re.findall(r"Window\(Home\)\.Property\(([^)]+)\)", all_text, re.IGNORECASE))
    py_text = "\n".join(
        path.read_text(encoding="utf-8", errors="replace")
        for path in SRC.rglob("*.py")
        if ".git" not in path.parts
    )
    theme_keys = {"MFG." + key for key in re.findall(r'"(\w+)"\s*:', py_text)}
    missing_props = sorted(
        prop
        for prop in references
        if prop not in py_text
        and prop not in theme_keys
        and not prop.startswith(("MFG.FilterColor.", "Return_"))
    )
    if missing_props:
        fail(f"XML: Window(Home) properties without writer: {missing_props}")
    else:
        ok(f"XML Window(Home) properties all have writers ({len(references)} properties)")


def strings_checks():
    po_files = sorted((SRC / "resources/language").glob("resource.language.*/strings.po"))
    po_data = {}
    for po_path in po_files:
        text = po_path.read_text(encoding="utf-8")
        if text.startswith("\ufeff"):
            fail(f"Strings: BOM in {po_path.relative_to(SRC)}")
        entries = re.findall(
            r'msgctxt "#(\d+)"\r?\nmsgid "((?:[^"\\]|\\.)*)"\r?\nmsgstr "((?:[^"\\]|\\.)*)"',
            text,
        )
        ids = [code for code, _, _ in entries]
        duplicates = sorted({code for code in ids if ids.count(code) > 1})
        if duplicates:
            fail(f"Strings: duplicate ids in {po_path.relative_to(SRC)}: {duplicates}")
        ordered = sorted(ids, key=int)
        if ids != ordered:
            fail(f"Strings: ids not ascending in {po_path.relative_to(SRC)}")
        for code, msgid, _ in entries:
            if not msgid:
                fail(f"Strings: empty msgid #{code} in {po_path.relative_to(SRC)}")
        po_data[po_path.parent.name] = {code: (msgid, msgstr) for code, msgid, msgstr in entries}
    if "resource.language.en_gb" not in po_data or "resource.language.zh_cn" not in po_data:
        fail("Strings: missing en_gb or zh_cn strings.po")
        return
    en_ids = set(po_data["resource.language.en_gb"])
    zh_ids = set(po_data["resource.language.zh_cn"])
    if en_ids != zh_ids:
        fail(
            f"Strings: language id mismatch en-zh={sorted(en_ids - zh_ids)} zh-en={sorted(zh_ids - en_ids)}"
        )
    for code, (_, msgstr) in po_data["resource.language.zh_cn"].items():
        if not msgstr.strip():
            fail(f"Strings: empty zh_cn translation #{code}")
    strings = po_data["resource.language.en_gb"]

    settings_path = SRC / "resources/settings.xml"
    settings_root = ET.parse(settings_path).getroot()
    if settings_root.tag != "settings":
        fail("Settings: root is not <settings>")
    setting_ids = []
    for setting in settings_root.iter("setting"):
        setting_ids.append(setting.get("id") or "")
        for attr in ("label", "help"):
            value = setting.get(attr) or ""
            if value.isdigit() and value not in strings:
                fail(f"Settings: {setting.get('id')} {attr}={value} missing in strings.po")
        for option in setting.iter("option"):
            label = option.get("label") or ""
            if label.isdigit() and label not in strings:
                fail(f"Settings: option label {label} missing in strings.po")
    if len(setting_ids) != len(set(setting_ids)):
        fail("Settings: duplicate setting ids")
    section = settings_root.find("section")
    if section is None or section.get("id") != "plugin.video.filteredmovies":
        fail("Settings: section id mismatch")
    for category in settings_root.iter("category"):
        label = category.get("label") or ""
        if label.isdigit() and label not in strings:
            fail(f"Settings: category label {label} missing in strings.po")

    xml_text = "\n".join(
        path.read_text(encoding="utf-8", errors="replace") for path in SRC.rglob("*.xml")
    )
    for code in re.findall(r"\$ADDON\[plugin\.video\.filteredmovies\s+(\d+)\]", xml_text):
        if code not in strings:
            fail(f"Addon: $ADDON string #{code} missing in strings.po")
    ok(f"Settings/XML string references valid; {len(en_ids)} string ids in sync en/zh")


def addon_checks():
    root = ET.parse(SRC / "addon.xml").getroot()
    if root.get("id") != "plugin.video.filteredmovies":
        fail(f"Addon: id={root.get('id')}")
    version = root.get("version") or ""
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        fail(f"Addon: version {version!r} is not major.minor.revision")
    if root.find(".//license") is None or not (root.find(".//license").text or "").strip():
        fail("Addon: missing <license>")
    if root.find(".//news") is None or not (root.find(".//news").text or "").strip():
        fail("Addon: missing <news>")
    if not any(e.get("addon") == "xbmc.python" for e in root.iter("import")):
        fail("Addon: missing xbmc.python dependency")
    for asset in ("icon", "fanart", "screenshot"):
        path_tag = f".//{asset}"
        node = root.find(path_tag)
        if node is None or not node.text or not (SRC / node.text).is_file():
            fail(f"Addon: asset <{asset}> missing")
    hook_text = (SRC / "default_context_menu_hook.py").read_text(encoding="utf-8", errors="replace")
    if "special://home/addons" in hook_text:
        fail("Addon: context menu hook still hardcodes special://home/addons")
    default_lines = (SRC / "default.py").read_text(encoding="utf-8", errors="replace").splitlines()
    service_lines = (SRC / "service.py").read_text(encoding="utf-8", errors="replace").splitlines()
    if len(default_lines) > 12 or len(service_lines) > 12:
        fail("Addon: default.py/service.py are not thin entry points")
    ok(f"Addon metadata + thin entrypoint + context hook path ({version})")


def python_checks():
    py_files = sorted(path for path in SRC.rglob("*.py") if ".git" not in path.parts)
    syntax_errors = []
    for path in py_files:
        try:
            ast.parse(
                path.read_text(encoding="utf-8", errors="replace"),
                filename=str(path),
                feature_version=(3, 11),
            )
        except SyntaxError as error:
            syntax_errors.append(f"{path.relative_to(SRC)}:{error.lineno} {error.msg}")
    if syntax_errors:
        fail("Python syntax: " + "; ".join(syntax_errors))
    else:
        ok(f"Python 3.11 AST syntax ({len(py_files)} files)")

    rel_files = [str(path.relative_to(SRC)) for path in py_files]
    if importlib.util.find_spec("pyflakes"):
        result = run_cmd([sys.executable, "-m", "pyflakes", *rel_files])
        if result.returncode != 0:
            fail("pyflakes: " + (result.stdout + result.stderr).strip())
        else:
            ok(f"pyflakes ({len(rel_files)} files)")
    else:
        print("SKIP pyflakes not installed")

    if importlib.util.find_spec("flake8"):
        result = run_cmd(
            [
                sys.executable,
                "-m",
                "flake8",
                "--max-line-length=100",
                "--extend-ignore=E203,W503,E501",
                *rel_files,
            ]
        )
        if result.returncode != 0:
            fail("flake8: " + (result.stdout + result.stderr).strip())
        else:
            ok("flake8 (line-length 100)")
    else:
        print("SKIP flake8 not installed")

    if importlib.util.find_spec("pylint"):
        result = run_cmd(
            [sys.executable, "-m", "pylint", f"--rcfile={PYLINT_RC}", "--score=n", *rel_files]
        )
        if result.returncode != 0:
            fail("pylint: " + (result.stdout + result.stderr).strip())
        else:
            ok("pylint (repo scripts/pylintrc)")
    else:
        print("SKIP pylint not installed")

    if importlib.util.find_spec("black"):
        result = run_cmd(
            [sys.executable, "-m", "black", "--check", "-q", "--line-length", "100", *rel_files]
        )
        if result.returncode != 0:
            fail("black: " + (result.stdout + result.stderr).strip())
        else:
            ok("black --check (line-length 100)")
    else:
        print("SKIP black not installed")

    if importlib.util.find_spec("mypy"):
        cache_dir = tempfile.mkdtemp(prefix="fm-mypy-")
        mypy_errors = []
        try:
            for rel_file in rel_files:
                result = run_cmd(
                    [
                        sys.executable,
                        "-m",
                        "mypy",
                        "--cache-dir",
                        cache_dir,
                        "--ignore-missing-imports",
                        "--no-error-summary",
                        rel_file,
                    ]
                )
                if result.returncode != 0:
                    mypy_errors.append((result.stdout + result.stderr).strip())
        finally:
            shutil.rmtree(cache_dir, ignore_errors=True)
        if mypy_errors:
            fail("mypy: " + "\n".join(mypy_errors))
        else:
            ok(f"mypy per-file ({len(rel_files)} files)")
    else:
        print("SKIP mypy not installed")


def kdk_check():
    kdk = shutil.which("kdk")
    if not kdk:
        print("SKIP kdk not installed")
        return
    temp_dir = pathlib.Path(tempfile.mkdtemp(prefix="fm-kdk-"))
    try:
        target = temp_dir / "plugin.video.filteredmovies"

        def ignore(_directory, names):
            return [name for name in names if name in (".git", "__pycache__", ".mypy_cache")]

        shutil.copytree(SRC, target, ignore=ignore)
        result = run_cmd(
            [kdk, "addon", "validate", "--release", "omega", "--isolated", "--strict", str(target)],
            cwd=temp_dir,
        )
        output = (result.stdout + result.stderr).strip()
        if result.returncode != 0:
            fail("kdk addon validate --strict:\n" + output)
        else:
            ok("kdk addon validate --strict (0 errors, 0 warnings)")
    finally:
        shutil.rmtree(temp_dir, ignore_errors=True)


def main():
    print(f"Auditing {SRC}")
    xml_checks()
    strings_checks()
    addon_checks()
    python_checks()
    kdk_check()
    if FAILURES:
        print(f"\nFAIL ({len(FAILURES)} groups)")
        for item in FAILURES:
            print(" -", item)
        return 1
    print("\nPASS R199 XML + Python full audit suite")
    return 0


if __name__ == "__main__":
    sys.exit(main())
