// SPDX-License-Identifier: AGPL-3.0-only
// Replay ACP structures over a real child-process pipe. This program has no
// network code. Sanitized negative fixtures from dsh-agy-link v0.6.167
// (MIT; see ../vendor/agy-link-0.6.167/LICENSE) and agy 1.5.30.
import { createInterface } from 'node:readline'
import { appendFileSync, lstatSync } from 'node:fs'
import assert from 'node:assert/strict'
const mode=process.argv[2]
const args=process.argv.slice(3)
const exact='gemini-4-hydrogen-medium'
const model='gemini-4-hydrogen'
const sessionId='test-session'
const pipe=args[args.indexOf('--log-file')+1]
const noise='PRIVATE_SENTINEL'
const data = obj=>JSON.stringify({jsonrpc:'2.0',...obj})+'\r\n'
const write = obj=>process.stdout.write(data(obj))
const update=(text,kind='agent_message_chunk',sid=sessionId)=>({method:'session/update',params:{sessionId:sid,
  update:{sessionUpdate:kind,content:{type:'text',text}}}})
const finish=id=>({id,result:{stopReason:'end_turn',usage:{inputTokens:3,outputTokens:2}}})
const configs=(selected,level)=>[
  {id:'route',category:'model',type:'select',currentValue:selected,options:[{group:'gemini',options:[{value:model}]}]},
  {id:'reasoning_effort',category:'thought_level',type:'select',currentValue:level,options:[{value:'low'},{value:'medium'}]},
]
function note(message) {
  assert.ok(lstatSync(pipe).isFIFO())
  appendFileSync(pipe,message+'\n')
}
let expected=false, prompted=false
const settings=JSON.parse(args.find(x=>x.startsWith('--settings=')).slice('--settings='.length))
assert.ok(settings.permissions.deny.includes('command(*)'))
assert.ok(settings.toolPermission==='strict')
assert.ok(args.indexOf('--model='+exact)>0 && args.indexOf('--model='+exact)<args.indexOf('acp'))
if (mode==='nonzero') {
  process.stderr.write('PRIVATE_SENTINEL HTTP 403 PERMISSION_DENIED Authorization: Bearer PRIVATE_SENTINEL\n')
  process.exitCode=37
} else if (mode==='proot') {
  process.stderr.write('proot error: ptrace(TRACEME): Operation not permitted, path PRIVATE_SENTINEL\n')
  process.exitCode=1
} else if(mode==='signal') process.kill(process.pid,'SIGTERM')
else for await(const line of createInterface({input:process.stdin,crlfDelay:Infinity})){
  const {id,params,method}=JSON.parse(line)
  if(method==='initialize') {
    if (mode==='bracket-warning') process.stdout.write('[WARNING] launching agent\n')
    if (mode==='stale') note('HTTP 403 FORBIDDEN PRIVATE_SENTINEL')
    if (mode==='banner') process.stdout.write('\x1b[33mLaunching agent…\x1b[0m\n')
    write({id:mode==='string-id'?String(id):id,result:{protocolVersion:1,
      agentCapabilities:{promptCapabilities:{image:true,embeddedContext:true},mcpCapabilities:{http:true},
        _meta:{antigravity:{systemPrompt:{append:true}}}},
      agentInfo:{version:'1.5.30'}}})
  } else if(method==='session/new') {
    assert.equal(params.cwd,process.cwd())
    if(mode==='auth') { write({id,error:{code:-32000,message:'Authentication required'}}); continue }
    if(mode==='rpc') { write({id,error:{code:-32603,message:'service error',data:{error:{code:403,status:'PERMISSION_DENIED',
      details:[{reason:'VALIDATION_REQUIRED',metadata:{url:noise}}]}}}}); continue }
    if(mode==='modern') {write({id,result:{sessionId,configOptions:configs('other','low')}});continue}
    if(mode==='modern-atomic'){write({id,result:{sessionId,configOptions:[
      {id:'pick',category:'model',type:'select',currentValue:'other',options:[{value:exact}]}]}});continue}
    if(mode==='already')expected=true
    write({id,result:{sessionId,models:{currentModelId:expected?exact:'other',availableModels:[{modelId:exact}]}}})
  } else if(method==='session/set_model') {
    assert.equal(params.modelId,exact)
    if(mode==='unknown') {write({id,error:{code:-32602,message:'invalid model '+noise,data:{code:400,status:'MODEL_NOT_FOUND'}}});continue}
    if(mode==='compat') {write({id,error:{code:-32601,message:'Method not found'}});continue}
    if(mode==='unknown-rpc') {write({id,error:{code:-32003,message:noise}});continue}
    expected=true
    write({id,result:{}})
  } else if(method==='session/set_config_option') {
    if(mode==='modern-atomic') {
      assert.equal(params.configId,'pick')
      assert.equal(params.value,exact)
      expected=true
    } else if(params.value===model) {
      assert.equal(params.configId,mode==='modern'?'route':'model')
      write({id,result:mode==='modern'?{configOptions:configs(model,'low')}:{} })
      continue
    } else {
      assert.equal(params.configId,mode==='modern'?'reasoning_effort':'thought_level')
      assert.equal(params.value,'medium')
      expected=true
    }
    write({id,result:{}})
  } else if(method==='session/prompt') {
    assert.ok(expected)
    assert.equal(params.sessionId,sessionId)
    if (prompted) {
      // A nudge must use the original session, with no replay of history,
      // tools, images or the original request. Never accept a third prompt.
      assert.equal(prompted,true)
      prompted=2
      assert.deepEqual(params.prompt,[{type:'text',text:['post-tool','shapes','embedded-tools'].includes(mode)?
        'Continue and provide your response using only the results already available. Do not call or repeat tools.':
        'Continue and provide your response.'}])
      if (mode==='recover' || mode==='post-tool') {
        write(update('Ответ '))
        write(update('получен.'))
      } else if (mode==='recover-auth') {
        write({id,error:{code:401,message:'authentication required '+noise}})
        continue
      } else if (mode==='recover-cancel') {
        write({id,result:{stopReason:'cancelled'}})
        continue
      } else if (mode==='recover-secret') {
        write(update('refresh_to')); write(update('ken='+noise))
      } else if (mode==='shapes') {
        const a=update('Не показывать этот фрагмент.','agent_thought_chunk')
        a.params.update._meta={auth:noise}
        a.params.update[noise]=noise
        a.params.update.content[noise]=noise
        write(a)
        write({method:'session/update',params:{sessionId,update:{sessionUpdate:'usage_update',used:999,size:20000}}})
        write({id,result:{stopReason:'end_turn',usage:{inputTokens:3,outputTokens:2},[noise]:noise}})
        continue
      } else if (mode==='thought'||mode==='embedded-tools') write(update('Не показывать этот фрагмент.','agent_thought_chunk'))
      else assert.fail('unexpected prompt')
      write(finish(id))
      continue
    }
    prompted=true
    assert.ok(params.prompt[0].text.includes('date'))
    if (mode==='post-tool') {
      // Same shape/order as v0.6.167 acp-thinking-only-post-tool.test.ts.
      for (const [sessionUpdate,status] of [['tool_call','in_progress'],['tool_call_update','completed']])
        write({method:'session/update',params:{sessionId,update:{sessionUpdate,status,toolCallId:'tc-1',name:'read_file',
          ...(status==='completed'?{rawOutput:noise}:{rawInput:{path:noise}})}}})
      write(update('Тестовый блок.','agent_thought_chunk')); write(update('\n'))
    } else if (mode==='shapes') {
      write(update(noise,'agent_message_chunk','other'))
      write(update(noise,noise))
      write(update(noise,'tool_call'))
      write(update(noise,'tool_call_update'))
      write(update('Не показывать этот фрагмент.','agent_thought_chunk'))
    } else if (mode==='embedded-tools') {
      const u=update('Не показывать этот фрагмент.','agent_thought_chunk')
      u.params.update.functionCall={name:noise,args:{command:noise}}
      u.params.update.content.tool_calls=[{function:{name:noise}}]
      write(u)
    } else if (mode==='late') {
      write(update('Тестовый блок.','agent_thought_chunk'))
      write(finish(id))
      await new Promise(resolve=>setTimeout(resolve,55))
      write(update('Ответ '))
      await new Promise(resolve=>setTimeout(resolve,22))
      write(update('получен.'))
      continue
    } else if (mode==='batch-blocks') {
      write(update('Тестовый блок.','agent_thought_chunk'))
      const u=update('')
      u.params.update.content=[{type:'text',text:'Ответ '},{type:'text',text:'получен.'}]
      write(u)
    } else if (mode==='unknown-block') {
      write(update('Тестовый блок.','agent_thought_chunk'))
      const u=update(noise)
      u.params.update.content.type=noise
      write(u)
    } else if (mode==='role-boundary') {
      write(update('Тестовый блок.','agent_thought_chunk'))
      for (const additions of [{thought:true},{role:'tool'},{role:'user'}]) {
        const u=update(noise)
        Object.assign(u.params.update.content,additions)
        write(u)
      }
    } else if (mode==='whitespace') write(update('\n   \t'))
    else if (mode==='thought-diagnostic') {
      write(update('Тестовый блок.','agent_thought_chunk'))
      note('HTTP 429 RESOURCE_EXHAUSTED '+noise)
    } else if (mode==='released') {
      write(update('Тестовый блок.','agent_thought_chunk'))
      write({id,result:{stopReason:'end_turn',_agyScheduleRelease:true}})
      continue
    } else if (mode==='thought-exit') {
      write(update('Тестовый блок.','agent_thought_chunk'))
      write(finish(id));break
    } else if (['max_tokens','stop_sequence','cancelled','canceled','refusal'].includes(mode)) {
      write(update('Тестовый блок.','agent_thought_chunk'))
      write({id,result:{stopReason:mode}})
      continue
    } else if (mode.startsWith('recover')) {
      write(update('Тестовый блок.','agent_thought_chunk'))
      write({method:'session/update',params:{sessionId,update:{sessionUpdate:'usage_update',used:12,size:30000}}})
    } else if (mode==='empty-proxy') {
      // Upstream test/fixtures/mock-acp-hardening.mjs: two lines in the
      // diagnostic stream, then a completely "normal" successful empty turn.
      note('proxyconnect tcp: dial tcp 127.0.0.1:9: connectex: No connection could be made because the target machine actively refused it.')
      note('failed to construct executor: plan model not specified')
    } else if(mode==='empty-auth') note('oauth: authentication required before the model can be called')
    else if(mode==='limit') note('E1222 HTTP/2 429 RESOURCE_EXHAUSTED access_token=PRIVATE_SENTINEL')
    else if(mode==='billing') note('PERMISSION_DENIED (code 403): Your prepaid balance is exhausted. Please top up to continue.')
    else if(mode==='quiet'||mode==='stale') {}
    else if(mode==='banner-failed')write(update('\n⚠ failed to construct executor: plan model not specified; you must specify a valid model\n'))
    else if(mode==='thought')write(update('Не показывать этот фрагмент.','agent_thought_chunk'))
    else if(mode==='lost') {process.stdout.write(data(update('Неполный ответ')));process.exitCode=2;break}
    else if(mode==='update-error'){
      write({method:'session/update',params:{sessionId,update:{sessionUpdate:'error',error:{code:503,status:'UNAVAILABLE',message:noise}}}})
      continue
    } else if(mode==='malformed') {
      process.stdout.write(data(update('Неполный ответ'))+'{"broken":\n')
      continue
    } else if(mode==='no-lf'){
      process.stdout.write(data(update('Готово.'))+data(finish(id)).trimEnd())
      break
    } else if(mode==='close-race'){
      process.stdout.write(data(update('Готово.'))+data(finish(id)))
      break
    } else if(mode==='split'){
      const all=Buffer.from([update('Не тот сеанс','agent_message_chunk','other'),update('Фрагмент 1','agent_thought_chunk'),
        update('Текущая '),update('дата 📅.'),finish(id)].map(data).join(''))
      for(const byte of all) process.stdout.write(Buffer.of(byte))
      continue
    } else if(mode==='secret') {
      write(update('refresh_to'));write(update('ken='+noise))
    } else write(update('Готово.'))
    write(finish(id))
  }
}
process.stdin.destroy()
