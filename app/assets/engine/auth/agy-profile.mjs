// SPDX-License-Identifier: AGPL-3.0-only
// DSH Go profile overlay. Installed together with AppAuth, independently
// registered as dsh-agy-link-ru, not a Remote sign-in/credential service.
import { createRequire } from 'node:module'
import { pathToFileURL } from 'node:url'
import { registerAgyProvider } from './agy-adapter.mjs'
import { exposeAndroidAgy } from './agy-core.mjs'

const guest = '/opt/dsh/node_modules/@deepseek-ai/dsh/lib/bin.js'
async function resolveHost() {
  for (const anchor of [process.argv[1],guest]) {
    try {
      const file = createRequire(anchor).resolve('@deepseek-ai/dsh-llm')
      return await import(pathToFileURL(file))
    } catch {}
  }
  throw new Error('DSH LLM service unavailable')
}

export default function dshAgyLink(ctx) {
  ctx.inject(['llm'], async owner => {
    let alive = true, dispose
    owner.effect(() => () => { alive = false; dispose?.() }, 'dsh-agy-link-ru: Google Antigravity')
    const { LlmAdapter,LlmError,resolveRetryPolicy } = await resolveHost()
    if (alive) await exposeAndroidAgy()
    if (alive) dispose = registerAgyProvider({llm:owner.llm,LlmAdapter,LlmError,resolveRetryPolicy,
      getAttachments:()=>owner.get('attachments')})
  })
}
