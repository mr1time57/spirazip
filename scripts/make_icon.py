#!/usr/bin/env python3
"""Generate the SpiraZip app icon (1024x1024 RGB PNG, full-bleed, no alpha).

Usage:
    python3 scripts/make_icon.py [--output PATH] [--preview PATH]

Design: dark liquid-glass obsidian/slate full-bleed background with a subtle cyan
glow, a stack of frosted archive sheets with a folded corner, and a metallic
titanium zipper with a cyan-tinted pull tab.
"""
import argparse
import math
import os
from PIL import Image, ImageDraw, ImageFilter

SIZE = 1024
SS = 2  # supersampling factor
W = SIZE * SS


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(len(a)))


def build_background():
    top = (7, 12, 18)
    bottom = (18, 29, 40)
    img = Image.new("RGB", (W, W), top)
    px = img.load()
    cx, cy = W * 0.5, W * 0.46
    max_r = W * 0.78
    for y in range(W):
        t = y / (W - 1)
        base = lerp(top, bottom, t ** 0.9)
        for x in range(W):
            dx = x - cx
            dy = y - cy
            dist = math.sqrt(dx * dx + dy * dy) / max_r
            glow = max(0.0, 1.0 - dist)
            glow = glow * glow * 0.85
            # cyan glow blended over base
            r = base[0] + int(24 * glow)
            g = base[1] + int(112 * glow)
            b = base[2] + int(128 * glow)
            # faint diagonal glass sheen from top-left
            sheen = max(0.0, 1.0 - abs((x + y) - W * 0.55) / (W * 0.34))
            sheen = sheen * sheen * 26
            px[x, y] = (
                min(255, r + int(sheen)),
                min(255, g + int(sheen * 1.1)),
                min(255, b + int(sheen * 1.2)),
            )
    return img.convert("RGBA")


def rounded_sheet(size_w, size_h, fill, outline, outline_width, radius, fold_fill=None):
    w = size_w + 8
    h = size_h + 8
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.rounded_rectangle([4, 4, 4 + size_w, 4 + size_h], radius=radius, fill=fill, outline=outline, width=outline_width)
    if fold_fill is not None:
        fold = int(min(size_w, size_h) * 0.16)
        x0 = 4 + size_w
        y0 = 4
        d.polygon([(x0, y0 + fold), (x0 - fold, y0), (x0 - fold, y0 + fold)], fill=fold_fill)
        # crease line
        d.line([(x0 - fold, y0 + fold), (x0, y0 + fold)], fill=outline, width=max(2, outline_width // 2))
    return layer


def place_rotated(canvas, layer, center, angle):
    rotated = layer.rotate(angle, resample=Image.BICUBIC, expand=True)
    x = int(center[0] - rotated.width / 2)
    y = int(center[1] - rotated.height / 2)
    canvas.alpha_composite(rotated, (x, y))


def draw_zipper(canvas):
    d = ImageDraw.Draw(canvas)
    cx = W // 2
    top_y = int(W * 0.22)
    bottom_y = int(W * 0.80)

    # Drop shadow under the zipper
    shadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle([cx - 108, top_y + 10, cx + 108, bottom_y + 10], radius=60, fill=(0, 0, 0, 130))
    shadow = shadow.filter(ImageFilter.GaussianBlur(26))
    canvas.alpha_composite(shadow)

    rail_w = 30
    gap = 62
    # Two metallic rails
    for side in (-1, 1):
        x0 = cx + side * gap - rail_w // 2
        x1 = x0 + rail_w
        d.rounded_rectangle([x0, top_y, x1, bottom_y], radius=15, fill=(96, 112, 124, 255))
        d.rounded_rectangle([x0 + 5, top_y, x1 - 5, bottom_y], radius=10, fill=(176, 196, 208, 255))
        d.rounded_rectangle([x0 + 10, top_y + 8, x0 + 15, bottom_y - 8], radius=3, fill=(236, 246, 250, 255))
        # cyan edge accent on inner side
        inner_x = x1 - 4 if side < 0 else x0 + 1
        d.rounded_rectangle([inner_x, top_y + 4, inner_x + 4, bottom_y - 4], radius=2, fill=(86, 204, 222, 200))

    # Interlocking teeth
    step = 46
    tooth_h = 22
    tooth_w = 84
    y = top_y + 16
    index = 0
    while y + tooth_h < bottom_y - 16:
        if index % 2 == 0:
            x0 = cx - gap + 8
        else:
            x0 = cx + gap - 8 - tooth_w
        d.rounded_rectangle([x0, y, x0 + tooth_w, y + tooth_h], radius=8, fill=(150, 226, 238, 255), outline=(52, 104, 118, 255), width=3)
        d.rounded_rectangle([x0 + 8, y + 5, x0 + tooth_w - 8, y + 10], radius=3, fill=(232, 250, 253, 220))
        y += step
        index += 1

    # Slider body
    slider_w = 200
    slider_h = 240
    sx0 = cx - slider_w // 2
    sy0 = int(W * 0.36)
    d.rounded_rectangle([sx0 - 6, sy0 - 6, sx0 + slider_w + 6, sy0 + slider_h + 6], radius=54, fill=(24, 40, 52, 255))
    d.rounded_rectangle([sx0, sy0, sx0 + slider_w, sy0 + slider_h], radius=48, fill=(168, 190, 204, 255))
    d.rounded_rectangle([sx0 + 10, sy0 + 10, sx0 + slider_w - 10, sy0 + 96], radius=40, fill=(226, 240, 247, 235))
    d.rounded_rectangle([sx0 + 26, sy0 + 118, sx0 + slider_w - 26, sy0 + slider_h - 34], radius=32, fill=(38, 58, 72, 255))
    # cyan core light on slider
    d.rounded_rectangle([sx0 + 46, sy0 + 136, sx0 + slider_w - 46, sy0 + 176], radius=20, fill=(92, 210, 228, 235))

    # Pull tab hanging below the slider
    tab_w = 92
    tab_h = 236
    tx0 = cx - tab_w // 2
    ty0 = sy0 + slider_h - 10
    d.rounded_rectangle([tx0 - 5, ty0 - 5, tx0 + tab_w + 5, ty0 + tab_h + 5], radius=46, fill=(22, 38, 50, 255))
    d.rounded_rectangle([tx0, ty0, tx0 + tab_w, ty0 + tab_h], radius=40, fill=(142, 176, 194, 255))
    d.rounded_rectangle([tx0 + 8, ty0 + 8, tx0 + tab_w - 8, ty0 + tab_h - 8], radius=34, fill=(196, 222, 234, 255))
    # hole in the pull tab
    hole_w = 36
    hole_h = 78
    hx0 = cx - hole_w // 2
    hy0 = ty0 + tab_h - hole_h - 30
    d.rounded_rectangle([hx0, hy0, hx0 + hole_w, hy0 + hole_h], radius=18, fill=(16, 28, 38, 255))
    d.rounded_rectangle([hx0 + 4, hy0 + 4, hx0 + hole_w - 4, hy0 + hole_h - 4], radius=14, fill=(10, 18, 26, 255))


def build_icon():
    canvas = build_background()

    # Frosted archive sheets behind the zipper (back to front)
    back = rounded_sheet(int(W * 0.50), int(W * 0.58), (92, 148, 172, 52), (150, 214, 232, 110), 6, 54)
    place_rotated(canvas, back, (W * 0.455, W * 0.50), 12)

    middle = rounded_sheet(int(W * 0.50), int(W * 0.60), (48, 92, 116, 128), (170, 226, 240, 150), 6, 54)
    place_rotated(canvas, middle, (W * 0.545, W * 0.505), -9)

    front = rounded_sheet(
        int(W * 0.52),
        int(W * 0.615),
        (17, 34, 47, 242),
        (126, 208, 228, 230),
        9,
        58,
        fold_fill=(38, 74, 94, 255),
    )
    place_rotated(canvas, front, (W * 0.50, W * 0.505), 0)

    # Soft glow on the front sheet's inner edge
    glow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.rounded_rectangle([int(W * 0.26), int(W * 0.215), int(W * 0.74), int(W * 0.795)], radius=64, outline=(70, 200, 222, 90), width=14)
    glow = glow.filter(ImageFilter.GaussianBlur(22))
    canvas.alpha_composite(glow)

    draw_zipper(canvas)

    # Final gentle vignette so the edges stay rich and full-bleed
    vignette = Image.new("L", (W, W), 0)
    vd = ImageDraw.Draw(vignette)
    vd.ellipse([-int(W * 0.18), -int(W * 0.18), int(W * 1.18), int(W * 1.18)], fill=255)
    vignette = vignette.filter(ImageFilter.GaussianBlur(W * 0.06))
    dark = Image.new("RGBA", (W, W), (4, 8, 12, 255))
    # Multiply-ish darkening at the very corners
    darkened = Image.composite(canvas, Image.blend(canvas, dark, 0.35), vignette)
    canvas = darkened

    icon = canvas.convert("RGB").resize((SIZE, SIZE), Image.LANCZOS)
    return icon


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", default=None)
    parser.add_argument("--preview", default=None)
    args = parser.parse_args()

    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    output = args.output or os.path.join(root, "App", "Assets.xcassets", "AppIcon.appiconset", "AppIcon-1024.png")
    os.makedirs(os.path.dirname(output), exist_ok=True)

    icon = build_icon()
    assert icon.size == (SIZE, SIZE), icon.size
    assert icon.mode == "RGB", icon.mode
    icon.save(output, format="PNG", optimize=True)
    print("icon written:", output, icon.size, icon.mode, os.path.getsize(output), "bytes")

    if args.preview:
        os.makedirs(os.path.dirname(args.preview), exist_ok=True)
        icon.resize((256, 256), Image.LANCZOS).save(args.preview, format="PNG")
        print("preview written:", args.preview)


if __name__ == "__main__":
    main()
