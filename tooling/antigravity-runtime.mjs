// SPDX-License-Identifier: AGPL-3.0-only
// Exercises the installed DSH LLM, Cordis, tool registry, policy, approval
// and execution pipeline. The isolated account, CLI and file data are test-only.
import { createRequire } from 'node:module'
import { fileURLToPath, pathToFileURL } from 'node:url'
import { join,resolve } from 'node:path'
import { spawn,execFile } from 'node:child_process'
import {promisify} from 'node:util'
import { tmpdir } from 'node:os'
import * as fs from 'node:fs/promises'
import assert from 'node:assert/strict'
import { registerAgyProvider,PROVIDER } from '../app/assets/engine/auth/agy-adapter.mjs'
import { enable } from '../app/assets/engine/auth/agy-core.mjs'

if (process.argv.length!==3) throw new Error('Supply the path to the matching opt/dsh runtime.')
const require=createRequire(join(resolve(process.argv[2]),'package.json'))
const load=async name=>import(pathToFileURL(require.resolve('@deepseek-ai/'+name)))
const {version}=require('@deepseek-ai/dsh/package.json')
const api=await load('dsh-llm')
const {LlmAdapter,LlmError,resolveRetryPolicy,BlockAssembler}=api
const root=await fs.mkdtemp(join(tmpdir(),'dsh-ru-abi-'))
const {Context}=await load('cordis')
const ctx=new Context()
const fixture = fileURLToPath(new URL('./ag-fixtures/cli.mjs',import.meta.url))
const sample=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Y9ZcWYAAAAASUVORK5CYII=','base64')
let runs=0, approvals=0, starts=0, reads=0, mode='tools'
const proposed=[],executed=[]
const list=['low','medium','high','xhigh'].map(e => 'gemini-4-hydrogen-' + e + '   Gemini 4 Hydrogen (' + e + ')').join('\n')
const model='gemini-4-hydrogen'
try {
  for(const name of ['dsh-session-data-persisted','dsh-session-projection','dsh-agent','dsh-llm']){
    await ctx.plugin((await load(name)).default)
  }
  ctx.provide('systemPrompt',{tools:()=>{}})
  ctx.provide('approval',{request:async ({toolName})=>{
    if (mode==='script') {
      proposed.push(toolName)
      return toolName === 'phone_action' ? 'rejected' : 'allowed-once'
    }
    assert.equal(toolName,'read'); approvals++
    return mode==='deny'?'rejected':'allowed-once'
  }})
  ctx.on('tools/pre-execute', async exec=>({kind:'ask',reason:'Synthetic device check: '+exec.name}))
  const services=await load('dsh-tools')
  await ctx.plugin(services.default)
  await ctx.plugin(await load('dsh-tool-registry-native'))
  const hostFile=join(root,'report.txt')
  await fs.writeFile(hostFile,'DSH_FIXTURE_RESULT')
  ctx.provide('attachments',{
    fileHostPath(ref){assert.equal(ref.name,'report.txt'); return hostFile},
    async readImageRequest(ref,target,signal){
      assert.equal(ref.width,target.width);signal.throwIfAborted();reads++
      return {data:sample,mediaType:'image/png'}
    },
  })
  ctx.provide('fs',{processPathFromHostPath(path){assert.equal(path,hostFile); return 'report.txt'}})
  const service=ctx.get('tools')
  for(const name of ['read','bash','phone_action','write']){
    service.register(services.defineTool({
      name,description:'Local demo: '+name,
      parameters: name==='phone_action' ? {action:{type:'string',required:true}} :
        {path:{type:'string',required:true},...(name==='write'?{text:{type:'string',required:true}}:{})},
      output:{schema:{type:'string'},render:(_args,value)=>[{type:'text',text:value}]},
      execute:async args=>{
        if (mode==='script') {
          assert.equal(args.path,'greet.sh')
          const path=join(root,'greet.sh')
          executed.push(name)
          if (name==='write') {
            // A fixture only. Never evaluate arbitrary input, even during tests.
            assert.equal(args.text,'echo DSH_RU_CHECK')
            await fs.writeFile(path,'echo DSH_RU_CHECK\n',{mode:0o600,flag:'wx'})
            return 'fixture saved'
          }
          assert.equal(name,'bash')
          assert.equal(await fs.readFile(path,'utf8'),'echo DSH_RU_CHECK\n')
          const out=await promisify(execFile)('/bin/bash',['--noprofile','--norc','greet.sh'],{
            env:{PATH:'/bin:/usr/bin'},cwd:root,timeout:3000,maxBuffer:1024,
          })
          return out.stdout.trim()
        }
        assert.equal(name,'read')
        assert.equal(args.path,'report.txt')
        runs++; return fs.readFile(hostFile,'utf8')
      },
    }))
  }
  const agent={ctx,session:{id:'fixture-session'}}
  const tools=service.getAll().map(def=>services.projectToolSchema(def,true))
  assert.equal(tools.length,4)
  const llm=ctx.get('llm')
  const dispose=registerAgyProvider({llm,LlmAdapter,LlmError,resolveRetryPolicy,root,direct:'',
    binary:async()=>true,getAttachments:()=>ctx.get('attachments'),
    run:async(_path,args)=>{assert.deepEqual(args,['models']);return {code:0,stdout:list,stderr:''}},
    launch:(_path,args,opts)=>{
      starts++
      if (mode.startsWith('failure:')) {
        const transport=fileURLToPath(new URL('./ag-fixtures/transport.mjs',import.meta.url))
        return spawn(process.execPath,[transport,mode.slice(8),...args],opts)
      }
      const proc=spawn(process.execPath,[fixture,...args],{...opts,env:{...opts.env,
        DSH_TEST_CASE:mode,DSH_TEST_MODEL:model+'-xhigh',DSH_TEST_DIAGNOSTIC:'1'}})
      proc.stderr.on('data',s=>{const n=/test assertion at line (\d+)/.exec(s);if(n) console.error('Fixture assertion line '+n[1])})
      return proc
    }})
  assert.deepEqual(llm.listProviders(),[{id:PROVIDER,name:'Google Antigravity'}])
  assert.deepEqual(await llm.listModels(PROVIDER),[])
  await enable(root,1,true)
  const available=await llm.listModels(PROVIDER)
  assert.equal(available.length,1)
  assert.equal(available[0].provider,PROVIDER)
  assert.deepEqual(available[0].inputModalities,['text','image'])
  assert.equal(await llm.isModelInCatalog(PROVIDER,'default'),false)
  assert.equal(await llm.isModelInCatalog(PROVIDER,model),true)
  const info=await llm.resolveModelInfo(PROVIDER,model)
  assert.deepEqual(info.reasoning.efforts.map(e=>e.id),['low','medium','high','xhigh'])
  const item=api.createUserMessage({content:[
    {type:'text',text:'Синтетический вопрос'},
    {type:'file',attachment:{attachmentId:'sha256:'+'a'.repeat(64),name:'report.txt',bytes:18,mediaType:'text/plain'}},
    {type:'image',attachment:{attachmentId:'sha256:'+'b'.repeat(64),name:'pixel.png',width:1,height:1,bytes:sample.length,mediaType:'image/png'}},
  ],source:{kind:'user'}})
  const signal=AbortSignal.timeout(20000)
  const stream=async messages=>{
    const assembler=new BlockAssembler()
    for await (const f of llm.adapterStream({provider:PROVIDER,model,reasoningEffort:'xhigh',messages,tools,signal})) {
      if(f.type==='error' || f.reason?.kind==='error') throw new Error('Host adapter failed: '+(f.error?.code??f.reason?.error?.code??'unknown'))
      assembler.push(f)
    }
    return assembler
  }
  for(mode of ['tools','deny']){
    const first=await stream([item])
    assert.equal(first.finish.kind,'tool-calls')
    const [thought,call]=first.blocks()
    assert.equal(thought.type,'reasoning')
    assert.equal(call.type,'tool-call')
    assert.equal(call.name,'read')
    assert.equal(runs,mode==='tools'?0:1)
    const result=await service.execute({calls:[call],agent,signal})
    const outcome=result.results[0]
    assert.equal(outcome.callId,call.id)
    assert.equal(Boolean(outcome.result.isError),mode==='deny')
    assert.equal(runs,1)
    const message=api.createToolResultMessage({callId:call.id,content:outcome.result.content,isError:!!outcome.result.isError})
    const second=await stream([item,first.message({provider:PROVIDER,model}),message])
    assert.equal(second.finish.kind,'stop')
    assert.equal(second.blocks()[0].text,mode==='deny'?'Действие отменено.':'Файл прочитан: DSH_FIXTURE_RESULT')
    assert.equal(second.usage.totalTokens,5)
  }
  assert.deepEqual({starts,runs,approvals,reads},{starts:2,runs:1,approvals:2,reads:2})
  mode='script'
  const history=[item]
  for(const name of ['write','bash','phone_action']){
    const x=await stream(history)
    assert.equal(x.finish.kind,'tool-calls')
    const call=x.blocks().at(-1)
    assert.equal(call.name,name)
    const {results:[outcome]}=await service.execute({calls:[call],agent,signal})
    assert.equal(outcome.callId,call.id)
    assert.equal(Boolean(outcome.result.isError),name==='phone_action')
    history.push(x.message({provider:PROVIDER,model}),
      api.createToolResultMessage({callId:call.id,content:outcome.result.content,isError:!!outcome.result.isError}))
  }
  const final=await stream(history)
  assert.equal(final.finish.kind,'stop')
  assert.equal(final.blocks()[0].text,'Сценарий запущен. Доступ к телефону не разрешён.')
  assert.deepEqual(proposed,['write','bash','phone_action'])
  assert.deepEqual(executed,['write','bash'])
  assert.equal(starts,3) // 3 turns, not 8: tool rounds continued the original process.
  assert.equal(reads,3)
  // Recovery inside the real DSH runtime. The controlled CLI deliberately
  // requests the action a second time on the answer-only path.
  for (mode of ['before-tool','after-tool']) {
    const first=await stream([item])
    const call=first.blocks().at(-1)
    assert.equal(first.finish.kind,'tool-calls')
    assert.equal(call.name,'read')
    const {results:[outcome]}=await service.execute({calls:[call],agent,signal})
    assert.equal(outcome.callId,call.id)
    assert.equal(Boolean(outcome.result.isError),false)
    const reply=api.createToolResultMessage({callId:call.id,content:outcome.result.content,isError:false})
    const final=await stream([item,first.message({provider:PROVIDER,model}),reply])
    assert.equal(final.finish.kind,'stop')
    assert.equal(final.blocks().filter(x=>x.type==='text').map(b=>b.text).join('').trim(),'Файл проверен.')
  }
  assert.deepEqual({starts,runs,approvals,reads},{starts:5,runs:3,approvals:4,reads:5})
  // Exercise the actual Cordis -> dsh-llm -> provider -> public finish
  // event that becomes an LlmFailure in the phone's transcript.
  for (const [scenario,reason,status] of [['unknown','MODEL_NOT_FOUND',400],['rpc','VALIDATION_REQUIRED',403],
        ['limit','RESOURCE_EXHAUSTED',429],['lost','ACP_INCOMPLETE',undefined],['empty-proxy','CONNECTION_REFUSED',undefined],
        ['shapes','THOUGHT_ONLY',undefined]]) {
    mode='failure:'+scenario
    const prompt=api.createUserMessage({content:[{type:'text',text:'покажи текущую дату командой date'}],
      source:{kind:'user'}})
    const events=[]
    for await (const f of llm.adapterStream({provider:PROVIDER,model,reasoningEffort:'medium',messages:[prompt],
        tools,signal:AbortSignal.timeout(8000)})) events.push(f)
    assert.equal(events.length,1)
    const terminal=JSON.parse(JSON.stringify(events[0]))
    assert.equal(terminal.type,'finish')
    assert.equal(terminal.reason.kind,'error')
    const {failure}=terminal.reason
    assert.ok(failure.message.startsWith('Google Antigravity: '))
    assert.ok(failure.message.includes('Причина: '+reason))
    assert.equal(failure.status,status)
    if (scenario==='shapes') {
      assert.match(failure.message,/Поля события: jsonrpc, method, params/)
      assert.match(failure.message,/Поля чанка: sessionUpdate, content, _meta, другие/)
      assert.match(failure.message,/Поля результата: stopReason, usage, другие/)
      assert.match(failure.message,/Продолжение: запрошено один раз$/)
    }
    assert.doesNotMatch(JSON.stringify(terminal),/PRIVATE_SENTINEL|Bearer|access_token|127\.0\.0\.1/i)
    assert.equal(LlmError.fromFailure(failure).message,failure.message)
  }
  assert.equal(starts,11)
  console.log('DSH finish.error -> LlmFailure: 400/403/429, process interruption and silent network error and safe THOUGHT_ONLY details: PASS.')
  await enable(root,1,false)
  assert.deepEqual(await llm.listModels(PROVIDER),[])
  dispose()
  assert.deepEqual(llm.listProviders(),[])
  console.log(`DSH ${version}: catalog, XHigh, image, file, ACP, MCP, reasoning, 7 approvals (5 accepted, 2 denied), file read/write, local bash fixture, phone request refused, 7 result round-trips, usage, removal: PASS.`)
}finally{await ctx.fiber.dispose();await fs.rm(root,{recursive:true,force:true})}
