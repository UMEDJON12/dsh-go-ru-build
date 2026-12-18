#!/usr/bin/env python3
"""Prove that the cross-AOT SDK matches the actual installed Flutter VM bytes."""
import hashlib,json,shutil,subprocess,sys,tempfile,zipfile
from pathlib import Path

if not __debug__ or len(sys.argv)!=5:
    raise SystemExit('verify-ru203-flutter-engine.py SDK_FLUTTER NDK_LLVM_STRIP SIGNED.apk OUTPUT.json')
sdk,strip,apk,report=map(Path,sys.argv[1:])
revision=(sdk/'bin/internal/engine.version').read_text(encoding='ascii').strip()
assert revision=='deb287481e3ce9468f3434937ced4240a70539ca'
artifact=sdk/'bin/cache/artifacts/engine/android-arm64-release'
jar=artifact/'flutter.jar'
snapshot=artifact/'linux-x64/gen_snapshot'
key='lib/arm64-v8a/libflutter.so'
def digest(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f,'sha256').hexdigest()

with tempfile.TemporaryDirectory(prefix='dsh-flutter-vm-') as work, zipfile.ZipFile(jar) as engine, zipfile.ZipFile(apk) as app:
    stock,=[n for n in engine.namelist() if n.endswith('/libflutter.so')]
    raw,packaged=Path(work)/'raw.so',Path(work)/'packaged.so'
    with raw.open('wb') as out, engine.open(stock) as src:
        shutil.copyfileobj(src,out,1024*1024)
    subprocess.run([strip,'--strip-unneeded',raw,'-o',packaged],check=True)
    with app.open(key) as sig:
        vm=hashlib.file_digest(sig,'sha256').hexdigest()
    assert vm==digest(packaged), 'Flutter VM in APK does not match release SDK.'
    result={
        'sdk_engine_revision':revision,
        'sdk_release_jar_sha256':digest(jar),
        'sdk_arm64_release_gen_snapshot_sha256':digest(snapshot),
        'sdk_unstripped_arm64_vm_sha256':digest(raw),
        'sdk_vm_after_llvm_strip_unneeded_sha256':digest(packaged),
        'apk_arm64_vm_sha256':vm,
    }
report.write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8')
print('Flutter SDK ARM64 release VM, after the same NDK strip, exactly matches signed APK:',vm)
