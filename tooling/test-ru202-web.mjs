// Run against an unpacked copy of this release's exact DSH engine.
// node tooling/test-ru202-web.mjs /path/to/opt/dsh (requires Node 24)
import {readFileSync} from 'node:fs'
import {join} from 'node:path'
import {runInNewContext} from 'node:vm'
import {stripTypeScriptTypes} from 'node:module'
import assert from 'node:assert/strict'
import test from 'node:test'

const root = join(process.argv[2], 'node_modules/@deepseek-ai/dsh-client-locale/src/client')
const parseLocaleBootstrap = runInNewContext(stripTypeScriptTypes(
  readFileSync(join(root,'bootstrap.ts'),'utf8').replace('export function','function')) + '\nparseLocaleBootstrap')
const ts = readFileSync(join(root,'index.ts'),'utf8')
const methods = ['localeKey','resolveInitialLocale','detectBrowserLocale'].map(name => {
  const start=ts.indexOf('function '+name+'(')
  assert(start >= 0)
  return ts.slice(start, ts.indexOf('\n}',start)+2)
}).join('\n')
const runtime = stripTypeScriptTypes(methods)
const kt = readFileSync(new URL('../app/android/app/src/main/kotlin/io/github/ccch1mneyyy/dsh_app/islands/RussianDshWeb.kt',import.meta.url),'utf8')
const preload = kt.match(/START_SCRIPT = """([\s\S]+?)"""/)[1]

test('Russian DSH Web follows the app even with an English browser; no preference write', async ()=>{
  const window = {}
  window.top = window
  const env = {window,navigator:{languages:['en-US'],language:'en'},locales:[{id:'en'},{id:'zh'},{id:'ru'}]}
  runInNewContext(runtime+'\n'+preload, env)
  const bridge = window.__DSH_LOCALE__
  assert.equal(runInNewContext('resolveInitialLocale(locales)',env),'en')
  const config = parseLocaleBootstrap(await bridge.read())
  env.languages = config.languages
  assert.equal(runInNewContext('resolveInitialLocale(locales,languages)',env),'ru')
  bridge.onChange('en')
  assert.equal(parseLocaleBootstrap(await bridge.read()).preference,null)
})
test('Do not replace an existing language bridge or affect an iframe',()=>{
  const existing = {onChange:()=>{}}
  const window = {__DSH_LOCALE__:existing}
  window.top = window
  runInNewContext(preload,{window})
  assert.equal(window.__DSH_LOCALE__,existing)
  const frame = {top:window}
  runInNewContext(preload,{window:frame})
  assert.equal(frame.__DSH_LOCALE__,undefined)
})
