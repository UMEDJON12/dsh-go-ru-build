// Tests for official ACP Form Elicitation (`elicitation/create`, mode: "form")
// used by `/grill-me` and `ask_question` across agy/ACP clients and commands/hub.
import assert from 'node:assert/strict';
import { once, EventEmitter } from 'node:events';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { createAcpBackend } from '../agent-host/lib/vendor/agent-backends/agent-backends.mjs';
import { createAgentCommands, runAgentCommand } from '../agent-host/lib/agents/commands.js';

function peerAgent() {
  const send = message => console.log(JSON.stringify({ jsonrpc: '2.0', ...message }));
  const save = (key, data) => require('node:fs').writeFileSync(key, JSON.stringify(data));
  let prompt;
  const open = new Set();
  require('node:readline').createInterface({ input: process.stdin }).on('line', line => {
    const { id, method, params, error, result } = JSON.parse(line);
    if (method === 'initialize') {
      save('client', params.clientCapabilities);
      send({
        id,
        result: {
          protocolVersion: 1,
          agentCapabilities: { loadSession: true, sessionCapabilities: { resume: {} } },
        },
      });
    } else if (method === 'session/new') {
      send({
        id,
        result: {
          sessionId: 's-elicit',
          modes: {
            currentModeId: 'bypass',
            availableModes: [
              { id: 'default', name: 'Default' },
              { id: 'bypass', name: 'Bypass' },
            ],
          },
        },
      });
    } else if (method === 'session/prompt') {
      const payload = JSON.parse(params.prompt[0].text);
      if (payload.exitAfterAsk) {
        prompt = id;
        open.add('ask');
        send({ id: 'ask', method: 'elicitation/create', params: payload.exitAfterAsk });
        setTimeout(() => process.exit(1), 60);
        return;
      }
      prompt = id;
      for (const [reqId, item] of Object.entries(payload)) {
        open.add(reqId);
        if (item._permission) {
          send({ id: reqId, method: 'session/request_permission', params: item._permission });
        } else {
          send({ id: reqId, method: 'elicitation/create', params: item });
        }
      }
    } else if (open.delete(id)) {
      save(id, error ?? result);
      if (!open.size) send({ id: prompt, result: { stopReason: 'end_turn' } });
    }
  });
}

async function startPeer(t, { locale = 'ru' } = {}) {
  const cwd = mkdtempSync(join(tmpdir(), 'acp-elicit-'));
  const script = join(cwd, 'peer.cjs');
  writeFileSync(script, '(' + peerAgent.toString() + ')()');
  const backend = createAcpBackend({ key: 'agy', label: 'AgyFixture', command: process.execPath, args: [script] });
  const session = await backend.open(
    { kind: 'create', cwd },
    { cwd, dataDir: cwd, env: {}, debug() {}, warn() {}, locale: () => locale },
  );
  t.after(async () => {
    await session.dispose();
    rmSync(cwd, { recursive: true, force: true });
  });
  const bus = new EventEmitter();
  const events = [];
  session.subscribe(batch => {
    events.push(...batch);
    for (const event of batch) {
      if (event.type === 'question.request') bus.emit('ask', event.request);
      if (event.type === 'permission.request') bus.emit('perm', event.request);
      if (event.type === 'session.status' && event.status === 'idle') bus.emit('idle');
      if (event.type === 'session.status' && event.status === 'disposed') bus.emit('disposed');
    }
  });
  const read = key => JSON.parse(readFileSync(join(cwd, key), 'utf8'));
  const ask = async () => (await once(bus, 'ask'))[0];
  const perm = async () => (await once(bus, 'perm'))[0];
  const run = async requests => {
    const sent = await session.submit({ text: JSON.stringify(requests), clientMessageId: 'm1' }, 'turn');
    assert.equal(sent.accepted, true);
    await once(bus, 'idle');
  };
  return { cwd, session, questions: session.capabilities.questions, permissions: session.capabilities.permissions, events, ask, perm, read, run };
}

const form = (properties, required = [], message = 'Уточним требования') => ({
  sessionId: 's-elicit',
  mode: 'form',
  message,
  requestedSchema: { type: 'object', properties, required },
});

test('initialize advertises elicitation.form and keeps session/request_permission intact', { timeout: 10000 }, async t => {
  const { read, ask, perm, questions, permissions, run } = await startPeer(t);
  assert.deepEqual(read('client').elicitation, { form: {} });

  const waitingPerm = perm();
  const waitingAsk = ask();
  const done = run({
    p1: {
      _permission: {
        sessionId: 's-elicit',
        toolCall: { toolCallId: 'tc1', title: 'Run tool' },
        options: [{ kind: 'allow_once', optionId: 'yes', name: 'Allow once' }],
      },
    },
    q1: form({ ok: { type: 'boolean', title: 'Продолжить?' } }, ['ok']),
  });
  const permReq = await waitingPerm;
  const askReq = await waitingAsk;
  assert.equal(askReq.kind, 'acp-elicitation');
  assert.equal(askReq.message, 'Уточним требования');
  assert.deepEqual(askReq.questions[0].options.map(o => o.label), ['Да', 'Нет']);
  permissions.respond(permReq.requestId, { kind: 'allow-once' });
  questions.respond(askReq.requestId, { answers: [{ selected: ['Да'] }] });
  await done;
  assert.deepEqual(read('p1'), { outcome: { outcome: 'selected', optionId: 'yes' } });
  assert.deepEqual(read('q1'), { action: 'accept', content: { ok: true } });
});

test('non-adjacent *_other pairing, oneOf, anyOf, multi-question, required choice via *_other, and blank optional skip', { timeout: 10000 }, async t => {
  const { ask, questions, run, read } = await startPeer(t);
  const waiting = ask();
  const done = run({
    grill: form(
      {
        q1: {
          type: 'string',
          title: 'Где показывать карточку?',
          oneOf: [
            { const: 'docked', title: 'Над полем ввода', description: 'Встроенная карточка' },
            { const: 'stream', title: 'В потоке чата' },
          ],
        },
        q2: {
          type: 'array',
          title: 'Какие функции включить?',
          items: {
            anyOf: [
              { const: 'a11y', title: 'Доступность Jieshuo+' },
              { const: 'tests', title: 'Юнит-тесты' },
            ],
          },
        },
        // Non-adjacent *_other fields placed after q2
        q1_other: { type: 'string', title: 'Свой вариант расположения' },
        q2_other: { type: 'string', title: 'Другое' },
        notes: { type: 'string', title: 'Комментарий' },
      },
      ['q1', 'q2'],
    ),
  });
  const card = await waiting;
  assert.equal(card.kind, 'acp-elicitation');
  assert.equal(card.questions.length, 3);
  assert.equal(card.questions[0].fieldKey, 'q1');
  assert.equal(card.questions[0].hasOther, true);
  assert.equal(card.questions[0].otherTitle, 'Свой вариант расположения');
  assert.equal(card.questions[0].required, true);
  assert.equal(card.questions[0].hideCustomInput, false);
  assert.equal(card.questions[1].fieldKey, 'q2');
  assert.equal(card.questions[1].multiSelect, true);
  assert.equal(card.questions[1].hasOther, true);
  assert.equal(card.questions[2].fieldKey, 'notes');
  assert.equal(card.questions[2].required, false);
  assert.equal(card.questions[2].skipOptionLabel, 'Пропустить');

  // Answer required q1 purely through q1_other (must NOT re-ask!), pick both on q2 + custom, leave optional notes blank
  questions.respond(card.requestId, {
    answers: [
      { selected: [], custom: 'Поверх композера' },
      { selected: ['Доступность Jieshuo+', 'Юнит-тесты'], custom: 'Focus return' },
      { selected: [], custom: '' },
    ],
  });
  await done;
  assert.deepEqual(read('grill'), {
    action: 'accept',
    content: {
      q1_other: 'Поверх композера',
      q2: ['a11y', 'tests'],
      q2_other: 'Focus return',
    },
  });
});

test('explicit decline vs cancel actions and steer blocked while form is open', { timeout: 10000 }, async t => {
  const { session, ask, questions, run, read } = await startPeer(t);

  // Decline
  const first = ask();
  const done1 = run({ dec: form({ q1: { type: 'string', title: 'Имя' } }, ['q1']) });
  const card1 = await first;
  // Steer must be blocked while a form is awaiting user input
  const steerRes = await session.submit({ text: 'mid-turn steer', clientMessageId: 's1' }, 'steer');
  assert.equal(steerRes.accepted, false);
  assert.match(steerRes.reason, /^forms=/);
  questions.decline(card1.requestId);
  await done1;
  assert.deepEqual(read('dec'), { action: 'decline' });

  // Cancel
  const second = ask();
  const done2 = run({ can: form({ q1: { type: 'string', title: 'Имя' } }, ['q1']) });
  const card2 = await second;
  questions.cancel(card2.requestId);
  await done2;
  assert.deepEqual(read('can'), { action: 'cancel' });
});

test('auto-cancels pending form on session dispose and on unexpected agent exit', { timeout: 10000 }, async t => {
  // 1) Dispose while form open
  const peer1 = await startPeer(t);
  const w1 = peer1.ask();
  const sent1 = await peer1.session.submit(
    { text: JSON.stringify({ open1: form({ q: { type: 'string', title: 'Q' } }, ['q']) }), clientMessageId: 'm-disp' },
    'turn',
  );
  assert.equal(sent1.accepted, true);
  const req1 = await w1;
  await peer1.session.dispose();
  assert.ok(peer1.events.some(e => e.type === 'question.settled' && e.requestId === req1.requestId));

  // 2) Agent crashes while form open
  const peer2 = await startPeer(t);
  const w2 = peer2.ask();
  const disposed2 = once(
    {
      on: (ev, fn) => {
        peer2.session.subscribe(batch => {
          for (const e of batch) if (e.type === 'session.status' && e.status === 'disposed') fn();
        });
      },
      once: (ev, fn) => {
        const unsub = peer2.session.subscribe(batch => {
          for (const e of batch) {
            if (e.type === 'session.status' && e.status === 'disposed') {
              unsub();
              fn();
            }
          }
        });
      },
      removeListener() {},
    },
    'disposed',
  );
  const sent2 = await peer2.session.submit(
    {
      text: JSON.stringify({ exitAfterAsk: form({ q: { type: 'string', title: 'Q' } }, ['q']) }),
      clientMessageId: 'm-exit',
    },
    'turn',
  );
  assert.equal(sent2.accepted, true);
  const req2 = await w2;
  await disposed2;
  assert.ok(peer2.events.some(e => e.type === 'question.settled' && e.requestId === req2.requestId));
});

test('commands router forwards decline and cancel actions to hub.answerQuestion', async () => {
  const calls = [];
  const fakeHub = {
    answerQuestion(key, requestId, answers, action) {
      calls.push({ key, requestId, answers, action });
    },
  };
  const commands = createAgentCommands(fakeHub);
  await runAgentCommand(commands, { op: 'question', key: 'k1', requestId: 'r1', answers: null, action: 'decline' });
  await runAgentCommand(commands, { op: 'question', key: 'k1', requestId: 'r2', answers: null, action: 'cancel' });
  await runAgentCommand(commands, { op: 'question', key: 'k1', requestId: 'r3', answers: null });
  await runAgentCommand(commands, { op: 'question', key: 'k1', requestId: 'r4', answers: { answers: [{ selected: ['A'] }] } });
  assert.deepEqual(calls, [
    { key: 'k1', requestId: 'r1', answers: null, action: 'decline' },
    { key: 'k1', requestId: 'r2', answers: null, action: 'cancel' },
    { key: 'k1', requestId: 'r3', answers: null, action: undefined },
    { key: 'k1', requestId: 'r4', answers: { answers: [{ selected: ['A'] }] }, action: undefined },
  ]);
  const badRes = await runAgentCommand(commands, { op: 'question', key: 'k1', requestId: 'r5', answers: null, action: 'bogus' });
  assert.equal(badRes.ok, false);
  assert.match(String(badRes.error?.message ?? badRes.error ?? ''), /action must be cancel or decline/);
});
