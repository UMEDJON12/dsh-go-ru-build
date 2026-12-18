// SPDX-License-Identifier: AGPL-3.0-only
// One request, one tool snapshot, one loopback MCP transport. An MCP call is
// *not* permission to execute a tool. It becomes a normal DSH tool-call block.
// Only DSH's own agent can accept it, get approval and supply the result.
import { createServer } from 'node:http'
import { randomBytes, timingSafeEqual } from 'node:crypto'
import { bridgeAllows, projectBridgeTools, toolNameBudget, enforceArrayItems,
  sanitizeMcpSchema } from './dsh-agy-link.mjs'
import { Issue } from './agy-core.mjs'

export function object(v) { return v !== null && typeof v === 'object' && !Array.isArray(v) }
export function guard(s) {
  // Reject complete values before publishing a fragment. The regular expression
  // also catches names and separators quoted inside JSON-encoded tool strings.
  if (typeof s !== 'string' || /(?:access[_-]?token|refresh[_-]?token|id[_-]?token|client[_-]?(?:secret|id))[\s"'\\]*[:=]|\b(?:ya29\.|GOCSPX-|1\/\/[A-Za-z0-9_-]{12,}|Bearer\s+[A-Za-z0-9._~+\/-]{8,})|\.apps\.googleusercontent\.com\b|accounts\.google\.com\/o\/oauth2|(?:oauth-callback|auth\/callback)\?\S*(?:code|state)=/i.test(s)) throw new Issue('private')
  return s
}

export function makeTools(options, server) {
  const schemas = Array.isArray(options.tools) ? options.tools : []
  const allow = bridgeAllows('all', '')
  const seen = new Set()
  const tools = []
  for (const { name, tool } of projectBridgeTools(schemas, allow, toolNameBudget(server))) {
    if (typeof tool.name !== 'string' || !name || seen.has(tool.name) || !object(tool.parameters)) {
      throw new Issue('schema')
    }
    seen.add(tool.name)
    const inputSchema = enforceArrayItems(sanitizeMcpSchema(structuredClone(tool.parameters)))
    const declaration = { name, description: typeof tool.description === 'string' ? tool.description : tool.name, inputSchema }
    guard(JSON.stringify(declaration))
    tools.push({ wire: declaration, local: tool.name })
  }
  return tools
}
const maxBody = 1024 * 1024
function send(res, status, json) {
  if (res.writableEnded || res.destroyed) return
  res.writeHead(status, { 'content-type': 'application/json', 'cache-control': 'no-store' })
  res.end(json == null ? '' : JSON.stringify(json))
}
function tokenMatches(value, expected) {
  if (typeof value !== 'string') return false
  const bytes = Buffer.from(value)
  return bytes.length === expected.length && timingSafeEqual(bytes, expected)
}
async function read(req) {
  const chunks = []
  let length = 0
  for await (const bytes of req) {
    length += bytes.length
    if (length > maxBody) throw new Issue('length')
    chunks.push(bytes)
  }
  return JSON.parse(Buffer.concat(chunks).toString('utf8'))
}

// Streamable HTTP with stateless JSON responses (no SSE channel needed).
export async function openBridge(options, request, verify) {
  const serverKey = 'dsh' + randomBytes(4).toString('hex')
  const tools = makeTools(options, serverKey)
  if (!tools.length) return { servers: [], allows: () => false, close() {} }
  const secret = Buffer.from('Bearer ' + randomBytes(32).toString('hex'))
  const allowed = new Set(tools.map(t => 'mcp_' + serverKey + '_' + t.wire.name))
  const callByName = new Map(tools.map(t => [t.wire.name, t.local]))
  const invalidate = new AbortController()
  const seen = new Set()
  let address, busy = false
  const handle = async (req, res) => {
    if (invalidate.signal.aborted || req.socket.remoteAddress !== '127.0.0.1' ||
        req.headers.host !== address || req.headers.origin || req.url !== '/mcp' ||
        !tokenMatches(req.headers.authorization, secret)) return send(res, 403)
    if (req.method !== 'POST') return send(res, 405)
    const msg = await read(req)
    if (!object(msg) || msg.jsonrpc !== '2.0' || typeof msg.method !== 'string') return send(res, 400)
    const { id, method, params } = msg
    if (method.startsWith('notifications/') && id == null) return send(res, 202)
    if (!(typeof id === 'string' && id.length <= 128 || Number.isSafeInteger(id))) return send(res, 400)
    const answer = result => send(res, 200, { jsonrpc:'2.0', id, result })
    const error = (code, message) => send(res, 200, { jsonrpc:'2.0', id, error:{code,message} })
    if (method === 'initialize') {
      const version = ['2024-11-05','2025-03-26','2025-06-18','2025-11-25'].includes(params?.protocolVersion)
        ? params.protocolVersion : '2025-06-18'
      return answer({ protocolVersion:version, capabilities:{tools:{}},
        serverInfo:{name:'dsh-agy-link',version:'0.6.167-ru.5'} })
    }
    if (method === 'ping') return answer({})
    if (method === 'tools/list') return answer({tools:tools.map(t => t.wire)})
    if (method !== 'tools/call') return error(-32601, 'Unknown method')
    const name = callByName.get(params?.name)
    const args = params?.arguments ?? {}
    if (!name || !object(args) || seen.has(id) || seen.size >= 128) return error(-32602, 'Invalid tool')
    if (busy) return error(-32002, 'Wait for the previous DSH result before calling another tool')
    const input = guard(JSON.stringify(args, (key, v) => {
      if (['__proto__','prototype','constructor'].includes(key)) throw new Issue('schema')
      return v
    }))
    busy = true
    seen.add(id)
    try {
      if (!await verify() || invalidate.signal.aborted || res.destroyed) return send(res, 403)
      const reply = await request({name, arguments:input}, invalidate.signal)
      if (invalidate.signal.aborted) return send(res, 403)
      return answer(reply)
    } finally {
      busy = false
    }
  }
  const http = createServer({ maxHeaderSize:4096, requestTimeout:15000, headersTimeout:5000 },
    (req,res) => { handle(req,res).catch(() => send(res,400)) })
  http.maxConnections = 12
  http.keepAliveTimeout = 5000
  await new Promise((resolve,reject) => {
    http.once('error',reject)
    http.listen(0,'127.0.0.1',resolve)
  })
  address = '127.0.0.1:' + http.address().port
  return {
    servers: [{ type:'http', name:serverKey, url:'http://' + address + '/mcp',
      headers:[{ name:'Authorization',value:secret.toString() }] }],
    allows: n => allowed.has(n),
    close() {
      if (invalidate.signal.aborted) return
      invalidate.abort()
      http.close()
      http.closeAllConnections()
      secret.fill(0)
    },
  }
}
