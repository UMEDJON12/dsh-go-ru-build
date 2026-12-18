#!/usr/bin/env python3
"""Restore original optional image references only in a local test checkout.

Use an existing checkout of the public upstream tag. The application's
separately verified artwork is never overwritten. Do not package the restored
upstream snapshots or mistake them for new reference images of the fork.
"""
import hashlib
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys
import tarfile

if not __debug__ or len(sys.argv) not in (2, 3):
    raise SystemExit('restore-v210-test-references.py UPSTREAM_GIT_DIRECTORY [app/test/.../goldens]')
source = Path(sys.argv[1]).resolve()
target = Path(__file__).resolve().parents[1]
tag = '605d8742fd3441e8242e39ae1f65b8e4abe0f572'
scope = PurePosixPath(sys.argv[2] if len(sys.argv) == 3 else 'app/test')
if len(scope.parts) < 2 or scope.parts[:2] != ('app','test') or '..' in scope.parts:
    raise SystemExit('Only public app/test can be materialized')
def git(*args):
    return ['git','-C',str(source),*args]
assert subprocess.check_output(git('rev-parse', 'v2.1.0^{commit}'), text=True).strip() == tag
entries = {}
for raw in subprocess.check_output(git('ls-tree','-r','-z',tag,'--',scope.as_posix())).split(b'\0'):
    if not raw:
        continue
    header, filename = raw.decode('utf-8').split('\t',1)
    mode, typ, ident = header.split()
    path = PurePosixPath(filename)
    if mode == '100644' and typ == 'blob' and 'goldens' in path.parts and path.suffix == '.png':
        assert re.fullmatch('[0-9a-f]{40}', ident)
        assert path.parts[:2] == ('app','test') and not path.is_absolute() and '..' not in path.parts
        entries[filename] = ident
assert entries, scope
new = kept = 0
with subprocess.Popen(git('archive',tag,'--',scope.as_posix()), stdout=subprocess.PIPE) as archive:
    with tarfile.open(fileobj=archive.stdout, mode='r|') as tar:
        for member in tar:
            if member.name not in entries:
                continue
            assert member.isfile()
            local = target/member.name
            assert target in local.resolve().parents and not local.is_symlink()
            if local.exists():
                kept += 1
                continue
            data = tar.extractfile(member).read()
            assert data.startswith(b'\x89PNG\r\n\x1a\n')
            # Git blob address binds each reference to the checked tag, rather
            # than generating an expected image from the candidate under test.
            digest = hashlib.sha1(b'blob '+str(len(data)).encode()+b'\0'+data).hexdigest()
            assert digest == entries[member.name], member.name
            local.parent.mkdir(parents=True, exist_ok=True)
            with local.open('xb') as out:
                out.write(data)
            new += 1
    assert archive.wait() == 0
assert new+kept == len(entries)
print(f'Optional references: {new} exact original Git blobs restored; {kept} local reference files left unchanged.')
