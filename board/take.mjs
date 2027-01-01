// Reads a body of work in: everything a program can know of it before any mind does.
//
//   take({ paths, text, root, words })   { intake, page, disk }: SHAPES.md, section 2, the page an expert reads in place of the
//                                        sources, and the ground it was read from
//
// How far it follows is the one thing that decides whether the page is any good:
//   the work       what is handed in, a page handed in by a line that is nothing but its path, a page that a hand-in of a
//                  few lines orders read, and the parts of any page that the work sends its reader to by name.
//                  It is itemised, counted and searched for what is open.
//   the consulted  every other page of text the work names. Its size is taken and its names are looked up, and no more.
//   the rest       guides, code, data, and what a consulted page names. It has a name and a size.
// What may be opened at all is said in take/disk.mjs.
// The parts: take/disk.mjs (the ground), take/read.mjs (blocks and items), take/names.mjs (is it
// there), take/counts.mjs (how many, what is open), take/page.mjs (the page), tokens.mjs (Claude's tokens, no network).
import * as path from './path.mjs'
import { openDisk, BINARY, REFUSED } from './take/disk.mjs'
import { blocks, items, openings, fields, plain, sentences, headSends, saysNot, sendsTo } from './take/read.mjs'
import { findNames, makeJudge } from './take/names.mjs'
import { counts, sets, opens, disagree } from './take/counts.mjs'
import { page } from './take/page.mjs'
import { PER_CHAR, tokens } from './tokens.mjs'

const READ = /^(?:[^"“>]{0,60}[\s(*/,;:]|\W*)(?:read|re-read|open|follow|work through|start (?:with|from))\b/i   // an order to read, and not a word of somebody quoted
const orders = t => READ.test(t.replace(/`[^`]*`/g, '``'))
const WHOLE = /\b(?:whole|in full|line by line|before anything|before you (?:start|begin|touch)|first)\b/i
const GUIDE = /\/(?:skills|agents|commands|plugins|playbooks|ondemand|pstack|rules)\/|(?:^|\/)(?:CLAUDE|AGENTS|SKILL|MEMORY|CONTRIBUTING|LICENSE|CHANGELOG)[^/]*$/
const TEXT = /\.(?:md|mdx|txt|markdown|rst)$/i
const CODE = /\.(?:[cm]?[jt]sx?|swift|py|rb|go|rs|java|kts?|c|h|mm?|cpp|sh|zsh|bash|sql|css|scss|html|ya?ml|toml|plist|xcconfig)$|(?:^|\/)(?:Makefile|Dockerfile)$/i
const MOST = { pages: 60, tokens: 400000, folder: 12 }   // the reading of one hand-in never grows past this

/** Whether a page holds paths and nothing else. */
const isList = s => s.body.split('\n').every(l => !l.trim() || /^[\s>*+-]*`?[~.\w/-][^\s`]*[/.][^\s`]*`?\s*$/.test(l))

export function take({ paths = [], text, root, words = [] }) {
  const disk = openDisk({ root })
  const sources = [], unread = new Map(), links = []
  let judge, read = 0
  // past 60,000 characters one number is near enough, and it is all there is for a file that may not be opened
  const weigh = f => { if (f.dir || BINARY.test(f.path)) return null; if (f.tokens === undefined) { const t = f.bytes > 3e6 ? '\0' : f.read(); f.tokens = t === null ? Math.round(f.bytes * PER_CHAR) : t.includes('\0') ? null : t.length > 60000 ? Math.round(t.length * PER_CHAR) : tokens(t) } return f.tokens }

  const sort = f => {
    if (f.dir) return 'folder'
    if (f.secret) return 'secret'
    if (BINARY.test(f.path)) return 'data'
    if (GUIDE.test(f.path)) return 'guide'
    if (TEXT.test(f.path)) return f.bytes > 3e6 ? 'data' : 'work'   // a page past that is a log, and longer than any reading
    if (/\.[cm]?js$/.test(f.path) && f.bytes < 4e5 && /export const meta\b/.test(f.read() ?? '') && /\b(?:agent|parallel|pipeline)\(/.test(f.read())) return 'workflow'
    return CODE.test(f.path) ? 'code' : 'data'
  }
  function open(f, depth, namedBy, told, level) {        // one page comes in, if it may be opened
    const body = f.read(); if (body === null) return leave(f, f.secret ? 'secret' : 'may not be read', namedBy)
    const n = tokens(body); read += n
    const s = { id: `S${sources.length + 1}`, path: f.path, role: sort(f) === 'workflow' ? 'workflow' : 'work', chars: body.length, lines: body.split('\n').length, tokens: n, depth, namedBy, ordered: told, level, body, blocks: blocks(body) }
    s.fields = fields(s.blocks)
    s.done = /^\W*(?:done|landed|closed|merged|complete|finished|in\b)/i.test(s.fields.status?.text ?? '')
    sources.push(s); return s
  }
  const leave = (f, why, namedBy) => { const u = unread.get(f.path); if (!u) unread.set(f.path, { file: f, why, namedBy: [namedBy] }); else if (!u.namedBy.includes(namedBy)) u.namedBy.push(namedBy) }
  const has = f => sources.find(s => s.path === f.path)

  // what was handed in
  const first = f => { if (f && !f.dir && !has(f)) { f.handIn(); open(f, 0, null, true, 'work') } }
  if (text !== undefined) sources.push({ id: 'S1', path: null, role: 'work', chars: text.length, lines: text.split('\n').length, tokens: tokens(text), depth: 0, namedBy: null, ordered: true, level: 'work', body: text, blocks: blocks(text), fields: {} })
  for (const p of paths) {
    const f = disk.look(path.resolve(p)) ?? disk.look(path.resolve(root, p)); if (!f) throw new Error(disk.refused.size ? `${p} may not be read. ${REFUSED}` : `Nothing stands at ${p}.`)
    f.handIn()
    if (!f.dir) first(f)
    else for (const n of f.names().sort()) { const g = disk.look(path.join(f.path, n)); if (g && !g.dir && sort(g) === 'work' && sources.length < MOST.pages) first(g); else if (g) leave(g, g.dir ? 'a folder in the folder handed in' : sort(g), null) }
  }
  if (!sources.length) {                           // an empty sheet would read as a clean answer
    const shut = [...unread.values()].filter(u => u.why === 'secret').map(u => path.basename(u.file.path))
    if (shut.length) throw new Error(`Nothing was read: ${shut.join(', ')} has a name that secrets go by, and such a file is never opened. Hand in the pages that say the work, or its words.`)
    const held = [...unread.values()].map(u => path.basename(u.file.path) + (u.file.dir ? '/' : ''))
    if (disk.refused.size) throw new Error(`Nothing was read, because ${disk.shut().join(', ')} may not be read. ${REFUSED}`)
    throw new Error(`Nothing was read: ${paths.join(', ') || 'nothing was handed in'}${paths.length ? ` has no page of text at its top${held.length ? `. It holds ${held.slice(0, 12).join(', ')}${held.length > 12 ? ` and ${held.length - 12} more` : ''}` : ''}` : ''}. Hand in the pages that say the work, the folder they stand in, or the words themselves as its text.`)
  }
  judge = makeJudge(disk, sources)

  const parts = new Map()
  const point = (src, b, by) => {                 // a part of a page that the work sends its reader to
    src.level = 'work'
    const key = `${src.id}:${b.line}`; if (parts.has(key)) { const p = parts.get(key); if (!p.namedBy.includes(by)) p.namedBy.push(by); return }
    const i = src.blocks.indexOf(b), j = src.blocks.findIndex((x, k) => k > i && (b.form === 'heading' ? x.form === 'heading' && x.level <= b.level : x.form === 'heading' || (x.form === b.form && (x.indent ?? 0) <= (b.indent ?? 0)) || b.form === 'row'))
    const to = j < 0 ? src.lines : src.blocks[j].line - 1
    parts.set(key, { source: src.id, line: b.line, to, title: (b.form === 'number' ? `${b.n}. ` : '') + plain(b.text).slice(0, 90), tokens: tokens(src.body.split('\n').slice(b.line - 1, to).join('\n')), namedBy: [by] })
  }
  const partsOf = s => [...parts.values()].filter(p => p.source === s.id && p.to - p.line < s.lines - 3)
  const inPart = (s, line) => { const ps = partsOf(s); return !ps.length || ps.some(p => line >= p.line && line <= p.to) }
  // the numbered pieces it sends its reader to: "the P14 section", "decision 31", "section 9 of the README"
  const pieces = s => { for (const b of s.blocks) if (inPart(s, b.line)) for (const x of sentences(b.text)) {
    const t = plain(x.text), by = `${s.id}:${b.line}`, list = /\bread\b/i.test(b.under.at(-1) ?? '')
    if (s.namedBy && !list && !(READ.test(t) && (b.form === 'number' || WHOLE.test(t))) && !/\bnext is\b/i.test(t)) continue
    const files = links.filter(l => l.from === s && l.n.block === b).map(l => sources.find(y => y.path === l.path)).filter(Boolean)
    const from = s.namedBy && !READ.test(t) && !list ? t.slice(t.search(/\bnext is\b/i)) : t
    for (const m of from.matchAll(/\b([Ss]ections?|[Dd]ecisions?|[Pp]hase|[Tt]ickets?|[Ss]teps?|[Ii]tems?|[Mm]ilestone) (\d+\w?)(?: (?:and|to) (\d+))?|\b([A-Z]{1,3}\d{1,3})\b/g)) for (const id of [m[2], m[3], m[4]].filter(Boolean)) {
      const word = m[1]?.toLowerCase().replace(/s$/, ''); if (list && word !== 'section' && s.namedBy && !READ.test(t) && !/\bnext is\b/i.test(t)) continue
      const pool = word === 'section' ? files : sources.filter(y => y !== s && y.namedBy)
      const esc = id.replace(/\W/g, '\\$&'), head = new RegExp(m[4] ? `^\\W*${esc}\\b` : word === 'section' ? `^(?:section )?${esc}[.):\\s]` : `^(?:${word} ${esc}\\b|${esc}[.):])`, 'i')
      for (const y of pool) {
        const hit = y.blocks.find(z => z.form === 'heading' && head.test(z.text) && (m[4] || word === 'section' || z.level === 1 || new RegExp(`^${word}`, 'i').test(z.text))) ?? y.blocks.find(z => z.form === 'text' && z.text.startsWith('**') && head.test(z.text.slice(2))) ?? (word && word !== 'section' ? y.blocks.find(z => z.form === 'number' && z.n === +id && z.under.some(h => new RegExp(`\\b${word}s\\b`, 'i').test(h))) : null)
        if (hit) { point(y, hit, by); break }
      }
    }
  } }
  // a part named by its heading: 'read "How a phase is built" first'
  const headed = (s, ns) => { for (const n of ns) if (inPart(s, n.line) && n.kind === 'quote' && (READ.test(n.sentence) || !s.namedBy)) {
    const beside = ns.filter(m => m.block === n.block && m.kind === 'path' && m.file).map(m => has(m.file)).filter(x => x && x !== s), got = judge.judge(n, s, beside)
    if (got?.part?.source.namedBy && (beside.includes(got.part.source) || (READ.test(n.sentence) && got.exact))) point(got.part.source, got.part.block, `${s.id}:${n.line}`)
  } }

  // what it points to, one step at a time; the second step stays in the folders the first ones stand in
  const near = f => disk.inside(f.path) || sources.some(s => s.path && s.depth < 2 && path.dirname(s.path).split('/').length > 4 && f.path.startsWith(path.dirname(s.path) + '/')) || [...judge.named].some(d => f.path.startsWith(d + '/'))
  const found = []                                // every name, with its source
  for (let i = 0; i < sources.length; i++) {
    const s = sources[i], ns = findNames(s)
    const order = [...ns.filter(n => n.kind === 'path' && /^[~/]/.test(n.word)), ...ns.filter(n => n.kind === 'path' && !/^[~/]/.test(n.word))]
    const again = n => { const ss = sentences(n.block.text).map(x => plain(x.text)), i = ss.indexOf(n.sentence); return i >= 0 && /\bread (?:those|these|them|all|both)\b/i.test(ss[i + 1] ?? '') }   // "… are in a, b and c. Read those three whole."
    const waiting = [], rows = s.body.split('\n'), few = !s.namedBy && s.tokens < 1000
    for (const n of order) {
      const f = judge.resolve(n.word, s, n.block); n.file = f && !f.glob ? f : null
      if (!n.file) continue
      if (f.dir && f.path !== disk.top && f.path !== disk.home && f.path.split('/').length > 4) judge.named.add(f.path)
      n.block.beside ??= new Set(); if (f.dir) n.block.beside.add(f.path); else n.block.beside.add(path.dirname(f.path)).add(path.dirname(path.dirname(f.path)))
      if (s.path === f.path) continue
      const head = n.block.under.at(-1) ?? '', quoted = /^\s*>/.test(rows[n.block.line - 1])
      const handed = !s.namedBy && rows[n.line - 1].replace(/^[\s>*+-]+|[`\s]+/g, '') === n.word
      const told = ((orders(n.sentence) || again(n)) && !quoted) || /\b(?:read|start)\b/i.test(head) || handed
      // What lies outside the work's folder is opened on a plain order alone, or where a page is nothing but a list of what is handed over.
      const sent = sendsTo(n.sentence, n.word) || (again(n) && !saysNot(n.sentence)) || (headSends(head) && !saysNot(n.sentence)) || (handed && (s.path === null || isList(s)))
      if (sent && !quoted && s.level === 'work') f.grant()
      waiting.push({ n, f, told, handed, whole: told && (WHOLE.test(n.sentence) || WHOLE.test(head) || again(n)) })
    }
    for (const { n, f, told, whole, handed } of waiting) {
      const kind = sort(f), by = `${s.id}:${n.line}`
      links.push({ from: s, n, path: f.path, told, whole })
      if (has(f)) { has(f).ordered ||= told; continue }
      if (f.dir) {                                // a folder: its own page, and the rest of it where it is small
        if (!s.namedBy && f.path !== disk.top && !GUIDE.test(f.path + '/')) {
          if (handed) for (const x of f.names()) { const g = disk.look(path.join(f.path, x)); if (g && !g.dir) g.grant() }
          const inside = f.names().map(x => disk.look(path.join(f.path, x))).filter(x => x && !x.dir && x.may() && sort(x) === 'work' && x.bytes < 2e5)
          for (const g of inside) if (!has(g) && (inside.length <= MOST.folder || /\/README\.md$/.test(g.path))) open(g, 1, by, handed, handed ? 'work' : 'consulted')
        }
        leave(f, 'folder', by); continue
      }
      const why = kind !== 'work' && kind !== 'workflow' ? kind : s.level !== 'work' || s.depth >= 2 ? 'named by a page that is only consulted' : !inPart(s, n.line) ? 'named in parts the work does not point to' : s.depth && !near(f) ? 'outside the folders of this work' : s.depth && !told && !partsOf(s).length ? 'named in passing' : sources.length >= MOST.pages || read + weigh(f) > MOST.tokens ? 'past the limit of one reading' : !f.may() ? 'outside the folder of the work, and not ordered read' : null
      if (why) leave(f, why, by); else { unread.delete(f.path); open(f, handed ? 0 : s.depth + 1, by, told, handed || (few && told) ? 'work' : 'consulted') }
    }
    for (const n of ns) found.push([n, s])
    if (s.level === 'work' && s.depth < 2) { pieces(s); headed(s, ns) }   // so that a page is followed only from the parts it was named for
  }
  for (const u of [...unread.keys()]) if (has({ path: u })) unread.delete(u)

  // is each name there
  judge.prepare(found.map(([n]) => n))
  const rows = new Map(), filesOf = new Map()   // the files that each paragraph names, and the whole reading's links by where they lead
  for (const [m] of found) if (m.kind === 'path' && m.file) filesOf.set(m.block, [...(filesOf.get(m.block) ?? []), m.file.path])
  const into = new Map(); for (const l of links) into.has(l.path) ? into.get(l.path).push(l) : into.set(l.path, [l])
  for (const [n, s] of found) {
    if (s.level !== 'work' && !['path', 'line', 'symbol', 'skill'].includes(n.kind)) continue
    const beside = [...new Set((filesOf.get(n.block) ?? []).map(p => sources.find(x => x.path === p)).filter(x => x && x !== s))]
    const got = judge.judge(n, s, beside); if (!got) continue
    const by = `${s.id}:${n.line}`, kind = got.kind ?? n.kind
    const key = kind + ' ' + n.word, old = rows.get(key)
    if (old) { if (!old.at.includes(by)) old.at.push(by); if (got.found === true && old.found !== true || got.found === false && old.found === null) Object.assign(old, { found: got.found, note: got.note }); continue }
    rows.set(key, { word: n.word, kind, at: [by], found: got.found, ...(got.chars ? { chars: got.chars } : {}), ...(got.count ? { count: got.count } : {}), note: got.note ?? '' })
    if (got.file && !got.file.dir && !has(got.file) && ['skill', 'agent', 'line'].includes(kind)) leave(got.file, kind === 'line' ? sort(got.file) : 'guide', by)
  }
  const names = [...rows.values()]

  // what it lists, counts and leaves open
  const all = [], claims = [], every = []
  for (const s of sources) if (s.level === 'work') {
    s.items = items(s.blocks, s.done).map(x => ({ ...x, source: s.id })); all.push(...s.items)
    if (s.role === 'workflow') continue
    const dirs = s.dirs = links.filter(l => l.from === s).map(l => disk.look(l.path)).filter(f => f?.dir).map(f => f.path)
    const c = counts(s, disk, judge, dirs); claims.push(...c.claims); every.push(...c.every)
  }
  all.forEach((x, i) => { x.id = `I${i + 1}` })
  const open2 = [...disagree(sources.filter(s => s.level === 'work')), ...sources.filter(s => s.level === 'work' && s.role === 'work' && !s.done).flatMap(opens)]
  const every2 = sets(every, claims, sources.filter(s => s.level === 'work'), disk, judge)

  const intake = {
    root: disk.root,
    sources: [...(words.length ? [{ id: 'S0', path: null, role: 'asked', level: 'asked', rows: words.map(({ at, text }) => ({ at, text })) }] : []), ...sources.map(s => ({ id: s.id, path: s.path, ...(s.path ? {} : { text: s.body }), role: s.role, level: s.level, chars: s.chars, lines: s.lines, tokens: s.tokens, depth: s.depth, namedBy: s.namedBy, ordered: Boolean(s.ordered), ...(Object.keys(s.fields).length ? { fields: Object.fromEntries(Object.entries(s.fields).map(([k, v]) => [k, v.text.slice(0, 300)])) } : {}) }))],
    parts: [...parts.values()],
    items: all.map(({ id, source, line, text, under, form, done, rule, data }) => ({ id, source, line, text, under, form, done, ...(rule ? { rule } : {}), ...(data ? { data } : {}) })),
    names, claims, every: every2, open: open2,
    unread: [...unread.values()].map(u => ({ path: u.file.path, chars: u.file.dir ? null : u.file.bytes, tokens: weigh(u.file), why: u.why, namedBy: u.namedBy, ordered: (into.get(u.file.path) ?? []).some(l => l.whole && l.from.level === 'work' && inPart(l.from, l.n.line)), ...(u.file.dir && !disk.refused.has(u.file.path) ? u.file.closed() ? { closed: true } : { entries: u.file.names().length } : {}) })),
    refused: disk.shut(), gaps: [...disk.gaps], past: disk.hasPast(),
    plays: [],
  }
  return { intake, disk, page: page(intake, { opening: sources.filter(s => !s.namedBy).flatMap(s => openings(s.blocks).map(o => ({ ...o, source: s.id }))), tokens, short: judge.short, home: disk.home }) }
}
