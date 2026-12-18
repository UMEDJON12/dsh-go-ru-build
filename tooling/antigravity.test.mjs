// SPDX-License-Identifier: AGPL-3.0-only
// Node 22+. All account responses are synthetic, no Google account/key/API use.
import assert from 'node:assert/strict'
import {test} from 'node:test'
import {once} from 'node:events'
import {tmpdir} from 'node:os'
import * as fs from 'node:fs/promises'
import {join} from 'node:path'
import {createServer} from 'node:http'
import {configure, enable, gatePath, invoke, parseLogin, normalizeAnswer, selected, failureType,
  publicFailure, trustedInstaller, checkManifest, installerFetch, Issue} from '../app/assets/engine/auth/agy-core.mjs'
import {CliSession} from '../app/assets/engine/auth/agy-control.mjs'
import {usageRows} from '../app/assets/engine/auth/agy-quota.mjs'

async function work(t) {
  const root=await fs.mkdtemp(join(tmpdir(),'ag-ru-test-'))
  t.after(()=>fs.rm(root,{recursive:true,force:true}))
  return root
}
const answer='4/FAKE_TEST_ABC'
const nonce='session-one'
const manualUrl='https://antigravity.google/oauth-callback'
const testUrl='http://localhost:51121/auth/callback'
function authURL(redirect=testUrl) {
  const q=new URLSearchParams({client_id:'fixture.apps.googleusercontent.com',state:nonce,
    redirect_uri:redirect,response_type:'code',code_challenge_method:'S256',code_challenge:'x'.repeat(43)})
  return 'https://accounts.google.com/o/oauth2/auth?'+q.toString()
}
const manual=parseLogin(authURL(manualUrl))
const auto=parseLogin(authURL())
const issue = id => error => error instanceof Issue && publicFailure(error)===id
const sample={quota:{'gemini-5h':{remaining_fraction:0.374,reset_time:'2026-12-14T08:11:00Z'},
  'gemini-weekly':{remaining_fraction:0.88,reset_in_seconds:500},'claude-weekly':{remaining_fraction:0.2}}}
function ok(stdout='',stderr=''){return {code:0,stdout,stderr}}
function fake(root,{connected=false,installed=true,usage=async()=>ok(JSON.stringify(sample)),login,helpStderr=true}={}){
  const events=[],calls=[]
  let available=installed,signed=connected
  const session=new CliSession({root,emit:e=>events.push(e),routes:['managed','home','system'],
    binary:async path=>path==='home'&&available,
    installer:async()=>{available=true;calls.push('install');return 1},
    run:async(path,args,options)=>{
      assert.equal(path,'home')
      const action=args.join(' '); calls.push(action)
      if(action==='login --help')return helpStderr?ok('','--status --no-browser'):ok('--status --no-browser')
      if(action==='login --status')return signed?ok('private-account-name'):{code:1,stderr:'Error: not signed in',stdout:''}
      if(action==='logout'){ signed=false;return ok() }
      if(action==='usage --json'||action==='usage')return await usage(action)
      if(action==='login'||action==='login --no-browser'){
        const res=await login(action,options,session)
        signed=res.code===0
        return res
      }
      throw new Error('unexpected invocation')
    }})
  return {session,calls,events}
}

test('official loopback URI and separate manual redirect with S256 and state',()=>{
  assert.equal(auto.manual,false)
  assert.equal(manual.manual,true)
  assert.equal(parseLogin(authURL('http://127.0.0.1:51222/auth/callback')).manual,false)
  for(const name of ['http://localhost:51121/oauth-callback','http://localhost:80/auth/callback',
    'http://host.test:51121/auth/callback','https://antigravity.google.bad/oauth-callback',
    'https://antigravity.google/oauth-callback?extra=1','http://user@localhost:51121/auth/callback']) {
    assert.throws(()=>parseLogin(authURL(name)),issue('url'))
  }
  for(const raw of [authURL().replace('S256','plain'),authURL()+'&state=other',authURL()+'&other=123',
    authURL().replace('accounts.google.com','accounts.google.com.evil'),authURL().replace('https://','http://')]){
    assert.throws(()=>parseLogin(raw),issue('url'))
  }
})
test('manual: normalize whitespace, uppercase HTTPS, single-use full link including state or raw code',()=>{
  assert.equal(normalizeAnswer('  4/FAKE\n_TE ST_ABC ',manual),answer)
  assert.equal(normalizeAnswer(' HtTpS://antigravity.google/oauth-cal\nlback?state=session-one&code=4%2FFAKE_TEST_ABC  ',manual),answer)
})
test('manual: reject wrong session/host/scheme, replay of automatic URLs, blank and malformed values',()=>{
  for(const v of ['', '   ', '12', 'broken input!', 'not:a:code', 'javascript:foo', 'x'.repeat(8193),
    'Http://localhost:51121/oauth-callback?code=abc123&state=session-one',
    manualUrl+'?code=abc123&state=previous',manualUrl+'?code=abc123',manualUrl+'?code=abc123&state='+nonce+'&code=abc123',
    manualUrl+'?code=abc123&state='+nonce+'#redirect',manualUrl+'?code=abc123&state='+nonce+'&error=x']){
    assert.throws(()=>normalizeAnswer(v,manual),issue('input'))
  }
  assert.throws(()=>normalizeAnswer(answer,auto),issue('input'))
  assert.throws(()=>normalizeAnswer(answer,null),issue('input'))
})
test('synthetic CLI manages ephemeral loopback; application only delivers a validated outbound URL',async t=>{
  const root=await work(t)
  const server=createServer((req,res)=>{
    const u=new URL(req.url,'http://localhost')
    res.writeHead(u.pathname==='/auth/callback'&&u.searchParams.get('state')===nonce?200:403)
    res.end()
  })
  t.after(()=>server.close())
  server.listen(0,'127.0.0.1')
  await once(server,'listening')
  const address='http://127.0.0.1:'+server.address().port+'/auth/callback'
  const {session,calls,events}=fake(root,{installed:false,login:async(action,options)=>{
    assert.equal(action,'login')
    const link=authURL(address)
    options.onStdout('Opening your browser:\n '+link.slice(0,34))
    assert.equal(events.some(x=>x.browser),false)
    options.onStdout('Opening your browser:\n '+link+'\nWaiting…')
    assert.equal((await fetch(address+'?state=other')).status,403)
    assert.equal((await fetch(address+'?state='+nonce+'&code=FAKE_ONLY')).status,200)
    return ok()
  }})
  assert.equal((await session.start('connect')).state,'connected')
  assert.equal(calls.filter(s=>s==='install').length,1)
  assert.deepEqual(events.map(e=>e.phase),['install','config','browser'])
  assert.equal(await selected(root),1)
})
test('busy loopback, CLI timeout, no connectivity and cancellation map to fixed errors, not success',async t=>{
  const root=await work(t)
  const busy=createServer()
  busy.listen(0,'127.0.0.1');await once(busy,'listening');t.after(()=>busy.close())
  const retry=createServer()
  retry.listen(busy.address().port,'127.0.0.1')
  const [failure]=await once(retry,'error')
  for(const [text,id] of [[failure.code,'port'],['deadline exceeded','timeout'],['offline','network'],['access_denied','cancelled']]){
    const {session}=fake(root,{login:async()=>({code:1,stdout:'',stderr:text})})
    await assert.rejects(()=>session.start('connect'),issue(id))
    assert.equal(await selected(root),null)
  }
})
test('bounded pipes stop hung subprocess on deadline and cancellation',async t=>{
  const root=await work(t)
  const args=['-e','setInterval(()=>{},10000)']
  await assert.rejects(()=>invoke(process.execPath,args,{cwd:root,ms:100}),issue('timeout'))
  const ctrl=new AbortController()
  const task=invoke(process.execPath,args,{cwd:root,signal:ctrl.signal})
  ctrl.abort();await assert.rejects(task,issue('cancelled'))
  await assert.rejects(()=>invoke(process.execPath,['-e','console.log("test")'],{cwd:root,limit:1}),issue('format'))
})
test('manual input accepted only inside a waiting CLI, invalid input can be corrected, duplicate ignored',async t=>{
  const root=await work(t)
  const sent=[]
  const {session,events}=fake(root,{login:async(action,options,s)=>{
    assert.equal(action,'login --no-browser')
    options.onSpawn({stdin:{writable:true,end:s=>sent.push(s)}})
    s.receive({kind:'answer',value:'UNSOLICITED'})
    options.onStdout('https://antigravity.google/not-a-link\n'+authURL(manualUrl)+'\n')
    s.receive({kind:'answer',value:'?bad'})
    s.receive({kind:'answer',value:answer})
    s.receive({kind:'answer',value:'SECOND_ATTEMPT'})
    return ok()
  }})
  assert.equal((await session.start('manual')).state,'connected')
  assert.deepEqual(sent,[answer+'\n'])
  assert.deepEqual(events.map(e=>e.phase),['config','manual','invalid','verifying'])
  assert.equal(JSON.stringify(events).includes(answer),false)
})
test('existing CLI detected by status (help via stderr), settings and credential markers untouched',async t=>{
  const root=await work(t)
  const token=join(root,'antigravity-oauth-token')
  await fs.writeFile(token,'SYNTHETIC-FILE-DO-NOT-READ')
  const {session,calls}=fake(root,{connected:true})
  assert.deepEqual(await session.start('status'),{state:'connected'})
  assert.deepEqual(calls,['login --help','login --status'])
  assert.equal(await selected(root),1)
  assert.equal(JSON.parse(await fs.readFile(join(root,'.dsh/agy-link/runtime-overrides.json'),'utf8')).nativeSubagents,false)
  assert.equal(await fs.readFile(token,'utf8'),'SYNTHETIC-FILE-DO-NOT-READ')
  assert.equal((await session.start('disconnect')).state,'off')
  assert.equal(await selected(root),null)
  assert.equal(await fs.readFile(token,'utf8'),'SYNTHETIC-FILE-DO-NOT-READ')
})
test('failed or cancelled reconnect never logs out or changes the previous route, account marker and settings unrelated to CLI policy',async t=>{
  const root=await work(t)
  const marker=join(root,'antigravity-oauth-token')
  await fs.writeFile(marker,'ONLY_A_SYNTHETIC_SENTINEL')
  const dir=join(root,'.dsh','agy-link')
  await fs.mkdir(dir,{recursive:true})
  const config=join(dir,'runtime-overrides.json')
  await fs.writeFile(config,JSON.stringify({existing:{enabled:true},nativeSubagents:false}))
  await enable(root,1,true)
  const initial=await fs.readFile(gatePath(root),'utf8')
  for(const [action,cause,stderr] of [['reconnect','network','network offline'],['reconnect','cancelled','cancelled'],
      ['manual','timeout','timed out'],['manual','auth','invalid_grant']]){
    const {session,calls}=fake(root,{connected:true,login:async()=>({code:1,stderr,stdout:''})})
    await assert.rejects(()=>session.start(action),issue(cause))
    assert.equal(calls.includes('logout'),false)
    assert.equal(await fs.readFile(marker,'utf8'),'ONLY_A_SYNTHETIC_SENTINEL')
    assert.equal(await fs.readFile(gatePath(root),'utf8'),initial)
    assert.deepEqual(JSON.parse(await fs.readFile(config,'utf8')).existing,{enabled:true})
  }
})
test('known prior connection gets expired state and disappears from model picker',async t=>{
  const root=await work(t)
  await enable(root,1,true)
  const {session}=fake(root)
  assert.equal((await session.start('status')).state,'expired')
  assert.equal(await selected(root),null)
  assert.equal((await session.start('status')).state,'expired')
})
test('no cli does not install on passive check; explicit reconnect never calls logout first',async t=>{
  const root=await work(t)
  const a=fake(root,{installed:false})
  assert.equal((await a.session.start('status')).state,'off');assert.deepEqual(a.calls,[])
  const b=fake(root,{connected:true,helpStderr:false,login:async()=>({code:1,stderr:'cancelled',stdout:''})})
  await assert.rejects(()=>b.session.start('reconnect'),issue('cancelled'))
  assert.ok(!b.calls.includes('logout'))
})
test('atomic single-account overrides preserve unrelated settings and prevent accidental overwrite',async t=>{
  const root=await work(t)
  await configure(root)
  const path=join(root,'.dsh/agy-link/runtime-overrides.json')
  await fs.writeFile(path,JSON.stringify({unrelated:{mode:'green'},nativeSubagents:true,'Auto-Warmup':'On'}))
  await configure(root)
  const value=JSON.parse(await fs.readFile(path))
  assert.deepEqual(value,{unrelated:{mode:'green'},nativeSubagents:false,'Auto-Warmup':'Off',
    autoWarmup:false,maxAccounts:1,multiAccount:false,accountRotation:false,quotaRotation:false})
  assert.equal((await fs.stat(path)).mode & 0o077,0)
  for(const data of ['{','null','[]','"text"']) {
    await fs.writeFile(path,data)
    await assert.rejects(()=>configure(root),issue('settings'))
    assert.equal(await fs.readFile(path,'utf8'),data)
  }
  await fs.unlink(path)
  const other=join(root,'other')
  await fs.writeFile(other,'unchanged');await fs.symlink(other,path)
  await assert.rejects(()=>configure(root),issue('settings'))
  assert.equal(await fs.readFile(other,'utf8'),'unchanged')
})
test('only approved ARM64 manifests; no cross-site URLs or modification of a pinned installer',async()=>{
  const d={version:'1.5.30',sha512:'8'.repeat(128),
    url:'https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.30-11/linux-arm/cli_linux_arm64.tar.gz'}
  assert.deepEqual(checkManifest(Buffer.from(JSON.stringify(d))),d)
  for(const patch of [{sha512:'abcd'},{url:d.url+'?extra'},{url:d.url.replace('storage.googleapis.com','invalid.test')},{version:'1.5.25'}]){
    assert.throws(()=>checkManifest(Buffer.from(JSON.stringify({...d,...patch}))),issue('unverified'))
  }
  assert.equal(trustedInstaller(Buffer.from('untrusted')),false)
  await assert.rejects(()=>installerFetch(['-fsSL','http://invalid.test/']),issue('unverified'))
})
test('parse Gemini weekly and 5-hour quota buckets with fractions and absolute/relative reset time',()=>{
  const now=Date.parse('2026-12-13T22:30:00Z')
  assert.deepEqual(usageRows(JSON.stringify(sample),now),[
    {window:'five',remaining:37.4,reset:Date.parse('2026-12-14T08:11:00Z')},
    {window:'weekly',remaining:88,reset:now+500000}])
  assert.deepEqual(usageRows(JSON.stringify({buckets:[
    {id:'gemini-5h',remainingFraction:0,resetTime:{seconds:1800000000}},
    {id:'gemini-weekly',remainingPercent:'50%',resetTime:'2026-12-14T11:00:00+03:00'}]})),[
      {window:'five',remaining:0,reset:1800000000000},{window:'weekly',remaining:50,reset:Date.parse('2026-12-14T08:00:00Z')}])
  assert.deepEqual(usageRows('Gemini\n5-hour: 99% remaining (resets in 2h 5m)\nWeekly: 30% used\nClaude\nWeekly: 80% remaining',now),[
    {window:'five',remaining:99,reset:now+7500000},{window:'weekly',remaining:70}])
  assert.deepEqual(usageRows(JSON.stringify({quota:{'gemini-weekly':{disabled:true,remaining_fraction:1}}})),[])
  assert.deepEqual(usageRows('{malformed'),[])
})
test('one retry via official usage on 401, revoked token never retried more than once',async t=>{
  const root=await work(t)
  for(const forever of [false,true]){
    let attempts=0
    const {session}=fake(root,{connected:true,usage:async()=>{
      if(++attempts===1 || forever)return {code:1,stdout:'',stderr:'HTTP 401 account revoked'}
      return ok(JSON.stringify(sample))
    }})
    if(forever)await assert.rejects(()=>session.start('quota'),issue('auth'))
    else assert.equal((await session.start('quota')).rows.length,2)
    assert.equal(attempts,2)
  }
})
test('raw diagnostics and account metadata never appear in public errors or returned quota values',async t=>{
  const root=await work(t)
  const sensitive='NOT_A_USER_CREDENTIAL_XYZ'
  const reason=failureType('network error header='+sensitive)
  assert.equal(reason,'network')
  assert.equal(publicFailure(new Error(sensitive)),'failed')
  const {session}=fake(root,{connected:true,usage:async()=>ok(JSON.stringify({...sample,notes:sensitive,account:sensitive}))})
  await session.start("status")
  const response=await session.start('quota')
  assert.ok(!JSON.stringify(response).includes(sensitive))
  assert.equal((await fs.readFile(gatePath(root),'utf8')).includes(sensitive),false)
})
// ru.3: the obsolete text-only assertion is superseded by the live MCP/ACP suite in antigravity-link.test.mjs.
