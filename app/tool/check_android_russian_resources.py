"""Verify Russian coverage and format arguments of app-owned Android resources."""

from collections import Counter
import json
from pathlib import Path
import re
import unittest
import xml.etree.ElementTree as ET


_RES = Path(__file__).resolve().parents[1] / "android/app/src/main/res"
_FORMAT = re.compile(r"%(?:\d+\$)?[a-zA-Z]+")


def _resources(directory):
    result = {}
    for path in sorted((_RES / directory).glob("*.xml")):
        for element in ET.parse(path).getroot():
            if element.tag not in {"string", "plurals", "string-array"}:
                continue
            if element.get("translatable") == "false":
                continue
            key = (element.tag, element.attrib["name"])
            if key in result:
                raise AssertionError(f"duplicate resource in {directory}: {key}")
            result[key] = element
    return result


def _arguments(element):
    return Counter(_FORMAT.findall("".join(element.itertext())))


class AndroidRussianResourcesTest(unittest.TestCase):
    def setUp(self):
        self.base = _resources("values")
        self.russian = _resources("values-ru")
        self.assertTrue(self.base, "default Android resources are missing")

    def test_every_translatable_entry_has_a_russian_counterpart(self):
        self.assertEqual(self.base.keys(), self.russian.keys())

    def test_spoken_pet_names_and_credits_match_the_included_pack(self):
        app = _RES.parents[4]
        catalog = json.loads((app / "lib/l10n/app_ru.arb").read_text())
        packs = {"deepy-whale": "botsPetDeepy", "whale-girl": "botsPetWhaleGirl", "pink-fish": "botsPetPinkFish"}
        for pet, key in packs.items():
            pack = json.loads((app / "assets/pets" / pet / "pack.json").read_text())
            self.assertEqual(catalog[key], pack["name"])
        self.assertEqual(catalog["botsPetSource"], "Персонажи русской сборки")

    def test_format_arguments_and_russian_plurals(self):
        for key in self.base.keys() & self.russian.keys():
            base, translated = self.base[key], self.russian[key]
            with self.subTest(resource=key):
                if key[0] != "plurals":
                    self.assertEqual(_arguments(translated), _arguments(base))
                    continue
                base_forms = {form.attrib["quantity"]: form for form in base}
                russian_forms = {form.attrib["quantity"]: form for form in translated}
                self.assertTrue({"one", "few", "many", "other"} <= russian_forms.keys())
                for quantity, form in russian_forms.items():
                    source = base_forms.get(quantity, base_forms["other"])
                    self.assertEqual(_arguments(form), _arguments(source), quantity)


if __name__ == "__main__":
    unittest.main()
