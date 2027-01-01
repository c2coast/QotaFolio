// What an agent of a played workflow answers. Each thing that its schema leaves to it is an unknown with a name, and a world
// says what every unknown is in one play.

// What agents do when a script leaves it to them. Measured on the run records people have published on GitHub, on
// 1 January 2027: 687 runs of 303 repositories, with 10,893 agents' answers, and the journals of 385 runs.
export const HABITS = {
  // A yes or no: the share of yes, each run weighing the same. 241 fields of 80 runs, and 80 that name a fault.
  yes: 0.74, fault: 0.27, refuted: 0.21,
  // The same of a run's first agent, which mostly says whether the work can start: 7 of 8.
  gate: 0.88,
  // One of several words: the first is given half the time, the next half of the rest, and so on, as 'high' leads 153 to
  // 76 in `confidence`. How bad a thing is, or of what kind, falls evenly.
  // How long a list is when nothing bounds it: the 5th, 15th, ... 95th hundredth, for a list an answer gives and for one
  // that lies inside an item of it. 4,234 answers in the journals of 385 runs, each run weighing the same.
  list: [0, 1, 3, 4, 5, 7, 8, 10, 14, 27], inner: [0, 0, 1, 1, 2, 3, 3, 4, 6, 9],
  // And where the script says the most it may hold, the least share of that an agent gives: 32 runs of Claude Code's own
  // deep-research gave 5 or 6 angles of 6, and 4.3 claims of 5.
  ofMost: 0.6,
  // How often an item of a list is one that another agent of the run already gave.
  repeat: 0.12,
  // An agent's seconds, its middle and its spread. Only the order in which agents finish hangs on it.
  seconds: 120, spread: 0.7,
  // The output one agent adds to the turn's budget.
  output: 8000,
}

const random = seed => () => { seed = seed + 0x6D2B79F5 | 0; let t = Math.imul(seed ^ seed >>> 15, 1 | seed); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296 }
const normal = r => Math.sqrt(-2 * Math.log(1 - r())) * Math.cos(6.283185307179586 * r())
const hundredth = z => { const t = 1 / (1 + 0.2316419 * Math.abs(z)), p = 0.3989423 * Math.exp(-z * z / 2) * t * (0.3193815 + t * (-0.3565638 + t * (1.781478 + t * (-1.821256 + t * 1.330274)))); return z > 0 ? 1 - p : p }
const clamp = (x, lo, hi) => Math.max(lo, Math.min(hi, x))

// What an unknown is at one point `u` of its range, from 0 to 1. A half is its likely value.
export function at(u, ask) {
  if (ask.kind === 'yes') return u < ask.share
  if (ask.kind === 'one of') {
    if (u === 0.5) return 0
    if (ask.even) return Math.min(ask.of.length - 1, Math.floor(u * ask.of.length))
    let k = 0; for (let left = u * (1 - 0.5 ** ask.of.length), part = 0.5; k < ask.of.length - 1 && left > part; k++) { left -= part; part /= 2 }
    return k
  }
  if (ask.kind === 'number') { const x = ask.low + u * (ask.high - ask.low); return ask.whole ? Math.round(x) : Math.round(100 * x) / 100 }   // as an agent writes it, and the same in every engine, which differ in the last digit of a logarithm
  const { low, high, known } = ask
  const n = known ? low + Math.floor(u * (high - low + 1)) : (ask.inner ? HABITS.inner : HABITS.list)[Math.min(9, Math.floor(u * 10))]
  return clamp(Math.round(n * (ask.fade ?? 1)), low, high)
}

// A world answers every unknown. In a sampled one each unknown has a leaning for the whole play, which the agents of a
// role share, and each agent its own swing about it: finders of one run find much or little together.
export function world({ seed = null, fixed = {}, every = {} } = {}) {
  const leaning = new Map(), r = seed === null ? null : random(seed)
  return {
    leaning, r,
    value(key, ask) {
      if (Object.hasOwn(fixed, key)) return fixed[key]
      if (ask.kind in every) { const v = every[ask.kind]; return ask.kind === 'one of' ? Math.min(v, ask.of.length - 1) : ask.kind === 'list' ? clamp(v, ask.low, ask.high) : ask.kind === 'number' ? at(v, ask) : v }
      if (!r) return at(0.5, ask)
      let z = leaning.get(key), swing = z
      if (z === undefined) leaning.set(key, swing = normal(r)); else swing = 0.7 * z + 0.714 * normal(r)
      return at(clamp(hundredth(swing), 1e-6, 1 - 1e-6), ask)
    },
    seconds: () => HABITS.seconds * (r ? Math.exp(HABITS.spread * normal(r)) : 1),
  }
}

const NUMBER = { one: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10, twelve: 12, fifteen: 15, twenty: 20 }
const count = w => NUMBER[w?.toLowerCase()] ?? +w
const N = String.raw`(\d{1,3}|one|two|three|four|five|six|seven|eight|nine|ten|twelve|fifteen|twenty)`

// How many the script's own words ask for: "return the top 4-6 results" bounds `results`, and so does its description.
function asked(name, described, prompt, alone) {
  const stem = name.split(/(?=[A-Z])|_/).pop().toLowerCase().replace(/(ies|es|s)$/, '')
  const read = (text, tail) => {
    const find = head => new RegExp(head + tail, 'i').exec(text)
    let m = find(String.raw`\b${N}\s*(?:-|–|to|or)\s*${N}\s+`); if (m) return [count(m[1]), count(m[2])]
    m = find(String.raw`\b(?:at most|up to|no more than|max(?:imum)?(?: of)?|limit(?:ed)? to|cap(?:ped)? at|top)\s+${N}\s+`); if (m) return [0, count(m[1])]
    m = find(String.raw`\b(?:exactly|generate|produce|return|write|pick|list|into|propose|choose|select|draft)\s+(?:the\s+|exactly\s+)?${N}\s+`)
    if (m && count(m[1]) > 1 && !/^\W*(per|for (each|every))\b/.test(text.slice(m.index + m[0].length))) return [count(m[1]), count(m[1])]
    return null
  }
  const own = described && read(described, ''); if (own) return own
  const named = stem.length > 2 && prompt ? read(prompt, String.raw`(?:[\w-]+\s+){0,4}?${stem}`) : null; if (named || !alone) return named
  // The answer's one list, under another word than its own: "return at most 40 paths", for `files`.
  const m = new RegExp(String.raw`\b(?:return|report|list|give|pick|select|find|name)\W+(?:\w+\W+){0,3}?(?:at most|up to|no more than)\s+${N}\b`, 'i').exec(prompt)
  return m ? [0, count(m[1])] : null
}

// Every text an agent gives carries its number, so that it is known again in a later prompt: ⟦12⟧findings[0].title
export const mark = (id, path) => `⟦${id}⟧${path}`
// The engine's own, kept before a script can put others in their place.
export const EXEC = RegExp.prototype.exec
const PARSE = JSON.parse
export const marks = text => { const all = [], re = /⟦(\w+)⟧/g; text = String(text); for (let m; (m = EXEC.call(re, text));) all.push(m[1]); return all }
const PLACE = /(file|path|dir|folder|module|package|page|area|group|category|component|source|scope|repo|theme)s?$/i
const FAULT = /^(no|not)?_?(block|fail|flag|broken|stale|defect|missing|error|has(issue|bug|error|problem|conflict)|skip|risk|needs|regress|duplicate|already|empty|unsafe|violat|drift|timed|abort|critical|dangerous)/i

// The items a prompt asks about, when the answer is to say something of each: "one verdict for each of these". They are
// known by the key they carry (`id`, `file`), in a list the script put into the prompt as JSON or under numbers.
const KEY = /^(id|idx|index|i|n|no|num|number|key|slug|ref|name|file|path|url|title|claim|item)$|[a-z](Id|Index|_id)$/
function askedOf(call, item) {
  const has = Object.keys(item?.properties ?? {}), key = has.find(k => KEY.test(k)); if (!key || call.prompt.length > 300000) return null
  const text = call.prompt, judged = has.some(k => item.properties[k]?.type === 'boolean' || item.properties[k]?.enum); let best = null
  for (let i = text.indexOf('[{'), tries = 0; i >= 0 && tries < 30; i = text.indexOf('[{', i + 1), tries++) {
    let depth = 0, quoted = false, j = i
    for (; j < text.length; j++) { const c = text[j]; if (quoted) { if (c === '\\') j++; else if (c === '"') quoted = false } else if (c === '"') quoted = true; else if (c === '[' || c === '{') depth++; else if ((c === ']' || c === '}') && !--depth) break }
    let list; try { list = PARSE(text.slice(i, j + 1)) } catch { continue }
    if (list.length > (best?.length ?? 0) && list.every(x => x && typeof x === 'object' && key in x) && has.some(k => !(k in list[0]))) best = list.map(x => x[key])
    i = j
  }
  if (best || !judged || !/^(id|idx|index|i|n|no|num|number|key|ref)$|Id$|_id$|Index$/.test(key)) return best && { key, values: best }
  const rows = [], row = /^[ \t]*(?:[-*] )?[[(#]?(\d{1,4})[\]).:]/gm; for (let m; (m = EXEC.call(row, text));) rows.push(m[1])
  const last = [...rows.keys()].filter(k => +rows[k] <= 1 && +rows[k + 1] === +rows[k] + 1).pop()
  if (last !== undefined) { let n = last + 1; while (n < rows.length && +rows[n] === +rows[n - 1] + 1) n++; best = rows.slice(last, n) }
  const line = EXEC.call(/\b\d{1,4}(?:, ?\d{1,4})+\b/, text); if (line && line[0].split(',').length > (best?.length ?? 0)) best = line[0].split(',').map(x => x.trim())
  return best && { key, values: item.properties[key].type === 'string' ? best : best.map(Number) }
}

// What a path says, kept, because an answer asks it of every field: `a[3].b` stands at the place `a[].b`, and ends in `b`.
const keeping = f => { const kept = new Map(); return path => { let v = kept.get(path); if (v === undefined) kept.set(path, v = f(path)); return v } }
const placeOf = keeping(path => path.replace(/\[\d+\]/g, '[]')), lastOf = keeping(path => /([\w$]+)(?:\[\d+\])*$/.exec(path)?.[1] ?? '')

export function answer(play, call, schema) {
  const { world: w, script } = play, root = schema, { role } = call
  const ask = (path, a) => { const at = placeOf(path), key = `${role.id}|${at}`; if (!role.asks.has(key)) role.asks.set(key, { key, role, path: at, ...a }); return w.value(key, a) }
  const inside = (path, key) => path ? `${path}.${key}` : key
  const last = lastOf
  const yes = (path, name) => ask(path, { kind: 'yes', share: /refut/i.test(name) ? HABITS.refuted : FAULT.test(name) ? HABITS.fault : call.id === 0 ? HABITS.gate : HABITS.yes })
  const pick = (path, of) => of[ask(path, { kind: 'one of', of, even: /severity|priority|kind|type|category|area/i.test(last(path)) })]
  const number = (path, name, whole, low, high) => {
    const held = Object.hasOwn(script.compared.numbers, name) ? script.compared.numbers[name] : []
    const top = high ?? (held.length ? Math.max(...held) <= 1 && !whole ? 1 : Math.max(...held) * 2 || 4 : /confidence|probab|ratio/i.test(name) && !whole ? 1 : 10)
    return ask(path, { kind: 'number', low: low ?? 0, high: Math.max(top, low ?? 0), whole })
  }
  const list = (path, name, item, s = {}) => {
    // The role's own words say it, so they are read once.
    const told = role.told ??= new Map(), place = placeOf(path)
    if (!told.has(place)) told.set(place, asked(name, s.description, call.prompt, !path.includes(']') && Object.values(schema?.properties ?? {}).filter(p => p?.type === 'array').length === 1))
    const said = told.get(place), low = s.minItems ?? 0, high = Math.min(s.maxItems ?? Infinity, 5000)
    // A high cap says where the list ends and not how long it gets.
    const cap = Math.min(high, said && !said[0] ? said[1] : Infinity)
    if (cap > 12 && cap < 5000 && !said?.[0]) return fill(ask(path + '.length', { kind: 'list', inner: path.includes(']'), low, high: cap, known: false, hard: cap, fade: 0.5 ** call.again }))
    const known = !!said || s.maxItems !== undefined
    // Told the most it may give, an agent gives most of it.
    const to = said ? clamp(said[1], low, high) : high, from = s.maxItems === to ? Math.max(low, Math.ceil(HABITS.ofMost * to)) : said ? clamp(said[0], low, high) : low
    const n = ask(path + '.length', { kind: 'list', inner: path.includes(']'), low: known ? from : low, high: to, known, hard: s.maxItems ?? null, fade: 0.5 ** call.again })
    return fill(n)
    function fill(n) { return Array.from({ length: n }, (_, i) => {
      const kept = play.given.get(name) ?? (play.given.set(name, []), play.given.get(name))
      // The same thing found by another agent, which a script may drop as a double.
      const own = call.gave ??= new Map(), others = kept.length - (own.get(name) ?? 0)
      if (others && ask(path + ' already given by another agent', { kind: 'yes', share: HABITS.repeat })) return kept.filter(k => k.id !== call.id)[Math.floor((w.r?.() ?? 0) * others)].value
      const value = item(`${path}[${i}]`); kept.push({ id: call.id, value }); own.set(name, (own.get(name) ?? 0) + 1); return value
    }) }
  }
  const text = (path, name) => {
    const of = Object.hasOwn(script.compared.words, name) ? script.compared.words[name] : null
    if (of) return pick(path, [...of, mark(call.id, path)])
    // Several findings of one answer lie in one file.
    if (w.r && PLACE.test(name) && /\]\.[\w$]+$/.test(path)) { const near = call.places[name] ??= []; if (near.length && w.r() < 0.35) return near[Math.floor(w.r() * near.length)]; near.push(mark(call.id, path)) }
    return mark(call.id, path)
  }
  // Where no schema says what stands there, the name does: `files` is a list, `passed` a yes or no.
  const guess = (path, name) => {
    if (Object.hasOwn(script.compared.words, name)) return text(path, name)
    if (/^(is|has|can|should|was)[A-Z_]|^(ok|pass|passed|success|found|done|approved|valid|green|clean|real|ready|confirmed|converged|refuted|blocked|failed)$/.test(name)) return yes(path, name)
    if (/(count|total|score|number|confidence)$/i.test(name) || Object.hasOwn(script.compared.numbers, name)) return number(path, name, !/confidence/i.test(name))
    if (/[^s]s$/.test(name) && !/^(status|summary|analysis|basis|address|progress|class|process)$/i.test(name)) return list(path, name, p => ghost(p))
    return ghost(path)
  }
  // An answer whose form is not known: it takes the form it is used in.
  const ghost = path => {
    const own = {}, asText = () => mark(call.id, path || 'text')
    return new Proxy(function () {}, {
      get(_, key) {
        if (key === 'then') return undefined
        if (key === Symbol.toPrimitive || key === 'toString' || key === 'toJSON' || key === 'valueOf') return asText
        if (key === 'length' || key === Symbol.iterator || (typeof key === 'string' && key in Array.prototype && !(key in String.prototype))) { own['[]'] ??= list(path, last(path) || 'items', p => ghost(p)); const v = own['[]'][key]; return typeof v === 'function' ? v.bind(own['[]']) : v }
        if (typeof key !== 'string') return undefined
        if (key in String.prototype) {   // a method of a text, or a field that an agent named like one: called it is the first, and put into a prompt the second
          const v = asText()[key]; if (typeof v !== 'function') return v
          const method = v.bind(asText()); method.toString = method.toJSON = method[Symbol.toPrimitive] = () => mark(call.id, inside(path, key)); return method
        }
        return Object.hasOwn(own, key) ? own[key] : own[key] = guess(inside(path, key), key)
      },
      has: () => true, ownKeys: () => ['prototype'], getOwnPropertyDescriptor: (t, k) => Reflect.getOwnPropertyDescriptor(t, k),
    })
  }
  const make = (s, path, deep = 0) => {
    const name = last(path)
    if (s?.$ref) { let to = root; for (const k of s.$ref.replace(/^#\//, '').split('/')) to = to?.[k]; return deep > 6 ? null : make(to, path, deep + 1) }
    if (!s || typeof s !== 'object') return guess(path, name)
    if ('const' in s) return s.const
    if (Array.isArray(s.enum)) return s.enum.length === 1 ? s.enum[0] : pick(path, s.enum)
    const ways = s.anyOf ?? s.oneOf; if (ways) { const real = ways.filter(x => x?.type !== 'null'); return make(real[real.length > 1 ? ask(path + ' form', { kind: 'one of', of: real.map((_, i) => i) }) : 0], path, deep + 1) }
    if (s.allOf) return Object.assign({}, ...s.allOf.map(x => make(x, path, deep + 1)))
    const type = Array.isArray(s.type) ? s.type.find(t => t !== 'null') : s.type ?? (s.properties ? 'object' : s.items ? 'array' : undefined)
    if (type === 'object') return s.properties ? Object.fromEntries(Object.entries(s.properties).map(([k, v]) => [k, make(v, inside(path, k), deep)])) : s.additionalProperties && typeof s.additionalProperties === 'object'
      ? Object.fromEntries(list(path, name, p => p, s).map(p => [mark(call.id, p), make(s.additionalProperties, p, deep + 1)])) : ghost(path)
    if (type === 'array') {
      const of = path.includes(']') ? null : askedOf(call, s.items)
      if (of) return of.values.slice(0, s.maxItems ?? Infinity).map((v, i) => ({ ...make(s.items, `${path}[${i}]`, deep), [of.key]: v }))
      return list(path, name, p => make(s.items, p, deep), s)
    }
    if (type === 'boolean') return yes(path, name)
    if (type === 'number' || type === 'integer') return number(path, name, type === 'integer', s.minimum ?? s.exclusiveMinimum, s.maximum ?? s.exclusiveMaximum)
    if (type === 'null') return null
    if (type === 'string') return text(path, name)
    return guess(path, name)
  }
  return { make: () => schema ? make(schema, '') : mark(call.id, 'text'), ghost, ask, list }
}

// A string that a pattern fits, for a script that reads its agent's prose with one. Each choice is asked of `choose`.
export function fitting(source, choose, filler) {
  let i = 0
  const CLASS = { d: '3', w: 'w', s: ' ', S: 'x', W: '-', D: 'x', b: '', B: '', n: '\n', t: '\t' }
  const one = () => {
    const c = source[i++]
    if (c === '\\') return CLASS[source[i++]] ?? source[i - 1]
    if (c === '.') return 'x'
    if (c === '^' || c === '$') return ''
    if (c === '[') {
      const not = source[i] === '^'; let body = ''; if (not) i++
      while (i < source.length && (source[i] !== ']' || !body)) { if (source[i] === '\\') body += source[i++]; body += source[i++] } i++
      if (not) return ['x', ' ', '3', '\n'].find(x => !body.includes(x)) ?? 'x'
      if (/\\s\\S|\\S\\s/.test(body)) return 'x'
      return body[0] === '\\' ? CLASS[body[1]] ?? body[1] : body[0]
    }
    if (c === '(') {
      let silent = false
      if (source[i] === '?') { const m = /^\?(?:<[A-Za-z]\w*>|:|[=!]|<[=!])/.exec(source.slice(i))[0]; i += m.length; silent = /[=!]$/.test(m) }
      const s = any(); i++; return silent ? '' : s
    }
    return c
  }
  const run = () => {
    let out = ''
    while (i < source.length && source[i] !== '|' && source[i] !== ')') {
      const from = i, s = one(), wide = /^(\.|\[\^|\[\\s\\S|\[\\S\\s|\\S)/.test(source.slice(from, i)), q = /^(?:[*+?]|\{(\d+)(?:,\d*)?\})\??/.exec(source.slice(i))
      if (q) i += q[0].length
      out += q && wide && q[0][0] !== '?' ? filler : q?.[1] ? s.repeat(+q[1]) : s
    }
    return out
  }
  const any = () => { const ways = [run()]; while (source[i] === '|') { i++; ways.push(run()) } return ways.length > 1 ? ways[choose(ways)] : ways[0] }
  return any()
}
