#!/bin/bash
# 自研代码静态检查「全家桶」入口：一条命令跑完 Python / Shell / C / 皮肤，任一失败即非零退出。
#
# 范围：scripts/lint-scope.txt 里登记的自研文件（动态清单，数量以该文件为准）。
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
#            c-plugin 段的 ALSA vsurround 插件与主机测试也跑 cppcheck/clang-tidy/ASan+UBSan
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
C_PLUGIN_FILES=$(sed -n 's/^c-plugin: //p' "$SCOPE")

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
        # 逐文件跑：不同目录下的同名文件（如 tools/*/compile_check.py）会被 mypy
        # 映射成同一个模块名而报 "Duplicate module named"，单次传多个文件会误报。
        MYPY_FAIL=0
        for f in $PY_FILES; do
            python3 -m mypy --ignore-missing-imports --no-error-summary "$f" || MYPY_FAIL=1
        done
        [ "$MYPY_FAIL" = "0" ] || fail "mypy 有问题"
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
        # NOTE: ShellCheck 0.9+ dropped the `busybox` dialect (sh/bash/dash/ksh only).
        # These scripts run under busybox ash, whose extensions (local/-nt/&>/source/
        # string-indexing) are a subset of the bash dialect; use `bash` to express the
        # original intent without false "Unknown shell" failures or POSIX-only noise.
        shellcheck -s bash -S warning -f gcc "$f" || { fail "shellcheck: $f"; SH_FAIL=1; }
    fi
done
if ! have shellcheck; then SKIP=$((SKIP + 1)); note "shellcheck 未安装，只做语法检查"; fi
[ "$SH_FAIL" = "0" ] && note "bash -n / dash -n / shellcheck ok"

# ---------- C ----------
echo "== C =="
if [ -n "$C_FILES" ]; then
    if have cppcheck; then
        for f in $C_FILES; do
            cppcheck --enable=all --inconclusive --inline-suppr --std=c11 --language=c \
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
        ASAN_BIN=$(mktemp)
        if gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-omit-frame-pointer \
               -Wall -Wextra -o "$ASAN_BIN" $C_FILES 2>/dev/null; then
            # 参数矩阵：kind=valid 接受 0/1/2（退出码随本机时钟同步状态变化：
            # 已同步提前 break=>0；未同步跑满=>1 或 errno 2），kind=invalid 必须 2。
            # 关键判据是「无 sanitizer 报错 + 不超时卡死」，不绑定 adjtimex 运行时结果。
            # 用 timeout 包裹防止无 CAP_SYS_TIME 环境在无参场景久等（C 侧已加 300s 上限，
            # 这里进一步用 10s 保护测试本身）。
            # kind=wait 是无参「等时钟同步」路径：未同步环境会一直等到 C 侧 300s 上限，
            # 测试用 3s 主动中断，期望 rc=124（正常等待中）或 0/1（恰好达成同步）。
            for spec in ":wait" "-t 1:valid" "--timeout 1:valid" \
                        "-t 0:invalid" "-t abc:invalid" "-t 429496729:invalid" \
                        "-t 1 extra:invalid" "-x 1:invalid"; do
                args="${spec%:*}"; kind="${spec##*:}"
                tmo=10; [ "$kind" = "wait" ] && tmo=3
                # shellcheck disable=SC2086
                out=$(timeout "$tmo" "$ASAN_BIN" $args 2>&1); rc=$?
                if echo "$out" | grep -qE 'ERROR: AddressSanitizer|runtime error:'; then
                    fail "ASan/UBSan 报错: 参数 [$args] $out"
                elif [ "$kind" = "wait" ]; then
                    if [ "$rc" != "124" ] && [ "$rc" != "0" ] && [ "$rc" != "1" ]; then
                        fail "ASan/UBSan: 无参等待路径异常 rc=$rc $out"
                    fi
                elif [ "$rc" -eq 124 ]; then
                    fail "ASan/UBSan: 参数 [$args] 超时(疑似死循环)"
                elif [ "$kind" = "invalid" ] && [ "$rc" != "2" ]; then
                    fail "ASan/UBSan: 非法参数 [$args] 期望 rc=2 实际 rc=$rc"
                elif [ "$kind" = "valid" ] && [ "$rc" != "0" ] && [ "$rc" != "1" ] && [ "$rc" != "2" ]; then
                    fail "ASan/UBSan: 合法参数 [$args] 期望 rc∈{0,1,2} 实际 rc=$rc"
                fi
            done
            note "ASan+UBSan ok (8 组参数, 退出码不绑定时钟同步状态)"
        else
            fail "ASan 构建失败"
        fi
        rm -f "$ASAN_BIN"
    else SKIP=$((SKIP + 1)); note "gcc 未安装，跳过 ASan"; fi
    if have aarch64-linux-gnu-gcc && have qemu-aarch64; then
        AARCH_LOG=$(mktemp)
        if bash scripts/asan-aarch64.sh >"$AARCH_LOG" 2>&1; then
            note "ASan+UBSan aarch64 cross+qemu ok (8 组参数)"
            rm -f "$AARCH_LOG"
        else
            fail "aarch64 ASan+UBSan 失败: $(cat "$AARCH_LOG")"
            rm -f "$AARCH_LOG"
        fi
    else
        SKIP=$((SKIP + 1)); note "aarch64-linux-gnu-gcc/qemu-aarch64 未安装，跳过交叉 ASan"
    fi
fi
if [ -n "$C_PLUGIN_FILES" ]; then
    if have cppcheck; then
        cppcheck --enable=all --inconclusive --inline-suppr --std=c11 --language=c \
            --suppress=missingIncludeSystem --suppress=checkersReport \
            -Ipackages/audio/alsa-plugins-vsurround/src -q $C_PLUGIN_FILES 2>&1 \
            | grep -v '^$' && fail "cppcheck: vsurround plugin" || true
        note "cppcheck (vsurround) ok"
    else SKIP=$((SKIP + 1)); note "cppcheck 未安装，跳过 vsurround"; fi
    if have clang-tidy; then
        for f in $C_PLUGIN_FILES; do
            # host 测试仅用常量格式串向 stderr 打印诊断；LLVM 18 的 clang-analyzer
            # 对 fprintf 的 insecureAPI 告警与旧版工具链口径不同，仅对测试文件豁免该项，
            # 生产插件源文件仍保持全量 clang-tidy 检查。
            TIDY_CHECKS=""
            case "$f" in
                */tests/*) TIDY_CHECKS="-checks=-clang-analyzer-security.insecureAPI.DeprecatedOrUnsafeBufferHandling" ;;
            esac
            clang-tidy "$f" --quiet $TIDY_CHECKS -- \
                -std=gnu11 -Wall -Wextra \
                -Ipackages/audio/alsa-plugins-vsurround/src \
                -isystem /usr/lib/gcc/x86_64-linux-gnu/11/include \
                -isystem /usr/include/x86_64-linux-gnu \
                2>&1 | grep -E 'warning:|error:' && fail "clang-tidy: $f" || true
        done
        note "clang-tidy (vsurround) ok"
    else SKIP=$((SKIP + 1)); note "clang-tidy 未安装，跳过 vsurround"; fi
    if have gcc && [ -f /usr/include/alsa/asoundlib.h ]; then
        VSR_LOG=$(mktemp)
        if sh packages/audio/alsa-plugins-vsurround/tests/run_host_tests.sh >"$VSR_LOG" 2>&1; then
            note "vsurround ASan+UBSan host tests ok"
        else
            fail "vsurround ASan+UBSan host tests 失败: $(tail -5 "$VSR_LOG")"
        fi
        rm -f "$VSR_LOG"
    else SKIP=$((SKIP + 1)); note "gcc/ALSA headers 未安装，跳过 vsurround ASan"; fi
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