"""Offline regressions for the Russian catalog, Android resources and embedded scene."""
from collections import Counter
import json
import re
from pathlib import Path
import unittest
from xml.etree import ElementTree as XML

APP = Path(__file__).resolve().parents[1]
L10N = APP / 'lib' / 'l10n'
NATIVE = APP / 'android' / 'app' / 'src' / 'main' / 'res'
FORMAT_ARGUMENT = re.compile(r'%(?:[0-9]+\$)?[A-Za-z]')


def read_arb(path):
    return json.loads(path.read_text(encoding='utf-8'))


def ui_strings(catalog):
    return {key: value for key, value in catalog.items() if not key.startswith('@')}


def resources(directory):
    pairs = {}
    for source in directory.glob('*.xml'):
        for node in XML.parse(source).getroot():
            name = node.get('name')
            if not name or node.tag not in {'string', 'plurals', 'string-array'}:
                continue
            if node.get('translatable') == 'false':
                continue
            if name in pairs:
                raise AssertionError(f'Duplicate Android string: {name}')
            pairs[name] = node
    return pairs


def args(node):
    return Counter(FORMAT_ARGUMENT.findall(''.join(node.itertext())))


class RussianLocalizationAudit(unittest.TestCase):
    def test_all_ui_keys_match_merged_l10n_catalog(self):
        ru = ui_strings(read_arb(L10N / 'app_ru.arb'))
        en = ui_strings(read_arb(L10N / 'app_en.arb'))
        zh = ui_strings(read_arb(L10N / 'app_zh.arb'))
        self.assertEqual(set(en), set(ru))
        self.assertEqual(set(en), set(zh))
        han = re.compile(r'[\u3400-\u9fff]')
        self.assertEqual([k for k, v in ru.items() if han.search(v)], [])
        parts = {}
        for source in (L10N / 'parts').glob('*_ru.arb'):
            area = ui_strings(read_arb(source))
            self.assertFalse(parts.keys() & area.keys(), str(source))
            parts.update(area)
        self.assertEqual(ru, parts)

    def test_safety_and_navigation_semantics_labels(self):
        raw = read_arb(L10N / 'app_ru.arb')
        template = read_arb(L10N / 'app_zh.arb')
        for key in ('mcpIndexedName', 'mcpIndexedValue', 'mcpIndexedDelete', 'mcpIndexedSecret'):
            expected = {'section': {'type': 'String'}, 'number': {'type': 'int'}}
            self.assertEqual(template['@' + key]['placeholders'], expected, key)
            self.assertIn('{section}', raw[key], key)
            self.assertIn('{number}', raw[key], key)
        self.assertEqual(raw['mediaPageOf'], '{index} из {count}')
        self.assertEqual(raw['pullRequestChecksShort'], 'Проверки: {passed} из {total}')
        self.assertEqual(raw['viewReplayPosition'], 'Позиция воспроизведения')
        short = {k: v for k, v in raw.items() if k.startswith('liveFocusChip')}
        self.assertEqual(len(short), 8)
        self.assertTrue(all(0 < len(v) <= 6 for v in short.values()), short)

    def test_native_ui_keys_and_format_args(self):
        en = resources(NATIVE / 'values')
        ru = resources(NATIVE / 'values-ru')
        self.assertEqual(set(en), set(ru))
        for key, template in en.items():
            actual = ru[key]
            self.assertEqual(actual.tag, template.tag, key)
            if template.tag == 'plurals':
                variants = {v.get('quantity'): args(v) for v in template}
                self.assertIn('other', variants, key)
                actual_quantities = {v.get('quantity') for v in actual}
                self.assertIn('other', actual_quantities, key)
                for variant in actual:
                    self.assertEqual(args(variant), variants.get(variant.get('quantity'), variants['other']), key)
            elif template.tag == 'string-array':
                self.assertEqual([args(v) for v in actual], [args(v) for v in template], key)
            else:
                self.assertEqual(args(actual), args(template), key)

    def test_bundled_whale_scene_exposes_localized_controls_not_canvas(self):
        html = (APP / 'assets' / 'whale_island' / 'index.html').read_text(encoding='utf-8')
        self.assertNotIn('<<<<<<<', html)
        self.assertIn('id="stage" aria-hidden="true"', html)
        self.assertIn('role="dialog" aria-modal="true" aria-labelledby="letterTitle" aria-describedby="letterBody1 letterBody2"', html)
        self.assertIn('id="toast" role="status" aria-live="polite"', html)
        for label in ('Прочитать письмо', 'Закрыть письмо', 'Торшер включён', 'Не удалось открыть трёхмерную сцену'):
            # esbuild defaults to ASCII strings; the shell itself is UTF-8.
            encoded = ''.join(c if c.isascii() else chr(92) + 'u' + format(ord(c), '04X') for c in label)
            self.assertTrue(label in html or encoded in html, f'Missing bundled copy: {label}')
        for code in ('missing_js_features', 'missing_webgl2', 'stage_error'):
            self.assertIn(code, html)
        bridge = (APP / 'lib' / 'ui' / 'whale_island' / 'whale_island_stage_sheet.dart').read_text(encoding='utf-8')
        self.assertIn("server.pageUrl(query: {'embed': '1', 'lang': language})", bridge)


if __name__ == '__main__':
    unittest.main()
