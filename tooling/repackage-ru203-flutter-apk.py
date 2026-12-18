"""Fallback packaging for this Flutter-only hotfix.

Uses the exact signed ru.2 Android binary as the native base. Only its binary
manifest's two version values and the freshly compiled AOT may be replaced.
Signature entries are stripped so the original owner can re-sign. Do not use
if ANY Android, resource, native, engine or plugin bytes changed in source.
"""
from pathlib import Path
import hashlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile
from copy import copy

BASE='5793267b5fd6600a210b0afb8e72aedc475f8643fa03092103e29b9bfa601d46'
SIGNER='6fee8859f34c878f0d951a724f60791695c9345097aa75ac59f6e75b891be6b2'
OLD='2.0.0-ru.2'
NEW='2.0.0-ru.3'
APK_MEMBER='lib/arm64-v8a/libapp.so'

def take(p):
    with p.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()

def dump(bt,apk,command):
    return subprocess.check_output([str(bt/'aapt2'),'dump',*command,str(apk)],text=True)

def tree(bt,apk):
    return subprocess.check_output([str(bt/'aapt2'),'dump','xmltree',str(apk),'--file','AndroidManifest.xml'],text=True)

def binary_version(manifest):
    variants=[(OLD.encode(c),NEW.encode(c)) for c in ('utf-8','utf-16-le')]
    assert sum(manifest.count(o) for o,_ in variants)==1,'old version must have one exact string pool entry'
    assert all(len(o)==len(n) and not n in manifest for o,n in variants)
    for o,n in variants: manifest=manifest.replace(o,n)
    was,now=map(lambda i:struct.pack('<I',i),(12140044,12140045))
    assert manifest.count(was)==1 and not now in manifest,'old version code must be one typed value'
    return manifest.replace(was,now,1)

def same_except_versions(bt, old, new):
    a=tree(bt,old)
    b=tree(bt,new)
    av=a.splitlines()
    for n,line in enumerate(av):
        if 'android:versionName' in line:
            assert OLD in line
            av[n]=line.replace(OLD,NEW)
        if 'android:versionCode(' in line:
            value=line.split('=',1)[1]
            assert int(value, 0)==12140044
            av[n]=line.split('=',1)[0]+'='+(hex(12140045) if value.startswith('0x') else '12140045')
    assert [l for l in av if l.lstrip().startswith(('A:','E:','N:'))] == [
        l for l in b.splitlines() if l.lstrip().startswith(('A:','E:','N:'))]
    assert f"versionCode='12140045' versionName='{NEW}'" in dump(bt,new,['badging'])

def main():
    if not __debug__ or len(sys.argv)!=6:
        raise SystemExit('python3 -I overlay-aot-only.py EXACT_RU2.apk GENERATED_APP.so OUTPUT-UNSIGNED.apk SDK_BUILD_TOOLS NDK_LLVM_STRIP')
    previous,lib,dest,bt,strip=map(Path,sys.argv[1:])
    assert take(previous)==BASE and not dest.exists()
    signer=subprocess.check_output([bt/'apksigner','verify','--print-certs',previous],text=True)
    assert re.findall(r'(?m)^Signer #\d+ certificate SHA-256 digest: (\w+)$',signer)==[SIGNER]
    snapshot=lib.read_bytes()
    assert snapshot[:6]==b'\x7fELF\x02\x01' and struct.unpack_from('<H',snapshot,18)[0]==183
    assert (NEW+'+12140045').encode() in snapshot and b'umedjonru' in snapshot
    assert any('Возобновить чат для выбора уровня размышлений'.encode(e) in snapshot for e in ('utf-8','utf-16-le'))
    unsigned=Path(str(dest)+'.temporary')
    is_signer=lambda s: bool(re.fullmatch(r'META-INF/(?:MANIFEST\.MF|[^/]+\.(?:RSA|EC|SF|DSA))',s,re.I))
    with zipfile.ZipFile(previous) as prior,           zipfile.ZipFile(unsigned,'x',compression=zipfile.ZIP_DEFLATED,compresslevel=6,allowZip64=False) as candidate:
        names=prior.namelist()
        assert len(names)==len(set(names)) and APK_MEMBER in names and 'AndroidManifest.xml' in names
        assert not snapshot==prior.read(APK_MEMBER)
        # The newly assembled Dart program has to agree with every actual
        # Flutter asset, including tree-shaken icon fonts and native packages.
        # Refuse substitution if an asset is present only in one edition.
        apfx='assets/flutter_assets/'
        compiled=lib.parent.parent/'flutter_assets'
        available={n.relative_to(compiled).as_posix() for n in compiled.rglob('*') if n.is_file()}
        bundled={n[len(apfx):] for n in names if n.startswith(apfx) and not n.endswith('/')}
        assert available==bundled, 'Flutter asset coverage changed'
        for n in sorted(bundled):
            with prior.open(apfx+n) as b, (compiled/n).open('rb') as c:
                assert hashlib.file_digest(b,'sha256').digest()==hashlib.file_digest(c,'sha256').digest(),n
        sqlite='lib/arm64-v8a/libsqlite3.so'
        local_sqlite=lib.parent.parent/'native_assets'/'jniLibs'/sqlite
        with tempfile.TemporaryDirectory(prefix='dsh-sqlite-release-') as tmp:
            normalized=Path(tmp)/'libsqlite3.so'
            subprocess.run([strip,'--strip-unneeded',local_sqlite,'-o',normalized],check=True)
            with prior.open(sqlite) as b:
                assert hashlib.file_digest(b,'sha256').hexdigest()==take(normalized)
            print('SQLite built by Flutter and stripped by the pinned NDK matches the native base:',take(normalized))
        for orig in prior.infolist():
            if is_signer(orig.filename): continue
            zi=copy(orig);zi.extra=b''
            if orig.filename==APK_MEMBER:
                candidate.writestr(zi,snapshot)
            elif orig.filename=='AndroidManifest.xml':
                candidate.writestr(zi,binary_version(prior.read(orig)))
            else:
                with prior.open(orig) as src,candidate.open(zi,'w') as dst:shutil.copyfileobj(src,dst,1024*1024)
    same_except_versions(bt,previous,unsigned)
    with zipfile.ZipFile(previous) as before,zipfile.ZipFile(unsigned) as after:
        assert after.testzip() is None and set(after.namelist())=={n for n in before.namelist() if not is_signer(n)}
        unchanged=[]
        for n in after.namelist():
            if n in ('AndroidManifest.xml',APK_MEMBER):continue
            with before.open(n) as b,after.open(n) as a:
                assert hashlib.file_digest(a,'sha256').digest()==hashlib.file_digest(b,'sha256').digest(),n
            unchanged.append(n)
    unsigned.rename(dest)
    print('APK rebuilt with new Android version and ARM64 Flutter AOT;',len(unchanged),'other original ZIP entries unchanged.')

if __name__=='__main__':main()
