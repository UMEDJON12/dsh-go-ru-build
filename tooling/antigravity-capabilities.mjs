// SPDX-License-Identifier: AGPL-3.0-only
// Optional compatibility check. Run with the explicit path to an official,
// checksum-verified agy executable. No user directory, credentials or prompts.
import {spawn} from 'node:child_process'
import {mkdtemp,rm} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {resolve,join} from 'node:path'
import {createInterface} from 'node:readline'
import {turnArgs} from '../app/assets/engine/auth/agy-acp.mjs'
import {baseEnv} from '../app/assets/engine/auth/agy-core.mjs'

if (process.argv.length!==3) throw new Error('Provide an explicit verified agy path')
const dir=await mkdtemp(join(tmpdir(),'dsh-ru3-compat-'))
let timer,child
try {
  child=spawn(resolve(process.argv[2]),turnArgs('dshapprovalcheck'),{
    env:{...baseEnv(dir), TMPDIR:dir},cwd:dir,stdio:['pipe','pipe','ignore']})
  const capabilities=await new Promise((accept,reject)=>{
    const bad=()=>reject(new Error('Official ACP initialize failed'))
    timer=setTimeout(bad,20000)
    child.on('error',bad)
    child.on('close',bad)
    child.stdin.on('error',bad)
    const reader=createInterface({input:child.stdout})
    reader.on('line',line=>{
      try {
        const msg=JSON.parse(line)
        if(msg.id!==1)return
        const {agentCapabilities:a,agentInfo:info}=msg.result
        const version=/^\d+\.\d+\.\d+$/.test(info?.version)?info.version:undefined
        const image=a.promptCapabilities?.image===true
        const embeddedContext=a.promptCapabilities?.embeddedContext===true
        const mcpHttp=a.mcpCapabilities?.http===true
        if(!image||!mcpHttp)return bad()
        accept({version,image,embeddedContext,mcpHttp,login:false,chatPrompt:false})
      } catch {bad()}
    })
    child.stdin.write(JSON.stringify({id:1,jsonrpc:'2.0',method:'initialize',
      params:{protocolVersion:1,clientCapabilities:{}}})+'\n')
  })
  console.log(JSON.stringify(capabilities))
} finally {
  clearTimeout(timer)
  if(child?.pid && child.exitCode==null && child.signalCode==null){
    const ended=new Promise(done=>child.once('close',done))
    child.kill('SIGKILL')
    await ended
  }
  await rm(dir,{recursive:true,force:true})
}
