#!/usr/bin/env python3
"""Verify the release keeps the prior source's native, engine and packaged assets.

Usage: python3 -I tooling/check-ru203-change-scope.py VERIFIED-RU.2-OWNER.zip OUTPUT.json
Only compared delivery names, hashes and counts are reported; no file content.
"""
import hashlib,json,sys,zipfile
from pathlib import Path

base_hash='9b321166d80740ce8434a790408a536f792a5b9220e021cea5a09896f63b2be8'
root=Path(__file__).resolve().parents[1]
reference,report=map(Path,sys.argv[1:])
if not __debug__:
    raise SystemExit('Run without -O')

def checksum(file):
    with file:
        return hashlib.file_digest(file,'sha256').hexdigest()

assert checksum(reference.open('rb'))==base_hash
sections={
    'android': ('app/android/',),
    'runtime': ('runtime/',),
    'assets': ('app/assets/',),
    'provider-libs': ('packages/',),
    'owner-files': ('signing-private/',),
}
excluded={
    'app/android/local.properties',
    'app/android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java',
}
def local_source_file(path):
    return path.is_file() and not any(p in {
        'build','.cxx','.dart_tool','.gradle','.kotlin','node_modules','__pycache__',
    } for p in path.relative_to(root).parts)
names={}
with zipfile.ZipFile(reference) as z:
    all_files={i.filename for i in z.infolist() if not i.is_dir()}
    # Prefer a path present in input; no replacement with working files.
    anchors=[n[:-len('app/pubspec.lock')] for n in all_files if n.endswith('/app/pubspec.lock') or n=='app/pubspec.lock']
    assert len(anchors)==1, 'Cannot determine release tree'
    anchor=anchors[0]
    for part,roots in sections.items():
        src=sorted(n[len(anchor):] for n in all_files if n.startswith(anchor) and n[len(anchor):].startswith(roots)
                   and n[len(anchor):] not in excluded)
        for n in src:
            local=root/n
            assert local.is_file() and not local.is_symlink(), f'missing {part} path'
            assert checksum(local.open('rb'))==checksum(z.open(anchor+n)), f'changed {part} path'
        # Fail on new source under the packaged surfaces as well as edits.
        # Only generated intermediates listed above are not release inputs.
        additions={
            p.relative_to(root).as_posix() for folder in roots for p in (root/folder).rglob('*')
            if local_source_file(p)
        }-set(src)-excluded
        assert not additions, f'unexpected files in {part}'
        names[part]=len(src)
    locked='app/pubspec.lock'
    assert checksum((root/locked).open('rb'))==checksum(z.open(anchor+locked))
assert names['android']>20 and names['runtime']>100 and names['assets']>25 and names['provider-libs']>10 and names['owner-files']==4,names
report.write_text(json.dumps({'reference_sha256':base_hash,'checked_unchanged_files':names,'pubspec_lock_unchanged':True},
                             indent=2)+'\n',encoding='utf-8')
print('Protected ru.2 source payload matches:',', '.join(f'{k}: {v}' for k,v in names.items()))
