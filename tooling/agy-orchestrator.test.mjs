// SPDX-License-Identifier: AGPL-3.0-only
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { mkdtemp, mkdir, readFile, writeFile, readdir, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { CliSession } from '../app/assets/engine/auth/agy-control.mjs'

async function fixture(t) {
  const root = await mkdtemp(join(tmpdir(), 'agy-pair-'))
  t.after(() => rm(root, { recursive:true, force:true }))
  const dir = join(root, '.gemini/antigravity-cli')
  await mkdir(dir, {recursive:true})
  const file = join(dir, 'settings.json')
  const models = [
    'gemini-4-neon-medium\tGemini Neon (Medium)',
    'gemini-4-neon-xhigh\tGemini Neon (XHigh)',
    'gemini-helium-high\tGemini Helium (High)',
    'gemini-4-carbon-medium\tGemini Carbon (Medium)',
    'claude-sonnet-5-5-low\tClaude Sonnet 5.5 (Low)',
    'gemini-pro-orchestrator\tOrchestrator (Carbon)',
  ]
  const session = new CliSession({
    root, routes: ['agy'], binary: async path => path === 'agy',
    run: async (_, args) => ({
      code:0, stderr:'', stdout:args[0] === 'models' ? models.join('\n') : '--status --no-browser',
    }),
  })
  return { dir, file, models, get: () => session.start('orchestratorGet'),
    post: pair => session.start('orchestratorPost', pair) }
}

const pair = { planner:'gemini-4-carbon-medium', executor:'claude-sonnet-5-5-low' }

test('get defaults without writing, save exact labels, preserve all other settings', async t => {
  const {dir, file, get, post} = await fixture(t)
  const result = await get()
  assert.equal(result.planner, 'gemini-4-neon-medium')
  assert.equal(result.executor, 'gemini-helium-high')
  assert.equal(result.rows.length, 5)
  assert.deepEqual(await readdir(dir), [])
  const settings = {trustedWorkspaces:['/example'], other:{value:true}, orchestrator:{extra:12}}
  await writeFile(file, JSON.stringify(settings))
  const saved = await post(pair)
  assert.equal(JSON.stringify(saved).includes('/example'), false)
  assert.equal(saved.planner, 'gemini-4-carbon-medium')
  assert.equal(saved.executor, 'claude-sonnet-5-5-low')
  for (const row of saved.rows) {
    assert.deepEqual(Object.keys(row), ['slug', 'name', 'planner', 'executor'])
  }
  assert.deepEqual(JSON.parse(await readFile(file)), {
    ...settings,
    orchestrator: { extra: 12, planner: 'Gemini Carbon (Medium)', executor: 'Claude Sonnet 5.5 (Low)' },
  })
  assert.deepEqual(await get(), saved)
  assert.deepEqual(await readdir(dir), ['settings.json'])
})

test('read legacy slugs without rewriting, save XHigh exact label, treat empty strings as defaults', async t => {
  const { file, get, post } = await fixture(t)
  const legacyText = JSON.stringify({
    orchestrator: { planner: 'gemini-4-neon-xhigh', executor: 'claude-sonnet-5-5-low' },
  })
  await writeFile(file, legacyText)
  const loaded = await get()
  assert.equal(loaded.planner, 'gemini-4-neon-xhigh')
  assert.equal(loaded.executor, 'claude-sonnet-5-5-low')
  assert.equal(loaded.unavailable, undefined)
  assert.equal(await readFile(file, 'utf8'), legacyText)

  await post({ planner: 'gemini-4-neon-xhigh', executor: 'claude-sonnet-5-5-low' })
  assert.deepEqual(JSON.parse(await readFile(file)), {
    orchestrator: { planner: 'Gemini Neon (XHigh)', executor: 'Claude Sonnet 5.5 (Low)' },
  })

  await writeFile(file, JSON.stringify({ orchestrator: { planner: '', executor: '' } }))
  const defaults = await get()
  assert.equal(defaults.planner, 'gemini-4-neon-medium')
  assert.equal(defaults.executor, 'gemini-helium-high')
  assert.equal(defaults.unavailable, undefined)
})

test('reject wrong roles, missing levels, incomplete requests and stale catalog', async t => {
  const { dir, models, get, post } = await fixture(t)
  await get()
  for (const invalid of [undefined, {}, {...pair, planner:'gemini-4-carbon-xhigh'},
    {...pair, executor:pair.planner}, {...pair, planner:pair.executor}]) {
    await assert.rejects(post(invalid), {id:'input'})
  }
  models.splice(3,1)
  await assert.rejects(post(pair), {id:'input'})
  assert.deepEqual(await readdir(dir), [])
})

test('malformed settings are never overwritten', async t => {
  const {file, post} = await fixture(t)
  for (const text of ['{', '[]', 'null']) {
    await writeFile(file, text)
    await assert.rejects(post(pair), {id:'settings'})
    assert.equal(await readFile(file, 'utf8'), text)
  }
})

test('explicit future planner, no invented efforts', async t => {
  const {file, models, post} = await fixture(t)
  models.splice(0, models.length, JSON.stringify({models:[
    {slug:'future-v2-low', label:'Future (Low)', roles:['planner']},
    {slug:pair.executor, label:'Sonnet (Low)', roles:['executor']},
  ]}))
  const saved = await post({...pair, planner:'future-v2-low'})
  assert.equal(saved.planner, 'future-v2-low')
  assert.equal(saved.rows[0].executor, false)
  assert.deepEqual(JSON.parse(await readFile(file)), {
    orchestrator: { planner: 'Future (Low)', executor: 'Sonnet (Low)' },
  })
})
