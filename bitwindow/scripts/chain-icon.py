"""Writes a square app icon at each hicolor size. Usage: python3 scripts/chain-icon.py <src.png | letter> <out dir> <name>

A source image is centred on a transparent square; a single letter draws a plain tile instead."""
import os
import sys
from PIL import Image, ImageDraw, ImageFont

SIZES = [16, 24, 32, 48, 64, 128, 256, 512]


def from_image(path):
    src = Image.open(path).convert('RGBA')
    side = max(src.size)
    square = Image.new('RGBA', (side, side), (0, 0, 0, 0))
    square.paste(src, ((side - src.width) // 2, (side - src.height) // 2))
    return square


def letter_tile(letter):
    s = 1024
    img = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([16, 16, s - 16, s - 16], radius=200, fill=(40, 44, 52))
    try:
        font = ImageFont.truetype('DejaVuSans-Bold.ttf', 640)
    except OSError:
        font = ImageFont.load_default(640)
    d.text((s / 2, s / 2), letter, font=font, fill=(235, 235, 235), anchor='mm')
    return img


def main():
    src, out, name = sys.argv[1:4]
    img = from_image(src) if os.path.isfile(src) else letter_tile(src[:1].upper())
    for px in SIZES:
        path = os.path.join(out, f'{px}x{px}', 'apps', f'{name}.png')
        os.makedirs(os.path.dirname(path), exist_ok=True)
        img.resize((px, px), Image.LANCZOS).save(path)


if __name__ == '__main__':
    main()
