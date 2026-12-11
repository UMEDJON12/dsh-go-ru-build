"""Stage and verify exactly the immutable RU.1 ARM64 runtime payload."""
from pathlib import Path
import argparse
import hashlib
import shutil
import tempfile
from zipfile import ZipFile

ARCHIVE = '3732a7d4b0f10cec5659a29aaeefb37bbb86ad2b552ffb47597b85aa0c361c39'
APK = '4bb7d51e3f7dc501129187f7bf6948984848a8a8730cb679ff5d22eff2cc5a2a'
FILES = {
    'assets/runtime/licenses/libandroid-shmem-copyright.txt': '0dd43abe17196b0224cb0b159819af798cd508a82a21e5870126fff4e899a7eb',
    'assets/runtime/licenses/libtalloc-notice.txt': 'ffde7dbdefef9fb7d779f55497b86d2e4012cb2428aadaa06cf8547561d3b8d4',
    'assets/runtime/licenses/proot-COPYING.txt': '0ffa6454acbe7e410ac6f0007df83b9b3161fe55484c1f4b87487c0f2d228a6d',
    'assets/runtime/manifest.json': 'f6e0efc6058d0b585a85ef06668e28f086ec4cb18e16afd03f2d611e6cc41d52',
    'assets/runtime/rootfs-arm64-v8a.tar.xz': '219f73d7c30a80f8fe1787dc4c9d9256d1a4661314f0073f3e7b2a7e751f1ebb',
    'lib/arm64-v8a/libandroid-shmem.so': '84475798e07c8174dbbfaec70a827fdb02f19ffa69a589380c13e7507fd0e731',
    'lib/arm64-v8a/libproot-loader.so': '1da54355333cca3fb6ee10e3b82a24df24fb230c99241ce83809bf9e240609b5',
    'lib/arm64-v8a/libproot.so': '052423fcc8a4c8c67f7b438ef9970f4c2360a37d9cb7c06f863aaeaa2473c2bd',
    'lib/arm64-v8a/libtalloc.so': '160d39bc0d7ed946f22310d1d6f20addda21b02b0972dffe929fe49951543941',
    'lib/arm64-v8a/libtawcroot.so': '1e4386d32bbb0d25a8c66c21ccf092ebe279ded999e7b3f81ab26f7602656767',
}

def digest(p):
    with p.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()

def verify(cache):
    listed = {str(p.relative_to(cache)) for p in cache.rglob('*') if not p.is_dir() or p.is_symlink()}
    if listed != FILES.keys():
        raise ValueError('Runtime cache inventory mismatch')
    for name, sha in FILES.items():
        f = cache / name
        if f.is_symlink() or not f.is_file() or digest(f) != sha:
            raise ValueError(f'Runtime cache checksum failed: {name}')

def seed(cache, archive):
    if digest(archive) != ARCHIVE:
        raise ValueError('Seed artifact checksum mismatch')
    cache.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=cache.parent) as td:
        tmp = Path(td)
        apk_file = tmp / 'seed.apk'
        with ZipFile(archive) as z, z.open('ci-arm64-for-local-signing.apk') as src, apk_file.open('wb') as dst:
            shutil.copyfileobj(src,dst)
        if digest(apk_file) != APK:
            raise ValueError('Seed APK checksum mismatch')
        staged = tmp / 'runtime'
        with ZipFile(apk_file) as apk:
            for name in FILES:
                out = staged / name
                out.parent.mkdir(parents=True, exist_ok=True)
                with apk.open(name) as src, out.open('xb') as dst:
                    shutil.copyfileobj(src,dst)
        verify(staged)
        staged.rename(cache)

def install(cache, project):
    for name in FILES:
        if name.startswith('assets/'):
            target = project / 'runtime/out/arm64-v8a' / name
        else:
            bucket = 'out-tawcroot' if name.endswith('/libtawcroot.so') else 'out/arm64-v8a'
            target = project / 'runtime' / bucket / 'jniLibs' / name.removeprefix('lib/')
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(cache / name, target)
        if name.endswith('.so'):
            target.chmod(0o755)

if __name__ == '__main__':
    cli = argparse.ArgumentParser()
    cli.add_argument('cache', type=Path)
    cmd = cli.add_mutually_exclusive_group()
    cmd.add_argument('--seed', type=Path)
    cmd.add_argument('--install', type=Path)
    args = cli.parse_args()
    if args.seed:
        seed(args.cache, args.seed)
    verify(args.cache)
    if args.install:
        install(args.cache, args.install)
    print(f'Verified {len(FILES)} pinned RU.1 ARM64 runtime files')
