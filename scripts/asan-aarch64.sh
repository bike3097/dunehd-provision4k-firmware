#!/bin/bash
# 自研 C 代码 aarch64 交叉编译 ASan+UBSan 检测（qemu-aarch64 用户态运行）。
# 与 scripts/lint.sh 中的 host ASan+UBSan 使用同一组参数矩阵与期望退出码。
# 依赖：aarch64-linux-gnu-gcc、qemu-aarch64、arm64 sysroot（Ubuntu gcc-aarch64-linux-gnu）。
# 注意：qemu 用户态下 LeakSanitizer 依赖 ptrace，无法工作，故 detect_leaks=0；内存越界/UBSan 仍启用。

set -u
cd "$(dirname "$0")/.." || exit 1

CROSS_CC="${CROSS_CC:-aarch64-linux-gnu-gcc}"
QEMU="${QEMU_AARCH64:-qemu-aarch64}"
SYSROOT="${AARCH64_SYSROOT:-/usr/aarch64-linux-gnu}"
SCOPE="scripts/lint-scope.txt"
C_FILES=$(sed -n 's/^c: //p' "$SCOPE")

if ! command -v "$CROSS_CC" >/dev/null 2>&1; then
    echo "SKIP aarch64-linux-gnu-gcc 未安装"
    exit 3
fi
if ! command -v "$QEMU" >/dev/null 2>&1; then
    echo "SKIP qemu-aarch64 未安装"
    exit 3
fi
if [ -z "$C_FILES" ]; then
    echo "SKIP lint-scope 无 C 文件"
    exit 3
fi

BIN=$(mktemp /tmp/asan-aarch64.XXXXXX)
cleanup() { rm -f "$BIN"; }
trap cleanup EXIT

# shellcheck disable=SC2086
if ! "$CROSS_CC" -std=c11 -O1 -g -fsanitize=address,undefined \
        -fno-omit-frame-pointer -Wall -Wextra -o "$BIN" $C_FILES; then
    echo "FAIL aarch64 ASan 构建失败"
    exit 1
fi

FAIL=0
# 与 scripts/lint.sh host ASan 相同的 8 组参数 -> 期望退出码
for pair in ":0" "-t 1:0" "--timeout 1:0" "-t 0:2" "-t abc:2" "-t 429496729:2" "-t 1 extra:2" "-x 1:2"; do
    args="${pair%:*}"; want="${pair##*:}"
    # shellcheck disable=SC2086
    out=$(ASAN_OPTIONS=detect_leaks=0:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
        "$QEMU" -L "$SYSROOT" "$BIN" $args 2>&1); rc=$?
    if echo "$out" | grep -qE 'ERROR: AddressSanitizer|runtime error:'; then
        echo "FAIL aarch64 ASan/UBSan 报错: 参数 [$args] $out"
        FAIL=$((FAIL + 1))
    elif [ "$rc" != "$want" ]; then
        echo "FAIL aarch64 ASan/UBSan: 参数 [$args] 期望 rc=$want 实际 rc=$rc"
        FAIL=$((FAIL + 1))
    fi
done

if [ "$FAIL" -eq 0 ]; then
    echo "PASS aarch64 ASan+UBSan (8 组参数)"
    exit 0
fi
exit 1
