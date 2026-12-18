#!/usr/bin/env python3
"""Verify R8 usage and seeds for the concrete classes found in the APK.
Run after verify-ru200-manifest.py, in a build tree containing R8's outputs.
Writes a compact digest index, not the mapping or absolute machine paths.
"""
from pathlib import Path
import hashlib
import json
import re
import sys

if not __debug__ or len(sys.argv) != 4:
    sys.exit("verify-ru200-r8.py MANIFEST_REPORT.json MAPPING_DIR REPORT.json")
meta, directory, report = map(Path, sys.argv[1:])
data = json.loads(meta.read_text(encoding='utf-8'))
assert not data['not_defined'] and not data['missing_public_empty_constructor']
classes = set(data['components'])
assert classes and 'io.github.ccch1mneyyy.dsh_app.MainActivity' in classes
seeds = set((directory / 'seeds.txt').read_text(encoding='utf-8').splitlines())
usage = (directory / 'usage.txt').read_text(encoding='utf-8').splitlines()
missing = sorted(n for n in classes if n + ': ' + n.rsplit('.',1)[-1] + '()' not in seeds)
lost = set()
owner = None
for raw in usage:
    if not raw[:1].isspace():
        owner = raw[:-1] if raw.endswith(':') else None
        if owner is None and raw in classes:
            lost.add(raw)
    elif owner in classes:
        simple = owner.rsplit('.', 1)[-1]
        if re.search(r'(?:^|[\s:])(?:<init>|' + re.escape(simple) + r')\(\)$', raw.strip()):
            lost.add(owner)
def digest(f):
    with f.open('rb') as src:
        return hashlib.file_digest(src, 'sha256').hexdigest()
digests={n:digest(directory/n) for n in ('seeds.txt','usage.txt','mapping.txt')}
result={'input_reports_sha256':digests,'signed_manifest_report_sha256':digest(meta),
 'checked_execution_paths':len(classes),'constructors_not_in_seeds':missing,
 'removed_classes_or_constructors':sorted(lost)}
report.write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
assert not missing and not lost, result
print('R8: no executable manifest/initializer class or empty constructor lost;',len(classes),'constructors in seeds.')
