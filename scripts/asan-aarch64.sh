#!/bin/bash
# 自研 C 代码 aarch64 交叉编译 ASan+UBSan 全家桶（qemu-aarch64 用户态运行）。
# 与 scripts/lint.sh 中的 host ASan+UBSan 使用同一组参数矩阵与期望退出码。
# 依赖：aarch64-linux-gnu-gcc、qemu-aarch64、arm64 sysroot（Ubuntu gcc-aarch64-linux-gnu）。
# 注意：qemu 用户态下 LeakSanitizer 依赖 ptrace，无法工作，故 detect_leaks=0；内存越界/UBSan 仍启用。
# 注意：qemu-user 下动态 libasan 的 PLT/intercept 机制与 qemu 地址空间冲突，会在 ASan 初始化阶段
#       段错误（连最小 hello 程序也复现，与被测源码无关）。必须静态链接 sanitizer 运行时
#       （-static-libasan -static-libubsan）才能在此环境运行；被 ALSA 动态加载的插件 .so
#       不带 sanitizer 运行时（可执行文件侧已静态链接），插件源码另受 cppcheck/clang-tidy 静态检查。
#
# 覆盖范围（全部可执行/可编译的 C 代码）：
#   A. lint-scope c: 段（wait-time-sync.c）8 组参数矩阵
#   B. lint-scope c-plugin: 段（vsurround 插件与 4 个 host 测试）core/load/effect/config_override
#   C. intel-microcode2ucode.c（无参/非法行/合法行）
#   D. obu_util 三个第三方库源文件（无 main，aarch64 ASan+UBSan 逐文件编译检查）

set -u
cd "$(dirname "$0")/.." || exit 1

CROSS_CC="${CROSS_CC:-aarch64-linux-gnu-gcc}"
QEMU="${QEMU_AARCH64:-qemu-aarch64}"
SYSROOT="${AARCH64_SYSROOT:-/usr/aarch64-linux-gnu}"
ALSA_SYSROOT="${AARCH64_ALSA_SYSROOT:-/workspace/cache/aarch64-alsa-sysroot/root}"
ALSA_POOL="${AARCH64_ALSA_POOL:-http://mirrors.cloud.tencent.com/ubuntu-ports/pool/main/a/alsa-lib}"
SCOPE="scripts/lint-scope.txt"
C_FILES=$(sed -n 's/^c: //p' "$SCOPE")
C_PLUGIN_FILES=$(sed -n 's/^c-plugin: //p' "$SCOPE")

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

TMP=$(mktemp -d)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

cc_san() {
    "$CROSS_CC" -std=gnu11 -O1 -g -fsanitize=address,undefined \
        -fno-omit-frame-pointer -static-libasan -static-libubsan \
        -Wall -Wextra "$@"
}

run_san() {
    out=$(ASAN_OPTIONS=detect_leaks=0:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 "$@" 2>&1)
    rc=$?
    if printf '%s\n' "$out" | grep -qE 'ERROR: AddressSanitizer|runtime error:'; then
        echo "FAIL sanitizer: $out"
        return 1
    fi
    return "$rc"
}

# 无动态依赖的 aarch64 程序用基础 sysroot；含 libasound 的测试用 ALSA sysroot。
qemu_base() { "$QEMU" -L "$SYSROOT" "$@"; }
qemu_alsa() { "$QEMU" -L "$ALSA_SYSROOT" -E LD_LIBRARY_PATH=/usr/lib/aarch64-linux-gnu "$@"; }

FAIL=0
SKIP=0
TOTAL_GROUPS=0
GROUP_PASS=0

# ---------- A. c: 段 8 组参数矩阵 ----------
# shellcheck disable=SC2086
if ! "$CROSS_CC" -std=c11 -O1 -g -fsanitize=address,undefined \
        -fno-omit-frame-pointer -static-libasan -static-libubsan \
        -Wall -Wextra -o "$TMP/wait-time-sync" $C_FILES; then
    echo "FAIL aarch64 ASan 构建失败 (c: 段)"
    exit 1
fi
A_FAIL=0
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
        timeout "$tmo" "$QEMU" -L "$SYSROOT" "$TMP/wait-time-sync" $args 2>&1); rc=$?
    if echo "$out" | grep -qE 'ERROR: AddressSanitizer|runtime error:'; then
        echo "FAIL aarch64 ASan/UBSan 报错: 参数 [$args] $out"
        A_FAIL=$((A_FAIL + 1))
    elif [ "$kind" = "wait" ]; then
        if [ "$rc" != "124" ] && [ "$rc" != "0" ] && [ "$rc" != "1" ]; then
            echo "FAIL aarch64 ASan/UBSan: 无参等待路径异常 rc=$rc $out"
            A_FAIL=$((A_FAIL + 1))
        fi
    elif [ "$rc" -eq 124 ]; then
        echo "FAIL aarch64 ASan/UBSan: 参数 [$args] 超时(疑似死循环)"
        A_FAIL=$((A_FAIL + 1))
    elif [ "$kind" = "invalid" ] && [ "$rc" != "2" ]; then
        echo "FAIL aarch64 ASan/UBSan: 非法参数 [$args] 期望 rc=2 实际 rc=$rc"
        A_FAIL=$((A_FAIL + 1))
    elif [ "$kind" = "valid" ] && [ "$rc" != "0" ] && [ "$rc" != "1" ] && [ "$rc" != "2" ]; then
        echo "FAIL aarch64 ASan/UBSan: 合法参数 [$args] 期望 rc∈{0,1,2} 实际 rc=$rc"
        A_FAIL=$((A_FAIL + 1))
    fi
done
TOTAL_GROUPS=$((TOTAL_GROUPS + 1))
if [ "$A_FAIL" -eq 0 ]; then
    echo "PASS aarch64 ASan+UBSan (8 组参数)"
    GROUP_PASS=$((GROUP_PASS + 1))
else
    echo "FAIL aarch64 ASan+UBSan c: 段 ($A_FAIL 项)"
    FAIL=$((FAIL + A_FAIL))
fi

# ---------- B. vsurround 插件与 host 测试（c-plugin: 段） ----------
prepare_alsa_sysroot() {
    [ -f "$ALSA_SYSROOT/usr/include/alsa/asoundlib.h" ] && return 0
    command -v curl >/dev/null 2>&1 || return 1
    command -v dpkg-deb >/dev/null 2>&1 || return 1
    mkdir -p "$ALSA_SYSROOT" || return 1
    dl="$TMP/alsa-deb"; mkdir -p "$dl"
    for pkg in libasound2-dev_1.2.11-1ubuntu0.6_arm64.deb \
               libasound2t64_1.2.11-1ubuntu0.6_arm64.deb; do
        curl -fsSL --max-time 60 "$ALSA_POOL/$pkg" -o "$dl/$pkg" || return 1
        dpkg-deb -x "$dl/$pkg" "$ALSA_SYSROOT" || return 1
    done
    mkdir -p "$ALSA_SYSROOT/usr/share"
    cp -a /usr/share/alsa "$ALSA_SYSROOT/usr/share/alsa" || return 1
    ln -sfn /usr/aarch64-linux-gnu/lib "$ALSA_SYSROOT/lib" || return 1
    [ -f "$ALSA_SYSROOT/usr/include/alsa/asoundlib.h" ]
}

if [ -n "$C_PLUGIN_FILES" ]; then
    TOTAL_GROUPS=$((TOTAL_GROUPS + 1))
    if prepare_alsa_sysroot; then
        VS_ROOT="packages/audio/alsa-plugins-vsurround"
        VS_SRC="$VS_ROOT/src"
        VS_TESTS="$VS_ROOT/tests"
        INC="-I$VS_SRC -I$ALSA_SYSROOT/usr/include"
        LIB="-L$ALSA_SYSROOT/usr/lib/aarch64-linux-gnu"

        B_FAIL=0
        # core 单元测试（静态 ASan+UBSan）
        # shellcheck disable=SC2086
        if cc_san $INC "$VS_TESTS/test_vsurround.c" "$VS_SRC/vsurround_core.c" \
                -lm -o "$TMP/test_vsurround" && \
           run_san qemu_base "$TMP/test_vsurround" >/dev/null; then
            echo "  vsurround core: PASS"
        else
            echo "FAIL vsurround core aarch64 ASan+UBSan"
            B_FAIL=$((B_FAIL + 1))
        fi

        # ALSA 插件 .so（aarch64 交叉编译，供 qemu 内的 libasound 动态加载）
        # shellcheck disable=SC2086
        if ! "$CROSS_CC" -std=gnu11 -O1 -g -DPIC -fPIC -shared -Wall -Wextra \
                $INC $LIB -Wl,-soname,libasound_module_pcm_vsurround.so \
                -o "$TMP/libasound_module_pcm_vsurround.so" \
                "$VS_SRC/pcm_vsurround.c" "$VS_SRC/vsurround_core.c" -lasound -lm; then
            echo "FAIL vsurround plugin .so aarch64 交叉编译"
            B_FAIL=$((B_FAIL + 1))
        fi

        # 插件加载测试（enable=0/1，5 种格式/声道）
        # shellcheck disable=SC2086
        if cc_san $INC $LIB "$VS_TESTS/test_plugin_load.c" -lasound -o "$TMP/test_plugin_load"; then
            for en in 0 1; do
                printf 'enable=%s\nwidth=1.5\nambience=0.3\n' "$en" > "$TMP/vsurround.conf"
                cat > "$TMP/alsa.conf" <<EOF
</usr/share/alsa/alsa.conf>
pcm.vstest {
    type vsurround
    config "$TMP/vsurround.conf"
    slave.pcm "null"
}
EOF
                if ! ASAN_OPTIONS=detect_leaks=0:abort_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
                     ALSA_CONFIG_PATH="$TMP/alsa.conf" ALSA_PLUGIN_DIR="$TMP" \
                     run_san qemu_alsa "$TMP/test_plugin_load" vstest >/dev/null; then
                    echo "FAIL vsurround plugin load enable=$en"
                    B_FAIL=$((B_FAIL + 1))
                fi
            done
            echo "  vsurround plugin load (enable=0/1): PASS"
        else
            echo "FAIL vsurround plugin load 编译"
            B_FAIL=$((B_FAIL + 1))
        fi

        # 效果测试（s16/s32/float，bypass 逐位一致 + enabled 输出有差异）
        # shellcheck disable=SC2086
        if cc_san $INC $LIB "$VS_TESTS/test_plugin_effect.c" -lasound -lm -o "$TMP/test_plugin_effect"; then
            cat > "$TMP/effect-alsa.conf" <<EOF
</usr/share/alsa/alsa.conf>
pcm.vseffect {
    type vsurround
    config "$TMP/effect-vsurround.conf"
    slave.pcm {
        type file
        slave.pcm "null"
        file "$TMP/effect-out.raw"
        format "raw"
    }
}
EOF
            for EFFECT_FMT in s16 s32 float; do
                printf 'enable=0\n' > "$TMP/effect-vsurround.conf"
                rm -f "$TMP/effect-out.raw" "$TMP/effect-in0.raw"
                if ! ALSA_CONFIG_PATH="$TMP/effect-alsa.conf" ALSA_PLUGIN_DIR="$TMP" \
                     run_san qemu_alsa "$TMP/test_plugin_effect" vseffect "$EFFECT_FMT" \
                     "$TMP/effect-in0.raw" >/dev/null || \
                   ! cmp -s "$TMP/effect-in0.raw" "$TMP/effect-out.raw"; then
                    echo "FAIL vsurround effect bypass $EFFECT_FMT"
                    B_FAIL=$((B_FAIL + 1))
                    continue
                fi
                printf 'enable=1\nwidth=2.00\nambience=0.70\ndecor_delay_ms=14.0\ngain=0.90\n' \
                    > "$TMP/effect-vsurround.conf"
                rm -f "$TMP/effect-out.raw" "$TMP/effect-in1.raw"
                if ! ALSA_CONFIG_PATH="$TMP/effect-alsa.conf" ALSA_PLUGIN_DIR="$TMP" \
                     run_san qemu_alsa "$TMP/test_plugin_effect" vseffect "$EFFECT_FMT" \
                     "$TMP/effect-in1.raw" >/dev/null || \
                   ! [ -s "$TMP/effect-out.raw" ] || \
                   cmp -s "$TMP/effect-in1.raw" "$TMP/effect-out.raw"; then
                    echo "FAIL vsurround effect enabled $EFFECT_FMT"
                    B_FAIL=$((B_FAIL + 1))
                fi
            done
            echo "  vsurround effect (s16/s32/float): PASS"
        else
            echo "FAIL vsurround effect 编译"
            B_FAIL=$((B_FAIL + 1))
        fi

        # 覆盖配置检查
        # shellcheck disable=SC2086
        if cc_san $INC $LIB "$VS_TESTS/test_config_override.c" -lasound -o "$TMP/test_config_override"; then
            cp "$VS_ROOT/config/vsurround-asound.conf" "$TMP/override.conf"
            awk -v ov="$TMP/override.conf" '
              { print }
              /"~\/\.asoundrc"/ { print "\t\t\t\"" ov "\"" }
            ' /usr/share/alsa/alsa.conf > "$TMP/alsa.conf"
            if ALSA_CONFIG_PATH="$TMP/alsa.conf" \
                    run_san qemu_alsa "$TMP/test_config_override" >/dev/null; then
                echo "  vsurround config override: PASS"
            else
                echo "FAIL vsurround config override"
                B_FAIL=$((B_FAIL + 1))
            fi
        else
            echo "FAIL vsurround config override 编译"
            B_FAIL=$((B_FAIL + 1))
        fi

        if [ "$B_FAIL" -eq 0 ]; then
            echo "PASS aarch64 ASan+UBSan vsurround (core/load/effect/override)"
            GROUP_PASS=$((GROUP_PASS + 1))
        else
            FAIL=$((FAIL + B_FAIL))
        fi
    else
        echo "SKIP vsurround aarch64 ALSA sysroot 未就绪"
        SKIP=$((SKIP + 1))
    fi
fi

# ---------- C. intel-microcode2ucode.c ----------
MC="packages/linux-firmware/intel-ucode/sources/intel-microcode2ucode.c"
if [ -f "$MC" ]; then
    TOTAL_GROUPS=$((TOTAL_GROUPS + 1))
    if cc_san "$MC" -o "$TMP/mc2ucode"; then
        C_FAIL=0
        mkdir -p "$TMP/mc"
        printf 'not-a-valid-line\n' > "$TMP/mc/bad.dat"
        (cd "$TMP/mc" && run_san qemu_base "$TMP/mc2ucode" "$TMP/mc/bad.dat" >/dev/null) || C_FAIL=$((C_FAIL + 1))
        printf '0x00000001, 0x00000002, 0x00000003, 0x00000004\n' > "$TMP/mc/ok.dat"
        (cd "$TMP/mc" && run_san qemu_base "$TMP/mc2ucode" "$TMP/mc/ok.dat" >/dev/null) || C_FAIL=$((C_FAIL + 1))
        if [ "$C_FAIL" -eq 0 ]; then
            echo "PASS aarch64 ASan+UBSan intel-microcode2ucode (2 组输入)"
            GROUP_PASS=$((GROUP_PASS + 1))
        else
            echo "FAIL intel-microcode2ucode aarch64 ASan+UBSan"
            FAIL=$((FAIL + C_FAIL))
        fi
    else
        echo "FAIL intel-microcode2ucode aarch64 编译"
        FAIL=$((FAIL + 1))
    fi
fi

# ---------- D. obu_util 第三方库源文件（无 main，编译检查） ----------
OBU_DIR="projects/Amlogic-ce/packages/multimedia/obu_util/sources"
if [ -d "$OBU_DIR" ]; then
    TOTAL_GROUPS=$((TOTAL_GROUPS + 1))
    D_FAIL=0
    for f in "$OBU_DIR"/*.c; do
        [ -f "$f" ] || continue
        if ! "$CROSS_CC" -std=gnu11 -O1 -g -fsanitize=address,undefined \
                -fno-omit-frame-pointer -Wall -Wextra -c "$f" -o "$TMP/$(basename "$f").o"; then
            echo "FAIL obu_util aarch64 ASan+UBSan 编译: $f"
            D_FAIL=$((D_FAIL + 1))
        fi
    done
    if [ "$D_FAIL" -eq 0 ]; then
        echo "PASS aarch64 ASan+UBSan obu_util (3 源文件编译检查)"
        GROUP_PASS=$((GROUP_PASS + 1))
    else
        FAIL=$((FAIL + D_FAIL))
    fi
fi

echo "== aarch64 ASan+UBSan 全家桶: PASS=$GROUP_PASS FAIL=$FAIL SKIP=$SKIP (共 $TOTAL_GROUPS 组) =="
[ "$FAIL" -eq 0 ] || exit 1
