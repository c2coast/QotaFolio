// A workflow's script as the player reads it: what of its text is code, where it launches agents, which words and numbers it
// holds an answer against, and the function that runs it with stand-ins. The script gets the workflow's own functions and
// the language, and every other name that the engine holds is undefined to it.

// The text with every comment and the inside of every string blanked, so that what is left is code at its own place,
// and the strings and templates apart. A template's parts are its fixed words, around what is put into it.
function scan(text) {
  const code = text.split(''), strings = []
  const blank = (a, b) => { for (let i = a; i < b && i < code.length; i++) if (code[i] !== '\n') code[i] = ' ' }
  const plain = raw => raw.replace(/\\(?:u\{?([0-9a-fA-F]+)\}?|(\n)|(.))/g, (_, u, line, c) =>
    u ? String.fromCodePoint(parseInt(u, 16)) : line ? '' : ({ n: '\n', t: '\t', r: '\r' })[c] ?? c)
  let i = 0, before = ''
  const walk = inside => {
    let depth = 0
    while (i < text.length) {
      const c = text[i], two = c + text[i + 1], from = i
      if (two === '//') { while (i < text.length && text[i] !== '\n') i++; blank(from, i); continue }
      if (two === '/*') { i = text.indexOf('*/', i + 2); i = i < 0 ? text.length : i + 2; blank(from, i); continue }
      if (c === '"' || c === "'") {
        for (i++; i < text.length && text[i] !== c; i++) if (text[i] === '\\') i++
        strings.push({ at: from, end: ++i, parts: [plain(text.slice(from + 1, i - 1))] }); blank(from + 1, i - 1); before = c; continue
      }
      if (c === '`') {
        const parts = []; let part = ++i
        const close = () => { parts.push(plain(text.slice(part, i))); blank(part, i) }
        while (i < text.length && text[i] !== '`') {
          if (text[i] === '\\') i += 2
          else if (text[i] === '$' && text[i + 1] === '{') { close(); i += 2; before = '{'; walk(true); part = ++i }
          else i++
        }
        close(); strings.push({ at: from, end: ++i, parts }); before = c; continue
      }
      if (c === '/' && (/^$|[(,=:[!&|?{};+\-*%<>~^}]$/.test(before) || /^(return|typeof|case|in|of|await|else|do|void)$/.test(before))) {
        for (let set = false, j = i + 1; j < text.length && text[j] !== '\n'; j++) {
          if (text[j] === '\\') j++
          else if (text[j] === '[') set = true
          else if (text[j] === ']') set = false
          else if (text[j] === '/' && !set) { i = j + 1; break }
        }
        if (i > from) { blank(from + 1, i - 1); before = ')'; continue }
      }
      if (inside && c === '{') depth++
      if (inside && c === '}' && !depth--) return
      const word = /[\w$]/.test(c) ? /^[\w$]+/.exec(text.slice(i, i + 200))[0] : c
      if (word.trim()) before = word
      i += word.length
    }
  }
  walk(false)
  return { code: code.join(''), strings }
}

const closing = (code, open) => {
  const pair = { '(': ')', '{': '}', '[': ']' }[code[open]]
  for (let i = open, depth = 0; i < code.length; i++) {
    if (code[i] === code[open]) depth++
    else if (code[i] === pair && !--depth) return i
  }
  return -1
}

// What the script compares a name with: the words it looks for in `status`, the numbers it holds `score` against.
// Where a schema declares no enum, these are the values that matter.
function compared(code, strings) {
  const words = {}, numbers = {}, at = new Map(strings.map(s => [s.at, s])), ends = new Map(strings.map(s => [s.end, s]))
  const add = (into, name, value) => { const l = into[name] = Object.hasOwn(into, name) ? into[name] : []; if (!l.includes(value)) l.push(value) }
  const put = (name, s) => { if (s && s.parts.length === 1 && s.parts[0]) add(words, name, s.parts[0]) }
  const tidy = String.raw`(?:\s*\??\.\s*(?:toLowerCase|toUpperCase|trim)\(\))*`
  for (const m of code.matchAll(new RegExp(String.raw`([\w$]+)${tidy}\s*[!=]==?\s*(?=['"\x60])`, 'g')))
    if (!/typeof\s+[\w$.?]*$/.test(code.slice(Math.max(0, m.index - 60), m.index))) put(m[1], at.get(m.index + m[0].length))
  for (const s of strings) { const m = /^\s*[!=]==?\s*(?!typeof)(?:[\w$]+\??\.)*([\w$]+)/.exec(code.slice(s.end, s.end + 80)); if (m) put(m[1], s) }
  for (const m of code.matchAll(/\]\s*\.includes\(\s*(?:[\w$]+\??\.)*([\w$]+)/g)) {
    let open = m.index; while (open > 0 && code[open] !== '[') open--
    for (const s of strings) if (s.at > open && s.end <= m.index) put(m[1], s)
  }
  for (const m of code.matchAll(/\bswitch\s*\(\s*(?:[\w$]+\??\.)*([\w$]+)\s*\)\s*\{/g)) {
    const end = closing(code, m.index + m[0].length - 1)
    for (const s of strings) if (s.at > m.index && s.end < end && /\bcase\s*$/.test(code.slice(m.index, s.at))) put(m[1], s)
  }
  for (const m of code.matchAll(/([\w$]+)\s*(?:>=|<=|>|<|[!=]==)\s*(\d+(?:\.\d+)?)/g)) if (m[1] !== 'length' && !/^\d/.test(m[1])) add(numbers, m[1], +m[2])
  return { words, numbers }
}

// The script made ready to play: each call of agent, parallel and pipeline says which place of the text it stands at,
// and each turn of a loop passes a counter, so that a loop that never ends is seen and not waited for.
export function ready(text, name) {
  const { code, strings } = scan(text), line = at => text.slice(0, at).split('\n').length, sites = [], loops = [], edits = []
  if (/\bimport\s*\(/.test(code)) throw new Error('the runtime refuses a script that loads a module with import()')
  for (const m of code.matchAll(/(^|[^.\w$])(agent|parallel|pipeline)(\s*\()/g)) {
    const at = m.index + m[1].length
    if (/(function|const|let|var)\s*$/.test(code.slice(Math.max(0, at - 12), at))) continue
    edits.push([at, at + m[2].length, `__at(${sites.length},${m[2]})`]); sites.push({ what: m[2], at, line: line(at) })
  }
  for (const m of code.matchAll(/(^|[^.\w$])(while|for)(\s+await)?\s*\(/g)) {
    const open = m.index + m[0].length - 1, close = closing(code, open), head = code.slice(open + 1, close), at = m.index + m[1].length
    if (close < 0) continue
    const turn = `__turn(${loops.length})`
    if (m[2] === 'while') edits.push([open + 1, open + 1, `${turn}&&(`], [close, close, ')'])
    else {
      let depth = 0, parts = []
      for (let i = 0; i < head.length; i++) { if ('([{'.includes(head[i])) depth++; else if (')]}'.includes(head[i])) depth--; else if (head[i] === ';' && !depth) parts.push(open + 1 + i) }
      if (parts.length !== 2) continue
      edits.push(code.slice(parts[0] + 1, parts[1]).trim() ? [parts[0] + 1, parts[0] + 1, `${turn}&&(`] : [parts[0] + 1, parts[0] + 1, turn])
      if (code.slice(parts[0] + 1, parts[1]).trim()) edits.push([parts[1], parts[1], ')'])
    }
    loops.push({ line: line(at), head: text.slice(at, close + 1).replace(/\s+/g, ' ').slice(0, 120) })
  }
  const meta = /(^|\n)(\s*)export\s+(?=const\s+meta\b)/.exec(code)
  if (meta) edits.push([meta.index + meta[1].length, meta.index + meta[0].length, ''])
  let run = text
  for (const [a, b, s] of edits.sort((x, y) => y[0] - x[0] || y[1] - x[1])) run = run.slice(0, a) + s + run.slice(b)
  const say = key => strings.find(s => new RegExp(String.raw`\b${key}\s*:\s*$`).test(code.slice(Math.max(0, s.at - 30), s.at)))?.parts[0]
  const asks = [...new Set([...code.matchAll(/\bargs\s*\??\.\s*([\w$]+)/g)].map(m => m[1]))].filter(k => !['length', 'map', 'filter', 'trim', 'slice', 'forEach', 'join'].includes(k))
  const templates = strings.filter(s => s.parts.length > 1 && /\p{L}{2}/u.test(s.parts.join('')) && s.parts.join('').length < 80)
    .map(s => ({ form: s.parts.join('*'), like: new RegExp('^' + s.parts.map(p => p.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('[\\s\\S]*?') + '$'), fixed: s.parts.join('').length }))
    .sort((a, b) => b.fixed - a.fixed)
  return { name: say('name') ?? name ?? 'workflow', does: say('description') ?? '', text, code, run, sites, loops, asks, templates, literals: new Set(strings.filter(s => s.parts.length === 1).map(s => s.parts[0])), compared: compared(code, strings) }
}

// The language's own names. Whatever else the engine holds (the disk, the network, a clock) and the script names, it
// finds to be undefined, as in the runtime, which is the language and the workflow's functions and nothing more.
const LANGUAGE = new Set(('Object Array String Number Boolean Symbol BigInt JSON Promise Map Set WeakMap WeakSet WeakRef RegExp Error AggregateError EvalError RangeError ReferenceError '
  + 'SyntaxError TypeError URIError Reflect Proxy Intl ArrayBuffer DataView Int8Array Uint8Array Uint8ClampedArray Int16Array Uint16Array Int32Array Uint32Array Float32Array Float64Array '
  + 'BigInt64Array BigUint64Array Iterator parseInt parseFloat isNaN isFinite encodeURIComponent decodeURIComponent encodeURI decodeURI escape unescape undefined NaN Infinity').split(' '))
const Make = Function
export const KINDS = [Make, (async () => {}).constructor, (function* () {}).constructor, (async function* () {}).constructor]
const withheld = script => [...new Set(['globalThis', 'eval', 'Function', ...(script.code.match(/[A-Za-z_$][\w$]*/g) ?? [])])].filter(name => {
  if (LANGUAGE.has(name) || GIVEN.includes(name)) return false
  try { Make(name, ''); return Make(`return typeof ${name}`)() !== 'undefined' } catch { return false }
})
const GIVEN = ['args', 'agent', 'parallel', 'pipeline', 'phase', 'log', 'budget', 'workflow', 'Date', 'Math', '__at', '__turn']
const unavailable = what => () => { throw new Error(`${what} is unavailable in workflow scripts (breaks resume)`) }
export const still = {
  Date: class extends Date { constructor(...a) { if (!a.length) unavailable('new Date()')(); super(...a) } static now() { unavailable('Date.now()')() } },
  Math: Object.create(Math, { random: { value: unavailable('Math.random()') } }),
}
export const compile = script => {
  try {
    KINDS[1](script.run)   // alone first, so that a brace too many is a mistake in it and does not end the function below
    const names = withheld(script), f = Make(...names, ...GIVEN, `return async () => { 'use strict';${script.run}\n}`); return script.start = give => f.call(Object.create(null), ...names.map(() => undefined), ...GIVEN.map(k => give[k]))
  } catch (e) { throw new Error(`the script does not parse: ${e.message}`) }
}
