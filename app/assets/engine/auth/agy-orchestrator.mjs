// SPDX-License-Identifier: AGPL-3.0-only
import { join } from 'node:path'
import { atomicUpdate, failureType, Issue, readSmall, safeDir } from './agy-core.mjs'
import { isUnauthenticatedModelsFallback, parseModelsOutput } from './dsh-agy-link.mjs'

const roles = ['planner', 'executor']
const defaults = { planner: 'gemini-4-neon-medium', executor: 'gemini-helium-high' }

// agy 1.6.1 prints two columns without role flags. Prefer explicit roles when provided.
function catalog({ code, stdout, stderr }) {
  if (isUnauthenticatedModelsFallback(stdout, stderr)) throw new Issue('auth')
  if (code !== 0) throw new Issue(failureType(stderr + stdout))
  const text = stdout.replace(/\x1b\[[0-9;]*m/g, '')
  const flags = new Map()
  if (/^\s*[[{]/.test(text)) {
    const data = JSON.parse(text)
    for (const item of (Array.isArray(data) ? data : data.models ?? [])) {
      if (Array.isArray(item?.roles)) flags.set(item.slug ?? item.id, item.roles)
    }
  }
  const rows = []
  for (const { slug, label } of parseModelsOutput(text)) {
    const match = /^([a-z0-9][a-z0-9._-]{1,118})-(low|medium|high|xhigh)$/.exec(slug)
    if (!match || slug.includes('orchestrator')) continue
    const base = match[1]
    const declared = flags.get(slug)
    const planner = declared ? declared.includes('planner') : /^(gemini-(\d+-)?(neon|carbon)|claude-opus-[\d.-]+)$/.test(base)
    const executor = declared ? declared.includes('executor') : /^(gemini-(\d+-)?(neon|helium|hydrogen)|claude-sonnet-[\d.-]+)$/.test(base)
    const name = label.replace(/\s*\((low|medium|high|xhigh)\)$/i, '').trim()
    if (!(planner || executor) || !/^[\p{L}\p{N} ._()+-]{1,120}$/u.test(label) || !/^[\p{L}\p{N} ._()+-]{1,90}$/u.test(name)) continue
    rows.push({ slug, label, name: label === slug ? base : name, planner, executor })
  }
  if (!roles.every(role => rows.some(row => row[role]))) throw new Issue('catalog')
  return rows
}

export async function orchestrator(root, output, request, signal) {
  const entries = catalog(output)
  const rows = entries.map(({ slug, name, planner, executor }) => ({ slug, name, planner, executor }))
  const file = join(await safeDir(root, '.gemini/antigravity-cli'), 'settings.json')
  const before = await readSmall(file)
  let settings
  try { settings = JSON.parse(before ?? '{}') } catch { throw new Issue('settings') }
  if (!settings || typeof settings !== 'object' || Array.isArray(settings)) throw new Issue('settings')
  if (settings.orchestrator != null && (typeof settings.orchestrator !== 'object' || Array.isArray(settings.orchestrator))) {
    throw new Issue('settings')
  }
  const previous = settings.orchestrator ?? {}
  const response = { state: 'connected', rows }
  const saved = {}
  for (const role of roles) {
    const options = entries.filter(row => row[role])
    if (request === undefined) {
      const raw = previous[role]
      const target = raw === undefined || raw === '' ? defaults[role] : raw
      // Accept both exact labels (required by agy v1.6.1) and legacy slugs.
      const matched = typeof target === 'string'
        ? options.find(row => row.label === target || row.slug === target)
        : undefined
      if (matched) response[role] = matched.slug
      else {
        response.unavailable = true
        response[role] = (options.find(row => row.slug === defaults[role]) ??
          options.find(row => row.slug.endsWith('-medium')) ?? options[0]).slug
      }
    } else {
      const target = request?.[role]
      const matched = typeof target === 'string'
        ? options.find(row => row.slug === target || row.label === target)
        : undefined
      if (!matched) throw new Issue('input')
      // Return slugs on the wire for protocol validation; save exact labels for agy.
      response[role] = matched.slug
      saved[role] = matched.label
    }
  }
  if (Buffer.byteLength(JSON.stringify(response)) > 16000) throw new Issue('catalog')
  if (request !== undefined) {
    settings.orchestrator = { ...previous, planner: saved.planner, executor: saved.executor }
    const after = JSON.stringify(settings, null, 2) + '\n'
    if (Buffer.byteLength(after) > 262144) throw new Issue('settings')
    signal?.throwIfAborted()
    await atomicUpdate(file, before, after)
  }
  return response
}
