#!/usr/bin/env python3
"""Manifest-to-DEX release check. Only OS components live outside the APK.
The output contains public class names and counts, no app or account state.
"""
import json,re,subprocess,sys,tempfile,zipfile
from pathlib import Path
if not __debug__:raise SystemExit('Do not use -O')
if len(sys.argv)!=4:raise SystemExit('verify-ru200-manifest.py SIGNED.apk BUILD_TOOLS OUTPUT.json')
apk,bt,out=map(Path,sys.argv[1:])
dump=subprocess.check_output([bt/'aapt2','dump','xmltree','--file','AndroidManifest.xml',apk],text=True,errors='replace')
badge=subprocess.check_output([bt/'aapt2','dump','badging',apk],text=True,errors='replace')
pkg=re.search(r"^package: name='([^']+)'",badge,re.M)[1]
assert pkg=='com.umedjon.dshgo.ru'
assert not re.search(r'android:debuggable\([^)]*\)=true',dump)
assert re.search(r'android:allowBackup\([^)]*\)=false',dump)
components={}
framework=[]
install_markers=[]
initializer=[]
blocks=re.split(r'(?m)^\s*E: ',dump)[1:]
for index,block in enumerate(blocks):
    kind=block.split(' ',1)[0]
    if kind not in ('activity','application','service','provider','receiver','meta-data','activity-alias'): continue
    attr='targetActivity' if kind=='activity-alias' else 'name'
    m=re.search(r'android:'+attr+r'\([^)]*\)="([^"]+)"',block)
    if not m:continue
    name=m[1]
    if kind=='meta-data':
        if not re.search(r'android:value\([^)]*\)="androidx\.startup"',block):continue
        kind='initializer'
        initializer.append(name)
    # Android framework Application lives in the device framework. Google Play's
    # official photo-picker backport descriptor is disabled metadata, NOT an APK
    # class. Do not exempt any other service, or a marker that became runnable.
    # https://developer.android.com/training/data-storage/shared/photo-picker
    if kind=='service' and name=='com.google.android.gms.metadata.ModuleDependencies':
        assert re.search(r'android:enabled\([^)]*\)=false',block), name
        assert re.search(r'android:exported\([^)]*\)=false',block), name
        marker=blocks[index+1:index+4]
        assert len(marker)==3 and marker[0].startswith('intent-filter ')
        assert marker[1].startswith('action ') and '="com.google.android.gms.metadata.MODULE_DEPENDENCIES"' in marker[1]
        assert marker[2].startswith('meta-data ') and '="photopicker_activity:0:required"' in marker[2]
        assert re.search(r'android:value\([^)]*\)=""',marker[2])
        assert not install_markers, name
        install_markers.append({'service':name,'enabled':False,'exported':False,'module':'photopicker_activity:0:required'})
        continue
    if name.startswith('android.'):
        assert name=='android.app.Application' and kind=='application', name
        framework.append(name)
        continue
    if name.startswith('.'):name=pkg+name
    if '.' not in name:name=pkg+'.'+name
    components.setdefault(name,kind)
assert components and any(k=='activity' for k in components.values()) and initializer
assert not any('androidx.work.' in n for n in initializer if n.endswith('TestInitializer'))
classes=set()
ctors=set()
dex_counts={}
with zipfile.ZipFile(apk) as z, tempfile.TemporaryDirectory(prefix='dsh-dex-') as d:
    dex=[n for n in z.namelist() if re.fullmatch(r'classes(?:\d+)?\.dex',n)]
    assert dex and 'classes.dex' in dex
    for n in sorted(dex):
        dst=Path(d)/n
        dst.write_bytes(z.read(n))
        count=0
        with subprocess.Popen([bt/'dexdump',dst],stdout=subprocess.PIPE,stderr=subprocess.DEVNULL) as p:
            target=None
            mode=0
            for line in p.stdout:
                if line.startswith(b'  Class descriptor'):
                    name=line.split(b"'")[1][1:-1].decode('utf-8','replace').replace('/','.')
                    count+=1
                    if name in components:
                        assert name not in classes
                        classes.add(name)
                        target=name
                    else:target=None
                    mode=0
                elif target:
                    if b'name          :' in line: mode=1 if b"'<init>'" in line else 0
                    elif mode==1 and b'type          :' in line: mode=2 if b"'()V'" in line else 0
                    elif mode==2 and b'access        :' in line:
                        if b'PUBLIC' in line and b'CONSTRUCTOR' in line:ctors.add(target)
                        mode=0
            assert p.wait()==0,n
        assert count>0
        dex_counts[n]=count
        dst.unlink()
report={'package':pkg,'dex':dex_counts,'components':components,'framework':framework,'non_executable_google_install_markers':install_markers,'initializer':initializer,
        'not_defined':sorted(components.keys()-classes),'missing_public_empty_constructor':sorted(components.keys()-ctors)}
out.write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print('After R8:',sum(dex_counts.values()),'classes;',len(dex_counts),'DEX; no-arg constructors:',len(ctors),'/',len(components),'; platform:',framework)
assert not report['not_defined'],report['not_defined']
assert not report['missing_public_empty_constructor'],report['missing_public_empty_constructor']
