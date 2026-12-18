#!/usr/bin/env python3
"""Audit actual DSH Go RU 2.1.0 payload against both pinned release inputs."""
import hashlib
import json
from pathlib import Path
import sys
import zipfile

if not __debug__ or len(sys.argv) != 5:
    raise SystemExit('verify-ru210-payload.py OFFICIAL210.apk PREVIOUS-RU203.apk NEW-RU210.apk REPORT.json')
official, previous, new, report = map(Path, sys.argv[1:])
root = Path(__file__).resolve().parents[1]
prefix = 'assets/flutter_assets/'
assets = prefix + 'assets/'
auth = assets + 'engine/auth/'
host = prefix + 'packages/dsh_agent_host/'
lib = 'lib/arm64-v8a/'
def digest(p):
    with p.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()
def member(z, path):
    with z.open(path) as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()
def names(z, start):
    return {p for p in z.namelist() if p.startswith(start) and not p.endswith('/')}
assert digest(official) == 'a816d46644b0e74d277bdbce231cefa1689823457e235e1db50b34e2c54bb188'
assert digest(previous) == 'a61e8a9f4c6ba8958576ab8128b7641be12ca1a81ed68b2e3a2c553c94fa1727'
with zipfile.ZipFile(official) as o, zipfile.ZipFile(previous) as p, zipfile.ZipFile(new) as n:
    assert len(n.namelist()) == len(set(n.namelist())) and n.testzip() is None
    abi = names(n, 'lib/')
    assert all(path.startswith(lib) for path in abi) and names(o, 'lib/') | names(p, 'lib/') <= abi
    assert lib + 'libtranslate_jni.so' in abi
    native = root/'runtime/out/arm64-v8a'
    runtime = json.loads(n.read('assets/runtime/manifest.json'))
    assert n.read('assets/runtime/manifest.json') == o.read('assets/runtime/manifest.json')
    assert runtime['runtimeVersion'] == 'r17-dsh0.3.0-rc.2-node24.22.3-ubuntu24.04.5-c398859b1d9a'
    assert runtime['upgrade'] == json.loads(p.read('assets/runtime/manifest.json'))['upgrade']
    assert len(runtime['upgrade']['paths']) == 15
    assert all(not k.startswith(('/', 'root', 'home', 'data', 'var', 'usr/local/bin/agy', 'opt/dsh-app'))
               and '..' not in Path(k).parts for k in runtime['upgrade']['paths'])
    runtime_files = names(n, 'assets/runtime/') | {lib + name for name in runtime['jniLibs']} | {lib + 'libtawcroot.so'}
    assert len(runtime_files) == 10
    runtime_sha = {}
    for name in sorted(runtime_files):
        local = native / name
        if name.startswith(lib):
            local = native/'jniLibs/arm64-v8a'/name.removeprefix(lib)
        if name.endswith('/libtawcroot.so'):
            local = root/'runtime/out-tawcroot/jniLibs/arm64-v8a/libtawcroot.so'
        h = member(n, name)
        assert h == member(o, name) == digest(local), name
        runtime_sha[name] = h

    host_names = names(n, host)
    assert host_names and host_names == names(o, host)
    for name in sorted(host_names):
        assert member(n, name) == member(o, name) == digest(root/'runtime/agent-host'/name.removeprefix(host)), name
    # The provider and Web assets are intentionally byte-identical to the
    # previous personalized build, while the shared agent host is from 2.1.
    auth_names = names(n, auth)
    assert len(auth_names) == 15 and auth_names == names(p, auth)
    secretless = set()
    for name in auth_names | names(n, assets + 'web/') | names(n, assets + 'islands/'):
        assert member(n, name) == member(p, name) == digest(root/'app'/name.removeprefix(prefix)), name
        secretless.add(name)
    assert auth + 'dsh-agy-link.mjs' in auth_names
    assert any('dsh_web_russian_status' in name for name in secretless)
    assert not [name for name in n.namelist() if name.endswith(
        ('.p12','.jks','.keystore','.idsig','local.properties','release-password.txt','key.properties','whale-girl.zip'))
        or 'signing-private/' in name]
    # AOT can store strings in UTF-8 or UTF-16LE. Select only independently
    # meaningful markers, never user content, credentials or a compiled string
    # table claimed to be a complete view of the Android screen-reader tree.
    aot_path = lib + 'libapp.so'
    aot = n.read(aot_path)
    assert member(n, aot_path) not in (member(o, aot_path), member(p, aot_path))
    markers = ['2.1.0-ru.1+12140046', 'Закреплённые', 'Сменить агента',
        'Возобновить чат для выбора уровня размышлений', 'Этот уровень размышлений недоступен в текущем чате.',
        'Контекст в черновике, он ещё не отправлен.', 'Google Antigravity', 'Проверить лимит',
        'Скопировать детали ошибки', 'Загрузить китайский пакет', 'offline-thought-model-zh',
        'Попросить другого агента проверить', 'Разделить работу', 'По отдельности', 'Связать компьютер',
        'Чат приостановлен.', 'Ключ API', 'Действия с чатом',
        'Папки и фильтры DSH', 'Вернуться к общему списку']
    present = [v for v in markers if v.encode() in aot or v.encode('utf-16-le') in aot]
    assert set(markers) == set(present), sorted(set(markers)-set(present))
    dex = b''.join(n.read(x) for x in n.namelist() if x.startswith('classes') and x.endswith('.dex'))
    native_markers = ['dsh/antigravity', 'com.umedjon.dshgo.ru.action.ANTIGRAVITY_QUOTA',
        '/opt/dsh-app/auth/agy-control.mjs', 'prepareRussianDshWeb', '__DSH_LOCALE__',
        'translateZh', 'requested_zh_ru', 'requested_en_ru', 'DSH_TELEMETRY_DISABLED']
    assert all(x.encode() in dex for x in native_markers)
    assert b'.agy_quota_auth.json' not in dex
    out = dict(version='2.1.0-ru.1', version_code=12140046, signed_apk_sha256=digest(new),
        signed_bytes=new.stat().st_size, official_apk_sha256=digest(official), previous_apk_sha256=digest(previous),
        runtime_files_sha256=runtime_sha, runtime_version=runtime['runtimeVersion'],
        unchanged_upgrade_policy=runtime['upgrade'], protected_auth_assets=len(auth_names),
        protected_web_and_auth_assets=len(secretless), embedded_agent_host_files=len(host_names),
        arm64_libraries=sorted(abi), aot_sha256=member(n,aot_path), aot_markers=present, android_markers=native_markers)
report.write_text(json.dumps(out, ensure_ascii=False, indent=2) + '\n')
print(f'Packed from pinned source: 10 runtime files, {len(host_names)} new host files, 15 unchanged auth resources, '
      f'{len(abi)} arm64 libraries, {len(present)} AOT and {len(native_markers)} Android markers.')
