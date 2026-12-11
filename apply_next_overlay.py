#!/usr/bin/env python3
"""Apply a reviewed and checksummed release overlay to a pinned clean checkout."""
import hashlib, json, pathlib, re, subprocess, sys, zipfile

PIN = 'efaf41757af2e6e9323da8c7964a1a00fac1c31d'
SAFE_FILE = re.compile(r'^[^\\\x00\r\n]+$')
DENY_NAMES = {'.git','.dart_tool','.gradle','local.properties','key.properties','.env','.android','signing-private','secrets','keys','node_modules'}
DENY_SUFFIXES = {'.keystore','.jks','.p12','.pfx','.pem','.key','.apk','.aab'}
def safe_path(root, value):
    p = pathlib.PurePosixPath(value)
    if not SAFE_FILE.fullmatch(value) or p.is_absolute() or not p.parts or any(
        part == '..' or part in DENY_NAMES or part.startswith('.env.') for part in p.parts
    ) or p.suffix.lower() in DENY_SUFFIXES or value.startswith(('.github/', 'runtime/out/','runtime/out-tawcroot/')):
        raise ValueError(f'Unsafe overlay path: {value!r}')
    dest = root.joinpath(*p.parts)
    if not dest.resolve().is_relative_to(root) or any(current.is_symlink() for current in (dest,*dest.parents) if current != root):
        raise ValueError(f'Symlinked overlay path: {value!r}')
    return dest

archive, root = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]).resolve()
assert subprocess.check_output(['git','-C',str(root),'rev-parse','HEAD'],text=True).strip()==PIN
with zipfile.ZipFile(archive) as z:
    manifest = json.loads(z.read('overlay.json'))
    assert manifest['base'] == PIN
    writes = manifest['writes']
    deletes = manifest['deletes']
    assert set(deletes).isdisjoint(writes) and len(deletes) == len(set(deletes))
    expected = {'overlay.json', *('files/'+file for file in writes)}
    assert set(z.namelist()) == expected and len(z.namelist()) == len(expected)
    deletions = [safe_path(root, path) for path in deletes]
    changes = []
    for name, info in writes.items():
        path = safe_path(root, name)
        data = z.read('files/'+name)
        assert hashlib.sha256(data).hexdigest() == info['sha256']
        assert info['mode'] in (0o644, 0o755)
        changes.append((path, data, info['mode']))
    for path in deletions:
        path.unlink()
    for path, data, mode in changes:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        path.chmod(mode)
    print(f'Applied {len(changes)} verified paths, removed {len(deletions)} paths.')
