import assert from 'node:assert/strict';
import { mkdtemp, readFile, readdir, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as wait } from 'node:timers/promises';
import { test } from 'node:test';

for (const tree of ['agent-host', 'bridge/dsh-go-bridge']) {
  const base = new URL(`../${tree}/lib/`, import.meta.url);
  const vendor = await import(new URL('vendor/agent-backends/agent-backends.mjs', base));
  const { AgentHub } = await import(new URL('agents/hub.js', base));
  const { createAgentCommands } = await import(new URL('agents/commands.js', base));
  test(`${tree}: real bundled ACP adapter applies model and effort before the first Hive prompt`, async t => {
    const root = await mkdtemp(join(tmpdir(), 'hive-room-acp-wire-'));
    const script = join(root, 'local-acy.mjs'), wire = join(root, 'fixture-events.jsonl'), dataRoot = join(root, 'runtime');
    await writeFile(script, String.raw`
import assert from 'node:assert/strict';
import { appendFileSync } from 'node:fs';
import { createInterface } from 'node:readline';
if (process.argv.includes('--version')) { console.log('agy 1.5.32'); process.exit(0); }
const path = process.argv[2], sessionId = 'fake-' + process.pid;
let model = 'hydrogen', effort = 'medium';
const levels = () => model === 'hydrogen' ? ['low','medium'] : ['high','xhigh'];
const config = () => [
  { type:'select', id:'model', category:'model', currentValue:model,
    options:[{ value:'hydrogen', name:'Fixture Hydrogen' },{ value:'carbon', name:'Fixture Carbon' }] },
  { type:'select', id:'reasoning_effort', category:'thought_level', currentValue:effort,
    options:levels().map(value => ({ value, name:value })) },
];
const send = message => console.log(JSON.stringify({ jsonrpc:'2.0', ...message }));
for await (const line of createInterface({ input: process.stdin })) {
  const { id, method, params } = JSON.parse(line);
  const reply = result => send({ id, result });
  const record = extra => appendFileSync(path, JSON.stringify({ sessionId, method, model, effort, ...extra }) + '\n');
  if (method === 'initialize') {
    reply({ protocolVersion:1, agentCapabilities:{ promptCapabilities:{ image:false } } });
  } else if (method === 'session/new') {
    record({}); reply({ sessionId, configOptions:config() });
  } else if (method === 'session/set_config_option') {
    assert.equal(params.sessionId, sessionId);
    if (params.configId === 'model') {
      assert.ok(['hydrogen','carbon'].includes(params.value));
      model = params.value; effort = levels()[0];
    } else {
      assert.equal(params.configId, 'reasoning_effort');
      assert.ok(levels().includes(params.value));
      effort = params.value;
    }
    record({ configId:params.configId }); reply({ configOptions: config() });
  } else if (method === 'session/prompt') {
    assert.equal(params.sessionId, sessionId);
    record({ text:params.prompt[0].text });
    send({ method:'session/update', params:{ sessionId, update:{
      sessionUpdate:'agent_message_chunk', content:{ type:'text', text:'PASS' },
    } } });
    reply({ stopReason:'end_turn' });
  } else {
    assert.fail(method);
  }
}
`);
    const spec = vendor.ACP_PRESETS.find(row => row.key === 'agy');
    const hub = new AgentHub({ dataRoot, peers: [],
      load: async () => ({
        ...vendor,
        ACP_PRESETS: [{ ...spec, command: process.execPath, args: [script, wire], versionArgs: [script, '--version'] }],
        createAcpBackend(options) {
          const adapter = vendor.createAcpBackend(options);
          // Enrollment is deliberately synthetic. The real bundled adapter
          // still opens the subprocess, switches config, and sends the prompt.
          return options.key === 'agy' ? { ...adapter, detect: async () => ({ installed: true, auth: 'ok' }) } : adapter;
        },
      }),
    });
    t.after(async () => { await hub.dispose(); await rm(root, { recursive: true, force: true }); });
    const detected = await hub.list({ only: ['acp:agy'], cwd: root, locale: 'en' });
    const row = detected.find(item => item.id === 'acp:agy');
    assert.equal(row?.installed, true, JSON.stringify({ id: row?.id, installed: row?.installed, hint: row?.hint, auth: row?.auth }));
    const api = createAgentCommands(hub);
    const catalog = await api['room-model-catalog']({ id: 1, agent: 'acp:agy', cwd: root, model: 'carbon' });
    assert.deepEqual(catalog.reasoningByModel.carbon.map(row => row.id), ['high', 'xhigh']);
    const events = async () => (await readFile(wire, 'utf8')).trim().split('\n').map(JSON.parse);
    const afterDiscovery = await events();
    assert.deepEqual(afterDiscovery.map(row => row.method), ['session/new', 'session/set_config_option']);
    assert.equal(hub.liveSessions().length, 0);
    const prefsDir = join(dataRoot, 'backends', 'acp-agy');
    assert(!(await readdir(prefsDir).catch(() => [])).some(name => name.includes('settings')),
      'a probe is not persisted as a shared preference or a saved session setting');
    await api['room-open']({
      id: 2, cwd: root, text: 'First harmless room task.', agents: ['acp:agy'],
      memberModels: { 'acp:agy': { model: 'carbon', reasoningEffort: 'xhigh' } },
    });
    let rows = [];
    for (let i = 0; i < 200; i++) {
      rows = await events();
      if (rows.some(row => row.method === 'session/prompt')) break;
      await wait(15);
    }
    const first = rows.find(row => row.method === 'session/prompt');
    assert.ok(first, 'the room really started');
    assert.notEqual(first.sessionId, afterDiscovery[0].sessionId);
    assert.deepEqual(rows.filter(row => row.sessionId === first.sessionId).map(row => row.configId ?? row.method),
      ['session/new', 'model', 'reasoning_effort', 'session/prompt']);
    assert.deepEqual([first.model, first.effort], ['carbon', 'xhigh']);
    assert.match(first.text, /First harmless room task\./);
  });
}
