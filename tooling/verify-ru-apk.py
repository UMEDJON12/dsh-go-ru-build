#!/usr/bin/env python3
"""Fail-closed identity/ABI/payload/certificate check, after local release signing."""
from pathlib import Path
import re, subprocess, sys, zipfile, struct, json, hashlib, importlib.util, tarfile
if not __debug__: sys.exit('Проверка требует обычного python3 без -O/PYTHONOPTIMIZE.')
if len(sys.argv) != 4:
    sys.exit("usage: verify-ru-apk.py APK ANDROID_BUILD_TOOLS EXPECTED_CERT_SHA256")
apk, bt, expected = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3].strip().lower()
assert expected == "6fee8859f34c878f0d951a724f60791695c9345097aa75ac59f6e75b891be6b2", "Ожидается тот же сертификат, что у предыдущего релиза."
def output(exe,*args):
    return subprocess.check_output([str(bt/exe),*map(str,args)],text=True)
signed=output("apksigner","verify","--verbose","--print-certs",apk)
assert re.findall(r"(?im)^Signer #\d+ certificate SHA-256 digest: ([a-f0-9]+)\s*$", signed)==[expected], "Сертификат APK не совпадает."
assert re.search(r"(?im)^Verified using v[23] scheme[^\n]*: true",signed),"В APK нет требуемой современной схемы подписи."
badge=output("aapt2","dump","badging",apk); pkg='com.umedjon.dshgo.ru'
assert re.search(r"(?m)^package: name='"+re.escape(pkg)+r"' versionCode='[1-9][0-9]*' versionName='[^']+'",badge),"Неверный пакет."
assert "versionCode='12140047' versionName='2.1.0-ru.2'" in badge,"Неверная версия 2.1.0-ru.2."
assert "application-label:'DSH Go RU'" in badge,"Имя приложения не совпадает."
assert re.search(r"(?m)^native-code: 'arm64-v8a'\s*$",badge),"Проверка arm64-only не прошла."
output("zipalign","-c","-P","16","4",apk)
manifest=output("aapt2","dump","xmltree","--file","AndroidManifest.xml",apk)
assert not re.search(r":debuggable(?:\([^)]*\))?=true\b",manifest), "В подписанной сборке включена отладка."
# Launcher aliases do not always appear in aapt2 dump badging. Check the merged manifest,
# including the enabled exported alias, MAIN action and LAUNCHER category as one group.
alias_pattern=r"(?ms)^([ ]+)E: activity-alias[^\n]*\n(.*?)(?=^\1E: |\Z)"
aliases=[body for _,body in re.findall(alias_pattern,manifest)]
assert any(("android.intent.action.MAIN" in body and "android.intent.category.LAUNCHER" in body
    and re.search(r":enabled\([^)]*\)=true",body) and re.search(r":exported\([^)]*\)=true",body)
    and ".MainActivity" in body) for body in aliases), "Нет активного экспортированного launcher"
# ML Kit automatic init is deliberately removed in the source manifest; do not require it.
providers=set(re.findall(r':authorities\([^)]*\)="([^"]+)"',manifest))
assert {pkg+".shizuku",pkg+".files"}<=providers, "Нет отдельных необходимых providers"
assert providers and all(authority.startswith(pkg+".") for authority in providers), "Несовместимый фиксированный authority"
# Release resource optimization may shorten res/xml/shortcuts.xml to e.g. res/Eq.xml.
resources=output("aapt2","dump","resources",apk)
path=re.search(r"(?m)^\s*resource 0x[0-9a-f]+ xml/shortcuts\s*\n\s*\(\) \(file\) (res/[^ ]+\.xml) type=XML",resources)
assert path, "Невозможно определить путь xml/shortcuts в таблице ресурсов"
xml=output("aapt2","dump","xmltree","--file",path.group(1),apk)
assert pkg in xml and 'com.umedjon.dshgo.ru.shortcuts.EntryActivity' not in xml, "Неверные ярлыки"
with zipfile.ZipFile(apk) as z:
    # The entire native companion overlay must ship, not just the Flutter page.
    for script in ['agy-core','agy-fetch','agy-control','agy-quota','agy-adapter','dsh-agy-link','agy-acp','agy-diagnostic','agy-mcp','agy-profile','index']:
        path = 'assets/engine/auth/' + script + '.mjs'
        assert z.read('assets/flutter_assets/'+path) == (Path(__file__).resolve().parents[1]/'app'/path).read_bytes()
    names=set(z.namelist())
    assert len(names)==len(z.namelist()) and z.testzip() is None, 'Повторы или повреждения в APK.'
    assert {'classes.dex','assets/runtime/manifest.json'} <= names
    libraries={name for name in names if name.startswith('lib/') and name.endswith('.so')}
    assert all(name.startswith('lib/arm64-v8a/') for name in libraries), 'В APK есть библиотека другой архитектуры.'
    assert {'lib/arm64-v8a/libapp.so','lib/arm64-v8a/libflutter.so','lib/arm64-v8a/libtawcroot.so','lib/arm64-v8a/libtranslate_jni.so'} <= libraries
    assert len(libraries) >= 21, 'Потеряна нативная библиотека; сравните с исходным APK.'
    for name in sorted(libraries):
        with z.open(name) as f:hdr=f.read(20)
        assert hdr[:5]==b'\x7fELF\x02' and struct.unpack_from('<H',hdr,18)[0]==183,name
    assert not any('signing-private' in n or n.endswith(('key.properties','.p12','.jks','.keystore','whale-girl.zip')) for n in names)
    info=json.loads(z.read('assets/runtime/manifest.json')); assert info['abi']=='arm64-v8a'
    # These modules are inside the guest, not merely in flutter_assets.
    runtime_tool = importlib.util.spec_from_file_location(
        "ru_hive_bridge", Path(__file__).with_name("patch-ru212-bridge.py"))
    bridge = importlib.util.module_from_spec(runtime_tool)
    runtime_tool.loader.exec_module(bridge)
    bridge.manifest_guard(info)
    payload = bridge.payload()
    assert info["ruHiveBridge"] == bridge.hashes(payload)
    for path, raw in payload.items():
        relative = path.removeprefix(bridge.PREFIX)
        if relative not in bridge.GUEST_ONLY:
            mirror_path = "assets/flutter_assets/packages/dsh_agent_host/" + relative
            assert z.read(mirror_path) == raw, mirror_path
    assert info["runtimeVersion"] == bridge.bridge_version(payload)
    rootfs = "assets/runtime/" + info["rootfs"]
    assert info["rootfsBytes"] == z.getinfo(rootfs).file_size
    with z.open(rootfs) as stream:
        assert hashlib.file_digest(stream, "sha256").hexdigest() == info["rootfsSha256"]
    pending = {**payload, bridge.INFO: None}
    with z.open(rootfs) as stream, tarfile.open(fileobj=stream, mode="r|xz") as guest:
        for member in guest:
            if member.name not in pending:
                continue
            assert member.isreg(), member.name
            expected = pending.pop(member.name)
            with guest.extractfile(member) as file:
                raw = file.read()
            if expected is None:
                assert json.loads(raw)["runtimeVersion"] == info["runtimeVersion"]
            else:
                assert raw == expected, member.name
            if not pending:
                break
    assert not pending, sorted(pending)
print(f"Гостевая среда Hive: {len(payload)} файлов совпадают побайтно с исходниками.")
print(f'Подтверждено ELF/AArch64: {len(libraries)} библиотек; проверено выравнивание 16 КиБ.')
print('Подпись, пакет, ярлыки, отдельные providers, ARM64, Flutter AOT и комплектность runtime проверены.')
