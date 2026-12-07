#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""逐包比对当前 CoreELEC-cpm 与 avdvplus R10(coreelec-21-cpm) 的第三方库版本。

基准 = avdvplus R10 (21.3 Omega, commit 55282781) —— 与已解包镜像 BUILD_ID 一致。
当前 = CoreELEC-cpm (工作源码树, CE22/22.0)。

产出：cache/compare-avdvplus.csv（逐包新旧版本 + 状态）+ 打印摘要。
只比对、不修改任何 package.mk。

用法：
    python3.11 scripts/compare-avdvplus.py [--src /tmp/avdvplus-src]
"""
import argparse
import csv
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CUR = ROOT / "CoreELEC-cpm"
CACHE = ROOT / "cache"
OUT = CACHE / "compare-avdvplus.csv"

FIELDS = [
    "rel", "cur_version", "r10_version", "cur_sha", "r10_sha",
    "state", "cur_risk", "r10_exists", "cur_exists",
]


def read_field(txt: str, key: str) -> str:
    m = re.search(rf"^{key}=\"?([^\"\s#]*)\"?", txt, re.M)
    return m.group(1) if m else ""


def version_key(v: str) -> tuple:
    """把版本号转成可比较的 key；非数字版本返回 None 语义。"""
    if not v:
        return ()
    parts = re.findall(r"\d+", v)
    return tuple(int(x) for x in parts)


def is_semver(v: str) -> bool:
    """纯语义版本号（可跨树比较）；hash/tag 变体不算。"""
    return bool(v) and bool(re.fullmatch(r"\d+(\.\d+){0,4}[a-zA-Z]?", v))


def compare_status(cur: str, r10: str) -> str:
    if not cur and not r10:
        return "both-empty"
    if not r10:
        return "r10-missing"
    if not cur:
        return "cur-missing"
    if cur == r10:
        return "same"
    # 只有两边都是语义版本号才做数字比较；否则标记 hash-vs-ver 不可比
    if is_semver(cur) and is_semver(r10):
        ck, rk = version_key(cur), version_key(r10)
        if ck > rk:
            return "cur-newer"
        if ck < rk:
            return "cur-older"
        return "same"
    return "different"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default="/tmp/avdvplus-src")
    args = ap.parse_args()
    R10 = Path(args.src)

    if not R10.exists():
        print(f"错误：基准源码不存在 {R10}", file=sys.stderr)
        print("请先: git clone --depth 1 -b coreelec-21-cpm "
              "https://ghfast.top/https://github.com/avdvplus/CoreELEC.git /tmp/avdvplus-src")
        sys.exit(1)

    # 读取分级
    import csv as _csv
    risk_map = {}
    inv = CACHE / "lib-inventory.csv"
    if inv.exists():
        for r in _csv.DictReader(inv.open(encoding="utf-8-sig")):
            risk_map[r["path"]] = r["risk"]

    # 收集两边所有 package.mk 的相对路径
    cur_files = {str(p.relative_to(CUR)) for p in CUR.rglob("package.mk")}
    r10_files = {str(p.relative_to(R10)) for p in R10.rglob("package.mk")}
    all_rel = sorted(cur_files | r10_files)

    rows = []
    for rel in all_rel:
        cp, rp = CUR / rel, R10 / rel
        ct = cp.read_text(errors="ignore") if cp.exists() else ""
        rt = rp.read_text(errors="ignore") if rp.exists() else ""
        cv = read_field(ct, "PKG_VERSION")
        rv = read_field(rt, "PKG_VERSION")
        rows.append({
            "rel": rel,
            "cur_version": cv,
            "r10_version": rv,
            "cur_sha": read_field(ct, "PKG_SHA256"),
            "r10_sha": read_field(rt, "PKG_SHA256"),
            "state": compare_status(cv, rv),
            "cur_risk": risk_map.get(rel, "n/a"),
            "r10_exists": "yes" if rp.exists() else "no",
            "cur_exists": "yes" if cp.exists() else "no",
        })

    CACHE.mkdir(exist_ok=True)
    with OUT.open("w", newline="", encoding="utf-8-sig") as f:
        w = csv.DictWriter(f, fieldnames=FIELDS)
        w.writeheader()
        w.writerows(rows)

    # 只对两边都存在的包统计有意义的版本差异
    both = [r for r in rows if r["r10_exists"] == "yes" and r["cur_exists"] == "yes"]
    diff = [r for r in both if r["state"] in ("cur-newer", "cur-older", "different")]
    print(f"基准: avdvplus R10 (21.3 Omega, {R10})")
    print(f"当前: CoreELEC-cpm (CE22/22.0, {CUR})")
    print(f"\n全部 package.mk 路径并集: {len(all_rel)}")
    print(f"两边都存在: {len(both)}")
    print(f"  版本相同:           {sum(1 for r in both if r['state']=='same')}")
    print(f"  当前更新(cur-newer):{sum(1 for r in both if r['state']=='cur-newer')}")
    print(f"  当前更旧(cur-older):{sum(1 for r in both if r['state']=='cur-older')}")
    print(f"  版本不同(无法比较): {sum(1 for r in both if r['state']=='different')}")
    print(f"  仅当前有(r10-missing): {sum(1 for r in rows if r['state']=='r10-missing')}")
    print(f"  仅R10有(cur-missing):  {sum(1 for r in rows if r['state']=='cur-missing')}")
    print(f"\n已生成: {OUT.relative_to(ROOT)} ({len(rows)} 行)")

    older = [r for r in diff if r["state"] == "cur-older"]
    print(f"\n=== cur-older（两边都是语义版本号、当前确实落后 R10）共 {len(older)} ===")
    for r in older:
        print(f"  [{r['cur_risk']:6s}] {r['rel'].split('/')[-2]:26s} "
              f"{r['cur_version']} -> {r['r10_version']}")


if __name__ == "__main__":
    main()
