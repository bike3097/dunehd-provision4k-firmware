#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""R219 DTB 属性门禁：语义校验 dtc 反编译输出，并用新旧输出格式做自检。

dtc 1.4.5 与 1.7.0 对同一属性输出格式不同：
  - 字符串列表："clk_uart", "clk_gate" vs "clk_uart\\0clk_gate"
  - 数值零：    <0x0> vs <0x00>
直接比较固定字符串会在不同构建机 dtc 版本下产生假失败，因此统一使用语义正则。
用法:
  check-r219-dtb.py <decompiled.dts>   # 校验实际反编译结果
  check-r219-dtb.py --selftest         # 验证两套 dtc 输出格式与负样本
"""

import re
import sys

PATTERNS = [
    ("io_hiu_base", r"\bio_hiu_base\s*\{"),
    ("HHI 窗口 0xfe000000", r"reg\s*=\s*<0x0+ 0xfe000000 0x0+ 0x4a0>"),
    ("clock-names", r'clock-names\s*=\s*"clk_uart(?:\\0|"\s*,\s*")clk_gate"'),
    ("wakeup_sample_rate", r"wakeup_sample_rate\s*=\s*<0x3e80>"),
    ("aml-audio-card,effect", r"aml-audio-card,effect\s*=\s*<0x118>"),
    ("tv_mode", r"tv_mode\s*=\s*<0x0+>"),
    ("lut3d_en", r"lut3d_en\s*=\s*<0x0+>"),
    ("bs_en", r"bs_en\s*=\s*<0x0+>"),
]

# 最小合成 DTS 片段，覆盖 dtc 1.4.5 / 1.7.0 两种真实输出格式。
SAMPLES = {
    "dtc-1.4.5": r"""
        io_hiu_base {
            reg = <0x0 0xfe000000 0x0 0x4a0>;
        };
        serial@fe07a000 {
            clock-names = "clk_uart", "clk_gate";
        };
        vad {
            wakeup_sample_rate = <0x3e80>;
        };
        auge_sound {
            aml-audio-card,effect = <0x118>;
        };
        amvecm {
            tv_mode = <0x0>;
            lut3d_en = <0x0>;
            bs_en = <0x0>;
        };
    """,
    "dtc-1.7.0": r"""
        io_hiu_base {
            reg = <0x00 0xfe000000 0x00 0x4a0>;
        };
        serial@fe07a000 {
            clock-names = "clk_uart\0clk_gate";
        };
        vad {
            wakeup_sample_rate = <0x3e80>;
        };
        auge_sound {
            aml-audio-card,effect = <0x118>;
        };
        amvecm {
            tv_mode = <0x00>;
            lut3d_en = <0x00>;
            bs_en = <0x00>;
        };
    """,
}


def missing_properties(text):
    return [name for name, pat in PATTERNS if not re.search(pat, text)]


def selftest():
    for fmt, sample in SAMPLES.items():
        missing = missing_properties(sample)
        if missing:
            print("自检失败 %s 缺少: %s" % (fmt, missing))
            return 1
    if len(missing_properties("")) != len(PATTERNS):
        print("自检失败：空样本未全部判缺")
        return 1
    broken = SAMPLES["dtc-1.7.0"].replace("clock-names", "clock-names-x")
    if "clock-names" not in missing_properties(broken):
        print("自检失败：负样本未检出 clock-names 缺失")
        return 1
    print("R219 DTB 门禁自检 OK（dtc 1.4.5 / 1.7.0）")
    return 0


def main():
    if sys.argv[1:] == ["--selftest"]:
        return selftest()
    if len(sys.argv) != 2:
        print("用法: check-r219-dtb.py <decompiled.dts> | --selftest", file=sys.stderr)
        return 2
    with open(sys.argv[1], encoding="utf-8", errors="replace") as f:
        text = f.read()
    missing = missing_properties(text)
    if missing:
        print("R219 DTB 属性缺失: %s" % missing)
        return 1
    print("R219 六处 DTB 属性反编译核验 OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
