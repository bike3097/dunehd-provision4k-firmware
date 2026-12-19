#!/bin/bash
# 本地 CI 发布门禁：一次跑完 lint / ant / skin_audit / AI PQ 基准 / aarch64 ASan / 冒烟。
# 用法: bash scripts/ci-local.sh
# 日志目录: CI_LOG_DIR（默认自动创建临时目录）
# 退出码: 0 全部 PASS；1 有步骤 FAIL；缺失 ant 时该步记 SKIP 不阻断。

set -u
cd "$(dirname "$0")/.." || exit 1

LOGDIR="${CI_LOG_DIR:-$(mktemp -d)}"
mkdir -p "$LOGDIR" || exit 1
FAIL=0
SKIP=0

run_step() {
    _name="$1"; shift
    "$@" >"$LOGDIR/$_name.log" 2>&1
    _rc=$?
    if [ "$_rc" -eq 3 ]; then
        echo "SKIP $_name（依赖缺失，详见日志: $LOGDIR/$_name.log）"
        SKIP=$((SKIP + 1))
    elif [ "$_rc" -eq 0 ]; then
        echo "PASS $_name"
    else
        echo "FAIL $_name（日志: $LOGDIR/$_name.log）"
        FAIL=$((FAIL + 1))
    fi
}

run_step lint bash scripts/lint.sh -v
run_step aipq-bench python3 scripts/audit-aipq-probe.py
run_step skin-audit python3 packages/mediacenter/kodi-theme-bluray/verify/skin_audit.py \
    --root packages/mediacenter/kodi-theme-bluray
run_step asan-aarch64 bash scripts/asan-aarch64.sh
run_step fastvfs-harness bash tools/fastvfs-harness/build_and_run.sh
run_step fastvfs-builtin bash tools/fastvfs-harness/build_and_run_builtin.sh
run_step emby-r146-tests bash tools/emby-r146/run_tests.sh
run_step compile-check-all bash tools/emby-r146/compile_check_all.sh
run_step compile-check-dvl5 bash tools/emby-r146/compile_check_dvl5.sh
run_step smoke bash scripts/smoke-test-dune

# ant 门禁：有工具链才跑，否则 SKIP（CI 镜像需安装 openjdk-11 + ant）
ANT_BIN="${ANT_BIN:-}"
if [ -z "$ANT_BIN" ] && [ -n "${ANT_HOME:-}" ] && [ -x "$ANT_HOME/bin/ant" ]; then
    ANT_BIN="$ANT_HOME/bin/ant"
fi
if [ -z "$ANT_BIN" ]; then
    ANT_BIN=$(command -v ant || true)
fi
if [ -z "${JAVA_HOME:-}" ] && command -v java >/dev/null 2>&1; then
    JAVA_HOME=$(java -XshowSettings:properties -version 2>&1 |
        sed -n 's/^[[:space:]]*java\.home = //p' | head -1)
fi
if [ -n "$ANT_BIN" ] && [ -n "${JAVA_HOME:-}" ] && [ -d "$JAVA_HOME" ]; then
    run_step ant env JAVA_HOME="$JAVA_HOME" "$ANT_BIN" -f \
        packages/mediacenter/kodi-theme-bluray/verify/build.xml validate audit kdk lint
else
    echo "SKIP ant（未找到 ant / JAVA_HOME）"
    SKIP=$((SKIP + 1))
fi

echo "== CI 本地门禁汇总: FAIL=$FAIL SKIP=$SKIP 日志=$LOGDIR =="
[ "$FAIL" -eq 0 ]
