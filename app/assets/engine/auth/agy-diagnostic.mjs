// SPDX-License-Identifier: AGPL-3.0-only
// Translate untrusted agy output into a small, CLOSED vocabulary. No raw
// fragments, request ids, paths, prompts, auth links or headers cross this
// boundary. Regenerate the equally strict Dart reader with tooling/agy-words.mjs.
import { constants, fstatSync, openSync, readSync, closeSync } from 'node:fs'
import { execFile } from 'node:child_process'
import { join } from 'node:path'
import { promisify } from 'node:util'
import { Issue, baseEnv } from './agy-core.mjs'

export const stages = {
  session:'проверка подключения', catalog:'список моделей', projection:'подготовка сообщения',
  workspace:'рабочая папка', tools:'подключение инструментов DSH', start:'запуск agy',
  initialize:'инициализация ACP', create:'создание сеанса', model:'выбор модели',
  effort:'выбор уровня размышления', prompt:'ответ модели', tool:'ожидание результата инструмента',
  finish:'завершение ответа',
}
export const sources = {
  client:'DSH Go RU', rpc:'ответ agy', update:'сообщение agy',
  stderr:'поток ошибок agy', cli:'диагностика agy', process:'процесс agy', models:'список моделей agy',
}
export const reasons = {
  AUTH_REQUIRED:'Откройте «Модели» и войдите в Google Antigravity.',
  VALIDATION_REQUIRED:'Google просит подтвердить аккаунт. Пройдите проверку в браузере.',
  TOS_VIOLATION:'Google ограничил доступ к сервису для этого аккаунта.',
  BILLING_DISABLED:'Google сообщает об ограничении оплаты или исчерпании средств.',
  LICENSE_REQUIRED:'Нет доступа по лицензии Google. Проверьте настройки аккаунта.',
  PERMISSION_DENIED:'Google отклонил доступ. Проверьте права аккаунта.',
  MODEL_NOT_FOUND:'Модель недоступна. Обновите список моделей и выберите другую.',
  MODEL_NOT_SET:'Клиент Google не смог выбрать модель. Обновите список моделей.',
  EFFORT_UNAVAILABLE:'Этот уровень размышления недоступен. Выберите другой.',
  RESOURCE_EXHAUSTED:'Достигнут лимит запросов. Проверьте остаток квоты.',
  INVALID_ARGUMENT:'Google отклонил параметры запроса. Проверьте модель и вложения.',
  INVALID_SCHEMA:'Google не принял описание инструмента. Обновите список плагинов.',
  UNAVAILABLE:'Сервис модели временно недоступен. Повторите попытку позже.',
  DEADLINE_EXCEEDED:'Время ожидания ответа истекло. Проверьте соединение.',
  CONNECTION_REFUSED:'Соединение отклонено. Проверьте сеть и настройки прокси.',
  CONNECTION_RESET:'Соединение оборвалось. Проверьте сеть.',
  DNS:'Не удалось определить адрес сервиса. Проверьте соединение и настройки DNS.',
  TLS:'Не удалось установить защищённое соединение. Проверьте сеть и время на телефоне.',
  NETWORK:'Нет соединения с Google. Проверьте интернет.',
  BUSY:'Предыдущий запрос ещё не завершён. Повторите попытку позже.',
  NOT_FOUND:'Запрошенный ресурс недоступен.',
  HTTP_ERROR:'Сервис модели отклонил запрос. Проверьте код ответа.',
  RPC_ERROR:'Клиент Google вернул ошибку протокола. Проверьте код и этап.',
  ACP_UNSUPPORTED:'Установленный клиент Google не поддерживает этот режим. Обновите клиент.',
  ACP_FRAME:'Не удалось прочитать сообщение от agy.',
  ACP_INCOMPLETE:'Поток оборвался до завершения ответа.',
  ACP_STOP:'Клиент Google остановил ответ по неизвестной причине.',
  EMPTY_RESPONSE:'Клиент Google завершил запрос без текста ответа.',
  THOUGHT_ONLY:'Клиент Google завершил размышление, но не передал текст ответа.',
  DATA_LIMIT:'Слишком большой объём данных. Уменьшите вложения или начните новый чат.',
  CATALOG:'Список моделей не получен. Проверьте подключение.',
  SCHEMA:'Не удалось подготовить инструменты DSH. Обновите список плагинов.',
  MCP:'Не удалось подключить инструменты DSH. Проверьте настройки инструментов.',
  EMPTY_INPUT:'Напишите сообщение или добавьте вложение.',
  SENSITIVE_DATA:'Данные авторизации нельзя передавать в чат. Проверьте текст и вложения.',
  IMAGE:'Не удалось передать изображение. Проверьте вложение или обновите клиент Google.',
  CANCELLED:'Запрос отменён.',
  STORAGE:'Не удалось открыть локальные данные agy. Проверьте доступ и свободное место.',
  SETTINGS:'Не удалось прочитать локальные настройки agy.',
  PORT:'Не удалось открыть локальное соединение. Проверьте, не занят ли порт.',
  SPAWN:'Не удалось запустить agy в локальном окружении.',
  ENOENT:'Не найден файл запуска agy или необходимая библиотека.',
  EACCES:'Среда не разрешила запуск agy.',
  ENOMEM:'Недостаточно памяти для запуска agy.',
  ENOSPC:'Недостаточно свободного места на устройстве.',
  PROOT:'Среда PRoot не смогла запустить процесс agy.',
  EXIT:'Процесс agy завершился до получения ответа.',
  PIPE:'Канал связи с agy был закрыт до завершения запроса.',
  UNKNOWN:'Причину установить не удалось. Скопируйте сведения об этапе сбоя.',
}
const fallback = {
  auth:'AUTH_REQUIRED',catalog:'CATALOG',model:'MODEL_NOT_FOUND',effort:'EFFORT_UNAVAILABLE',
  unsupported:'ACP_UNSUPPORTED',schema:'SCHEMA',mcp:'MCP',text:'EMPTY_INPUT',private:'SENSITIVE_DATA',
  images:'IMAGE',length:'DATA_LIMIT',timeout:'DEADLINE_EXCEEDED',network:'NETWORK',cancelled:'CANCELLED',
  unavailable:'SPAWN',port:'PORT',storage:'STORAGE',settings:'SETTINGS',format:'ACP_FRAME',incomplete:'ACP_INCOMPLETE',
  stop:'ACP_STOP',empty:'EMPTY_RESPONSE',thought:'THOUGHT_ONLY',exit:'EXIT',pipe:'PIPE',failed:'UNKNOWN',
}
const permittedSignals = new Set(['SIGTERM','SIGKILL','SIGINT','SIGABRT','SIGSEGV','SIGILL','SIGPIPE','SIGHUP','SIGBUS','SIGTRAP'])
const rpcNum = n => Number.isInteger(n) && n >= -32768 && n <= 32767 ? n : undefined
const httpNum = n => Number.isInteger(n) && n >= 400 && n <= 599 ? n : undefined
const exitNum = n => Number.isInteger(n) && n >= 0 && n <= 255 ? n : undefined
const httpReason = status => ({
  400:'INVALID_ARGUMENT',401:'AUTH_REQUIRED',403:'PERMISSION_DENIED',404:'NOT_FOUND',
  408:'DEADLINE_EXCEEDED',413:'DATA_LIMIT',429:'RESOURCE_EXHAUSTED',504:'DEADLINE_EXCEEDED',
})[status] ?? (status >= 500 ? 'UNAVAILABLE' : 'HTTP_ERROR')
const patterns = [
  ['VALIDATION_REQUIRED',/\bVALIDATION_REQUIRED\b|verify your account|account ineligible|not eligible for antigravity/i],
  ['TOS_VIOLATION',/\bTOS_VIOLATION\b|violation of terms of service/i],
  ['BILLING_DISABLED',/prepaid balance is exhausted|billing account is suspended|billing[_ ]disabled/i],
  ['LICENSE_REQUIRED',/do not have a valid license|license required/i],
  ['MODEL_NOT_SET',/plan model not specified|must specify a valid model|no model (?:was )?specified/i],
  ['MODEL_NOT_FOUND',/\bMODEL_NOT_FOUND\b|(?:unknown|invalid|unsupported) model\b|model (?:\S{1,90} )?(?:is )?(?:not found|not available|not supported|does not exist|unavailable)/i],
  ['EFFORT_UNAVAILABLE',/unknown (?:thought_level|effort)|(?:effort|thought.level) (?:is )?(?:not supported|unavailable|invalid)/i],
  ['INVALID_SCHEMA',/invalid (?:tool|function) (?:schema|declaration)|(?:function_declarations|inputSchema).{0,128}(?:invalid|missing|required)/i],
  ['AUTH_REQUIRED',/authentication required|unauthenticated|invalid_grant|not (?:signed|logged) in|expired token|token (?:has )?(?:expired|been revoked)/i],
  ['RESOURCE_EXHAUSTED',/RESOURCE_EXHAUSTED|rate.?limit(?:ed| exceeded)|quota exceeded|too many requests/i],
  ['PERMISSION_DENIED',/PERMISSION_DENIED|permission denied by (?:the )?server|forbidden/i],
  ['CONNECTION_REFUSED',/ECONNREFUSED|connection (?:was )?refused|proxyconnect tcp|target machine actively refused/i],
  ['CONNECTION_RESET',/ECONNRESET|connection reset|broken pipe|unexpected EOF/i],
  ['DNS',/no such host|name resolution|ENOTFOUND|EAI_AGAIN|DNS lookup failed/i],
  ['TLS',/x509:|tls handshake|certificate verify failed|certificate signed by unknown/i],
  ['DEADLINE_EXCEEDED',/deadline[_ ]exceeded|timed out|\bi\/o timeout\b/i],
  ['NETWORK',/network (?:is )?unreachable|dial tcp|network error|ENETUNREACH/i],
  ['BUSY',/already (?:in progress|running)|session is busy/i],
  ['PROOT',/proot error:|ptrace\(TRACEME\)/i],
  ['INVALID_ARGUMENT',/INVALID_ARGUMENT|invalid (?:argument|parameter)s?\b|bad request/i],
  ['UNAVAILABLE',/service unavailable|server (?:overloaded|error)|internal server error/i],
  ['ACP_UNSUPPORTED',/method not found|unknown flag|flag provided but not defined/i],
]
function classify(raw) {
  const text = raw.slice(0,8192).replace(/\x1b\[[0-9;]*[A-Za-z]/g,'')
  const status = httpNum(Number(/(?:\bHTTP(?:\/[1-3](?:\.[01])?)?(?:\s+(?:error|status|code))?|\bstatus(?:[ _-]?code)?|\bresponse code|\bcode)\b["']?\s*[:=]?\s*([45]\d\d)\b/i.exec(text)?.[1] ??
    /\b(400|401|403|404|408|413|429|500|501|502|503|504)\s+(?:bad request|unauthorized|forbidden|not found|request timeout|payload too large|too many requests|internal server error|bad gateway|service unavailable|gateway timeout)/i.exec(text)?.[1]))
  const reason = patterns.find(([,re])=>re.test(text))?.[0] ?? (status ? httpReason(status) : undefined)
  return {status,reason}
}
export function inspectError(value, source='rpc') {
  const list = []
  let http
  let n=0
  function walk(v,depth) {
    if (++n>64 || depth>5) return
    if (typeof v === 'string') {
      const part=v.slice(0,8192)
      list.push(part)
      if (/^\s*[{[]/.test(part)) { try { walk(JSON.parse(part),depth+1) } catch {} }
    } else if (Array.isArray(v)) {
      for (const child of v.slice(0,12)) walk(child,depth+1)
    } else if (v && typeof v === 'object') {
      for (const k of ['httpStatus','http_status','httpStatusCode','statusCode','status_code','status','code']) {
        const raw=v[k]
        if (typeof raw === 'number' || (typeof raw === 'string' && /^[45]\d\d$/.test(raw))) http ??= httpNum(Number(raw))
      }
      for (const k of ['reason','error','details','data','status','message','description','cause','stderr']) {
        if (Object.hasOwn(v,k)) walk(v[k],depth+1)
      }
    }
  }
  walk(value,0)
  const {status,reason} = classify(list.join('\n'))
  http ??= status
  return {source,reason:reason ?? (http ? httpReason(http) : undefined),http,
    rpc:source==='rpc' ? rpcNum(value?.code) : undefined}
}

// ACP is a local JSON-RPC boundary. It does NOT expose Google's internal HTTP
// chunks. Report only the shape we actually received. No raw key or value,
// including a session id, tool name, URL, prompt or error, is ever retained.
const otherCounts = Object.freeze(['другие', 'другие (2)', 'другие (3)', 'другие (4+)'])
export const acpEventNames = Object.freeze([
  'agent_thought_chunk','agent_message_chunk','tool_call','tool_call_update',
  'session/request_permission','tools/call','tool_calls','functionCall','function_call',
  'usage_update','user_message_chunk','plan','session_info_update','current_mode_update',
  'available_commands_update','config_option_update','error','session_error',
  'end_turn','max_tokens','stop_sequence','cancelled','canceled','refusal',...otherCounts,
])
export const acpKeyNames = Object.freeze([
  'jsonrpc','id','result','error','method','params','sessionUpdate','content',
  'stopReason','usage','_meta','sessionId','update','type','text','role','parts',
  'toolCallId','kind','status','rawInput','rawOutput','locations','title','name',
  'tool_calls','functionCall','function_call','toolCall','toolCalls','choices',
  'candidates','response','message','output','delta','finishReason','thought',
  'thoughtSignature','used','size','cost','inputTokens','outputTokens','totalTokens',
  'currentModeId','configOptions','availableCommands','entries','messageId','_agyScheduleRelease',...otherCounts,
])
const events = new Set(acpEventNames.filter(v=>!otherCounts.includes(v)))
const keys = new Set(acpKeyNames.filter(v=>!otherCounts.includes(v)))
const toolFields = ['tool_calls','functionCall','function_call','toolCall','toolCalls']
const shapes = new WeakMap()
const capped = (set,value,limit) => {
  if (set.has(value)) return
  if (set.size < limit-1) set.add(value)
  else set.add('другие')
}
const describe=(set,unknown)=>[...set].map(n=>n==='другие'?otherCounts[Math.max(0,Math.min(3,unknown-1))]:n).join(', ')
function keySet(obj) {
  let unknown=0
  const names = new Set()
  if (obj && typeof obj==='object' && !Array.isArray(obj)) {
    for (const name in obj) {
      if (!Object.hasOwn(obj,name)) continue
      if (!keys.has(name)) unknown++
      capped(names,keys.has(name)?name:'другие',8)
      if (names.size===8) break
    }
  }
  return describe(names,unknown)
}

export class AcpShape {
  constructor() {
    shapes.set(this,{events:new Set(),unknown:0})
  }
  event(name) {
    const d=shapes.get(this)
    if (!events.has(name)) d.unknown++
    capped(d.events,events.has(name)?name:'другие',14)
  }
  toolFields(obj) {
    if (!obj || typeof obj!=='object') return false
    let seen = false
    for (const field of toolFields) {
      if (!Object.hasOwn(obj,field) || obj[field]==null ||
          (Array.isArray(obj[field]) && obj[field].length===0)) continue
      this.event(field==='toolCall'||field==='toolCalls'?'tool_call':field)
      seen = true
    }
    return seen
  }
  update(u,frame) {
    const d=shapes.get(this)
    this.event(u?.sessionUpdate)
    d.last=keySet(u)
    const isChunk=u?.sessionUpdate==='agent_message_chunk'||u?.sessionUpdate==='agent_thought_chunk'
    if (isChunk) {
      d.wire=keySet(frame)
      d.chunk=d.last
      d.content=keySet(Array.isArray(u.content) ? u.content.at(-1) : u.content)
    }
    const ownTool=this.toolFields(u)
    const nestedTool=this.toolFields(u?.content)
    return ownTool||nestedTool||u?.sessionUpdate==='tool_call'||u?.sessionUpdate==='tool_call_update'
  }
  result(frame) {
    const d=shapes.get(this)
    d.rpc=keySet(frame)
    d.result=keySet(frame.result)
    this.event(frame.result?.stopReason)
    return this.toolFields(frame.result)
  }
  continued() { shapes.get(this).continued=true }
}
function shapeLines(reason,shape) {
  if (!['THOUGHT_ONLY','EMPTY_RESPONSE','ACP_STOP','ACP_INCOMPLETE','ACP_FRAME'].includes(reason)) return []
  const d=shapes.get(shape)
  if (!d?.events.size) return []
  return [
    'События ACP: '+describe(d.events,d.unknown),
    d.wire && 'Поля события: '+d.wire,
    d.chunk && 'Поля чанка: '+d.chunk,
    d.content && 'Поля содержимого: '+d.content,
    d.last && d.last!==d.chunk && 'Поля обновления: '+d.last,
    d.rpc && 'Поля JSON-RPC: '+d.rpc,
    d.result && 'Поля результата: '+d.result,
    'Продолжение: '+(d.continued?'запрошено один раз':'не запрашивалось'),
  ]
}


export function failureDetail(error, context={}) {
  const e = error instanceof Issue ? error : new Issue('failed')
  const why = context.observation ?? {}
  const stage = Object.hasOwn(stages,context.stage) ? context.stage : 'session'
  const source = Object.hasOwn(sources,why.source) ? why.source : 'client'
  const local = Object.hasOwn(fallback,e.id) ? fallback[e.id] : 'UNKNOWN'
  const reason = Object.hasOwn(reasons,why.reason) ? why.reason :
    (['ENOENT','EACCES','ENOMEM','ENOSPC'].includes(error?.code) ? error.code :
    (local==='UNKNOWN' && rpcNum(why.rpc)!==undefined ? 'RPC_ERROR' : local))
  const http=httpNum(why.http), rpc=rpcNum(why.rpc)
  const signal=permittedSignals.has(context.signal)?context.signal:undefined
  const exit=exitNum(context.exit)
  const elapsed=Number.isFinite(context.ms) ? Math.min(999999,Math.max(0,Math.round(context.ms))) : undefined
  const message = [
    'Google Antigravity: '+reasons[reason], 'Этап: '+stages[stage],
    'Источник: '+sources[source],'Причина: '+reason,
    http && 'HTTP: '+http, rpc!==undefined && 'Код JSON-RPC: '+rpc,
    exit!==undefined && 'Код выхода agy: '+exit, signal && 'Сигнал: '+signal,
    elapsed!==undefined && 'Время запроса: '+elapsed+' мс',
    ...shapeLines(reason,context.shape),
  ].filter(Boolean).join('\n')
  const code = ({
    AUTH_REQUIRED:'AUTH_REQUIRED',CANCELLED:'ABORTED',MODEL_NOT_FOUND:'MODEL_UNSUPPORTED',
    EFFORT_UNAVAILABLE:'UNSUPPORTED_REASONING_EFFORT',RESOURCE_EXHAUSTED:'RATE_LIMIT',
    DEADLINE_EXCEEDED:'TIMEOUT',EMPTY_RESPONSE:'EMPTY_RESPONSE',THOUGHT_ONLY:'EMPTY_RESPONSE',
    UNAVAILABLE:'SERVER',DATA_LIMIT:'CONTEXT_WINDOW_EXCEEDED',
  })[reason] ?? 'TRANSPORT'
  return {message,code,http}
}

// agy acp sends some service failures only to --log-file and closes the
// turn normally. On Linux a 0600 FIFO gives us a stream and never a log
// file on disk. Read it non-blockingly in bounded slices. If unavailable
// (e.g. PRoot without FIFO support), fall back to /dev/null, never a file.
export async function openDiagnosticPipe(local, guest, accept) {
  const unused={path:'/dev/null',drain(){},close(){}}
  if (process.platform!=='linux') return unused
  const name='.agy-status.fifo'
  let fd
  try {
    await promisify(execFile)('/usr/bin/mkfifo',['-m','600','--',name],{
      cwd:local,env:baseEnv('/root'),timeout:2000,maxBuffer:1024,
    })
    fd=openSync(join(local,name),constants.O_RDWR|constants.O_NOFOLLOW|constants.O_NONBLOCK)
    if (!fstatSync(fd).isFIFO()) { closeSync(fd); return unused }
  } catch { if (fd!==undefined) try { closeSync(fd) } catch {}; return unused }
  const buffer=Buffer.alloc(8192)
  let closed=false
  function drain() {
    if (closed) return
    try {
      for (let i=0;i<16;i++) {
        const n=readSync(fd,buffer,0,buffer.length,null)
        if (!n) return
        accept(buffer.toString('utf8',0,n))
      }
    } catch {} // EAGAIN is expected between writes; diagnostics never abort a request.
    finally { buffer.fill(0) }
  }
  const timer=setInterval(drain,40)
  timer.unref()
  return {path:join(guest,name),drain,close() {
    if (closed) return
    closed=true; clearInterval(timer)
    try { closeSync(fd) } catch {}
  }}
}

// Discard ordinary log text immediately; retain only a partial line long
// enough to classify a split status. Only recognisable diagnostics survive.
export class ErrorLines {
  constructor(source) { this.source=source; this.tail='' }
  push(chunk) {
    const lines=(this.tail+chunk).split('\n')
    this.tail=lines.pop().slice(-2048)
    for (const line of lines) this.consume(line)
  }
  consume(line) {
    if (!line || (this.source==='cli' && !/^(?:[WEF]\d{4}|.*(?:error|fail|denied|HTTP|timed out|refused|exhausted|unauthenticated|authentication required|invalid))/i.test(line.slice(0,1024)))) return
    const status=inspectError(line,this.source)
    if (!status.reason) return
    if (this.observed?.http && !status.http) return
    if (status.reason==='MODEL_NOT_SET' && this.observed) return
    this.observed=status
  }
  read() { this.consume(this.tail); return this.observed }
  clear() { this.tail=''; this.observed=undefined }
}

