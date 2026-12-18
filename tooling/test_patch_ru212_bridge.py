import copy
import importlib.util
import io
import json
from pathlib import Path
import tarfile
import tempfile
import unittest
from unittest.mock import patch

_SPEC = importlib.util.spec_from_file_location(
    'ru_bridge', Path(__file__).with_name('patch-ru212-bridge.py'))
ru = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(ru)


class BridgeBundleTest(unittest.TestCase):
    def test_journal_compatible_guest_with_exact_replacement_and_new_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            old = root / 'base.tar.xz'
            new = root / 'new.tar.xz'
            original = {
                ru.INFO: json.dumps({'runtimeVersion': ru.BASE_VERSION}).encode(),
                ru.PREFIX + 'lib/agents/commands.js': b'old engine',
                'root/.config/preferences': b'untouched config',
                'root/.dsh/chats/fixture': b'untouched fixture chat',
            }

            with tarfile.open(old, 'w:xz', format=tarfile.GNU_FORMAT) as archive:
                parent = tarfile.TarInfo(ru.PREFIX + 'lib/agents')
                parent.type = tarfile.DIRTYPE
                archive.addfile(parent)
                for name, content in original.items():
                    file = tarfile.TarInfo(name)
                    file.size = len(content)
                    file.mode = 0o600 if name.startswith('root/') else 0o644
                    file.mtime = 1770200000
                    archive.addfile(file, io.BytesIO(content))
                link = tarfile.TarInfo('usr/local/bin/dsh')
                link.type = tarfile.SYMTYPE
                link.linkname = '../../../opt/dsh/bin/dsh'
                archive.addfile(link)

            meta = json.loads((ru.ASSETS / 'manifest.json').read_text())
            upgrade = copy.deepcopy(meta['upgrade'])
            items = {ru.PREFIX + 'lib/agents/commands.js': b'new engine',
                     ru.NEW: b'new module'}
            with patch.object(ru, 'BASE_SHA', ru.digest(old)):
                ru.patch(old, new, meta, items)
            ru.verify(new, meta, items)
            self.assertEqual(meta['upgrade'], upgrade)
            self.assertNotEqual(meta['runtimeVersion'], ru.BASE_VERSION)
            self.assertNotEqual(ru.bridge_version(items),
                                ru.bridge_version({**items, ru.NEW: b'different module'}))
            with tarfile.open(new, 'r:xz') as archive:
                for name in original:
                    if name.startswith('root/'):
                        self.assertEqual(archive.extractfile(name).read(), original[name])
                        self.assertEqual(archive.getmember(name).mode, 0o600)
                self.assertEqual(archive.getmember('usr/local/bin/dsh').linkname,
                                 '../../../opt/dsh/bin/dsh')
            with self.assertRaisesRegex(ValueError, 'Отпечаток'):
                ru.verify(new, meta, {**items, ru.NEW: b'different module'})
            with self.assertRaisesRegex(ValueError, 'границы'):
                ru.verify(new, {**meta, 'upgrade': {**upgrade, 'baseId': 'bad'}}, items)
            with self.assertRaisesRegex(ValueError, 'неизменённый'):
                ru.patch(old, new, meta, items)


if __name__ == '__main__':
    unittest.main()
