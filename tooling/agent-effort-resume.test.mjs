// ACP settings compatibility test: real installed host and vendor adapter,
// only the credential-free subprocess is a protocol fixture.
import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';

for (const subdir of ['agent-host', 'bridge/dsh-go-bridge']) {
  const base = new URL('../runtime/' + subdir + '/lib/', import.meta.url);
  const vendor = await import(new URL('vendor/agent-backends/agent-backends.mjs', base));
  const { AgentHub } = await import(new URL('agents/hub.js', base));
  const { createAgentCommands, runAgentCommand } = await import(new URL('agents/commands.js', base));
  test(subdir + ': same saved ACP session receives and restores the chosen thinking level', async t => {
    const root = mkdtempSync(join(tmpdir(), 'dsh-acp-level-'));
    const script = join(root, 'agy.mjs');
    const history = join(root, 'events.jsonl');
    const backendId = 'acp:agy';
    const key = backendId + '/saved-conversation';
    const hubs = [];
    t.after(async () => {
      await Promise.all(hubs.map(h => h.dispose()));
      rmSync(root, { recursive: true, force: true });
    });
    writeFileSync(script, String.raw`
import assert from 'node:assert/strict';
import { appendFileSync } from 'node:fs';
import { createInterface } from 'node:readline';
if (process.argv.includes('--version')) { console.log('agy 1.5.32'); process.exit(0); }
const history = process.argv[2];
let current = 'medium';
const config = () => [
  { type: 'select', id: 'model', category: 'model', currentValue: 'gemini-4-hydrogen',
    options: [{ value: 'gemini-4-hydrogen', name: 'Gemini 4 Hydrogen' }] },
  { type: 'select', id: 'reasoning_effort', category: 'thought_level', currentValue: current,
    options: ['low','medium','high','xhigh'].map(value => ({value, name:value})) },
];
for await (const line of createInterface({input:process.stdin})) {
  const { id, method, params } = JSON.parse(line);
  const send = result => console.log(JSON.stringify({ jsonrpc:'2.0', id, result }));
  const note = details => appendFileSync(history, JSON.stringify({ method, ...details }) + '\n');
  if (method === 'initialize') {
    send({ protocolVersion: 1, agentCapabilities: { sessionCapabilities: { resume: {} } } });
  } else if (method === 'session/resume') {
    assert.equal(params.sessionId, 'saved-conversation');
    note({ sessionId:params.sessionId });
    send({ sessionId:params.sessionId, configOptions:config() });
  } else if (method === 'session/set_config_option') {
    assert.equal(params.sessionId, 'saved-conversation');
    assert.equal(params.configId, 'reasoning_effort');
    assert.ok(['low','medium','high','xhigh'].includes(params.value));
    note({ sessionId:params.sessionId, value:params.value });
    current = params.value;
    send({ configOptions:config() });
  } else {
    // No unexpected prompt, tool, session/new or authentication is allowed.
    assert.fail(method);
  }
}
`);
    const agy = vendor.ACP_PRESETS.find(spec => spec.key === 'agy');
    const options = {
      dataRoot: join(root, 'data'),
      load: async () => ({
        ...vendor,
        ACP_PRESETS: [{ ...agy, command: process.execPath, args: [script, history], versionArgs: [script, '--version'] }],
      }),
    };
    const make = () => {
      const h = new AgentHub(options);
      hubs.push(h);
      return h;
    };
    const resume = hub => hub.start({ backendId, target: { kind: 'resume', sessionId: 'saved-conversation', cwd: root } });
    const original = make();
    assert.throws(() => original.attach(key, () => {}), { code:'not-live' });
    assert.equal(await resume(original), key);
    const set = effort => runAgentCommand(createAgentCommands(original), { id: 1, op: 'effort', key, effort });
    const replied = await set('low');
    assert.equal(replied.ok, true);
    const after = (await original.prepareAttachment(key))(() => {});
    assert.equal(after.capabilities.effort.current, 'low');
    after.detach();
    // In v2.4.0+ hub.js, effort=null on ACP is a safe no-op that preserves the explicit level.
    assert.equal((await set(null)).ok, true);
    const afterNull = (await original.prepareAttachment(key))(() => {});
    assert.equal(afterNull.capabilities.effort.current, 'low');
    afterNull.detach();
    await original.dispose();
    const following = make();
    assert.equal(await resume(following), key);
    const restored = (await following.prepareAttachment(key))(() => {});
    assert.equal(restored.capabilities.effort.current, 'low');
    restored.detach();
    const calls = readFileSync(history, 'utf8').trim().split('\n').map(JSON.parse);
    assert.deepEqual(calls.map(({method}) => method), [
      'session/resume','session/set_config_option','session/resume','session/set_config_option',
    ]);
    assert.ok(calls.every(row => row.sessionId === 'saved-conversation'));
  });

  test(subdir + ': ACP model switch updates effort levels and falls back to reasoning_effort id without category', async t => {
    const root = mkdtempSync(join(tmpdir(), 'dsh-acp-model-effort-'));
    const script = join(root, 'agy-model.mjs');
    const backendId = 'acp:agy';
    const key = backendId + '/model-switch';
    const hubs = [];
    t.after(async () => {
      await Promise.all(hubs.map(h => h.dispose()));
      rmSync(root, { recursive: true, force: true });
    });
    writeFileSync(script, String.raw`
import assert from 'node:assert/strict';
import { createInterface } from 'node:readline';
if (process.argv.includes('--version')) { console.log('agy 1.6.4'); process.exit(0); }
let model = 'gemini-helium';
let effort = 'medium';
const config = () => [
  { type: 'select', id: 'model', category: 'model', currentValue: model,
    options: [
      { value: 'gemini-helium', name: 'Gemini Helium' },
      { value: 'orchestrator-neon', name: 'Orchestrator (Neon)' },
    ] },
  ...(model === 'gemini-helium'
    ? [{ type: 'select', id: 'reasoning_effort', currentValue: effort,
        options: ['low', 'medium', 'high'].map(value => ({ value, name: value })) }]
    : []),
];
for await (const line of createInterface({ input: process.stdin })) {
  const { id, method, params } = JSON.parse(line);
  const send = result => console.log(JSON.stringify({ jsonrpc: '2.0', id, result }));
  if (method === 'initialize') {
    send({ protocolVersion: 1, agentCapabilities: { sessionCapabilities: { resume: {} } } });
  } else if (method === 'session/resume') {
    send({ sessionId: params.sessionId, configOptions: config() });
  } else if (method === 'session/set_config_option') {
    if (params.configId === 'model') {
      model = params.value;
      effort = model === 'gemini-helium' ? 'medium' : null;
    } else if (params.configId === 'reasoning_effort') {
      effort = params.value;
    } else {
      assert.fail('unexpected configId ' + params.configId);
    }
    send({ configOptions: config() });
  } else {
    assert.fail(method);
  }
}
`);
    const agy = vendor.ACP_PRESETS.find(spec => spec.key === 'agy');
    const hub = new AgentHub({
      dataRoot: join(root, 'data'),
      load: async () => ({
        ...vendor,
        ACP_PRESETS: [{ ...agy, command: process.execPath, args: [script], versionArgs: [script, '--version'] }],
      }),
    });
    hubs.push(hub);
    assert.equal(await hub.start({ backendId, target: { kind: 'resume', sessionId: 'model-switch', cwd: root } }), key);
    const seen = [];
    const attached = (await hub.prepareAttachment(key))(message => {
      if (Array.isArray(message?.events)) seen.push(...message.events);
    });
    assert.deepEqual(attached.capabilities.effort.levels.map(l => l.id), ['low', 'medium', 'high']);

    const toOrchestrator = await hub.setModel(key, 'orchestrator-neon');
    assert.deepEqual(toOrchestrator, { kind: 'switched', effort: null });
    assert.deepEqual(seen.findLast(e => e.type === 'effort.changed'), { type: 'effort.changed', effort: null, levels: [] });

    const backToHelium = await hub.setModel(key, 'gemini-helium');
    assert.deepEqual(backToHelium.kind, 'switched');
    assert.equal(backToHelium.effort.current, 'medium');
    assert.deepEqual(backToHelium.effort.levels.map(l => l.id), ['low', 'medium', 'high']);
    assert.deepEqual(seen.findLast(e => e.type === 'effort.changed').levels.map(l => l.id), ['low', 'medium', 'high']);
    attached.detach();
  });

  test(subdir + ': ACP accepts null category, missing option labels, and ignores empty resume snapshots', async t => {
    const root = mkdtempSync(join(tmpdir(), 'dsh-acp-compat-effort-'));
    const script = join(root, 'agy-compat.mjs');
    const backendId = 'acp:agy';
    const key = backendId + '/compat-effort';
    const hubs = [];
    t.after(async () => {
      await Promise.all(hubs.map(h => h.dispose()));
      rmSync(root, { recursive: true, force: true });
    });
    writeFileSync(script, String.raw`
import assert from 'node:assert/strict';
import { createInterface } from 'node:readline';
if (process.argv.includes('--version')) { console.log('agy 1.6.5'); process.exit(0); }
const config = [
  { type: 'select', id: 'model', category: 'model', currentValue: 'gemini-helium',
    options: [{ value: 'gemini-helium', name: 'Gemini Helium' }] },
  { type: 'select', id: 'thinking_level', category: null, currentValue: null,
    options: [{ value: 'low' }, 'medium', { value: 'xhigh', label: 'Extra' }] },
];
for await (const line of createInterface({ input: process.stdin })) {
  const { id, method, params } = JSON.parse(line);
  const send = result => console.log(JSON.stringify({ jsonrpc: '2.0', id, result }));
  if (method === 'initialize') {
    send({ protocolVersion: 1, agentCapabilities: { loadSession: true, sessionCapabilities: { resume: {} } } });
  } else if (method === 'session/load') {
    send({ sessionId: params.sessionId, configOptions: config });
  } else if (method === 'session/resume') {
    send({ sessionId: params.sessionId, configOptions: [] });
  } else {
    assert.fail(method);
  }
}
`);
    const agy = vendor.ACP_PRESETS.find(spec => spec.key === 'agy');
    const hub = new AgentHub({
      dataRoot: join(root, 'data'),
      load: async () => ({
        ...vendor,
        ACP_PRESETS: [{ ...agy, command: process.execPath, args: [script], versionArgs: [script, '--version'] }],
      }),
    });
    hubs.push(hub);
    assert.equal(await hub.start({ backendId, target: { kind: 'resume', sessionId: 'compat-effort', cwd: root } }), key);
    const attached = (await hub.prepareAttachment(key))(() => {});
    assert.equal(attached.capabilities.effort.current, null);
    assert.deepEqual(attached.capabilities.effort.levels, [
      { id: 'low', label: 'low' },
      { id: 'medium', label: 'medium' },
      { id: 'xhigh', label: 'Extra' },
    ]);
    attached.detach();
  });
}
