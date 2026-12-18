#!/usr/bin/env python3
"""Draw independent static room previews when a live 3D capture is unavailable."""
# SPDX-License-Identifier: AGPL-3.0-only
import argparse
import math
from pathlib import Path

from PIL import Image, ImageDraw

THEMES = {
    "cream_studio": ("#292040", "#735370", "#ecd8bd", "#bb8875", "#e4ba87", "#f5e9c9"),
    "midnight_galaxy": ("#141a37", "#454880", "#726db0", "#404578", "#dec6a0", "#f9deaa"),
    "forest_letter": ("#0c231c", "#235448", "#88a88a", "#506b59", "#e1c87f", "#ebeea0"),
    "sunset_amber": ("#382134", "#93535f", "#dd9873", "#8d5d68", "#f6cb8c", "#fee2a9"),
    "deepsea_cabin": ("#091e33", "#1f4861", "#659fae", "#375b74", "#89d6cb", "#bbebe9"),
    "sakura_loft": ("#2e203a", "#75566f", "#d7a6c3", "#9f7293", "#fad2d2", "#f9e4d1"),
}


def room(size, theme, cutout):
    bg1, bg2, wall, floor, trim, window = THEMES[theme]
    width, height = size
    big = (width * 2, height * 2)
    pic = Image.new("RGBA", big)
    d = ImageDraw.Draw(pic)
    if not cutout:
        a, b = ([int(c[i:i+2], 16) for i in (1, 3, 5)] for c in (bg1, bg2))
        for y in range(big[1]):
            t = y / (big[1] - 1)
            d.line((0, y, big[0], y), fill=tuple(round(u * (1 - t) + v * t) for u, v in zip(a, b)))
    # Use one logical 640 × 400 drawing area; larger PNG cutouts are airier.
    k = min(big[0] / 640, big[1] / 400) * (0.85 if cutout else 1)
    ox, oy = (big[0] - 640 * k) / 2, (big[1] - 400 * k) / 2
    xy = lambda x, y: (round(ox + k * x), round(oy + k * y))
    bounds = lambda x, y, z, t: (*xy(x,y), *xy(z,t))
    poly = lambda p, color: d.polygon([xy(x, y) for x,y in p], fill=color)
    line = lambda p, color, w: d.line([xy(x,y) for x,y in p], fill=color, width=max(1, round(w*k)), joint="curve")
    d.ellipse(bounds(98, 294, 557, 345), fill=(12, 16, 29, 65 if cutout else 120))
    poly([(109, 276), (309, 357), (551, 269), (551, 285), (309, 373), (109, 291)], bg1)
    poly([(109, 276), (305, 200), (551, 269), (309, 357)], floor)
    poly([(109, 276), (109, 130), (305, 53), (305, 200)], wall)
    poly([(305, 53), (551, 117), (551, 269), (305, 200)], bg2)
    line([(109, 130), (305, 53), (551, 117)], trim, 3)
    line([(109, 276), (305, 200), (551, 269)], bg1, 3)
    for start in range(162, 432, 45):
        end = start - 18
        line([(start, 292 + max(0, start - 180) * .17), (end + 180, 222 + max(0, end - 180) * .23)], bg2, .8)

    d.rounded_rectangle(bounds(140, 133, 250, 205), radius=round(12*k), fill=trim)
    d.rounded_rectangle(bounds(146, 139, 244, 199), radius=round(9*k), fill=window)
    poly([(147, 189), (175, 160), (198, 188), (222, 170), (243, 196), (147, 197)], bg2)
    line([(195, 140), (195, 199)], trim, 4)
    for px, py in [(163, 151), (178, 146), (216, 157), (232, 149)]:
        d.ellipse(bounds(px-1,py-1,px+1,py+1), fill=bg2)

    poly([(355, 228), (487, 262), (527, 246), (403, 210)], trim)
    poly([(355, 228), (487, 262), (487, 269), (355, 236)], bg1)
    line([(370,234),(370,270)], bg1, 6)
    line([(479,262),(479,297)], bg1, 6)
    d.rounded_rectangle(bounds(390, 193, 454, 237), radius=round(6*k), fill=bg1)
    d.rounded_rectangle(bounds(395, 198, 449, 232), radius=round(3*k), fill=wall)
    for j in range(3):
        y=205+j*6
        line([(401,y),(427 + (j%2)*13,y)], trim, 2)
    d.ellipse(bounds(451, 240, 475, 248), fill=window)
    line([(490, 244), (490, 202), (474, 193)], trim, 3)
    poly([(467, 191), (481, 190), (487, 203), (463, 204)], window)

    d.ellipse(bounds(172, 271, 357, 319), fill=bg2, outline=trim, width=round(k*2.5))
    d.rounded_rectangle(bounds(215, 243, 298, 297), radius=round(k*12), fill="#225854")
    d.rounded_rectangle(bounds(222, 250, 291, 285), radius=round(k*9), fill="#94e6c1")
    line([(243, 245), (243, 226)], "#225854", 4)
    poly([(243, 218), (253, 226), (243, 232), (233, 226)], window)
    for x in (243, 271):
        d.ellipse(bounds(x-3,260,x+3,267), fill="#142044")
    d.arc(bounds(249,258,265,276),0,180,fill="#142044",width=round(k*2))
    # A small independent furnishing and plant, retained as decorative affordances.
    poly([(146, 249), (173, 249), (168, 273), (151, 273)], trim)
    for a in (0.25,0.9,1.8):
        x = 159 + math.cos(a*3.5)*17
        y = 238 - math.sin(a*1.7)*19
        line([(159,249),(x,y)], "#568975", 4)
        d.ellipse(bounds(x-5,y-7,x+6,y+4), fill="#6fbc96")
    d.polygon([xy(466, 137), xy(474, 146), xy(466, 155), xy(458, 146)], fill=trim)
    return pic.resize(size, Image.Resampling.LANCZOS) if cutout else pic.convert("RGB").resize(size, Image.Resampling.LANCZOS)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, default=Path(__file__).resolve().parents[1]/"assets/whale_island")
    args = parser.parse_args()
    for kind, size in (("covers", (640, 400)), ("cutouts", (720, 590))):
        dest = args.output / kind
        dest.mkdir(parents=True, exist_ok=True)
        for key in THEMES:
            im = room(size, key, cutout=(kind == "cutouts"))
            im.save(dest / f"{key}.webp", quality=93, method=6)
    print("Generated 6 covers and 6 transparent cut-outs from independent artwork")
