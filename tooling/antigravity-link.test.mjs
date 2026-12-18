// SPDX-License-Identifier: AGPL-3.0-only
// Offline assertions. All identities and model responses are artificial.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { once } from 'node:events'
import { spawn } from 'node:child_process'
import { join } from 'node:path'
import { tmpdir } from 'node:os'
import { fileURLToPath } from 'node:url'
import * as fs from 'node:fs/promises'
import { enable, Issue, selected, normalizeAnswer, activeSession, gatePath } from '../app/assets/engine/auth/agy-core.mjs'
import { CliSession } from '../app/assets/engine/auth/agy-control.mjs'
import { registerAgyProvider, PROVIDER, discover, createProjection } from '../app/assets/engine/auth/agy-adapter.mjs'
import { openBridge, makeTools, guard } from '../app/assets/engine/auth/agy-mcp.mjs'
import { turnArgs } from '../app/assets/engine/auth/agy-acp.mjs'

const cli = fileURLToPath(new URL('./ag-fixtures/cli.mjs',import.meta.url))
const ok = stdout => ({code:0,stdout,stderr:''})
const list = ok(['low','medium','high','xhigh'].map(e =>
  'gemini-4-hydrogen-' + e + '   Gemini 4 Hydrogen (' + e + ')').join('\n') + '\nother-v1  Другой\n')
const sample = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Y9ZcWYAAAAASUVORK5CYII=','base64')
const img = {type:'image',attachment:{attachmentId:'sha256:synthetic',bytes:sample.length,width:1,height:1}}
const content = [{type:'text',text:'Синтетический вопрос @report.txt'},img]
const user = {id:1,role:'user',content}
const tools = ['read','bash','phone_action','agy_tool'].map(name => ({name,description:name,
  parameters:{type:'object',properties:{path:{type:'string'},action:{type:'string'}}}}))
class LlmError extends Error { constructor(message,code) { super(message);this.code=code } }
class LlmAdapter { imageRequestTarget(_provider,_model,image) {return {width:image.width,height:image.height}} }
async function environment(t, testCase = 'text') {
  const root = await fs.mkdtemp(join(tmpdir(),'ru3-link-'))
  let adapter, disposed=0, starts=0, reads=0
  const spawned=[]
  const llm = {registerAdapter(keys,a) { assert.deepEqual(keys,[PROVIDER]); adapter=a; return ()=>{disposed++} }}
  const dispose = registerAgyProvider({llm,LlmError,LlmAdapter,resolveRetryPolicy:v=>v,root,direct:'',
    routes:['local','home','system'],binary:async n=>n==='home',
    run:async (path,args,opts) => {
      assert.equal(path,'home')
      assert.deepEqual(args,['models'])
      assert.ok(!Object.keys(opts.env).some(v=>/TOKEN|KEY|PASSWORD/.test(v)))
      return list
    },
    launch:(path,args,opts)=>{
      starts++
      assert.equal(path,'home')
      assert.ok(args.includes('acp') && args.includes('--disable-telemetry'))
      assert.ok(!args.join(' ').includes('Синтетический вопрос'))
      const child=spawn(process.execPath,[cli,...args],{...opts,env:{...opts.env,DSH_TEST_CASE:testCase,DSH_TEST_DIAGNOSTIC:'1'}})
      child.stderr.on('data',s=>{ const n=/test assertion at line (\d+)/.exec(s);if(n)t.diagnostic('CLI fixture line '+n[1]) })
      spawned.push(child)
      return child
    },
    getAttachments:()=>({readImageRequest:async (ref,target,signal)=>{
      assert.equal(ref.attachmentId,img.attachment.attachmentId)
      assert.equal(target.width,1);signal.throwIfAborted();reads++
      return {data:sample,mediaType:'image/png'}
    }}),
  })
  t.after(async()=>{dispose();assert.equal(disposed,1);await fs.rm(root,{recursive:true,force:true})})
  await enable(root,1,true)
  const drive=async opts => {
    const frames=[]
    const request={model:'gemini-4-hydrogen',messages:[user],tools,signal:AbortSignal.timeout(10000),...opts}
    const call=await adapter.prepareCall(PROVIDER,request.model,request.signal)
    for await(const item of call.stream(request))frames.push(item)
    return frames
  }
  return {root,adapter,drive,dispose,spawned,count:()=>({starts,reads})}
}
test('catalog only folds real siblings; no fake default or unauthenticated fallback',()=>{
  const models=discover(list)
  assert.deepEqual(models.map(m=>m.id),['gemini-4-hydrogen','other-v1'])
  assert.equal(models[0].name,'Gemini 4 Hydrogen')
  assert.deepEqual(models[0].reasoning.efforts.map(e=>e.id),['low','medium','high','xhigh'])
  assert.deepEqual(models[0].inputModalities,['text','image'])
  assert.equal(discover(ok('[{"id":"gemini-z-low","display_name":"Only low"}]'))[0].id,'gemini-z-low')
  assert.throws(()=>discover({...list,stderr:'Please sign in'}),e=>e.id==='auth')
  assert.throws(()=>discover(ok('default   fake')),e=>e.id==='catalog')
  assert.throws(()=>discover(ok('model-test   access_token=PRIVATE_SENTINEL')),e=>e.id==='private')
})
test('status finds the signed-in primary agy even if a second route is not connected',async t=>{
  const {root}=await environment(t)
  await enable(root,0,true)
  const identity=join(root,'antigravity-oauth-token')
  await fs.writeFile(identity,'TEST_ONLY')
  const calls=[]
  const session=new CliSession({root,emit:()=>{},routes:['guest','home','system'],binary:async n=>n!=='system',
    run:async (bin,args)=>{
      calls.push(bin+' '+args.join(' '))
      return args[1]==='--help'?ok('--status --no-browser'):bin==='home'?ok(''): {code:1,stdout:'',stderr:'not signed in'}
    }})
  assert.deepEqual(await session.start('status'),{state:'connected'})
  assert.equal(await selected(root),1)
  assert.deepEqual(calls,['guest login --help','guest login --status','home login --help','home login --status'])
  assert.equal(await fs.readFile(identity,'utf8'),'TEST_ONLY')
})
test('manual input accepts mixed-case callback matching only the verified active flow',()=>{
  const active={manual:true,redirect:'http://localhost:51121/auth/callback',state:'TEST'}
  assert.equal(normalizeAnswer(' Http://LOCALHOST:51 121/auth/call\nback?state=TEST&code=CODE123 ',active),'CODE123')
  assert.throws(()=>normalizeAnswer('Http://localhost:51121/auth/callback?state=OTHER&code=CODE123',active))
  assert.throws(()=>normalizeAnswer('Http://localhost:51121/auth/callback?state=TEST&code=CODE123',{...active,manual:false}))
})
test('old chat resolves the default alias through the real model, but picker never lists it',async t=>{
  const {adapter,root,drive,dispose}=await environment(t)
  assert.equal((await adapter.resolveModel(PROVIDER,'default')).name,'Gemini 4 Hydrogen')
  assert.ok(!(await adapter.listModels(PROVIDER)).some(m=>m.id==='default'))
  const result=await drive({model:'default',tools:[]})
  assert.equal(result.at(-1).reason.kind,'stop')
  assert.equal(result.find(i=>i.type==='text-delta').text,'Проверка выполнена.')
  assert.equal(result.find(i=>i.type==='usage').usage.totalTokens,5)
  await enable(root,1,false)
  assert.deepEqual(await adapter.listModels(PROVIDER),[])
  await assert.rejects(()=>adapter.resolveModel(PROVIDER,'default'),e=>e.code==='AUTH_REQUIRED')
  dispose()
})
test('DSH image is only read through the normalized attachment service; history retains document handles, not private reasoning',async()=>{
  let reads=0
  const project=createProjection(async()=>{reads++;return {data:sample,mediaType:'image/png'}},new AbortController().signal)
  const blocks=await project.prompt([{role:'assistant',content:[{type:'reasoning',text:'PRIVATE_REASONING'}]},user,user])
  assert.equal(reads,1)
  assert.equal(blocks.filter(x=>x.type==='image').length,2)
  assert.equal(blocks[0].data,sample.toString('base64'))
  assert.ok(blocks.at(-1).text.includes('report.txt')&&!blocks.at(-1).text.includes('PRIVATE_REASONING'))
  await assert.rejects(()=>project.prompt([{role:'user',content:[{type:'image',path:'/not-an-attachment'}]}]),e=>e.id==='images')
  await assert.rejects(()=>project.prompt([]),e=>e.id==='text')
})
test('real schema projection sanitizes RE2, repairs untyped arrays, strips internal names, preserves exact DSH names',()=>{
  const rows=makeTools({tools:[...tools,{name:'phone.action',parameters:{type:'object',properties:{items:{type:'array'}}}}]},'dsh')
  assert.equal(rows.length,4)
  assert.equal(rows.at(-1).local,'phone.action')
  assert.notEqual(rows.at(-1).wire.name,'phone_action')
  assert.ok(rows.at(-1).wire.inputSchema.properties.items.items.type)
  assert.ok(!rows.some(row=>row.local==='agy_tool'))
  assert.ok(!turnArgs('fixture').some(a=>a.includes('skip-permissions')))
})
test('loopback bridge refuses unknown origin, missing capability and non-admitted tools',async t=>{
  let calls=0
  const bridge=await openBridge({tools},()=>{calls++},async()=>true)
  t.after(()=>bridge.close())
  const server=bridge.servers[0]
  const options={method:'POST',headers:{'Content-Type':'application/json'},
    body:JSON.stringify({jsonrpc:'2.0',id:1,method:'tools/call',params:{name:'not_admitted'}})}
  assert.equal((await fetch(server.url,options)).status,403)
  options.headers.Authorization=server.headers[0].value
  options.headers.Origin='https://example.invalid'
  assert.equal((await fetch(server.url,options)).status,403)
  delete options.headers.Origin
  assert.equal((await (await fetch(server.url,options)).json()).error.code,-32602)
  assert.equal(calls,0)
})
for (const mode of ['tools','deny','batch','replay']) test('real ACP stdio + HTTP MCP → DSH callback → same reply: '+mode,async t=>{
  const {drive,count}=await environment(t,mode)
  const first=await drive()
  assert.equal(first.at(-1).reason.kind,'tool-calls')
  assert.equal(first[1].type,'reasoning-delta')
  assert.equal(first[1].text,'Проверяю вложение.')
  const call=first.find(i=>i.block?.type==='tool-call').block
  assert.equal(call.name,'read')
  assert.deepEqual(JSON.parse(call.arguments),{path:'report.txt'})
  const reply={role:'tool',toolCallId:call.id,isError:mode==='deny',
    content:[{type:'text',text:mode==='deny'?'Отказ пользователя':'DSH_FIXTURE_RESULT'}]}
  const messages=[user,{role:'assistant',content:[call]},reply]
  let second=await drive({messages,...(mode==='replay'?{tools:[...tools,{name:'extra',parameters:{type:'object'}}]}:{})})
  if(mode==='batch'){
    const block=second.find(i=>i.block?.type==='tool-call').block
    assert.equal(block.name,'phone_action')
    second=await drive({messages:[...messages,{role:'assistant',content:[block]},
      {role:'tool',toolCallId:block.id,isError:false,content:[{type:'text',text:'DSH_FIXTURE_TITLE'}]}]})
  }
  assert.equal(second.at(-1).reason.kind,'stop')
  const answer=second.find(i=>i.type==='text-delta').text
  assert.equal(answer,mode==='deny'?'Действие отменено.':mode==='replay'?'Результат предыдущего шага принят.':'Файл прочитан: DSH_FIXTURE_RESULT')
  assert.equal(count().starts,mode==='replay'?2:1)
})
for(const mode of ['secret','privateError','old','noimage'])test('no silent loss of content or leaked diagnostics: '+mode,async t=>{
  const {drive}=await environment(t,mode)
  await assert.rejects(()=>drive(),e=>e instanceof LlmError && !JSON.stringify(e).includes('PRIVATE_SENTINEL') &&
    !e.message.includes('PRIVATE_SENTINEL') && e.message.includes(({old:'инструменты',noimage:'изображение',secret:'авторизации',privateError:'войдите'})[mode]))
})
test('cancelling a DSH turn terminates the subprocess',async t=>{
  const {drive,spawned}=await environment(t,'timeout')
  const signal=AbortSignal.timeout(900)
  await assert.rejects(()=>drive({signal}),e=>e.code==='ABORTED')
  assert.equal(spawned.length,1)
  const child=spawned[0]
  if (!child.signalCode && child.exitCode===null) await once(child,'close')
  assert.ok(child.signalCode || child.exitCode!==null)
})
test('secrets fail closed in errors, tool parameters, callback URLs and model output',()=>{
  for(const s of ['refresh_token=SYNTHETIC','client_id = TEST','client_secret:private',
      '{"access_token":"TEST"}','https://localhost:5991/auth/callback?code=TEST','GOCSPX-TEST','ya29.TEST']){
    assert.throws(()=>guard(s),e=>e instanceof Issue && e.id==='private' && !e.message.includes(s))
  }
})

test('ru.2 markers are retained; a status refresh does not invalidate a session, unlike new login',async t=>{
  const {root}=await environment(t)
  const old=JSON.stringify({route:1,expired:false})+'\n'
  await fs.writeFile(gatePath(root),old)
  assert.equal(await selected(root),1)
  const session=await activeSession(root)
  await enable(root,1,true)
  assert.equal(await fs.readFile(gatePath(root),'utf8'),old)
  await enable(root,1,true,false,true)
  const next=await activeSession(root)
  assert.notEqual(next.key,session.key)
  await enable(root,1,true)
  assert.deepEqual(next,await activeSession(root))
})
test('never replay a pending tool result after a fresh login on the same route',async t=>{
  const {drive,root,count}=await environment(t,'tools')
  const first=await drive()
  const call=first.find(i=>i.block?.type==='tool-call').block
  const reply={role:'tool',toolCallId:call.id,isError:false,content:[{type:'text',text:'DSH_FIXTURE_RESULT'}]}
  await enable(root,1,true,false,true)
  await assert.rejects(drive({messages:[user,{role:'assistant',content:[call]},reply]}),
    error=>error.code==='AUTH_REQUIRED')
  assert.equal(count().starts,1)
})

test('compatibility: model + thought_level when no atomic model route is advertised',async t=>{
  const {drive,count}=await environment(t,'config')
  const frames=await drive()
  assert.equal(frames.at(-1).reason.kind,'stop')
  assert.equal(frames.find(f=>f.type==='text-delta').text,'Проверка выполнена.')
  assert.equal(count().starts,1)
})
for (const mode of ['before-tool','after-tool']) test('ru.5 thought-only → one authorized MCP operation, no duplicate: '+mode,async t=>{
  const {drive,count}=await environment(t,mode)
  const initial=await drive()
  assert.equal(initial.at(-1).reason.kind,'tool-calls')
  const call=initial.find(event=>event.block?.type==='tool-call').block
  assert.equal(call.name,'read')
  assert.deepEqual(JSON.parse(call.arguments),{path:'report.txt'})
  const reply={role:'tool',toolCallId:call.id,isError:false,content:[{type:'text',text:'DSH_FIXTURE_RESULT'}]}
  const final=await drive({messages:[user,{role:'assistant',content:[call]},reply]})
  assert.equal(final.at(-1).reason.kind,'stop')
  assert.equal(final.filter(e=>e.type==='tool-call-delta').length,0)
  assert.equal(final.filter(e=>e.type==='text-delta').map(x=>x.text).join('').trim(),'Файл проверен.')
  assert.deepEqual(count(),{starts:1,reads:1})
})
