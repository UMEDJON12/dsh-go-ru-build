// SPDX-License-Identifier: AGPL-3.0-only
// Sanity test of the real, checksum-verified agy executable, not a fake
// endpoint. Use a newly created empty HOME/TMPDIR. Never use stored logins.
// Even if a host unexpectedly supplies auth, do not send a model prompt.
import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import { mkdtemp, rm } from 'node:fs/promises'
import { join, resolve } from 'node:path'
import { tmpdir } from 'node:os'
import { AcpTurn } from '../app/assets/engine/auth/agy-acp.mjs'
import { baseEnv } from '../app/assets/engine/auth/agy-core.mjs'

if (process.argv.length!==3) throw Error('Provide an explicit path to the verified official agy executable.')
const cli=resolve(process.argv[2])
for (const tools of [[],[{name:'read',description:'Synthetic test. No file access.',parameters:{type:'object',properties:{path:{type:'string'}}}}]]) {
  const root=await mkdtemp(join(tmpdir(),'ru4-empty-profile-'))
  let child,version,pipe,closed
  const options={tools,model:'gemini-4-hydrogen',messages:[],reasoningEffort:'medium'}
  const turn=new AcpTurn({root,cli,direct:'',options,
    model:{id:options.model,reasoning:{efforts:[{id:'medium'}]}},
    verify:async()=>false, // Independent gate before session/prompt.
    launch:(path,args,opts)=>{
      pipe=args.at(-1)!=='/dev/null'
      child=spawn(path,args,{...opts,env:{...baseEnv(root),TMPDIR:root}})
      closed=new Promise(resolve=>child.once('close',resolve))
      return child
    }})
  const invoke=turn.request.bind(turn)
  const methods=[]
  turn.request=async(method,...rest)=>{
    if (!['initialize','session/new'].includes(method)) throw Error('Unexpected ACP operation')
    methods.push(method)
    const data=await invoke(method,...rest)
    if (method==='initialize') {
      const v=data.agentInfo?.version
      if (typeof v==='string' && /^\d+\.\d+\.\d+$/.test(v)) version=v
    }
    return data
  }
  try {
    await turn.start(options,[])
    const item=await turn.queue.take()
    assert.deepEqual(methods,['initialize','session/new'])
    assert.equal(item.type,'failure')
    assert.equal(item.error.details?.code,'AUTH_REQUIRED')
    assert.ok(item.error.details?.message.includes('Код JSON-RPC: -32000'))
    assert.ok(item.error.details?.message.includes('Этап: создание сеанса'))
    assert.ok(!item.error.details.message.includes(root))
    console.log(JSON.stringify({version,methods,tools:tools.length,pipe,anonymousRpc:-32000,noPrompt:true}))
  } finally {
    turn.close()
    await closed
    await rm(root,{recursive:true,force:true})
  }
}
