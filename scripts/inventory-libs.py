#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""盘点 CoreELEC-cpm 全部第三方依赖库包，生成分级清单。

用法：
    python3.11 scripts/inventory-libs.py            # 生成 cache/lib-inventory.csv + summary
    python3.11 scripts/inventory-libs.py --print    # 额外打印分级摘要

分级依据：CoreELEC-cpm/CE22-NG-SYNC-PLAN.md 的 safe/review/hold-back 三桶，
以及 NG_MIGRATION.md / VS10_ENGINE.md 的 4.9 modversions 绑定证据。
只盘点、不修改任何 package.mk。
"""
import csv
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CE = ROOT / "CoreELEC-cpm"
CACHE = ROOT / "cache"
CSV_OUT = CACHE / "lib-inventory.csv"
JSON_OUT = CACHE / "lib-inventory-summary.json"

FIELDS = [
    "path", "name", "version", "version_type", "site", "url",
    "sha256", "risk", "risk_reason", "in_tree",
]

# 锁死：内核/4.9 modversions 绑定/cpm-code 源/品牌与 DV 命脉
LOCKED = [
    ("packages/linux/package.mk", "内核本体(amlogic-4.9)"),
    ("projects/Amlogic-ce/packages/linux/package.mk", "内核本体(amlogic-4.9)"),
    ("media_modules-aml", "cpm-code 硬解模块(4.9 CRC)"),
    ("opentee_linuxdriver", "dovi-loader DV 命脉"),
    ("gpu-aml", "GPU 内核配套"),
    ("opengl-meson", "GPU 内核配套"),
    ("/kodi/package.mk", "Kodi(cpm-code/xbmc 绑定)"),
    ("CoreELEC-settings", "cpm-code 设置插件"),
    ("u-boot", "bootloader"),
    ("aml-dtbtools", "DTB 工具链"),
    ("brcmfmac_sdio-firmware-aml", "4Pro WiFi/BT 固件"),
    ("bl301", "蓝牙固件"),
    ("dovi", "DV 模块"),
    ("libdovi", "DV RPU 库"),
    ("systemd", "CE22-NG-SYNC-PLAN 固定 256.6"),
]

# 需审：计划里 review required 的包族
REVIEW = [
    "/ffmpeg", "ffmpegdirect", "x264", "x265", "dav1d",
    "/mesa", "/glib", "/openssl", "/bluez", "/connman", "/samba",
    "/util-linux", "/cmake", "/python", "/gcc", "/binutils", "/glibc",
    "/llvm", "/curl", "/gnutls", "/libxml2", "/zlib", "/bzip2",
]

# 锁死的精确路径（避免误伤虚拟包）
EXACT_LOCK = {
    "packages/linux/package.mk",
    "projects/Amlogic-ce/packages/linux/package.mk",
}


def version_type(v: str) -> str:
    if not v or v.startswith("@"):
        return "none"
    if re.fullmatch(r"[0-9a-f]{40}", v):
        return "hash40"
    if re.fullmatch(r"[0-9a-f]{7,12}", v):
        return "hash_short"
    if re.fullmatch(r"\d+(\.\d+){0,4}[a-zA-Z]?", v):
        return "semver"
    return "other"


def read_field(txt: str, key: str) -> str:
    m = re.search(rf"^{key}=\"?([^\"\s#]*)\"?", txt, re.M)
    return m.group(1) if m else ""


def classify(rel: str, name: str) -> tuple[str, str]:
    low = rel.lower()
    if rel in EXACT_LOCK:
        return "locked", "内核本体"
    for pat, reason in LOCKED:
        if pat.lower() in low:
            return "locked", reason
    for pat in REVIEW:
        if pat.lower() in low:
            return "review", "CE22-NG-SYNC-PLAN review-required"
    return "safe", ""


def main() -> None:
    rows = []
    for p in sorted(CE.rglob("package.mk")):
        txt = p.read_text(errors="ignore")
        rel = str(p.relative_to(CE))
        name = rel.split("/")[-2] if rel.split("/")[-1] == "package.mk" else rel
        version = read_field(txt, "PKG_VERSION")
        row = {
            "path": rel,
            "name": name if name else read_field(txt, "PKG_NAME"),
            "version": version,
            "version_type": version_type(version),
            "site": read_field(txt, "PKG_SITE"),
            "url": read_field(txt, "PKG_URL"),
            "sha256": read_field(txt, "PKG_SHA256"),
            "risk": "",
            "risk_reason": "",
            "in_tree": "yes" if rel.startswith("projects/") else "packages",
        }
        row["risk"], row["risk_reason"] = classify(rel, row["name"])
        rows.append(row)

    CACHE.mkdir(exist_ok=True)
    with CSV_OUT.open("w", newline="", encoding="utf-8-sig") as f:
        w = csv.DictWriter(f, fieldnames=FIELDS)
        w.writeheader()
        w.writerows(rows)

    summary = {"total": len(rows), "by_risk": {}, "by_version_type": {}}
    for r in rows:
        summary["by_risk"][r["risk"]] = summary["by_risk"].get(r["risk"], 0) + 1
        summary["by_version_type"][r["version_type"]] = (
            summary["by_version_type"].get(r["version_type"], 0) + 1
        )
    # 可批量升级 = safe + semver
    summary["batch_safe_semver"] = sum(
        1 for r in rows if r["risk"] == "safe" and r["version_type"] == "semver"
    )
    JSON_OUT.write_text(json.dumps(summary, indent=2, ensure_ascii=False), encoding="utf-8")

    print(f"已生成: {CSV_OUT.relative_to(ROOT)} ({len(rows)} 行)")
    print(f"已生成: {JSON_OUT.relative_to(ROOT)}")
    print("\n分级统计:")
    for k, v in summary["by_risk"].items():
        print(f"  {k:8s} {v}")
    print("\n版本类型:")
    for k, v in summary["by_version_type"].items():
        print(f"  {k:12s} {v}")
    print(f"\n可批量升级(safe+semver): {summary['batch_safe_semver']}")

    if "--print" in sys.argv:
        print("\n=== safe + semver 清单(前 40) ===")
        for r in rows:
            if r["risk"] == "safe" and r["version_type"] == "semver":
                print(f"  {r['name']:28s} {r['version']:14s} {r['path']}")


if __name__ == "__main__":
    main()
