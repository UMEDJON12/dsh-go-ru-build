// SPDX-License-Identifier: AGPL-3.0-only
// Local scripted ACP process for integration tests only. No user credentials,
// no file reading and no Google traffic. Calls only the test MCP on loopback.
import {createInterface} from 'node:readline'
import assert from 'node:assert/strict'
const argv = process.argv.slice(2)
const mode = process.env.DSH_TEST_CASE || 'text'
const sessionId = 'fake-1'
const ids = ['low','medium','high','xhigh'].map(e => 'gemini-4-hydrogen-' + e)
const chosen = process.env.DSH_TEST_MODEL || ids[1]
let bridge, callId=0, selected, seenPrompt
const write = o => process.stdout.write(JSON.stringify({jsonrpc:'2.0',...o}) + '\n')
const update = (type,text) => write({method:'session/update',params:{sessionId,update:{
  sessionUpdate:type,content:{type:'text',text},
}}})
async function post(method, params = {}, expectError = false) {
  assert.equal(new URL(bridge.url).hostname, '127.0.0.1')
  const id = ++callId
  const response = await fetch(bridge.url, {
    method:'POST',headers:{'Content-Type':'application/json','Accept':'application/json, text/event-stream',
      ...Object.fromEntries(bridge.headers.map(x=>[x.name,x.value]))},
    body:JSON.stringify({id,jsonrpc:'2.0',method,params}),
  })
  assert.equal(response.status,200)
  const msg = await response.json()
  assert.equal(msg.id,id)
  if (expectError) assert.ok(msg.error)
  else assert.equal(msg.error,undefined)
  return msg.result
}
async function handle(msg) {
  const {id,method,params} = msg
  if (!method) {
    if (id === 'reject-native') assert.equal(msg.result.outcome.optionId,'deny')
    if (id === 'unknown-fs') assert.equal(msg.error.code,-32601)
    if (id === 'allow-dsh') assert.equal(msg.result.outcome.optionId,'once')
    return
  }
  const respond = result => write({id,result})
  if (method === 'initialize') {
    assert.ok(argv.includes('acp'))
    assert.ok(argv.includes('--disable-telemetry'))
    assert.ok(!argv.includes('--dangerously-skip-permissions'))
    const settings = JSON.parse(argv.find(a=>a.startsWith('--settings=')).split('=').slice(1).join('='))
    assert.equal(settings.toolPermission,'strict')
    for (const denied of ['command(*)','read_file(*)','write_file(*)','read_url(*)']) {
      assert.ok(settings.permissions.deny.includes(denied))
    }
    assert.equal(params.protocolVersion,1)
    return respond({protocolVersion:1,agentCapabilities:{
      mcpCapabilities:{http:mode!=='old'},promptCapabilities:{image:mode!=='noimage'},
      _meta:{antigravity:{systemPrompt:{append:true}}},
    }})
  }
  if (method === 'session/new') {
    assert.ok(params._meta.antigravity.systemPrompt.append.includes('ONLY the DSH tools'))
    bridge = params.mcpServers[0]
    if (bridge) {
      assert.equal(bridge.type,'http')
      const init = await post('initialize',{protocolVersion:'2025-06-18'})
      assert.equal(init.serverInfo.name,'dsh-agy-link')
    }
    return respond({sessionId,models:{availableModels:mode==='config' ? [] : ids.map(modelId=>({modelId}))}})
  }
  assert.equal(params.sessionId,sessionId)
  if (method === 'session/set_model') {
    assert.equal(params.modelId,chosen)
    selected=params.modelId
    return respond({})
  }
  if (method === 'session/set_config_option') {
    if (params.configId==='model') selected=params.value
    if (params.configId==='thought_level') selected+='-'+params.value
    return respond({})
  }
  assert.equal(method,'session/prompt')
  assert.equal(selected,chosen)
  if (mode==='before-tool' || mode==='after-tool') {
    const before=mode==='before-tool'
    assert.ok(!seenPrompt || seenPrompt===1)
    seenPrompt=(seenPrompt ?? 0)+1
    if (seenPrompt===1) {
      assert.equal(params.prompt[0].type,'image')
      assert.ok(params.prompt.at(-1).text.includes('Синтетический вопрос'))
    } else {
      assert.equal(params.prompt.length,1)
      assert.match(params.prompt[0].text,/^Continue and provide your response/)
      assert.ok(!params.prompt[0].text.includes('Синтетический вопрос'))
    }
    if (seenPrompt===1 && before) {
      update('agent_thought_chunk','Первый шаг.')
      return respond({stopReason:'end_turn'})
    }
    const result=await post('tools/call',{name:'read',arguments:{path:'report.txt'}})
    if (seenPrompt===2 && !before) {
      assert.equal(result.isError,true,'must reject a replay during answer-only recovery')
    } else {
      assert.equal(result.isError,false)
      assert.equal(result.content[0].text,'DSH_FIXTURE_RESULT')
    }
    if (seenPrompt===1) {
      update('agent_thought_chunk','Последний шаг.')
      update('agent_message_chunk','\n')
    } else update('agent_message_chunk','Файл проверен.')
    return respond({stopReason:'end_turn'})
  }
  assert.equal(seenPrompt,undefined)
  seenPrompt=true
  const text = params.prompt.at(-1).text
  assert.ok(text.includes('Синтетический вопрос'))
  assert.ok(!text.includes('PRIVATE_REASONING'))
  if (mode === 'timeout') return
  if (mode === 'secret') {
    update('agent_message_chunk','access_to')
    update('agent_message_chunk','ken=PRIVATE_SENTINEL')
  } else if (mode === 'privateError') {
    return write({id,error:{code:401,message:'not signed in, access_token=PRIVATE_SENTINEL'}})
  } else if (mode==='script') {
    // Completely synthetic, constrained to a fixture. No runtime shell tool
    // exists inside this child process; all decisions go through DSH.
    const result=await post('tools/call',{name:'write',arguments:{path:'greet.sh',text:'echo DSH_RU_CHECK'}})
    assert.equal(result.content[0].text,'fixture saved')
    const ran=await post('tools/call',{name:'bash',arguments:{path:'greet.sh'}})
    assert.equal(ran.content[0].text,'DSH_RU_CHECK')
    const phone=await post('tools/call',{name:'phone_action',arguments:{action:'screen_title'}})
    assert.equal(phone.isError,true)
    assert.match(phone.content[0].text,/rejected/i)
    update('agent_message_chunk','Сценарий запущен. Доступ к телефону не разрешён.')
  } else if (['tools','deny','batch','replay'].includes(mode)) {
    assert.equal(params.prompt[0]?.type,'image')
    assert.equal(params.prompt[0]?.mimeType,'image/png')
    assert.ok(params.prompt[0].data.startsWith('iVBORw0KGgo'))
    assert.ok(text.includes('report.txt'))
    const list = await post('tools/list')
    const allowed=list.tools.map(x=>x.name)
    assert.ok(allowed.includes('read'))
    assert.ok(allowed.includes('bash'))
    assert.ok(allowed.includes('phone_action'))
    assert.ok(!allowed.includes('agy_tool'))
    const options = [{kind:'reject_once',optionId:'deny'},{kind:'allow_once',optionId:'once'}]
    write({id:'reject-native',method:'session/request_permission',params:{sessionId,
      toolCall:{name:'run_command'},options}})
    write({id:'unknown-fs',method:'fs/read_text_file',params:{sessionId,path:'private'}})
    write({id:'allow-dsh',method:'session/request_permission',params:{sessionId,
      toolCall:{name:'mcp_'+bridge.name+'_read'},options}})
    await post('tools/call',{name:'not_offered',arguments:{}},true)
    if (mode==='replay' && text.includes('DSH_FIXTURE_RESULT')) {
      update('agent_message_chunk','Результат предыдущего шага принят.')
    } else {
      update('agent_thought_chunk','Проверяю вложение.')
      const result=await post('tools/call',{name:'read',arguments:{path:'report.txt'}})
      assert.equal(result.isError,mode==='deny')
      if (mode==='deny') {
        assert.match(result.content[0].text,/Отказ|rejected/i)
        update('agent_message_chunk','Действие отменено.')
      } else {
        assert.equal(result.content[0].text,'DSH_FIXTURE_RESULT')
        if (mode==='batch') {
          const again=await post('tools/call',{name:'phone_action',arguments:{action:'screen_title'}})
          assert.equal(again.content[0].text,'DSH_FIXTURE_TITLE')
        }
        update('agent_message_chunk','Файл прочитан: ')
        update('agent_message_chunk','DSH_FIXTURE_RESULT')
      }
    }
  } else {
    update('agent_message_chunk','Проверка ')
    update('agent_message_chunk','выполнена.')
  }
  respond({stopReason:'end_turn',usage:{inputTokens:2,outputTokens:3,totalTokens:5}})
}
const reader = createInterface({input:process.stdin})
for await (const line of reader) {
  const msg = JSON.parse(line)
  void handle(msg).catch(e=>{
    const location=e.stack?.split('\n').find(x=>x.includes('cli.mjs:'))?.match(/cli\.mjs:(\d+):/)?.[1] || 'unknown'
    if (process.env.DSH_TEST_DIAGNOSTIC === '1') process.stderr.write('test assertion at line '+location+'\n')
    write({id:msg.id,error:{code:-32000,message:'Local fixture failed, client_secret=PRIVATE_SENTINEL'}})
    process.exitCode=1
  })
}
