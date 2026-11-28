#!/usr/bin/env python3
"""Draws the app icon (a phone in a navy pinstripe suit's breast pocket, the same shapes as the
Android launcher icon) as a 1024x1024 PNG without transparency, as iOS requires.

Usage: python3 -I make_icon.py <output.png>
"""
import sys
from PIL import Image, ImageDraw

S = 1024
U = S / 108.0
SS = 4  # supersampling for smooth edges


def p(x, y):
    return (x * U * SS, y * U * SS)


def main(out):
    W = S * SS
    img = Image.new("RGB", (W, W))
    d = ImageDraw.Draw(img, "RGBA")
    # Diagonal navy gradient.
    a, b = (0x28, 0x30, 0x48), (0x12, 0x15, 0x21)
    for i in range(0, 2 * W, SS * 2):
        t = i / (2 * W)
        col = tuple(int(a[k] + (b[k] - a[k]) * t) for k in range(3))
        d.line([(i, 0), (0, i)], fill=col, width=SS * 3)
    # Pinstripes.
    for x in range(3, 108, 7):
        d.line([p(x, 0), p(x, 108)], fill=(255, 255, 255, 18), width=max(1, int(0.6 * U * SS)))
    # Lapel.
    d.polygon([p(0, 0), p(22, 0), p(0, 58)], fill=(0x2B, 0x33, 0x4C))
    d.line([p(22, 0), p(0, 58)], fill=(0, 0, 0, 90), width=int(1.5 * U * SS))

    # Phone (rotated -8° around (54, 49.5)), drawn on its own layer and clipped by the pocket mouth.
    layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    ld = ImageDraw.Draw(layer)
    ld.rounded_rectangle([p(40, 26.5), p(68, 72.5)], radius=5 * U * SS, fill=(0x0B, 0x0C, 0x10, 255))
    ld.rounded_rectangle([p(42, 28.5), p(66, 70.5)], radius=3.4 * U * SS, fill=(0xFF, 0x3D, 0x5A, 255))
    ld.polygon([p(51.3, 38.4), p(60.6, 43.5), p(51.3, 48.6)], fill=(255, 255, 255, 255))
    ld.rounded_rectangle([p(50, 30.5), p(58, 32.1)], radius=0.8 * U * SS, fill=(0x0B, 0x0C, 0x10, 255))
    layer = layer.rotate(8, resample=Image.BICUBIC, center=p(54, 49.5))
    mask = Image.new("L", (W, W), 0)
    ImageDraw.Draw(mask).polygon([p(0, 68.19), p(108, 57.81), p(108, 0), p(0, 0)], fill=255)
    clipped = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    clipped.paste(layer, (0, 0), Image.composite(layer.split()[3], Image.new("L", (W, W), 0), mask))
    img.paste(clipped, (0, 0), clipped)

    # Pocket welt: shadow, band, highlight, mouth shadow, stitching.
    d = ImageDraw.Draw(img, "RGBA")
    d.polygon([p(28.6, 68.1), p(80.6, 63.1), p(81.4, 71.3), p(29.4, 76.3)], fill=(0, 0, 0, 89))
    d.polygon([p(28, 65.5), p(80, 60.5), p(80.8, 68.7), p(28.8, 73.7)], fill=(0x2F, 0x38, 0x52, 255))
    d.polygon([p(28, 65.5), p(80, 60.5), p(80.15, 62.1), p(28.15, 67.1)], fill=(255, 255, 255, 46))
    d.polygon([p(28, 65.1), p(80, 60.1), p(80, 61.5), p(28, 66.5)], fill=(0, 0, 0, 115))
    x0, y0, x1, y1 = 30.5, 67.7, 76.47, 63.25
    n = 14
    for i in range(n):
        t0, t1 = i / n, i / n + 0.55 / n
        d.line([p(x0 + (x1 - x0) * t0, y0 + (y1 - y0) * t0), p(x0 + (x1 - x0) * t1, y0 + (y1 - y0) * t1)],
               fill=(255, 255, 255, 115), width=int(0.8 * U * SS))

    # Android's adaptive icons show the middle 72 of the 108 units; frame it the same way.
    m = int(18 * U * SS)
    img = img.crop((m, m, W - m, W - m)).resize((S, S), Image.LANCZOS)
    img.save(out, "PNG")


if __name__ == "__main__":
    main(sys.argv[1])
