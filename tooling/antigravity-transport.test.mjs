// SPDX-License-Identifier: AGPL-3.0-only
// Only the subprocess and model data are fixtures. The adapter, auth marker,
// packet parsing, error boundary, timing and process lifecycle are production.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { fileURLToPath } from 'node:url'
import { join } from 'node:path'
import { tmpdir } from 'node:os'
import { mkdtemp, rm } from 'node:fs/promises'
import { spawn } from 'node:child_process'
import { registerAgyProvider, PROVIDER } from '../app/assets/engine/auth/agy-adapter.mjs'
import { failureDetail, inspectError, ErrorLines } from '../app/assets/engine/auth/agy-diagnostic.mjs'
import { enable, Issue } from '../app/assets/engine/auth/agy-core.mjs'

const upstream=fileURLToPath(new URL('./ag-fixtures/upstream-acp.mjs',import.meta.url))
const script=fileURLToPath(new URL('./ag-fixtures/transport.mjs',import.meta.url))
const rows=['low','medium','high','xhigh'].map(e=>'gemini-4-hydrogen-'+e+'   Gemini 4 Hydrogen ('+e+')').join('\n')
class LlmError extends Error{ constructor(message,code,opts){super(message);this.code=code;this.status=opts?.status} }
async function drive(t,mode) {
  const root=await mkdtemp(join(tmpdir(),'ru4-check-'))
  let adapter,launched=0
  const dispose=registerAgyProvider({root,direct:'',LlmError,LlmAdapter:class{},
    llm:{registerAdapter(ids,obj){adapter=obj;return ()=>{}}},binary:async()=>true,resolveRetryPolicy:p=>p,
    run:async()=>mode==='models'?{code:23,stderr:'HTTP 429 RESOURCE_EXHAUSTED PRIVATE_SENTINEL',stdout:''}:{code:0,stdout:rows,stderr:''},
    launch:(_path,args,opts)=>{
      launched++
      if(mode==='spawn')return spawn(join(root,'missing-cli'),args,opts)
      if (mode.startsWith('upstream:')) return spawn(process.execPath,[upstream,...args],{
        ...opts,env:{...opts.env,MOCK_ACP_MODE:mode.slice(9)}})
      return spawn(process.execPath,[script,mode,...args],opts)
    }})
  t.after(async()=>{
    dispose()
    assert.equal(launched,mode==='models'?0:1,'no replay of a submitted prompt')
    await rm(root,{recursive:true,force:true})
  })
  await enable(root,0,true)
  const signal=AbortSignal.timeout(8000)
  const call=await adapter.prepareCall(PROVIDER,'gemini-4-hydrogen',signal)
  const result=[]
  for await(const event of call.stream({signal,tools:[],messages:[{id:1,role:'user',content:[{type:'text',text:'покажи текущую дату командой date'}]}]}))
    result.push(event)
  return result
}
for(const mode of ['modern','modern-atomic','compat','already','string-id','split','close-race','no-lf','banner','bracket-warning']) {
  test('ACP → DSH: '+mode,async t=>{
    const result=await drive(t,mode)
    assert.equal(result.at(-1).reason.kind,'stop')
    assert.equal(result.filter(x=>x.type==='text-delta').map(x=>x.text).join(''),mode==='split'?'Текущая дата 📅.':'Готово.')
    if(mode==='split') assert.equal(result.find(x=>x.type==='reasoning-delta').text,'Фрагмент 1')
    assert.equal(result.find(x=>x.type==='usage').usage.totalTokens,5)
  })
}
for(const [mode,reason,stage,details,status] of [
  ['auth','AUTH_REQUIRED','создание сеанса','Код JSON-RPC: -32000'],
  ['unknown','MODEL_NOT_FOUND','выбор модели','Код JSON-RPC: -32602',400],
  ['unknown-rpc','RPC_ERROR','выбор модели','Код JSON-RPC: -32003'],
  ['rpc','VALIDATION_REQUIRED','создание сеанса','HTTP: 403',403],
  ['nonzero','PERMISSION_DENIED','инициализация ACP','Код выхода agy: 37',403],
  ['proot','PROOT','инициализация ACP','Код выхода agy: 1'],
  ['signal','EXIT','инициализация ACP','Сигнал: SIGTERM'],
  ['spawn','ENOENT','запуск agy','Источник: процесс agy'],
  ['models','RESOURCE_EXHAUSTED','список моделей','Код выхода agy: 23',429],
  ['empty-proxy','CONNECTION_REFUSED','ответ модели','Источник: диагностика agy'],
  ['empty-auth','AUTH_REQUIRED','ответ модели','Источник: диагностика agy'],
  ['limit','RESOURCE_EXHAUSTED','ответ модели','HTTP: 429',429],
  ['billing','BILLING_DISABLED','ответ модели','HTTP: 403',403],
  ['banner-failed','MODEL_NOT_SET','ответ модели','Источник: сообщение agy'],
  ['stale','EMPTY_RESPONSE','ответ модели','Время запроса: '],
  ['quiet','EMPTY_RESPONSE','ответ модели','Время запроса: '],
  ['thought','THOUGHT_ONLY','ответ модели','Время запроса: '],
  ['lost','ACP_INCOMPLETE','ответ модели','Код выхода agy: 2'],
  ['update-error','UNAVAILABLE','ответ модели','HTTP: 503',503],
  ['malformed','ACP_FRAME','ответ модели','Время запроса: '],
  ['secret','SENSITIVE_DATA','завершение ответа','Время запроса: '],
]) test('safe agy error: '+mode, async t=>{
  await assert.rejects(drive(t,mode),err=>{
    assert.ok(err instanceof LlmError)
    assert.doesNotMatch(err.message,/PRIVATE_SENTINEL|access_token|refresh_token|Bearer|Неполный|Не показывать|\/tmp\/|127\.0\.0\.1/i)
    assert.ok(err.message.includes('Причина: '+reason),err.message)
    assert.ok(err.message.includes('Этап: '+stage),err.message)
    assert.ok(err.message.includes(details),err.message)
    assert.equal(err.status,status)
    return true
  })
})
for(const [source,reason,status] of [
  ['PERMISSION_DENIED (code 403): Your prepaid balance is exhausted. Please top up to continue.','BILLING_DISABLED',403],
  ['Eligibility check failed: Your current account is not eligible for Antigravity. Verify your account to continue.','VALIDATION_REQUIRED'],
  ['[warning] This service has been disabled in this account for violation of Terms of Service.','TOS_VIOLATION'],
  [{error:{code:403,status:'PERMISSION_DENIED',message:'You do not have a valid license of this product. Please contact your administrator to request a license.'}},'LICENSE_REQUIRED',403],
  [{error:{code:403,status:'PERMISSION_DENIED',details:[{reason:'TOS_VIOLATION'}]}},'TOS_VIOLATION',403],
  [{error:{code:403,status:'PERMISSION_DENIED',details:[{reason:'VALIDATION_REQUIRED'}]}},'VALIDATION_REQUIRED',403],
  [{data:'{"error":{"code":404,"status":"MODEL_NOT_FOUND","message":"PRIVATE_SENTINEL"}}'},'MODEL_NOT_FOUND',404],
  ['HTTP/1.1 400 Bad Request','INVALID_ARGUMENT',400],
  ['\u001b[31mHTTP 429: too many requests\u001b[0m','RESOURCE_EXHAUSTED',429],
  ['no such host','DNS'],
  ['rpc error: code = DeadlineExceeded desc = context deadline exceeded','DEADLINE_EXCEEDED'],
  ['certificate signed by unknown authority','TLS'],
]) test('structured provider diagnostic: '+reason,()=>{
  const e=inspectError(source)
  assert.equal(e.reason,reason)
  assert.equal(e.http,status)
  assert.doesNotMatch(JSON.stringify(e),/PRIVATE_SENTINEL/)
})
test('untrusted diagnostic fields and control characters never reach the UI',()=>{
  const unknown='PRIVATE_SENTINEL\nBearer TOKEN'
  const d=failureDetail(new Issue('failed'),{stage:unknown,signal:unknown,exit:99999,ms:Infinity,
    observation:{source:unknown,reason:unknown,http:200,rpc:987654321}})
  assert.doesNotMatch(d.message,/PRIVATE_SENTINEL|Bearer|987654321|99999|200|Infinity/)
  assert.equal(d.http,undefined)
})
test('split stderr code is recognized, absence of evidence invents no HTTP status',()=>{
  const e=new ErrorLines('stderr')
  e.push('PRIVATE_SENTINEL HTTP/2 4')
  e.push('03 PERMISSION_DENIED\n')
  assert.equal(e.read().http,403)
  e.clear()
  e.push('buffer sizes 401 403 429\n')
  assert.equal(e.read(),undefined)
})
test('no automatic downgrade after context mismatch/state updates',()=>{
  const e=failureDetail(new Issue('auth'),{stage:'session'})
  assert.equal(e.code,'AUTH_REQUIRED')
  assert.ok(!e.message.includes('HTTP:'))
})


test('unmodified upstream ACP fixture: chat reaches the public DSH stream',async t=>{
  const events=await drive(t,'upstream:chat')
  assert.equal(events.find(e=>e.type==='text-delta').text,'ok')
  assert.equal(events.at(-1).reason.kind,'stop')
})
for (const [mode,reason] of [['banner','CONNECTION_REFUSED'],['empty-proxy','CONNECTION_REFUSED'],['empty-auth','AUTH_REQUIRED']]) {
  test('unmodified upstream ACP fixture: '+mode,async t=>{
    await assert.rejects(drive(t,'upstream:'+mode),e=>{
      assert.ok(e instanceof LlmError)
      assert.ok(e.message.includes('Причина: '+reason),e.message)
      assert.ok(e.message.includes('Источник: диагностика agy'))
      assert.doesNotMatch(e.message,/127\.0\.0\.1|proxyconnect|failed to construct|oauth:/i)
      return true
    })
  })
}

for (const mode of ['recover','late','post-tool','batch-blocks']) test('ru.5 recovers public answer without replay: '+mode,async t=>{
  const frames=await drive(t,mode)
  assert.equal(frames.filter(x=>x.type==='text-delta').map(x=>x.text).join('').trim(),'Ответ получен.')
  assert.equal(frames.filter(x=>x.type==='reasoning-delta').length,1)
  assert.equal(frames.filter(x=>x.type==='tool-call-delta').length,0)
  assert.equal(frames.at(-1).reason.kind,'stop')
  assert.equal(frames.find(x=>x.type==='usage').usage.totalTokens,['recover','post-tool'].includes(mode)?10:5)
})
for (const [mode,why,extra] of [
  ['thought','THOUGHT_ONLY','Продолжение: запрошено один раз'],
  ['unknown-block','THOUGHT_ONLY','Продолжение: не запрашивалось'],
  ['role-boundary','THOUGHT_ONLY','Продолжение: не запрашивалось'],
  ['whitespace','EMPTY_RESPONSE','Продолжение: не запрашивалось'],
  ['released','THOUGHT_ONLY','Продолжение: не запрашивалось'],
  ['thought-exit','THOUGHT_ONLY','Продолжение: не запрашивалось'],
  ['thought-diagnostic','RESOURCE_EXHAUSTED','HTTP: 429'],
  ['max_tokens','THOUGHT_ONLY','Продолжение: не запрашивалось'],
  ['stop_sequence','THOUGHT_ONLY','Продолжение: не запрашивалось'],
  ['cancelled','CANCELLED'],['canceled','CANCELLED'],['refusal','ACP_STOP'],
  ['recover-auth','AUTH_REQUIRED'],['recover-cancel','CANCELLED'],['recover-secret','SENSITIVE_DATA'],
  ['embedded-tools','THOUGHT_ONLY','События ACP: agent_thought_chunk, functionCall, tool_calls, end_turn'],
]) test('ru.5 fail closed; no third prompt, no credentials: '+mode,async t=>{
  await assert.rejects(drive(t,mode),e=>{
    assert.ok(e.message.includes('Причина: '+why),e.message)
    if (extra) assert.ok(e.message.includes(extra),e.message)
    assert.doesNotMatch(e.message,/PRIVATE_SENTINEL|access_token|refresh_token|Не показывать|Тестовый блок|командой date/)
    return true
  })
})
test('ru.5 the last content chunk survives a usage event, a final RPC and hostile key names',async t=>{
  await assert.rejects(drive(t,'shapes'),e=>{
    const lines=e.message.split('\n')
    for (const line of [
      'Причина: THOUGHT_ONLY',
      'События ACP: другие, tool_call, tool_call_update, agent_thought_chunk, end_turn, usage_update',
      'Поля события: jsonrpc, method, params',
      'Поля чанка: sessionUpdate, content, _meta, другие',
      'Поля содержимого: type, text, другие',
      'Поля обновления: sessionUpdate, used, size',
      'Поля JSON-RPC: jsonrpc, id, result',
      'Поля результата: stopReason, usage, другие',
      'Продолжение: запрошено один раз',
    ]) assert.ok(lines.includes(line),line)
    assert.ok(e.message.length<=1600)
    assert.doesNotMatch(e.message,/PRIVATE_SENTINEL|Не показывать|agent_message_chunk|test-session/)
    return true
  })
})

