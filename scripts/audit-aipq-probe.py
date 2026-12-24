#!/usr/bin/env python3
"""AI PQ 探测/应用 fixture 基准（可复现，无真机依赖）。

模拟 6 种 sysfs 节点组合，检查 aipq-engine.sh 的分级结论、--apply 退出码与写入结果。
pq_data 是 write-only 节点，基准用 `sh -x` 追踪 25 场景全量写入（53 个非零单元）。
真机画面效果/节点真实权限仍需上机验证。

用法: python3 scripts/audit-aipq-probe.py [--json]
退出码 0 表示所有场景符合预期。
"""

import argparse
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Dict, List

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "packages/addons/script/dune-features/scripts/aipq-engine.sh"

NODES = {
    "policy": "sys/module/amvideo/parameters/aipq_set_policy",
    "pq_default": "sys/class/video/pq_default",
    "pq_data": "sys/class/video/pq_data",
    "scenes": "sys/class/video/cur_ai_scenes",
    "aipq_sp": "sys/class/video/cur_aipq_sp",
    "aipq_en": "sys/module/am_vecm/parameters/aipq_en",
}

TABLE = """0 0 50 20 20 0 0 0 0 0
70 0 0 0 20 0 0 0 0 0
0 0 0 20 30 0 0 0 0 0
0 0 0 50 0 4 0 0 0 0
0 60 0 40 20 0 0 0 0 0
0 0 0 0 0 6 0 0 0 0
0 0 0 40 0 2 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 70 0 0 0 0 0
0 0 0 100 70 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 80 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 80 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0
0 0 0 100 30 0 0 0 0 0"""


def run(script, root, args):
    env = dict(os.environ, SYSROOT=str(root))
    p = subprocess.run(
        ["sh", "-x", str(script)] + args,
        env=env,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        check=False,
    )
    return p.returncode, p.stdout


def _make_readonly(path):
    """把节点模拟成"可读但不可写"。

    早期实现用 chmod 0444，但 root 的 [ -w ] 对 0444 仍返回真（root 绕过权限位），
    导致探针把只读节点误判为可写、走错分支。改用 immutable 属性（chattr +i）：
    即使 root 也写不进去，而读取不受影响，与真机"节点可读但写入被内核拒绝"的
    语义一致。
    """
    try:
        subprocess.run(
            ["chattr", "+i", str(path)],
            check=True,
            capture_output=True,
        )
        return True
    except (subprocess.CalledProcessError, FileNotFoundError, OSError):
        # 文件系统不支持 immutable（如某些 overlay/tmpfs）：退化为 chmod，
        # 非 root 环境仍有效，root 环境下该模拟会失真（由用例断言负责暴露）。
        try:
            path.chmod(stat.S_IRUSR | stat.S_IRGRP | stat.S_IROTH)
        except OSError:
            pass
        return False


def _make_writable(path):
    """解除 immutable，使临时目录可被 shutil.rmtree 清理。"""
    try:
        subprocess.run(
            ["chattr", "-i", str(path)],
            check=False,
            capture_output=True,
        )
    except (FileNotFoundError, OSError):
        pass


# 记录各临时根目录下的 immutable 节点，清理时先解除（id(root) 作为键）。
_READONLY_PATHS: Dict[int, List[Path]] = {}


def make_root(spec):
    root = Path(tempfile.mkdtemp(prefix="aipq-bench-"))
    _readonly_paths = []
    for name, value in spec.items():
        if name not in NODES:
            continue
        path = root / NODES[name]
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(value, encoding="utf-8")
    for name in ("scenes", "aipq_sp"):
        if name in spec:
            (root / NODES[name]).chmod(stat.S_IRUSR | stat.S_IRGRP | stat.S_IROTH)
    if "pq_default_ro" in spec:
        if _make_readonly(root / NODES["pq_default"]):
            _readonly_paths.append(root / NODES["pq_default"])
    if "policy_ro" in spec:
        if _make_readonly(root / NODES["policy"]):
            _readonly_paths.append(root / NODES["policy"])
    _READONLY_PATHS[id(root)] = _readonly_paths
    return root


def cleanup_root(root):
    """清理临时目录：先解除 immutable，否则 rmtree 会失败。"""
    for path in _READONLY_PATHS.pop(id(root), []):
        _make_writable(path)
    shutil.rmtree(root, ignore_errors=True)


def read(root, key):
    return (root / NODES[key]).read_text(encoding="utf-8", errors="replace").strip()


def expected_table(scale):
    out = []
    for scene, line in enumerate(TABLE.splitlines()):
        for idx, tok in enumerate(line.split()):
            v = int(tok)
            if v == 0:
                continue
            sv = min(int((v * scale + 50) / 100), 100)
            if sv == 0:
                sv = 1
            out.append("%d %d %d" % (scene, idx, sv))
    return out


def traced_pq_lines(out):
    prefix = "+ printf 1 %s\\n "
    return [ln[len(prefix) :].strip() for ln in out.splitlines() if ln.startswith(prefix)]


def scenario(name, spec, probe_expect, apply_args, apply_rc, post_check):
    root = make_root(spec)
    try:
        prc, pout = run(SCRIPT, root, ["--probe"])
        ok_probe = prc == 0 and all(n in pout for n in probe_expect)
        arc, aout = run(SCRIPT, root, apply_args)
        ok_apply = arc == apply_rc
        ok_post, post_msg = post_check(root, aout) if post_check else (True, "")
        return {
            "name": name,
            "ok": ok_probe and ok_apply and ok_post,
            "probe_rc": prc,
            "probe_ok": ok_probe,
            "apply_rc": arc,
            "apply_ok": ok_apply,
            "post_ok": ok_post,
            "post": post_msg,
            "probe_tail": pout.strip().splitlines()[-3:],
        }
    finally:
        cleanup_root(root)


def scenario_off_restore(base_full, partial):
    """连续 apply：验证 off 还原默认表与 pq_base 基准不丢失。"""
    results = []

    # A. full: middle -> off，应还原 pq_data 53 项与策略/位图
    root = make_root(dict(base_full))
    try:
        r1, _ = run(SCRIPT, root, ["--preset", "middle", "--apply"])
        r2, o2 = run(SCRIPT, root, ["--preset", "off", "--apply"])
        exp = expected_table(100)
        got = traced_pq_lines(o2)
        ok = (
            r1 == 0
            and r2 == 0
            and read(root, "policy") == "0"
            and read(root, "aipq_en") == "0"
            and got == exp
            and read(root, "pq_data") == "1 " + exp[-1]
        )
        results.append(
            {
                "name": "full_middle_then_off",
                "ok": ok,
                "probe_ok": True,
                "apply_rc": r2,
                "post_ok": ok,
                "post": "restore pq_data=%d/%d" % (len(got), len(exp)),
                "probe_tail": [],
            }
        )
    finally:
        cleanup_root(root)

    # B. partial: middle -> off，应从 pq_base 还原 pq_default
    root = make_root(dict(partial))
    try:
        r1, _ = run(SCRIPT, root, ["--preset", "middle", "--apply"])
        r2, _ = run(SCRIPT, root, ["--preset", "off", "--apply"])
        ok = (
            r1 == 0
            and r2 == 0
            and read(root, "policy") == "0"
            and read(root, "aipq_en") == "0"
            and read(root, "pq_default") == "0 0 0 100 30 0 0 0 0 0"
        )
        results.append(
            {
                "name": "partial_middle_then_off",
                "ok": ok,
                "probe_ok": True,
                "apply_rc": r2,
                "post_ok": ok,
                "post": "pq_default=%s" % read(root, "pq_default"),
                "probe_tail": [],
            }
        )
    finally:
        cleanup_root(root)

    # C. 无 pq_base 的旧缩放值：off 应回退内核默认表
    legacy = dict(partial)
    legacy["pq_default"] = "0 0 0 75 23 0 0 0 0 0\n"
    root = make_root(legacy)
    try:
        r2, _ = run(SCRIPT, root, ["--preset", "off", "--apply"])
        val = read(root, "pq_default")
        ok = r2 == 0 and val == "0 0 0 100 30 0 0 0 0 0"
        results.append(
            {
                "name": "off_without_pq_base_fallback",
                "ok": ok,
                "probe_ok": True,
                "apply_rc": r2,
                "post_ok": ok,
                "post": "pq_default=%s" % val,
                "probe_tail": [],
            }
        )
    finally:
        cleanup_root(root)
    return results


def scenario_restore(base_full):
    """R239：重启后节点回默认（policy=0/aipq_en=0/pq_data 空），--restore 应按保存档位重放。"""
    root = make_root(dict(base_full))
    try:
        cfg = root / "storage/.config/aipq/preset"
        cfg.parent.mkdir(parents=True, exist_ok=True)
        cfg.write_text("middle\n", encoding="utf-8")
        rc, out = run(SCRIPT, root, ["--restore"])
        exp = expected_table(75)
        got = traced_pq_lines(out)
        ok = (
            rc == 0
            and read(root, "policy") == "1"
            and read(root, "aipq_en") == "127"
            and got == exp
            and read(root, "pq_data") == "1 " + exp[-1]
        )
        return {
            "name": "restore_middle_after_reboot",
            "ok": ok,
            "probe_ok": True,
            "apply_rc": rc,
            "post_ok": ok,
            "post": "policy=%s aipq_en=%s pq_data=%d/%d"
            % (read(root, "policy"), read(root, "aipq_en"), len(got), len(exp)),
            "probe_tail": [],
        }
    finally:
        cleanup_root(root)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()

    def full_post(root, out):
        errs = []
        if read(root, "policy") != "1":
            errs.append("policy=%r" % read(root, "policy"))
        if read(root, "aipq_en") != "127":
            errs.append("aipq_en=%r" % read(root, "aipq_en"))
        exp = expected_table(50)
        got = traced_pq_lines(out)
        if got != exp:
            errs.append("pq_data writes=%d exp=%d" % (len(got), len(exp)))
        if read(root, "pq_data") != "1 " + exp[-1]:
            errs.append("pq_data last=%r" % read(root, "pq_data"))
        return (not errs), "; ".join(errs) or "policy=1 aipq_en=127 pq_data=53/53"

    def partial_post(root, _out):
        errs = []
        if read(root, "policy") != "1" or read(root, "aipq_en") != "127":
            errs.append("policy/aipq_en")
        if read(root, "pq_default") != "0 0 0 75 23 0 0 0 0 0":
            errs.append("pq_default=%r" % read(root, "pq_default"))
        base = root / "storage/.config/aipq/pq_base"
        if not base.exists() or base.read_text().strip() != "0 0 0 100 30 0 0 0 0 0":
            errs.append("pq_base missing")
        return (not errs), "; ".join(errs) or "pq_default=0 0 0 75 23 0 0 0 0 0"

    def no_change(*_a):
        return True, "no write expected"

    base_full = {
        "policy": "0\n",
        "pq_default": "0 0 0 100 30 0 0 0 0 0\n",
        "pq_data": "",
        "scenes": "0\n",
        "aipq_sp": "0\n",
        "aipq_en": "0\n",
    }
    partial = {
        "policy": "0\n",
        "pq_default": "0 0 0 100 30 0 0 0 0 0\n",
        "scenes": "0\n",
        "aipq_sp": "0\n",
        "aipq_en": "0\n",
    }
    # "只读诊断节点" 场景：按真机内核语义构造 —— 只有 0444 的场景识别诊断节点存在
    # （cur_ai_scenes / cur_aipq_sp），可写节点（policy 0664 / pq_default 0664 /
    # pq_data write-only）全部缺失。
    # 早期版本这里给 pq_default 加 chmod 0444 来模拟只读，但 root 的 [ -w ] 对 0444
    # 仍返回真（root 绕过权限位），导致探针把 pq_default 误判为可写、走错分支；
    # 且该构造与真机内核权限（pq_default 恒为 0664）本就不符。改为按内核语义构造。
    diag = {
        "scenes": "0\n",
        "aipq_sp": "0\n",
    }
    cases = [
        (
            "full_apply_low",
            base_full,
            ["内核核心节点: 5/5", "AI PQ 引擎可用（策略 + 25 场景 pq_data 表可写）"],
            ["--preset", "low", "--apply"],
            0,
            full_post,
        ),
        (
            "partial_default_apply_middle",
            partial,
            [
                "内核核心节点: 4/5",
                "AI PQ 引擎部分可用（仅默认场景 pq_default 可写，识别场景不缩放）",
            ],
            ["--preset", "middle", "--apply"],
            0,
            partial_post,
        ),
        (
            "diag_only_apply_high",
            diag,
            ["仅只读诊断节点存在，无法应用档位"],
            ["--preset", "high", "--apply"],
            1,
            no_change,
        ),
        (
            "empty_apply_high",
            {},
            ["当前内核无 AI PQ 节点，档位仅保存偏好"],
            ["--preset", "high", "--apply"],
            1,
            no_change,
        ),
        (
            "incomplete_policy_only",
            {"policy": "0\n"},
            ["AI PQ 节点不完整（缺策略或 PQ 表可写节点），无法完整应用档位"],
            ["--preset", "high", "--apply"],
            1,
            no_change,
        ),
        (
            # 策略节点存在但不可写（真机内核拒绝写入的场景）：
            # 探针应判为"节点不完整"，apply 应失败并明确报"写入失败（权限/只读）"。
            "policy_readonly_apply_high",
            {
                "policy": "0\n",
                "pq_default": "0 0 0 100 30 0 0 0 0 0\n",
                "policy_ro": True,
            },
            ["AI PQ 节点不完整（缺策略或 PQ 表可写节点），无法完整应用档位"],
            ["--preset", "high", "--apply"],
            1,
            lambda r, o: (
                "写入 aipq_set_policy 失败（权限/只读）" in o,
                (
                    "policy 写入被拒"
                    if "写入 aipq_set_policy 失败（权限/只读）" in o
                    else "未见写入失败提示"
                ),
            ),
        ),
        (
            "no_optional_aipq_en",
            {k: v for k, v in base_full.items() if k != "aipq_en"},
            ["内核核心节点: 5/5", "AI PQ 引擎可用（策略 + 25 场景 pq_data 表可写）"],
            ["--preset", "high", "--apply"],
            0,
            lambda r, o: (read(r, "policy") == "1", "policy=%s" % read(r, "policy")),
        ),
    ]
    results = [scenario(n, s, pe, a, rc, pc) for n, s, pe, a, rc, pc in cases]
    results += scenario_off_restore(base_full, partial)
    results.append(scenario_restore(base_full))
    passed = sum(1 for r in results if r["ok"])
    report = {
        "script": str(SCRIPT),
        "cases": results,
        "summary": {
            "total": len(results),
            "passed": passed,
            "accuracy": round(100.0 * passed / len(results), 1),
            "note": "fixture 基准；真机画面效果/节点真实权限仍需上机验证",
        },
    }
    if args.json:
        print(json.dumps(report, ensure_ascii=False, indent=2))
    else:
        for r in results:
            print(("PASS" if r["ok"] else "FAIL"), r["name"], r["post"])
            if not r["ok"]:
                print(
                    "   probe_ok=%s apply_rc=%s post_ok=%s"
                    % (r["probe_ok"], r["apply_rc"], r["post_ok"])
                )
        print(
            "accuracy: %d/%d = %.1f%% (fixture)"
            % (passed, len(results), report["summary"]["accuracy"])
        )
    sys.exit(0 if passed == len(results) else 1)


if __name__ == "__main__":
    main()
