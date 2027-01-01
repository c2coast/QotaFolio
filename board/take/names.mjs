// Finds every name a body of work uses (a path, a line of a file, a symbol, a command, a quoted heading, a skill, an agent)
// and looks each up. It answers true, false or null, and false is kept for what can be shown:
//   this repository held the file, and a commit took it away;  something a letter away stands in its place;
//   its folder is there, the work speaks of it as there, and it is not;  the file ends before the line that is cited.
// Everything else that is not found is null, with what was looked at: a job may be going to make it, or it is another system's.
import * as path from '../path.mjs'
import { SECRETISH } from './disk.mjs'
import { lineAt, sentences, plain } from './read.mjs'

const EXT = 'md|mdx|txt|json|jsonl|ya?ml|toml|csv|tsv|xml|plist|sql|sqlite|db|html|css|scss|js|mjs|cjs|jsx|ts|tsx|mts|swift|py|rb|go|rs|java|kt|kts|c|h|m|mm|cpp|sh|zsh|bash|pbxproj|entitlements|xcconfig|xcstrings|strings|gradle|lock|log|png|jpg|svg|pdf|patch|diff|d\\.ts'
const PATHISH = new RegExp(`^(?:~|\\.{1,2})?/?[\\w.@+\\-*{}\\[\\],]+(?:/[\\w.@+\\-*{}\\[\\], ]+)*/?$`)
const INTEXT = new RegExp(`(?<![\\w/.:@$-])((?:~|\\.{1,2}|/(?:Users|private|tmp|var|opt|etc|Applications|Library|System|usr))/[\\w.@+\\-*/]*[\\w*/]|[\\w.@+-]+(?:/[\\w.@+*-]+)*/?[\\w@+-]+\\.(?:${EXT}))(?![\\w/]|-?[<{$])`, 'g')
const PROGRAM = /^(?:make|cd|cat|node|npm|npx|pnpm|yarn|bun|git|gh|python3?|ruby|bash|sh|zsh|swift|xcodebuild|xcrun|cargo|go|docker|curl|sqlite3|jq|rg|grep|sed|find|ls|df|open|security|supabase|deno|uv|claude|(?:~|\.{1,2})?\/?[\w.-]+(?:\/[\w.-]+)+)\s+(?![\w-]*\/)\S/
const ROOTS = /^\/(?:Users|private|tmp|var|opt|etc|Applications|Library|System|usr|Volumes)\//
const MAKING = /\b(?:write|writes|written to|create[sd]?|make[s]?|build[s]?|new|adds?|draft|generate[sd]?|produce[sd]?|save[sd]?|put[s]? (?:it|them|what|the)|goes? in(?:to)?|will (?:be|hold|have|live|go)|lands? (?:as|in|at)|gets? its own|becomes?|rename[sd]? to|move[sd]? to|extract(?:ed)? (?:to|into)|split into|once it exists|does not exist yet|not there yet|leave[s]?|owns? its)\b|--out\b/i
const GONE = /\b(?:delete[sd]?|remove[sd]?|drop(?:s|ped)?|retire[sd]?|replace[sd]?|gone|no longer|used to|was|were|had|old|former|in (?:his|the) trash|reaped|never|there is no|do(?:es)? not exist)\b/i
const TAKEN = /\b(?:delete[sd]?|remove[sd]?|drop(?:s|ped)?|retire[sd]?|replace[sd]?|gone|no longer|used to|old|former|never)\b/i
const ELSEWHERE = /\b(?:in|of|from|on) (?:the |its |his |their |another )?[\w’' -]{0,30}(?:repositor(?:y|ies)|repo|project|package|upstream|fork|server|machine|gist)\b/i
const BUILTIN = new Set('add-dir agents bug clear compact config context cost doctor exit export fast feedback goal help hooks ide init install-github-app login logout loop mcp memory model mods effort permissions plan plugin plugins pr-comments privacy-settings release-notes reload-plugins remote-control rename resume review rewind sandbox security-review skills stats status statusline tasks terminal-setup todos upgrade usage vim workflows btw copy color branch fork'.split(' '))

const CLOSED = 'a folder outside the work, which is not listed for being named'
const decoded = at => { try { return decodeURI(at) } catch { return at } }   // a stray % is no fault of the whole page

/** How many letters apart two words are, up to 3; two letters that swapped places count once. */
function apart(a, b) {
  if (Math.abs(a.length - b.length) > 2) return 3
  let two = [], one = [...Array(b.length + 1).keys()]
  for (let i = 1; i <= a.length; i++) {
    const row = [i]
    for (let j = 1; j <= b.length; j++) {
      row[j] = Math.min(one[j] + 1, row[j - 1] + 1, one[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1))
      if (i > 1 && j > 1 && a[i - 1] === b[j - 2] && a[i - 2] === b[j - 1]) row[j] = Math.min(row[j], two[j - 2] + 1)
    }
    two = one; one = row
  }
  return Math.min(3, one[b.length])
}
/** The word of a list that a slip of the hand would give: two letters swapped, or one wrong in a long word. */
const slip = (word, list) => word.length < 5 ? null : [...list].find(w => w !== word && w[0] === word[0] && apart(word.toLowerCase(), w.toLowerCase()) === 1 && !/\d/.test(word + w) && !(w === word + 's' || word === w + 's')) ?? null

/** Every name in a source, with the sentence it stands in. */
export function findNames(source) {
  const out = []
  for (const b of source.blocks) {
    const parts = b.form === 'code' ? [{ at: 0, text: b.text }] : sentences(b.text)
    for (const { at: from, text } of parts) {
      const s = { at: from, text: text.replace(/\S{500,}/g, run => ' '.repeat(run.length)) }   // no name is that long: it is a picture or a key written out
      const say = (word, kind, at, more) => out.push({ word, kind, pos: at, line: lineAt(b, s.at + at), block: b, sentence: plain(s.text), ...more })
      const taken = []
      const claim = (at, n) => { if (taken.some(([a, z]) => at < z && at + n > a)) return false; taken.push([at, at + n]); return true }
      for (const m of s.text.matchAll(/https?:\/\/[^\s)>\]"'`]+/g)) if (claim(m.index, m[0].length)) say(m[0].replace(/[.,;:]+$/, ''), 'url', m.index)
      for (const m of s.text.matchAll(/\]\(([^)\s#]+)(?:#[^)]*)?\)/g)) if (claim(m.index, m[0].length) && !/^(?:https?|mailto):/.test(m[1])) say(decoded(m[1]), 'path', m.index)
      for (const m of s.text.matchAll(/`([^`]+)`/g)) {
        const w = plain(m[1]).replace(/[,;]$/, ''), at = m.index
        if (!claim(at, m[0].length)) continue
        let k
        if (/[<>…]|\bNN\b|\$\{?\w|^-/.test(w) && !PROGRAM.test(w)) continue                      // a pattern with a blank to fill, or a flag
        if (PROGRAM.test(w)) { say(w, 'command', at); for (const p of w.matchAll(INTEXT)) say(p[1], 'path', at); const run = w.split(' ')[0]; if (run.includes('/')) say(run, 'path', at); continue }
        if (w.startsWith('/') && /\/.*\//.test(w) && !ROOTS.test(w)) continue                     // a route of a server, or a name in a catalogue
        if (k = w.match(/^(.+?\.\w+)(?::|#L)(\d+)(?:(?:[-–:]|-L)(\d+))?$/)) { say(w, 'line', at, { file: k[1], from: +k[2], to: +(k[3] ?? k[2]) }); continue }
        if (k = w.match(/^\/((?:[a-z][\w-]*:)?[a-z][a-z0-9-]*)(?:\s.*)?$/)) { if (!/^\/(?:tmp|private|var|usr|etc|opt|dev)$/.test(w)) say('/' + k[1], 'skill', at); continue }
        if (/^\w[\w-]*:[a-z][\w-]+$/.test(w)) { say(w, 'agent', at); continue }
        if ((/\//.test(w) || new RegExp(`\\.(?:${EXT})$`).test(w) || SECRETISH.test(w)) && PATHISH.test(w) && !/^\d+(?:\/\d+)+$/.test(w)) { say(w, 'path', at); continue }
        if (/^[A-Za-z_$][\w$]*(?:\.[\w$]+)*(?:\(\))?$/.test(w) && w.length > 3 && (/[a-z][A-Z]|[a-z]_[a-z]|\w\.\w|\(\)$/.test(w))) { say(w, 'symbol', at); continue }
        if (/^[a-z][a-z0-9]*(?:-[a-z0-9]+)+$/.test(w)) say(w, 'agent', at, { maybe: true })
      }
      for (const m of s.text.matchAll(INTEXT)) if (claim(m.index, m[0].length)) say(m[1].replace(/\.$/, ''), 'path', m.index)
      for (const m of s.text.matchAll(/(?<![\w/.~\])}>*-])\/((?:[a-z][\w-]*:)?[a-z][a-z0-9-]{2,})(?![\w/.])/g)) if (claim(m.index, m[0].length)) say('/' + m[1], 'skill', m.index)
      for (const m of s.text.matchAll(/["“]([^"”\n]{3,120}(?:\n[^"”]{1,80})?)["”]/g)) say(plain(m[1]).replace(/[.,;:]$/, ''), 'quote', m.index)
      // "lines 140 to 169" and "from line 3266" belong to the last file named before them
      for (const m of s.text.matchAll(/\b(?:from |at )?lines? (\d+)(?:(?: to |[-–]| and )(\d+))?/gi)) {
        const file = out.filter(o => o.kind === 'path' && o.block === b && o.sentence === plain(s.text) && o.pos < m.index && m.index - o.pos - o.word.length < 30).sort((x, y) => x.pos - y.pos).at(-1)
        if (file) say(`${file.word}, ${m[0].trim()}`, 'line', m.index, { file: file.word, from: +m[1], to: +(m[2] ?? m[1]) })
      }
    }
  }
  return out
}

export function makeJudge(disk, sources) {
  const index = disk.files(), byName = new Map()
  for (const f of index) { const n = path.basename(f).toLowerCase(); byName.has(n) ? byName.get(n).push(f) : byName.set(n, [f]) }
  const crew = disk.crew()
  const real = p => path.normalize(p.startsWith('~') ? disk.home + p.slice(1) : p)
  const named = new Set()                       // every folder the work speaks of: a relative path may start at any of them

  /** Where a path as written may start: beside its page, at the work's folder, above the page, at a folder the work names. */
  function* places(source, word, block) {
    if (block?.beside) yield* block.beside        // "read a/b.md, then c.md beside it"
    const dir = source.path && path.dirname(source.path)
    if (/^\.{1,2}\//.test(word)) { if (dir) yield dir; yield disk.root; return }
    if (dir && source.depth) yield dir
    yield disk.root; if (disk.top !== disk.root) yield disk.top
    for (let d = dir, i = 0; d && d !== '/' && d !== disk.home && i < 5; i++, d = path.dirname(d)) yield d
    yield* named
  }
  const glob = word => new RegExp('(?:^|/)' + word.replace(/^(?:\.\/|\/)/, '').replace(/[.+^$()|[\]\\]/g, '\\$&').replace(/\{([^}]+)\}/g, (_, a) => `(?:${a.split(',').join('|')})`).replace(/\*\*\/?/g, '\0').replace(/\*/g, '[^/]*').replace(/\0/g, '.*') + '$')

  function resolve(word, source, block) {
    if (/[*{]/.test(word)) {
      const star = word.search(/[*{]/), base = word.slice(0, word.lastIndexOf('/', star) + 1)
      const re = glob(path.basename(word.slice(base.length)) === word.slice(base.length) ? word.slice(base.length) : word.slice(base.length))
      for (const p of base ? (/^[~/]/.test(base) ? [''] : places(source, word)) : []) {
        const d = disk.look(path.resolve(p || '/', real(base)))
        if (d?.dir && !word.slice(base.length).includes('/')) { const hit = d.names().filter(n => re.test(n)); if (hit.length) return { glob: hit.map(n => path.join(d.path, n)) } }
      }
      const hit = /^[~/]/.test(word) ? [] : index.filter(f => glob(word).test(f))
      return hit.length ? { glob: hit.map(f => path.join(disk.top, f)) } : null
    }
    if (/^[~/]/.test(word)) return disk.look(real(word))
    for (const p of places(source, word, block)) { const got = disk.look(path.resolve(p, word)); if (got) return got }
    if (/^\.\.\//.test(word)) return null
    const tail = word.replace(/^\.\//, '').replace(/\/$/, ''), base = path.basename(tail)
    const hits = (byName.get(base.toLowerCase()) ?? []).filter(f => ('/' + f).toLowerCase().endsWith('/' + tail.toLowerCase()))
    if (hits.length) { const got = disk.look(path.join(disk.top, hits.sort((a, b) => a.length - b.length)[0])); return got && { ...got, others: hits.length - 1 } }
    const dir = index.find(f => ('/' + f).includes('/' + tail + '/'))
    return dir ? disk.look(path.join(disk.top, ('/' + dir).slice(1, ('/' + dir).indexOf('/' + tail + '/') + tail.length + 1))) : null
  }

  const short = p => { const r = disk.rel(p); return !r ? '.' : r.startsWith('..') ? p.replace(disk.home, '~') : r }
  const size = f => { if (!f.dir) return undefined; if (f.closed()) return CLOSED; const n = f.names().length; return disk.refused.has(f.path) ? 'which macOS does not let be read' : `${n} entries` }

  function onPath(n, source) {
    const w = n.word, got = resolve(w, source, n.block)
    if (got?.glob) return { found: true, count: got.glob.length, note: `${got.glob.length} files match` }
    if (got) return { found: true, file: got, chars: got.dir ? undefined : got.bytes, note: [short(got.path), size(got), got.others ? `and ${got.others} more of this name` : ''].filter(Boolean).join(', ') }
    if (/[*{]/.test(w)) return { found: null, note: 'nothing matches' }
    if (/^[\w-]+\.(?:js|io|ai|app|net|sh|go)$/i.test(w) && /^[A-Z]|^(?:next|node|vue|claude|bun|d3|three)\./.test(w)) return null   // Node.js is no file
    const making = MAKING.test(n.sentence) || n.block.under.some(h => /\b(?:new|create|make|deliver|output)/i.test(h)), gone = GONE.test(n.sentence)
    if (making) return { found: null, note: 'not there; the work speaks of making it' }
    const abs = /^[~/]/.test(w) ? real(w) : source.path && /^\.\.?\//.test(w) ? path.resolve(path.dirname(source.path), w) : null
    const r = abs ? (disk.inside(abs) ? disk.rel(abs) : null) : path.normalize(w)
    if (ELSEWHERE.test(n.sentence) && !abs) return { found: null, note: 'not in this tree; the sentence speaks of another place' }
    const lost = r && !r.startsWith('..') && disk.lost(r)
    if (lost) {
      const held = lost.path !== r && !r.includes('/') ? ` (${lost.path})` : ''
      const said = TAKEN.test(n.sentence)
      if (lost.became) return { found: said ? null : false, note: `moved to ${lost.became} by ${lost.hash}, ${lost.day}` }
      return { found: said ? null : false, note: `deleted by ${lost.hash}, ${lost.day}${held}` }
    }
    // what stands nearest, in the folder it should be in
    const where = abs ? [path.dirname(abs)] : [...places(source, w)].map(p => path.dirname(path.resolve(p, w)))
    let folder = null
    for (const d of where) {
      const there = disk.look(d); if (!there?.dir) continue
      folder ??= there
      const near = (w.includes('/') || there.names().length < 200) && slip(path.basename(w), there.names())
      if (near) return { found: false, note: `no such file; ${short(path.join(d, near))} stands there` }
    }
    if (folder && disk.refused.has(folder.path)) return { found: null, note: `macOS does not let ${short(folder.path)} be read` }
    if (abs && [...disk.refused].some(r => abs === r || abs.startsWith(r + '/'))) return { found: null, note: 'macOS does not let it be read' }
    if (abs && folder && !gone) return { found: false, note: `not in ${short(folder.path)}${folder.closed() ? '' : `, which holds ${folder.names().length} entries`}` }
    if (abs && !gone) {
      let up = path.dirname(abs); while (!disk.look(up)) up = path.dirname(up)
      if (up !== '/' && up !== '/Users' && up.split('/').length > 3) return { found: false, note: `its folder is gone too; ${short(up)} is the nearest that stands` }
    }
    if (!abs && !/\.\w+$|\/$/.test(w) && ![...places(source, w)].some(p => disk.look(path.join(p, w.split('/')[0]))?.dir)) return null   // a branch, a repository, two words with a slash
    return { found: null, note: gone ? 'not there, and the work may say so itself' : 'not found in this tree' }
  }

  function onLine(n, source) {
    if (!/^[~/]/.test(n.file) && ELSEWHERE.test(n.sentence)) return { found: null, note: 'the sentence speaks of another place' }
    const f = resolve(n.file, source, n.block)
    if (!f || f.dir || f.glob) return { found: null, note: 'the file was not found' }
    const body = f.read(); if (body === null) return { found: null, file: f, note: `${short(f.path)} was not opened` }
    const lines = body.split('\n')
    if (n.from > lines.length) return { found: false, file: f, note: `${short(f.path)} ends at line ${lines.length}` }
    const text = plain(lines.slice(n.from - 1, n.from + 2).find(l => l.trim()) ?? '')
    const syms = [...n.sentence.matchAll(/`([A-Za-z_]\w*(?:\.\w+)*)(?:\(\))?`/g)].map(m => m[1].split('.').at(-1)).filter(s => s.length > 4)
    if (syms.length === 1) {
      const at = lines.flatMap((l, i) => new RegExp(`\\b${syms[0]}\\b`).test(l) ? [i + 1] : [])
      if (at.length && at.length < 4 && at.every(a => a < n.from - 40 || a > n.to + 40)) return { found: false, file: f, note: `\`${syms[0]}\` stands at line ${at[0]} now; line ${n.from} reads: ${text.slice(0, 80)}` }
    }
    return { found: true, file: f, note: `reads: ${text.slice(0, 100)}` }
  }

  let code                                      // where each symbol stands, all asked at once
  function onSymbol(n) {
    const w = n.word.replace(/\(\)$/, ''), last = w.split('.').at(-1)
    const hit = code.get(w) ?? (last.length > 4 ? code.get(last) : null)
    if (hit) return { found: true, note: `${hit.at}${hit.n > 1 ? `, and ${hit.n - 1} more places` : ''}` }
    return { found: null, note: 'not in the code' }
  }

  function onCommand(n) {
    const m = n.word.match(/^make ([\w.-]+)/), file = m ? 'Makefile' : /^(?:npm|pnpm|yarn|bun) run ([\w:.-]+)/.test(n.word) ? 'package.json' : null
    if (!file) return null
    const f = disk.look(path.join(disk.top, file)); if (!f) return { found: null, note: `no ${file} at the top of this tree` }
    const word = (m ?? n.word.match(/run ([\w:.-]+)/))[1], text = f.read() ?? ''
    const has = m ? [...text.matchAll(/^([\w.-]+(?: [\w.-]+)*)\s*:(?!=)/gm)].flatMap(x => x[1].split(' ')) : Object.keys((() => { try { return JSON.parse(text).scripts ?? {} } catch { return {} } })())
    if (has.includes(word)) return { found: true, note: file }
    const near = slip(word, has)
    return { found: near ? false : null, note: near ? `${file} has no ${word}; it has ${near}` : `${file} has no ${word}` }
  }

  function onCrew(n) {
    const name = n.word.replace(/^\//, ''), last = name.split(':').at(-1)
    if (n.kind === 'skill' && BUILTIN.has(name)) return { found: true, note: 'built into Claude Code' }
    for (const k of n.kind === 'skill' ? ['skill'] : ['agent', 'skill']) {
      const at = crew[k].get(last)
      if (at) { const f = at.startsWith('/') && disk.look(at); return { found: true, kind: k, file: f || undefined, chars: f?.bytes, note: at.replace(disk.home, '~') } }
    }
    if (n.maybe) return null
    const near = slip(last, n.kind === 'skill' ? crew.skill.keys() : [...crew.agent.keys(), ...crew.skill.keys()])
    return near ? { found: false, note: `no ${n.kind} of that name; ${n.kind === 'skill' ? '/' : ''}${near} is installed` } : { found: null, note: `no ${n.kind} of that name is installed` }
  }

  // A quoted heading, a numbered section: where in the file the sentence names, or in any page of the work.
  const flat = s => s.toLowerCase().replace(/[“”"‘’'`*_]/g, '').replace(/\s+/g, ' ').trim()
  function onQuote(n, source, files) {
    const want = flat(n.word), pool = [...files, ...sources.filter(s => s !== source && !files.includes(s))]
    if (want.length < 4) return null
    for (const s of pool) {
      const h = s.blocks.find(b => b.form === 'heading' && (b.flat ??= flat(b.text)).includes(want)) ?? s.blocks.find(b => b.form === 'text' && b.text.startsWith('**') && (b.flat ??= flat(b.text)).startsWith(want))
      if (h) return { found: true, exact: flat(h.text).replace(/^\d+[.)] /, '') === want, part: { source: s, block: h }, note: `a heading of ${s.id}, line ${h.line}${files.length && !files.includes(s) ? `, and not in ${files[0].id}` : ''}` }
    }
    const cued = new RegExp(`(?:section|heading|headed|titled|part|chapter)s?,? ["“]${n.word.slice(0, 12).replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}`, 'i').test(n.sentence) || new RegExp(`${n.word.slice(-12).replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}[.,]?["”] (?:section|heading|part)`, 'i').test(n.sentence)
    for (const s of pool) { const b = s.blocks.find(b => (b.flat ??= flat(b.text)).includes(want)); if (b && want.length > 14) return { found: true, note: `in ${s.id}, line ${b.line}` } }
    if (cued && files.length === 1) return { found: false, note: `no heading or line of ${files[0].id} says it` }
    return null
  }

  return {
    resolve, short, named, real,
    prepare(all) {                              // ask once for every symbol
      const words = new Set()
      for (const n of all) if (n.kind === 'symbol') { const w = n.word.replace(/\(\)$/, ''); words.add(w); const l = w.split('.').at(-1); if (l.length > 4) words.add(l) }
      code = disk.grep([...words])
    },
    judge(n, source, files) {
      if (n.kind === 'path') return onPath(n, source)
      if (n.kind === 'line') return onLine(n, source)
      if (n.kind === 'symbol') return onSymbol(n)
      if (n.kind === 'command') return onCommand(n)
      if (n.kind === 'skill' || n.kind === 'agent') return onCrew(n)
      if (n.kind === 'quote') return onQuote(n, source, files)
      return { found: null, note: 'not asked: this machine uses no network' }
    },
  }
}
