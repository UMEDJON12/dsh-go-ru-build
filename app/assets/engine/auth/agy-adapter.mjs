// SPDX-License-Identifier: AGPL-3.0-only
// dsh-agy-link for DSH Go RU: mobile single-account LlmAdapter.
// DSH owns storage, tools, approvals, cards and messages; agy owns OAuth, model discovery and ACP.
import { join } from 'node:path'
import { baseEnv, cliRoutes, failureType, invoke, Issue, live, activeSession, isAgy } from './agy-core.mjs'
import { foldEfforts, isUnauthenticatedModelsFallback, parseModelsOutput } from './dsh-agy-link.mjs'
import { guard } from './agy-mcp.mjs'
import { failureDetail, inspectError } from './agy-diagnostic.mjs'
import { AcpTurn, binding } from './agy-acp.mjs'

// Keep the old provider route for saved chats. 'default' is now a resolve-only alias
// for the first actual model and can no longer appear in a picker.
export const PROVIDER = 'google-antigravity-ru'
const levels = { low:'Низкий', medium:'Средний', high:'Высокий', xhigh:'Очень высокий', max:'Максимальный' }
export function discover(out) {
  if (isUnauthenticatedModelsFallback(out.stdout,out.stderr)) throw new Issue('auth')
  if (out.code !== 0) throw new Issue(failureType(out.stderr + out.stdout))
  const rows = parseModelsOutput(out.stdout.replace(/\x1b\[[0-9;]*m/g,'')).filter(({slug,label}) =>
    /^[a-zA-Z0-9][a-zA-Z0-9_.:/+-]{1,127}$/.test(slug) &&
    !/^(?:models?|available|slug|id|name|default|fetching|error|loading|warning|success)$/i.test(slug) &&
    label.length <= 180 && !/[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]/.test(label))
  if (!rows.length || rows.length > 300) throw new Issue('catalog')
  const models = foldEfforts(rows).map(row => {
    const { id,name,efforts } = row
    guard(id); guard(name)
    const reasoning = efforts?.length ? {
      efforts:efforts.map(id => ({id,name:levels[id] ?? id})),
      defaultEffort:efforts.includes('medium') ? 'medium' : efforts[0],
    } : null
    return { provider:PROVIDER,id,name,inputModalities:['text','image'],
      ...(reasoning ? {reasoning,description:'Уровень размышления: ' + reasoning.efforts.map(e=>e.name.toLowerCase()).join(', ')} : {}) }
  })
  return models
}

export function createProjection(read,signal) {
  const images = new Map()
  let total = 0
  const content = async (message, history = false) => {
    const blocks = []
    for (const block of message.content ?? []) {
      if (block.type === 'text') blocks.push({type:'text',text:guard(block.text)})
      else if (block.type === 'image' && ['user','tool'].includes(message.role)) {
        const ref = block.attachment
        if (!ref?.attachmentId) throw new Issue('images')
        if (block.offloaded === true) {
          blocks.push({type:'text',text:'[Изображение выгружено из контекста DSH: ' + guard(String(ref.name || ref.attachmentId)) + ']'})
          continue
        }
        if (!images.has(ref.attachmentId)) {
          signal.throwIfAborted()
          let normalized
          try { normalized = await read(ref) } catch { throw new Issue('images') }
          if (!normalized?.data?.byteLength || !/^image\/(?:png|jpeg|webp|gif)$/.test(normalized.mediaType)) throw new Issue('images')
          const data = Buffer.from(normalized.data).toString('base64')
          images.set(ref.attachmentId,{type:'image',data,mimeType:normalized.mediaType})
        }
        const entry = images.get(ref.attachmentId)
        total += entry.data.length
        if (total > 32 * 1024 * 1024) throw new Issue('length')
        blocks.push(entry)
      } else if (history && block.type === 'tool-call' && message.role === 'assistant') {
        blocks.push({type:'tool-call',id:block.id,name:block.name,arguments:guard(block.arguments)})
      } else if (!['reasoning','tool-addition','tool-removal'].includes(block.type)) throw new Issue('format')
    }
    return blocks
  }
  return {
    async prompt(messages) {
      const parts = [], transcript = []
      for (const message of messages ?? []) {
        if (!['user','assistant','system','developer','tool'].includes(message.role)) continue
        const body = []
        for (const b of await content(message,true)) {
          if (b.type !== 'image') body.push(b)
          else {
            parts.push(b)
            body.push({type:'image',number:parts.length})
          }
        }
        if (!body.length) continue
        transcript.push({role:message.role,content:body,...(message.role==='tool' ?
          {toolCallId:message.toolCallId,isError:message.isError === true} : {})})
      }
      if (!transcript.some(x=>x.role==='user' || x.role==='tool')) throw new Issue('text')
      const text = guard('DSH conversation (chronological JSON). Attached images are numbered in order.\n' + JSON.stringify(transcript))
      if (Buffer.byteLength(text) > 4 * 1024 * 1024) throw new Issue('length')
      parts.push({type:'text',text})
      return parts
    },
    async result(message) {
      const result = {isError:message.isError === true,content:await content(message)}
      if (!result.content.length) result.content.push({type:'text',text:'[Без вывода]'})
      return result
    },
  }
}

export function registerAgyProvider({ llm, LlmAdapter, LlmError, resolveRetryPolicy, getAttachments,
  run=invoke, launch, direct=process.env.DSH_GO_DIRECT_ROOTFS || '', root=direct ? join(direct,'root') : live,
  binary=isAgy, routes=cliRoutes(live) }) {
  const retry = resolveRetryPolicy({mode:'normal',maxRetries:0},PROVIDER)
  const life = new AbortController()
  const waiting = new Map()
  const active = new Set()
  let cached = null
  const error = (e,signal,stage='catalog') => {
    const safe=signal?.aborted ? failureDetail(new Issue('cancelled'),{stage}) :
      (e instanceof Issue ? e.details : null) ?? failureDetail(e,{stage})
    return new LlmError(safe.message,safe.code,safe.http ? {status:safe.http} : undefined)
  }
  const findModels = async (signal,refresh) => {
    signal?.throwIfAborted()
    const session = await activeSession(root)
    if (!session || life.signal.aborted) { cached = null; return [] }
    if (!refresh && cached?.key === session.key && Date.now() < cached.until) return cached.models
    const cli = routes[session.route]
    if (!await binary(direct+cli,direct)) throw new Issue('auth')
    const out = await run(cli,['models'],{signal,ms:25000,env:baseEnv(live),cwd:root})
    let models
    try { models=discover(out) }
    catch (e) {
      const issue=e instanceof Issue ? e : new Issue('catalog')
      const observation=inspectError([out.stderr,out.stdout],'models')
      if (issue.id==='auth') observation.reason='AUTH_REQUIRED'
      issue.details=failureDetail(issue,{stage:'catalog',observation,exit:out.code})
      throw issue
    }
    if (session.key !== (await activeSession(root))?.key) throw new Issue('auth')
    cached = {key:session.key,models,until:Date.now()+60000}
    return models
  }
  const lookup = async (provider,id,signal) => {
    if (provider !== PROVIDER) throw new Issue('model')
    const list = await findModels(signal,false)
    if (!list.length) throw new Issue('auth')
    const model = id === 'default' ? list[0] : list.find(row=>row.id===id)
    if (!model) throw new Issue('model')
    return model
  }
  class DshAgyLink extends LlmAdapter {
    providerInfo() { return {id:PROVIDER,name:'Google Antigravity'} }
    providerRetryPolicy() { return retry }
    async listModels(provider,signal) {
      if (provider !== PROVIDER) return []
      try { return await findModels(signal ?? life.signal,true) }
      catch (e) { cached = null; throw error(e,signal) }
    }
    async resolveModel(provider,id,signal) {
      try {
        const model = await lookup(provider,id,signal)
        return model.id === id ? model : {...model,id}
      } catch (e) { throw error(e,signal) }
    }
    async prepareCall(provider,id,signal) {
      return {model:await this.resolveModel(provider,id,signal),stream:opts=>this.stream({...opts,model:id})}
    }
    async *stream(options) {
      const signal = AbortSignal.any([life.signal,...(options.signal ? [options.signal] : [])])
      let turn, held = false, stage='session'
      const abort = () => turn?.fail(new Issue('cancelled'))
      try {
        const session = await activeSession(root)
        if (!session) throw new Issue('auth')
        const which = session.route
        const verify = async () => !life.signal.aborted && (await activeSession(root))?.key === session.key
        stage='catalog'
        const model = await lookup(PROVIDER,options.model,signal)
        if (!await binary(direct+routes[which],direct) || !await verify()) throw new Issue('auth')
        stage='projection'
        const project = createProjection(ref => getAttachments()?.readImageRequest(ref,
          this.imageRequestTarget(PROVIDER,model.id,ref),signal),signal)
        const latest = options.messages?.findLast(m=>['user','tool','assistant'].includes(m.role))
        turn = latest?.role === 'tool' ? waiting.get(latest.toolCallId) : null
        if (turn) {
          waiting.delete(latest.toolCallId)
          // Never replay a pending tool result to a new authentication session,
          // even if both sessions are behind the same local executable.
          if (!await turn.verify()) throw new Issue('auth')
          if (turn.closed || turn.binding !== binding(options) || turn.model.id !== model.id) {
            turn.close(); turn = null
          }
        }
        signal.throwIfAborted()
        if (!turn) {
          if (active.size >= 8) throw new Issue('mcp')
          turn = new AcpTurn({root,direct,options,model,verify,cli:routes[which],launch,
            closeHook:t => {active.delete(t); if (t.pending) waiting.delete(t.pending.block.id)}})
          active.add(turn)
          signal.addEventListener('abort',abort,{once:true})
          const prompt = await project.prompt(options.messages)
          signal.throwIfAborted()
          void turn.start(options,prompt)
        } else {
          signal.addEventListener('abort',abort,{once:true})
          const result = await project.result(latest)
          signal.throwIfAborted()
          if (!await verify()) throw new Issue('auth')
          turn.resume(result)
        }
        const item = await turn.queue.take()
        signal.throwIfAborted()
        if (item.type === 'failure') throw item.error
        if (!await verify()) throw new Issue('auth')
        let index = 0
        for (const block of item.parts) {
          if (!block.text) continue
          yield {type:'block-start',index,blockType:block.type}
          yield {type:block.type + '-delta',index,text:block.text}
          yield {type:'block-end',index,block}
          index++
        }
        if (item.type === 'tool') {
          const {block} = item
          if (!turn.pending || turn.closed || signal.aborted) throw new Issue('mcp')
          yield {type:'block-start',index,blockType:'tool-call'}
          yield {type:'tool-call-delta',index,id:block.id,name:block.name,argumentsDelta:block.arguments}
          yield {type:'block-end',index,block}
          signal.throwIfAborted()
          waiting.set(block.id,turn)
          held = true
          signal.removeEventListener('abort',abort)
          yield {type:'finish',reason:{kind:'tool-calls'}}
        } else {
          if (!index || !item.parts.some(x=>x.type==='text' && x.text.trim())) throw new Issue('format')
          if (item.usage) yield {type:'usage',usage:item.usage}
          yield {type:'finish',reason:{kind:item.stop==='max_tokens' ? 'max-tokens':'stop'}}
        }
      } catch (e) { throw error(e,signal,turn?.stage ?? stage) }
      finally {
        signal.removeEventListener('abort',abort)
        if (!held) turn?.close()
      }
    }
  }
  const remove = llm.registerAdapter([PROVIDER],new DshAgyLink())
  return () => {
    if (life.signal.aborted) return
    life.abort()
    for (const turn of active) turn.close()
    waiting.clear()
    cached = null
    remove()
  }
}
