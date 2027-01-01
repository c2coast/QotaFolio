// Writes intake.md: what an expert reads in place of the sources, to know what he has in hand and where to look.
// It stays under 6,000 tokens however large the work is: it is written at the richest setting that fits. What is handed
// in keeps its words longest, and the lists around it give way first. A page that is only consulted is a name and a size.
// What the person typed stands before all of it, within a limit of its own.
import { REFUSED } from './disk.mjs'

const LIMIT = 6000, ASKED = 2000
const k = n => n == null ? '' : n < 1000 ? `${n}` : `${(n / 1000).toFixed(n < 10000 ? 1 : 0)}k`
const many = (n, one, more = one + 's') => `${n} ${n === 1 ? one : more}`
const cut = (s, n) => s.length > n ? s.slice(0, n - 1).replace(/\s+\S*$/, '') + ' …' : s
const where = at => at.slice(0, 3).join(', ') + (at.length > 3 ? ` and ${at.length - 3} more` : '')
const WHY = { guide: 'Guides and skills', code: 'Code', data: 'Data', secret: 'Not opened, because its name is one that secrets go by', workflow: 'Scripts of a workflow' }

// lead: the letters an item of the hand-in keeps, and how many items of it; item and each: the same for a part; more: the lists
const SETTINGS = [
  [700, 999, 260, 40, 20], [560, 999, 200, 20, 12], [460, 999, 150, 12, 8], [400, 999, 130, 8, 6], [350, 999, 120, 6, 5], [310, 999, 110, 5, 5], [275, 999, 100, 5, 4], [245, 999, 95, 4, 4],
  [215, 999, 90, 4, 4], [190, 999, 90, 3, 3], [170, 999, 80, 3, 3], [150, 999, 80, 3, 3], [130, 999, 80, 2, 3], [120, 40, 80, 2, 3], [110, 24, 80, 2, 3], [100, 14, 80, 2, 3], [90, 9, 70, 2, 3], [80, 6, 70, 2, 2], [70, 4, 60, 1, 2], [60, 2, 60, 1, 2], [55, 1, 55, 1, 2],
].map(([lead, all, item, each, more]) => ({ lead, all, item, each, more }))

export function page(x, { tokens, short, home, opening }) {
  let md
  for (const s of SETTINGS) { md = write(x, s, short, home, opening); if (tokens(md) <= LIMIT) break }
  return asked(x.sources.find(s => s.role === 'asked')?.rows, tokens) + md
}

/** The person's own words, first and with their moments: the work is held against them and not against a plan's account of them. */
function asked(rows, tokens) {
  if (!rows?.length) return ''
  const day = at => { const d = new Date(at * 1000), two = n => String(n).padStart(2, '0'); return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())} ${two(d.getHours())}:${two(d.getMinutes())}` }
  const lines = n => rows.map(({ at, text }, i) => `- S0:${i + 1}, ${day(at)}: ${cut(text.replace(/\s+/g, ' ').trim(), n)}`), head = '# What the person asked, in his own words\n\n'
  let all; for (const n of [2000, 900, 500, 300, 200, 120]) { all = lines(n); if (tokens(all.join('\n')) <= ASKED) return `${head}${all.join('\n')}\n\n` }
  // Too many to show each. The first ones say what was asked for, and the last ones what he has put right since.
  let out = 0; while (all.length - out > 2 && tokens(all.filter((_, i) => i < 6 || i >= 6 + out).join('\n')) > ASKED) out++
  return `${head}${[...all.slice(0, 6), `- and ${out} more, which are not shown`, ...all.slice(6 + out)].join('\n')}\n\n`
}

function write(x, set, short, home, opening) {
  const out = [], say = (...l) => out.push(...l), src = Object.fromEntries(x.sources.map(s => [s.id, s]))
  const trim = t => t.replaceAll(x.root + '/', '').replaceAll(home + '/', '~/')
  const text = (t, n = set.item) => cut(trim(t), n)
  const name = s => !s.path ? 'the text handed in' : s.namedBy ? short(s.path) : short(s.path).split('/').slice(-2).join('/')
  const sum = a => a.reduce((n, s) => n + (s.tokens ?? 0), 0)
  const partsOf = id => x.parts.filter(p => p.source === id && p.to - p.line < src[id].lines - 3).sort((a, b) => a.line - b.line)
  const work = x.sources.filter(s => s.level === 'work'), seen = x.sources.filter(s => s.level === 'consulted')
  // the core: what is handed in, and of a page that the work points into, those parts
  const core = at => { const [id, l] = at.split(':'), ps = partsOf(id); return src[id].level === 'work' && (!ps.length || ps.some(p => +l >= p.line && +l <= p.to)) }
  const mine = a => a.filter(o => [o.at].flat().some(core))

  /** Files on one line: three or more of one folder become one entry. */
  const files = (us, most) => {
    const by = new Map(); for (const u of us) { const d = u.path.slice(0, u.path.lastIndexOf('/')); by.has(d) ? by.get(d).push(u) : by.set(d, [u]) }
    const rows = [...by].flatMap(([d, g]) => g.length < 3 ? g.map(u => [u.tokens ?? 0, `${short(u.path)}${u.id ? ` (${u.id})` : ''} ${u.tokens == null ? (u.entries != null ? 'a folder' : 'not text') : k(u.tokens)}`]) : [[sum(g), `${short(d)}/ ${g.length} files ${k(sum(g))} (${g.sort((a, b) => b.tokens - a.tokens).slice(0, 3).map(u => `${u.path.slice(d.length + 1)}${u.id ? ` ${u.id}` : ''}`).join(', ')}${g.length > 3 ? ', …' : ''})`]]).sort((a, b) => b[0] - a[0])
    return rows.slice(0, most).map(r => r[1]).join('; ') + (rows.length > most ? `; and ${rows.length - most} more` : '')
  }

  say('# What came in', '', `The work is ${many(work.length, 'page')}, ${k(sum(work))} tokens, about \`${x.root.replace(home, '~')}\`. A reference is page:line, and a size is in tokens.`, '')
  const dir = s => s.path?.slice(0, s.path.lastIndexOf('/')), brothers = s => s.namedBy ? work.filter(w => w.namedBy && dir(w) === dir(s)).length : 0
  let last = null
  for (const s of work) {
    const made = x.items.filter(i => i.source === s.id && i.form === 'checkbox'), st = s.fields?.status, ps = partsOf(s.id), many3 = brothers(s) > 2
    if (many3 && last !== dir(s)) say(`- In \`${short(dir(s))}/\`:`)
    last = many3 ? dir(s) : null
    say(`${many3 ? '  ' : ''}- **${s.id}** ${many3 ? s.path.slice(dir(s).length + 1) : name(s)}, ${k(s.tokens)}${s.namedBy ? many3 ? '' : `, from ${s.namedBy}` : ', handed in'}${ps.length ? `, of which it points to ${k(sum(ps))}` : ''}${made.length ? `, ${made.filter(i => i.done).length} of ${made.length} boxes ticked` : ''}${st ? `. Status: ${text(st, 60)}` : ''}`)
  }
  const told = [...x.sources.filter(s => s.namedBy && s.ordered), ...x.unread.filter(u => u.ordered && u.tokens)]
  if (told.length) say('', `It orders the reading of ${many(told.length, 'page')}, ${k(sum(told))} in all: ${files(told, set.more)}.`)
  const beside = seen.filter(s => !s.ordered)
  if (beside.length) say('', `It names, without ordering them read, ${many(beside.length, 'page')} more, ${k(sum(beside))}: ${files(beside, set.more)}.`)

  if (x.refused.length) say('', '## Could not be read', '', `macOS did not let these be read, so nothing of them is on this page, and that is not to say that they are empty: ${x.refused.slice(0, 12).map(short).join(', ')}${x.refused.length > 12 ? ` and ${x.refused.length - 12} more` : ''}. ${REFUSED}`)

  if (x.gaps.length) say('', '## Not looked through', '', ...x.gaps.map(g => `- ${g}`))

  const wrong = [...x.names.filter(n => n.found === false).map(n => ({ at: n.at, say: `\`${trim(n.word)}\`: ${n.note}` })), ...x.claims.filter(c => c.holds === false).map(c => ({ at: [c.at], say: `"${c.says}", and to ${c.test} gives ${c.got}` })), ...x.open.filter(o => o.also).map(o => ({ at: [o.at], say: `"${trim(o.says)}", and ${o.also.at} says "${trim(o.also.says)}"` }))]
  const here = mine(wrong), there = wrong.filter(w => !here.includes(w)), found = x.names.filter(n => n.found)
  say('', '## Does not hold', '')
  if (!here.length) say(`Nothing of the work itself. ${mine(found).length === 1 ? '1 name of it was' : `${mine(found).length} names of it were`} looked up and found.`)
  for (const w of here) say(`- ${where(w.at.filter(core))} ${w.say}.`)
  if (there.length) { const n = {}; for (const w of there) { const id = w.at[0].split(':')[0]; n[id] = (n[id] ?? 0) + 1 } say(`- And ${there.length} in pages it only consults, or in parts it does not point to: ${Object.entries(n).map(([id, c]) => `${id} ${c}`).join(', ')}.`) }

  say('', '## What it asks for', '', 'The number is the line. `[x]` is done by the page\'s own word, `!` is a rule to keep.')
  const line = (i, n) => say(`${i.line} ${i.form === 'checkbox' ? i.done ? '[x] ' : '[ ] ' : i.done ? '[x] ' : ''}${i.rule ? '! ' : ''}${text(i.text, n)}`)
  const list = (items, most, n) => {
    const groups = [[]]; for (const i of items) if (i.form === 'heading') groups.push([i]); else groups.at(-1).push(i)
    const size = g => g.filter(i => i.form !== 'heading').length, share = new Map(groups.map(g => [g, 0]))
    for (let left = most, more = true; left > 0 && more;) { more = false; for (const g of groups) if (left > 0 && share.get(g) < size(g)) { share.set(g, share.get(g) + 1); left--; more = true } }   // every heading gets its turn
    for (const g of groups) {
      const head = g[0]?.form === 'heading' ? g[0] : null, lines = head ? g.slice(1) : g, shown = share.get(g), over = lines.length - shown
      if (head && (lines.length || most > 20)) say(`${head.line} ${head.done ? '[x] ' : ''}**${text(head.text, 100)}**${over && !shown ? ` (${over})` : ''}`)
      if (head) for (const o of opening) if (o.source === head.source && o.line > head.line && o.line < (lines[0]?.line ?? head.line + 6)) say(`${o.line} ${text(o.text, n)}`)
      for (const i of lines.slice(0, shown)) line(i, n)
      if (over && shown) say(`and ${over} more, to line ${lines.at(-1).line}`)
    }
  }
  const rest = []
  for (const s of work) {
    const all = x.items.filter(i => i.source === s.id && !i.data), ps = partsOf(s.id)
    if (/^\W*(?:done|landed|closed|merged|complete|finished|in\b)/i.test(s.fields?.status ?? '')) { say('', `**${s.id}** ${name(s).split('/').pop()}: done by its own word, ${many(all.length, 'item')}.`); continue }
    if (!ps.length) {
      // a page that opens with its own title is called by it, and its labelled lines (builder, blocked by) stand beside it
      const title = all[0]?.form === 'heading' ? all.shift() : null, told = Object.entries(s.fields ?? {}).filter(([f]) => /^(?:builder|owner|blocked by|waits for|depends on|effort|model)$/.test(f)).map(([f, v]) => `${f}: ${text(v, 70)}`)
      say('', `**${s.id}** ${title ? text(title.text, 110) : name(s).split('/').pop()}${told.length ? ` (${told.join('; ')})` : ''}`)
      for (const o of opening) if (title && o.source === s.id && o.line < (all[0]?.line ?? 9)) say(`${o.line} ${text(o.text, set.lead)}`)
      list(all, s.namedBy ? set.all : Math.max(set.all * 3, 60), s.namedBy ? set.lead : Math.max(Math.min(set.lead * 2, 300), set.lead, 200)); continue
    }
    for (const p of ps) { say('', `**${s.id}:${p.line}-${p.to}** ${text(p.title, 100)} (${k(p.tokens)}, from ${where(p.namedBy)})`); const aim = p.namedBy.length > 1; list(all.filter(i => i.line > p.line && i.line <= p.to), aim ? Math.max(set.each, Math.min(set.all, 12)) : set.each, aim ? Math.max(set.item, Math.min(set.lead * 1.5, 200)) : set.item) }
    const heads = []; for (const i of all.filter(i => !ps.some(p => i.line >= p.line && i.line <= p.to))) if (i.form === 'heading') heads.push({ i, n: 0 }); else if (heads.length) heads.at(-1).n++
    rest.push([s, heads.filter(h => h.n)])
  }
  if (rest.some(([, h]) => h.length)) say('', 'What these pages hold beside those parts, with the number of items:', '')
  for (const [s, heads] of rest) if (heads.length) say(`- **${s.id}** ${heads.slice(0, set.more * 2).map(h => `${h.i.line} ${h.i.done ? '[x] ' : ''}${text(h.i.text.replace(/\.$/, ''), 60)} (${h.n})`).join(' · ')}${heads.length > set.more * 2 ? ` · and ${heads.length - set.more * 2} more headings` : ''}`)

  const sets = mine(x.every).sort((a, b) => (b.times ?? 1) - (a.times ?? 1)), known = sets.filter(e => e.n !== null), un = sets.filter(e => e.n === null && e.order), right = mine(x.claims.filter(c => c.holds))
  say('', '## How many', '')
  if (!sets.length && !right.length) say('It names no set and gives no number that a program can count.')
  for (const e of known.slice(0, set.more * 2)) say(`- ${where(e.at.filter(core))} "${e.says}": **${e.n}**, ${e.how}.`)
  if (right.length) say(`- Counted, and right: ${right.slice(0, set.more * 2).map(c => `${c.at} "${c.says}"`).join('; ')}${right.length > set.more * 2 ? ` and ${right.length - set.more * 2} more` : ''}.`)
  if (un.length) say(`- Not said how many: ${un.slice(0, set.more * 2).map(e => `${e.at.find(core)} "${e.says}"`).join('; ')}${un.length > set.more * 2 ? ` and ${un.length - set.more * 2} more` : ''}.`)

  const open = mine(x.open.filter(o => !o.also)).sort((a, b) => b.weight - a.weight)
  say('', '## What is open', '')
  if (!open.length) say('Nothing says so in words.')
  for (const o of open.slice(0, set.more * 2)) say(`- ${o.at} ${text(o.says, Math.min(set.lead, 260))}`)
  if (open.length > set.more * 2) say(`- and ${open.length - set.more * 2} more`)

  const miss = mine(x.names.filter(n => n.found === null && n.kind === 'path'))
  if (miss.length) say('', '## Named and not there', '', `To be made, or from elsewhere: ${miss.slice(0, set.more * 2).map(n => `${n.at.find(core)} \`${trim(n.word)}\`${/^not (?:there|found)/.test(n.note) ? '' : ` (${n.note})`}`).join('; ')}${miss.length > set.more * 2 ? ` and ${miss.length - set.more * 2} more` : ''}.${x.past ? '' : ' Git says nothing here of what was once held, so a file that was deleted may be among them.'}`)

  say('', '## Named and not read', '')
  const close = u => u.namedBy.some(b => b && core(b)), byWhy = {}, given = x.unread.filter(u => u.namedBy.every(b => !b)), away = x.unread.filter(u => !close(u) && u.why !== 'folder' && !given.includes(u))
  for (const u of x.unread) if (close(u)) (byWhy[u.why] ??= []).push(u)
  const folders = (byWhy.folder ?? []).filter(u => u.path.split('/').length > 4 && u.entries !== undefined), closed = (byWhy.folder ?? []).filter(u => u.closed); delete byWhy.folder
  if (!x.unread.length) say('Nothing.')
  for (const [why, us] of Object.entries(byWhy)) say(`- ${WHY[why] ?? why[0].toUpperCase() + why.slice(1)}, ${us.length}${sum(us) ? `, ${k(sum(us))}` : ''}: ${files(us, set.more)}`)
  if (folders.length) say(`- Folders, with the entries of each: ${folders.slice(0, set.more * 2).map(u => `${short(u.path)} ${u.entries}`).join('; ')}${folders.length > set.more * 2 ? `; and ${folders.length - set.more * 2} more` : ''}`)
  if (closed.length) say(`- Folders outside the work, which are not listed for being named: ${closed.slice(0, set.more * 2).map(u => short(u.path)).join('; ')}${closed.length > set.more * 2 ? `; and ${closed.length - set.more * 2} more` : ''}`)
  if (given.length) say(`- In the folder handed in, ${many(given.length, 'entry', 'entries')}: ${files(given, set.more)}`)
  if (away.length) say(`- Further off, ${many(away.length, 'file')}, ${k(sum(away))}, named by pages it only consults or in parts it does not point to.`)
  return out.join('\n') + '\n'
}
