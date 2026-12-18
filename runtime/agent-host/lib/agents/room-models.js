// Per-seat model settings, deliberately independent from permission/sandbox modes.
import { AgentError } from './errors.js';

export const defaultSeatChoice = Object.freeze({ model: null, reasoningEffort: null });
export const hasSeatChoice = value => Boolean(value?.model || value?.reasoningEffort);
const plain = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const id = (value, size) => typeof value === 'string' && value.length > 0 && value.length <= size
  && value === value.trim() && !/[\x00-\x1f\x7f]/u.test(value);
const bad = () => new AgentError('bad-request', 'invalid room model settings');
export const modelUnavailable = () => new AgentError('room-model-unavailable', 'the selected model or reasoning level is not available for this participant');
export const modelBusy = () => new AgentError('room-model-busy', 'this participant can only change model settings between turns');
export const modelUnsupported = () => new AgentError('room-model-unsupported', 'this device cannot change this participant’s model settings');

export function readSeatChoice(value) {
  if (!plain(value) || Object.keys(value).some(key => key !== 'model' && key !== 'reasoningEffort')) throw bad();
  const { model = null, reasoningEffort = null } = value;
  if (model !== null && !id(model, 512) || reasoningEffort !== null && !id(reasoningEffort, 128)) throw bad();
  return { model, reasoningEffort };
}

export function readMemberModels(value, agents) {
  if (value === undefined) return new Map();
  if (!plain(value) || Object.keys(value).length > agents.length) throw bad();
  const picks = new Map();
  for (const [agent, raw] of Object.entries(value)) {
    if (!agents.includes(agent)) throw bad();
    const choice = readSeatChoice(raw);
    if (hasSeatChoice(choice)) picks.set(agent, choice);
  }
  return picks;
}

export const readCatalogModel = value => {
  if (value === undefined || value === null) return undefined;
  if (!id(value, 512)) throw bad();
  return value;
};

// Return only display metadata, never config, descriptions, endpoints or auth.
export function modelRows(rows, limit = 1000) {
  const seen = new Set();
  return [...(Array.isArray(rows) ? rows : [])].filter(each => {
    if (!id(each?.id, 512) || seen.has(each.id)) return false;
    seen.add(each.id);
    return true;
  }).slice(0, limit).map(({ id, label }) => ({
    id, label: typeof label === 'string'
      ? label.replace(/[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]/gu, ' ').trim().slice(0, 240) || id
      : id,
  }));
}

const modelOf = session => session.capabilities.models?.current()?.model || null;
const depthOf = session => session.capabilities.effort?.current() || null;
export function currentNativeModel(session, rows = []) {
  const model = modelOf(session);
  return { model, reasoningEffort: depthOf(session), ...(model ? { label: rows.find(row => row.id === model)?.label ?? model } : {}) };
}

const levelsOf = session => modelRows(session.capabilities.effort?.levels(), 32);

async function switchModel(session, model) {
  try {
    const result = await session.capabilities.models.set({ model });
    if (result?.kind === 'refused' || result?.kind === 'reopen-required') throw modelUnavailable();
  } catch { throw modelUnavailable(); }
}
async function switchEffort(session, effort) {
  try {
    await session.capabilities.effort.set(effort);
    if (effort !== null && depthOf(session) !== effort) throw modelUnavailable();
  } catch { throw modelUnavailable(); }
}

/** Reads only current advertised choices. A model-specific ACP request may
 * switch an isolated, never-prompted catalog session to read its exact levels. */
export async function nativeModelCatalog(session, { desired, preferred, isolated = false } = {}) {
  const caps = session.capabilities;
  const models = modelRows(await caps.models?.list());
  const initial = modelOf(session);
  const initialLevels = levelsOf(session);
  const byModel = new Map();
  if (initial && models.some(row => row.id === initial)) byModel.set(initial, initialLevels);
  if (typeof caps.effort?.forModel === 'function') {
    for (const { id } of models) {
      if (!byModel.has(id)) byModel.set(id, modelRows(caps.effort.forModel({ model: id })?.levels, 32));
    }
  }
  if (desired !== undefined && !models.some(row => row.id === desired)) throw modelUnavailable();
  const defaultCandidate = models.some(row => row.id === preferred) ? preferred : initial;
  const inspect = desired ?? defaultCandidate;
  if (isolated && inspect && inspect !== initial && !byModel.has(inspect)) {
    await switchModel(session, inspect);
    byModel.set(inspect, levelsOf(session));
  }
  return {
    models,
    reasoningByModel: Object.fromEntries(byModel),
    defaultReasoning: defaultCandidate === initial ? initialLevels : byModel.get(defaultCandidate) ?? [],
    currentModel: initial,
    currentEffort: depthOf(session),
    canEdit: models.length > 0 || initialLevels.length > 0,
  };
}

/** Apply and verify before any prompt. For a live idle edit, if an ACP config
 * update drops the requested level, restore the previous model/depth. */
export async function applyNativeModelChoice(session, choice, { baseline, guard = () => true } = {}) {
  const caps = session.capabilities;
  const was = currentNativeModel(session);
  const targetModel = choice.model ?? baseline?.model ?? null;
  const priorDefaults = new Map(Object.entries(baseline?.effortByModel ?? {}));
  if (was.model && !priorDefaults.has(was.model)) priorDefaults.set(was.model, was.reasoningEffort);
  const knownDefault = targetModel && priorDefaults.has(targetModel) ? priorDefaults.get(targetModel)
    : targetModel === baseline?.model ? baseline.reasoningEffort : undefined;
  const expectedEffort = choice.reasoningEffort ?? knownDefault;
  const rows = modelRows(await caps.models?.list());
  if (!guard()) throw modelBusy();
  if (targetModel !== null && targetModel !== was.model && !rows.some(row => row.id === targetModel)) throw modelUnavailable();
  const allowedBefore = targetModel && targetModel !== was.model && typeof caps.effort?.forModel === 'function'
    ? modelRows(caps.effort.forModel({ model: targetModel })?.levels, 32)
    : targetModel && targetModel !== was.model ? null : levelsOf(session);
  if (typeof expectedEffort === 'string' && allowedBefore !== null
      && !allowedBefore.some(row => row.id === expectedEffort) && choice.reasoningEffort !== null) throw modelUnavailable();
  let attempted = false;
  try {
    if (targetModel !== null && targetModel !== was.model) {
      attempted = true;
      await switchModel(session, targetModel);
    }
    if (!guard()) throw modelBusy();
    const nativeModel = modelOf(session), levels = levelsOf(session);
    const selectedKey = targetModel ?? nativeModel;
    if (selectedKey && !priorDefaults.has(selectedKey)) {
      const reported = session.capabilities.effort?.forModel?.({ model: selectedKey })?.defaultEffort;
      priorDefaults.set(selectedKey, levels.some(row => row.id === reported) ? reported : depthOf(session));
    }
    // Return to this model's actual starting depth, not another model's value.
    // For a stale recorded default (for example after a provider removes it),
    // keep the newly published native default rather than choosing another level.
    let wanted = choice.reasoningEffort ?? priorDefaults.get(selectedKey);
    if (choice.reasoningEffort === null && wanted && !levels.some(row => row.id === wanted)) {
      wanted = depthOf(session);
      if (selectedKey) priorDefaults.set(selectedKey, wanted);
    }
    if (wanted !== undefined && wanted !== depthOf(session)) {
      if (wanted !== null && !levels.some(row => row.id === wanted)) throw modelUnavailable();
      if (!session.capabilities.effort?.set) throw modelUnavailable();
      attempted = true;
      await switchEffort(session, wanted);
    }
    const current = currentNativeModel(session, rows);
    return { current, baseline: { ...(baseline ?? was), effortByModel: Object.fromEntries(priorDefaults) } };
  } catch (error) {
    if (attempted && guard()) {
      if (was.model && was.model !== modelOf(session)) await switchModel(session, was.model).catch(() => {});
      if (was.reasoningEffort !== depthOf(session) && session.capabilities.effort?.set) {
        await switchEffort(session, was.reasoningEffort).catch(() => {});
      }
    }
    if (attempted && guard() && (was.model !== modelOf(session) || was.reasoningEffort !== depthOf(session))) {
      throw new AgentError('room-model-restore-failed', 'the previous model settings could not be restored');
    }
    if (error instanceof AgentError) throw error;
    throw modelUnavailable();
  }
}
