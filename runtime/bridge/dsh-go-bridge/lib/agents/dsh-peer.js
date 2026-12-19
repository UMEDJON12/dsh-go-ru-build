// DSH sessions as peers (peers.js): other agents can ask them, and they get the same
// tools, registered in each session as it is created. A session that is a subagent's,
// or the companion's, is left out.
import { aboutOf, Asks } from './asks.js';
import { PEER_TOOLS } from './peer-tools.js';
import { isBypassMode } from './session-modes.js';
import { hasSeatChoice, modelBusy, modelRows, modelUnavailable, modelUnsupported } from './room-models.js';

const PREFIX = 'dsh/';
const keyOf = session => PREFIX + session.id;
const CALLS = 8;
const textOf = content => (Array.isArray(content) ? content : []).filter(part => part.type === 'text').map(part => part.text).join('');

/** `getPeers` may open the hub; `wanted()` says whether there is anybody else to talk to. */
export function mountDshPeer(ctx, { getPeers, wanted, skips = () => false, peerDefaults }) {
  let peers, numbered = 0;
  const asked = new Map(); // session key -> what it waits for the person to decide (asks.js)
  const held = new Map(); // ask id -> { key, kind, settle }
  const calls = new Map(); // session key -> call id -> what that call is about, for what a permission is about
  const modes = new Map(); // session key -> permission mode
  const roomModels = new Map(); // exact DSH session -> model baseline and current display
  const dshId = selection => selection?.provider && selection?.model
    ? JSON.stringify([selection.provider, selection.model]) : null;
  const modeOf = key => modes.get(key) ?? 'default';
  const defaultsOf = () => (typeof peerDefaults === 'function' ? peerDefaults() : peerDefaults);
  const asksOf = key => asked.get(key) ?? asked.set(key, new Asks(() => peers?.asking())).get(key);
  const agents = () => ctx.get('agents'), controller = () => ctx.get('sessionController');
  const liveAgent = key => agents()?.get(key.slice(PREFIX.length));
  const belongs = agent => agent.session.header.origin !== 'subagent' && !skips(agent);

  ctx.on('agent/created', ({ agent }) => {
    if (!belongs(agent) || !wanted()) return;
    agent.ctx.plugin({ name: 'dsh-go-peers', inject: ['tools'], apply(scope) {
      for (const { name, description, inputSchema } of PEER_TOOLS) scope.tools.register({
        name: name === 'peers' ? name : `peers_${name}`, host: 'independent', description, parameters: inputSchema,
        output: { schema: { type: 'string' }, render: (_args, value) => [{ type: 'text', text: value }] },
        isConcurrencySafe: () => false,
        execute: (args, exec) => (peers ??= getPeers()).call(keyOf(exec.agent.session), name, args, exec.signal),
      });
    } });
  });

  // `approval/request` and `user-questions/request` go down a chain of answerers (the clients of the
  // app, then a fallback). This one stands first and passes the request on, so the person's answer
  // here races theirs and either settles it; the chain is not told who won.
  const hold = (name, kind, tell) => ctx.on(name, (request, next) => {
    const { agent, signal } = request;
    if (!agent || !belongs(agent) || signal?.aborted || !(peers || wanted())) return next();
    const key = keyOf(agent.session);
    if (kind === 'permission' && isBypassMode(modeOf(key))) return 'allowed-once';
    const asks = asksOf(key), id = `r${++numbered}`;
    return new Promise((resolve, reject) => {
      const release = () => { held.delete(id); asks.settle(id); signal?.removeEventListener('abort', release); };
      const settle = (done, value) => { release(); done(value); };
      held.set(id, { key, kind, settle: outcome => settle(resolve, outcome) });
      signal?.addEventListener('abort', release, { once: true });
      tell(asks, id, request, key);
      next().then(outcome => settle(resolve, outcome), error => settle(reject, error));
    });
  }, true);
  hold('approval/request', 'permission', (asks, id, { toolName, callId, reason }, key) => asks.permission({
    id, title: toolName ?? 'tool', text: calls.get(key)?.get(callId) ?? reason,
    options: [{ id: 'allowed-once', kind: 'allow-once', label: 'Allow' }, { id: 'rejected', kind: 'reject', label: 'Reject' }],
  }));
  hold('user-questions/request', 'question', (asks, id, { questions }) => asks.question({ requestId: id, questions }));

  ctx.on('session/event', (session, event) => {
    const key = keyOf(session);
    if (event.type === 'tool/call') {
      const known = calls.get(key) ?? calls.set(key, new Map()).get(key);
      known.set(event.data.callId, aboutOf(event.data.arguments ?? ''));
      if (known.size > CALLS) known.delete(known.keys().next().value);
    } else if (event.type === 'turn/end') asked.get(key)?.clear();
    if (!peers?.knows(key)) return;
    peers.alive(key);
    switch (event.type) {
      case 'turn/start': return peers.started(key);
      case 'user/message': return event.data.source?.kind === 'user' && event.data.source.rpcId ? peers.took(key, event.data.source.rpcId) : undefined;
      case 'assistant/message': return peers.said(key, textOf(event.data.message?.content));
      case 'tool/call': return peers.doing(key, event.data.name ?? '', event.data.arguments ?? '');
      case 'todo/write': return peers.planned(key, event.data.todos);
      case 'turn/end': {
        const { kind, error } = event.data.reason ?? {};
        return peers.ended(key, kind === 'completed' ? kind : kind === 'aborted' || kind === 'interrupted' ? 'stopped' : 'failed', error?.message ?? kind);
      }
    }
  });
  ctx.on('agent/status', ({ agent, status }) => { if (status === 'idle') peers?.rested(keyOf(agent.session)); });
  ctx.on('agent/disposed', ({ agent }) => {
    const key = keyOf(agent.session);
    asked.get(key)?.clear();
    asked.delete(key);
    calls.delete(key);
    modes.delete(key);
    roomModels.delete(key);
    peers?.gone(key);
  });

  const describe = agent => {
    const key = keyOf(agent.session), asks = asked.get(key)?.list() ?? [];
    return { key, agent: 'dsh', label: 'DSH', title: null, cwd: agent.session.header.cwd, busy: agent.status !== 'idle', mode: modeOf(key), ...(asks.length > 0 ? { waiting: true, asks } : {}) };
  };
  const settleBypass = key => {
    for (const entry of [...held.values()]) {
      if (entry.key === key && entry.kind === 'permission') entry.settle('allowed-once');
    }
  };
  async function sourceCatalog() {
    const service = ctx.get('modelController');
    if (!service?.catalog) throw modelUnsupported();
    try {
      return await service.catalog();
    } catch { throw modelUnavailable(); }
  }

  function dshRows(catalog) {
    const routable = new Set(catalog.routableProviders ?? []);
    return (catalog.groups ?? []).flatMap(group => routable.has(group.id)
      ? group.models.map(item => ({
          id: dshId({ provider: group.id, model: item.id }),
          label: item.name ?? item.id, provider: group.id, model: item.id,
          efforts: modelRows(item.reasoning?.efforts?.map(each => ({ id: each.id, label: each.name })), 32),
        }))
      : []).filter(row => row.id);
  }

  async function dshCatalog(key) {
    const catalog = await sourceCatalog(), rows = dshRows(catalog);
    const current = key ? liveAgent(key)?.model?.current?.() : catalog.default;
    return {
      models: modelRows(rows),
      reasoningByModel: Object.fromEntries(rows.map(({ id, efforts }) => [id, efforts])),
      defaultReasoning: rows.find(row => row.id === dshId(catalog.default))?.efforts ?? [],
      currentModel: dshId(current),
      currentEffort: current?.reasoningEffort ?? null,
      canEdit: rows.length > 0 && (!key || roomModels.has(key)),
    };
  }

  const currentRoomModel = key => {
    const selected = liveAgent(key)?.model?.current?.(), state = roomModels.get(key);
    if (selected === undefined) return state?.current;
    return {
      model: dshId(selected), reasoningEffort: selected.reasoningEffort ?? null,
      label: state?.current?.model === dshId(selected) ? state.current.label : selected.model,
      ...(state?.baseline ? { baseline: state.baseline } : {}),
    };
  };

  async function selectRoomModel(key, choice) {
    const scoped = roomModels.get(key), controllerNow = controller();
    if (!scoped || (!liveAgent(key) && !controllerNow?.resolveAgent)) throw modelUnsupported();
    const result = liveAgent(key) ?? (await controllerNow.resolveAgent(key.slice(PREFIX.length)))?.agent;
    if (!result?.model?.select || !result.runMaintenance) throw modelUnsupported();
    if (result.status !== 'idle' || scoped.configuring) throw modelBusy();
    scoped.configuring = true;
    try {
      const catalog = await sourceCatalog(), rows = dshRows(catalog);
      const initial = result.model.current() ?? catalog.default;
      scoped.baseline ??= { model: dshId(initial), reasoningEffort: initial?.reasoningEffort ?? null };
      const selected = rows.find(row => row.id === (choice.model ?? scoped.baseline.model ?? dshId(catalog.default)));
      const effort = choice.reasoningEffort ?? (selected?.id === scoped.baseline.model ? scoped.baseline.reasoningEffort : null);
      if (!selected || effort !== null && !selected.efforts.some(row => row.id === effort)) throw modelUnavailable();
      const selection = { provider: selected.provider, model: selected.model, ...(effort ? { reasoningEffort: effort } : {}) };
      const llm = ctx.get('llm');
      if (!llm?.resolveCallConfig) throw modelUnsupported();
      if (result.status !== 'idle') throw modelBusy();
      await result.runMaintenance(async () => {
        await llm.resolveCallConfig(selection);
        // DSH's selectModel Remote also saves the *global* default when its
        // remember-last option is on. Use the same verified session selection
        // primitive, not the Remote's global-default write.
        result.model.select(selection);
      });
      scoped.current = { model: selected.id, reasoningEffort: effort, label: selected.label, baseline: scoped.baseline };
      return scoped.current;
    } catch (error) {
      if (error?.code?.startsWith('room-model-')) throw error;
      throw modelUnavailable();
    } finally { scoped.configuring = false; }
  }

  const driver = {
    owns: key => key.startsWith(PREFIX),
    agents: async () => (controller() ? [{ id: 'dsh', label: 'DSH, the DeepSeek agent of this host' }] : []),
    // A session that is not loaded is verified before reuse so a deleted handle opens afresh.
    open: async (_agent, cwd, sessionId, { mode, roomScoped = false, modelChoice, modelBaseline } = {}) => {
      if (sessionId && !liveAgent(PREFIX + sessionId) && typeof controller()?.resolveAgent === 'function') {
        const found = await controller().resolveAgent(sessionId);
        if (!found?.agent && !found?.session && (!found?.error || /not[-_ ]?found/i.test(String(found.error.code ?? found.error.message ?? '')))) {
          throw new Error(`session "${sessionId}" not found`);
        }
      }
      const key = PREFIX + (sessionId ?? (await controller().create({ cwd })).sessionId);
      const targetMode = mode ?? (!sessionId ? (await defaultsOf()?.of?.('dsh'))?.mode : undefined);
      if (targetMode) {
        modes.set(key, targetMode);
        if (isBypassMode(targetMode)) settleBypass(key);
        peers?.asking();
      }
      if (roomScoped) {
        const state = roomModels.get(key) ?? {};
        if (modelBaseline && !state.baseline) state.baseline = modelBaseline;
        roomModels.set(key, state);
        if (hasSeatChoice(modelChoice) || (sessionId && modelChoice && modelBaseline)) await selectRoomModel(key, modelChoice);
      }
      return key;
    },
    modelCatalog: (_agent, { key } = {}) => dshCatalog(key),
    setSeatModel: selectRoomModel,
    modelCurrent: currentRoomModel,
    setMode: (key, mode) => {
      modes.set(key, mode);
      if (isBypassMode(mode)) settleBypass(key);
      peers?.asking();
      return { mode };
    },
    // Pictures go as image parts. A model that cannot take them refuses the prompt: it is sent again as words,
    // which name where the files are.
    deliver: async (key, requestId, text, pictures = []) => {
      if (roomModels.get(key)?.configuring) throw modelBusy();
      const send = content => controller().prompt({ requestId, sessionId: key.slice(PREFIX.length), mode: 'queue', content }, AbortSignal.timeout(60_000));
      const words = { type: 'text', text };
      if (pictures.length === 0) await send([words]);
      else await send([words, ...pictures.map(({ name, mediaType, bytes }) => ({ type: 'image', mediaType, data: bytes.toString('base64'), name }))]).catch(() => send([words]));
      return { accepted: true };
    },
    stop: key => controller().cancel({ sessionId: key.slice(PREFIX.length) }),
    // The person's answer to a request that is still held; one that is gone is nothing to complain about.
    answer: (key, askId, answer) => {
      const taken = asked.get(key)?.answer(askId, answer);
      if (!taken) return { already: true };
      if (taken.option) held.get(taken.id)?.settle(taken.option.id);
      else if (taken.answers) held.get(taken.id)?.settle({ answers: taken.answers });
      return {};
    },
    idle: key => (liveAgent(key)?.status ?? 'idle') === 'idle',
    describe: key => { const agent = liveAgent(key); return agent && describe(agent); },
    sessions: () => (agents()?.list() ?? []).filter(belongs).map(describe),
    read: key => liveAgent(key)?.session.snapshotEvents().flatMap(event => {
      if (event.type === 'user/message' && event.data.source?.kind === 'user') return [{ id: String(event.seq), who: 'asked', text: textOf(event.data.content) }];
      const text = event.type === 'assistant/message' ? textOf(event.data.message?.content) : '';
      return text ? [{ id: String(event.seq), who: 'said', text }] : [];
    }),
  };
  return { driver, use: value => { peers = value; } };
}
