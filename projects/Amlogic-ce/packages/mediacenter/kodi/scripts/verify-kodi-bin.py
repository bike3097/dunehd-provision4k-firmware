#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""[R164] Kodi kodi.bin 产物 ABI 门禁。

背景（beta67 真机事故）：
  GCC 14.2.0 的 LTO/IPA-ICF 把 PERIPHERALS::CPeripheral::~CPeripheral()
  与 CPeripheral::PersistSettings(bool) 错折叠到同一地址 0xda44cc：
    - PersistSettings 在 .dynsym 中变成 st_size=0 的别名；
    - 析构函数只保留 prologue + `bl 0xda44cc`，无 return/无成员清理；
    - CPeripheral 虚表 +0x6c（PersistSettings 槽）也指向 0xda44cc；
    - 按键 -> SetLastActive -> 虚调用 PersistSettings -> 析构自递归 -> 栈溢出 SIGSEGV。
  同产物还出现另外 5 组跨类零长度函数别名，说明不是单点补丁问题而是构建期错折叠。

本脚本在 post_install（debug_strip 之后）强制检查 ELF32-LE ARM kodi.bin：
  1. 不允许非 _start 的“零长度 FUNC 与另一个有长度 FUNC 同址”的 ICF 别名；
  2. CPeripheral::PersistSettings(bool) 必须存在、st_size>0、与 D1/D2 不同址，且函数体有返回指令；
  3. CPeripheral::~CPeripheral D2 必须存在、st_size>0 且有返回指令（排除无尾析构）；
  4. CPeripheral D0（deleting destructor）必须存在且有返回指令；
  5. CPeripheral vtable 的 PersistSettings 槽（vtable+8+0x6c）必须指向 PersistSettings 本身，
     不能指向 D1/D2 或别名。

用法：
  verify-kodi-bin.py <kodi.bin>
  verify-kodi-bin.py --self-test       # 生成最小 ELF 自测（不依赖真实二进制）
"""

import os
import struct
import sys
import tempfile

PERIPHERAL_D1 = "_ZN11PERIPHERALS11CPeripheralD1Ev"
PERIPHERAL_D2 = "_ZN11PERIPHERALS11CPeripheralD2Ev"
PERIPHERAL_D0 = "_ZN11PERIPHERALS11CPeripheralD0Ev"
PERSIST = "_ZN11PERIPHERALS11CPeripheral15PersistSettingsEb"
VTABLE = "_ZTVN11PERIPHERALS11CPeripheralE"
# beta67 中这些派生类 D1/D2/D0 也因基类析构被错折叠/尾调用而缺少返回指令，
# 存在则一并校验（允许某些裁剪构建缺少 CEC/Joystick 等可选类）。
FAMILY_DESTRUCTORS = [
    "_ZN11PERIPHERALS11CPeripheralD1Ev",
    "_ZN11PERIPHERALS11CPeripheralD2Ev",
    "_ZN11PERIPHERALS11CPeripheralD0Ev",
    "_ZN11PERIPHERALS19CPeripheralJoystickD1Ev",
    "_ZN11PERIPHERALS19CPeripheralJoystickD2Ev",
    "_ZN11PERIPHERALS19CPeripheralJoystickD0Ev",
    "_ZN11PERIPHERALS16CPeripheralMouseD1Ev",
    "_ZN11PERIPHERALS16CPeripheralMouseD2Ev",
    "_ZN11PERIPHERALS16CPeripheralMouseD0Ev",
    "_ZN11PERIPHERALS14CPeripheralHIDD1Ev",
    "_ZN11PERIPHERALS14CPeripheralHIDD2Ev",
    "_ZN11PERIPHERALS14CPeripheralHIDD0Ev",
    "_ZN11PERIPHERALS19CPeripheralKeyboardD1Ev",
    "_ZN11PERIPHERALS19CPeripheralKeyboardD2Ev",
    "_ZN11PERIPHERALS19CPeripheralKeyboardD0Ev",
    "_ZN11PERIPHERALS21CPeripheralCecAdapterD1Ev",
    "_ZN11PERIPHERALS21CPeripheralCecAdapterD2Ev",
    "_ZN11PERIPHERALS21CPeripheralCecAdapterD0Ev",
]
PERSIST_VTABLE_OFFSET = 0x6C  # address point (+8) 之后的槽位偏移

SHF_ALLOC = 0x2
SHT_NOBITS = 8
STT_FUNC = 2
SHN_UNDEF = 0


class ElfError(Exception):
    pass


def _cstr(data, off):
    if off < 0 or off >= len(data):
        return ""
    end = data.find(b"\0", off)
    if end < 0:
        end = len(data)
    return data[off:end].decode("utf-8", "replace")


def load_elf32(path):
    with open(path, "rb") as fh:
        data = fh.read()
    if len(data) < 52 or data[:4] != b"\x7fELF":
        raise ElfError("不是 ELF 文件: %s" % path)
    if data[4] != 1 or data[5] != 1:
        raise ElfError("仅支持 ELF32 little-endian（当前 e_ident[4:6]=%r）" % data[4:6])
    e_type, e_machine = struct.unpack_from("<HH", data, 16)
    if e_type != 2:
        raise ElfError("不是 ET_EXEC（e_type=%d）" % e_type)
    if e_machine != 40:
        raise ElfError("不是 ARM（e_machine=%d）" % e_machine)
    e_shoff = struct.unpack_from("<I", data, 32)[0]
    e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", data, 46)
    if e_shentsize < 40 or e_shnum == 0 or e_shoff == 0:
        raise ElfError("缺少 section header table")
    if e_shoff + e_shnum * e_shentsize > len(data):
        raise ElfError("section header table 越界/文件截断")

    raw_secs = []
    for i in range(e_shnum):
        off = e_shoff + i * e_shentsize
        fields = struct.unpack_from("<10I", data, off)
        raw_secs.append(
            {
                "name_off": fields[0],
                "type": fields[1],
                "flags": fields[2],
                "addr": fields[3],
                "offset": fields[4],
                "size": fields[5],
                "link": fields[6],
                "info": fields[7],
                "addralign": fields[8],
                "entsize": fields[9],
            }
        )
    if e_shstrndx >= len(raw_secs):
        raise ElfError("e_shstrndx 非法")
    shstr = raw_secs[e_shstrndx]
    shstr_data = data[shstr["offset"] : shstr["offset"] + shstr["size"]]
    secs = []
    by_name = {}
    for s in raw_secs:
        s["name"] = _cstr(shstr_data, s["name_off"])
        secs.append(s)
        if s["name"]:
            by_name[s["name"]] = s

    dynsym = by_name.get(".dynsym")
    if not dynsym:
        raise ElfError("缺少 .dynsym（binary 未导出动态符号表）")
    if dynsym["link"] >= len(secs):
        raise ElfError(".dynsym sh_link 非法")
    strsec = secs[dynsym["link"]]
    strtab = data[strsec["offset"] : strsec["offset"] + strsec["size"]]
    entsize = dynsym["entsize"] or 16
    if entsize < 16 or dynsym["offset"] + dynsym["size"] > len(data):
        raise ElfError(".dynsym 表非法/越界")

    syms = {}
    funcs = {}
    for i in range(dynsym["size"] // entsize):
        off = dynsym["offset"] + i * entsize
        st_name, st_value, st_size = struct.unpack_from("<III", data, off)
        st_info, _st_other, st_shndx = struct.unpack_from("<BBH", data, off + 12)
        name = _cstr(strtab, st_name) if st_name else ""
        if not name:
            continue
        entry = {
            "name": name,
            "value": st_value,
            "size": st_size,
            "type": st_info & 0xF,
            "bind": st_info >> 4,
            "shndx": st_shndx,
        }
        syms[name] = entry
        if entry["type"] == STT_FUNC and st_shndx != SHN_UNDEF:
            funcs[name] = (st_value, st_size)

    def read_mem(addr, size):
        if size <= 0:
            return b""
        for s in secs:
            if not (s["flags"] & SHF_ALLOC) or s["type"] == SHT_NOBITS:
                continue
            if s["addr"] <= addr and addr + size <= s["addr"] + s["size"]:
                start = s["offset"] + (addr - s["addr"])
                chunk = data[start : start + size]
                if len(chunk) != size:
                    raise ElfError("读取 0x%x 越界（文件截断）" % addr)
                return chunk
        raise ElfError("地址 0x%x..0x%x 不在任何可读 section 内" % (addr, addr + size))

    return {"data": data, "syms": syms, "funcs": funcs, "read_mem": read_mem}


def has_return_insn(read_mem, addr, size):
    """粗略确认函数体有返回指令（bx lr / mov pc,lr / pop {...,pc}）。"""
    n = size - (size % 4)
    if n < 4:
        return False
    blob = read_mem(addr, n)
    for off in range(0, n, 4):
        w = struct.unpack_from("<I", blob, off)[0]
        if w == 0xE12FFF1E:  # bx lr
            return True
        if w == 0xE1A0F00E:  # mov pc, lr
            return True
        if (w & 0xFFFF8000) == 0xE8BD8000:  # pop {..., pc}
            return True
    return False


def verify_file(path):
    elf = load_elf32(path)
    funcs = elf["funcs"]
    syms = elf["syms"]
    read_mem = elf["read_mem"]
    errors = []

    sized_func_addrs = {}
    for name, (value, size) in funcs.items():
        if size > 0:
            sized_func_addrs.setdefault(value, []).append(name)

    # 1) 零长度 FUNC 别名（ICF 错折叠指纹）：除 _start 外，与有长度函数同址即拒绝
    for name, (value, size) in sorted(funcs.items()):
        if name == "_start" or size != 0:
            continue
        peers = [p for p in sized_func_addrs.get(value, []) if p != name]
        if peers:
            errors.append(
                "零长度函数别名 %s 与 %s 同址 0x%x（ICF 错折叠特征）"
                % (name, ",".join(peers[:3]), value)
            )

    # 2) PersistSettings 必须存在、有长度、与析构不同址、有返回指令
    persist = funcs.get(PERSIST)
    d2 = funcs.get(PERIPHERAL_D2)
    d0 = funcs.get(PERIPHERAL_D0)
    if not persist:
        errors.append("缺少动态符号 %s（PersistSettings 未导出或被删）" % PERSIST)
    else:
        p_addr, p_size = persist
        if p_size == 0:
            errors.append("PersistSettings st_size=0（被别名/折叠）地址=0x%x" % p_addr)
        for dname, d in ((PERIPHERAL_D1, funcs.get(PERIPHERAL_D1)), (PERIPHERAL_D2, d2)):
            if d and p_addr == d[0]:
                errors.append(
                    "PersistSettings 与 %s 同址 0x%x（beta67 事故根因）" % (dname, p_addr)
                )
        if p_size > 0:
            try:
                if not has_return_insn(read_mem, p_addr, p_size):
                    errors.append(
                        "PersistSettings(0x%x, size=%d) 函数体内无返回指令（疑似截断/自递归）"
                        % (p_addr, p_size)
                    )
            except ElfError as exc:
                errors.append("PersistSettings 代码读取失败: %s" % exc)

    # 3) 析构 D2/D0 必须有长度且有返回指令（beta67 缺失 epilogue）
    for dname, d in ((PERIPHERAL_D2, d2), (PERIPHERAL_D0, d0)):
        if not d:
            errors.append("缺少动态符号 %s" % dname)
            continue
        d_addr, d_size = d
        if d_size <= 0:
            errors.append("%s st_size=0（地址=0x%x）" % (dname, d_addr))
            continue
        try:
            if not has_return_insn(read_mem, d_addr, d_size):
                errors.append(
                    "%s(0x%x, size=%d) 函数体内无返回指令（析构截断/自递归）"
                    % (dname, d_addr, d_size)
                )
        except ElfError as exc:
            errors.append("%s 代码读取失败: %s" % (dname, exc))

    # 3b) CPeripheral 派生类析构同样必须完整返回（beta67 键盘/鼠标/HID/摇杆/CEC 全部缺 epilogue）
    reported_addr = {d[0] for d in (persist, d2, d0) if d}
    seen_family = set()
    for dname in FAMILY_DESTRUCTORS:
        d = funcs.get(dname)
        if not d:
            continue
        d_addr, d_size = d
        if d_addr in seen_family:
            continue
        seen_family.add(d_addr)
        if d_size <= 0:
            if d_addr not in reported_addr:
                errors.append("%s st_size=0（地址=0x%x）" % (dname, d_addr))
            continue
        if d_addr in reported_addr:
            continue
        try:
            if not has_return_insn(read_mem, d_addr, d_size):
                errors.append(
                    "%s(0x%x, size=%d) 函数体内无返回指令（派生类析构截断，退出/热插拔会崩）"
                    % (dname, d_addr, d_size)
                )
        except ElfError as exc:
            errors.append("%s 代码读取失败: %s" % (dname, exc))

    # 4) 虚表 PersistSettings 槽必须指向 PersistSettings 本体，而非析构
    vt = syms.get(VTABLE)
    if not vt:
        errors.append("缺少动态符号 %s" % VTABLE)
    elif persist:
        slot_addr = vt["value"] + 8 + PERSIST_VTABLE_OFFSET
        try:
            slot = struct.unpack("<I", read_mem(slot_addr, 4))[0]
            p_addr = persist[0]
            if slot != p_addr:
                errors.append(
                    "CPeripheral vtable PersistSettings 槽(+0x6c, 0x%x)=0x%x，"
                    "未指向 PersistSettings 0x%x（虚调用会跳到错误函数）"
                    % (slot_addr, slot, p_addr)
                )
            if d2 and slot == d2[0]:
                errors.append(
                    "CPeripheral vtable PersistSettings 槽仍指向析构 0x%x（按键必崩）" % slot
                )
        except ElfError as exc:
            errors.append("vtable PersistSettings 槽读取失败: %s" % exc)

    if errors:
        print("[R164][FAIL] kodi.bin ABI 门禁未通过: %s" % path)
        for err in errors:
            print("  - %s" % err)
        print(
            "  处理：1) 确认 Kodi 禁用 LTO 且带 -fno-ipa-icf；2) 删除 Kodi 构建目录后全量 clean 重编；3) 不要发布本产物。"
        )
        return 1
    print(
        "[R164] kodi.bin ABI 门禁 PASS: PersistSettings=0x%x size=%d, D2=0x%x size=%d"
        % (persist[0], persist[1], d2[0], d2[1])
    )
    return 0


# ---------------------------------------------------------------------------
# --self-test：构造最小 ELF32 验证门禁逻辑（不依赖外部真实 kodi.bin）
# ---------------------------------------------------------------------------


def _align4(b):
    return b + b"\0" * ((-len(b)) % 4)


def build_test_elf(persist_alias=False, persist_no_return=False):
    names = [
        PERIPHERAL_D1,
        PERIPHERAL_D2,
        PERIPHERAL_D0,
        PERSIST,
        VTABLE,
    ]
    dynstr = b"\0"
    name_off = {}
    for n in names:
        name_off[n] = len(dynstr)
        dynstr += n.encode() + b"\0"
    dynstr = _align4(dynstr)

    # 虚拟地址布局：.text @0x2000，.rodata @0x3000
    text_addr = 0x2000
    ro_addr = 0x3000
    bx_lr = struct.pack("<I", 0xE12FFF1E)
    nop = struct.pack("<I", 0xE1A00000)

    d1_code = bx_lr
    d0_code = bx_lr
    if persist_alias:
        p_code = b""
        p_addr, p_size = text_addr, 0
        d0_addr = text_addr + 12
    else:
        p_code = nop if persist_no_return else bx_lr
        p_addr, p_size = text_addr + 12, 4
        d0_addr = text_addr + 16
    text = d1_code + bx_lr + (b"\0" * 4) + (p_code if p_code else b"") + d0_code
    text = text.ljust(0x80, b"\0")

    # .rodata：vtable symbol 在 0x3000，address point=+8，PersistSettings 槽=address point+0x6c
    ro = bytearray(0x100)
    slot_off = 8 + PERSIST_VTABLE_OFFSET
    target = text_addr if persist_alias else p_addr
    struct.pack_into("<I", ro, slot_off, target)

    syms = [
        ("", 0, 0, 0, 0, 0),
        (PERIPHERAL_D1, text_addr, 4, (1 << 4) | 2, 0, 1),
        (PERIPHERAL_D2, text_addr, 4, (1 << 4) | 2, 0, 1),
        (PERIPHERAL_D0, d0_addr, 4, (1 << 4) | 2, 0, 1),
        (PERSIST, p_addr, p_size, (1 << 4) | 2, 0, 1),
        (VTABLE, ro_addr, 0x100, (1 << 4) | 1, 0, 4),
    ]
    dynsym = b""
    for nm, val, size, info, other, shndx in syms:
        dynsym += struct.pack("<IIIBBH", name_off.get(nm, 0), val, size, info, other, shndx)
    dynsym = _align4(dynsym)

    sec_names = [".text", ".dynstr", ".dynsym", ".rodata", ".shstrtab"]
    shstr = b"\0"
    sh_name_off = {}
    for n in sec_names:
        sh_name_off[n] = len(shstr)
        shstr += n.encode() + b"\0"
    shstr = _align4(shstr)

    buf = bytearray(0x100)
    sections = {}

    def add_section(key, data, addr=0, flags=0, typ=1, link=0, entsize=0):
        buf.extend(b"\0" * ((-len(buf)) % 4))
        off = len(buf)
        buf.extend(data)
        sections[key] = (off, len(data), addr, flags, typ, link, entsize)

    add_section(".text", text, text_addr, SHF_ALLOC, 1)
    add_section(".dynstr", dynstr, 0, 2, 3)
    add_section(".dynsym", dynsym, 0, 2, 11, link=2, entsize=16)
    add_section(".rodata", bytes(ro), ro_addr, SHF_ALLOC, 1)
    add_section(".shstrtab", shstr, 0, 0, 3)

    # 组装 section header table（null + 5 sections）
    shoff = len(buf)
    shdrs = [struct.pack("<10I", *([0] * 10))]
    for key in sec_names:
        off, size, addr, flags, typ, link, entsize = sections[key]
        shdrs.append(
            struct.pack(
                "<10I",
                sh_name_off[key],
                typ,
                flags,
                addr,
                off,
                size,
                link,
                0,
                4,
                entsize,
            )
        )
    for h in shdrs:
        buf.extend(h)

    # ELF header
    ehdr = bytearray(52)
    ehdr[:16] = b"\x7fELF\x01\x01\x01" + b"\0" * 9
    struct.pack_into(
        "<HHIIIIIHHHHHH", ehdr, 16, 2, 40, 1, 0, 0, shoff, 0, 52, 32, 0, 40, len(shdrs), 5
    )
    buf[:52] = ehdr
    return bytes(buf)


def self_test():
    failures = []
    with tempfile.TemporaryDirectory(prefix="r164-elf-") as td:
        good = os.path.join(td, "good.bin")
        bad_alias = os.path.join(td, "bad-alias.bin")
        bad_noret = os.path.join(td, "bad-noret.bin")
        with open(good, "wb") as fh:
            fh.write(build_test_elf())
        with open(bad_alias, "wb") as fh:
            fh.write(build_test_elf(persist_alias=True))
        with open(bad_noret, "wb") as fh:
            fh.write(build_test_elf(persist_no_return=True))

        # 捕获输出，避免 self-test 噪音太大
        def run_quiet(path):
            old = sys.stdout
            try:
                sys.stdout = open(os.devnull, "w", encoding="utf-8")
                return verify_file(path)
            finally:
                sys.stdout.close()
                sys.stdout = old

        if run_quiet(good) != 0:
            failures.append("good fixture 应 PASS 却 FAIL")
        if run_quiet(bad_alias) == 0:
            failures.append("bad-alias fixture（PersistSettings 别名析构）应 FAIL 却 PASS")
        if run_quiet(bad_noret) == 0:
            failures.append("bad-noret fixture（PersistSettings 无返回指令）应 FAIL 却 PASS")
    if failures:
        for f in failures:
            print("[R164][SELFTEST][FAIL] %s" % f)
        return 1
    print("[R164][SELFTEST] PASS: good PASS / alias FAIL / no-return FAIL")
    return 0


def main():
    if len(sys.argv) == 2 and sys.argv[1] == "--self-test":
        return self_test()
    if len(sys.argv) != 2:
        print("usage: verify-kodi-bin.py <kodi.bin> | --self-test", file=sys.stderr)
        return 2
    try:
        return verify_file(sys.argv[1])
    except (OSError, ElfError) as exc:
        print("[R164][FAIL] 无法校验 %s: %s" % (sys.argv[1], exc), file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
