#!/usr/bin/env python3
"""Local release gate: provenance, ABI, engine upgrade and port marker checks.
No account, browser, phone, network, executed guest or signing material needed.
"""
import json,hashlib,sys,struct,zipfile,os
from pathlib import Path as P
from collections import Counter
if not __debug__: raise SystemExit('Do not run this verification under Python -O')
if len(sys.argv)!=4: raise SystemExit('usage: python3 tooling/verify-ru195-payload.py PREVIOUS.apk CURRENT.apk OUTPUT.json')
previous, current, output = map(P,sys.argv[1:])
repo=P(__file__).resolve().parents[1]
def digest(p):
 with open(p,'rb') as handle:
  m=hashlib.sha256()
  for x in iter(lambda: handle.read(1<<20),b''): m.update(x)
  return m.hexdigest()
def zhash(z,n):
 with z.open(n) as handle:
  m=hashlib.sha256()
  for x in iter(lambda: handle.read(1<<20),b''):m.update(x)
  return m.hexdigest()
old='1ddb8fb829f771903f851a2ef6493c709e626c9dffab0f6164cf874ab7c52cb3'
assert digest(previous)==old
with zipfile.ZipFile(previous) as o, zipfile.ZipFile(current) as c:
 assert c.testzip()==None and not any(v>1 for v in Counter(c.namelist()).values())
 m='assets/runtime/manifest.json'
 v=json.loads(c.read(m)); orig=json.loads(o.read(m)); v0=orig
 assert v==orig
 assert v['dshVersion']=='0.3.0-rc.1' and v['abi']=='arm64-v8a' and v['nodeVersion']=='24.22.3'
 assert v['upgrade']==v0['upgrade'] and v['abi']==v0['abi'] and v['ubuntuVersion']==v0['ubuntuVersion']
 assert all(not (n.startswith(('root','home','var','data')) or '..' in P(n).parts) for n in v['upgrade']['paths'])
 prefix='lib/arm64-v8a/'
 payload={n for n in o.namelist() if n.startswith('assets/runtime/') and not n.endswith('/')}
 payload.update(prefix+n for n in v['jniLibs'])
 payload.add(prefix+'libtawcroot.so')
 assert len(payload)==10,sorted(payload)
 hashes={}
 for n in sorted(payload):
  h=zhash(c,n)
  assert zhash(o,n)==h,n
  local=repo/'runtime/out/arm64-v8a'/('jniLibs/'+n[4:] if n.startswith('lib/') else n)
  if n.endswith('/libtawcroot.so'):
   assert digest(repo/'runtime/out-tawcroot/jniLibs/arm64-v8a/libtawcroot.so')==h,n
  else: assert digest(local)==h,n
  hashes[n]=h
 assert v['rootfsSha256']==hashes['assets/runtime/'+v['rootfs']]
 libs=lambda z:{n for n in z.namelist() if n.startswith('lib/') and not n.endswith('/')}
 assert libs(o)<=libs(c),libs(o)-libs(c)
 assert all(n.startswith(prefix) for n in libs(c))
 for n in libs(c):
  head=c.open(n).read(20)
  assert head[:5]==b'\x7fELF\x02' and struct.unpack_from('<H',head,18)[0]==183,n
 aot=c.read(prefix+'libapp.so')
 textMarkers=['1.9.0-ru.5+12140042','События ACP: ','Поля чанка','не запрашивалось','Скопировать детали ошибки','Google Antigravity','Проверить лимит','Вставьте ссылку или код из браузера','Переподключить аккаунт','Установить ярлык лимитов для Jieshuo+','dshgo-ru-thought-ticker-v190','offline-thought-model-zh','Системное уведомление:', 'Загрузить китайский пакет','Удалить китайский пакет','translateZh']
 def inImage(needle):
  return needle.encode() in aot or needle.encode('utf-16-le') in aot
 contained={t:inImage(t) for t in textMarkers}
 assert all(contained.values()),contained
 dex=b''.join(c.read(m) for m in c.namelist() if m.startswith('classes') and m.endswith('.dex'))
 jvm=['dsh/antigravity','com.umedjon.dshgo.ru.action.ANTIGRAVITY_QUOTA','/opt/dsh-app/auth/agy-control.mjs','translateZh','statusZh','downloadZh','deleteZh','requested_zh_ru','requested_en_ru','DSH_TELEMETRY_DISABLED','ru-privacy.patch.yml']
 assert all(n.encode() in dex for n in jvm),[n for n in jvm if n.encode() not in dex]
 assets=lambda z:{n for n in z.namelist() if n.startswith('assets/') and not n.endswith('/')}
 user_files=[n for n in c.namelist() if n.endswith(('.p12','.jks','.keystore','.idsig','local.properties','release-password.txt','key.properties','whale-girl.zip'))]
 assert not user_files
 js=lambda z:{n for n in assets(z) if n.endswith(('.js','.css','.html','.wasm'))}
 assert js(o)<=js(c),sorted(js(o)-js(c))
 assert not assets(o)-assets(c),sorted(assets(o)-assets(c))
 modules={}
 for name in ('agy-core.mjs','agy-control.mjs','agy-fetch.mjs','agy-adapter.mjs','agy-quota.mjs','dsh-agy-link.mjs','agy-acp.mjs','agy-mcp.mjs','agy-diagnostic.mjs','agy-profile.mjs','index.mjs'):
  asset='assets/flutter_assets/assets/engine/auth/'+name
  expected=digest(repo/'app/assets/engine/auth'/name)
  assert zhash(c,asset)==expected,asset
  modules[name]=expected
 assert b'retrieveUserQuotaSummary' not in dex and b'.agy_quota_auth.json' not in dex
 report=dict(checked_provider_modules=modules,previous_sha256=old,signed_sha256=digest(current),signed_size=current.stat().st_size,
   runtime=v['runtimeVersion'],previous_runtime=v0['runtimeVersion'],entry_counts=v['entries'],
   unchanged_runtime_sha256=hashes,upgrade_policy=v['upgrade'],aot_binary_strings=contained,
   native_binary_strings=jvm,aot_library_sha256=zhash(c,prefix+'libapp.so'),
   arm64_lib_count=len(libs(c)),added_arm64=sorted(libs(c)-libs(o)),
   previous_arm64_count=len(libs(o)),web_content_count=len(js(c)),previous_web_content_count=len(js(o)),
   removed_assets=sorted(assets(o)-assets(c)),additional_assets=sorted(assets(c)-assets(o)))
 output.write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
 print('Runtime: 10/10. Android JNI:',len(libs(c)),'Web:',len(js(c)),'Flutter markers:',len(contained),'Native markers:',len(jvm))
 print('Assets delta',len(report['removed_assets']),'removed;',len(report['additional_assets']),'added. Upgrade policy unchanged.')

