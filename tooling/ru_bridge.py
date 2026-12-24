"""Apply the fork's Hive and agent modules to the embedded local Host, without extracting guest paths."""
import hashlib
import io
import json
from pathlib import Path
import subprocess
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
MODULES = [
    'agents/commands.js', 'agents/dsh-peer.js', 'agents/hub.js', 'agents/session-settings.js', 'agents/neighbours.js',
    'agents/peers.js', 'agents/room-models.js', 'agents/rooms.js', 'hive/room.js',
    'vendor/agent-backends/agent-backends.mjs',
]


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def patch(folder):
    manifest = folder / 'manifest.json'
    meta = json.loads(manifest.read_text())
    layer = meta.get('layers', {}).get('engine')
    archive = folder / (layer['asset'] if layer else meta['rootfs'])
    prefix = meta['dshGoBridge']['path'].lstrip('/') + '/lib/'
    files = {prefix + name: (ROOT / 'runtime/bridge/dsh-go-bridge/lib' / name).read_bytes() for name in MODULES}
    version = meta['runtimeVersion'] + '-ru-' + hashlib.sha256(b''.join(files.values())).hexdigest()[:12]
    extra = prefix + 'agents/room-models.js'
    info = 'etc/dsh-app/runtime.json'
    seen = set()
    delta = 0
    with tempfile.TemporaryDirectory(dir=folder) as tmp:
        tar = Path(tmp) / 'engine.tar'
        with tarfile.open(archive, 'r|*') as src, tarfile.open(tar, 'w', format=tarfile.GNU_FORMAT) as out:
            for member in src:
                name = member.name
                content = src.extractfile(member) if member.isfile() else None
                if name in files or name == info:
                    if content is None or name in seen:
                        raise ValueError(name)
                    seen.add(name)
                    if name == info:
                        record = json.load(content)
                        record['runtimeVersion'] = version
                        data = (json.dumps(record, indent=2, sort_keys=True) + '\n').encode()
                    else:
                        data = files[name]
                    delta += len(data) - member.size
                    member.size = len(data)
                    content = io.BytesIO(data)
                out.addfile(member, content)
                if name == prefix + 'agents/peers.js':
                    item = tarfile.TarInfo(extra)
                    item.mode, item.mtime, item.size = member.mode, member.mtime, len(files[extra])
                    out.addfile(item, io.BytesIO(files[extra]))
                    delta += item.size
        if seen != (set(files) - {extra}) | {info}:
            raise ValueError(f'unexpected v2.3.3 bridge layout: {seen}')
        packed = Path(tmp) / archive.name
        with packed.open('wb') as dest:
            subprocess.run(['xz', '-T2', '-5', '-c', tar] if archive.suffix == '.xz' else
                           ['gzip', '-n', '-c', tar], stdout=dest, check=True)
        meta['runtimeVersion'] = version
        meta['entries']['file'] += 1
        meta['uncompressedBytes'] += delta
        checksum, tar_sum = digest(packed), digest(tar)
        if layer:
            meta['rootfsBytes'] += packed.stat().st_size - layer['bytes']
            meta['tarBytes'] += tar.stat().st_size - layer['tarBytes']
            layer.update(sha256=checksum, bytes=packed.stat().st_size, tarSha256=tar_sum,
                         tarBytes=tar.stat().st_size, uncompressedBytes=layer['uncompressedBytes'] + delta)
        else:
            meta.update(rootfsSha256=checksum, rootfsBytes=packed.stat().st_size,
                        tarSha256=tar_sum, tarBytes=tar.stat().st_size)
        packed.replace(archive)
        manifest.write_text(json.dumps(meta, indent=2) + '\n')
    print('Local Host bridge:', version, len(files), 'modules')


if __name__ == '__main__':
    patch(ROOT / 'runtime/out/arm64-v8a/assets/runtime')
