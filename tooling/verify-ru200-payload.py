#!/usr/bin/env python3
"""Compare 2.0 RU ARM64 assets to the pinned upstream or a verified signed 2.0.0-ru baseline.
No credentials or installed apps are accessed. Run without -O.
"""
import json,hashlib,sys,struct,zipfile
from pathlib import Path
from collections import Counter
if not __debug__: raise SystemExit('Run without Python -O')
if len(sys.argv)!=4:raise SystemExit('usage: tooling/verify-ru200-payload.py OFFICIAL-2.0-or-RU.1-or-RU.2.apk RU-2.0.apk OUTPUT.json')
upstream, candidate, results=map(Path,sys.argv[1:])
root=Path(__file__).resolve().parents[1]
def sha(f):
 h=hashlib.sha256()
 with f:
  for chunk in iter(lambda:f.read(1024*1024),b''):h.update(chunk)
 return h.hexdigest()
def digest(p):return sha(p.open('rb'))
def member(z,n):return sha(z.open(n))
def assets(z,prefix):return {f for f in z.namelist() if f.startswith(prefix) and not f.endswith('/')}
official='38833f7310f538d1f66153f068a3588721a00c4072f8b698a1729b462913ca2a'
baseline='0d9974cb53cfd11a6b4e85931ca8399baeef81bb36c9436065570479b9bec11d'
reference=digest(upstream)
ru2='5793267b5fd6600a210b0afb8e72aedc475f8643fa03092103e29b9bfa601d46'
assert reference in {official,baseline,ru2}, 'Unexpected reference build'
if reference==ru2:
 evidence=json.loads((root/'docs/ru-fork/ru202-payload.json').read_text())
 assert evidence['signed_sha256']==ru2 and evidence['previous_apk_sha256_recorded']==baseline
ru1=json.loads((root/'docs/ru-fork/ru200-payload.json').read_text())
assert ru1['signed_sha256']==baseline and ru1['upstream_apk']==official
prev=json.loads((root/'docs/ru-fork/ru195-payload.json').read_text())
assert prev['signed_sha256']=='e35d91c28d2c452795104a47e030a810d51208f6fb812eb77396b9e3f9cdf04e'
assert prev['runtime'].startswith('r16-dsh0.3.0-rc.1-')
with zipfile.ZipFile(upstream) as o, zipfile.ZipFile(candidate) as c:
 assert c.testzip()==None and not any(v>1 for v in Counter(c.namelist()).values())
 path='assets/runtime/manifest.json'
 m=json.loads(c.read(path))
 assert m==json.loads(o.read(path))
 assert m['dshVersion']=='0.3.0-rc.2' and m['nodeVersion']=='24.22.3'
 assert m['abi']=='arm64-v8a' and m['runtimeVersion'].startswith('r17-dsh0.3.0-rc.2-')
 assert m['upgrade']==prev['upgrade_policy']
 assert m['upgrade']['baseId']=='4e5b05dadfef6bb2a6dbd00872ec8309320b1fc9c12b922d7a50157d6737fc38'
 assert len(m['upgrade']['paths'])==15
 for path in m['upgrade']['paths']:
  assert not path.startswith(('/','root','home','var','data')) and '..' not in Path(path).parts
  assert not path.startswith(('usr/local/bin/agy','opt/dsh-app','opt/agy','mnt','sdcard','storage'))
 prefix='lib/arm64-v8a/'
 payload=assets(o,'assets/runtime/')|{prefix+n for n in m['jniLibs']}|{prefix+'libtawcroot.so'}
 assert len(payload)==10
 shipped={}
 for name in sorted(payload):
  local=root/'runtime/out/arm64-v8a'/('jniLibs/'+name[4:] if name.startswith('lib/') else name)
  if name.endswith('/libtawcroot.so'): local=root/'runtime/out-tawcroot/jniLibs/arm64-v8a/libtawcroot.so'
  h=member(c,name)
  assert h==member(o,name)==digest(local),name
  shipped[name]=h
 assert m['rootfsSha256']==shipped['assets/runtime/'+m['rootfs']]
 libs=assets(c,'lib/');assert assets(o,'lib/')<=libs,sorted(assets(o,'lib/')-libs)
 assert all(n.startswith(prefix) for n in libs)
 aligned={}
 for name in sorted(libs):
  with c.open(name) as f:
   head=f.read(64)
   assert head[:6]==b'\x7fELF\x02\x01' and struct.unpack_from('<H',head,18)[0]==183,name
   offset=struct.unpack_from('<Q',head,32)[0]
   size,count=struct.unpack_from('<HH',head,54)
   assert 56<=size<=512 and 1<=count<=512 and 64<=offset<=2**20,name
   f.seek(offset)
   segments=[]
   for i in range(count):
    row=f.read(size)
    assert len(row)==size
    kind,flags,pos,addr,phys,filesz,memsz,boundary=struct.unpack_from('<II6Q',row)
    if kind!=1:continue
    assert filesz<=memsz and pos+filesz<=c.getinfo(name).file_size,name
    assert boundary>=16384 and (boundary & (boundary-1))==0 and pos%16384==addr%16384,name
    segments.append(boundary)
   assert segments,name
   aligned[name]=min(segments)
 aot=c.read(prefix+'libapp.so')
 phrases=['2.0.0-ru.3+12140045','Этот уровень размышлений недоступен в текущем чате.','Возобновить чат для выбора уровня размышлений','Закреплённые','Сменить агента','его получит другой поставщик','Контекст в черновике, он ещё не отправлен.','Не удалось перенести название или закрепление.','События ACP: ','Поля чанка','не запрашивалось','Скопировать детали ошибки',
  'Google Antigravity','Проверить лимит','Вставьте ссылку или код из браузера','Переподключить аккаунт',
  'Установить ярлык лимитов для Jieshuo+','dshgo-ru-thought-ticker-v190','offline-thought-model-zh','Системное уведомление:',
  'Загрузить китайский пакет','Удалить китайский пакет','translateZh',
  'Движок агента','Каналы моделей','Служба агентов на компьютере',
  'Возможности агентов','Не удалось установить защищённое соединение','Быстрый доступ',
  'Плагины этого чата','Информация о чате','Не удалось прочитать файл. Выберите его заново.',
  'Загрузка инструментов, тайм-ауты и переподключение','Уведомления Focus в HyperOS отключены']
 contains={t:t.encode() in aot or t.encode('utf-16-le') in aot for t in phrases}
 assert all(contains.values()),[t for t in phrases if not contains[t]]
 dex=b''.join(c.read(n) for n in c.namelist() if n.startswith('classes') and n.endswith('.dex'))
 jvm=['dsh/antigravity','com.umedjon.dshgo.ru.action.ANTIGRAVITY_QUOTA','/opt/dsh-app/auth/agy-control.mjs',
  'prepareRussianDshWeb', '__DSH_LOCALE__', 'translateZh','statusZh','downloadZh','deleteZh','requested_zh_ru','requested_en_ru','DSH_TELEMETRY_DISABLED','ru-privacy.patch.yml']
 assert all(n.encode() in dex for n in jvm),[n for n in jvm if n.encode() not in dex]
 assert b'retrieveUserQuotaSummary' not in dex and b'.agy_quota_auth.json' not in dex
 assert not any(n.endswith(('.p12','.jks','.keystore','.idsig','local.properties','release-password.txt','key.properties','whale-girl.zip')) or 'signing-private/' in n for n in c.namelist())
 official_assets=assets(o,'assets/flutter_assets/assets/')
 app_assets=assets(c,'assets/flutter_assets/assets/')
 skipped=official_assets-app_assets
 # Proprietary optional art was already absent in RU.5. Core engine/host/web assets stay.
 assert skipped==({'assets/flutter_assets/assets/companion/whale-girl.zip'} if reference==official else set()), sorted(skipped)
 hostprefix='assets/flutter_assets/packages/dsh_agent_host/'
 icon_dir='android/app/src/main/res/mipmap-xxxhdpi/'
 previews={}
 for variant in ('','_night','_frost','_ink'):
  name=icon_dir+'ic_launcher'+variant+'_foreground.png'
  h=digest(root/'app'/name)
  assert member(c,'assets/flutter_assets/'+name)==h, name
  previews[name]=h
 agent_assets=assets(c,hostprefix)
 assert agent_assets==assets(o,hostprefix) and len(agent_assets)==34
 for name in sorted(agent_assets):
  assert member(c,name)==member(o,name)==digest(root/'runtime/agent-host'/name[len(hostprefix):]),name
 authprefix='assets/flutter_assets/assets/engine/auth/'
 modules={}
 for name in sorted(assets(c,authprefix)):
  short=name[len(authprefix):]
  h=digest(root/'app/assets/engine/auth'/short)
  assert member(c,name)==h,name
  modules[short]=h
 assert len(modules)==15 and set(prev['checked_provider_modules'])<=set(modules)
 for name,h in prev['checked_provider_modules'].items():
  if name not in ('agy-core.mjs','agy-profile.mjs','index.mjs'): assert modules[name]==h,name
 assert modules==ru1['checked_provider_modules']
 if reference==baseline:
  assert assets(c,authprefix)==assets(o,authprefix)
  for short,h in modules.items(): assert member(o,authprefix+short)==h,short
  assert shipped==ru1['official_runtime_sha256']
  assert m['runtimeVersion']==ru1['runtime']
 assert modules['dsh-agy-link.mjs']==prev['checked_provider_modules']['dsh-agy-link.mjs']
 report=dict(version_name='2.0.0-ru.3',version_code=12140045,application_id='com.umedjon.dshgo.ru',
   upstream_apk=official,comparison_apk=reference,previous_apk_sha256_recorded=ru2,
   signed_sha256=digest(candidate),signed_size=candidate.stat().st_size,
   runtime=m['runtimeVersion'],previous_runtime=ru1['runtime'],entry_counts=m['entries'],
   official_runtime_sha256=shipped,unchanged_upgrade_policy=m['upgrade'],aot_binary_strings=contains,
   native_binary_strings=jvm,aot_library_sha256=member(c,prefix+'libapp.so'),
   arm64_lib_count=len(libs),min_load_alignment_bytes=aligned,added_arm64=sorted(libs-assets(o,'lib/')),
   embedded_host_files=len(agent_assets),embedded_host_matches_reference=True,apk_flutter_assets=len(app_assets),ru_launcher_previews=previews,
   omitted_optional_art=sorted(skipped),checked_provider_modules=modules)
 results.write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
 print('Verified 10 runtime assets,',len(libs),'ARM64 libraries,',len(contains),'AOT markers,',len(jvm),'Android markers,',len(modules),'auth modules,',len(agent_assets),'host files.')
