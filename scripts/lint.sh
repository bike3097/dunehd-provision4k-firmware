#!/bin/bash
# 自研代码静态检查「全家桶」入口：一条命令跑完 Python / Shell / C / 皮肤，任一失败即非零退出。
#
# 范围：scripts/lint-scope.txt 里登记的自研文件（49 个：13 py + 35 sh + 1 c）。
#       第三方/上游代码不检查；皮肤 XML 的官方校验走 scripts/verify-kdk（kdk）。
#
# 用法：
#   bash scripts/lint.sh          # 只报失败项，全部通过时每段打一行 PASS
#   bash scripts/lint.sh -v       # 额外打印每个工具的结果行
#
# 依赖缺失时自动跳过该工具（打 SKIP，不算失败）：
#   Python : py_compile / pyflakes / flake8 / pylint(scripts/pylintrc) / black / mypy
#   Shell  : bash -n / dash -n（仅 /bin/sh 脚本）/ shellcheck（bash 或 busybox 方言，-S warning）
#   C      : cppcheck / clang-tidy / ASan+UBSan（gcc 编译跑参数矩阵；可选 aarch64 交叉+qemu）
#   皮肤   : scripts/verify-kdk（kdk 未安装时其自身打 SKIP 返回 0）

set -u
cd "$(dirname "$0")/.." || exit 1
VERBOSE=0
[ "${1:-}" = "-v" ] && VERBOSE=1
SCOPE="scripts/lint-scope.txt"

FAIL=0
SKIP=0
note() { [ "$VERBOSE" = "1" ] && echo "  $*"; return 0; }
fail() { echo "❌ $*"; FAIL=$((FAIL + 1)); }
have() { command -v "$1" >/dev/null 2>&1; }
pymod() { python3 -c "import $1" 2>/dev/null; }

PY_FILES=$(sed -n 's/^py: //p' "$SCOPE")
SH_FILES=$(sed -n 's/^sh: //p' "$SCOPE")
C_FILES=$(sed -n 's/^c: //p' "$SCOPE")

# ---------- Python ----------
echo "== Python =="
if have python3; then
    # 用 compile() 做语法检查而不是 py_compile：不在源码树里生成 __pycache__
    for f in $PY_FILES; do
        python3 -c 'import sys; compile(open(sys.argv[1], encoding="utf-8").read(), sys.argv[1], "exec")' "$f" \
            || fail "py_compile: $f"
    done
    note "py_compile ok (${PY_FILES:+$(echo "$PY_FILES" | wc -w)} 个)"
    if pymod pyflakes; then
        python3 -m pyflakes $PY_FILES || fail "pyflakes 有问题"
        note "pyflakes ok"
    else SKIP=$((SKIP + 1)); note "pyflakes 未安装，跳过"; fi
    if pymod flake8; then
        python3 -m flake8 --max-line-length=100 --extend-ignore=E203,W503,E501 $PY_FILES || fail "flake8 有问题"
        note "flake8 ok"
    else SKIP=$((SKIP + 1)); note "flake8 未安装，跳过"; fi
    if pymod pylint; then
        # 口径见 scripts/pylintrc：只查 E/W；xbmc 运行期模块不算导入错；顶层兜底异常按设计豁免
        python3 -m pylint --rcfile=scripts/pylintrc --score=n $PY_FILES || fail "pylint 有问题"
        note "pylint ok"
    else SKIP=$((SKIP + 1)); note "pylint 未安装，跳过"; fi
    if pymod black; then
        python3 -m black --check -q --line-length 100 $PY_FILES || fail "black --check 不通过（跑 python3 -m black --line-length 100 <文件> 修）"
        note "black ok"
    else SKIP=$((SKIP + 1)); note "black 未安装，跳过"; fi
    if pymod mypy; then
        python3 -m mypy --ignore-missing-imports --no-error-summary $PY_FILES || fail "mypy 有问题"
        note "mypy ok"
    else SKIP=$((SKIP + 1)); note "mypy 未安装，跳过"; fi
else
    SKIP=$((SKIP + 1)); echo "  SKIP python3 缺失，整个 Python 段跳过"
fi

# ---------- Shell ----------
echo "== Shell =="
SH_FAIL=0
for f in $SH_FILES; do
    head1=$(head -1 "$f" 2>/dev/null)
    case "$head1" in
        *bash*) is_bash=1 ;;
        *) is_bash=0 ;;
    esac
    bash -n "$f" || { fail "bash -n: $f"; SH_FAIL=1; }
    if [ "$is_bash" = "0" ] && have dash; then
        dash -n "$f" || { fail "dash -n: $f"; SH_FAIL=1; }
    fi
    if have shellcheck; then
        if [ "$is_bash" = "1" ]; then
            shellcheck -s bash -S warning -f gcc "$f" || { fail "shellcheck: $f"; SH_FAIL=1; }
        else
            shellcheck -s busybox -S warning -f gcc "$f" || { fail "shellcheck: $f"; SH_FAIL=1; }
        fi
    fi
done
if ! have shellcheck; then SKIP=$((SKIP + 1)); note "shellcheck 未安装，只做语法检查"; fi
[ "$SH_FAIL" = "0" ] && note "bash -n / dash -n / shellcheck ok"

# ---------- C ----------
echo "== C =="
if [ -n "$C_FILES" ]; then
    if have cppcheck; then
        for f in $C_FILES; do
            cppcheck --enable=all --inconclusive --std=c11 --language=c \
                --suppress=missingIncludeSystem --suppress=checkersReport -q "$f" 2>&1 \
                | grep -v '^$' && fail "cppcheck: $f" || true
        done
        note "cppcheck ok"
    else SKIP=$((SKIP + 1)); note "cppcheck 未安装，跳过"; fi
    if have clang-tidy; then
        # 构建机没有 clang 自带头，用 gcc 11 的头 + glibc 头当系统 include
        for f in $C_FILES; do
            clang-tidy "$f" --quiet -- \
                -std=c11 -Wall -Wextra \
                -isystem /usr/lib/gcc/x86_64-linux-gnu/11/include \
                -isystem /usr/include/x86_64-linux-gnu \
                2>&1 | grep -E 'warning:|error:' && fail "clang-tidy: $f" || true
        done
        note "clang-tidy ok"
    else SKIP=$((SKIP + 1)); note "clang-tidy 未安装，跳过"; fi
    if have gcc; then
        ASAN_BIN=$(mktemp /tmp/asan-lint.XXXXXX)
        if gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-omit-frame-pointer \
               -Wall -Wextra -o "$ASAN_BIN" $C_FILES 2>/dev/null; then
            # 参数 -> 期望退出码（基线：无参/合法超时=0；非法参数=2）
            for pair in ":0" "-t 1:0" "--timeout 1:0" "-t 0:2" "-t abc:2" "-t 429496729:2" "-t 1 extra:2" "-x 1:2"; do
                args="${pair%:*}"; want="${pair##*:}"
                # shellcheck disable=SC2086
                out=$("$ASAN_BIN" $args 2>&1); rc=$?
                if echo "$out" | grep -qE 'ERROR: AddressSanitizer|runtime error:'; then
                    fail "ASan/UBSan 报错: 参数 [$args] $out"
                elif [ "$rc" != "$want" ]; then
                    fail "ASan/UBSan: 参数 [$args] 期望 rc=$want 实际 rc=$rc"
                fi
            done
            note "ASan+UBSan ok (8 组参数)"
        else
            fail "ASan 构建失败"
        fi
        rm -f "$ASAN_BIN"
    else SKIP=$((SKIP + 1)); note "gcc 未安装，跳过 ASan"; fi
    if have aarch64-linux-gnu-gcc && have qemu-aarch64; then
        if bash scripts/asan-aarch64.sh >/tmp/asan-aarch64-lint.log 2>&1; then
            note "ASan+UBSan aarch64 cross+qemu ok (8 组参数)"
        else
            fail "aarch64 ASan+UBSan 失败: $(cat /tmp/asan-aarch64-lint.log)"
        fi
    else
        SKIP=$((SKIP + 1)); note "aarch64-linux-gnu-gcc/qemu-aarch64 未安装，跳过交叉 ASan"
    fi
fi

# ---------- 皮肤（kdk 官方校验） ----------
echo "== Skin (kdk) =="
if [ "${LINT_NO_KDK:-0}" = "1" ]; then
    SKIP=$((SKIP + 1)); note "LINT_NO_KDK=1，跳过 kdk"
elif [ -f scripts/verify-kdk ]; then
    bash scripts/verify-kdk || fail "verify-kdk 未通过"
else
    SKIP=$((SKIP + 1)); note "scripts/verify-kdk 不存在，跳过"
fi

echo "== 汇总: FAIL=$FAIL SKIP=$SKIP =="
[ "$FAIL" = "0" ] || exit 1
exit 0