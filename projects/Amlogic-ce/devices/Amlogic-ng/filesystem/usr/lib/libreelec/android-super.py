#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# [R68/NG][R75] Android super 分区只读读取 + Android 特性提取器（LP 动态分区）
#
# 为什么需要它：4 Pro 的 eMMC 上仍留着 Android 的 `super`（0x64000000 = 1.6 GiB），
# 里面是 dynamic partition 的 system/vendor/product。CoreELEC 默认没有 liblp、
# 也没有 dm-linear 用户态工具，所以这块空间既读不到也用不上。
# 本工具只读做三件事：解析元数据 → 列/挂载/导出逻辑分区 → 从分区提取 Android 特性。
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
#   android-super.py features                # 自动只读挂载并扫描 Android 特性
#   android-super.py features --root /storage/super/system --json
#   android-super.py features --root system=/tmp/fw/system --root vendor=/tmp/fw/vendor
#   android-super.py features --root /tmp/android-tree --local-root /tmp/mock-sys
# 环境变量 ANDROID_SUPER_DEVICE 指定设备节点，ANDROID_SUPER_SLOT 指定元数据槽位。
# 槽位优先级：--slot N > ANDROID_SUPER_SLOT > /proc/cmdline androidboot.slot_suffix
#             > 首个有效元数据槽位。挂载与扫描全程只读，不修改 super 内容。

import errno
import fcntl
import hashlib
import os
import re
import shutil
import struct
import subprocess
import sys
import time

SECTOR = 512
RESERVED = 4096
GEOM_SIZE = 4096
GEOM_MAGIC = 0x616C4467
HEADER_MAGIC = 0x414C5030
DEFAULT_DEST = "/storage/super"
SCHEMA = 1

FS_MAGIC = {
    b"\x53\xef": "ext4",  # 0x438
    b"\xe0\xf5\xe1\xe2": "erofs",  # 1024
    b"\x10\x20\xf5\xf2": "f2fs",  # 1024
    b"hsqs": "squashfs",  # 0
}

TRUTHY = {"true", "1", "yes", "on", "enabled"}
BULK_DIRS = {
    "app",
    "priv-app",
    "lib",
    "lib64",
    "bin",
    "xbin",
    "fonts",
    "media",
    "audio",
    "usr",
    "apex",
    "overlay",
    "framework",
    "firmware",
    "lost+found",
    "data",
    "cache",
    "proc",
    "sys",
    "dev",
}
PROP_FILENAMES = {"build.prop", "default.prop", "prop.default"}
APK_DIRS = (
    "app",
    "priv-app",
    "system/app",
    "system/priv-app",
    # 离线解包/合并树常见布局：<root>/system/system/...（system-as-root）
    "system/system/app",
    "system/system/priv-app",
    "system_ext/app",
    "system_ext/priv-app",
    "system/system_ext/app",
    "system/system_ext/priv-app",
    "product/app",
    "product/priv-app",
    "system/product/app",
    "system/product/priv-app",
    "vendor/app",
    "odm/app",
    "odm_ext/app",
    "oem/app",
)
INIT_DIRS = (
    "",
    "etc/init",
    "vendor/etc/init",
    "system/etc/init",
    "system/system/etc/init",
    "product/etc/init",
    "system/product/etc/init",
    "system_ext/etc/init",
    "system/system_ext/etc/init",
    "odm/etc/init",
    "odm_ext/etc/init",
    "oem/etc/init",
)
PERM_DIRS = (
    "etc/permissions",
    "vendor/etc/permissions",
    "product/etc/permissions",
    "system/product/etc/permissions",
    "system/etc/permissions",
    "system/system/etc/permissions",
    "system_ext/etc/permissions",
    "system/system_ext/etc/permissions",
    "odm/etc/permissions",
    "odm_ext/etc/permissions",
    "oem/etc/permissions",
)
MODULE_DIRS = (
    "vendor/lib/modules",
    "system/vendor/lib/modules",
    "system/lib/modules",
    "system/system/lib/modules",
    "odm/lib/modules",
    "odm_ext/lib/modules",
    "oem/lib/modules",
    "lib/modules",
)
# Android vendor HAL 能力不能只看 build.prop：Dune/4Pro 的 libpqcontrol.so 都导出
# CPQControl::GetAipqEnable/SetAipqEnable，但 build.prop 未必声明 ro.vendor.platform.has.aipq。
HAL_MARKERS = {
    "aipq": (
        ("vendor/lib/libpqcontrol.so", ("GetAipqEnable", "SetAipqEnable")),
        ("system/vendor/lib/libpqcontrol.so", ("GetAipqEnable", "SetAipqEnable")),
    ),
}
SYS_RE = re.compile(r"(?:/sys|/proc)/[A-Za-z0-9_./\-]+")
SETPROP_RE = re.compile(r"\bsetprop\s+([A-Za-z0-9_.\-]+)\s+([^\s#;]+)")
MODPROBE_RE = re.compile(r"\b(?:modprobe|insmod)\s+([A-Za-z0-9_./\-]+)")
FEATURE_RE = re.compile(r"<feature\s+name=\"([^\"]+)\"")

INFO_PROPS = (
    ("release", "ro.build.version.release"),
    ("sdk", "ro.build.version.sdk"),
    ("security_patch", "ro.build.version.security_patch"),
    ("build_id", "ro.build.id"),
    ("fingerprint", "ro.build.fingerprint"),
    ("model", "ro.product.model"),
    ("device", "ro.product.device"),
    ("manufacturer", "ro.product.manufacturer"),
    ("platform", "ro.board.platform"),
)
CAP_RULES = (
    ("dynamic_partitions", ("ro.boot.dynamic_partitions",), "bool"),
    ("ab_update", ("ro.build.ab_update",), "bool"),
    ("virtual_ab", ("ro.virtual_ab.enabled",), "bool"),
    (
        "av1",
        (
            "ro.vendor.platform.support.av1",
            "ro.vendor.platform.support.av1.decoder",
        ),
        "bool",
    ),
    (
        "dolby_vision",
        (
            "ro.vendor.platform.support.dolbyvision",
            "ro.vendor.platform.support.dolby.vision",
        ),
        "bool",
    ),
    ("dolby_audio", ("ro.vendor.platform.support.dolby",), "bool"),
    ("dts", ("ro.vendor.platform.support.dts",), "bool"),
    ("sdr2hdr", ("ro.vendor.sdr2hdr.enable",), "bool"),
    ("afbc", ("vendor.afbcd.enable", "ro.vendor.platform.support.afbc"), "bool"),
    (
        "hdmi_cec",
        (
            "ro.vendor.platform.need.display.hdmicec",
            "ro.vendor.platform.support.hdmicec",
        ),
        "bool",
    ),
    ("dualspdif", ("ro.vendor.platform.is.dualspdif",), "bool"),
    ("pppoe", ("ro.vendor.platform.has.pppoe",), "bool"),
    ("aipq", ("ro.vendor.platform.has.aipq",), "presence"),
    ("vulkan", ("ro.hardware.vulkan",), "text"),
    ("omx2", ("ro.vendor.media.support.omx2",), "bool"),
    ("tuner", ("ro.vendor.platform.has.tuner",), "bool"),
    ("tv", ("ro.vendor.platform.is.tv",), "bool"),
    ("hdr10plus", ("ro.vendor.platform.support.hdr10plus",), "bool"),
    # 以下四项来自 Dune r24 / 腾讯 4Pro 固件真实 build.prop 差异
    ("eac3_convert", ("ro.dunehd.eac3_convert", "persist.dunehd.eac3_convert"), "bool"),
    ("vfd", ("persist.vendor.openvfd", "ro.dunehd.vfd.show_position"), "bool"),
    ("miracast_hdcp2", ("persist.vendor.miracast.hdcp2",), "bool"),
    ("ffmpeg_adec", ("ro.vendor.media.support.ffmpeg.adec",), "bool"),
)
NOTABLE_APK_RE = re.compile(
    r"dune|dolby|aipq|aisr|vfd|netflix|youtube|kodi|widevine|dts|hdr|hdmi|cec",
    re.IGNORECASE,
)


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
    for name, off in (
        ("partitions", 80),
        ("extents", 92),
        ("groups", 104),
        ("block_devices", 116),
    ):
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


def preferred_slot(cli_slot=None):
    """决定优先读取的元数据槽位；返回 (slot|None, 依据)。"""
    if cli_slot is not None:
        return cli_slot, "--slot"
    env = os.environ.get("ANDROID_SUPER_SLOT", "").strip()
    if env:
        try:
            return int(env, 10), "ANDROID_SUPER_SLOT"
        except ValueError:
            pass
    try:
        with open("/proc/cmdline", encoding="utf-8", errors="replace") as f:
            cmd = f.read()
    except OSError:
        cmd = ""
    for token in cmd.split():
        if token.startswith("androidboot.slot_suffix="):
            suffix = token.split("=", 1)[1].strip()
            if suffix == "_a":
                return 0, "cmdline androidboot.slot_suffix=_a"
            if suffix == "_b":
                return 1, "cmdline androidboot.slot_suffix=_b"
        if token.startswith("androidboot.slot="):
            suffix = token.split("=", 1)[1].strip()
            if suffix in ("a", "_a"):
                return 0, "cmdline androidboot.slot=a"
            if suffix in ("b", "_b"):
                return 1, "cmdline androidboot.slot=b"
    return None, "first-valid"


def parse_meta(f, cli_slot=None):
    geom = parse_geometry(f)
    found = []
    for slot in range(min(geom["metadata_slot_count"], 4)):
        for backup in (False, True):
            m = parse_slot(f, geom, slot, backup)
            if m:
                found.append(m)
    if not found:
        die("两套元数据都校验失败（分区可能被擦除或不是 LP 格式）")
    want_slot, slot_source = preferred_slot(cli_slot)
    if want_slot is not None and 0 <= want_slot < geom["metadata_slot_count"]:
        # 优先使用目标 slot 的主元数据，主坏则用该 slot 的备份元数据
        chosen = next((m for m in found if m["slot"] == want_slot), None)
        if chosen is None:
            chosen = found[0]
            slot_source += "（目标槽位无有效元数据，回退首个有效）"
    else:
        if want_slot is not None:
            slot_source += "（槽位越界，回退首个有效）"
        chosen = found[0]
    meta = chosen
    meta["_valid"] = found
    meta["_geom"] = geom
    meta["_slot_req"] = want_slot
    meta["_slot_source"] = slot_source
    parts = []
    exts = []
    bdevs = table(meta, "block_devices", 64)
    for e in table(meta, "extents", 24):
        nsec, ttype, tdata, tsrc = struct.unpack("<QIQI", e)
        exts.append(
            {
                "num_sectors": nsec,
                "target_type": ttype,
                "target_data": tdata,
                "target_source": tsrc,
            }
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
def loop_control_available():
    try:
        ctl = os.open("/dev/loop-control", os.O_RDWR)
    except OSError:
        return False
    try:
        fcntl.ioctl(ctl, 0x4C82)  # LOOP_CTL_GET_FREE: 检查可用 loop 设备
    except OSError:
        return False
    finally:
        os.close(ctl)
    return True


def clear_loop(loop):
    try:
        lfd = os.open(loop, os.O_RDWR)
        fcntl.ioctl(lfd, 0x4C01, 0)  # LOOP_CLR_FD
        os.close(lfd)
    except OSError:
        pass


def mount_ro(dev, lba_off, sizelimit, target, fstype, quiet=False):
    def _say(msg):
        if not quiet:
            print(msg)

    try:
        os.makedirs(target, exist_ok=True)
    except OSError as e:
        _say("SKIP %s: 建目录失败（%s）" % (target, e.strerror))
        return None

    try:
        ctl = os.open("/dev/loop-control", os.O_RDWR)
    except OSError as e:
        _say("SKIP %s: 打不开 /dev/loop-control（%s）" % (target, e.strerror))
        return None
    num = fcntl.ioctl(ctl, 0x4C82)  # LOOP_CTL_GET_FREE
    os.close(ctl)
    loop = "/dev/loop%d" % num
    try:
        lfd = os.open(loop, os.O_RDWR)
        fd = os.open(dev, os.O_RDONLY)
    except OSError as e:
        _say("SKIP %s: 打开 %s 失败（%s）" % (target, loop, e.strerror))
        return None
    attached = False
    loop_err = None
    try:
        fcntl.ioctl(lfd, 0x4C00, fd)  # LOOP_SET_FD
        attached = True
        try:
            fsize = os.fstat(fd).st_size
        except OSError:
            fsize = 0
        # [R120 真机修复] 多段分区导出的临时 img 大小与 sizelimit 完全一致且 offset=0 时，
        # LOOP_SET_FD 后 loop 默认容量就是整个文件，无需再调 LOOP_SET_STATUS64。
        # 4.9 内核 loop_set_status 变更 offset/sizelimit 会 invalidate_bdev，若此时 udev
        # 探测过 loop 块设备留下脏页会返回 EBUSY（真机 odm_a 挂载崩溃根因）。
        need_status = not (lba_off == 0 and fsize > 0 and sizelimit * SECTOR == fsize)
        if need_status:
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
            last_err = None
            for attempt in range(6):
                try:
                    fcntl.ioctl(lfd, 0x4C04, info)  # LOOP_SET_STATUS64
                    last_err = None
                    break
                except OSError as e:
                    last_err = e
                    if e.errno not in (errno.EAGAIN, errno.EBUSY) or attempt == 5:
                        break
                    # 脏页尚未回写时先 sync 再重试（有界退避）
                    os.sync()
                    time.sleep(0.1)
            if last_err is not None:
                raise last_err
    except OSError as e:
        loop_err = e
    finally:
        os.close(fd)
        os.close(lfd)
    if loop_err is not None:
        _say("FAIL %s: loop 配置失败（%s）" % (target, loop_err.strerror or loop_err))
        if attached:
            clear_loop(loop)
        return None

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
        clear_loop(loop)
        return None
    return loop


def dump_partition(dev, part, out_path):
    """把逻辑分区各 linear extent 顺序写入 out_path，返回字节数。"""
    total = 0
    with open(dev, "rb") as src, open(out_path, "wb") as dst:
        for e in part["extents"]:
            if e["target_type"] != 0:
                raise RuntimeError(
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
        # 导出镜像落盘后再挂 loop，避免脏页/未完成写回导致内核拒绝配置
        dst.flush()
        os.fsync(dst.fileno())
    return total


def dump(dev, part, out_path):
    try:
        total = dump_partition(dev, part, out_path)
    except (OSError, RuntimeError) as exc:
        die(str(exc))
    print("OK: %s -> %s (%d bytes)" % (part["name"], out_path, total))


# ---------------- Android 特性扫描 ----------------
def truthy(value):
    if value is None:
        return False
    return str(value).strip().lower() in TRUTHY


def read_props(path, limit=1 << 20):
    props = {}
    try:
        with open(path, "rb") as f:
            raw = f.read(limit)
    except OSError:
        return props
    text = raw.decode("utf-8", errors="replace").lstrip("\ufeff")
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, val = line.split("=", 1)
        key = key.strip()
        if key:
            props[key] = val.strip()
    return props


def prop_files_in(root):
    found = []
    for dirpath, dirnames, filenames in os.walk(root):
        rel = "" if dirpath == root else os.path.relpath(dirpath, root)
        depth = 0 if not rel else rel.count(os.sep) + 1
        if depth >= 4:
            dirnames[:] = []
        else:
            dirnames[:] = [d for d in dirnames if d not in BULK_DIRS]
        for fn in filenames:
            if fn in PROP_FILENAMES or (fn.endswith(".prop") and depth <= 2):
                found.append(os.path.join(rel, fn) if rel else fn)
        if len(found) >= 80:
            break
    return sorted(set(found))


def apk_files_in(root):
    names = set()
    for sub in APK_DIRS:
        base = os.path.join(root, sub)
        if not os.path.isdir(base):
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            rel = "" if dirpath == base else os.path.relpath(dirpath, base)
            depth = 0 if not rel else rel.count(os.sep) + 1
            if depth >= 2:
                dirnames[:] = []
            for fn in filenames:
                if fn.endswith(".apk"):
                    names.add(fn)
            if len(names) >= 500:
                return sorted(names)
    return sorted(names)


def init_interfaces_in(root):
    paths = set()
    props = set()
    modules = set()
    files = 0
    for sub in INIT_DIRS:
        base = os.path.join(root, sub) if sub else root
        if not os.path.isdir(base):
            continue
        init_paths = []
        try:
            names = sorted(os.listdir(base))
        except OSError:
            names = []
        if sub:
            init_paths = [
                os.path.join(base, n)
                for n in names
                if n.endswith(".rc") and os.path.isfile(os.path.join(base, n))
            ]
        else:
            init_paths = [
                os.path.join(base, n) for n in names if n.startswith("init") and n.endswith(".rc")
            ]
        for path in init_paths:
            files += 1
            if files > 200:
                break
            try:
                with open(path, "rb") as f:
                    text = f.read(256 << 10).decode("utf-8", errors="replace")
            except OSError:
                continue
            paths.update(SYS_RE.findall(text))
            props.update(group[0] for group in SETPROP_RE.findall(text))
            modules.update(group for group in MODPROBE_RE.findall(text))
    return {
        "files": files,
        "sysfs_paths": sorted(paths),
        "setprops": sorted(props),
        "modules": sorted(modules),
    }


def permissions_in(root):
    features = set()
    files = set()
    for sub in PERM_DIRS:
        base = os.path.join(root, sub)
        if not os.path.isdir(base):
            continue
        try:
            entries = sorted(os.listdir(base))
        except OSError:
            continue
        for fn in entries:
            if not fn.endswith(".xml"):
                continue
            files.add(fn)
            if len(files) > 120:
                break
            try:
                with open(os.path.join(base, fn), "rb") as f:
                    text = f.read(512 << 10).decode("utf-8", errors="replace")
            except OSError:
                continue
            features.update(FEATURE_RE.findall(text))
    return {"files": sorted(files), "features": sorted(features)}


def kernel_modules_in(root):
    """扫描 vendor/odm 等分区内的 .ko 与 modules.load（离线树与挂载树通用）。"""
    files = set()
    loaded = set()
    for sub in MODULE_DIRS:
        base = os.path.join(root, sub)
        if not os.path.isdir(base):
            continue
        try:
            entries = sorted(os.listdir(base))
        except OSError:
            continue
        for fn in entries:
            if fn.endswith(".ko"):
                files.add(fn)
        for load_name in ("modules.load", "modules.load.recovery"):
            load_path = os.path.join(base, load_name)
            if not os.path.isfile(load_path):
                continue
            try:
                with open(load_path, "rb") as f:
                    text = f.read(64 << 10).decode("utf-8", errors="replace")
            except OSError:
                continue
            for line in text.splitlines():
                line = line.strip()
                if line and not line.startswith("#"):
                    loaded.add(os.path.basename(line))
    return {"files": sorted(files), "loaded": sorted(loaded)}


def hal_markers_in(root):
    """检查已知 vendor 二进制里的 HAL 能力符号，返回 {cap: [evidence, ...]}。"""
    found = {}
    for cap, sources in HAL_MARKERS.items():
        for rel, markers in sources:
            path = os.path.join(root, rel)
            try:
                if not os.path.isfile(path) or os.path.getsize(path) > (16 << 20):
                    continue
                with open(path, "rb") as f:
                    blob = f.read()
            except OSError:
                continue
            present = [m for m in markers if m.encode("ascii", "ignore") in blob]
            if len(present) == len(markers):
                found.setdefault(cap, []).append("%s:%s" % (rel, "+".join(markers)))
    return found


def extract_capabilities(props):
    caps = {}
    evidence = {}
    for name, keys, mode in CAP_RULES:
        hit = None
        for key in keys:
            if key in props:
                hit = (key, props[key])
                break
        if name == "aipq" and hit is None:
            for key, val in sorted(props.items()):
                if "aipq" in key.lower() and val.strip():
                    hit = (key, val)
                    break
        if hit is None:
            if mode == "text":
                continue
            caps[name] = False
            continue
        key, val = hit
        if mode == "text":
            caps[name] = val
        elif mode == "presence":
            caps[name] = True
        else:
            caps[name] = truthy(val)
        evidence[name] = "%s=%s" % (key, val)
    return caps, evidence


def local_exists(local_root, rel):
    return os.path.exists(os.path.join(local_root, rel.lstrip("/")))


def local_proc_modules(local_root):
    path = os.path.join(local_root, "proc/modules")
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def local_check(feature, local_root, modules_text):
    """返回 (status, detail)。status: present / missing / record / n/a。"""
    if feature in ("dynamic_partitions", "ab_update", "virtual_ab"):
        return "n/a", "Android 动态分区/A-B 机制，CoreELEC 不读取 Android 槽位"
    if feature == "av1":
        if local_exists(local_root, "/sys/module/amvdec_av1") or "amvdec_av1" in modules_text:
            return "present", "amvdec_av1 已加载"
        if local_exists(local_root, "/usr/lib/coreelec/media_modules-aml"):
            return "present", "media_modules-aml（含 amvdec_av1）已安装"
        return "missing", "未发现 amvdec_av1 / media_modules-aml"
    if feature == "dolby_vision":
        for rel in ("/sys/module/amdolby_vision", "/sys/module/aml_media"):
            if local_exists(local_root, rel):
                return "present", "内核模块 " + rel
        if local_exists(local_root, "/usr/lib/coreelec/vs10-engine.sh"):
            return "present", "vs10-engine.sh 已安装"
        return "missing", "未发现 amdolby_vision / vs10-engine.sh"
    if feature in ("dolby_audio", "dts", "dualspdif"):
        if local_exists(local_root, "/usr/lib/coreelec/audio-hotplug.py"):
            return "present", "audio-hotplug.py 已安装"
        return "record", "依赖 Kodi 音频能力探测与透传配置"
    if feature == "sdr2hdr":
        if local_exists(local_root, "/usr/lib/coreelec/vs10-engine.sh"):
            return "present", "vs10-engine.sh 支持 HDR10 输出决策"
        return "missing", "未发现 vs10-engine.sh"
    if feature == "hdmi_cec":
        for rel in ("/sys/class/cec", "/sys/module/cec", "/sys/module/amhdmitx"):
            if local_exists(local_root, rel):
                return "present", rel + " 存在"
        return "record", "内核已启用 CEC，需 HDMI 连接后由 /sys/class/cec 呈现"
    if feature == "aipq":
        if local_exists(local_root, "/sys/module/am_vecm/parameters/aipq_en") or local_exists(
            local_root, "/usr/lib/coreelec/aipq-engine.sh"
        ):
            return "present", "aipq-engine.sh / am_vecm aipq_en 已具备"
        return "missing", "未发现 aipq-engine.sh 或 aipq_en 节点"
    if feature == "pppoe":
        for rel in ("/usr/sbin/pppd", "/sbin/pppd", "/usr/sbin/pppoe"):
            if local_exists(local_root, rel):
                return "present", rel + " 存在"
        return "missing", "内核有 CONFIG_PPPOE，但用户态无 pppd/pppoe"
    if feature == "eac3_convert":
        if local_exists(local_root, "/usr/lib/coreelec/audio-hotplug.py"):
            return "present", "audio-hotplug.py 已安装（AC3 转码走 Kodi 音频设置）"
        return "record", "Kodi 内置 AC3 转码能力，由播放设置控制"
    if feature == "vfd":
        for rel in (
            "/sys/class/tm1628_leds/write",
            "/sys/devices/platform/fd650_dev/leds/fd650_dev/write",
            "/sys/class/leds/led-sys/brightness",
        ):
            if local_exists(local_root, rel):
                return "present", rel + " 存在（VFD/前面板节点）"
        return "record", "外接 USB VFD 节点未出现；ess-hw-detect.sh 可探测 FD650/TM1628"
    if feature == "miracast_hdcp2":
        return "n/a", "CoreELEC 无 Miracast 接收栈/HDCP2 RX 服务"
    if feature == "ffmpeg_adec":
        return "record", "Kodi 内置 ffmpeg 音频解码，无需独立属性"
    if feature == "hdr10_tmo":
        return "n/a", "Android 5.4 内核模块 hdr10_tmo_alg.ko，vermagic 不兼容 CoreELEC 4.9"
    if feature == "afbc":
        return "record", "GPU/显示压缩由内核与 Mali 驱动处理，无独立开关"
    if feature == "vulkan":
        libs = os.path.join(local_root, "usr/lib")
        try:
            if any(n.startswith("libvulkan.so") for n in os.listdir(libs)):
                return "present", "libvulkan.so 存在"
        except OSError:
            pass
        return "record", "Vulkan 由 GPU 驱动提供，需运行期确认"
    if feature == "omx2":
        return "record", "Kodi 走 AMLCodec/ffmpeg，不使用 Android omx2"
    if feature in ("tuner", "tv"):
        return "n/a", "4 Pro 为纯盒端设备（tuner/tv=0）"
    return "record", "仅记录，无本机对应开关"


def scan_features(roots, local_root="/"):
    """roots: [(label, path), ...] 只读扫描，返回结构化报告。"""
    local_root = os.path.abspath(local_root)
    report = {
        "schema": SCHEMA,
        "roots": [{"label": label, "path": path} for label, path in roots],
        "notes": [],
        "prop_files": [],
        "prop_count": 0,
        "props": {},
        "prop_origin": {},
        "android": {},
        "capabilities": {},
        "evidence": {},
        "apks": {"total": 0, "notable": [], "items": []},
        "init": {"files": 0, "sysfs_paths": [], "setprops": [], "modules": []},
        "modules": {"files": [], "loaded": []},
        "hal": {"aipq": {"present": False, "evidence": []}},
        "permissions": {"files": [], "features": []},
        "comparison": [],
    }
    props = {}
    origins = {}
    apks = set()
    notable = set()
    sysfs = set()
    setprops = set()
    modules = set()
    module_files = set()
    module_loaded = set()
    hal_evidence = set()
    perm_features = set()
    perm_files = set()
    init_files = 0
    for label, root in roots:
        if not os.path.isdir(root):
            report["notes"].append("SKIP %s: 目录不存在 %s" % (label, root))
            continue
        for rel in prop_files_in(root):
            full = os.path.join(root, rel)
            report["prop_files"].append("%s:%s" % (label, rel))
            for key, val in read_props(full).items():
                if key not in props:
                    props[key] = val
                    origins[key] = "%s:%s" % (label, rel)
        for name in apk_files_in(root):
            apks.add(name)
            if NOTABLE_APK_RE.search(name):
                notable.add(name)
        init = init_interfaces_in(root)
        init_files += init["files"]
        sysfs.update(init["sysfs_paths"])
        setprops.update(init["setprops"])
        modules.update(init["modules"])
        kmods = kernel_modules_in(root)
        module_files.update(kmods["files"])
        module_loaded.update(kmods["loaded"])
        for cap, hint_list in hal_markers_in(root).items():
            for hint in hint_list:
                hal_evidence.add("%s:%s" % (cap, hint))
        perm = permissions_in(root)
        perm_files.update(perm["files"])
        perm_features.update(perm["features"])
    report["prop_count"] = len(props)
    report["props"] = dict(sorted(props.items()))
    report["prop_origin"] = origins

    android = {}
    for field, key in INFO_PROPS:
        if key in props:
            android[field] = props[key]
            report["evidence"]["android." + field] = "%s (%s)" % (props[key], origins[key])
    report["android"] = android
    caps, evidence = extract_capabilities(props)
    mod_names = set(module_files) | set(module_loaded)
    mod_names.update(os.path.basename(str(m)) for m in modules)
    if any("hdr10_tmo_alg" in name for name in mod_names):
        caps["hdr10_tmo"] = True
        evidence["hdr10_tmo"] = "module hdr10_tmo_alg.ko"
    report["capabilities"] = caps
    for key, val in evidence.items():
        origin = origins.get(val.split("=", 1)[0])
        report["evidence"][key] = val + (" @ " + origin if origin else "")

    report["apks"] = {
        "total": len(apks),
        "notable": sorted(notable),
        "items": sorted(apks),
    }
    report["init"] = {
        "files": init_files,
        "sysfs_paths": sorted(sysfs),
        "setprops": sorted(setprops),
        "modules": sorted(modules),
    }
    report["modules"] = {"files": sorted(module_files), "loaded": sorted(module_loaded)}
    aipq_hal = sorted(h for h in hal_evidence if h.startswith("aipq:"))
    report["hal"] = {"aipq": {"present": bool(aipq_hal), "evidence": aipq_hal}}
    report["permissions"] = {
        "files": sorted(perm_files),
        "features": sorted(perm_features),
    }

    modules_text = local_proc_modules(local_root)
    comparison = []
    for feature, value in sorted(caps.items()):
        if value not in (True, False) and not isinstance(value, str):
            continue
        if feature in ("tuner", "tv") and not truthy(value):
            continue
        if value is False:
            continue
        status, detail = local_check(feature, local_root, modules_text)
        comparison.append(
            {
                "feature": feature,
                "android": value,
                "local": status,
                "detail": detail,
                "evidence": evidence.get(feature, feature),
            }
        )
    report["comparison"] = comparison
    gaps = [item for item in comparison if item["local"] == "missing"]
    report["gaps"] = gaps
    if not report["prop_files"]:
        report["notes"].append(
            "未发现 build.prop/default.prop/prop.default（可能分区未挂载或非 Android 树）"
        )
    return report


def print_features_text(report):
    print("=== Android super / 分区特性扫描 ===")
    for root in report["roots"]:
        print("root   : %s (%s)" % (root["label"], root["path"]))
    if not report["roots"]:
        print("root   : <无可用分区>")
    android = report.get("android") or {}
    if android:
        print(
            "Android: release=%s sdk=%s patch=%s model=%s"
            % (
                android.get("release", "?"),
                android.get("sdk", "?"),
                android.get("security_patch", "?"),
                android.get("model", "?"),
            )
        )
    print(
        "属性   : files=%d props=%d（来源示例: %s）"
        % (
            len(report["prop_files"]),
            report["prop_count"],
            ", ".join(report["prop_files"][:4]) or "-",
        )
    )
    supported = [item for item in report["comparison"] if item["android"] not in (None, False)]
    if not supported:
        print("能力   : 未发现可识别的 Android 特性属性")
    else:
        print("能力对照（Android 声明 → 本机）:")
        for item in supported:
            print(
                "  %-18s %-14s -> %-7s (%s)"
                % (item["feature"], str(item["android"]), item["local"], item["detail"])
            )
    apks = report["apks"]
    print("APK    : total=%d notable=%d" % (apks["total"], len(apks["notable"])))
    if apks["notable"]:
        print("  关注: %s" % ", ".join(apks["notable"][:20]))
    init = report["init"]
    if init["files"] or init["sysfs_paths"] or init["setprops"]:
        print(
            "init   : files=%d sysfs=%d setprops=%d modules=%d"
            % (
                init["files"],
                len(init["sysfs_paths"]),
                len(init["setprops"]),
                len(init["modules"]),
            )
        )
        for p in init["sysfs_paths"][:20]:
            print("  sysfs: %s" % p)
        for p in init["setprops"][:15]:
            print("  setprop: %s" % p)
        for m in init["modules"][:10]:
            print("  module: %s" % m)
    kmods = report.get("modules") or {}
    if kmods.get("files") or kmods.get("loaded"):
        print(
            "KO模块 : files=%d loaded=%d"
            % (len(kmods.get("files") or []), len(kmods.get("loaded") or []))
        )
        all_mods = sorted(set(kmods.get("files") or []) | set(kmods.get("loaded") or []))
        for name in all_mods[:15]:
            print("  ko: %s" % name)
    hal = (report.get("hal") or {}).get("aipq") or {}
    if hal.get("present"):
        print("HAL    : aipq 符号已确认（%s）" % "; ".join(hal.get("evidence") or []))
    perm = report["permissions"]
    if perm["files"] or perm["features"]:
        print("权限XML: files=%d features=%d" % (len(perm["files"]), len(perm["features"])))
        for name in perm["features"][:25]:
            print("  feature: %s" % name)
    gaps = report.get("gaps") or []
    if gaps:
        print("本机缺口:")
        for item in gaps:
            print("  - %s: %s（依据 %s）" % (item["feature"], item["detail"], item["evidence"]))
    for note in report.get("notes") or []:
        print("NOTE   : %s" % note)


def acquire_features_lock(dest):
    """[R216] features 单实例锁：并发触发会共用同一批 .features-*.img 与挂载点，
    导致两个进程互相干扰并卡在 D 状态。返回 (fd, busy)：
      - 拿到锁: (fd, False)
      - 锁被占用: (None, True) —— 调用方立即返回 busy
      - dest 不可创建/不可写（如离线测试环境没有 /storage）: (None, False) ——
        不误报 busy，继续走原来的优雅降级路径。"""
    try:
        os.makedirs(dest, exist_ok=True)
        fd = os.open(os.path.join(dest, ".features.lock"), os.O_CREAT | os.O_RDWR, 0o600)
    except OSError:
        return None, False
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        os.close(fd)
        return None, True
    return fd, False


def cleanup_stale_features_files(dest):
    """[R216] 上一次扫描被强杀可能留下未删的 .features-*.img；持锁后先清理。"""
    try:
        names = os.listdir(dest)
    except OSError:
        return
    for name in names:
        if name.startswith(".features-") and name.endswith(".img"):
            try:
                os.unlink(os.path.join(dest, name))
            except OSError:
                pass


def auto_mount_roots(dev, meta, dest):
    """尝试只读挂载可扫描的 ext4 逻辑分区并返回 (roots, cleanup, notes)。"""
    roots = []
    cleanup = []
    notes = []
    try:
        os.makedirs(dest, exist_ok=True)
    except OSError as exc:
        return roots, cleanup, ["无法创建挂载目录 %s: %s" % (dest, exc.strerror)]
    loop_ok = loop_control_available()
    with open(dev, "rb") as f:
        for part in meta["_parts"]:
            name = part["name"]
            tgt = os.path.join(dest, name)
            if os.path.isdir(tgt) and os.path.ismount(tgt):
                roots.append((name, tgt))
                continue
            if not part["extents"]:
                notes.append("SKIP %s: 无 extent" % name)
                continue
            if any(e["target_type"] != 0 for e in part["extents"]):
                notes.append("SKIP %s: 含非 linear extent" % name)
                continue
            sectors = sum(e["num_sectors"] for e in part["extents"])
            fs = fs_type(f, part["extents"][0]["target_data"])
            if fs != "ext4":
                notes.append("SKIP %s: 文件系统 %s（当前仅支持 ext4 扫描）" % (name, fs))
                continue
            if not loop_ok:
                notes.append(
                    "SKIP %s: /dev/loop-control 不可用，未自动挂载（可用 mount 或 --root）" % name
                )
                continue
            img_tmp = None
            if len(part["extents"]) == 1:
                start = part["extents"][0]["target_data"]
                loop = mount_ro(dev, start, sectors, tgt, "ext4", quiet=True)
            else:
                print(
                    "[features] 导出多段分区 %s (%d extents, %d MiB)..."
                    % (name, len(part["extents"]), sectors * SECTOR // (1 << 20)),
                    file=sys.stderr,
                    flush=True,
                )
                need = sectors * SECTOR + (32 << 20)
                try:
                    free = shutil.disk_usage(dest).free
                except OSError:
                    free = 0
                if free < need:
                    notes.append(
                        "SKIP %s: 多段分区需导出 %d MiB，%s 剩余空间不足"
                        % (name, sectors * SECTOR // (1 << 20), dest)
                    )
                    continue
                img_tmp = os.path.join(dest, ".features-%s.img" % name)
                try:
                    dump_partition(dev, part, img_tmp)
                except (OSError, RuntimeError) as exc:
                    notes.append("SKIP %s: 导出失败（%s）" % (name, exc))
                    try:
                        os.unlink(img_tmp)
                    except OSError:
                        pass
                    continue
                loop = mount_ro(img_tmp, 0, sectors, tgt, "ext4", quiet=True)
            if loop:
                roots.append((name, tgt))
                cleanup.append((tgt, loop, img_tmp))
            else:
                notes.append("FAIL %s: 只读挂载失败" % name)
                if img_tmp:
                    try:
                        os.unlink(img_tmp)
                    except OSError:
                        pass
    return roots, cleanup, notes


def release_roots(cleanup):
    for tgt, loop, img_tmp in cleanup:
        subprocess.call(["umount", tgt], stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT)
        clear_loop(loop)
        try:
            os.rmdir(tgt)
        except OSError:
            pass
        if img_tmp:
            try:
                os.unlink(img_tmp)
            except OSError:
                pass


def cmd_features(args, cli_slot=None):
    root_opts = []
    dest = DEFAULT_DEST
    local_root = "/"
    as_json = False
    i = 0
    while i < len(args):
        arg = args[i]
        if arg == "--root" and i + 1 < len(args):
            root_opts.append(args[i + 1])
            i += 2
        elif arg.startswith("--root="):
            root_opts.append(arg.split("=", 1)[1])
            i += 1
        elif arg == "--dest" and i + 1 < len(args):
            dest = args[i + 1]
            i += 2
        elif arg.startswith("--dest="):
            dest = arg.split("=", 1)[1]
            i += 1
        elif arg == "--local-root" and i + 1 < len(args):
            local_root = args[i + 1]
            i += 2
        elif arg.startswith("--local-root="):
            local_root = arg.split("=", 1)[1]
            i += 1
        elif arg == "--json":
            as_json = True
            i += 1
        else:
            die(
                "features 未知参数: %s（用法: features [--root [LABEL=]DIR]... "
                "[--dest DIR] [--local-root DIR] [--json]）" % arg
            )
    if root_opts:
        parsed_roots = []
        for spec in root_opts:
            if "=" in spec:
                label, path = spec.split("=", 1)
                label = label or "root"
            else:
                path = spec
                label = os.path.basename(os.path.abspath(path.rstrip("/"))) or "root"
            parsed_roots.append((label, path))
        report = scan_features(parsed_roots, local_root)
    else:
        lock_fd, lock_busy = acquire_features_lock(dest)
        if lock_busy:
            print("[busy] 另一个 Android 特性扫描正在进行，请稍后重试")
            return 3
        try:
            if lock_fd is not None:
                cleanup_stale_features_files(dest)
            dev = open_super()
            with open(dev, "rb") as f:
                meta = parse_meta(f, cli_slot)
            roots, cleanup, notes = auto_mount_roots(dev, meta, dest)
            try:
                report = scan_features(roots, local_root)
            finally:
                release_roots(cleanup)
            report["device"] = dev
            report["slot"] = meta["slot"]
            report["slot_source"] = meta["_slot_source"]
            report["notes"] = notes + report["notes"]
        finally:
            if lock_fd is not None:
                os.close(lock_fd)
    if as_json:
        import json

        print(json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True))
    else:
        if report.get("device"):
            print(
                "device : %s (metadata slot=%s, source=%s)"
                % (report["device"], report.get("slot"), report.get("slot_source"))
            )
        print_features_text(report)
    return 0


# ---------------- CLI ----------------
def split_slot(args):
    rest = []
    slot = None
    i = 0
    while i < len(args):
        arg = args[i]
        if arg == "--slot" and i + 1 < len(args):
            try:
                slot = int(args[i + 1], 10)
            except ValueError:
                die("--slot 需要非负整数")
            i += 2
        elif arg.startswith("--slot="):
            try:
                slot = int(arg.split("=", 1)[1], 10)
            except ValueError:
                die("--slot 需要非负整数")
            i += 1
        else:
            rest.append(arg)
            i += 1
    if slot is not None and slot < 0:
        die("--slot 需要非负整数")
    return rest, slot


def main():
    args, cli_slot = split_slot(sys.argv[1:])
    if args and args[0] == "features":
        return cmd_features(args[1:], cli_slot)
    dev = open_super()
    with open(dev, "rb") as f:
        meta = parse_meta(f, cli_slot)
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
        print(
            "active  : slot%d%s（请求=%s，依据=%s）"
            % (
                meta["slot"],
                "(backup)" if meta["backup"] else "",
                meta["_slot_req"] if meta["_slot_req"] is not None else "-",
                meta["_slot_source"],
            )
        )
        if meta["_bdev"]:
            first_logical = struct.unpack_from("<Q", meta["_bdev"], 0)[0]
            print(
                "first_logical_sector: %d (%.1f MiB)"
                % (first_logical, first_logical * SECTOR / 1048576.0)
            )

        cmd = args[0] if args else "list"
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
            if len(args) < 2:
                die("用法: android-super.py dump <name> <输出文件>")
            name = args[1]
            out = args[2] if len(args) > 2 else "/storage/%s.img" % name
            part = next((p for p in meta["_parts"] if p["name"] == name), None)
            if not part:
                die(
                    "没有名为 %s 的逻辑分区（现有：%s）"
                    % (name, ", ".join(p["name"] for p in meta["_parts"]))
                )
            return dump(dev, part, out)

        if cmd == "mount":
            want_all = "--all" in args
            names = [a for a in args[1:] if not a.startswith("--")]
            dest = DEFAULT_DEST
            for i, a in enumerate(args):
                if a == "--dest" and i + 1 < len(args):
                    dest = args[i + 1]
                    names = [n for n in names if n != dest]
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

        if cmd in ("-h", "--help", "help"):
            print("用法: android-super.py [--slot N] info|list|mount|dump|features ...")
            return 0
        die("未知命令: %s（可用: info/list/mount/dump/features）" % cmd)
    return 0


if __name__ == "__main__":
    sys.exit(main())
