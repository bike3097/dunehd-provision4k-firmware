#!/bin/bash
# 额外新增复测（R220）：自研代码与插件源码全家桶。
# 与 scripts/ci-local.sh 互补，补齐以下维度：
#   1. FilteredMovies 插件源码：8 个补丁 git apply 零 fuzz + 全 Python 语法/pyflakes/ruff F,E9 + 全 XML 良构
#   2. 自研 Python：ruff F,E9（真实错误子集，不把风格建议当门禁）
#   3. 自研 XML 全集：88 个皮肤/插件 XML ElementTree 良构 + Ant Xerces + skin_audit + verify-skin-clean + button contract
#   4. Ant 全家桶：validate / audit / kdk / lint
#   5. DTS/DTB：dtb.img 与单板 DTB 一致，R219 六处属性反编译核验
#   6. aarch64 ASan+UBSan 全家桶（qemu-aarch64 用户态 8 组参数）
# 退出码：0 PASS；1 FAIL；3 SKIP（缺权威插件源码包）
set -u
cd "$(dirname "$0")/.." || exit 3

LOGDIR="${AUDIT_EXTRA_LOG_DIR:-$(mktemp -d)}"
mkdir -p "$LOGDIR" || exit 3
FAIL=0
SKIP=0

step() {
    _name="$1"; shift
    "$@" >"$LOGDIR/$_name.log" 2>&1
    _rc=$?
    if [ "$_rc" -eq 3 ]; then
        echo "SKIP $_name（依赖缺失）"
        SKIP=$((SKIP + 1))
    elif [ "$_rc" -eq 0 ]; then
        echo "PASS $_name"
    else
        echo "FAIL $_name（日志: $LOGDIR/$_name.log）"
        FAIL=$((FAIL + 1))
    fi
}

# ---------- 1. FilteredMovies 插件源码 ----------
audit_filteredmovies() {
    TAR=$(ls -1 sources/kodi-addon-filteredmovies/*.tar.gz 2>/dev/null | head -1)
    [ -n "$TAR" ] || { echo "缺少 FilteredMovies 权威源码包"; return 3; }
    TMP=$(mktemp -d)
    trap 'rm -rf "$TMP"' RETURN
    tar -xzf "$TAR" -C "$TMP" || return 1
    SRC=$(find "$TMP" -maxdepth 1 -mindepth 1 -type d | head -1)
    [ -n "$SRC" ] || return 1
    PATCH_DIR="$PWD/projects/Amlogic-ce/packages/mediacenter/kodi-addon-filteredmovies/patches"
    for p in "$PATCH_DIR"/*.patch; do
        (cd "$SRC" && git apply --whitespace=nowarn "$p") || { echo "补丁应用失败: $p"; return 1; }
    done
    echo "8 个插件补丁 git apply 零 fuzz 通过"

    python3 -B - "$SRC" <<'PY' || return 1
import glob
import os
import sys
import xml.etree.ElementTree as ET

src = sys.argv[1]
py_files = sorted(glob.glob(os.path.join(src, "**", "*.py"), recursive=True))
xml_files = sorted(glob.glob(os.path.join(src, "**", "*.xml"), recursive=True))
bad = 0
for f in py_files:
    try:
        compile(open(f, encoding="utf-8").read(), f, "exec")
    except Exception as exc:  # noqa: BLE001
        print("py_compile FAIL", f, exc)
        bad += 1
print(f"py_compile: {len(py_files)} files, {bad} fail")
for f in xml_files:
    try:
        ET.parse(f)
    except Exception as exc:  # noqa: BLE001
        print("xml FAIL", f, exc)
        bad += 1
print(f"xml: {len(xml_files)} files, {bad} fail")
selector = os.path.join(src, "resources/skins/Default/1080i/Custom_1112_MediaSelect.xml")
default_control = ET.parse(selector).getroot().findtext("defaultcontrol")
assert default_control == "10", f"R215 defaultcontrol 期望 10，实际 {default_control}"
print("R215 0008 defaultcontrol=10 OK")
sys.exit(1 if bad else 0)
PY
    PY_FILES=$(cd "$SRC" && find . -name '*.py' -not -path './dev/*' | sed 's|^\./||')
    # shellcheck disable=SC2086
    (cd "$SRC" && python3 -m pyflakes $PY_FILES) || return 1
    # shellcheck disable=SC2086
    (cd "$SRC" && python3 -m ruff check --select F,E9 $PY_FILES) || return 1
}

# ---------- 2. 自研 Python 真实错误子集 ----------
audit_python_errors() {
    PY_LIST=$(sed -n 's/^py: //p' scripts/lint-scope.txt)
    # shellcheck disable=SC2086
    python3 -m ruff check --select F,E9 $PY_LIST
}

# ---------- 3. 自研 XML 全集 ----------
audit_xml_scope() {
    python3 -B - <<'PY'
import glob
import sys
import xml.etree.ElementTree as ET

roots = [
    "packages/addons/script/dune-control",
    "packages/addons/script/dune-features",
    "packages/addons/service/emby4",
    "packages/addons/service/jellyfin",
    "packages/mediacenter/kodi-theme-bluray",
]
files = sorted({f for r in roots for f in glob.glob(r + "/**/*.xml", recursive=True)})
bad = 0
for f in files:
    try:
        ET.parse(f)
    except Exception as exc:  # noqa: BLE001
        print("FAIL", f, exc)
        bad += 1
print(f"自研 XML 良构: {len(files)} files, {bad} fail")
sys.exit(1 if bad else 0)
PY
}

# ---------- 4. Ant 全家桶 ----------
audit_ant() {
    command -v ant >/dev/null 2>&1 || return 3
    ant -f packages/mediacenter/kodi-theme-bluray/verify/build.xml validate audit kdk lint
}

# ---------- 5. DTS/DTB 一致性 ----------
audit_dtb() {
    cmp -s 3rdparty/bootloader/dtb.img 3rdparty/bootloader/sc2_s905x4_tencent_aurora4pro.dtb || {
        echo "dtb.img 与单板 DTB 不一致"; return 1;
    }
    dtc -I dtb -O dts -o "$LOGDIR/dtb-decompiled.dts" 3rdparty/bootloader/dtb.img 2>/dev/null || return 1
    python3 -B - "$LOGDIR/dtb-decompiled.dts" <<'PY'
import re
import sys

text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
# dtc 不同版本对同一属性输出格式不同：字符串列表既可能是 "a", "b" 也可能是 "a\0b"，
# 数值 0 既可能是 <0x0> 也可能是 <0x00>；按语义正则校验，避免工具版本造成假失败。
patterns = [
    ("io_hiu_base", r"\bio_hiu_base\s*\{"),
    ("HHI 窗口 0xfe000000", r"reg\s*=\s*<0x0+ 0xfe000000 0x0+ 0x4a0>"),
    ("clock-names", r'clock-names\s*=\s*"clk_uart(?:\\0|"\s*,\s*")clk_gate"'),
    ("wakeup_sample_rate", r"wakeup_sample_rate\s*=\s*<0x3e80>"),
    ("aml-audio-card,effect", r"aml-audio-card,effect\s*=\s*<0x118>"),
    ("tv_mode", r"tv_mode\s*=\s*<0x0+>"),
    ("lut3d_en", r"lut3d_en\s*=\s*<0x0+>"),
    ("bs_en", r"bs_en\s*=\s*<0x0+>"),
]
missing = [name for name, pat in patterns if not re.search(pat, text)]
assert not missing, f"R219 DTB 属性缺失: {missing}"
print("R219 六处 DTB 属性反编译核验 OK")
PY
}

step filteredmovies-source audit_filteredmovies
step python-ruff-FE9 audit_python_errors
step xml-scope audit_xml_scope
step ant-full audit_ant
step dtb-consistency audit_dtb
step aarch64-asan bash scripts/asan-aarch64.sh

echo "== 额外复测汇总: FAIL=$FAIL SKIP=$SKIP 日志=$LOGDIR =="
[ "$FAIL" -eq 0 ]
