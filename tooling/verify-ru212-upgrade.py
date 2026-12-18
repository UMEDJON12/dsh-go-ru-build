#!/usr/bin/env python3
"""Compare signed APK identity and version: this statically verifies upgrade eligibility, not a device install."""
import pathlib
import re
import subprocess
import sys
import zipfile
if not __debug__:
    raise SystemExit('Python -O must not disable release checks.')
if len(sys.argv) != 4:
    raise SystemExit('usage: verify-ru-upgrade.py PUBLISHED.apk NEW.apk ANDROID_BUILD_TOOLS')
old,new,tools=map(pathlib.Path,sys.argv[1:])
expected_cert='6fee8859f34c878f0d951a724f60791695c9345097aa75ac59f6e75b891be6b2'
expected_package='com.umedjon.dshgo.ru'
def tool(name,*args):
    return subprocess.check_output([str(tools/name),*map(str,args)],text=True)
def identity(apk):
    badge=tool('aapt2','dump','badging',apk)
    assert re.search(r"^native-code: 'arm64-v8a'\s*$",badge,re.M)
    assert "application-label:'DSH Go RU'" in badge
    p=re.findall(r"(?m)^package: name='([^']+)' versionCode='([0-9]+)' versionName='([^']+)'",badge)
    assert len(p)==1
    cert=re.findall(r'(?im)^Signer #\d+ certificate SHA-256 digest: ([a-f0-9]{64})\s*$',tool('apksigner','verify','--verbose','--print-certs',apk))
    assert len(cert)==1 and cert[0]==expected_cert
    pkg,code,version=p[0]
    assert pkg==expected_package
    return int(code),version
previous,v0=identity(old);current,v1=identity(new)
assert previous == 12140046 and v0 == '2.1.0-ru.1' and current == previous + 1
assert v1=='2.1.0-ru.2' and current == 12140047
print(f'Android upgrade identity matches: {expected_package} | {v0} ({previous}) → {v1} ({current}) | same verified release certificate; ARM64 only.')

def arm64_libraries(apk):
    with zipfile.ZipFile(apk) as archive:
        return {name for name in archive.namelist()
                if name.startswith('lib/arm64-v8a/') and name.endswith('.so')}

previous_libraries = arm64_libraries(old)
current_libraries = arm64_libraries(new)
assert len(previous_libraries) == 21, 'Исходный APK не соответствует полному набору библиотек ru.1.'
assert previous_libraries <= current_libraries, sorted(previous_libraries - current_libraries)
print(f'ARM64 library inventory: all {len(previous_libraries)} libraries retained; '
      f'{len(current_libraries)} total.')

# Compare all members of packaged guest snapshots, not merely the manifest.
# No extracted path is interpreted as a path on the host.
import hashlib
import importlib.util
import json
import tarfile

bridge_spec = importlib.util.spec_from_file_location(
    'ru_hive_bridge', pathlib.Path(__file__).with_name('patch-ru212-bridge.py'))
bridge = importlib.util.module_from_spec(bridge_spec)
bridge_spec.loader.exec_module(bridge)

def guest_snapshot(apk):
    files = {}
    with zipfile.ZipFile(apk) as archive:
        spec = json.loads(archive.read('assets/runtime/manifest.json'))
        bridge.manifest_guard(spec)
        with archive.open('assets/runtime/'+spec['rootfs']) as stream, tarfile.open(
                fileobj=stream, mode='r|xz') as rootfs:
            for member in rootfs:
                assert member.name not in files, member.name
                content = None
                if member.isreg():
                    sha = hashlib.sha256()
                    with rootfs.extractfile(member) as entry:
                        for block in iter(lambda: entry.read(65536), b''):
                            sha.update(block)
                    content = sha.hexdigest()
                files[member.name] = (member.type, member.mode, member.uid, member.gid,
                                      member.mtime, member.linkname, member.size, content)
    return spec, files

before, old_guest = guest_snapshot(old)
after, new_guest = guest_snapshot(new)
assert before['rootfsSha256'] == bridge.BASE_SHA
assert before['runtimeVersion'] == bridge.BASE_VERSION
assert before['upgrade'] == after['upgrade']
assert before['runtimeVersion'] != after['runtimeVersion']
allowed = set(bridge.payload()) | {bridge.INFO}
assert (old_guest.keys() - new_guest.keys()) == set()
assert (new_guest.keys() - old_guest.keys()) <= allowed
changed = {name for name,value in old_guest.items() if new_guest[name] != value}
assert changed <= allowed, sorted(changed - allowed)
assert bridge.INFO in changed
for name in changed:
    assert old_guest[name][:6] == new_guest[name][:6], name
print(f'Guest archive: {len(old_guest)} previous members, {len(changed)} changed, '
      f'{len(new_guest.keys() - old_guest.keys())} added, 0 removed; all other files identical.')
print(f'Journal scope and guest compatibility unchanged ({len(after["upgrade"]["paths"])} paths); '
      'no user-owned directories or credential paths are targeted.')
