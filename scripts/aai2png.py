#!/usr/bin/env python3
"""
Dune HD .aai 图标 → PNG 转换器

.aai 格式: 8 字节头 (uint32 LE 宽 + uint32 LE 高) + BGRA 原始像素数据
即: [width:4][height:4][B,G,R,A] * (width*height)

用法:
    python3 aai2png.py <源目录> <目标目录>
    python3 aai2png.py --single <文件.aai> <输出.png>
"""
import struct
import sys
from pathlib import Path

from PIL import Image


def aai_to_png(src: Path, dst: Path) -> bool:
    """转换单个 .aai 文件到 PNG。成功返回 True。"""
    try:
        data = src.read_bytes()
        if len(data) < 8:
            return False
        w, h = struct.unpack_from('<II', data, 0)
        # 合理性检查：宽高必须在 1..4096，且像素数据长度匹配
        if not (1 <= w <= 4096 and 1 <= h <= 4096):
            return False
        expected = 8 + w * h * 4
        if len(data) != expected:
            # 部分文件可能带额外尾数据，只要足够即可
            if len(data) < expected:
                return False
        raw = data[8:8 + w * h * 4]
        img = Image.frombytes('RGBA', (w, h), raw, 'raw', 'BGRA')
        dst.parent.mkdir(parents=True, exist_ok=True)
        img.save(dst, 'PNG')
        return True
    except Exception as e:  # noqa: BLE001 - 批量转换需跳过损坏文件，非静默吞掉：已记录错误并返回失败
        print(f"  [ERR] {src.name}: {e}", file=sys.stderr)
        return False


def convert_tree(src_dir: Path, dst_dir: Path) -> tuple[int, int]:
    ok = fail = 0
    for src in sorted(src_dir.rglob('*.aai')):
        rel = src.relative_to(src_dir).with_suffix('.png')
        dst = dst_dir / rel
        if aai_to_png(src, dst):
            ok += 1
        else:
            fail += 1
            print(f"  [跳过] {rel}")
    return ok, fail


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)

    if sys.argv[1] == '--single':
        src = Path(sys.argv[2])
        dst = Path(sys.argv[3])
        if aai_to_png(src, dst):
            print(f"OK: {dst}")
        else:
            print(f"失败: {src}")
            sys.exit(1)
        return

    src_dir = Path(sys.argv[1])
    dst_dir = Path(sys.argv[2])
    if not src_dir.is_dir():
        print(f"源目录不存在: {src_dir}")
        sys.exit(1)
    ok, fail = convert_tree(src_dir, dst_dir)
    print(f"\n转换完成: 成功 {ok}, 失败/跳过 {fail}")
    print(f"输出目录: {dst_dir}")


if __name__ == '__main__':
    main()
