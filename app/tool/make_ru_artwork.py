#!/usr/bin/env python3
"""Rebuild the independent RU edition artwork (Pillow with WebP support).

The existing pack JSON supplies timing and hit-box structure only. No original
mascot artwork is read. Raster dimensions for named platform resources come
from sizes listed here or their tracking metadata, never from original pixels.
"""
# SPDX-License-Identifier: AGPL-3.0-only
import json
import math
import re
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw

APP = Path(__file__).resolve().parents[1]
ROOT = APP.parent
ASSETS = APP / "assets"
PET_NAMES = {
    "deepy-whale": ("Люмен", "#136B58", "#91E9C3"),
    "whale-girl": ("Орбита", "#4B3793", "#CCB8FF"),
    "pink-fish": ("Бит", "#A63C32", "#FFBD8F"),
}
PAL = {
    "default": ("#171740", "#5245C3", "#F6ECFF", "#88EBD7"),
    "frost": ("#C9F3E6", "#75CCD0", "#27335A", "#7C398F"),
    "ink": ("#303545", "#697084", "#FFFFFF", "#C9D2E6"),
    "night": ("#100F24", "#302957", "#DCD0FF", "#5DD4B0"),
}
# Original design: three ascending tiles (shell prompt) and an offset spark.
POLYS = {
    "body": [[(29, 58), (45, 58), (45, 49), (61, 49), (61, 40), (77, 40),
              (77, 56), (61, 56), (61, 65), (45, 65), (45, 74), (29, 74)]],
    "fin-layer": [[(31, 60), (43, 60), (43, 68), (31, 68)]],
    "belly-layer": [[(63, 42), (75, 42), (75, 50), (63, 50)]],
    "bubble-layer": [[(51, 27), (56, 32), (51, 37), (46, 32)]],
}


def cubic(points):
    """The shared geometry generator expects absolute M/C/Z SVG paths."""
    x, y = points[0]
    coords = f"M{x} {y}"
    for j, (u, v) in enumerate(points[1:] + points[:1]):
        x, y = points[j]
        coords += f"C{x} {y} {u} {v} {u} {v}"
    return coords + "Z"


def save_image(image, path):
    image.save(path)


def icon(size, variant="default", transparent=False, circular=False, adaptive=False):
    # Draw supersampled for crisp small launcher icons.
    n = size * 3
    rgb = PAL[variant]
    im = Image.new("RGBA", (n, n))
    d = ImageDraw.Draw(im)
    if not transparent:
        for y in range(n):
            t = y / n
            a, b = (tuple(int(c[i : i + 2], 16) for i in (1, 3, 5)) for c in rgb[:2])
            d.line((0, y, n, y), fill=tuple(round((1 - t) * x + t * z) for x, z in zip(a, b)))
        if circular:
            mask = Image.new("L", (n, n))
            ImageDraw.Draw(mask).ellipse((0, 0, n - 1, n - 1), fill=255)
            im.putalpha(mask)
    ratio = 1 if adaptive else 1.28
    for key, polygons in POLYS.items():
        color = rgb[2] if key == "body" else rgb[3]
        for polygon in polygons:
            d.polygon(
                [((54 + (x - 54) * ratio) * n / 108, (54 + (y - 54) * ratio) * n / 108)
                 for x, y in polygon],
                fill=color,
            )
    return im.resize((size, size), Image.Resampling.LANCZOS)


def svg_xml(mark, tile=False, mono=False):
    palette = PAL["default"]
    defs = []
    for name, color in zip(("tail", "fin", "belly", "bubble", "tile-bg"),
                           (mark, palette[3], palette[3], palette[3], palette[0])):
        end = palette[1] if name == "tile-bg" else color
        defs.append(f'<linearGradient id="{name}" gradientUnits="userSpaceOnUse" x1="10" y1="5" x2="98" y2="102">'
                    f'<stop offset="0" stop-color="{color}"/><stop offset="1" stop-color="{end}"/></linearGradient>')
    parts = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 108">',
             '<defs>' + "".join(defs) + '</defs>']
    if tile:
        parts.append('<path id="tile" fill="url(#tile-bg)" d="M23 0C10 0 0 10 0 23C0 23 0 85 0 85C0 98 10 108 23 108C23 108 85 108 85 108C98 108 108 98 108 85C108 85 108 23 108 23C108 10 98 0 85 0C85 0 23 0 23 0Z"/>')
    for name, fill in zip(POLYS, ("tail", "fin", "belly", "bubble")):
        if mono and name not in ("body", "bubble-layer"):
            continue
        d_attr = " ".join(map(cubic, POLYS[name]))
        parts.append(f'<path id="{name}" d="{d_attr}" fill="' + ("#FFFFFF" if mono else f"url(#{fill})") + '"/>')
    return "\n".join(parts + ['</svg>', ''])


def vector_xml(res, size, name):
    content = ['<?xml version="1.0" encoding="utf-8"?>',
               '<vector xmlns:android="http://schemas.android.com/apk/res/android"',
               f'    android:width="{size}dp" android:height="{size}dp"',
               f'    android:viewportWidth="{size}" android:viewportHeight="{size}">']
    # Notification slot: fill its available live area, unlike adaptive icon.
    factor = 1 if size == 108 else size / 57
    center = size / 2
    for key in ("body", "bubble-layer"):
        data = " ".join(cubic([(round(center + (x - 53) * factor, 3),
                                round(center + (y - 51) * factor, 3))
                               for x, y in p]) for p in POLYS[key])
        content.append(f'    <path android:fillColor="#FFFFFFFF" android:pathData="{data}"/>')
    (res / "drawable" / name).write_text("\n".join(content + ["</vector>", ""]), encoding="utf-8")


def icons():
    for name, mark, tile, mono in (
        ("glyph-light", "#2F255B", False, False), ("glyph-dark", "#E5D8FF", False, False),
        ("tile", "#F6ECFF", True, False), ("glyph-mono", "#FFFFFF", False, True)
    ):
        (ASSETS / "brand" / f"{name}.svg").write_text(svg_xml(mark, tile, mono), encoding="utf-8")
    subprocess.run([sys.executable, str(APP / "tool/make_brand_mark.py")], check=True)
    res = APP / "android/app/src/main/res"
    for suffix, density in zip(("mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"), (1, 1.5, 2, 3, 4)):
        dest = res / f"mipmap-{suffix}"
        for variant in PAL:
            name = "ic_launcher" + ("" if variant == "default" else "_" + variant)
            save_image(icon(round(48 * density), variant), dest / f"{name}.png")
            save_image(icon(round(48 * density), variant, circular=True), dest / f"{name}_round.png")
            save_image(icon(round(108 * density), variant, transparent=True, adaptive=True),
                       dest / f"{name}_foreground.png")
    vector_xml(res, 108, "ic_launcher_monochrome.xml")
    vector_xml(res, 24, "ic_stat_dsh.xml")
    for path in res.glob("drawable/ic_launcher*_background.xml"):
        variant = path.stem.removeprefix("ic_launcher").removesuffix("_background").lstrip("_") or "default"
        if variant in PAL:
            raw = path.read_text(encoding="utf-8")
            for old, new in zip(re.findall(r'android:color="#[0-9A-Fa-f]+"', raw), PAL[variant][:2]):
                raw = raw.replace(old, f'android:color="#FF{new[1:]}"', 1)
            path.write_text(raw, encoding="utf-8")
    for path in (APP / "ios/Runner/Assets.xcassets").glob("*/*.png"):
        if not path.parent.name.startswith(("AppIcon", "Launch")):
            continue
        with Image.open(path) as ref:
            size = ref.size
        variant = next((v for v in PAL if v in path.stem.lower()), "default")
        if "Mist" in path.stem:
            variant = "frost"
        im = icon(max(size), variant, transparent=not path.parent.name.startswith("AppIcon"))
        if path.parent.name.startswith("AppIcon"):
            im = im.convert("RGB")
        save_image(im.resize(size, Image.Resampling.LANCZOS), path)
    for side in ("AppScope", "entry/src/main"):
        for path in (APP / "ohos" / side / "resources/base/media").glob("*.png"):
            if path.name.startswith(("companion_widget_", "shortcut_")):
                continue
            with Image.open(path) as ref:
                size = ref.size
            variant = next((v for v in PAL if v in path.stem.lower()), "default")
            if "background" in path.stem:
                generated = Image.new("RGBA", size, PAL[variant][0])
            else:
                generated = icon(max(size), variant, transparent="foreground" in path.stem or "start_" in path.stem)
            save_image(generated.resize(size, Image.Resampling.LANCZOS), path)
    site = ROOT / "site/home/dist/assets"
    if site.is_dir():
        for path in ("dsh-go.svg", "dsh-go-pop.svg"):
            (site / path).write_text(svg_xml("#F6ECFF", tile=True), encoding="utf-8")
    share = ROOT / "site/share"
    (share / "favicon.svg").write_text(svg_xml("#F6ECFF", tile=True), encoding="utf-8")
    save_image(icon(180), share / "apple-touch-icon.png")
    page = share / "index.html"
    raw = page.read_text(encoding="utf-8")
    inline = (
        '<svg class="glyph" viewBox="29 27 48 47" aria-hidden="true">'
        + f'<path fill="currentColor" d="{cubic(POLYS["body"][0])}"/>'
        + f'<path fill="#2DB8A1" d="{cubic(POLYS["bubble-layer"][0])}"/>'
        + "</svg>"
    )
    raw = re.sub(r'<svg class="glyph"[^>]*>.*?</svg>', inline, raw, count=1, flags=re.S)
    page.write_text(raw, encoding="utf-8")


def pet_frame(w, h, pet, state, phase):
    _, dark, light = PET_NAMES[pet]
    im = Image.new("RGBA", (w, h))
    d = ImageDraw.Draw(im)
    sleep = any(s in state for s in ("sleep", "sway"))
    action = any(s in state for s in ("happy", "waking", "swim", "roam", "music", "tickle", "react"))
    dy = math.sin(phase) * (0.055 if action else 0.02)
    dx = math.cos(phase) * (0.05 if action else 0.016)
    px = lambda x, y: (round((x + dx) * (w - 1)), round((y + dy) * (h - 1)))
    box = lambda x, y, u, v: (px(x, y), px(u, v))
    stroke = max(1, round(min(w, h) * 0.035))
    d.ellipse(box(0.22, 0.81, 0.78, 0.94), fill=(12, 18, 56, 48))
    if pet == "deepy-whale":
        d.rounded_rectangle(box(0.15, 0.29, 0.85, 0.84), radius=max(1, int(h * 0.14)), fill=dark)
        d.rounded_rectangle(box(0.20, 0.32, 0.80, 0.75), radius=max(1, int(h * 0.12)), fill=light)
        d.line([px(0.48, 0.29), px(0.48, 0.13)], fill=dark, width=stroke * 2)
        d.ellipse(box(0.42, 0.08, 0.55, 0.19), fill=light, outline=dark, width=stroke)
    elif pet == "whale-girl":
        d.ellipse(box(0.15, 0.15, 0.85, 0.84), fill=dark)
        d.ellipse(box(0.21, 0.23, 0.79, 0.73), fill=light)
        d.arc(box(0.06, 0.44, 0.94, 0.79), 4, 172, fill="#E7DFFC", width=stroke * 2)
    else:
        d.polygon([px(0.50, 0.14), px(0.89, 0.49), px(0.50, 0.86), px(0.11, 0.49)], fill=dark)
        d.polygon([px(0.50, 0.23), px(0.78, 0.49), px(0.50, 0.76), px(0.22, 0.49)], fill=light)
    for x in (0.40, 0.60):
        if sleep:
            d.line([px(x - 0.034, 0.52), px(x + 0.034, 0.52)], fill="#211B37", width=stroke)
        else:
            d.ellipse(box(x - 0.030, 0.45, x + 0.030, 0.56), fill="#211B37")
    if "error" in state or "cry" in state:
        d.arc(box(0.44, 0.56, 0.56, 0.67), 190, 350, fill=dark, width=stroke)
    elif not sleep:
        d.arc(box(0.44, 0.52, 0.56, 0.65), 5, 175, fill=dark, width=stroke)
    return im


def pets():
    for pet, (label, _, _) in PET_NAMES.items():
        folder = ASSETS / "pets" / pet
        src = folder / "pack.json"
        pack = json.loads(src.read_text(encoding="utf-8"))
        # Change obvious identity fields while preserving IDs referenced by prefs and import logic.
        for key, value in {
            "name": label, "author": "DSH Go RU", "license": "AGPL-3.0-only",
            "source": "app/tool/make_ru_artwork.py",
        }.items():
            line = re.escape(json.dumps(pack[key], ensure_ascii=False))
            data = src.read_text(encoding="utf-8")
            data = re.sub(rf'("{key}"\s*:\s*){line}', lambda m: m[1] + json.dumps(value, ensure_ascii=False), data, count=1)
            src.write_text(data, encoding="utf-8")
        for name, clip in pack["animations"].items():
            cells = max(f["i"] for f in clip["frames"]) + 1
            w, h, cols = clip["frameW"], clip["frameH"], clip["cols"]
            sheet = Image.new("RGBA", (cols * w, math.ceil(cells / cols) * h))
            assert max(sheet.size) <= 4096, (pet, name, sheet.size)
            for i in range(cells):
                sheet.paste(pet_frame(w, h, pet, name, i * 2 * math.pi / cells), (i % cols * w, i // cols * h))
            # Lossless PNG with a common palette; original Android textures used indexed sheets as well.
            sheet = sheet.quantize(colors=128, method=Image.Quantize.FASTOCTREE)
            save_image(sheet, folder / clip["sheet"])
    for directory in (APP / "android/app/src/main/res/drawable-nodpi", APP / "ohos/entry/src/main/resources/base/media"):
        for path in directory.glob("companion_widget_*.png"):
            with Image.open(path) as ref:
                size = ref.size
            save_image(pet_frame(*size, "whale-girl", path.stem, 0), path)


def decorations():
    folder = ASSETS / "whale"
    data = json.loads((folder / "whale.json").read_text(encoding="utf-8"))
    w, h, cols = (data[k] for k in ("frameWidth", "frameHeight", "columns"))
    for lv in data["levels"]:
        n = lv["frames"]
        sheet = Image.new("RGBA", (min(n, cols) * w, math.ceil(n / cols) * h))
        for i in range(n):
            frame = Image.new("RGBA", (w, h))
            d = ImageDraw.Draw(frame)
            for j in range(3):
                height = (18 + 42 * (1 + math.sin(i * 2 * math.pi / max(1, n) + j * 1.9)) / 2)
                x = w / 2 + (j - 1) * 22
                d.rounded_rectangle((x - 6, h / 2 - height / 2, x + 6, h / 2 + height / 2),
                                    radius=5, fill=("#6D55BE", "#8B70DE", "#23B9A4")[j])
            sheet.paste(frame, (i % cols * w, i // cols * h))
        save_image(sheet, folder / lv["image"])
    for name, pet in (("star_whale.webp", "deepy-whale"), ("star_month1.webp", "whale-girl")):
        image = pet_frame(576, 576, pet, "happy", 0)
        image.save(ASSETS / "star" / name, lossless=True)


if __name__ == "__main__":
    icons()
    pets()
    decorations()
