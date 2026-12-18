#!/usr/bin/env python3
"""Check the release hook against temporary package caches, never the phone DB."""
from pathlib import Path
from tempfile import TemporaryDirectory
import hashlib, shutil,sys,subprocess
if not __debug__: raise SystemExit('Do not use -O')
root = Path(__file__).resolve().parents[1]
paths=['tooling/prepare-ru-sqlite.py','runtime/native-deps/sqlite3-3.9.1/libsqlite3.arm64.android.so','app/pubspec.lock']
def run(expected):
 x = subprocess.run([sys.executable,'-I',str(p/paths[0])], capture_output=True)
 assert (x.returncode==0)==expected
with TemporaryDirectory() as temporary:
 p=Path(temporary)
 for name in paths:
  (p/name).parent.mkdir(parents=True,exist_ok=True)
  shutil.copyfile(root/name,p/name)
 run(True); run(True)
 target=p/'app/.dart_tool/hooks_runner/shared/sqlite3/build/download-e684ef86/libsqlite3.so'
 assert target.read_bytes()==(p/paths[1]).read_bytes()
 target.write_bytes(b'broken');run(False)
 target.unlink()
 target.symlink_to((p/paths[1]).resolve());run(False);target.unlink()
 (p/paths[1]).write_bytes(b'broken');run(False)
 shutil.copyfile(root/paths[1],p/paths[1])
 lock=p/paths[2];lock.write_text(lock.read_text().replace('version: "3.9.1"','version: "0.0.01"'));run(False)
print('SQLite 3.9.1: empty hook, reusable hook, damaged destination, symlink, invalid SHA and changed package version: PASS')
