#!/usr/bin/env python3
"""Local-only private archive for the owner. Never use for a public repository.
The normal package-ru-source.py script still excludes signing keys by default.
"""
from pathlib import Path
import hashlib
import os
import runpy
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
PIN = '6fee8859f34c878f0d951a724f60791695c9345097aa75ac59f6e75b891be6b2'
FILES = ('DSH-Go-RU-release.p12', 'release-password.txt', 'certificate.sha256', 'release-certificate.der')

def checked(z):
    names = z.namelist()
    assert z.testzip() is None
    assert len(names) == len(set(names))
    assert not any(Path(n).is_absolute() or '..' in Path(n).parts or '\\' in n for n in names)
    sums = {}
    for line in z.read('SHA256SUMS').decode().splitlines():
        sha, name = line.split('  ', 1)
        assert name not in sums and len(sha) == 64
        sums[name] = sha
    assert set(names) == set(sums) | {'SHA256SUMS'}
    assert {n for n in sums if n.startswith('signing-private/')} == {'signing-private/'+f for f in FILES}
    assert sums['signing-private/release-certificate.der'] == PIN
    assert z.read('signing-private/certificate.sha256').decode('ascii').strip() == PIN
    for n, sha in sums.items():
        with z.open(n) as f:
            assert hashlib.file_digest(f, 'sha256').hexdigest() == sha, n
    print(f'{len(names)} entries, {len(sums)} SHA-256 checks. Owner certificate checked.')

def main():
    if not __debug__:
        raise SystemExit('Do not use -O.')
    if len(sys.argv) == 3 and sys.argv[1] == '--verify':
        with zipfile.ZipFile(sys.argv[2]) as z:
            checked(z)
        return
    if len(sys.argv) not in (3, 4) or sys.argv[1] != '--private-owner-only':
        raise SystemExit('package-ru-owner.py --private-owner-only /PRIVATE/OUTPUT-PRIVATE.zip [signing-private]')
    dest = Path(sys.argv[2]).resolve()
    if not dest.name.endswith('-PRIVATE.zip') or dest.exists() or dest == ROOT or ROOT in dest.parents:
        raise SystemExit('Choose a new destination outside the project with suffix -PRIVATE.zip.')
    owner = Path(sys.argv[3]) if len(sys.argv) == 4 else ROOT/'signing-private'
    if owner.is_symlink() or not owner.is_dir():
        raise SystemExit('Missing the private signing folder.')
    for name in FILES:
        p = owner/name
        if p.is_symlink() or not p.is_file() or p.stat().st_size not in range(1,1024*1024):
            raise SystemExit('Owner files are incomplete or invalid.')
    if hashlib.sha256((owner/'release-certificate.der').read_bytes()).hexdigest() != PIN:
        raise SystemExit('Incorrect signing identity.')
    os.umask(0o077)
    dest.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=dest.parent) as d:
        src=Path(d)/'source.zip'
        runpy.run_path(str(ROOT/'tooling/package-ru-source.py'))['write'](src)
        tmp=Path(d)/'owner.part'
        with zipfile.ZipFile(src) as public, zipfile.ZipFile(tmp,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=6) as private:
            manifest=public.read('SHA256SUMS').decode()
            assert manifest.endswith('\n')
            for info in public.infolist():
                if info.filename=='SHA256SUMS':
                    continue
                assert not info.filename.startswith('signing-private/')
                import copy
                with public.open(info) as i, private.open(copy.copy(info),'w') as out:
                    for data in iter(lambda:i.read(1024*1024),b''):
                        out.write(data)
            for name in FILES:
                n='signing-private/'+name
                data=(owner/name).read_bytes()
                info=zipfile.ZipInfo(n)
                info.external_attr=0o100600<<16
                private.writestr(info,data)
                manifest+=hashlib.sha256(data).hexdigest()+'  '+n+'\n'
            private.writestr('SHA256SUMS',manifest)
        with zipfile.ZipFile(tmp) as private:
            checked(private)
        os.chmod(tmp, 0o600)
        os.link(tmp, dest)
    print('Private bundle:',dest.name,dest.stat().st_size,'bytes')
if __name__ == '__main__':
    main()
