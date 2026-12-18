// SPDX-License-Identifier: AGPL-3.0-only
// Decode only the remaining quota and the reset instant of Gemini limits.
// Never pass arbitrary account, error, plan or CLI text to Flutter.
const normalized = key => key.toLowerCase().replace(/[^a-z0-9]/g, '')
const number = v => {
  if (typeof v === 'number' && Number.isFinite(v)) return v
  if (typeof v === 'string' && /^\s*\d{1,10}(?:[.,]\d{1,6})?\s*%?\s*$/.test(v)) return Number(v.replace('%', '').replace(',', '.'))
  return null
}
const get = (d, names) => names.map(k => d[k]).find(v => v != null)
const roundPercent = n => typeof n === 'number' && n >= 0 && n <= 100 ? Math.round(n * 100) / 100 : null
function pct(d) {
  const ratio = number(get(d, ['remainingfraction','remainingratio','availablefraction','quotaremainingfraction']))
  if (ratio !== null) return ratio <= 1 ? roundPercent(ratio * 100) : null
  const p = number(get(d, ['remainingpercent','remainingpercentage','percentremaining','percentageremaining',
    'remainingpct','availablepercent','percentleft','quotaremainingpercent','remainingpercentvalue']))
  if (p !== null) return roundPercent(p)
  const used = number(get(d, ['usedpercent','usedpercentage','percentused','consumedpercent']))
  if (used !== null) return roundPercent(100 - used)
  const rem = get(d, ['remaining','left','available','quotaremaining','remainingamount'])
  const units = get(d, ['unit','units','remainingunit'])
  const val = number(rem)
  if (val === null) return null
  if (String(rem).includes('%') || /percent|%/i.test(String(units))) return roundPercent(val)
  const total = number(get(d, ['total','limitcount','maxcount','maximum','max','capacity','totalamount']))
  return total && val <= total ? roundPercent(val * 100 / total) : null
}
function instant(v) {
  if (v && typeof v === 'object') v = v.seconds
  const ns = number(v)
  const ms = ns != null ? (ns < 1e11 ? ns * 1000 : ns) :
    typeof v === 'string' && /^\d{4}-\d\d-\d\d[T ]\d\d:\d\d.*(?:Z|[+-]\d\d:?\d\d)$/i.test(v) ? Date.parse(v) : 0
  return ms >= 1577836800000 && ms < 4102444800000 ? Math.trunc(ms) : null
}
function kind(text) {
  if (/(?:week|7\s*[-_ ]?(?:days?|d)\b|168\s*(?:hours?|h)\b|604800s)/i.test(text)) return 'weekly'
  if (/(?:five[_ -]?hour|5\s*[-_ ]?(?:hours?|hrs?|h)\b|18000s)/i.test(text)) return 'five'
  return null
}
function readRows(body, now) {
  const found = {}
  let budget = 3500
  const visit = (v, parent = '', depth = 0) => {
    if (--budget < 0 || depth > 11 || v == null) return
    if (typeof v === 'string') {
      if (v.length < 65536 && /^[[{]/.test(v.trim())) {
        try { visit(JSON.parse(v), parent, depth + 1) } catch {}
      }
      return
    }
    if (typeof v !== 'object') return
    if (Array.isArray(v)) { for (const row of v) visit(row, parent, depth + 1); return }
    const d = Object.fromEntries(Object.entries(v).map(([key, val]) => [normalized(key), val]))
    if (d.disabled === true) return
    const tags = [parent, ...['group','groupid','groupname','name','modelgroup','modelgroupname','modelgroupid','model','models','displayname',
      'id','key','label','category','family','limit','limitname','limittype','limitid','quotaid','bucketid','window','windowtype','windowlabel','period','duration','type','quotatype']
      .map(k => typeof d[k] === 'string' ? d[k].slice(0, 180) : '')].join(' ')
    const window = kind(tags)
    if (/gemini/i.test(tags) && window && !/claude|gpt|credits/i.test(tags)) {
      const source = typeof d.remaining === 'object' && d.remaining
        ? { ...d, ...Object.fromEntries(Object.entries(d.remaining).map(([k,val]) => [normalized(k),val])) } : d
      const remaining = pct(source)
      const seconds = number(get(d, ['resetinseconds','resetafterseconds','secondstoreset']))
      const reset = instant(get(d, ['resettime','resetsat','resetat','resettimestamp','resetutc','resetatms','reset','refilltime','resettimeutc','resettimems'])) ??
        (seconds !== null && seconds >= 0 && seconds <= 31*86400 ? instant(now + seconds*1000) : null)
      if (remaining !== null || reset !== null) {
        const current = found[window] ?? { window }
        if (remaining !== null) current.remaining ??= remaining
        if (reset !== null) current.reset ??= reset
        found[window] = current
      }
    }
    for (const [k, row] of Object.entries(v)) {
      if (row && typeof row === 'object' || ['response','data','result'].includes(k)) {
        visit(row, tags + ' ' + k.slice(0, 120), depth + 1)
      }
    }
  }
  visit(body)
  return [found.five, found.weekly].filter(Boolean)
}
export function usageRows(out, now = Date.now()) {
  if (typeof out !== 'string' || out.length > 262144) return []
  let parsed
  try { parsed = JSON.parse(out) } catch {}
  if (parsed) {
    const rows = readRows(parsed, now)
    if (rows.length) return rows
    if (typeof parsed.response === 'string') out = parsed.response
    else if (typeof parsed.result?.response === 'string') out = parsed.result.response
    else return []
  }
  const rows = {}
  let gemini = false
  for (const line of out.replace(/\u001b\[[0-9;]*[a-zA-Z]/g, '').split(/\r?\n/)) {
    if (/claude|gpt|credits/i.test(line)) gemini = false
    if (/gemini/i.test(line)) gemini = true
    if (!gemini || line.length > 1024) continue
    const window = kind(line)
    const value = /(\d{1,3}(?:[.,]\d{1,2})?)\s*%/.exec(line)
    if (!window || !value) continue
    const remaining = roundPercent(/(?:used|consumed)\b/i.test(line) ? 100 - number(value[1]) : number(value[1]))
    if (remaining === null) continue
    const reset = instant(/\d{4}-\d\d-\d\dT[\d:.+-]+Z?/.exec(line)?.[0]) ?? relativeReset(line, now)
    rows[window] = { window, remaining, ...(reset ? { reset } : {}) }
  }
  return [rows.five, rows.weekly].filter(Boolean)
}

function relativeReset(line, now) {
  const item = /(?:reset(?:s|ting)?|refills?)\s+(?:in\s+)?([0-9][^|\n]*)/i.exec(line)
  if (!item) return null
  let mins = 0
  for (const match of item[1].matchAll(/(\d{1,4})\s*(days?|d|hours?|hrs?|h|minutes?|mins?|m|seconds?|secs?|s)\b/ig)) {
    mins += +match[1] * ({d:1440, h:60, m:1, s:1/60})[match[2].toLowerCase()[0]]
  }
  return mins > 0 && mins <= 31 * 24 * 60 ? instant(now + mins * 60000) : null
}
