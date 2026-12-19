#!/bin/bash
# 自研 C 代码 aarch64 交叉编译 ASan+UBSan 检测（qemu-aarch64 用户态运行）。
# 与 scripts/lint.sh 中的 host ASan+UBSan 使用同一组参数矩阵与期望退出码。
# 依赖：aarch64-linux-gnu-gcc、qemu-aarch64、arm64 sysroot（Ubuntu gcc-aarch64-linux-gnu）。
# 注意：qemu 用户态下 LeakSanitizer 依赖 ptrace，无法工作，故 detect_leaks=0；内存越界/UBSan 仍启用。
# 注意：qemu-user 下动态 libasan 的 PLT/intercept 机制与 qemu 地址空间冲突，会在 ASan 初始化阶段
#       段错误（连最小 hello 程序也复现，与被测源码无关）。必须静态链接 sanitizer 运行时
#       （-static-libasan -static-libubsan）才能在此环境运行；已实测 8 组参数全通过。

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

BIN=$(mktemp)
cleanup() { rm -f "$BIN"; }
trap cleanup EXIT

# shellcheck disable=SC2086
if ! "$CROSS_CC" -std=c11 -O1 -g -fsanitize=address,undefined \
        -fno-omit-frame-pointer -static-libasan -static-libubsan \
        -Wall -Wextra -o "$BIN" $C_FILES; then
    echo "FAIL aarch64 ASan 构建失败"
    exit 1
fi

FAIL=0
# 与 scripts/lint.sh host ASan 相同的 8 组参数与判定口径：
# 合法参数接受 0/1/2（退出码随 qemu 内时钟同步状态变化），非法参数必须 2；
# 用 timeout 包裹防死循环；关键判据是「无 sanitizer 报错 + 不卡死」。
for spec in ":wait" "-t 1:valid" "--timeout 1:valid" \
            "-t 0:invalid" "-t abc:invalid" "-t 429496729:invalid" \
            "-t 1 extra:invalid" "-x 1:invalid"; do
    args="${spec%:*}"; kind="${spec##*:}"
    tmo=10; [ "$kind" = "wait" ] && tmo=3
    # shellcheck disable=SC2086
    out=$(ASAN_OPTIONS=detect_leaks=0:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
        timeout "$tmo" "$QEMU" -L "$SYSROOT" "$BIN" $args 2>&1); rc=$?
    if echo "$out" | grep -qE 'ERROR: AddressSanitizer|runtime error:'; then
        echo "FAIL aarch64 ASan/UBSan 报错: 参数 [$args] $out"
        FAIL=$((FAIL + 1))
    elif [ "$kind" = "wait" ]; then
        if [ "$rc" != "124" ] && [ "$rc" != "0" ] && [ "$rc" != "1" ]; then
            echo "FAIL aarch64 ASan/UBSan: 无参等待路径异常 rc=$rc $out"
            FAIL=$((FAIL + 1))
        fi
    elif [ "$rc" -eq 124 ]; then
        echo "FAIL aarch64 ASan/UBSan: 参数 [$args] 超时(疑似死循环)"
        FAIL=$((FAIL + 1))
    elif [ "$kind" = "invalid" ] && [ "$rc" != "2" ]; then
        echo "FAIL aarch64 ASan/UBSan: 非法参数 [$args] 期望 rc=2 实际 rc=$rc"
        FAIL=$((FAIL + 1))
    elif [ "$kind" = "valid" ] && [ "$rc" != "0" ] && [ "$rc" != "1" ] && [ "$rc" != "2" ]; then
        echo "FAIL aarch64 ASan/UBSan: 合法参数 [$args] 期望 rc∈{0,1,2} 实际 rc=$rc"
        FAIL=$((FAIL + 1))
    fi
done

if [ "$FAIL" -eq 0 ]; then
    echo "PASS aarch64 ASan+UBSan (8 组参数)"
    exit 0
fi
exit 1
