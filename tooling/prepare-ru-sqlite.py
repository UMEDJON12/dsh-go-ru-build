#!/usr/bin/env python3
"""Prime the pinned sqlite3.dart ARM64 native hook with a verified release asset.

Standard Flutter/Dart code and open-source dependencies are untouched. The
hook rechecks the exact SHA-256 before reusing this file. No network access.
"""
import hashlib
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
PIN = 'e684ef8646ffd48b95bae58bf29c55ffd85acebac2a7118ffde9fd02df37d629'
SOURCE = ROOT / 'runtime/native-deps/sqlite3-3.9.1/libsqlite3.arm64.android.so'
if __name__ == '__main__':
    lock = (ROOT / 'app/pubspec.lock').read_text(encoding='utf-8')
    pinned = re.search(r'(?ms)^  sqlite3:\s*\n((?:    [^\n]*\n)+)', lock)
    if not pinned or 'version: "3.9.1"' not in pinned[1]:
        sys.exit('Версия sqlite3 изменилась. Обновите проверенный комплект перед сборкой.')
    data = SOURCE.read_bytes()
    if hashlib.sha256(data).hexdigest() != PIN:
        sys.exit('Нарушена целостность SQLite ARM64.')
    directory = ROOT / 'app/.dart_tool/hooks_runner/shared/sqlite3/build' / ('download-' + PIN[:8])
    target = directory / 'libsqlite3.so'
    if not target.resolve().is_relative_to(ROOT / 'app/.dart_tool') or target.is_symlink():
        sys.exit('Путь кэша SQLite небезопасен.')
    directory.mkdir(parents=True, exist_ok=True)
    if not target.exists():
        with target.open('xb') as output:
            output.write(data)
    if hashlib.sha256(target.read_bytes()).hexdigest() != PIN:
        sys.exit('Неверный файл в кэше SQLite. Удалите только производный кэш этого пакета.')
    print('SQLite 3.9.1 ARM64: SHA-256 проверена.')

