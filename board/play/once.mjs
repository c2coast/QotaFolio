// One play of a workflow's script, from its first agent to its end, on a clock that only the stand-ins move.
import { EXEC, HABITS, answer, fitting, mark, marks } from './answers.mjs'
import { KINDS, still } from './script.mjs'

export const AGENTS = 1000
const ITEMS = 4096

const quiet = async n => { for (let i = 0; i < n; i++) await null }
const schemaIds = new WeakMap()
export const formOf = schema => { if (!schema || typeof schema !== 'object') return ''; let s = schemaIds.get(schema); if (s === undefined) schemaIds.set(schema, s = JSON.stringify(schema)); return s }

// Plays the script once in one world. `roles` is shared by all plays: a role is a place of the script that launches
// agents, on one model, at one effort, of one type and with one form of answer.
export async function once(script, options, roles, w, { watch = false, fails = null } = {}) {
  const calls = [], waiting = [], running = [], groups = [], turns = script.loops.map(() => 0), launchedIn = script.loops.map(() => new Set())
  const play = { world: w, script, given: new Map(), note: role => note(role, 'text') }, cap = options.atOnce, seen = new Map(), logs = []
  let now = 0, released = null, phase = null, group = null, site = null, over = 0, idle = 0, spent = 0, last = [], asText = new Map(), missing = new Set(), loopsOn = []
  const note = (role, path) => { if (watch) (seen.get(role) ?? (seen.set(role, new Set()), seen.get(role))).add(path) }
  // In a watched play the script is handed its agents' answers through a glass that sees which parts it looks at.
  const glass = (value, role, path) => !watch || value === null || typeof value !== 'object' ? value : new Proxy(value, {
    get(o, key) { const v = o[key]; if (typeof key === 'symbol' || !Object.hasOwn(o, key)) return v; const p = Array.isArray(o) ? key === 'length' ? path : path + '[]' : path ? `${path}.${key}` : key; note(role, p); return glass(v, role, p) },
  })
  const begin = call => { call.start = now; call.end = now + w.seconds(); let i = running.length; while (i && running[i - 1].end > call.end) i--; running.splice(i, 0, call) }
  const labelOf = (text, from) => {
    if (text === undefined || text === null) return null
    text = String(text); if (from.literals.has(text)) return text
    const t = from.templates.find(t => t.like.test(text)); return t ? t.form.replace(/\s*\*$/, '*') : null
  }
  const launch = (from, here, prompt, o = {}) => {
    idle = 0
    if (calls.length >= AGENTS) { if (++over > 3000) return new Promise(() => {}); return Promise.reject(new Error(`Workflow agent cap reached (${AGENTS})`)) }
    if (options.budget && spent >= options.budget) { if (++over > 3000) return new Promise(() => {}); return Promise.reject(new Error("the turn's token budget is spent")) }
    if (o.model !== undefined && typeof o.model !== 'string') return Promise.reject(new Error(`agent() opts.model must be a string, such as 'opus'; got ${typeof o.model}`))
    if (o.schema && (o.schema.type !== 'object' || (o.schema.additionalProperties === false && (o.schema.required ?? []).some(k => !Object.hasOwn(o.schema.properties ?? {}, k))))) return Promise.reject(new Error('Workflow agent({schema}) unsatisfiable JSON Schema'))
    const form = labelOf(o.label, from), key = [from.name, here, o.model, o.effort, o.agentType, o.isolation, formOf(o.schema), from.templates.some(t => t.form === form) ? form : ''].join('\u0001')
    let role = roles.get(key)
    if (!role) roles.set(key, role = { id: `R${roles.size + 1}`, script: from.name, site: here, line: from.sites[here]?.line ?? null, phase: null, model: o.model ?? null, effort: o.effort ?? null, type: o.agentType ?? null, isolation: o.isolation ?? null, schema: o.schema ?? null, prefix: [o.model, o.effort, o.agentType, o.isolation, formOf(o.schema), o.disallowedTools].join('\u0001'), labels: new Set(), prompts: [], chars: [], asks: new Map() })
    role.phase ??= o.phase ?? phase
    const text = String(prompt), call = { id: calls.length, role, prompt: text, group, released, places: {}, again: 0, reads: null }
    if (o.label !== undefined && role.labels.size < 40) role.labels.add(form ?? String(o.label).replace(/["'“”]/g, '').replace(/⟦\w+⟧\S*|\d+/g, '*'))
    // The same role asked the same again, or shown its own earlier answers, is a further round, and finds less.
    const same = asText.get(role.id + text), before = same ?? null
    asText.set(role.id + text, call); call.same = before?.id ?? null
    if (before && before.done) call.again = before.again + 1
    else if (watch || call.id < 400) { const own = text.length < 40000 ? marks(text).map(id => calls[id]).filter(c => c && c.role === role && c.done && !c.reads?.has('#')) : []; if (own.length && own.every(c => c.done)) call.again = Math.max(...own.map(c => c.again)) + 1 }
    if (watch) { call.reads = new Set(marks(text)); if (role.prompts.length < 12 && calls.filter(c => c.role === role).length < 2 && !role.prompts.includes(text)) role.prompts.push(text); role.chars.push(text.length) }
    for (const k of loopsOn) launchedIn[k].add(call.id)
    calls.push(call); last.push(call.id)
    return new Promise((yes, no) => { call.settle = value => { call.done = true; value instanceof Failed ? no(value.error) : yes(value) }; call.make = () => answer({ ...play, script: from }, call, o.schema).make(); running.length < cap ? begin(call) : waiting.push(call) })
  }
  const parallel = (from, here, fs) => {
    if (!Array.isArray(fs)) throw new TypeError('parallel() expects an array of functions')
    if (fs.length > ITEMS) throw new Error(`parallel() takes at most ${ITEMS} items, and was given ${fs.length}`)
    if (fs.some(f => typeof f !== 'function')) throw new TypeError('parallel() expects an array of functions, not promises. Wrap each call: () => agent(...)')
    const g = { what: 'parallel', here }; groups.push(g); const n = groups.length, outer = group
    return Promise.all(fs.map(async (f, i) => { try { const was = group; group = { n, what: 'parallel', here, member: i, size: fs.length, outer }; try { var p = f() } finally { group = was } return (await p) ?? null } catch { return null } }))
  }
  const pipeline = (from, here, items, ...stages) => {
    if (!Array.isArray(items)) throw new TypeError('pipeline() expects an array as the first argument')
    if (items.length > ITEMS) throw new Error(`pipeline() takes at most ${ITEMS} items, and was given ${items.length}`)
    if (stages.some(f => typeof f !== 'function')) throw new TypeError('pipeline() stages must be functions: pipeline(items, item => ..., result => ...)')
    groups.push({ what: 'pipeline', here }); const n = groups.length, outer = group
    return Promise.all(items.map(async (item, i) => { let v = item; try { for (const [k, f] of stages.entries()) { const was = group; group = { n, what: 'pipeline', here, member: i, size: items.length, stage: k, outer }; try { var p = f(v, item, i) } finally { group = was } v = await p } return v ?? null } catch { return null } }))
  }
  // Everything one script is given, which is nothing but the workflow's own functions.
  const open = (from, args, child) => {
    const bound = { agent: (...a) => { const here = site; site = null; return launch(from, here, ...a) }, parallel: (...a) => { const here = site; site = null; return parallel(from, here, ...a) }, pipeline: (...a) => { const here = site; site = null; return pipeline(from, here, ...a) } }
    const budget = { total: options.budget ?? null, spent: () => spent, remaining: () => options.budget ? Math.max(0, options.budget - spent) : Infinity }
    const workflow = async (ref, given) => {
      if (child) throw new Error('workflow() cannot be called inside a child workflow: nesting is one level only')
      const name = typeof ref === 'string' ? ref : String(ref?.scriptPath), kid = options.children[name]
      if (!kid) { missing.add(name); const role = { id: `child ${name}`, asks: new Map() }; return answer(play, { id: `c${missing.size}`, role, prompt: '', places: {}, again: 0 }, null).ghost('') }
      return open(kid, given, true)
    }
    const at = (n, f) => (...a) => { site = n; return f(...a) }
    const turn = from === script ? k => { if (++turns[k] && ++idle > 50000) throw new Error(`the loop at line ${from.loops[k].line} turns for ever and launches nobody`); if (!loopsOn.includes(k)) loopsOn.push(k); return true } : () => { if (++idle > 50000) throw new Error('a loop of a child workflow turns for ever'); return true }
    const give = { args, ...bound, phase: t => { phase = String(t) }, log: m => { if (watch) logs.push(String(m)) }, budget, workflow, Date: still.Date, Math: still.Math, __at: at, __turn: turn }
    return from.start(give)()
  }
  let ended = null, result, error = null
  const settle = async () => { do { last = []; await quiet(40) } while (last.length) }
  const whole = reading(play, calls)
  try {
    try { open(script, options.args, false).then(v => { ended = 'done'; result = v }, e => { ended = 'threw'; error = String(e?.message ?? e) }) } catch (e) { ended = 'threw'; error = String(e?.message ?? e) }
    await settle()
    while (running.length && !ended) {
      const call = running.shift(); now = call.end; released = call.id; spent += HABITS.output
      if (waiting.length) begin(waiting.shift())
      const failed = fails?.(call)
      call.settle(failed === 'nothing' ? null : failed === 'an error' ? new Failed(new Error('agent stalled on all 6 attempts')) : glass(call.make(), call.role, ''))
      await settle()
    }
    if (!ended) await quiet(3000)
  } finally { whole() }
  let returned = null
  if (watch) { try { returned = new Set(marks((typeof result === 'string' ? result : JSON.stringify(result) ?? '') + logs.join('\n'))) } catch { returned = new Set() } }
  return { calls, ended: ended ?? 'never', error, turns, launchedIn, seen, returned, missing, wall: now, groups, leaning: w.leaning }
}
class Failed { constructor(error) { this.error = error } }

// While a play runs, an agent's whole prose is a text nobody has seen yet. When the script looks for a word in it,
// fits a pattern to it, splits it into lines or parses it, what it finds is an unknown like any other. The same hold
// keeps a script from building code out of text, which is the one way round the names it is not given.
function reading(play, calls) {
  const S = String.prototype, R = RegExp.prototype, own = {}, put = (o, k, f) => { const was = Object.getOwnPropertyDescriptor(o, k); own[k] ??= []; own[k].push([o, was]); Object.defineProperty(o, k, { ...was, value: f }) ; return was.value }
  let asItStands = 0
  const prose = s => { const m = !asItStands && typeof s === 'string' && s.length < 60 && EXEC.call(/^\s*⟦(\d+)⟧text\s*$/i, s); return m ? calls[+m[1]] : null }
  const plainly = (f, on, ...a) => { asItStands++; try { return f.call(on, ...a) } finally { asItStands-- } }
  for (const k of ['replace', 'replaceAll', 'search']) { const was = put(S, k, function (...a) { return plainly(was, this, ...a) }) }
  const about = (call, what, a) => { play.note(call.role); const kept = call.told ??= new Map(); if (!kept.has(what)) kept.set(what, answer(play, call, null).ask(what, a)); return kept.get(what) }
  const short = re => { const s = re instanceof RegExp ? re.source : String(re); return s.length > 40 ? s.slice(0, 40) + '…' : s }
  const says = (call, re) => about(call, `text says "${short(re)}"`, { kind: 'yes', share: 0.6 })
  for (const k of ['includes', 'startsWith', 'endsWith']) { const was = put(S, k, function (x, ...a) { const c = prose(this); return c && typeof x === 'string' && x.trim() && !was.call(this, x, ...a) ? says(c, x) : was.call(this, x, ...a) }) }
  const fitted = (call, re) => { const kept = call.made ??= new Map(); if (!kept.has(re.source)) { let text; try { text = fitting(re.source, ways => about(call, `text "${ways.map(short).join('" or "')}"`, { kind: 'one of', of: ways }), mark(call.id, 'part')) } catch { text = '' } kept.set(re.source, text) } return kept.get(re.source) }
  const exec = put(R, 'exec', function (s) { const c = prose(s); if (!c) return exec.call(this, s); const real = exec.call(this, s); if (real) return real; if (!says(c, this)) return null; const text = fitted(c, this); this.lastIndex = 0; return exec.call(new RegExp(this.source, this.flags.replace(/[gy]/g, '')), text) })
  const test = put(R, 'test', function (s) { const c = prose(s); return c ? test.call(this, s) || says(c, this) : test.call(this, s) })
  const match = put(S, 'match', function (re) { const c = prose(this); if (!c || !(re instanceof RegExp)) return match.call(this, re); const m = re.exec(String(this)); return m && re.global ? [m[0]] : m })
  const all = put(S, 'matchAll', function (re) {
    const c = prose(this); if (!c || !(re instanceof RegExp)) return all.call(this, re)
    const n = about(c, `matches of /${short(re)}/ .length`, { kind: 'list', low: 0, high: 5000, known: false }), one = new RegExp(re.source, re.flags.replace(/[gy]/g, ''))
    return Array.from({ length: n }, (_, i) => exec.call(one, fitting(re.source, () => 0, mark(c.id, `part${i}`)))).filter(Boolean)[Symbol.iterator]()
  })
  const split = put(S, 'split', function (by, ...a) {
    const c = prose(this), lines = by === '\n' || by === ',' || (by instanceof RegExp && /\\n/.test(by.source))
    if (!c || !lines) return plainly(split, this, by, ...a)
    return Array.from({ length: about(c, 'lines of its text .length', { kind: 'list', low: 0, high: 5000, known: false }) }, (_, i) => mark(c.id, `line${i}`))
  })
  const parse = put(JSON, 'parse', function (s, ...a) { const m = typeof s === 'string' && EXEC.call(/^\s*⟦(\d+)⟧(text|part)\s*$/i, s), c = m && calls[+m[1]]; if (c) play.note(c.role); return c ? answer(play, c, null).ghost('') : parse.call(this, s, ...a) })
  const built = KINDS.map(k => Object.getOwnPropertyDescriptor(k.prototype, 'constructor'))
  for (const k of KINDS) Object.defineProperty(k.prototype, 'constructor', { value: undefined, configurable: true, writable: true })
  return () => { for (const l of Object.values(own)) for (const [o, was] of l) { const k = Object.keys(own).find(k => own[k] === l); Object.defineProperty(o, k, was) } KINDS.forEach((k, i) => Object.defineProperty(k.prototype, 'constructor', built[i])) }
}
