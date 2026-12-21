// SPDX-License-Identifier: AGPL-3.0-only
// DSH Go RU: use only Google's installed public CLI. Never parse its credential store.
import { createHash, randomUUID } from 'node:crypto'
import { constants as FS, createWriteStream } from 'node:fs'
import * as fs from 'node:fs/promises'
import { dirname, join, resolve } from 'node:path'
import { spawn } from 'node:child_process'
import { pipeline } from 'node:stream/promises'
import { Transform } from 'node:stream'
import { fileURLToPath } from 'node:url'

export const live = '/root'
export const own = '.local/share/dsh-go-ru'
const launcher = 'https://antigravity.google/cli/install.sh'
const approvedInstaller = '62966c07365423bd4dc209355060744058fb30d60f5323e2d360e39de64e5042'
export const manifest = 'https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/linux_arm64.json'
export class Issue extends Error {
  constructor(id) { super('Antigravity'); this.id = id }
}
const fail = (id) => { throw new Issue(id) }
export const publicFailure = error => error instanceof Issue ? error.id : 'failed'
export const baseEnv = root => ({
  HOME: root, PATH: '/usr/local/bin:/usr/bin:/bin', SHELL: '/bin/bash',
  LANG: 'C.UTF-8', NO_COLOR: '1', USER: 'root', LOGNAME: 'root', TMPDIR: '/tmp',
  // Go's netdns=go doesn't depend on a D-Bus or Android libc resolver in PRoot.
  GODEBUG: 'netdns=go', GOMAXPROCS: '3',
})
export const cliRoutes = (root, system = '/usr/local/bin/agy') =>
  [join(root, own, 'bin/agy'), join(root, '.local/bin/agy'), system]
export const gatePath = root => join(root, own, 'connected.json')

async function info(name) {
  try { return await fs.lstat(name) }
  catch (e) { if (e.code !== 'ENOENT') fail('storage'); return null }
}
export async function safeDir(base, suffix) {
  let dir = resolve(base)
  if (!(await info(dir))?.isDirectory()) fail('storage')
  for (const part of suffix.split('/')) {
    if (!/^[\w.-]+$/.test(part) || part === '..' || part === '.') fail('storage')
    dir = join(dir, part)
    try { await fs.mkdir(dir, { mode: 0o700 }) }
    catch (e) { if (e.code !== 'EEXIST') fail('storage') }
    if (!(await info(dir))?.isDirectory()) fail('storage')
  }
  return dir
}

export async function readSmall(file, max = 262144) {
  const meta = await info(file)
  if (!meta) return null
  if (!meta.isFile() || meta.size > max || meta.nlink !== 1) fail('settings')
  const f = await fs.open(file, FS.O_RDONLY | FS.O_NOFOLLOW | FS.O_NONBLOCK)
  try {
    const buf = Buffer.alloc(max + 1)
    const { bytesRead } = await f.read(buf)
    if (bytesRead > max || bytesRead !== meta.size) fail('settings')
    return buf.toString('utf8', 0, bytesRead)
  } finally { await f.close() }
}

export async function atomicUpdate(file, before, after) {
  if (before === after) return
  const next = join(dirname(file), '.write-' + randomUUID())
  try {
    const handle = await fs.open(next, 'wx', 0o600)
    try { await handle.writeFile(after); await handle.sync() } finally { await handle.close() }
    if (await readSmall(file) !== before) fail('settings')
    await fs.rename(next, file)
  } finally { await fs.unlink(next).catch(() => {}) }
}

// No account ids or credentials. Do not rewrite an existing file on a status check or upgrade.
export async function configure(root) {
  const dir = await safeDir(root, '.dsh/agy-link')
  const file = join(dir, 'runtime-overrides.json')
  const before = await readSmall(file)
  let settings
  try { settings = before == null ? {} : JSON.parse(before) } catch { fail('settings') }
  if (!settings || typeof settings !== 'object' || Array.isArray(settings)) fail('settings')
  Object.assign(settings, {
    nativeSubagents: false, autoWarmup: false, maxAccounts: 1,
    accountRotation: false, quotaRotation: false, multiAccount: false,
  })
  settings['Auto-Warmup'] = 'Off'
  const after = JSON.stringify(settings, null, 2) + '\n'
  if (Buffer.byteLength(after) > 262144) fail('settings')
  await atomicUpdate(file, before, after)
}
// The revision distinguishes two successful logins via the same CLI path.
// It is a random local generation, never derived from identity or secrets.
export async function enable(root, which, signedIn, expired = false, renewed = false) {
  if (!signedIn && !(await info(gatePath(root)))) return
  await safeDir(root, own)
  const file = gatePath(root)
  const before = await readSmall(file)
  if (!signedIn) { if (before != null) await fs.unlink(file); return }
  if (![0, 1, 2].includes(which)) fail('settings')
  const old = parseGate(before,true)
  if (renewed || old?.route !== which || old.expired !== expired) {
    await atomicUpdate(file, before, JSON.stringify({route:which, expired, revision:randomUUID()}) + '\n')
  }
  // Retry the optional alias after status/login, including when the gate was already current.
  if (root === live && !expired) await exposeAndroidAgy()
}
function parseGate(text, includeStale = false) {
  try {
    const data = JSON.parse(text)
    if (![0,1,2].includes(data?.route) || (!includeStale && data.expired === true)) return null
    if (data.revision !== undefined && !/^[0-9a-f-]{36}$/.test(data.revision)) return null
    // Older ru.2 installations contain only route and expired.
    return {route:data.route, expired:data.expired === true,
      key:String(data.route) + ':' + (data.revision ?? 'legacy')}
  } catch { return null }
}
export async function activeSession(root = live, includeStale = false) {
  try { return parseGate(await readSmall(gatePath(root), 512),includeStale) }
  catch { return null }
}
export async function selected(root = live, includeStale = false) {
  return (await activeSession(root,includeStale))?.route ?? null
}

export async function isAgy(path, prefixRoot = '') {
  let f
  try {
    const real = await fs.realpath(path)
    if (!['/root/.local/', '/usr/local/bin/', '/opt/'].some(prefix => real.startsWith(prefixRoot + prefix))) return false
    f = await fs.open(real, FS.O_RDONLY | FS.O_NOFOLLOW | FS.O_NONBLOCK)
    const meta = await f.stat()
    if (!meta.isFile() || !(meta.mode & 0o111) || meta.size < 1024 * 1024) return false
    const b = Buffer.alloc(20)
    return (await f.read(b)).bytesRead === 20 && b.readUInt32BE(0) === 0x7f454c46 &&
      b[4] === 2 && b[5] === 1 && b.readUInt16LE(18) === 183
  } catch { return false } finally { await f?.close() }
}

const androidRootPath = /^\/data\/(?:data|user(?:_de)?\/\d+)\/com\.umedjon\.dshgo\.ru\/files\/runtime\/rootfs$/

// A copied script, desktop DSH, and the ARM64 build host may not modify /usr/local.
export function androidAgyRoot({ platform, arch, env, modulePath }) {
  if (platform !== 'linux' || arch !== 'arm64' || !androidRootPath.test(env.DSH_GO_RUNTIME_ROOT ?? '')) return null
  const guest = '/opt/dsh-app/auth/agy-core.mjs'
  const direct = env.DSH_GO_DIRECT_ROOTFS
  if (direct) return direct === env.DSH_GO_RUNTIME_ROOT && modulePath === direct + guest ? direct : null
  return modulePath === guest ? '' : null
}

export async function exposeAndroidAgy() {
  const prefix = androidAgyRoot({platform:process.platform,arch:process.arch,env:process.env,
    modulePath:fileURLToPath(import.meta.url)})
  return prefix === null ? false : linkActiveAgy(prefix)
}

// The control and profile call this only through the Android guard. A prefix is
// used for direct mode and disposable fixture files, never the build host's HOME.
export async function linkActiveAgy(prefix) {
  try {
    const root = prefix + live
    const plainDir = async dir => await fs.realpath(dir) === dir && (await fs.lstat(dir)).isDirectory()
    if (!await plainDir(root) || !await plainDir(dirname(gatePath(root)))) return false
    const session = await activeSession(root)
    if (!session || session.route === 2) return false
    const [, , destination] = cliRoutes(root, prefix + '/usr/local/bin/agy')
    const source = cliRoutes(root)[session.route]
    // No symlinked directory or final source, including a directory moved outside
    // the runtime. A single relative symlink is the only write this path makes.
    if (!await plainDir(dirname(source)) || !await plainDir(dirname(destination))) return false
    if (await fs.realpath(source) !== source || !await isAgy(source,prefix)) return false
    await fs.access(source,FS.X_OK)
    if ((await activeSession(root))?.key !== session.key) return false
    const target = source.slice(prefix.length + 1)
    await fs.symlink('../../../' + target,destination)
    return true
  } catch { return false } // EEXIST also protects dangling links and races.
}

// Bounded pipes. Never forward tool output, environment, process errors, URLs or login codes to a logger.
export function invoke(exe, args, { env = baseEnv(live), cwd = env.HOME, ms = 15000, signal,
    onStdout, onSpawn, input, limit = 262144 } = {}) {
  return new Promise((resolve, reject) => {
    if (signal?.aborted) return reject(new Issue('cancelled'))
    let closed = false, stdout = '', stderr = '', failure = null, child
    try { child = spawn(exe, args, { env, cwd, stdio: ['pipe', 'pipe', 'pipe'], detached: true }) }
    catch { return reject(new Issue('unavailable')) }
    const stop = reason => {
      if (closed || failure) return
      failure = reason
      if (child.pid) {
        try { process.kill(-child.pid, 'SIGKILL') } catch { child.kill('SIGKILL') }
      }
    }
    const abort = () => stop('cancelled')
    const timer = setTimeout(() => stop('timeout'), ms)
    signal?.addEventListener('abort', abort, { once: true })
    child.stdin.on('error', () => {})
    child.stdout.setEncoding('utf8')
    child.stderr.setEncoding('utf8')
    child.stderr.on('data', chunk => { if (stderr.length < 16384) stderr += chunk.slice(0, 16384 - stderr.length) })
    child.stdout.on('data', chunk => {
      if (closed || failure) return
      if (stdout.length + chunk.length > limit) return stop('format')
      stdout += chunk
      try { onStdout?.(stdout, child) }
      catch (e) { stop(publicFailure(e)) }
    })
    child.on('error', () => stop('unavailable'))
    child.on('close', code => {
      closed = true
      clearTimeout(timer)
      signal?.removeEventListener('abort', abort)
      if (failure) reject(new Issue(failure))
      else resolve({ code, stdout, stderr })
    })
    if (onSpawn) onSpawn(child); else child.stdin.end(input)
  })
}

// Pinned, reviewed installer. r16 has no curl or wget, so the installer receives a minimal
// HTTPS-only fetcher implementing exactly the two operations it needs. Google's installer
// independently checks SHA-512 from its Linux ARM64 manifest before extracting the binary.
async function response(url, signal) {
  let r
  try { r = await fetch(url, { signal, redirect: 'error' }) } catch { fail('network') }
  if (!r.ok || !r.body) fail('network')
  return r.body
}
async function small(url, signal, max) {
  const chunks = []
  let count = 0
  for await (const chunk of await response(url, signal)) {
    if ((count += chunk.byteLength) > max) fail('unverified')
    chunks.push(chunk)
  }
  return Buffer.concat(chunks)
}
export function checkManifest(blob) {
  const d = JSON.parse(blob.toString('utf8'))
  const u = new URL(d.url)
  if (!/^\d+\.\d+\.\d+$/.test(d.version) || !/^[a-f0-9]{128}$/.test(d.sha512) ||
      u.origin !== 'https://storage.googleapis.com' || u.username || u.password || u.hash || u.search ||
      !/^\/antigravity-public\/antigravity-cli\/[\d.]+-\d+\/linux-arm\/cli_linux_arm64\.tar\.gz$/.test(u.pathname) ||
      !u.pathname.startsWith('/antigravity-public/antigravity-cli/' + d.version + '-')) fail('unverified')
  return d
}
export async function installerFetch(args) {
  const signal = AbortSignal.timeout(240000)
  if (args.length === 2 && args[0] === '-fsSL' && args[1] === manifest) {
    const d = checkManifest(await small(manifest, signal, 65536))
    await fs.writeFile(join(process.env.HOME, 'received.json'), JSON.stringify(d), { mode: 0o600, flag: 'wx' })
    process.stdout.write(JSON.stringify(d))
    return
  }
  if (args.length !== 4 || args[0] !== '-fsSL' || args[1] !== '-o' ||
      args[2] !== join(process.env.HOME, '.cache/antigravity/staging/agy.tar.gz')) fail('unverified')
  const spec = checkManifest(await readSmall(join(process.env.HOME, 'received.json'), 65536))
  if (args[3] !== spec.url) fail('unverified')
  let count = 0
  const bounded = new Transform({ transform(chunk, _, cb) {
    if ((count += chunk.length) > 350 * 1024 * 1024) cb(new Issue('unverified'))
    else cb(null, chunk)
  } })
  await pipeline(await response(spec.url, signal), bounded, createWriteStream(args[2], { flags: 'wx', mode: 0o600 }), { signal })
}
export function trustedInstaller(blob) {
  return createHash('sha256').update(blob).digest('hex') === approvedInstaller
}
export async function install(root, signal) {
  if (root !== live || process.arch !== 'arm64') fail('unavailable')
  const file = await small(launcher, AbortSignal.any([signal, AbortSignal.timeout(30000)]), 65536)
  if (!trustedInstaller(file)) fail('unverified')
  const dir = await safeDir(root, own)
  const tmp = await fs.mkdtemp(join(dir, 'install-'))
  try {
    await fs.writeFile(join(tmp, 'install.sh'), file, { mode: 0o600, flag: 'wx' })
    await fs.writeFile(join(tmp, 'curl'), '#!/bin/sh\nexec /usr/local/bin/node /opt/dsh-app/auth/agy-fetch.mjs "$@"\n', { mode: 0o700, flag: 'wx' })
    const env = { ...baseEnv(tmp), PATH: tmp + ':/usr/local/bin:/usr/bin:/bin' }
    const out = await invoke('/bin/bash', ['--noprofile', '--norc', join(tmp, 'install.sh'), '--dir', join(tmp, 'bin')],
      { env, signal, ms: 290000 })
    if (out.code !== 0) {
      if (/security halt|checksum does not match/i.test(out.stdout)) fail('unverified')
      if (/no space|write error|write permissions/i.test(out.stdout + out.stderr)) fail('storage')
      fail('install')
    }
    const staged = join(tmp, 'bin/agy')
    if (!await isAgy(staged)) fail('unverified')
    const routes = cliRoutes(root)
    const index = await info(routes[1]) ? 0 : 1
    await safeDir(root, index === 1 ? '.local/bin' : own + '/bin')
    signal.throwIfAborted()
    // Never replace a previous user CLI or even a dangling symlink.
    if (await info(routes[index])) fail('existing')
    await fs.rename(staged, routes[index])
    return index
  } finally {
    await fs.rm(tmp, { recursive: true, force: true }).catch(() => {})
  }
}

export function parseLogin(raw) {
  if (typeof raw !== 'string' || raw.length > 8192 || /[\s\\]/.test(raw)) fail('url')
  let u
  try { u = new URL(raw) } catch { fail('url') }
  const p = u.searchParams
  if (u.origin !== 'https://accounts.google.com' || u.username || u.password || u.hash ||
      !['/o/oauth2/auth', '/o/oauth2/v2/auth'].includes(u.pathname) ||
      p.get('response_type') !== 'code' || p.get('code_challenge_method') !== 'S256' ||
      !/^[\w-]{43,128}$/.test(p.get('code_challenge') || '') ||
      !p.get('state') || p.get('state').length > 1024 ||
      !p.get('client_id')?.endsWith('.apps.googleusercontent.com') ||
      [...p.keys()].some(k => p.getAll(k).length !== 1 || ![
        'access_type', 'client_id', 'code_challenge', 'code_challenge_method', 'prompt', 'redirect_uri',
        'response_type', 'scope', 'state', 'include_granted_scopes',
      ].includes(k))) fail('url')
  const redirect = p.get('redirect_uri')
  const manual = redirect === 'https://antigravity.google/oauth-callback'
  if (!manual) {
    if (!/^http:\/\/(?:localhost|127\.0\.0\.1):\d{4,5}\/auth\/callback$/.test(redirect)) fail('url')
    let cb
    try { cb = new URL(redirect) } catch { fail('url') }
    if (+cb.port < 1024) fail('url')
  }
  return { raw, redirect, state: p.get('state'), manual }
}
export function normalizeAnswer(raw, flow) {
  if (!flow?.manual || typeof raw !== 'string' || raw.length > 8192) fail('input')
  const text = raw.replace(/\s+/gu, '').replace(/^https?:/i, scheme=>scheme.toLowerCase())
  let code = text
  if (/^https?:\/\//i.test(text)) {
    let u
    try { u = new URL(text) } catch { fail('input') }
    if (u.username || u.password || u.hash || text.includes('\\') ||
        u.origin + u.pathname !== flow.redirect || u.searchParams.has('error') ||
        u.searchParams.getAll('code').length !== 1 || u.searchParams.getAll('state').length !== 1 ||
        u.searchParams.get('state') !== flow.state) fail('input')
    code = u.searchParams.get('code')
  }
  if (!/^[a-zA-Z0-9._~+/-]{6,2048}={0,2}$/.test(code) || code.startsWith('-') || code.includes('://')) fail('input')
  return code
}
export function failureType(text) {
  if (/address already in use|EADDRINUSE|listen tcp|bind:|cannot bind/i.test(text)) return 'port'
  if (/not signed in|sign in to view|authentication required|unauthenticated|invalid.grant|\b401\b|revoked|expired token/i.test(text)) return 'auth'
  if (/cancelled|canceled|access_denied|denied by user/i.test(text)) return 'cancelled'
  if (/timeout|timed out|deadline exceeded/i.test(text)) return 'timeout'
  if (/keyring|keychain|D-Bus|credential storage/i.test(text)) return 'storage'
  if (/offline|network|no such host|resolve|dns|tls handshake|connection|unreachable|dial tcp/i.test(text)) return 'network'
  return 'failed'
}
