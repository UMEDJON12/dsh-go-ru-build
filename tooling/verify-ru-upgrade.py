#!/usr/bin/env python3
"""Compare signed APK identity and version: this statically verifies upgrade eligibility, not a device install."""
import pathlib
import re
import subprocess
import sys
if not __debug__:
    raise SystemExit('Python -O must not disable release checks.')
if len(sys.argv) != 4:
    raise SystemExit('usage: verify-ru-upgrade.py PUBLISHED.apk NEW.apk ANDROID_BUILD_TOOLS')
old,new,tools=map(pathlib.Path,sys.argv[1:])
expected_cert='6fee8859f34c878f0d951a724f60791695c9345097aa75ac59f6e75b891be6b2'
expected_package='com.umedjon.dshgo.ru'
def tool(name,*args):
    return subprocess.check_output([str(tools/name),*map(str,args)],text=True)
def identity(apk):
    badge=tool('aapt2','dump','badging',apk)
    assert re.search(r"^native-code: 'arm64-v8a'\s*$",badge,re.M)
    assert "application-label:'DSH Go RU'" in badge
    p=re.findall(r"(?m)^package: name='([^']+)' versionCode='([0-9]+)' versionName='([^']+)'",badge)
    assert len(p)==1
    cert=re.findall(r'(?im)^Signer #\d+ certificate SHA-256 digest: ([a-f0-9]{64})\s*$',tool('apksigner','verify','--verbose','--print-certs',apk))
    assert len(cert)==1 and cert[0]==expected_cert
    pkg,code,version=p[0]
    assert pkg==expected_package
    return int(code),version
previous,v0=identity(old);current,v1=identity(new)
assert previous == 12140044 and v0 == '2.0.0-ru.2' and current == previous + 1
assert v1=='2.0.0-ru.3' and current == 12140045
print(f'Android upgrade identity matches: {expected_package} | {v0} ({previous}) → {v1} ({current}) | same verified release certificate; ARM64 only.')
