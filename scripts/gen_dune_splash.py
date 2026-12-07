#!/usr/bin/env python3
"""用 Dune HD 原厂 bootanimation 帧生成 CoreELEC 三套画面（无 CoreELEC 字样）。"""
import gzip
from pathlib import Path
from PIL import Image

SRC = Path('/tmp/dune_bootanim/frames/loading')
OUT = Path('/tmp/dune_splash_gen')
OUT.mkdir(parents=True, exist_ok=True)
(OUT / 'progress').mkdir(exist_ok=True)

W, H = 1920, 1080
# 原厂帧 667x744，等比缩放使高度=900，居中放黑底
SCALE_H = 900

frames = sorted(SRC.glob('*.png'))

def compose(frame_path: Path) -> Image.Image:
    im = Image.open(frame_path).convert('RGBA')
    ow, oh = im.size
    nw = int(ow * SCALE_H / oh)
    nh = SCALE_H
    im = im.resize((nw, nh), Image.LANCZOS)
    canvas = Image.new('RGBA', (W, H), (0, 0, 0, 255))
    x = (W - nw) // 2
    y = (H - nh) // 2
    canvas.alpha_composite(im, (x, y))
    return canvas.convert('RGB')

# 1) 开机 logo：首帧（DUNE HD + LOADING），8-bit 索引色 BMP + gzip（U-Boot 兼容）
boot = compose(frames[0]).convert('P', palette=Image.ADAPTIVE, colors=256)
bmp_path = OUT / 'boot-logo-1080.bmp'
boot.save(bmp_path, format='BMP')
with open(bmp_path, 'rb') as f:
    raw = f.read()
with gzip.open(OUT / 'boot-logo-1080.bmp.gz', 'wb') as g:
    g.write(raw)
print(f"开机logo: {OUT/'boot-logo-1080.bmp.gz'} ({len(raw)}B BMP)")

# 2) 31 帧进度画面：原厂动画 000-030 帧循环（含 LOADING 呼吸），RGBA PNG
# 原厂有 LOADING 的连续段 0-30 正好 31 帧
for i in range(31):
    src = frames[i % len(frames)]
    img = compose(src).convert('RGBA')
    img.save(OUT / 'progress' / f'splash-1080-{i}.png')
print(f"进度帧: 31 帧 -> {OUT/'progress'}")

# 3) splash-1080.png：原厂 logo 帧（静态）
compose(frames[0]).convert('RGBA').save(OUT / 'splash-1080.png')
print(f"静态splash: {OUT/'splash-1080.png'}")

# 生成预览拼图
prev = Image.new('RGB', (960, 540*2), (0,0,0))
prev.paste(compose(frames[0]).resize((960,540)), (0,0))
prev.paste(compose(frames[15]).resize((960,540)), (0,540))
prev.save('/tmp/dune_splash_preview.png')
