#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# [R68/NG] Android super 分区只读读取器（LP 动态分区）
#
# 为什么需要它：4 Pro 的 eMMC 上仍留着 Android 的 `super`（0x64000000 = 1.6 GiB），
# 里面是 dynamic partition 的 system/vendor/product。CoreELEC 默认没有 liblp、
# 也没有 dm-linear 用户态工具，所以这块空间既读不到也用不上。
# 本工具只做只读三件事：解析元数据 → 列逻辑分区 → 用 loop 偏移挂载或整段导出。
#
# 格式依据（全部来自 AOSP platform/system_core/fs_mgr/liblp）：
#   geometry        @ 4096            magic 0x616c4467，备份 @ 8192
#   主元数据 slot n  @ 12288 + n*metadata_max_size
#   备份元数据 slot n @ 12288 + slot_count*metadata_max_size + n*metadata_max_size
#   header magic 0x414C5030，表从 slot 偏移 + header_size 开始
#   extent.target_data 是 super 内的绝对扇区（512B），可直接当 loop 偏移
#
# 用法：
#   android-super.py info
#   android-super.py list
#   android-super.py mount system            # 只读挂到 /storage/super/system
#   android-super.py mount --all             # 所有单段 ext4 分区都挂
#   android-super.py dump vendor /storage/vendor.img
# 环境变量 ANDROID_SUPER_DEVICE 可指定设备节点，默认自动探测。

import fcntl
import hashlib
import os
import struct
import subprocess
import sys

SECTOR = 512
RESERVED = 4096
GEOM_SIZE = 4096
GEOM_MAGIC = 0x616C4467
HEADER_MAGIC = 0x414C5030
DEFAULT_DEST = "/storage/super"

FS_MAGIC = {
    b"\x53\xef": "ext4",  # 0x438
    b"\xe0\xf5\xe1\xe2": "erofs",  # 1024
    b"\x10\x20\xf5\xf2": "f2fs",  # 1024
    b"hsqs": "squashfs",  # 0
}


def die(msg, code=1):
    print("ERROR: " + msg, file=sys.stderr)
    sys.exit(code)


# ---------------- 设备探测 ----------------
def candidates():
    out = []
    env = os.environ.get("ANDROID_SUPER_DEVICE")
    if env:
        out.append(env)
    for p in (
        "/dev/super",
        "/dev/block/super",
        "/dev/block/by-name/super",
        "/dev/disk/by-partlabel/super",
        "/dev/block/mmcblk0p15",
    ):
        out.append(p)
    try:
        for name in os.listdir("/sys/class/block"):
            if name == "super":
                out.extend(["/dev/" + name, "/dev/block/" + name])
    except OSError:
        pass
    try:
        # 显式 encoding：设备上 LANG 可能为空，默认编码会退化成 ASCII，
        # 遇到非 ASCII 内容会 UnicodeDecodeError 直接炸在扫描阶段。
        with open("/proc/partitions", encoding="utf-8", errors="replace") as f:
            for line in f:
                fields = line.split()
                if len(fields) == 4 and fields[3] == "super":
                    out.extend(["/dev/" + fields[3], "/dev/block/" + fields[3]])
    except OSError:
        pass
    return [p for p in out if os.path.exists(p)]


def open_super():
    c = candidates()
    if not c:
        die(
            "找不到 super 分区节点（试过 /dev/super、/dev/block/super、/proc/partitions）。\n"
            "      可用 ANDROID_SUPER_DEVICE=/dev/xxx 指定。"
        )
    return c[0]


# ---------------- 元数据解析 ----------------
def read_at(f, off, n):
    f.seek(off)
    d = f.read(n)
    if len(d) != n:
        die("短读：offset=%d want=%d got=%d" % (off, n, len(d)))
    return d


def parse_geometry(f):
    for off in (RESERVED, RESERVED + GEOM_SIZE):
        raw = read_at(f, off, GEOM_SIZE)
        magic, size = struct.unpack_from("<II", raw, 0)
        if magic != GEOM_MAGIC:
            continue
        chk = raw[8:40]
        zeroed = raw[:8] + b"\x00" * 32 + raw[40:size]
        if hashlib.sha256(zeroed[:size]).digest() == chk:
            max_size, slots = struct.unpack_from("<II", raw, 40)
            return {
                "offset": off,
                "metadata_max_size": max_size,
                "metadata_slot_count": slots,
                "raw": raw,
            }
    die("geometry 校验失败（不是 LP 动态分区，或分区已被清空）")


def parse_slot(f, geom, slot, backup):
    base = RESERVED + GEOM_SIZE * 2 + geom["metadata_max_size"] * slot
    if backup:
        base += geom["metadata_max_size"] * geom["metadata_slot_count"]
    hdr = read_at(f, base, 256)
    magic, major, minor, hsize = struct.unpack_from("<IHHI", hdr, 0)
    if magic != HEADER_MAGIC:
        return None
    hchk = hdr[12:44]
    zeroed = hdr[:12] + b"\x00" * 32 + hdr[44:hsize]
    if hashlib.sha256(zeroed).digest() != hchk:
        return None
    tables_size = struct.unpack_from("<I", hdr, 44)[0]
    tchk = hdr[48:80]
    tables = read_at(f, base + hsize, tables_size)
    if hashlib.sha256(tables).digest() != tchk:
        return None
    desc = {}
    for name, off in (("partitions", 80), ("extents", 92), ("groups", 104), ("block_devices", 116)):
        desc[name] = struct.unpack_from("<III", hdr, off)
    return {
        "base": base,
        "version": (major, minor),
        "header_size": hsize,
        "tables": tables,
        "desc": desc,
        "backup": backup,
        "slot": slot,
    }


def table(meta, name, want_entry):
    off, num, esize = meta["desc"][name]
    if esize < want_entry:
        die("表 %s 的 entry_size=%d 小于预期 %d" % (name, esize, want_entry))
    return [
        meta["tables"][off + i * esize : off + (i + 1) * esize][:want_entry] for i in range(num)
    ]


def parse_meta(f):
    geom = parse_geometry(f)
    found = []
    for slot in range(min(geom["metadata_slot_count"], 4)):
        for backup in (False, True):
            m = parse_slot(f, geom, slot, backup)
            if m:
                found.append(m)
    if not found:
        die("两套元数据都校验失败（分区可能被擦除或不是 LP 格式）")
    meta = found[0]
    meta["_valid"] = found
    parts = []
    exts = []
    bdevs = table(meta, "block_devices", 64)
    for e in table(meta, "extents", 24):
        nsec, ttype, tdata, tsrc = struct.unpack("<QIQI", e)
        exts.append(
            {"num_sectors": nsec, "target_type": ttype, "target_data": tdata, "target_source": tsrc}
        )
    for p in table(meta, "partitions", 52):
        name = p[:36].split(b"\x00")[0].decode("ascii", "replace")
        attr, first, num, grp = struct.unpack_from("<IIII", p, 36)
        parts.append(
            {
                "name": name,
                "attributes": attr,
                "first": first,
                "count": num,
                "group": grp,
                "extents": exts[first : first + num],
            }
        )
    meta["_parts"] = parts
    meta["_geom"] = geom
    meta["_bdev"] = bdevs[0] if bdevs else None
    return meta


def fs_type(f, lba):
    try:
        f.seek(lba * SECTOR)
        head = f.read(1100)
    except OSError:
        return "?"
    if len(head) >= 1082 and head[1080:1082] == b"\x53\xef":
        return "ext4"
    if len(head) >= 1028:
        kind = FS_MAGIC.get(head[1024:1028])
        if kind in ("erofs", "f2fs"):
            return kind
    if head[:4] == b"hsqs":
        return "squashfs"
    return "unknown"


# ---------------- 挂载 / 导出 ----------------
def mount_ro(dev, lba_off, sizelimit, target, fstype):
    try:
        os.makedirs(target, exist_ok=True)
    except OSError as e:
        print("SKIP %s: 建目录失败（%s）" % (target, e.strerror))
        return None

    try:
        ctl = os.open("/dev/loop-control", os.O_RDWR)
    except OSError as e:
        print("SKIP %s: 打不开 /dev/loop-control（%s）" % (target, e.strerror))
        return None
    num = fcntl.ioctl(ctl, 0x4C82)  # LOOP_CTL_GET_FREE
    os.close(ctl)
    loop = "/dev/loop%d" % num
    try:
        lfd = os.open(loop, os.O_RDWR)
        fd = os.open(dev, os.O_RDONLY)
    except OSError as e:
        print("SKIP %s: 打开 %s 失败（%s）" % (target, loop, e.strerror))
        return None
    try:
        fcntl.ioctl(lfd, 0x4C00, fd)  # LOOP_SET_FD
        info = struct.pack(
            "<QQQQQIIII64s64s32s2Q",
            0,
            0,
            0,
            lba_off * SECTOR,
            sizelimit * SECTOR,
            0,
            0,
            0,
            0,
            b"",
            b"",
            b"",
            0,
            0,
        )
        fcntl.ioctl(lfd, 0x4C04, info)  # LOOP_SET_STATUS64
    finally:
        os.close(fd)
        os.close(lfd)

    opts = "ro"
    if fstype == "ext4":
        opts = "ro,noload"
    rc = subprocess.call(
        ["mount", "-t", fstype, "-o", opts, loop, target],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.STDOUT,
    )
    if rc != 0:
        # 挂不上就回收 loop，避免留下垃圾
        try:
            lfd = os.open(loop, os.O_RDWR)
            fcntl.ioctl(lfd, 0x4C01, 0)  # LOOP_CLR_FD
            os.close(lfd)
        except OSError:
            pass
        return None
    return loop


def dump(dev, part, out_path):
    total = 0
    with open(dev, "rb") as src, open(out_path, "wb") as dst:
        for e in part["extents"]:
            if e["target_type"] != 0:
                die(
                    "分区 %s 含非 linear extent（type=%d），无法顺序导出"
                    % (part["name"], e["target_type"])
                )
            src.seek(e["target_data"] * SECTOR)
            left = e["num_sectors"] * SECTOR
            while left > 0:
                chunk = src.read(min(left, 8 << 20))
                if not chunk:
                    break
                dst.write(chunk)
                left -= len(chunk)
                total += len(chunk)
    print("OK: %s -> %s (%d bytes)" % (part["name"], out_path, total))


# ---------------- CLI ----------------
def main():
    dev = open_super()
    with open(dev, "rb") as f:
        meta = parse_meta(f)
        geom = meta["_geom"]
        print("device : %s" % dev)
        print(
            "geometry: offset=%d max_size=%d slots=%d"
            % (geom["offset"], geom["metadata_max_size"], geom["metadata_slot_count"])
        )
        valid = ", ".join(
            "slot%d%s(hdr v%d.%d)"
            % (m["slot"], "(backup)" if m["backup"] else "", m["version"][0], m["version"][1])
            for m in meta["_valid"]
        )
        print("valid   : %s" % valid)
        if meta["_bdev"]:
            first_logical = struct.unpack_from("<Q", meta["_bdev"], 0)[0]
            print(
                "first_logical_sector: %d (%.1f MiB)"
                % (first_logical, first_logical * SECTOR / 1048576.0)
            )

        cmd = sys.argv[1] if len(sys.argv) > 1 else "list"
        if cmd == "list":
            print("\n%-12s %-6s %-10s %-8s %s" % ("name", "size", "extents", "fs", "offset(MiB)"))
            for p in meta["_parts"]:
                sectors = sum(e["num_sectors"] for e in p["extents"])
                fs = fs_type(f, p["extents"][0]["target_data"]) if p["extents"] else "?"
                print(
                    "%-12s %-6.1f %-10d %-8s %s"
                    % (
                        p["name"],
                        sectors * SECTOR / 1048576.0,
                        len(p["extents"]),
                        fs,
                        ", ".join(
                            "%.1f" % (e["target_data"] * SECTOR / 1048576.0) for e in p["extents"]
                        ),
                    )
                )
            return 0

        if cmd == "info":
            for p in meta["_parts"]:
                print("%s: %d extents" % (p["name"], len(p["extents"])))
            return 0

        if cmd == "dump":
            if len(sys.argv) < 3:
                die("用法: android-super.py dump <name> <输出文件>")
            name = sys.argv[2]
            out = sys.argv[3] if len(sys.argv) > 3 else "/storage/%s.img" % name
            part = next((p for p in meta["_parts"] if p["name"] == name), None)
            if not part:
                die(
                    "没有名为 %s 的逻辑分区（现有：%s）"
                    % (name, ", ".join(p["name"] for p in meta["_parts"]))
                )
            return dump(dev, part, out)

        if cmd == "mount":
            want_all = "--all" in sys.argv
            names = [a for a in sys.argv[2:] if not a.startswith("--")]
            dest = DEFAULT_DEST
            for i, a in enumerate(sys.argv):
                if a == "--dest" and i + 1 < len(sys.argv):
                    dest = sys.argv[i + 1]
            targets = [p for p in meta["_parts"] if want_all or p["name"] in names]
            if not targets:
                die("没有匹配的逻辑分区")
            rc = 0
            for p in targets:
                if not p["extents"]:
                    print("SKIP %s: 无 extent" % p["name"])
                    continue
                if any(e["target_type"] != 0 for e in p["extents"]):
                    print("SKIP %s: 含非 linear extent，用 dump" % p["name"])
                    rc = 1
                    continue
                start = p["extents"][0]["target_data"]
                sectors = sum(e["num_sectors"] for e in p["extents"])
                fs = fs_type(f, start)
                if len(p["extents"]) > 1:
                    print(
                        "SKIP %s: %d 段不连续，loop 无法拼接，用 dump"
                        % (p["name"], len(p["extents"]))
                    )
                    rc = 1
                    continue
                if fs != "ext4":
                    print("SKIP %s: 文件系统 %s（内核只编了 ext4/squashfs）" % (p["name"], fs))
                    rc = 1
                    continue
                tgt = os.path.join(dest, p["name"])
                loop = mount_ro(dev, start, sectors, tgt, fs)
                if loop:
                    print("OK: %s -> %s (%s, %s)" % (p["name"], tgt, loop, fs))
                else:
                    print("FAIL: %s 挂载失败（%s）" % (p["name"], fs))
                    rc = 1
            return rc
    return 0


if __name__ == "__main__":
    sys.exit(main())
