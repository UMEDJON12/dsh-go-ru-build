#!/usr/bin/env python3
"""Verify actual compiled APK strings (including Russian plurals) after optimization.
The separate catalog checker covers all source keys, including unused originals.
"""
import json
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

if not __debug__ or len(sys.argv) != 4:
    raise SystemExit('python3 -I tooling/verify-ru200-resources.py RELEASE.apk ANDROID_BUILD_TOOLS OUTPUT.json')
apk, tools, report = map(Path, sys.argv[1:])
project = Path(__file__).resolve().parents[1]
resources = project / 'app/android/app/src/main/res'
def names(folder):
    return {element.tag + '/' + element.attrib['name'] for p in (resources / folder).glob('*.xml')
            for element in ET.parse(p).getroot() if element.tag in ('string','plurals')
            and element.get('translatable')!='false'}
ru = names('values-ru')
assert names('values') == ru and len(ru) == 448
data = subprocess.check_output([tools/'aapt2','dump','resources',apk], text=True)
sections = re.findall(r'(?ms)^    resource 0x[0-9a-f]+ ((?:string|plurals)/\S+)\s*\n(.*?)(?=^    resource |^  type |\Z)',data)
shipped = {k:body for k,body in sections if k in ru}
assert len(shipped)>400
plurals = []
for k, body in sorted(shipped.items()):
    m = re.search(r'(?ms)^      \(ru\) (.*?)(?=^      \(|\Z)', body)
    assert m and m[1].strip() not in ('""',''), k
    if k.startswith('plurals/'):
        assert {'one','few','many','other'} <= set(re.findall(r'(?m)^ +([a-z]+)="[^"\n]+',m[1])), k
        plurals.append(k)
assert len(plurals)==6
# Keep the precise name of the keyboard ownership action in the packaged APK.
assert re.search(r'(?m)^      \(ru\) "Уточнить задание"', shipped['string/overlay_steer_hint'])
assert re.search(r'(?m)^      \(ru\) "Отправить"', shipped['string/overlay_send'])
missing = sorted(ru-set(shipped))
# Optimizer drops source keys with no reachable references. Report them by name.
# Manually review if a source reference still appears in reachable code.
sources = [f.read_text() for f in (project / 'app/android/app/src/main').rglob('*') if f.is_file() and f.suffix in ('.java','.kt')]
possible = [k for k in missing if any(re.search(r'\bR\.'+re.escape(k.replace('/','.'))+r'\b',s) for s in sources)]
print('Native APK: all',len(shipped),'retained names have Russian values;',
      len(plurals),'plurals;',len(missing),'not retained;',len(possible),'possible references to review.')
report.write_text(json.dumps({'count_source':len(ru),'count_retained':len(shipped),'russian_values':len(shipped),
    'russian_plurals':plurals,'not_retained':missing,'manual_check':possible},ensure_ascii=False,indent=2)+'\n')

