// SPDX-License-Identifier: AGPL-3.0-only
// Runs on private, bounded pipes from Android only; never a network server or DSH Remote service.
import { createInterface } from 'node:readline'
import { pathToFileURL } from 'node:url'
import { cliRoutes, configure, enable, failureType, install, invoke, isAgy, Issue,
  live, normalizeAnswer, parseLogin, publicFailure, selected, baseEnv } from './agy-core.mjs'
import { orchestrator } from './agy-orchestrator.mjs'
import { usageRows } from './agy-quota.mjs'

export class CliSession {
  constructor({ emit, root = live, run = invoke, binary = isAgy, installer = install, routes = cliRoutes(root) }) {
    Object.assign(this, { emit, root, run, binary, installer, routes })
    this.cancel = new AbortController()
    this.signal = this.cancel.signal
    this.flow = null
    this.child = null
    this.answered = false
  }
  async check(index) {
    const file = this.routes[index]
    if (!await this.binary(file)) return 'missing'
    const help = await this.run(file, ['login', '--help'], { signal: this.signal, ms: 8000 })
    // Google CLI 1.5.30 writes help to stderr even on exit 0.
    const usage = help.stdout + help.stderr
    if (help.code !== 0 || !usage.includes('--status') || !usage.includes('--no-browser')) return 'old'
    const out = await this.run(file, ['login','--status'], { signal: this.signal })
    if (out.code === 0) return 'connected'
    const cause = failureType(out.stderr + out.stdout)
    if (cause === 'auth' || (out.code === 1 && !out.stdout && !out.stderr)) return 'off'
    throw new Issue(cause)
  }
  async locate() {
    const prefer = await selected(this.root, true)
    let old = false, ready = null
    const order = [...new Set([prefer,0,1,2])].filter(n => n != null)
    for (const index of order) {
      const status = await this.check(index)
      if (status === 'old') old = true
      if (status === 'connected') return { index, status }
      if (status === 'off' && ready === null) ready = { index, status }
    }
    return ready ?? { index: null, status: old ? 'old' : 'missing' }
  }
  receive(command) {
    if (command?.kind === 'cancel') { this.cancel.abort(); return }
    if (command?.kind !== 'answer' || !this.flow?.manual || this.answered || !this.child?.stdin?.writable) return
    try {
      const code = normalizeAnswer(command.value, this.flow)
      this.answered = true
      this.child.stdin.end(code + '\n')
      this.emit({ phase: 'verifying' })
    } catch { this.emit({ phase: 'invalid' }) }
  }
  async login(index, manual) {
    // DISPLAY/BROWSER only belong to this CLI invocation. No shell is spawned with a URL.
    // The CLI owns its dynamically allocated loopback listener, state, verifier and exchange.
    const env = baseEnv(this.root)
    if (!manual) Object.assign(env, { DISPLAY: ':0', BROWSER: '/bin/true' })
    const out = await this.run(this.routes[index], manual ? ['login','--no-browser'] : ['login'], {
      signal: this.signal, env, ms: 300000,
      onSpawn: child => { this.child = child },
      onStdout: stdout => {
        if (this.flow) return
        const link = /(?:^|\s)(https:\/\/accounts\.google\.com\/\S+)[\r\n]/.exec(stdout)?.[1]
        if (!link) return
        const flow = parseLogin(link)
        if (manual && !flow.manual) throw new Issue('url')
        this.flow = flow
        this.emit({ phase: flow.manual ? 'manual' : 'browser', browser: flow.raw })
      },
    })
    this.child = this.flow = null
    if (out.code !== 0) throw new Issue(failureType(out.stderr + out.stdout))
    if (await this.check(index) !== 'connected') throw new Issue('auth')
  }
  async quota(index) {
    for (let attempt = 0; attempt < 2; attempt++) {
      const command = await this.run(this.routes[index], ['usage','--json'], { signal: this.signal, ms: 30000 })
      if (command.code === 0) {
        let rows = usageRows(command.stdout)
        if (!rows.length) {
          const text = await this.run(this.routes[index], ['usage'], { signal: this.signal, ms: 30000 })
          if (text.code === 0) rows = usageRows(text.stdout)
          else throw new Issue(failureType(text.stderr))
        }
        if (!rows.length) throw new Issue('quotaFormat')
        return { state: 'connected', rows }
      }
      const reason = failureType(command.stderr + command.stdout)
      // Only the official client owns token expiry and refresh. Never repeat a chat request.
      if (attempt === 0 && reason === 'auth' && await this.check(index) === 'connected') continue
      throw new Issue(reason)
    }
    throw new Issue('auth')
  }
  async start(action, request) {
    if (!['status','connect','reconnect','manual','disconnect','quota','orchestratorGet','orchestratorPost'].includes(action)) throw new Issue('failed')
    const prior = await selected(this.root, true)
    let { index, status } = await this.locate()
    this.signal.throwIfAborted()
    if (action === 'orchestratorGet' || action === 'orchestratorPost') {
      if (status !== 'connected') throw new Issue('auth')
      const output = await this.run(this.routes[index], ['models'], {
        signal: this.signal, env: baseEnv(this.root), ms: 25000,
      })
      return orchestrator(this.root, output, action === 'orchestratorPost' ? request ?? null : undefined, this.signal)
    }
    if (action === 'status') {
      if (status === 'connected') {
        await configure(this.root)
        await enable(this.root, index, true)
        return { state: 'connected' }
      }
      if (prior !== null) {
        await enable(this.root, prior, true, true)
        return { state: 'expired' }
      }
      return status === 'old' ? { state: 'off', notice: 'old' } : { state: 'off' }
    }
    if (action === 'disconnect') {
      if (index == null) throw new Issue('unavailable')
      if (status === 'connected') {
        const result = await this.run(this.routes[index], ['logout'], { signal: this.signal, ms: 25000 })
        if (result.code !== 0) throw new Issue(failureType(result.stderr))
        if (await this.check(index) !== 'off') throw new Issue('logout')
      }
      await enable(this.root, index, false)
      return { state:'off', notice:'disconnected' }
    }
    if (action === 'quota') {
      try {
        if (status !== 'connected') throw new Issue('auth')
        return await this.quota(index)
      } catch (error) {
        if (prior !== null && publicFailure(error) === 'auth') await enable(this.root, prior, true, true)
        throw error
      }
    }
    if (index === null) {
      this.emit({ phase: 'install' })
      index = await this.installer(this.root, this.signal)
      status = await this.check(index)
      if (!['off', 'connected'].includes(status)) throw new Issue('install')
    }
    this.emit({ phase: 'config' })
    await configure(this.root)
    this.signal.throwIfAborted()
    const renewed = status !== 'connected' || action === 'reconnect' || action === 'manual'
    if (renewed) {
      await this.login(index, action === 'manual')
    }
    this.signal.throwIfAborted()
    await enable(this.root, index, true, false, renewed)
    return { state:'connected', notice:'ready' }
  }
}

async function main() {
  const emit = event => process.stdout.write(JSON.stringify(event) + '\n')
  const session = new CliSession({ emit })
  const control = createInterface({ input: process.stdin, terminal: false, crlfDelay: Infinity })
  control.on('line', line => {
    if (line.length > 30000) return
    try { session.receive(JSON.parse(line)) } catch {}
  })
  control.on('close', () => session.cancel.abort())
  process.on('SIGTERM', () => session.cancel.abort())
  process.on('SIGHUP', () => session.cancel.abort())
  try {
    const action = process.argv[2]
    let request
    if (action === 'orchestratorPost') {
      request = await new Promise(resolve => {
        control.once('line', line => {
          try { resolve(line.length <= 512 ? JSON.parse(line) : null) } catch { resolve(null) }
        })
        control.once('close', () => resolve(null))
      })
    }
    emit({ done: true, ...await session.start(action, request) })
  }
  catch (error) { emit({ done: true, error: session.signal.aborted ? 'cancelled' : publicFailure(error) }) }
  finally { control.close(); process.stdin.destroy() }
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  process.umask(0o077)
  await main().catch(() => { process.exitCode = 1 })
}
