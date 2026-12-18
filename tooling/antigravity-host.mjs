// SPDX-License-Identifier: AGPL-3.0-only
// Use actual pinned DSH + Cordis services with only temporary folders, no external service and no real credentials.
import {createRequire} from 'node:module'
import {pathToFileURL} from 'node:url'
import {join,resolve} from 'node:path'
import {tmpdir} from 'node:os'
import * as fs from 'node:fs/promises'
import assert from 'node:assert/strict'
if (process.argv.length!==3 || 'DSH_APP_SIWC_SOCKET_SECRET' in process.env) {
  throw new Error('Supply the extracted opt/dsh as the only argument in a clean local environment.')
}
const prefix=resolve(process.argv[2])
const require=createRequire(join(prefix,'package.json'))
const load=async name=>import(pathToFileURL(require.resolve('@deepseek-ai/'+name)))
const {Context}=await load('cordis')
const acp=await load('dsh-acp')
const ctx=new Context()
const root=await fs.mkdtemp(join(tmpdir(),'dsh-ru-plugin-'))
const cli=join(root,'root')
const ag=new URL('../app/assets/engine/auth/',import.meta.url)
const {enable}=await import(new URL('agy-core.mjs',ag))
const {PROVIDER}=await import(new URL('agy-adapter.mjs',ag))
try {
  await fs.mkdir(cli,{recursive:true})
  process.env.DSH_GO_DIRECT_ROOTFS=root
  process.argv[1]=join(prefix,'node_modules/@deepseek-ai/dsh/lib/bin.js')
  for (const name of ['dsh-session-data-persisted','dsh-session-projection','dsh-agent','dsh-llm']) {
    await ctx.plugin((await load(name)).default)
  }
  ctx.provide('sessionPersistence',{list:async()=>[]})
  ctx.provide('credentials',Object.freeze({}))
  ctx.provide('authorization',Object.freeze({}))
  const owner=ctx.plugin((await import(new URL('index.mjs',ag))).default)
  await owner
  const link=ctx.plugin((await import(new URL('agy-profile.mjs',ag))).default)
  await link
  const llm=ctx.get('llm')
  for(let tries=0;tries<50 && !llm.listProviders().length;tries++)await new Promise(r=>setTimeout(r,20))
  assert.deepEqual(llm.listProviders(),[{id:PROVIDER,name:'Google Antigravity'}])
  assert.deepEqual(await llm.listModels(PROVIDER),[])
  await enable(cli,1,true)
  // A bare gate marker without a valid binary must never fabricate a default model.
  await assert.rejects(()=>llm.listModels(PROVIDER),e=>e.code==='AUTH_REQUIRED')
  await enable(cli,1,false)
  assert.deepEqual(await llm.listModels(PROVIDER),[])
  // The shipped native DSH ACP bridge and the Google ACP provider are separate layers.
  // Use the real bridge's in-memory transport so no sockets or models are contacted.
  const input=new TransformStream(), output=new TransformStream()
  await ctx.plugin(owner=>acp.apply(owner,{
    provider:'deepseek-official',model:'deepseek-v4-flash',
    stream:{readable:input.readable,writable:output.writable},
  }))
  const writer=input.writable.getWriter(),reader=output.readable.getReader()
  async function rpc(id,method,params) {
    let timer
    try {
      return await Promise.race([
        (async()=>{
          await writer.write({jsonrpc:'2.0',id,method,params})
          const {value,done}=await reader.read()
          assert.equal(done,false)
          assert.equal(value.id,id)
          assert.equal(value.jsonrpc,'2.0')
          assert.equal(value.error,undefined)
          return value.result
        })(),
        new Promise((_,reject)=>{timer=setTimeout(()=>reject(new Error('ACP RPC timeout: '+method)),5000)}),
      ])
    } finally {clearTimeout(timer)}
  }
  try {
    const hello=await rpc(1,'initialize',{protocolVersion:1,clientCapabilities:{}})
    assert.equal(hello.protocolVersion,1)
    assert.equal(hello.agentInfo.name,'deepseek-harness-acp')
    assert.deepEqual(await rpc(2,'session/list',{}),{sessions:[]})
    assert.deepEqual(llm.listProviders(),[{id:PROVIDER,name:'Google Antigravity'}])
    await link.dispose()
    await owner.dispose()
    assert.deepEqual(llm.listProviders(),[])
    assert.deepEqual(await rpc(3,'session/list',{}),{sessions:[]})
  } finally {
    await Promise.allSettled([writer.abort(),reader.cancel()])
  }
  console.log('Real Cordis, LlmRuntime, AppAuth, profile registration and native DSH ACP coexistence/teardown: PASS (in-memory protocol, no real user or model).')
} finally {await ctx.fiber.dispose();await fs.rm(root,{recursive:true,force:true})}
