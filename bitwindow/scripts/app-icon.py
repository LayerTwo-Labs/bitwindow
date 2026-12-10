"""Draws the BitWindow app icon at any size. Usage: python3 scripts/app-icon.py <out dir>"""
import sys
from PIL import Image, ImageDraw

NAVY = (6, 18, 54)
CYAN = (20, 220, 245)
ORANGE_HI = (255, 196, 20)
ORANGE_LO = (252, 118, 6)


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def gradient_pane(size, poly, flat):
    """An orange pane: a diagonal gradient (or flat) clipped to poly."""
    mask = Image.new('L', (size, size), 0)
    ImageDraw.Draw(mask).polygon(poly, fill=255)
    if flat:
        fill = Image.new('RGB', (size, size), (253, 150, 8))
    else:
        fill = Image.new('RGB', (size, size))
        d = ImageDraw.Draw(fill)
        xs = [p[0] for p in poly]
        ys = [p[1] for p in poly]
        x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
        steps = 64
        for i in range(steps):
            t = i / (steps - 1)
            # Bands perpendicular to the top-left to bottom-right diagonal.
            c = lerp(ORANGE_HI, ORANGE_LO, t)
            off = (x1 - x0 + y1 - y0) * t
            d.polygon([(x0 + off, y0), (x0 + off + 40, y0), (x0, y0 + off + 40), (x0, y0 + off)], fill=c)
        # Fill the far corner left by the bands.
        fill.paste(Image.new('RGB', (size, size), ORANGE_LO), (0, 0), Image.eval(
            Image.linear_gradient('L').resize((size, size)).rotate(45), lambda v: 0))
    return fill, mask


def draw(px, detail):
    """Renders at 8x then downsamples to px. detail: 'full', 'mid' or 'tiny'."""
    s = px * 8
    u = s / 1000  # design units: the tile spans 0..1000
    img = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    rim = {'full': 14, 'mid': 26, 'tiny': 0}[detail] * u
    pad = 0 if detail == 'tiny' else 10 * u
    radius = 200 * u
    d.rounded_rectangle([pad, pad, s - pad, s - pad], radius=radius, fill=CYAN if rim else NAVY)
    if rim:
        d.rounded_rectangle([pad + rim, pad + rim, s - pad - rim, s - pad - rim], radius=radius - rim, fill=NAVY)

    # Four panes; the right pair is taller, as in a window seen at an angle.
    gap = {'full': 36, 'mid': 44, 'tiny': 60}[detail]
    L, M, R = 150, 500, 850
    top_l, top_r = 205, 160
    mid = 480
    bot_l, bot_r = 800, 850
    panes = [
        [(L, top_l + 25), (M - gap / 2, top_l), (M - gap / 2, mid - gap / 2), (L, mid - gap / 2)],
        [(M + gap / 2, top_r + 15), (R, top_r - 10), (R, mid - gap / 2), (M + gap / 2, mid - gap / 2)],
        [(L, mid + gap / 2), (M - gap / 2, mid + gap / 2), (M - gap / 2, bot_l + 25), (L, bot_l)],
        [(M + gap / 2, mid + gap / 2), (R, mid + gap / 2), (R, bot_r + 10), (M + gap / 2, bot_r - 15)],
    ]
    for p in panes:
        poly = [(x * u, y * u) for x, y in p]
        fill, mask = gradient_pane(s, poly, flat=detail != 'full')
        img.paste(fill, (0, 0), mask)

    return img.resize((px, px), Image.LANCZOS)


if __name__ == '__main__':
    out = sys.argv[1]
    for px in (16, 24, 32, 48, 64, 128, 256, 512, 1024):
        detail = 'tiny' if px <= 16 else 'mid' if px <= 48 else 'full'
        draw(px, detail).save(f'{out}/bitwindow-{px}.png')
