import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as wait } from 'node:timers/promises';
import { test } from 'node:test';
import { AgentHub } from '../bridge/dsh-go-bridge/lib/agents/hub.js';
import { mountDshPeer } from '../bridge/dsh-go-bridge/lib/agents/dsh-peer.js';
import { createAgentCommands } from '../bridge/dsh-go-bridge/lib/agents/commands.js';
import { applyNativeModelChoice, nativeModelCatalog, readMemberModels } from '../bridge/dsh-go-bridge/lib/agents/room-models.js';
import { RoomLog } from '../bridge/dsh-go-bridge/lib/hive/room.js';

const labels = values => values.map(id => ({ id, label: id }));
const fixtureData = {
  codex: { 'codex-luna': ['low'], 'codex-sol': ['medium', 'high'] },
  'acp:agy': { 'gemini-hydrogen': ['low', 'xhigh'], 'gemini-carbon': ['medium', 'high'] },
};
const firstModel = { codex: 'codex-luna', 'acp:agy': 'gemini-hydrogen' };

async function until(check) {
  for (let attempt = 0; attempt < 150; attempt++) {
    const value = check();
    if (value) return value;
    await wait(20);
  }
  assert.fail('expected the simulated local turn to complete');
}

async function fixture(t) {
  const root = await mkdtemp(join(tmpdir(), 'hive-models-'));
  const history = [], native = [], dshAgents = new Map(), listeners = new Map();
  let serial = 0, hub;
  const dshPick = { provider: 'fixture-a', model: 'host-model', reasoningEffort: 'low' };
  const callbacks = (name, ...args) => listeners.get(name)?.(...args);
  const bridge = mountDshPeer({
    on(name, listener) { listeners.set(name, listener); },
    get(name) {
      if (name === 'agents') return { get: id => dshAgents.get(id), list: () => [...dshAgents.values()] };
      if (name === 'sessionController') return {
        async create({ cwd }) {
          const sessionId = String(++serial);
          const session = { id: sessionId, header: { cwd, origin: 'user' } };
          let selection = dshPick;
          dshAgents.set(sessionId, {
            id: sessionId, session, status: 'idle',
            ctx: { plugin: () => ({ dispose() {} }) },
            model: { current: () => selection, select: value => { selection = value; } },
            runMaintenance: op => op(new AbortController().signal),
          });
          return { sessionId };
        },
        resolveAgent: async id => ({ agent: dshAgents.get(id) }),
        async prompt({ sessionId, requestId, content }) {
          const agent = dshAgents.get(sessionId);
          agent.status = 'running';
          history.push({ who: 'dsh', ...agent.model.current(), content, id: sessionId });
          setImmediate(() => {
            callbacks('session/event', agent.session, { type: 'turn/start' });
            callbacks('session/event', agent.session, { type: 'user/message', data: { source: { kind: 'user', rpcId: requestId } } });
            agent.status = 'idle';
            callbacks('session/event', agent.session, { type: 'turn/end', data: { reason: { kind: 'completed' } } });
            callbacks('agent/status', { agent, status: 'idle' });
          });
          return { accepted: true };
        },
      };
      if (name === 'modelController') return { catalog: async () => ({
        routableProviders: ['fixture-a', 'fixture-b'], default: dshPick,
        groups: ['fixture-a', 'fixture-b', 'disabled'].map(id => ({
          id, models: [{ id: 'host-model', name: `Host model (${id})`, reasoning: {
            efforts: ['low', 'high'].map(id => ({ id, name: id })),
          } }],
        })),
      }) };
      if (name === 'llm') return { resolveCallConfig: async selection => assert.notEqual(selection.provider, 'disabled') };
      return undefined;
    },
  }, { getPeers: () => hub.peers, wanted: () => true, peerDefaults: () => hub.peerDefaults });
  function fakeBackend(id) {
    return { id, descriptor: { label: id }, detect: async () => ({ installed: true, auth: 'ok' }),
      async open(target, host) {
        const data = fixtureData[id];
        let model = firstModel[id], effort = data[model][0], mode = 'default';
        const events = new Set(), emit = (...records) => { for (const listener of events) listener(records); };
        const session = {
          ref: { sessionId: target.sessionId ?? String(++serial), backendId: id },
          cwd: target.cwd, status: 'idle', host, disposed: false,
          capabilities: {
            models: {
              list: async () => labels(Object.keys(data)),
              current: () => ({ model }),
              async set({ model: selected }) {
                if (!Object.hasOwn(data, selected)) return { kind: 'refused', reason: 'mock hidden' };
                model = selected; effort = data[selected][0];
                emit({ type: 'model.changed', model });
                return { kind: 'switched' };
              },
            },
            effort: {
              levels: () => labels(data[model]),
              ...(id === 'codex' ? { forModel: ref => ({ levels: labels(data[ref.model] ?? []) }) } : {}),
              current: () => effort,
              async set(next) {
                if (!data[model].includes(next)) throw Error('provider refused mock level');
                effort = next;
              },
            },
            modes: {
              list: () => labels(['default', 'read-only', 'dont-ask']),
              current: () => mode,
              async set(value) { mode = value; },
            },
          },
          history: async () => [],
          subscribe(fn) { events.add(fn); return () => events.delete(fn); },
          async submit(input) {
            assert.equal(Boolean(host.hiveProbe), false, 'catalog discovery must never prompt');
            const turn = history.length + 1;
            session.status = 'running';
            history.push({ who: id, model, reasoningEffort: effort, mode, id: session.ref.sessionId, input });
            setImmediate(() => {
              emit({ type: 'turn.start', turn, origin: 'user', time: turn }, { type: 'user.message', id: input.clientMessageId });
              session.status = 'idle';
              emit({ type: 'turn.end', turn, reason: { kind: 'completed' }, time: turn + 1 },
                { type: 'session.status', status: 'idle' });
            });
            return { accepted: true };
          },
          async dispose() { session.status = 'disposed'; session.disposed = true; },
        };
        native.push(session);
        return session;
      } };
  }
  hub = new AgentHub({ dataRoot: root, peers: [bridge.driver],
    load: async () => ({
      claudeBackend: { id: 'claude', descriptor: { label: 'Claude' }, detect: async () => ({ installed: false }) },
      codexBackend: fakeBackend('codex'), ACP_PRESETS: [{ key: 'agy' }], createAcpBackend: ({ key }) => fakeBackend(`acp:${key}`),
    }),
  });
  bridge.use(hub.peers);
  t.after(async () => { await hub.dispose(); await rm(root, { recursive: true, force: true }); });
  const commands = createAgentCommands(hub);
  await hub.list({ only: ['codex', 'acp:agy'] });
  const log = id => {
    const result = new RoomLog('observed');
    for (const [, body] of hub.rooms.feedOf(`t/${id}`).entries.values()) result.know(body);
    return result;
  };
  return { hub, root, commands, history, native, log };
}

test('actual Hive catalog channel shows options per ready agent and safe per-model dynamic ACP levels', async t => {
  const f = await fixture(t);
  const menu = request => f.commands['room-model-catalog']({ id: 1, ...request });
  const codex = await menu({ agent: 'codex', cwd: '/tmp' });
  assert.deepEqual(codex.models.map(each => each.id), ['codex-luna', 'codex-sol']);
  assert.deepEqual(codex.reasoningByModel['codex-sol'].map(each => each.id), ['medium', 'high']);
  const agy = await menu({ agent: 'acp:agy', cwd: '/tmp' });
  assert.deepEqual(agy.defaultReasoning.map(each => each.id), ['low', 'xhigh']);
  assert.equal(Object.hasOwn(agy.reasoningByModel, 'gemini-carbon'), false, 'no invented levels for a different ACP model');
  const carbon = await menu({ agent: 'acp:agy', cwd: '/tmp', model: 'gemini-carbon' });
  assert.deepEqual(carbon.reasoningByModel['gemini-carbon'].map(each => each.id), ['medium', 'high']);
  const dsh = await menu({ agent: 'dsh', cwd: '/tmp' });
  assert.deepEqual(dsh.models.map(each => JSON.parse(each.id)[0]), ['fixture-a', 'fixture-b']);
  assert.equal(f.history.length, 0);
  assert.equal(f.hub.liveSessions().length, 0);
  assert(f.native.every(session => session.host.hiveProbe && session.disposed));
  await assert.rejects(menu({ agent: 'unregistered' }), { code: 'room-model-unsupported' });
});

test('actual room-open → first provider calls: independent explicit model, effort and mode; later edit is seat-local', async t => {
  const f = await fixture(t);
  const { room } = await f.commands['room-open']({
    text: 'Only answer which test color is blue.',
    cwd: '/tmp',
    agents: ['codex', 'acp:agy', 'dsh'],
    modes: { codex: 'read-only', 'acp:agy': 'dont-ask' },
    memberModels: {
      codex: { model: 'codex-sol', reasoningEffort: 'medium' },
      'acp:agy': { model: 'gemini-hydrogen', reasoningEffort: 'low' },
      dsh: { model: JSON.stringify(['fixture-b', 'host-model']), reasoningEffort: 'high' },
    },
    first: ['codex', 'acp:agy', 'dsh'],
  });
  await until(() => new Set(f.history.map(item => item.who)).size === 3);
  const actual = who => f.history.find(item => item.who === who);
  assert.deepEqual([actual('codex').model, actual('codex').reasoningEffort, actual('codex').mode], ['codex-sol', 'medium', 'read-only']);
  assert.deepEqual([actual('acp:agy').model, actual('acp:agy').reasoningEffort, actual('acp:agy').mode], ['gemini-hydrogen', 'low', 'dont-ask']);
  assert.deepEqual([actual('dsh').provider, actual('dsh').model, actual('dsh').reasoningEffort], ['fixture-b', 'host-model', 'high']);
  assert.equal(f.log(room).all().filter(record => record.seatModelActual).length, 3);
  assert.deepEqual(f.log(room).seats().get('codex').modelChoice, { model: 'codex-sol', reasoningEffort: 'medium' });
  await wait(30);
  await f.commands['room-seat-model']({ room, seat: 'codex', choice: { model: 'codex-sol', reasoningEffort: 'high' } });
  await f.commands['room-say']({ room, to: 'codex', text: 'The next harmless color test.' });
  await until(() => f.history.filter(item => item.who === 'codex').length === 2);
  const later = f.history.filter(item => item.who === 'codex').at(-1);
  assert.deepEqual([later.id, later.model, later.reasoningEffort, later.mode], [actual('codex').id, 'codex-sol', 'high', 'read-only']);
  assert.equal(f.history.filter(item => item.who === 'acp:agy').length, 1);
  assert.deepEqual(f.log(room).seats().get('agy').modelChoice, { model: 'gemini-hydrogen', reasoningEffort: 'low' });
  await wait(30);
  await f.commands['room-seat-model']({ room, seat: 'codex', choice: { model: 'codex-sol', reasoningEffort: null } });
  assert.equal(f.log(room).all().findLast(record => record.seatModelActual?.seat === 'codex').seatModelActual.reasoningEffort, 'medium',
    'reset restores this model’s default instead of silently retaining the explicit high');
});

test('unchanged choices omit room overrides and retain each driver default; invalid/missing model does not prompt that seat', async t => {
  const f = await fixture(t);
  await f.hub.keepPeerDefaults({ codex: { model: 'codex-sol', effort: 'medium' } });
  const stock = await f.commands['room-open']({
    text: 'Test set one: choose a color.', cwd: '/tmp', agents: ['codex', 'acp:agy', 'dsh'], first: ['codex', 'acp:agy', 'dsh'],
    memberModels: { dsh: { model: null, reasoningEffort: null } },
  });
  await until(() => new Set(f.history.map(item => item.who)).size === 3);
  assert.deepEqual(f.history.find(row => row.who === 'codex').model, 'codex-sol');
  assert.deepEqual(f.history.find(row => row.who === 'acp:agy').model, 'gemini-hydrogen');
  assert.equal(f.history.find(row => row.who === 'dsh').provider, 'fixture-a');
  assert([...f.log(stock.room).seats().values()].every(seat => !seat.modelChoice));
  await assert.rejects(f.commands['room-open']({
    text: 'Nothing should run.', cwd: '/tmp', agents: ['codex'], memberModels: { codex: { mode: 'ignore permissions' } },
  }), { code: 'bad-request' });
  const failed = await f.commands['room-open']({
    text: 'Nothing should reach unsupported model.', cwd: '/tmp', agents: ['codex'],
    memberModels: { codex: { model: 'retired-model' } },
  });
  await until(() => f.log(failed.room).all().some(record => record.trouble));
  assert.equal(f.history.length, 3);
  assert.throws(() => readMemberModels({ another: { model: 'x' } }, ['codex']), { code: 'bad-request' });
});

test('invalid level for a new model is refused and the exact previous model+depth is restored', async () => {
  let selected = 'old', effort = 'medium';
  const session = { capabilities: {
    models: {
      list: async () => labels(['old', 'new']),
      current: () => ({ model: selected }),
      set: async ({ model }) => { selected = model; effort = model === 'old' ? 'low' : 'xhigh'; return { kind: 'switched' }; },
    },
    effort: { levels: () => labels(selected === 'old' ? ['low', 'medium'] : ['xhigh']),
      current: () => effort, set: async id => { effort = id; } },
  } };
  const choices = await nativeModelCatalog(session);
  assert.equal(Object.hasOwn(choices.reasoningByModel, 'new'), false);
  await assert.rejects(applyNativeModelChoice(session, { model: 'new', reasoningEffort: 'low' }), { code: 'room-model-unavailable' });
  assert.deepEqual([selected, effort], ['old', 'medium']);
});

test('renaming a member keeps its reasoning choice and the first task attachment', async t => {
  const f = await fixture(t);
  const choice = { model: 'codex-sol', reasoningEffort: 'medium' };
  const { room } = await f.commands['room-open']({
    agents: ['codex'], cwd: f.root, text: 'Read the test note.',
    memberModels: { codex: choice },
    files: [{ name: 'notes.txt', mediaType: 'text/plain', data: Buffer.from('test').toString('base64') }],
  });
  await until(() => f.history.some(item => item.who === 'codex'));
  await f.commands['room-seat-rename']({ room, seat: 'codex', name: 'Редактор' });
  const log = f.log(room), member = log.seats().get('codex');
  assert.equal(member.name, 'Редактор');
  assert.deepEqual(member.modelChoice, choice);
  assert.equal(log.all().find(record => record.start).files[0].name, 'notes.txt');
});

test('two instances of the same backend retain independent choices and opening files', async t => {
  const f = await fixture(t);
  const choices = ['medium', 'high'].map(reasoningEffort => ({ model: 'codex-sol', reasoningEffort }));
  const { room } = await f.commands['room-open']({
    text: 'Read this note.', cwd: f.root,
    members: choices.map((modelChoice, i) => ({ agent: 'codex', name: 'Editor ' + i, modelChoice, first: true })),
    files: [{ name: 'note.txt', mediaType: 'text/plain', data: Buffer.from('test').toString('base64') }],
  });
  await until(() => f.history.filter(item => item.who === 'codex').length === 2);
  assert.deepEqual([...f.log(room).seats().values()].map(s => s.modelChoice), choices);
  assert.deepEqual(f.history.map(item => item.reasoningEffort).sort(), ['high', 'medium']);
  assert.equal(f.log(room).all().find(record => record.start).files[0].name, 'note.txt');
});
