// The quantities of a body of work, and what it leaves undecided.
//   claims  a number with something to count ("the 24 scripts"), counted where a way to count it is in sight
//   every   "each provider", "all the guides": the set a job will be multiplied by, and how many are in it
//   open    a question, a choice not made, or two places that say different things of one name
// A number that differs is a false claim only where the thing counted is surely the thing meant: the list right under the
// words, the size of a file or what a folder holds when the same sentence names it. Any other difference is null.
import * as path from '../path.mjs'
import { lineAt, sentences, plain, fields, VERB, MUST, NEVER } from './read.mjs'

const ONES = 'zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen'.split(' ')
const TENS = { twenty: 20, thirty: 30, forty: 40, fifty: 50, sixty: 60, seventy: 70, eighty: 80, ninety: 90 }
const number = w => { w = w.toLowerCase(); if (/^\d/.test(w)) return +w.replace(/,/g, ''); const [a, b] = w.split('-'); return TENS[a] ? TENS[a] + (b ? ONES.indexOf(b) : 0) : ONES.indexOf(a) }
const NUM = `(?:\\d{1,3}(?:,\\d{3})+|\\d+|(?:${Object.keys(TENS).join('|')})(?:-(?:${ONES.slice(1, 10).join('|')}))?|${ONES.slice(2).join('|')})`
const CLAIM = new RegExp(`(?<![\\w.,/:#$£€-])(${NUM})((?: [a-z][\\w’'-]*){0,3}? )([a-z][a-z-]{2,}s|people|children|entries)\\b`, 'gi')
// what no disk can count, and words that only look like a plural noun
const NOT = new Set('hours minutes seconds days weeks months years times percents points tokens requests cents dollars pounds cores threads degrees pixels columns spaces characters words bytes letters ways others is was has its this thus versus across less pass does sizes sessions accounts turns steps others uses says runs reads writes takes makes gives goes needs accounts hundreds thousands millions rounds results things reasons'.split(' '))
const MEASURE = /^(?:lines|words|characters|bytes)$/
const stems = new Map(), stem = w => { let s = stems.get(w); if (s === undefined) stems.set(w, s = w.toLowerCase().replace(/ies$/, 'y').replace(/(s|x|ch|sh)es$/, '$1').replace(/s$/, '')); return s }   // kept: it is asked of every folder of the tree, for every noun
const LISTED = new Set(['bullet', 'number', 'checkbox'])

/** The size of the list, table or run of headings that stands right under a block. */
function below(source, b) {
  const bs = source.blocks, i = bs.indexOf(b), next = bs[i + 1]
  if (!next) return []
  const out = []
  const run = j => {                            // a list of one level; what is indented under an item belongs to it
    const first = bs[j], line = first.line; let n = 0, sum = 0
    for (; j < bs.length && (LISTED.has(bs[j].form) || (bs[j].form === 'text' && bs[j].line - line < 3 && LISTED.has(bs[j + 1]?.form))); j++) {
      if (!LISTED.has(bs[j].form) || bs[j].indent > first.indent) continue
      if (bs[j].indent < first.indent || (first.form === 'number') !== (bs[j].form === 'number')) break
      n++; const w = bs[j].text.match(new RegExp(`^\\W*(one|${NUM})\\b`, 'i')); sum += w ? number(w[1]) : NaN
    }
    return { n, sum }
  }
  const rows = j => { let n = 0; if (bs[j].form === 'columns') j++; for (; bs[j]?.form === 'row'; j++) n++; return n }
  if (LISTED.has(next.form) && !(LISTED.has(b.form) && next.indent <= b.indent)) { const r = run(i + 1); out.push({ n: r.n, what: 'the list under it' }); if (r.sum) out.push({ n: r.sum, what: 'what the list under it adds up to' }) }
  if (next.form === 'columns' || next.form === 'row') out.push({ n: rows(i + 1), what: 'the table under it' })
  if (b.form === 'heading') {
    const end = bs.findIndex((x, j) => j > i && x.form === 'heading' && x.level <= b.level), inside = bs.slice(i + 1, end < 0 ? undefined : end)
    const heads = inside.filter(x => x.form === 'heading' && x.level === b.level + 1).length
    const bold = inside.filter(x => x.form === 'text' && /^(?:\*\*|`)/.test(x.text)).length
    if (heads) out.push({ n: heads, what: 'the headings under it' })
    if (bold > 1) out.push({ n: bold, what: 'the paragraphs under it that open in bold' })
    const k = inside.findIndex(x => LISTED.has(x.form)); if (k >= 0 && !out.length) out.push({ n: run(i + 1 + k).n, what: 'the list under it' })
    const t = inside.findIndex(x => x.form === 'columns'); if (t >= 0) out.push({ n: rows(i + 1 + t), what: 'the table under it' })
  }
  return out
}

/** What a folder holds, counted each way a person would count it. */
function holds(disk, dir) {
  if (dir.closed() || disk.refused.has(dir.path)) return []   // not looked into, which is not empty
  const names = dir.names(), by = {}
  for (const n of names) { const e = path.extname(n); if (e) by[e] = (by[e] ?? 0) + 1 }
  const dirs = names.filter(n => !path.extname(n) && disk.look(path.join(dir.path, n))?.dir).length
  const numbered = names.filter(n => /^[A-Za-z]{0,2}\d+[-_.]/.test(n)).length
  return [...(numbered > 1 ? [{ n: numbered, glob: '[0-9]*' }] : []), ...Object.entries(by).sort((a, b) => b[1] - a[1]).map(([e, n]) => ({ n, glob: `*${e}` })), ...(dirs ? [{ n: dirs, glob: '*/' }] : []), { n: names.length, glob: '*' }]
}
const SAME = { ticket: ['issue', 'ticket', 'task'], issue: ['ticket', 'issue'], task: ['ticket', 'task'], guide: ['guide', 'doc'], page: ['page'], runner: ['report', 'runner'], finding: ['finding'] }
const FILES = new Set(['file', 'document', 'note', 'page', 'entry', 'script', 'folder', 'directory', 'item', 'picture', 'image'])

const MADE = /^(?:check|test|tool|script|recording|migration|skill|agent|rule|module|hook|command|example|fixture|prototype|recipe)$/
/** A folder of code is named for what its code is about: app/accounts holds no accounts. Pages and data are the things themselves. */
const isSet = (disk, d, noun) => { const h = holds(disk, d)[0]; return h && h.n > 1 && (MADE.test(noun) || !/\.(?:swift|[cm]?[jt]sx?|py|rb|go|rs|java|kt|c|h|m|css|sh)$/.test(h.glob)) }

/** Folders whose own name is the noun: those the work names first, then the one such folder of the tree. */
function foldersOf(noun, disk, judge, dirs) {
  const want = new Set(SAME[noun] ?? [noun]), is = p => want.has(stem(path.basename(p)))
  const near = [...new Set(dirs)].filter(is)
  if (near.length) return near.map(p => disk.look(p)).filter(d => d?.dir && isSet(disk, d, noun))
  const all = new Set()
  for (const f of disk.files()) { const parts = f.split('/'); for (let i = 0; i < parts.length - 1; i++) if (want.has(stem(parts[i]))) all.add(parts.slice(0, i + 1).join('/')) }
  return all.size === 1 ? [disk.look(path.join(disk.top, [...all][0]))].filter(d => d?.dir && isSet(disk, d, noun)) : []
}

export function counts(source, disk, judge, dirs) {
  const claims = [], every = []
  for (const b of source.blocks) {
    if (b.form === 'code') continue
    const ss = b.form === 'row' ? [{ at: 0, text: b.text }] : sentences(b.text)
    ss.forEach((s, i) => {
      const t = s.text.replace(/\n/g, ' ')
      const at = `${source.id}:${lineAt(b, s.at)}`
      const spots = [...t.matchAll(/`([^`\s]+)`/g)].filter(m => /\/|\.\w+$/.test(m[1]) && !/[*<>{]/.test(m[1])).map(m => ({ word: m[1], at: m.index }))
      const paths = [...t.matchAll(/`([^`\s]+)`|\]\(([^)\s]+)\)/g)].map(m => m[1] ?? m[2]).filter(p => /\/|\.\w+$/.test(p) && !/[*<>{]/.test(p))
      for (const m of b.form === 'row' ? [] : t.matchAll(CLAIM)) {
        const noun = m[3].toLowerCase(), n = number(m[1]), says = plain(m[0]), middle = m[2].trim().split(' ')
        if (n < 2 || (NOT.has(noun) && !MEASURE.test(noun)) || (NOT.has(stem(noun) + 's') && !MEASURE.test(noun)) || /^(?:of|or|and|to|in|for|by|at|on|out|per|more|other|st|nd|rd|th)$/i.test(middle.at(-1)) || middle.some(w => /^(?:of|or|and|to|in|for|by|at|on|is|are|was|were|has|have|hours|minutes|days|points|percent)$/i.test(w))) continue
        if (/\b(?:about|some|around|roughly|up to|at most|at least|over|under|under about|more than|fewer than|less than|nearly|almost|within|every|first|last|next|only|between|another)\s+$/i.test(t.slice(0, m.index)) || /^\d{4}$/.test(m[1]) || /^ (?:or|to) \d/.test(t.slice(m.index + m[0].length))) continue
        const row = (test, got, sure) => claims.push({ at, says, test, got, holds: got === n ? true : sure ? false : null })
        const last = i === ss.length - 1, lone = [...t.matchAll(CLAIM)].length === 1
        const under = last && lone ? below(source, b) : []
        if (MEASURE.test(noun)) {
          const f = paths.length === 1 && judge.resolve(paths[0], source)
          const x = f && !f.dir && !f.glob ? f.read() : null
          if (x !== null) { const got = noun === 'lines' ? x.replace(/\n$/, '').split('\n').length : noun === 'words' ? x.trim().split(/\s+/).length : noun === 'bytes' ? f.bytes : x.length; claims.push({ at, says, test: `count the ${noun} of ${judge.short(f.path)}`, got, holds: Math.abs(got / n - 1) < 0.05 ? true : new RegExp(`^ of (?:the )?[\`\\[]`).test(t.slice(m.index + m[0].length)) || /[`)]\W{0,3}(?:is |has |of )?$/.test(t.slice(0, m.index)) ? false : null }) }
          continue
        }
        if (under.length && (/:\W*$/.test(t) || b.form === 'heading' || under.some(u => u.n === n))) {
          const hit = under.find(u => u.n === n) ?? under[0]
          row(`count ${hit.what}`, hit.n, under.every(u => u.what.includes('list')) && !(LISTED.has(b.form) && b.indent === undefined) && new RegExp(`^(?: [\\w’'-]+){0,4}:\\W*$`).test(t.slice(m.index + m[0].length)) && !/^(?:lines|sentences|paragraphs)$/.test(noun)); continue
        }
        if (noun === 'files' && /\b(?:those|these|all)\s+$/i.test(t.slice(0, m.index))) {   // "… are in a, b, c and d. Read those four files."
          const named = new Set([...b.text.slice(0, s.at + m.index).matchAll(/`([^`\s]+\.\w{1,5})`/g)].map(x => x[1])), k = [...named].slice(-n).length
          if (k > 1) { row('count the files named before it', k === n ? n : named.size, false); continue }
        }
        // the folder meant is the one that stands right behind the words, or the only one of the sentence, or one of the noun's own name beside it
        const next = spots.find(p => p.at > m.index && p.at - m.index - m[0].length < 45), spot = judge.resolve(next?.word ?? (paths.length === 1 ? paths[0] : ''), source, b)
        let guessed = false, here = (next || paths.length === 1) && spot && !spot.glob ? spot : null
        if (!here?.dir || (next === undefined && stem(path.basename(here.path)) !== stem(noun) && !FILES.has(stem(noun)))) for (const p of spots) {
          const f = judge.resolve(p.word, source, b), at = f && !f.glob && disk.look(path.join(f.dir ? f.path : path.dirname(f.path), noun)); if (at?.dir) { here = at; guessed = true; break }
        }
        // a table or a list named for the noun, beside the page that is named: moves.tsv holds the moves, and moves/ their pages
        const table = [...spots.map(p => judge.resolve(p.word, source, b)).filter(f => f && !f.glob)].flatMap(f => ['tsv', 'csv', 'jsonl'].map(e => disk.look(path.join(f.dir ? f.path : path.dirname(f.path), `${noun}.${e}`)))).find(Boolean)
        if (table) { const k = (table.read() ?? '').trim().split('\n').length - (table.path.endsWith('.jsonl') ? 0 : 1); if (k === n) { row(`count the rows of ${judge.short(table.path)}`, k, false); continue } }
        if (here?.dir && (FILES.has(stem(noun)) || stem(path.basename(here.path)) === stem(noun))) {
          const h = holds(disk, here), hit = h.find(x => x.n === n)
          // a folder is a sure count only when nothing of it agrees and the words say that it holds them
          if (h.length) row(`count ${judge.short(here.path)}/${(hit ?? h[0]).glob}`, (hit ?? h[0]).n, !hit && !guessed && !table && /\b(?:holds?|contains?|has|with|of|its|in)\b|\(/.test(t)); continue
        }
        const fs = foldersOf(stem(noun), disk, judge, dirs)
        for (const d of fs) { const h = holds(disk, d), hit = h.find(x => x.n === n); if (hit || (fs.length === 1 && h[0].n > n / 2 && h[0].n < n * 2)) { row(`count ${judge.short(d.path)}/${(hit ?? h[0]).glob}`, (hit ?? h[0]).n, false); break } }
      }
      for (const m of t.matchAll(/\b(each|every|all(?: of)?(?: the| his| its| these| those| our)?|both)(?: of (?:the|his|its|these))?((?: [a-z][\w’'-]*){1,4})/gi)) {
        const words = m[2].trim().toLowerCase().split(' '), all = /^(?:all|both)/i.test(m[1]), cut = words.findIndex((w, i) => (i && !all && /(?:[^s]s|ed|en|ly|ing)$/.test(w)) || /^(?:of|in|on|at|to|by|for|from|with|and|or|but|that|which|who|is|are|was|were|has|have|had|can|may|must|will|gets?|takes?|goes|runs?|says?|needs?|holds?|names?|states?|carries|ends?|comes?|stands?|makes?|gives?|shows?|as|it|he|his|her|its|their|they|you|we|i|the|a|an|this|then|when|where|so|if|not|be|per|under|into|already|once|one|whose|until|few|what|how|now|still|also|does|do|did|ever|before|after|about|itself|whole)$/.test(w))
        const phrase = (cut < 0 ? words.slice(0, 3) : words.slice(0, cut)), owner = phrase.find(w => /['’]s?$/.test(w))?.replace(/['’]s?$/, ''), noun = owner ?? (all ? phrase.findLast(w => /[^su]s$|people|children/.test(w)) : phrase.at(-1))
        if (!noun || noun.length < 4 || /^(?:time|way|other|thing|day|hour|minute|second|week|month|night|moment|case|word|kind|sort|side|step|turn|point|single|same|them|these|those|this|else|piece|part|year|always|others|things|times|ways|sides|days|parts|words)$/.test(noun) || /ly$|ing$|[ai]ble$|ful$|ive$|[^es]ed$/.test(noun) || (!all && !owner && /[^su]s$/.test(noun))) continue
        every.push({ at, order: VERB.test(plain(s.text).replace(/^\W+/, '')) || MUST.test(t) || LISTED.has(b.form), says: plain(m[1] + ' ' + phrase.slice(0, phrase.findIndex(w => w.startsWith(noun)) + 1).join(' ')), noun: stem(noun), sentence: t, n: null, how: null })
      }
    })
  }
  return { claims, every }
}

/** One line for each set, with its number where the disk or the work itself gives one. */
export function sets(every, claims, sources, disk, judge) {
  const by = new Map()
  for (const e of every) by.has(e.noun) ? by.get(e.noun).push(e) : by.set(e.noun, [e])
  const out = []
  for (const [noun, es] of by) {
    let n = null, how = null, perhaps = null
    const told = claims.find(c => stem(c.says.split(' ').at(-1)) === noun && c.holds && es.some(e => e.at.split(':')[0] === c.at.split(':')[0]))
    if (told) { n = told.got; how = `${told.at} says it, and ${told.test} agrees` }
    if (n === null) { const own = sources.filter(s => es.some(e => e.at.startsWith(s.id + ':'))).flatMap(s => s.dirs ?? []), ds = foldersOf(noun, disk, judge, own); if (ds.length === 1 && ds[0].names().length > 1) { const h = holds(disk, ds[0]), said = `glob ${judge.short(ds[0].path)}/${h[0].glob}`; if (own.includes(ds[0].path) && disk.inside(ds[0].path)) { n = h[0].n; how = said } else perhaps = `${h[0].n} by ${said}` } }
    if (n === null) for (const s of sources.filter(s => es.some(e => e.at.startsWith(s.id + ':')))) {   // a table whose first named column is the noun
      const head = s.blocks.find(b => b.form === 'columns' && b.cells.some((c, i) => i < 2 && stem(c) === noun))
      if (head) { const i = s.blocks.indexOf(head); let k = 0; while (s.blocks[i + 1 + k]?.form === 'row') k++; if (k > 1) { n = k; how = `the rows of the table at ${s.id}:${head.line}`; break } }
    }
    out.push({ at: es.map(e => e.at), says: es[0].says, n, how: how ?? (perhaps && `perhaps ${perhaps}`), ...(es.some(e => e.order) ? { order: true } : {}), ...(es.length > 1 ? { times: es.length } : {}) })
  }
  return out
}

// What is open: would two people who read it do the work differently? A rule, a permission and a boast are not open.
const OPEN = [
  [/\b(?:to be (?:decided|settled|agreed|confirmed)|TBD|TBC|TODO|FIXME|not (?:yet |been )?(?:decided|settled|agreed|chosen)|undecided|unsettled|still open|not sure|unclear|remains to be)\b/i, 3],
  [/\b(?:waits? (?:for|on)|until|on|after) (?:the owner['’]?s?|his|her|my|your|the lead['’]?s?) (?:own )?(?:word|answers?|choice|yes|decision|approval)\b(?! of \d)/i, 3],
  [/\b(?:is|are) [\w’' ]{1,24}['’]s to (?:settle|decide|choose)\b|\bas you (?:judge|see fit|decide)\b|\byou (?:may )?(?:choose|decide|judge)\b|\b(?:choose|pick|decide|propose) (?:which|what|whether|how|between|one)\b/i, 3],
  [/\btry (?:up to|at most|a few|several)\b|\bif (?:one|it|any|that|more|this) (?:is|are|turns out|proves) (?:\w+ )?(?:needed|necessary|useful|worth|better|too)\b|\b(?:if|where|as) (?:needed|necessary|useful|possible)\b/i, 2],
  [/\b(?:if it turns out|unless it turns out|depending on (?:what|whether|how)|whether or not|we(?:'ll| will) see|find out whether|decide whether|whether to)\b/i, 2],
  [/\beither\b[^.]{3,120}\bor\b/i, 2],
  [/\b(?:maybe|perhaps|possibly)\b/i, 1],
]
export function opens(source) {
  const out = []
  for (const b of source.blocks) {
    if (b.form === 'code' || b.form === 'columns' || (b.quoted && source.depth)) continue   // a question somebody is quoted with was answered since
    let before = ''
    for (const s of sentences(b.text)) {
      const own = plain(s.text), t = own.length < 48 && before ? `${before} ${own}` : own, bare = t.replace(/`[^`]*`|["“][^"”]*["”]/g, '')
      const w = /\?["”*)]*$/.test(t) && bare.split(' ').length > 3 && b.form !== 'heading' ? 3 : Math.max(0, ...OPEN.filter(([re]) => re.test(bare)).map(([, w]) => w))
      // an order that leaves two ways of doing it: "a page or a native view", and not "no page or view", "two or three"
      const or = !w && !NEVER.test(bare) && (VERB.test(bare.replace(/^\W+/, '')) || MUST.test(bare)) && !/\b(?:no|not|any|neither|without|nothing|whether|nor|every|each|when|if|once)\b/i.test(bare) && /\b\w{3,} or (?:an? |the |by |with |in |as |from )?[a-z]{3,}/.test(bare.replace(/\b(?:\w+ or (?:more|less|so|fewer|later|two|three|four|not|both)|(?:one|two|three|four|more) or \w+)\b/g, '')) ? 1 : 0
      if ((w || or) && t !== own && out.at(-1)?.says === before) out.pop()
      if (w || or) out.push({ at: `${source.id}:${lineAt(b, s.at)}`, says: t.length > 260 ? t.slice(0, 259) + '…' : t, weight: w || or })
      before = own
    }
  }
  return out
}

/** Two places that say different things: what a numbered piece waits for, and how many there are of one thing. */
export function disagree(sources) {
  const out = [], waits = new Map()
  const ids = s => [...new Set([...s.matchAll(/\b0?(\d{1,2})\b(?! (?:December|January|February|March|April|May|June|July|August|September|October|November|at|o['’]clock)|:\d|%)/g)].map(m => +m[1]))]
  const range = s => s.replace(/\b0?(\d{1,2}) (?:to|through|–|-) 0?(\d{1,2})\b/g, (_, a, z) => Array.from({ length: Math.max(0, z - a + 1) }, (_, i) => +a + i).join(', '))
  const put = (id, at, says) => waits.has(id) ? waits.get(id).push({ at, says }) : waits.set(id, [{ at, says }])
  for (const s of sources) {
    for (const b of s.blocks) if (b.form === 'row' && b.columns) {
      const i = b.columns.findIndex(c => /^(?:waits for|blocked by|depends on|needs|after|dependencies)$/i.test(c)), id = b.cells[0]?.match(/^\W*(?:[A-Z]{0,2})0?(\d{1,2})\b/)
      if (i > 0 && id) put(+id[1], `${s.id}:${b.line}`, b.cells[i])
    }
    const own = (path.basename(s.path ?? '').match(/^(\d{1,2})[-_]/) ?? s.blocks.find(b => b.form === 'heading')?.text.match(/^\D{0,10}(\d{1,2})[:.]/))?.[1]
    const f = fields(s.blocks), w = f['blocked by'] ?? f['waits for'] ?? f['depends on'] ?? f['needs']
    if (own && w) put(+own, `${s.id}:${w.line}`, sentences(w.text)[0].text)
  }
  for (const [id, two] of waits) for (const b of two.slice(1)) {
    const a = two[0], x = ids(range(a.says)), y = ids(range(b.says)), none = s => /^\W*(?:nothing|none|no one|—|-)?\b/i.test(s) && /^\W*(?:nothing|none|—|-|$)/i.test(s)
    if ((x.length && none(b.says)) || (y.length && none(a.says)) || (x.length && y.length && (x.some(i => !y.includes(i)) || y.some(i => !x.includes(i))))) out.push({ at: b.at, says: `${String(id).padStart(2, '0')} waits for: ${plain(b.says).slice(0, 110)}`, also: { at: a.at, says: plain(a.says).slice(0, 110) }, weight: 4 })
  }
  return out
}
