#!/bin/sh
# 源码静态检查全家桶（Python + Shell），一条命令跑完，任一失败即非零退出。
#
# 覆盖范围：本仓库自己维护的脚本（镜像内 libreelec/*.py|sh、自检、构建脚本）。
#           第三方源码（CoreELEC-cpm/packages/*/sources）不检查。
#
# 用法：
#   sh scripts/lint.sh          # 只报错，正常则静默
#   sh scripts/lint.sh -v       # 显示每个文件的结果
#
# 依赖缺失时自动跳过该工具（不视为失败）：
#   python3 / pyflakes / flake8 / pylint / black  —— 缺哪个跳哪个
#   shellcheck                                     —— 缺则仅做语法检查

set -u
cd "$(dirname "$0")/.." || exit 1
VERBOSE=0
[ "${1:-}" = "-v" ] && VERBOSE=1

FAIL=0
SKIP=0
note() { [ "$VERBOSE" = "1" ] && echo "  $*"; return 0; }
fail() { echo "❌ $*"; FAIL=$((FAIL + 1)); }
have() { command -v "$1" >/dev/null 2>&1; }

PY_FILES="
CoreELEC-cpm/packages/addons/script/dune-features/scripts/audio-hotplug.py
CoreELEC-cpm/projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/android-super.py
CoreELEC-cpm/projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/cn-defaults-heal.py
CoreELEC-cpm/projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/webserver-selfheal.py
CoreELEC-cpm/projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/wifi-power-cycle.py
scripts/strm-probe.py
"

SH_FILES="
CoreELEC-cpm/packages/addons/script/dune-features/scripts/dune-selftest.sh
CoreELEC-cpm/projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/skin-selfheal.sh
CoreELEC-cpm/projects/Amlogic-ce/devices/Amlogic-ng/filesystem/usr/lib/libreelec/wifi-selfheal.sh
scripts/autostart.sh
scripts/compile_dtb.sh
scripts/wifi-reset-ladder.sh
"

# 只保留下真实存在的文件（webserver-selfheal.py 之类可能不在本分支）
py_list=""
for f in $PY_FILES; do [ -f "$f" ] && py_list="$py_list $f"; done
sh_list=""
for f in $SH_FILES; do [ -f "$f" ] && sh_list="$sh_list $f"; done

echo "== Python =="
if have python3; then
    # 1) 语法
    for f in $py_list; do
        python3 -m py_compile "$f" 2>/dev/null || fail "py_compile: $f"
    done
    note "py_compile ok"
    # 2) 未定义名 / 未用导入
    if python3 -c "import pyflakes" 2>/dev/null; then
        python3 -m pyflakes $py_list || fail "pyflakes 有问题"
        note "pyflakes ok"
    else SKIP=$((SKIP + 1)); note "pyflakes 未安装，跳过"; fi
    # 3) PEP8 + 逻辑告警
    if python3 -c "import flake8" 2>/dev/null; then
        python3 -m flake8 $py_list || fail "flake8 有问题"
        note "flake8 ok"
    else SKIP=$((SKIP + 1)); note "flake8 未安装，跳过"; fi
    # 4) pylint（只看 error/warning，风格项由 black 管）
    if python3 -c "import pylint" 2>/dev/null; then
        python3 -m pylint --disable=C,R --score=n $py_list || fail "pylint 有问题"
        note "pylint ok"
    else SKIP=$((SKIP + 1)); note "pylint 未安装，跳过"; fi
    # 5) 格式一致性
    if python3 -c "import black" 2>/dev/null; then
        python3 -m black --check -q $py_list 2>/dev/null || fail "black --check 不通过（跑 python3 -m black <文件> 修）"
        note "black ok"
    else SKIP=$((SKIP + 1)); note "black 未安装，跳过"; fi
else
    SKIP=$((SKIP + 1)); echo "  python3 缺失，整个 Python 段跳过"
fi

echo "== Shell =="
# 设备端是 busybox ash，所以语法同时用 dash 与 bash 各验一遍
for f in $sh_list; do
    if have dash; then dash -n "$f" 2>/dev/null || fail "dash -n: $f"; else
        sh -n "$f" 2>/dev/null || fail "sh -n: $f"
    fi
    if have bash; then bash -n "$f" 2>/dev/null || fail "bash -n: $f"; fi
done
note "语法检查 ok"

# shellcheck 按 busybox 方言，warning 及以上才算失败；info/style 只提示
if have shellcheck; then
    out=$(shellcheck -s busybox -S warning -f gcc $sh_list 2>&1)
    if [ -n "$out" ]; then
        echo "$out"
        fail "shellcheck 有 warning 及以上问题"
    else
        note "shellcheck ok"
    fi
else
    SKIP=$((SKIP + 1)); note "shellcheck 未安装，仅做了语法检查"
fi

echo
if [ "$FAIL" -gt 0 ]; then
    echo "结果：失败 $FAIL 项（跳过 $SKIP 项工具）"
    exit 1
fi
echo "结果：全部通过（跳过 $SKIP 项未安装的工具）"
exit 0