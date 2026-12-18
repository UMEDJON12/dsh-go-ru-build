#!/usr/bin/env python3
"""Pack just the reviewed Hive bridge files into the pinned RU.1 ARM64 guest."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import subprocess
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / 'runtime/out/arm64-v8a/assets/runtime'
BRIDGE = ROOT / 'runtime/bridge/dsh-go-bridge'
HOST = ROOT / 'runtime/agent-host'
GUEST_ONLY = {'lib/agents/dsh-peer.js'}
PREFIX = 'opt/dsh-go/dsh-go-bridge/'
INFO = 'etc/dsh-app/runtime.json'
BASE_SHA = '0d3ed7e2be19bd87c964959706e6da1dbe222839b7747b7714219b6b8ff76072'
BASE_VERSION = 'r17-dsh0.3.0-rc.2-node24.22.3-ubuntu24.04.5-c398859b1d9a'
BASE_ID = '4e5b05dadfef6bb2a6dbd00872ec8309320b1fc9c12b922d7a50157d6737fc38'
ENGINE_PATHS = [
    "opt/dsh", "opt/node", "opt/dsh-go", "etc/dsh-app", "etc/profile.d/dsh-app.sh",
    "usr/local/lib/node_modules/pnpm", "usr/local/bin/dsh", "usr/local/bin/node",
    "usr/local/bin/npm", "usr/local/bin/npx", "usr/local/bin/corepack",
    "usr/local/bin/pnpm", "usr/local/bin/pnpx", "usr/local/bin/pn", "usr/local/bin/pnx",
]
PATHS = (
    'lib/agents/commands.js',
    'lib/agents/dsh-peer.js',
    'lib/agents/hub.js',
    'lib/agents/neighbours.js',
    'lib/agents/peers.js',
    'lib/agents/room-models.js',
    'lib/agents/rooms.js',
    'lib/hive/room.js',
    'lib/vendor/agent-backends/agent-backends.mjs',
)
NEW = PREFIX + 'lib/agents/room-models.js'


def digest(path):
    with path.open('rb') as source:
        return hashlib.file_digest(source, 'sha256').hexdigest()


def require(ok, message):
    if not ok:
        raise ValueError(message)


def payload():
    files = {}
    for file in PATHS:
        source = BRIDGE / file
        require(source.is_file() and source.resolve() == source,
                f'Некорректный исходный файл гостевой среды: {file}')
        data = source.read_bytes()
        if file not in GUEST_ONLY:
            mirror = HOST / file
            require(mirror.is_file() and mirror.resolve() == mirror and mirror.read_bytes() == data,
                    f'Код гостевой среды и agent-host различается: {file}')
        files[PREFIX + file] = data
    return files


def hashes(items):
    return {name: hashlib.sha256(data).hexdigest() for name, data in items.items()}


def bridge_version(items):
    key = hashlib.sha256(json.dumps(hashes(items), sort_keys=True).encode()).hexdigest()
    return f'{BASE_VERSION}-ru2-{key[:12]}'


def manifest_guard(spec):
    upgrade = spec['upgrade']
    require(spec['abi'] == 'arm64-v8a' and spec['schema'] == 1 and
            upgrade['schema'] == 1 and upgrade['baseId'] == BASE_ID and
            upgrade['ubuntuVersion'] == '24.04.5' and upgrade['paths'] == ENGINE_PATHS,
            'Неподходящая база или границы обновления среды.')


def verify(archive, spec, items):
    manifest_guard(spec)
    wanted_version = bridge_version(items)
    require(spec['runtimeVersion'] == wanted_version and spec['ruHiveBridge'] == hashes(items),
            'Отпечаток исходников Hive не совпадает с APK.')
    require(spec['rootfsBytes'] == archive.stat().st_size and spec['rootfsSha256'] == digest(archive),
            'Изменился архив среды.')
    pending = set(items) | {INFO}
    with tarfile.open(archive, 'r|xz') as bundle:
        for member in bundle:
            if member.name in pending:
                require(member.isreg(), f'Вместо файла среды прочитан другой тип: {member.name}')
                with bundle.extractfile(member) as stream:
                    data = stream.read()
                if member.name == INFO:
                    require(json.loads(data)['runtimeVersion'] == wanted_version,
                            'Внутренний номер среды не совпадает.')
                else:
                    require(data == items[member.name], f'Байты не совпадают: {member.name}')
                pending.remove(member.name)
                if not pending:
                    break
    require(not pending, f'Отсутствуют файлы среды: {sorted(pending)}')


class TarMetrics:
    def __init__(self, sink):
        self.sink = sink
        self.size = 0
        self.sha = hashlib.sha256()

    def write(self, data):
        self.sha.update(data)
        self.size += len(data)
        return self.sink.write(data)


def patch(base, archive, spec, items):
    manifest_guard(spec)
    require(digest(base) == BASE_SHA, 'Нужен неизменённый ARM64 rootfs из DSH Go RU 2.1.0-ru.1.')
    version = bridge_version(items)
    uncompressed_delta = 0
    files_added = 0
    pending = set(items)
    seen = set()
    new_files = {NEW} if NEW in items else set()
    tmp = None
    try:
        with tempfile.NamedTemporaryFile(dir=archive.parent, prefix='.hive-rootfs-', delete=False) as f:
            tmp = Path(f.name)
            with subprocess.Popen(['xz', '--threads=3', '--memlimit-compress=550MiB', '-6', '--check=crc64', '-c'],
                                  stdin=subprocess.PIPE, stdout=f) as compressor:
                try:
                    metrics = TarMetrics(compressor.stdin)
                    with tarfile.open(base, 'r|xz') as source, tarfile.open(
                            fileobj=metrics, mode='w|', format=tarfile.GNU_FORMAT) as dest:
                        for member in source:
                            name = member.name
                            require(name not in seen, f'Повтор пути в rootfs: {name}')
                            seen.add(name)
                            require(member.isdir() or member.isreg() or member.issym(),
                                    f'Недопустимый тип пути в rootfs: {name}')
                            if name in items or name == INFO:
                                require(member.isreg(), f'Нужен обычный файл: {name}')
                                if name == INFO:
                                    with source.extractfile(member) as stream:
                                        info = json.load(stream)
                                    require(info['runtimeVersion'] == BASE_VERSION,
                                            'Содержимое исходной среды не совпадает с версией.')
                                    info['runtimeVersion'] = version
                                    data = (json.dumps(info, indent=2, sort_keys=True) + '\n').encode()
                                else:
                                    data = items[name]
                                    pending.remove(name)
                                    new_files.discard(name)
                                uncompressed_delta += len(data) - member.size
                                member.size = len(data)
                                dest.addfile(member, io.BytesIO(data))
                            else:
                                dest.addfile(member, source.extractfile(member) if member.isreg() else None)
                            # The single new source sits by its existing parent,
                            # not after unrelated package-manager content.
                            if NEW in new_files and name == str(Path(NEW).parent):
                                require(member.isdir(), f'Не найден каталог: {NEW}')
                                data = items[NEW]
                                added = tarfile.TarInfo(NEW)
                                added.size = len(data)
                                added.mode = 0o644
                                added.mtime = spec['build']['sourceDateEpoch']
                                dest.addfile(added, io.BytesIO(data))
                                pending.remove(NEW)
                                new_files.remove(NEW)
                                seen.add(NEW)
                                files_added += 1
                                uncompressed_delta += len(data)
                        require(INFO in seen and not pending,
                                f'Некорректные пути исходников: {sorted(pending)}')
                finally:
                    compressor.stdin.close()
                require(compressor.wait() == 0, 'Не удалось сжать обновлённую среду.')
        # Exact absolute counts on pinned baseline, even when reapplying over a prior generated copy.
        spec.update(runtimeVersion=version, rootfsBytes=tmp.stat().st_size,
                    rootfsSha256=digest(tmp), tarBytes=metrics.size, tarSha256=metrics.sha.hexdigest(),
                    uncompressedBytes=941933133 + uncompressed_delta, ruHiveBridge=hashes(items))
        spec['entries']['file'] = 31437 + files_added
        spec['archiveNotes'] = spec['archiveNotes'].replace('sorted parent-before-child', 'parent-before-child')
        verify(tmp, spec, items)
        os.replace(tmp, archive)
    finally:
        if tmp is not None:
            tmp.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--base', type=Path, help='Verified RU.1 runtime archive; required if current asset is already patched.')
    parser.add_argument('--verify-only', action='store_true')
    args = parser.parse_args()
    manifest = ASSETS / 'manifest.json'
    spec = json.loads(manifest.read_text())
    archive = ASSETS / 'rootfs-arm64-v8a.tar.xz'
    require(spec['rootfs'] == archive.name, 'Неподдерживаемый файл среды.')
    items = payload()
    if args.verify_only or (spec['runtimeVersion'] == bridge_version(items) and
                            spec.get('ruHiveBridge') == hashes(items)):
        verify(archive, spec, items)
    else:
        patch(args.base or archive, archive, spec, items)
        with tempfile.NamedTemporaryFile(dir=ASSETS, mode='w', encoding='utf-8',
                                         prefix='.hive-manifest-', delete=False) as f:
            json.dump(spec, f, ensure_ascii=False, indent=2)
            f.write('\n')
        os.replace(f.name, manifest)
    print(f"Hive bridge: {len(items)} files verified, runtime {spec['runtimeVersion']}")


if __name__ == '__main__':
    main()
