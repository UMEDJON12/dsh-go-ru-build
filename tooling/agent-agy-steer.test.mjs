// Mid-turn steering tests for acp:agy across both agent-host and bridge hubs.
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';

const waitFor = async (predicate, label, timeoutMs = 4000) => {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (predicate()) return;
    await new Promise(resolve => setTimeout(resolve, 15));
  }
  throw new Error(`Timed out waiting for: ${label}`);
};

const scriptSource = String.raw`
import { createInterface } from 'node:readline';

const mode = process.argv[2] ?? 'steer';
if (process.argv.includes('--version')) {
  console.log('agy 1.6.5');
  process.exit(0);
}

const pending = [];
let promptCount = 0;
let permAnswered = false;

const send = obj => process.stdout.write(JSON.stringify({ jsonrpc: '2.0', ...obj }) + '\n');
const update = (sessionId, text) => send({
  method: 'session/update',
  params: { sessionId, update: { sessionUpdate: 'agent_message_chunk', content: { type: 'text', text } } },
});

for await (const line of createInterface({ input: process.stdin })) {
  const msg = JSON.parse(line);
  const { id, method, params } = msg;

  if (id !== undefined && !method) {
    if (msg.result?.outcome && !permAnswered) {
      permAnswered = true;
      const p1 = pending.shift();
      if (p1) {
        update(p1.sessionId, 'done-after-perm');
        send({ id: p1.id, result: { stopReason: 'end_turn' } });
      }
    }
    continue;
  }

  if (method === 'initialize') {
    send({ id, result: { protocolVersion: 1, agentCapabilities: { sessionCapabilities: { resume: {} } } } });
  } else if (method === 'session/new') {
    send({
      id,
      result: {
        sessionId: 'steer-test',
        configOptions: [{
          type: 'select', id: 'model', category: 'model', currentValue: 'gemini-helium',
          options: [{ value: 'gemini-helium', name: 'Gemini Helium' }],
        }],
      },
    });
  } else if (method === 'session/prompt') {
    promptCount += 1;
    const text = params.prompt?.[0]?.text ?? '';
    pending.push({ id, sessionId: params.sessionId, text });
    update(params.sessionId, 'seen:' + text + '\n');

    if (mode === 'reject-steer' && promptCount === 2) {
      pending.pop();
      send({ id, error: { code: -32603, message: "Can't add this prompt while busy" } });
      const p1 = pending.shift();
      setTimeout(() => {
        if (p1) {
          update(p1.sessionId, 'p1-done');
          send({ id: p1.id, result: { stopReason: 'end_turn' } });
        }
      }, 40);
    } else if (mode === 'reject-steer' && promptCount === 3) {
      pending.shift();
      send({ id, result: { stopReason: 'end_turn' } });
    } else if (mode === 'permission' && promptCount === 1) {
      send({
        id: 'perm-1',
        method: 'session/request_permission',
        params: {
          sessionId: params.sessionId,
          toolCall: { toolCallId: 'tool-1', title: 'bash' },
          options: [{ optionId: 'allow', kind: 'allow_once', name: 'Allow' }],
        },
      });
    } else if (mode === 'permission' && promptCount === 2) {
      pending.shift();
      send({ id, result: { stopReason: 'end_turn' } });
    } else if (mode === 'steer' && promptCount === 2) {
      const p1 = pending.shift();
      const p2 = pending.shift();
      setTimeout(() => {
        update(p1.sessionId, 'p1-ok');
        send({ id: p1.id, result: { stopReason: 'end_turn' } });
      }, 260);
      setTimeout(() => {
        update(p2.sessionId, 'p2-ok');
        send({ id: p2.id, result: { stopReason: 'end_turn' } });
      }, 320);
    } else if (mode === 'late-error' && promptCount === 2) {
      const p1 = pending[0];
      const p2 = pending[1];
      setTimeout(() => {
        const idx = pending.indexOf(p2);
        if (idx >= 0) pending.splice(idx, 1);
        send({ id: p2.id, error: { code: -32603, message: 'late steer error' } });
      }, 260);
      setTimeout(() => {
        const idx = pending.indexOf(p1);
        if (idx >= 0) pending.splice(idx, 1);
        update(p1.sessionId, 'p1-survived');
        send({ id: p1.id, result: { stopReason: 'end_turn' } });
      }, 340);
    } else if (mode === 'cancel-both' && promptCount === 2) {
      // Wait for session/cancel notification.
    }
  } else if (method === 'session/cancel') {
    update(params.sessionId, 'cancelling');
    const copy = pending.splice(0);
    if (copy[0]) {
      setTimeout(() => send({ id: copy[0].id, result: { stopReason: 'cancelled' } }), 30);
    }
    if (copy[1]) {
      setTimeout(() => send({ id: copy[1].id, result: { stopReason: 'cancelled' } }), 90);
    }
  } else {
    send({ id, error: { code: -32601, message: 'unexpected ' + method } });
  }
}
`;

for (const subdir of ['agent-host', 'bridge/dsh-go-bridge']) {
  const base = new URL('../runtime/' + subdir + '/lib/', import.meta.url);
  const vendor = await import(new URL('vendor/agent-backends/agent-backends.mjs', base));
  const { AgentHub } = await import(new URL('agents/hub.js', base));

  async function startFixture(t, mode, presetKey = 'agy') {
    const root = mkdtempSync(join(tmpdir(), 'dsh-agy-steer-'));
    const script = join(root, 'agy-steer.mjs');
    writeFileSync(script, scriptSource);
    const preset = vendor.ACP_PRESETS.find(spec => spec.key === presetKey);
    const hub = new AgentHub({
      dataRoot: join(root, 'data'),
      load: async () => ({
        ...vendor,
        ACP_PRESETS: vendor.ACP_PRESETS.map(spec => spec.key === presetKey
          ? { ...preset, command: process.execPath, args: [script, mode], versionArgs: [script, '--version'] }
          : spec),
      }),
    });
    t.after(async () => {
      await hub.dispose();
      rmSync(root, { recursive: true, force: true });
    });
    const backendId = 'acp:' + presetKey;
    const key = await hub.start({ backendId, target: { kind: 'create', cwd: root } });
    const events = [];
    const attached = (await hub.prepareAttachment(key))(msg => {
      if (Array.isArray(msg?.events)) events.push(...msg.events);
    });
    t.after(() => attached.detach());
    return { hub, key, events, attached };
  }

  test(subdir + ': agy advertises steer and injects P2 mid-turn without cancelling P1', async t => {
    const { hub, key, events, attached } = await startFixture(t, 'steer', 'agy');
    assert.equal(attached.capabilities.steer, true);

    assert.equal((await hub.submit(key, { clientMessageId: 'p1', text: 'first' }, 'turn')).accepted, true);
    await waitFor(() => events.some(e => e.type === 'assistant.delta' && e.delta?.text?.includes('seen:first')), 'P1 started');

    const r2 = await hub.submit(key, { clientMessageId: 'p2', text: 'second' }, 'steer');
    assert.equal(r2.accepted, true);
    assert.equal(events.filter(e => e.type === 'turn.end').length, 0);
    assert.equal(events.filter(e => e.type === 'pending.changed').length, 0);
    assert.ok(events.some(e => e.type === 'user.message' && e.id === 'p2' && e.turn === 1));

    await waitFor(() => events.some(e => e.type === 'session.status' && e.status === 'idle'), 'both prompts idle');
    assert.equal(events.filter(e => e.type === 'turn.start').length, 1);
    assert.equal(events.filter(e => e.type === 'turn.end').length, 1);
    assert.ok(events.some(e => e.type === 'assistant.delta' && e.delta?.text?.includes('p1-ok')));
    assert.ok(events.some(e => e.type === 'assistant.delta' && e.delta?.text?.includes('p2-ok')));
  });

  test(subdir + ': non-agy ACP backend does not advertise steer and keeps queueing', async t => {
    const { hub, key, events, attached } = await startFixture(t, 'steer', 'gemini');
    assert.equal(attached.capabilities.steer, false);

    assert.equal((await hub.submit(key, { clientMessageId: 'p1', text: 'first' }, 'turn')).accepted, true);
    await waitFor(() => events.some(e => e.type === 'assistant.delta' && e.delta?.text?.includes('seen:first')), 'P1 started');

    const r2 = await hub.submit(key, { clientMessageId: 'p2', text: 'second' }, 'steer');
    assert.equal(r2.accepted, true);
    assert.ok(events.some(e => e.type === 'pending.changed' && e.items?.some(i => i.id === 'p2')));
  });

  test(subdir + ': agy steer falls back to live.queue on immediate -32603 rejection and drains after P1', async t => {
    const { hub, key, events } = await startFixture(t, 'reject-steer', 'agy');
    assert.equal((await hub.submit(key, { clientMessageId: 'p1', text: 'first' }, 'turn')).accepted, true);
    await waitFor(() => events.some(e => e.type === 'assistant.delta' && e.delta?.text?.includes('seen:first')), 'P1 started');

    const r2 = await hub.submit(key, { clientMessageId: 'p2', text: 'queued-after-error' }, 'steer');
    assert.equal(r2.accepted, true);
    assert.ok(events.some(e => e.type === 'pending.changed' && e.items?.some(i => i.id === 'p2')));
    await waitFor(() => events.some(e => e.type === 'user.message' && e.id === 'p2'), 'P2 drained after P1');
    await waitFor(() => events.filter(e => e.type === 'turn.end').length === 2, 'both turns ended');
  });

  test(subdir + ': agy steer falls back to live.queue while permission request is pending', async t => {
    const { hub, key, events } = await startFixture(t, 'permission', 'agy');
    assert.equal((await hub.submit(key, { clientMessageId: 'p1', text: 'needs-perm' }, 'turn')).accepted, true);
    await waitFor(() => events.some(e => e.type === 'permission.request'), 'permission requested');

    const r2 = await hub.submit(key, { clientMessageId: 'p2', text: 'after-perm' }, 'steer');
    assert.equal(r2.accepted, true);
    assert.ok(events.some(e => e.type === 'pending.changed' && e.items?.some(i => i.id === 'p2')));
    assert.equal(events.some(e => e.type === 'user.message' && e.id === 'p2'), false);

    hub.respondPermission(key, events.find(e => e.type === 'permission.request').request.requestId, { kind: 'allow-once' });
    await waitFor(() => events.some(e => e.type === 'user.message' && e.id === 'p2'), 'P2 drained after perm');
    await waitFor(() => events.filter(e => e.type === 'turn.end').length === 2, 'both turns ended');
  });

  test(subdir + ': late steer rejection warns without cancelling P1', async t => {
    const { hub, key, events } = await startFixture(t, 'late-error', 'agy');
    assert.equal((await hub.submit(key, { clientMessageId: 'p1', text: 'first' }, 'turn')).accepted, true);
    await waitFor(() => events.some(e => e.type === 'assistant.delta' && e.delta?.text?.includes('seen:first')), 'P1 started');

    assert.equal((await hub.submit(key, { clientMessageId: 'p2', text: 'second' }, 'steer')).accepted, true);
    await waitFor(() => events.some(e => e.type === 'notice' && e.level === 'warning' && /late steer error/.test(e.text)), 'warning emitted');
    await waitFor(() => events.some(e => e.type === 'assistant.delta' && e.delta?.text?.includes('p1-survived')), 'P1 survived');
    await waitFor(() => events.some(e => e.type === 'session.status' && e.status === 'idle'), 'idle after P1');
  });

  test(subdir + ': cancel settles both in-flight P1 and P2 without getting stuck in running', async t => {
    const { hub, key, events } = await startFixture(t, 'cancel-both', 'agy');
    assert.equal((await hub.submit(key, { clientMessageId: 'p1', text: 'first' }, 'turn')).accepted, true);
    await waitFor(() => events.some(e => e.type === 'assistant.delta' && e.delta?.text?.includes('seen:first')), 'P1 started');
    assert.equal((await hub.submit(key, { clientMessageId: 'p2', text: 'second' }, 'steer')).accepted, true);
    await waitFor(() => events.some(e => e.type === 'assistant.delta' && e.delta?.text?.includes('seen:second')), 'P2 started');

    const info = await hub.view(key);
    const turn = info.turn ?? info.activeTurn;
    assert.ok(turn?.turnToken, 'expected active turnToken');
    const receipt = await hub.cancel(key, 'user', { instanceId: info.instanceId, turnToken: turn.turnToken });
    assert.equal(receipt.outcome, 'confirmed');

    // Wait for both P1 and P2 cancel responses to complete cleanly.
    await waitFor(() => events.some(e => e.type === 'turn.end'), 'turn ended after cancel');
    await waitFor(() => events.some(e => e.type === 'session.status' && e.status === 'idle'), 'session idle after cancel');
    const ended = events.find(e => e.type === 'turn.end');
    assert.equal(ended.reason?.kind, 'interrupted');
    assert.equal(events.filter(e => e.type === 'session.status' && e.status === 'idle').length, 1);
  });
}
