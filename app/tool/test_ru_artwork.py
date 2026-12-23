#!/usr/bin/env python3
"""Verify generated private-fork graphics without the omitted original art."""
# SPDX-License-Identifier: AGPL-3.0-only
import json
import math
import unittest
from xml.etree import ElementTree

from PIL import Image

from make_ru_artwork import APP, ASSETS, PAL, PET_NAMES


class ForkArtworkTest(unittest.TestCase):
    def test_all_builtin_pet_states_have_nonempty_valid_frames(self):
        for pet_id, (name, _, _) in PET_NAMES.items():
            parent = ASSETS / "pets" / pet_id
            pack = json.loads((parent / "pack.json").read_text(encoding="utf-8"))
            self.assertEqual(pack["id"], pet_id)
            self.assertEqual(pack["name"], name)
            if pack["source"] == "app/tool/make_ru_artwork.py":
                self.assertEqual(pack["license"], "AGPL-3.0-only")
                self.assertEqual(pack["author"], "DSH Go RU")
            else:
                self.assertEqual(pack["author"], "ccch1mneyyy" if pet_id == "pink-fish" else "DSH-TUI")
                self.assertIn("dsh-go", pack["license"])
            sheets = set()
            for name, clip in pack["animations"].items():
                with self.subTest(pet=pet_id, clip=name):
                    w, h, cols = clip["frameW"], clip["frameH"], clip["cols"]
                    cells = {f["i"] for f in clip["frames"]}
                    sheet = clip["sheet"]
                    self.assertNotIn(sheet, sheets)
                    sheets.add(sheet)
                    with Image.open(parent / sheet) as raster:
                        self.assertEqual(raster.size, (w * cols, math.ceil((max(cells) + 1) / cols) * h))
                        self.assertLessEqual(max(raster.size), 4096)
                        alpha = raster.convert("RGBA").getchannel("A")
                        for i in cells:
                            x, y = i % cols * w, i // cols * h
                            self.assertIsNotNone(alpha.crop((x, y, x + w, y + h)).getbbox())
                    self.assertEqual(clip["ms"], sum(f["ms"] for f in clip["frames"]))
            self.assertEqual(set(p.name for p in parent.glob("*.png")), sheets)
            for state, animations in pack["states"].items():
                self.assertTrue(animations, state)
                self.assertTrue(all(anim in pack["animations"] for anim in animations), state)

    def test_android_launcher_images_and_vectors(self):
        res = APP / "android/app/src/main/res"
        for suffix, density in zip(("mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"), (1, 1.5, 2, 3, 4)):
            for variant in PAL:
                base = "ic_launcher" if variant == "default" else f"ic_launcher_{variant}"
                for ending, expected in (("", 48), ("_round", 48), ("_foreground", 108)):
                    with self.subTest(density=suffix, variant=variant, mode=ending):
                        with Image.open(res / f"mipmap-{suffix}" / f"{base}{ending}.png") as im:
                            side = round(expected * density)
                            self.assertEqual(im.size, (side, side))
                            rgba = im.convert("RGBA")
                            self.assertIsNotNone(rgba.getchannel("A").getbbox())
                            if ending:
                                self.assertEqual(rgba.getpixel((0, 0))[3], 0)
        for p in list((ASSETS / "brand").glob("*.svg")) + list((res / "drawable").glob("ic_launcher*.xml")):
            with self.subTest(vector=p.name):
                ElementTree.parse(p)


if __name__ == "__main__":
    unittest.main()
