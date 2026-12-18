// SPDX-License-Identifier: AGPL-3.0-only
import assert from 'node:assert/strict'
import * as fs from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {test} from 'node:test'
import {androidAgyRoot,cliRoutes,enable,exposeAndroidAgy,gatePath,linkActiveAgy}
  from '../app/assets/engine/auth/agy-core.mjs'

async function fixture(t,route=0) {
  const prefix=await fs.mkdtemp(join(tmpdir(),'agy-alias-'))
  t.after(()=>fs.rm(prefix,{recursive:true,force:true}))
  const root=prefix+'/root', dest=prefix+'/usr/local/bin/agy', source=cliRoutes(root)[route]
  await fs.mkdir(prefix+'/usr/local/bin',{recursive:true})
  await fs.mkdir(source.slice(0,source.lastIndexOf('/')),{recursive:true})
  const header=Buffer.alloc(20)
  header.writeUInt32BE(0x7f454c46);header[4]=2;header[5]=1;header.writeUInt16LE(183,18)
  const f=await fs.open(source,'wx',0o700)
  try { await f.write(header); await f.truncate(1024*1024) } finally { await f.close() }
  return {prefix,root,dest,source,route}
}

test('alias only runs from the installed Android private runtime with matching architecture and module',async()=>{
  const base='/data/user/0/com.umedjon.dshgo.ru/files/runtime/rootfs'
  const guest='/opt/dsh-app/auth/agy-core.mjs'
  const opts={platform:'linux',arch:'arm64',env:{DSH_GO_RUNTIME_ROOT:base},modulePath:guest}
  assert.equal(androidAgyRoot(opts),'')
  assert.equal(androidAgyRoot({...opts,modulePath:base+guest,env:{...opts.env,DSH_GO_DIRECT_ROOTFS:base}}),base)
  for (const overrides of [{arch:'x64'},{platform:'darwin'},{modulePath:'/tmp'+guest},
    {env:{DSH_GO_RUNTIME_ROOT:'/workspace/rootfs'}},{env:{DSH_GO_RUNTIME_ROOT:base,DSH_GO_DIRECT_ROOTFS:'/tmp/other'}},
    {env:{}},{env:{DSH_GO_RUNTIME_ROOT:base+'/../../rootfs'}}]) assert.equal(androidAgyRoot({...opts,...overrides}),null)
  assert.equal(await exposeAndroidAgy(),false)
})

for (const route of [0,1]) test('active local route '+route+' yields one relative alias without touching gate/source',async t=>{
  const x=await fixture(t,route)
  assert.equal(await linkActiveAgy(x.prefix),false)
  await enable(x.root,route,true,true)
  assert.equal(await linkActiveAgy(x.prefix),false)
  await enable(x.root,route,true)
  const before=await fs.readFile(gatePath(x.root))
  const inode=(await fs.stat(x.source)).ino
  assert.deepEqual((await Promise.all([linkActiveAgy(x.prefix),linkActiveAgy(x.prefix)])).sort(),[false,true])
  assert.equal(await fs.readlink(x.dest),'../../../'+x.source.slice(x.prefix.length+1))
  assert.equal(await fs.realpath(x.dest),x.source)
  assert.equal((await fs.stat(x.dest)).ino,inode)
  assert.deepEqual(await fs.readFile(gatePath(x.root)),before)
})

test('existing files, dangling aliases, linked parents and non-ARM64 sources are never replaced',async t=>{
  const {prefix,root,dest,source}=await fixture(t)
  await enable(root,0,true)
  await fs.writeFile(dest,'stock')
  assert.equal(await linkActiveAgy(prefix),false)
  assert.equal(await fs.readFile(dest,'utf8'),'stock')
  await fs.unlink(dest)
  await fs.symlink('missing',dest)
  assert.equal(await linkActiveAgy(prefix),false)
  assert.equal(await fs.readlink(dest),'missing')
  await fs.unlink(dest)
  await fs.rename(prefix+'/usr/local/bin',prefix+'/outside')
  await fs.symlink('../../outside',prefix+'/usr/local/bin')
  assert.equal(await linkActiveAgy(prefix),false)
  assert.deepEqual(await fs.readdir(prefix+'/outside'),[])
  await fs.unlink(prefix+'/usr/local/bin')
  await fs.rename(prefix+'/outside',prefix+'/usr/local/bin')
  await fs.writeFile(source,'fake')
  assert.equal(await linkActiveAgy(prefix),false)
  await assert.rejects(fs.lstat(dest),{code:'ENOENT'})
})
